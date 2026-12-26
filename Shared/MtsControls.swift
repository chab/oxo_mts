import AppKit
import SwiftUI

// MARK: - Wheel gate & router (macOS hosted VST3)

final class MtsWheelGate {
    var blockedLayer = 0
}

private struct MtsWheelGateKey: EnvironmentKey {
    static let defaultValue = MtsWheelGate()
}

private struct MtsWheelLayerKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var mtsWheelGate: MtsWheelGate {
        get { self[MtsWheelGateKey.self] }
        set { self[MtsWheelGateKey.self] = newValue }
    }
    var mtsWheelLayer: Int {
        get { self[MtsWheelLayerKey.self] }
        set { self[MtsWheelLayerKey.self] = newValue }
    }
}

/// Captures scroll-wheel events over a control without installing dozens of
/// competing AppKit event monitors.
private struct MtsWheelCaptureView: NSViewRepresentable {
    let layer: Int
    let gate: MtsWheelGate
    let handler: (NSEvent) -> Bool

    final class WheelNSView: NSView {
        var layerLevel = 0
        weak var gate: MtsWheelGate?
        var handler: ((NSEvent) -> Bool)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func scrollWheel(with event: NSEvent) {
            if let gate, layerLevel < gate.blockedLayer {
                super.scrollWheel(with: event)
                return
            }
            if handler?(event) == true {
                return
            }
            super.scrollWheel(with: event)
        }
    }

    func makeNSView(context: Context) -> WheelNSView {
        let v = WheelNSView()
        v.layerLevel = layer
        v.gate = gate
        v.handler = handler
        return v
    }

    func updateNSView(_ v: WheelNSView, context: Context) {
        v.layerLevel = layer
        v.gate = gate
        v.handler = handler
    }
}

/// Single window-level scroll wheel router (Sonoma-safe).
@MainActor
final class MtsWheelRouter {
    struct Target {
        weak var view: NSView?
        var layer: Int
        var handler: (NSEvent) -> Bool
    }

    private var targets: [ObjectIdentifier: Target] = [:]
    private weak var hostView: NSView?
    private var monitor: Any?
    var gate = MtsWheelGate()

    func attach(to view: NSView) {
        guard hostView !== view else { return }
        detach()
        hostView = view
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let host = self.hostView, let win = host.window, event.window === win else {
                return event
            }
            let ptInHost = host.convert(event.locationInWindow, from: nil)
            guard host.bounds.contains(ptInHost) else { return event }
            var best: Target?
            for target in self.targets.values {
                guard let v = target.view, v.window === win, !v.isHiddenOrHasHiddenAncestor else { continue }
                if target.layer < self.gate.blockedLayer { continue }
                let local = v.convert(event.locationInWindow, from: nil)
                if v.bounds.contains(local) {
                    if best == nil || target.layer >= best!.layer {
                        best = target
                    }
                }
            }
            if let best, best.handler(event) {
                return nil
            }
            return event
        }
    }

    func detach() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        hostView = nil
    }

    func register(id: ObjectIdentifier, view: NSView, layer: Int, handler: @escaping (NSEvent) -> Bool) {
        targets[id] = Target(view: view, layer: layer, handler: handler)
    }

    func unregister(id: ObjectIdentifier) {
        targets.removeValue(forKey: id)
    }
}

private struct MtsWheelRouterKey: EnvironmentKey {
    static let defaultValue: MtsWheelRouter? = nil
}

extension EnvironmentValues {
    var mtsWheelRouter: MtsWheelRouter? {
        get { self[MtsWheelRouterKey.self] }
        set { self[MtsWheelRouterKey.self] = newValue }
    }
}

private struct MtsWheelTargetModifier: ViewModifier {
    let handler: (NSEvent) -> Bool
    @Environment(\.mtsWheelRouter) private var router
    @Environment(\.mtsWheelLayer) private var layer

    func body(content: Content) -> some View {
        content.background(
            WheelProbe(router: router, layer: layer, handler: handler)
                .allowsHitTesting(false)
        )
    }

    private struct WheelProbe: NSViewRepresentable {
        let router: MtsWheelRouter?
        let layer: Int
        let handler: (NSEvent) -> Bool

        final class ProbeView: NSView {
            weak var router: MtsWheelRouter?
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
            deinit {
                let id = ObjectIdentifier(self)
                let r = router
                Task { @MainActor in r?.unregister(id: id) }
            }
        }

