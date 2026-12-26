import AppKit
import SwiftUI

struct MtsSceneBar: View {
    @Bindable var store: MtsStore
    @State private var lastTap: (scene: Int, time: Date)?

    private typealias L = MtsL.Scenes
    private static let doubleClickSeconds = 0.35
    private static let dragThreshold: CGFloat = 3

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<8, id: \.self) { scene in
                let selected = store.preset.activeScene == scene
                let pending = store.pendingScene == scene
                let hasCustom = !store.preset.scenes[scene].isDefaultTuning

                MtsSceneChip(
                    label: store.preset.sceneLabel(scene),
                    lit: selected,
                    presence: hasCustom,
                    progress: pending ? max(store.launchProgress, 0.02) : nil
                ) {
                    tapScene(scene)
                }
                .highPriorityGesture(sceneDrag(scene))
                .overlay {
                    MtsRightClickOverlay { _ in
                        openSceneContextMenu(scene)
                    }
                }
                .overlay {
                    if store.sceneDropTarget == scene {
                        RoundedRectangle(cornerRadius: MtsTheme.seqButtonRadius)
                            .strokeBorder(MtsTheme.accent, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(store.sceneDragSource == scene ? 0.55 : 1.0)
                .mtsPlace(L.button(scene))
            }

            // Launch quantization dropdown (synced to host)
            MtsSceneChip(
                label: MtsStore.launchGridLabel(store.preset.launchGridSixteenths),
                trailing: "chevron.down"
            ) {
                openLaunchGridDropdown()
            }
            .mtsPlace(L.launchGrid)
        }
    }

    private func sceneDrag(_ scene: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if store.sceneDragSource != scene {
                    guard hypot(value.translation.width, value.translation.height) >= Self.dragThreshold else {
                        return
                    }
                    store.sceneDragSource = scene
                }
                let rect = L.button(scene)
                let point = CGPoint(x: rect.x + value.location.x, y: rect.y + value.location.y)
                let target = (0..<8).first { L.button($0).cgRect.contains(point) }
                let next = target == scene ? nil : target
                if store.sceneDropTarget != next {
                    store.sceneDropTarget = next
                }
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                (next != nil && optionHeld ? NSCursor.dragCopy : NSCursor.arrow).set()
            }
            .onEnded { _ in
                guard store.sceneDragSource == scene else {
                    tapScene(scene)
                    return
                }
                let target = store.sceneDropTarget
                store.sceneDragSource = nil
                store.sceneDropTarget = nil
                NSCursor.arrow.set()
                if let target {
                    let optionHeld = NSEvent.modifierFlags.contains(.option)
                    store.dropScene(scene, onto: target, copy: optionHeld)
                }
            }
    }

    private func tapScene(_ scene: Int) {
        let now = Date()
        if let last = lastTap, last.scene == scene,
           now.timeIntervalSince(last.time) < Self.doubleClickSeconds {
            lastTap = nil
            store.openSceneEditor(scene)
            return
        }
        lastTap = (scene, now)
        store.tapScene(scene)
    }

    private func openLaunchGridDropdown() {
        let items = MtsStore.launchGrids.map { grid in
            MtsDropdownItem(
                label: MtsStore.launchGridLabel(grid),
                active: grid == store.preset.launchGridSixteenths
            ) {
                store.setLaunchGrid(grid)
            }
        }
        store.dropdown = MtsDropdownRequest(
            items: items,
            width: 96,
            anchor: L.launchGrid.cgRect,
            alignTrailing: true
        )
    }

    private func openSceneContextMenu(_ scene: Int) {
        let canPaste = store.canPasteSceneFromClipboard
        let items: [MtsDropdownItem] = [
            MtsDropdownItem(label: "Copy Scene") { store.copySceneToClipboard(scene) },
            MtsDropdownItem(label: "Paste Scene", enabled: canPaste) { store.pasteSceneFromClipboard(scene) },
            .divider(),
            MtsDropdownItem(label: "Rename / Reset...") { store.openSceneEditor(scene) },
            MtsDropdownItem(label: "Reset Scene") { store.resetScene(scene) },
            .divider(),
            MtsDropdownItem(label: "Import .scl / .kbm...") { store.importScala(sceneIndex: scene) },
            MtsDropdownItem(label: "Export .scl + .kbm...") { store.exportScala(sceneIndex: scene) },
        ]
        store.dropdown = MtsDropdownRequest(
            items: items,
            width: 164,
            anchor: L.button(scene).cgRect,
            alignTrailing: scene >= 5
        )
    }
}

