import AppKit
import SwiftUI

private final class MtsHostingView: NSHostingView<MtsRootView> {
    var onKeyDown: ((NSEvent) -> Bool)?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        DispatchQueue.main.async { [weak self] in
            guard let self, let window else { return }
            if let focused = window.firstResponder as? NSView,
               focused === self || focused.isDescendant(of: self) {
                return
            }
            window.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyDown?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
private final class MtsEditorHolder {
    let store = MtsStore()
    let wheelRouter = MtsWheelRouter()
    let hostingView: MtsHostingView

    init(hooks: OxoMtsVst3Hooks, width: Double, height: Double) {
        let root = MtsRootView(store: store, wheelRouter: wheelRouter)
        hostingView = MtsHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        wheelRouter.attach(to: hostingView)
        store.attach(hooks: hooks)

        hostingView.onKeyDown = { [weak self] event in
            guard let self else { return false }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Escape dismisses open dropdown / dialogs.
            if event.keyCode == 53 {
                if self.store.dropdown != nil { self.store.dropdown = nil; return true }
                if self.store.sceneEditor != nil { self.store.sceneEditor = nil; return true }
                if self.store.newFolderDialog != nil { self.store.newFolderDialog = nil; return true }
                if self.store.statusDialog != nil { self.store.statusDialog = nil; return true }
                if self.store.presetDialog != nil { self.store.closePresetDialog(); return true }
                return false
            }
            // Cmd+Z / Cmd+Shift+Z for Undo / Redo (when no text field is active).
            if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "z" {
                self.store.undo()
                return true
            }
            if mods == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
                self.store.redo()
                return true
            }
            return false
        }
    }

    func tearDown() {
        wheelRouter.detach()
        store.detach()
        hostingView.onKeyDown = nil
        hostingView.removeFromSuperview()
    }
}

@MainActor
private var activeHolders: [ObjectIdentifier: MtsEditorHolder] = [:]

@_cdecl("OxoMtsEditorViewCreate")
public func OxoMtsEditorViewCreate(_ hooksPtr: UnsafePointer<OxoMtsVst3Hooks>?,
                                   _ width: Double,
                                   _ height: Double) -> UnsafeMutableRawPointer? {
    guard let hooksPtr else { return nil }
    let hooks = hooksPtr.pointee
    let bits: UInt = MainActor.assumeIsolated {
        let holder = MtsEditorHolder(hooks: hooks, width: width, height: height)
        let view = holder.hostingView
        activeHolders[ObjectIdentifier(view)] = holder
        return UInt(bitPattern: Unmanaged.passRetained(view).toOpaque())
    }
    return UnsafeMutableRawPointer(bitPattern: bits)
}

@_cdecl("OxoMtsEditorViewRelease")
public func OxoMtsEditorViewRelease(_ handle: UnsafeMutableRawPointer?) {
    guard let handle else { return }
    let bits = UInt(bitPattern: handle)
    MainActor.assumeIsolated {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: bits) else { return }
        let view = Unmanaged<NSView>.fromOpaque(ptr).takeRetainedValue()
        if let holder = activeHolders.removeValue(forKey: ObjectIdentifier(view)) {
            holder.tearDown()
        }
    }
}

@_cdecl("OxoMtsEditorFitContentHeight")
public func OxoMtsEditorFitContentHeight(_ width: Double) -> Double {
    Double(MtsL.contentHeight(forWidth: CGFloat(width)))
}