        func makeNSView(context: Context) -> ProbeView {
            let v = ProbeView()
            v.router = router
            router?.register(id: ObjectIdentifier(v), view: v, layer: layer, handler: handler)
            return v
        }

        func updateNSView(_ v: ProbeView, context: Context) {
            v.router = router
            router?.register(id: ObjectIdentifier(v), view: v, layer: layer, handler: handler)
        }
    }
}

extension View {
    func onMtsMouseWheel(_ handler: @escaping (NSEvent) -> Bool) -> some View {
        modifier(MtsWheelTargetModifier(handler: handler))
    }
}

// MARK: - Right-click capture (reliable inside scaled VST3 NSHostingView)

struct MtsRightClickOverlay: NSViewRepresentable {
    let action: (CGPoint) -> Void

    final class ClickView: NSView {
        var action: ((CGPoint) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(point) else { return nil }
            // Only intercept right-mouse-down; let left clicks/drags pass through.
            if NSApp.currentEvent?.type == .rightMouseDown {
                return self
            }
            return nil
        }

        override func rightMouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            action?(CGPoint(x: pt.x, y: bounds.height - pt.y))
        }
    }

    func makeNSView(context: Context) -> ClickView {
        let v = ClickView()
        v.action = action
        return v
    }

    func updateNSView(_ v: ClickView, context: Context) {
        v.action = action
    }
}

// MARK: - Direct CALayer indicator (avoids AppKit cursor flicker in DAWs)

struct MtsLayerView: NSViewRepresentable {
    let configure: (CAShapeLayer, CGSize) -> Void

    final class HostView: NSView {
        let shape = CAShapeLayer()
        var configure: ((CAShapeLayer, CGSize) -> Void)?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = false
            shape.actions = [
                "position": NSNull(), "bounds": NSNull(), "frame": NSNull(),
                "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(),
                "opacity": NSNull(), "hidden": NSNull()
            ]
            layer?.addSublayer(shape)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            apply()
        }

        func apply() {
            guard let configure else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shape.contentsScale = window?.backingScaleFactor ?? 2.0
            configure(shape, bounds.size)
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> HostView {
        let v = HostView()
        v.configure = configure
        return v
    }

    func updateNSView(_ v: HostView, context: Context) {
        v.configure = configure
        v.apply()
    }
}

// MARK: - Oxo Mini Knob (adapted from Oxo Simple)

struct MtsMiniKnob: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var defaultValue: Int = 0
    var dimmed: Bool = false
    var highlightNonDefault: Bool = true
    var onInteractionBegan: (() -> Void)? = nil
    var onValueChanged: ((Int) -> Void)? = nil
    var onHoverReadout: (() -> Void)? = nil
    var onOptionDragStart: (() -> Void)? = nil
    var onOptionDragDelta: ((Int) -> Void)? = nil
    var onOptionWheelDelta: ((Int) -> Void)? = nil
    var onOptionDoubleTap: (() -> Void)? = nil

    @State private var dragStartValue: Int?
    @State private var dragLastHeight: CGFloat = 0
    @State private var dragOffset: Double = 0
    @State private var dragOptionActive = false
    @State private var dragLastEmittedDelta = 0
    @State private var wheelRemainder: Double = 0

    private static let fullRangeTravel: CGFloat = 260

    private var normalized: Double {
        Double(value - range.lowerBound) / Double(max(range.count - 1, 1))
    }

    private var isModified: Bool {
        highlightNonDefault && value != defaultValue
    }