struct MtsSceneChip: View {
    let label: String
    var lit: Bool = false
    var presence: Bool = false
    var trailing: String? = nil
    var progress: Double? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let trailing {
                    Image(systemName: trailing)
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .padding(.horizontal, 6)
            .foregroundStyle(lit ? MtsTheme.accentText : MtsTheme.seqButtonText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if let progress {
                    ZStack(alignment: .leading) {
                        MtsTheme.seqButtonBg
                        GeometryReader { proxy in
                            MtsTheme.accent
                                .opacity(0.85)
                                .frame(width: proxy.size.width * progress.clamped(to: 0...1))
                        }
                    }
                } else {
                    lit ? MtsTheme.accent : MtsTheme.seqButtonBg
                }
            }
            .overlay(alignment: .bottom) {
                if presence && !lit {
                    Rectangle()
                        .fill(MtsTheme.accent.opacity(0.75))
                        .frame(height: 1.5)
                        .padding(.horizontal, 4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: MtsTheme.seqButtonRadius)
                    .strokeBorder(MtsTheme.panelBorder, lineWidth: lit ? 0 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: MtsTheme.seqButtonRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(MtsInstantButtonStyle())
    }
}

// MARK: - Double-click Scene Editor Dialog (Rename + Reset knobs checkbox)

struct MtsSceneEditorDialog: View {
    @Bindable var store: MtsStore
    let request: MtsSceneEditorRequest
    @FocusState private var nameFocused: Bool

    private var nameBinding: Binding<String> {
        Binding(
            get: { store.sceneEditor?.name ?? request.name },
            set: { store.sceneEditor?.name = $0 }
        )
    }

    private var resetBinding: Binding<Bool> {
        Binding(
            get: { store.sceneEditor?.resetKnobs ?? request.resetKnobs },
            set: { store.sceneEditor?.resetKnobs = $0 }
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .onTapGesture { store.sceneEditor = nil }

            MtsModalPanel(width: 340) {
                MtsModalHeader(title: MtsPreset.defaultSceneName(request.sceneIndex)) {
                    store.sceneEditor = nil
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Scene name")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MtsTheme.dialogMutedText)
                    ZStack(alignment: .trailing) {
                        TextField(MtsPreset.defaultSceneName(request.sceneIndex), text: nameBinding)
                            .textFieldStyle(.plain)
                            .focused($nameFocused)
                            .onSubmit { store.confirmSceneEditor() }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(MtsTheme.dialogText)
                            .padding(.leading, 9)
                            .padding(.trailing, 26)
                            .frame(height: 28)
                            .background(MtsTheme.dialogFieldBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(MtsTheme.dialogBorder, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4))

                        if !nameBinding.wrappedValue.isEmpty {
                            Button {
                                nameBinding.wrappedValue = ""
                                nameFocused = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(MtsTheme.muted)
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 7)
                        }
                    }
                }

                Button {
                    resetBinding.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(resetBinding.wrappedValue ? MtsTheme.accent : MtsTheme.dialogFieldBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .strokeBorder(MtsTheme.dialogBorder, lineWidth: 1)
                                )
                                .frame(width: 15, height: 15)
                            if resetBinding.wrappedValue {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(MtsTheme.accentText)
                            }
                        }
                        Text("Reset all knobs to 0")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(MtsTheme.dialogText)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Spacer()
                    MtsModalButton(title: "Cancel") { store.sceneEditor = nil }
                    MtsModalButton(title: "OK", accent: true) { store.confirmSceneEditor() }
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            DispatchQueue.main.async { nameFocused = true }
        }
    }
}
