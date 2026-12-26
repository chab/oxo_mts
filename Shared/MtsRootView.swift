import AppKit
import SwiftUI

struct MtsRootView: View {
    @Bindable var store: MtsStore
    let wheelRouter: MtsWheelRouter

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / MtsL.canvas.width, geo.size.height / MtsL.canvas.height)
            ZStack(alignment: .topLeading) {
                MtsTheme.bg

                canvasContent
                    .frame(width: MtsL.canvas.width, height: MtsL.canvas.height)
                    .scaleEffect(scale, anchor: .topLeading)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .environment(\.mtsWheelRouter, wheelRouter)
        .environment(\.mtsWheelGate, wheelRouter.gate)
        .onChange(of: hasModalOverlay, initial: true) { _, modal in
            wheelRouter.gate.blockedLayer = modal ? 1 : 0
        }
    }

    private var hasModalOverlay: Bool {
        store.dropdown != nil || store.sceneEditor != nil ||
        store.presetDialog != nil || store.newFolderDialog != nil ||
        store.deleteBankDialog != nil || store.statusDialog != nil
    }

    private var canvasContent: some View {
        ZStack(alignment: .topLeading) {
            MtsTheme.bg

            // 1. Top bar
            topBar

            // 2. Main 12-note Scene Table
            MtsTableView(store: store)
                .mtsPlace(MtsL.Table.panel)

            // 3. 8-Scene Bar + Quantized Launch Grid
            MtsSceneBar(store: store)

            // Transient notice pill
            if let notice = store.noticeText {
                Text(notice)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(MtsTheme.accentText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(MtsTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 44)
                    .allowsHitTesting(false)
            }

            // Overlays wrapped in DeferredDismissal so DAWs don't swallow clicks.
            MtsDeferredDismissal(item: store.presetDialog) { req in
                MtsPresetDialogHost(store: store, request: req)
                    .environment(\.mtsWheelLayer, 1)
            }

            MtsDeferredDismissal(item: store.newFolderDialog) { req in
                MtsNewFolderDialog(store: store, request: req)
                    .environment(\.mtsWheelLayer, 1)
            }

            MtsDeferredDismissal(item: store.deleteBankDialog) { req in
                MtsDeleteBankDialog(store: store, request: req)
                    .environment(\.mtsWheelLayer, 1)
            }

            MtsDeferredDismissal(item: store.sceneEditor) { req in
                MtsSceneEditorDialog(store: store, request: req)
                    .environment(\.mtsWheelLayer, 1)
            }

            MtsDeferredDismissal(item: store.statusDialog) { _ in
                MtsStatusDialog(store: store)
                    .environment(\.mtsWheelLayer, 1)
            }

            MtsDeferredDismissal(item: store.dropdown) { req in
                MtsDropdownOverlay(request: req, canvasSize: MtsL.canvas) {
                    store.dropdown = nil
                }
                .environment(\.mtsWheelLayer, 1)
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        typealias T = MtsL.TopBar
        return ZStack(alignment: .topLeading) {
            // OXO Logo + MTS model label (click = zoom menu)
            OxoLogoMark(color: MtsTheme.logo)
                .mtsPlace(T.logoMark, .leading)

            Text("MTS")
                .font(MtsTheme.modelFont(size: 11))
                .foregroundStyle(MtsTheme.logo)
                .mtsPlace(T.modelBadge, .leading)

            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { val in
                            let r = CGRect(x: 0, y: 0, width: T.logoHit.w, height: T.logoHit.h)
                            if r.contains(val.location) { openZoomDropdown() }
                        }
                )
                .mtsPlace(T.logoHit)

            // Last-changed control readout
            lastChangedReadout
                .mtsPlace(T.lastChanged, .leading)

            // Unified Preset Bar (Oxo Simple layout: [ |||\ Name  <  > ] + Save)
            presetBlockView
                .mtsPlace(T.presetBlock)

            MtsTopBarButton(action: { store.openPresetSaveDialog() }) {
                HStack(spacing: 5) {
                    MtsFloppyDiskIcon()
                        .frame(width: 11, height: 11)
                        .foregroundStyle(MtsTheme.topBarMuted)
                    Text("Save")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .offset(y: -0.5)
            }
            .mtsPlace(T.save)

            // Master Tune mini-knob (440.0 Hz default)
            masterTuneControl
                .mtsPlace(T.masterTune)

            // Slide Time mini-knob (0..4000 ms, 250 ms default)
            slideTimeControl
                .mtsPlace(T.slideTime)

            // Bypass (12-TET)
            MtsTopBarButton(action: { store.toggleBypass() }, lit: store.preset.bypass) {
                Text(store.preset.bypass ? "12-TET" : "BYPASS")
                    .font(.system(size: 9.2, weight: .bold))
                    .kerning(0.4)
            }
            .mtsPlace(T.bypass)

            // MTS-ESP Master Status pill
            mtsStatusButton
                .mtsPlace(T.mtsStatus)

            // Undo / Redo / Menu
            MtsTopBarButton(action: { store.undo() }) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 10.5, weight: .semibold))
                    .opacity(store.canUndo ? 1 : 0.32)
            }
            .mtsPlace(T.undo)

            MtsTopBarButton(action: { store.redo() }) {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 10.5, weight: .semibold))
                    .opacity(store.canRedo ? 1 : 0.32)
            }
            .mtsPlace(T.redo)

            MtsTopBarButton(action: { openMainMenu() }) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .mtsPlace(T.menu)
        }
    }

    private var lastChangedReadout: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let info = store.lastChanged {
                Text(info.name)
                    .font(.system(size: 8.2, weight: .bold))
                    .kerning(0.5)
                    .foregroundStyle(MtsTheme.topBarMuted)
                    .lineLimit(1)
                Text(info.value)
                    .font(.system(size: 10.2, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(MtsTheme.topBarTextAccent)
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }

    private var masterTuneControl: some View {
        let nonDefault = store.preset.masterTuneDeciHz != 4400
        return VStack(spacing: 2) {
            MtsMiniKnob(
                value: Binding(
                    get: { store.preset.masterTuneDeciHz },
                    set: { store.setMasterTune($0) }
                ),
                range: 4150...4650,
                defaultValue: 4400,
                onInteractionBegan: { store.beginUndoableEdit() },
                onHoverReadout: {
                    store.showReadout("MASTER TUNE", MtsStore.formatMasterTune(store.preset.masterTuneDeciHz))
                }
            )
            .frame(width: 15, height: 15)

            Text(String(format: "%.1f", Double(store.preset.masterTuneDeciHz) / 10.0))
                .font(.system(size: 8.2, weight: nonDefault ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(nonDefault ? MtsTheme.accent : MtsTheme.topBarMuted)
                .lineLimit(1)
        }
    }

    private var slideTimeControl: some View {
        let ms = store.preset.slideTimeMs
        let anySlideEnabled = store.activeScene.notes.contains(where: \.slide)
        let lit = ms > 0 && anySlideEnabled
        return VStack(spacing: 2) {
            MtsMiniKnob(
                value: Binding(
                    get: { MtsStore.slideTimeStep(forMs: store.preset.slideTimeMs) },
                    set: { store.setSlideTimeMs(MtsStore.slideTimeMs(forStep: $0)) }
                ),
                range: 0...200,
                defaultValue: MtsStore.slideTimeStep(forMs: 250),
                highlightNonDefault: ms != 250,
                onInteractionBegan: { store.beginUndoableEdit() },
                onHoverReadout: {
                    store.showReadout("SLIDE TIME", MtsStore.formatSlideTime(store.preset.slideTimeMs))
                }
            )
            .frame(width: 15, height: 15)

            Text(MtsStore.formatSlideTimeCompact(ms))
                .font(.system(size: 8.2, weight: lit ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(lit ? MtsTheme.playSnap : MtsTheme.topBarMuted)
                .lineLimit(1)
        }
    }

    private var presetBlockView: some View {
        typealias T = MtsL.TopBar
        return HStack(spacing: 0) {
            Button(action: { store.openPresetLoadDialog() }) {
                HStack(spacing: 8) {
                    MtsLibraryIcon()
                        .foregroundStyle(MtsTheme.topBarMuted)
                        .frame(width: 12, height: 12)
                    Text(store.preset.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MtsTheme.topBarText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 9)
                .padding(.trailing, 4)
                .offset(y: -0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(MtsInstantButtonStyle())

            Button(action: { store.stepPreset(delta: -1) }) {
                Text("<")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MtsTheme.topBarMuted)
                    .offset(y: -1)
                    .frame(width: T.presetArrowWidth, height: T.presetBlock.h)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MtsInstantButtonStyle())

            Button(action: { store.stepPreset(delta: 1) }) {
                Text(">")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MtsTheme.topBarMuted)
                    .offset(y: -1)
                    .frame(width: T.presetArrowWidth, height: T.presetBlock.h)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MtsInstantButtonStyle())
        }
        .background(MtsTheme.topBarStep)
        .overlay(
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(MtsTheme.topBarBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private var mtsStatusButton: some View {
        let (dotColor, text): (Color, String) = {
            switch store.masterStatus {
            case 1:
                return (store.numClients > 0 ? MtsTheme.statusConnected : MtsTheme.muted,
                        "MTS (\(store.numClients))")
            case 2, 3:
                return (MtsTheme.statusWarning, "BUSY")
            case 4:
                return (MtsTheme.statusError, "NO LIB")
            default:
                return (MtsTheme.muted, "OFF")
            }
        }()
        return MtsTopBarButton(action: { store.statusDialog = MtsStatusDialogRequest() }) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(text)
                    .font(.system(size: 9.5, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 5)
        }
    }

    private func openZoomDropdown() {
        let items = [75, 100, 125, 150].map { pct in
            MtsDropdownItem(label: "Zoom \(pct)%") {
                store.requestZoom(percent: pct)
            }
        }
        store.dropdown = MtsDropdownRequest(items: items, width: 112, anchor: MtsL.TopBar.logoHit.cgRect)
    }

    private func openMainMenu() {
        let trigger = store.preset.midiSceneTrigger
        let items: [MtsDropdownItem] = [
            MtsDropdownItem(label: "Init Preset") { store.initPreset() },
            .divider(),
            MtsDropdownItem(label: "MIDI Trigger: Off", active: trigger == 0) { store.setMidiSceneTrigger(0) },
            MtsDropdownItem(label: "MIDI Trigger: C0–G0", active: trigger == 1) { store.setMidiSceneTrigger(1) },
            MtsDropdownItem(label: "MIDI Trigger: C1–G1", active: trigger == 2) { store.setMidiSceneTrigger(2) },
            MtsDropdownItem(label: "MIDI Trigger: C2–G2", active: trigger == 3) { store.setMidiSceneTrigger(3) },
            .divider(),
            MtsDropdownItem(label: "MTS-ESP Status...") { store.statusDialog = MtsStatusDialogRequest() },
            MtsDropdownItem(label: "Open Presets Folder") {
                NSWorkspace.shared.activateFileViewerSelecting([MtsPresetLibrary.userPresetsRootURL])
            },
        ]
        store.dropdown = MtsDropdownRequest(
            items: items,
            width: 176,
            anchor: MtsL.TopBar.menu.cgRect,
            alignTrailing: true
        )
    }
}

private struct MtsLibraryIcon: View {
    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / 16
            let sy = geo.size.height / 16
            Path { p in
                for x in [3.0, 6.0, 9.0] {
                    p.move(to: CGPoint(x: x * sx, y: 2.5 * sy))
                    p.addLine(to: CGPoint(x: x * sx, y: 13.5 * sy))
                }
                p.move(to: CGPoint(x: 11.5 * sx, y: 2.8 * sy))
                p.addLine(to: CGPoint(x: 14.2 * sx, y: 13.5 * sy))
            }
            .stroke(style: StrokeStyle(lineWidth: 1.5 * min(sx, sy), lineCap: .butt))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct MtsFloppyDiskIcon: View {
    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / 24
            let sy = geo.size.height / 24
            let lw = 2 * min(sx, sy)
            Path { p in
                p.move(to: CGPoint(x: 5 * sx, y: 3 * sy))
                p.addLine(to: CGPoint(x: 16 * sx, y: 3 * sy))
                p.addLine(to: CGPoint(x: 19 * sx, y: 6 * sy))
                p.addLine(to: CGPoint(x: 19 * sx, y: 19 * sy))
                p.addQuadCurve(to: CGPoint(x: 17 * sx, y: 21 * sy), control: CGPoint(x: 19 * sx, y: 21 * sy))
                p.addLine(to: CGPoint(x: 5 * sx, y: 21 * sy))
                p.addQuadCurve(to: CGPoint(x: 3 * sx, y: 19 * sy), control: CGPoint(x: 3 * sx, y: 21 * sy))
                p.addLine(to: CGPoint(x: 3 * sx, y: 5 * sy))
                p.addQuadCurve(to: CGPoint(x: 5 * sx, y: 3 * sy), control: CGPoint(x: 3 * sx, y: 3 * sy))
                p.closeSubpath()
            }
            .stroke(style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            Path { p in
                p.move(to: CGPoint(x: 8 * sx, y: 3 * sy))
                p.addLine(to: CGPoint(x: 8 * sx, y: 9 * sy))
                p.addLine(to: CGPoint(x: 15 * sx, y: 9 * sy))
                p.addLine(to: CGPoint(x: 15 * sx, y: 3 * sy))
            }
            .stroke(style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            Path { p in
                p.move(to: CGPoint(x: 7 * sx, y: 21 * sy))
                p.addLine(to: CGPoint(x: 7 * sx, y: 14 * sy))
                p.addLine(to: CGPoint(x: 17 * sx, y: 14 * sy))
                p.addLine(to: CGPoint(x: 17 * sx, y: 21 * sy))
            }
            .stroke(style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - MTS-ESP Status / Recovery Dialog

private struct MtsStatusDialog: View {
    @Bindable var store: MtsStore

    private var summary: String {
        switch store.masterStatus {
        case 1:
            let c = store.numClients
            return "\(c) client plugin\(c == 1 ? "" : "s") receiving tuning."
        case 2:
            return "Another MTS-ESP Master is already active in this DAW session. Only one master can register at a time."
        case 3:
            return "Another MTS-ESP Master appears registered via IPC. If a DAW crashed previously and no master is open, you can reinitialize MTS-ESP."
        case 4:
            return "libMTS.dylib was not found in /Library/Application Support/MTS-ESP. Install ODDSound MTS-ESP to broadcast tunings to client plugins."
        default:
            return "MTS-ESP Master is not registered."
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).onTapGesture { store.statusDialog = nil }
            MtsModalPanel(width: 390) {
                MtsModalHeader(title: "MTS-ESP Master Status") { store.statusDialog = nil }

                Text(summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(MtsTheme.dialogText)
                    .fixedSize(horizontal: false, vertical: true)

                if store.shouldUpdateLibrary {
                    Text("Note: an older version of libMTS.dylib is installed; updating to v1.03+ is recommended.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(MtsTheme.statusWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    if store.masterStatus != 1 {
                        MtsModalButton(title: "Retry") { store.retryMasterRegister() }
                    }
                    if store.masterStatus == 3 {
                        MtsModalButton(title: "Reinitialize IPC", accent: true) {
                            store.reinitMasterRegister()
                        }
                    }
                    Spacer()
                    MtsModalButton(title: "Close", accent: store.masterStatus == 1) {
                        store.statusDialog = nil
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}