    var body: some View {
        Circle()
            .fill(MtsTheme.miniKnobBody)
            .overlay(
                Circle().strokeBorder(
                    isModified ? MtsTheme.miniKnobDial.opacity(0.65) : MtsTheme.miniKnobBorder,
                    lineWidth: 1
                )
            )
            .overlay(Circle().strokeBorder(MtsTheme.miniKnobInnerBorder, lineWidth: 1).padding(1))
            .overlay(pointer)
            .contentShape(Circle().scale(1.9))
            .onHover { hovering in
                if hovering { onHoverReadout?() }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if dragStartValue == nil {
                            dragStartValue = value
                            dragLastHeight = 0
                            dragOffset = 0
                            dragLastEmittedDelta = 0
                            dragOptionActive = NSEvent.modifierFlags.contains(.option) && onOptionDragDelta != nil
                            onInteractionBegan?()
                            if dragOptionActive {
                                onOptionDragStart?()
                            } else {
                                onHoverReadout?()
                            }
                        }
                        guard let start = dragStartValue else { return }
                        let shiftHeld = NSEvent.modifierFlags.contains(.shift)
                        let span = range.count - 1
                        let baseTravel: CGFloat = span <= 8 ? 110 : Self.fullRangeTravel
                        let shiftFactor: CGFloat = span >= 50 ? 8.0 : (span >= 10 ? 5.0 : 3.0)
                        let precision: CGFloat = shiftHeld ? shiftFactor : 1.0
                        let h = gesture.translation.height
                        let travel = -(h - dragLastHeight) / (baseTravel * precision)
                        dragLastHeight = h
                        dragOffset += travel * Double(span)
                        let totalDelta = Int(dragOffset.rounded()).clamped(to: (-span)...span)
                        if dragOptionActive, let onOptionDragDelta {
                            if totalDelta != dragLastEmittedDelta {
                                dragLastEmittedDelta = totalDelta
                                onOptionDragDelta(totalDelta)
                            }
                        } else {
                            let next = (start + totalDelta).clamped(to: range)
                            if next != value {
                                value = next
                                onValueChanged?(next)
                            }
                        }
                    }
                    .onEnded { _ in
                        dragStartValue = nil
                        dragOptionActive = false
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2)
                    .onEnded {
                        dragStartValue = nil
                        dragOptionActive = false
                        if NSEvent.modifierFlags.contains(.option), let onOptionDoubleTap {
                            onInteractionBegan?()
                            onOptionDoubleTap()
                            return
                        }
                        if value != defaultValue {
                            onInteractionBegan?()
                            value = defaultValue
                            onValueChanged?(defaultValue)
                        } else {
                            onHoverReadout?()
                        }
                    }
            )
            .onMtsMouseWheel { event in
                let shiftHeld = NSEvent.modifierFlags.contains(.shift)
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                let span = Double(max(range.count - 1, 1))
                // Cap per-event delta on notched wheels so macOS scroll acceleration
                // cannot blast a knob straight to min/max in a single flick.
                let rawY = Double(event.scrollingDeltaY)
                let delta = event.hasPreciseScrollingDeltas
                    ? rawY
                    : rawY.clamped(to: -24.0...24.0)
                let pointsPerStep: Double = {
                    if span <= 8 {
                        // Octave (-2..+2)
                        return shiftHeld ? 180.0 : 52.0
                    } else if span <= 30 {
                        // Coarse (-12..+12)
                        return shiftHeld ? 110.0 : 28.0
                    } else if span <= 250 {
                        // Fine (-100..+100)
                        return shiftHeld ? 70.0 : 14.0
                    } else {
                        // Master Tune (415.0..465.0 Hz in 0.1 Hz steps)
                        return shiftHeld ? 50.0 : 10.0
                    }
                }()
                let rawDelta = (delta / pointsPerStep) + wheelRemainder
                let whole = Int(rawDelta.rounded(.towardZero))
                wheelRemainder = rawDelta - Double(whole)
                guard whole != 0 else { return true }
                onInteractionBegan?()
                if optionHeld, let onOptionWheelDelta {
                    onOptionWheelDelta(whole)
                    return true
                }
                let next = (value + whole).clamped(to: range)
                if next != value {
                    value = next
                    onValueChanged?(next)
                }
                return true
            }
            .opacity(dimmed ? 0.35 : 1.0)
    }

    private var pointer: some View {
        let degrees = -140.0 + 280.0 * normalized
        let cgColor = NSColor(isModified ? MtsTheme.accent : MtsTheme.miniKnobDial).cgColor
        return MtsLayerView { layer, size in
            layer.frame = CGRect(origin: .zero, size: size)
            let w: CGFloat = 1.4
            let h: CGFloat = 4.4
            let inset: CGFloat = 2.4
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            // AppKit layer is y-up: 0 deg = 12 o'clock (top = +y), clockwise = -angle.
            let rad = CGFloat(-degrees * .pi / 180.0)
            let rect = CGRect(x: -w * 0.5, y: (size.height * 0.5) - inset - h, width: w, height: h)
            var t = CGAffineTransform(translationX: cx, y: cy).rotated(by: rad)
            layer.path = CGPath(roundedRect: rect, cornerWidth: w * 0.5, cornerHeight: w * 0.5, transform: &t)
            layer.fillColor = cgColor
            layer.strokeColor = nil
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Instant button style

struct MtsInstantButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1.0)
    }
}

struct MtsTopBarButton<Label: View>: View {
    let action: () -> Void
    var lit: Bool = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(lit ? MtsTheme.bypassText : MtsTheme.topBarText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(lit ? MtsTheme.bypassBg : MtsTheme.topBarStep)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(lit ? MtsTheme.bypassBorder : MtsTheme.topBarBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(MtsInstantButtonStyle())
    }
}

// MARK: - Deferred dismissal (prevents Ableton Live / Cubase swallowing next click)

struct MtsDeferredDismissal<Item: Identifiable, Content: View>: View {
    let item: Item?
    @ViewBuilder let content: (Item) -> Content

    @State private var shown: Item?
    @State private var pendingRemoval: DispatchWorkItem?

    var body: some View {
        Group {
            if let shown {
                content(shown)
            }
        }
        .onChange(of: item?.id, initial: true) { _, _ in
            pendingRemoval?.cancel()
            pendingRemoval = nil
            if let item {
                shown = item
            } else if shown != nil {
                let work = DispatchWorkItem { shown = nil }
                pendingRemoval = work
                DispatchQueue.main.async(execute: work)
            }
        }
    }
}

// MARK: - Dropdown menu

struct MtsDropdownItem: Identifiable {
    let id = UUID()
    let label: String
    var active: Bool = false
    var enabled: Bool = true
    var isDivider: Bool = false
    var action: () -> Void = {}

    static func divider() -> MtsDropdownItem {
        MtsDropdownItem(label: "", isDivider: true)
    }
}

struct MtsDropdownRequest: Identifiable {
    let id = UUID()
    let items: [MtsDropdownItem]
    let width: CGFloat
    let anchor: CGRect
    var alignTrailing: Bool = false
}

struct MtsDropdownOverlay: View {
    let request: MtsDropdownRequest
    let canvasSize: CGSize
    let onDismiss: () -> Void

    var body: some View {
        let rowH: CGFloat = 24
        let divH: CGFloat = 7
        let estHeight = request.items.reduce(CGFloat(8)) { $0 + ($1.isDivider ? divH : rowH) }
        let rawX = request.alignTrailing ? (request.anchor.maxX - request.width) : request.anchor.minX
        let x = rawX.clamped(to: 6...(canvasSize.width - request.width - 6))
        let fitsBelow = request.anchor.maxY + 4 + estHeight <= canvasSize.height - 6
        let y = fitsBelow
            ? (request.anchor.maxY + 4)
            : max(6, request.anchor.minY - 4 - estHeight)

        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                ForEach(request.items) { item in
                    if item.isDivider {
                        Rectangle()
                            .fill(MtsTheme.dialogBorder)
                            .frame(height: 1)
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                    } else {
                        Button {
                            guard item.enabled else { return }
                            onDismiss()
                            item.action()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .opacity(item.active ? 1 : 0)
                                    .frame(width: 10)
                                Text(item.label)
                                    .font(.system(size: 11, weight: item.active ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(item.active ? MtsTheme.accent : MtsTheme.dialogText)
                            .padding(.horizontal, 8)
                            .frame(height: rowH)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(MtsDropdownRowStyle(enabled: item.enabled))
                        .opacity(item.enabled ? 1 : 0.35)
                        .allowsHitTesting(item.enabled)
                    }
                }
            }
            .padding(.vertical, 4)
            .frame(width: request.width)
            .background(MtsTheme.dialogBg)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
            .offset(x: x, y: y)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }
}

private struct MtsDropdownRowStyle: ButtonStyle {
    let enabled: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                enabled && (configuration.isPressed || hovered)
                    ? Color.white.opacity(configuration.isPressed ? 0.14 : 0.08)
                    : Color.clear
            )
            .onHover { hovered = $0 }
    }
}

// MARK: - Modal chrome

struct MtsModalPanel<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(14)
        .frame(width: width)
        .background(MtsTheme.dialogBg)
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(0.6), radius: 16, y: 8)
    }
}

struct MtsModalHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .kerning(1.0)
                .textCase(.uppercase)
                .foregroundStyle(MtsTheme.dialogText)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(MtsTheme.dialogMutedText)
                    .frame(width: 22, height: 22)
                    .background(MtsTheme.buttonBg)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .buttonStyle(MtsInstantButtonStyle())
        }
    }
}

struct MtsModalButton: View {
    let title: String
    var accent: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent ? MtsTheme.accentText : MtsTheme.dialogText)
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(accent ? MtsTheme.accent : MtsTheme.buttonBg)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .buttonStyle(MtsInstantButtonStyle())
        .opacity(enabled ? 1 : 0.45)
        .allowsHitTesting(enabled)
    }
}
