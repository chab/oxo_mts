import AppKit
import SwiftUI

struct MtsPresetDialogHost: View {
    @Bindable var store: MtsStore
    let request: MtsPresetDialogRequest
    @FocusState private var saveNameFocused: Bool
    @State private var lastClick: (slot: Int, time: Date)?

    private static let cols = 4
    private static let rowsPerCol = MtsPresetLibrary.bankSlots / cols // 32
    private static let visualOrder: [Int] = (0..<(rowsPerCol * cols)).map {
        ($0 % cols) * rowsPerCol + ($0 / cols)
    }

    private var isSave: Bool { request.isSaveMode }

    private var canConfirmSave: Bool {
        guard let target = store.presetDialogTargetSlot,
              target >= 0, target < MtsPresetLibrary.bankSlots,
              store.currentDialogBank?.readOnly == false else { return false }
        return !store.presetDialogSaveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var targetOccupied: Bool {
        guard let t = store.presetDialogTargetSlot, t >= 0, t < store.presetDialogSlots.count else {
            return false
        }
        return !store.presetDialogSlots[t].isEmpty
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.75)
                .onTapGesture { store.closePresetDialog() }

            VStack(spacing: 6) {
                header
                bodyPanels
            }
            .padding(6)
            .frame(width: MtsL.canvas.width * 0.94, height: MtsL.canvas.height * 0.92)
            .background(MtsTheme.panelBg)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
        }
        .onAppear {
            if isSave {
                DispatchQueue.main.async { saveNameFocused = true }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(isSave ? "SAVE PRESET" : "LOAD PRESET")
                .font(.system(size: 10.5, weight: .bold))
                .kerning(1.2)
                .foregroundStyle(MtsTheme.dialogText)

            if isSave {
                TextField("Preset name", text: $store.presetDialogSaveName)
                    .textFieldStyle(.plain)
                    .focused($saveNameFocused)
                    .onSubmit { if canConfirmSave { store.confirmPresetSave() } }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(MtsTheme.dialogText)
                    .padding(.horizontal, 8)
                    .frame(width: 210, height: 24)
                    .background(MtsTheme.dialogFieldBg)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }

            if let notice = store.presetDialogNotice {
                Text(notice)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(MtsTheme.accent)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if isSave {
                let lbl: String = {
                    guard let t = store.presetDialogTargetSlot else { return "Save" }
                    return targetOccupied
                        ? String(format: "Overwrite %03d", t + 1)
                        : String(format: "Save to %03d", t + 1)
                }()
                Button { store.confirmPresetSave() } label: {
                    Text(lbl)
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(targetOccupied ? Color(hex: 0xF4EDED) : MtsTheme.accentText)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(targetOccupied ? Color(hex: 0x9C3E3B) : MtsTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(MtsInstantButtonStyle())
                .opacity(canConfirmSave ? 1 : 0.45)
                .allowsHitTesting(canConfirmSave)
            }

            Button { store.closePresetDialog() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                    Text("close").font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(MtsTheme.dialogMutedText)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(MtsTheme.buttonBg)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .buttonStyle(MtsInstantButtonStyle())
        }
        .frame(height: 28)
        .padding(.horizontal, 6)
    }

    private var bodyPanels: some View {
        HStack(spacing: 0) {
            foldersPanel
                .frame(width: 158)
            slotsPanel
        }
        .background(MtsTheme.bg)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(MtsTheme.panelBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var foldersPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Text("BANKS")
                    .font(.system(size: 9.8, weight: .bold))
                    .kerning(0.8)
                    .foregroundStyle(MtsTheme.dialogText)
                Button { store.refreshPresetDialog() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(MtsTheme.dialogMutedText)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(MtsInstantButtonStyle())
                Spacer()
                Button {
                    store.newFolderDialog = MtsNewFolderRequest()
                } label: {
                    Text("NEW")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(MtsTheme.dialogMutedText)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(MtsTheme.buttonBg)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                }
                .buttonStyle(MtsInstantButtonStyle())
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.black.opacity(0.3))
            .overlay(alignment: .bottom) {
                Rectangle().fill(MtsTheme.gridLine).frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 1) {
                    ForEach(store.presetBanks) { bank in
                        let selected = store.presetDialogBankID == bank.id
                        let locked = isSave && bank.readOnly
                        HStack(spacing: 4) {
                            Text(bank.name)
                                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 2)
                            Text("\(bank.count)")
                                .font(.system(size: 9.5))
                                .monospacedDigit()
                                .opacity(0.65)
                        }
                        .foregroundStyle(selected ? MtsTheme.accentText : MtsTheme.dialogText)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 20)
                        .background(selected ? MtsTheme.accent : Color.clear)
                        .opacity(locked ? 0.35 : 1.0)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !locked else { return }
                            store.selectPresetDialogBank(bank.id)
                        }
                        .mtsLibraryContextMenu(
                            enabled: !locked,
                            revealURL: bank.readOnly ? nil : bank.directoryURL,
                            deleteTitle: "Delete bank…",
                            onDelete: bank.deletable ? { store.requestDeleteBank(bank) } : nil
                        )
                    }
                }
                .padding(.vertical, 3)
            }
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(MtsTheme.gridLine).frame(width: 1)
        }
    }

    private var slotsPanel: some View {
        let bank = store.currentDialogBank
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(bank?.name ?? "PRESETS")
                    .font(.system(size: 9.8, weight: .bold))
                    .kerning(0.8)
                    .foregroundStyle(MtsTheme.dialogText)
                if let bank {
                    Text("\(bank.count)/\(MtsPresetLibrary.bankSlots)")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(MtsTheme.muted)
                }
                Spacer()
                if let bank, !bank.readOnly {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([bank.directoryURL])
                    } label: {
                        Text("Show in Finder")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(MtsTheme.dialogMutedText)
                    }
                    .buttonStyle(MtsInstantButtonStyle())
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.black.opacity(0.3))
            .overlay(alignment: .bottom) {
                Rectangle().fill(MtsTheme.gridLine).frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: Self.cols),
                    spacing: 2
                ) {
                    ForEach(Self.visualOrder, id: \.self) { idx in
                        if idx < store.presetDialogSlots.count {
                            slotCell(store.presetDialogSlots[idx], bank: bank)
                        }
                    }
                }
                .padding(5)
            }
        }
    }

    private func slotCell(_ slot: MtsPresetSlot, bank: MtsPresetBank?) -> some View {
        let isCurrent = !isSave && bank?.id == store.currentPresetBankID && store.currentPresetSlot == slot.id
        let isTarget = isSave && store.presetDialogTargetSlot == slot.id
        let highlighted = isCurrent || isTarget
        return HStack(spacing: 4) {
            Text(String(format: "%03d", slot.id + 1))
                .font(.system(size: 8.8, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(highlighted ? MtsTheme.accentText.opacity(0.75) : MtsTheme.muted)
            Text(slot.isEmpty ? "—" : slot.name)
                .font(.system(size: 10, weight: highlighted ? .semibold : .regular))
                .foregroundStyle(
                    highlighted
                        ? MtsTheme.accentText
                        : (slot.isEmpty ? MtsTheme.muted.opacity(0.35) : MtsTheme.dialogText)
                )
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(height: 18)
        .background(highlighted ? MtsTheme.accent : Color.white.opacity(slot.isEmpty ? 0.015 : 0.04))
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .contentShape(Rectangle())
        .onTapGesture {
            if isSave {
                store.presetDialogTargetSlot = slot.id
                if !slot.isEmpty {
                    store.presetDialogSaveName = slot.name
                }
            } else if !slot.isEmpty, let bank {
                let now = Date()
                let isDouble = lastClick?.slot == slot.id && now.timeIntervalSince(lastClick!.time) < 0.35
                lastClick = (slot.id, now)
                store.loadPreset(from: slot, in: bank, closeAfter: isDouble)
            }
        }
        .mtsLibraryContextMenu(
            enabled: !isSave,
            revealURL: (bank?.readOnly == false && !slot.isEmpty) ? slot.fileURL : nil,
            deleteTitle: "Delete",
            onDelete: (bank?.readOnly == false && !slot.isEmpty) ? { store.deletePresetSlot(slot.id) } : nil
        )
    }
}

private extension View {
    @ViewBuilder
    func mtsLibraryContextMenu(
        enabled: Bool,
        revealURL: URL?,
        deleteTitle: String,
        onDelete: (() -> Void)?
    ) -> some View {
        if enabled, revealURL != nil || onDelete != nil {
            contextMenu {
                if let url = revealURL {
                    Button("Show in Finder") {
                        let fm = FileManager.default
                        if !fm.fileExists(atPath: url.path) {
                            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
                        }
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                if let onDelete {
                    if revealURL != nil { Divider() }
                    Button(deleteTitle) { onDelete() }
                }
            }
        } else {
            self
        }
    }
}

struct MtsDeleteBankDialog: View {
    @Bindable var store: MtsStore
    let request: MtsDeleteBankRequest

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).onTapGesture { store.deleteBankDialog = nil }
            MtsModalPanel(width: 320) {
                MtsModalHeader(title: "Delete Bank") { store.deleteBankDialog = nil }
                Text("Move bank \"\(request.bank.name)\" (\(request.bank.count) preset\(request.bank.count == 1 ? "" : "s")) to the Trash?")
                    .font(.system(size: 11.5))
                    .foregroundStyle(MtsTheme.dialogText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Spacer()
                    MtsModalButton(title: "Cancel") { store.deleteBankDialog = nil }
                    MtsModalButton(title: "Delete", accent: true) { store.confirmDeleteBank() }
                }
            }
        }
    }
}

struct MtsNewFolderDialog: View {
    @Bindable var store: MtsStore
    let request: MtsNewFolderRequest
    @FocusState private var focused: Bool

    private var nameBinding: Binding<String> {
        Binding(
            get: { store.newFolderDialog?.name ?? request.name },
            set: { store.newFolderDialog?.name = $0 }
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).onTapGesture { store.newFolderDialog = nil }
            MtsModalPanel(width: 300) {
                MtsModalHeader(title: "New Bank Folder") { store.newFolderDialog = nil }
                TextField("Bank name", text: nameBinding)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { store.confirmCreateFolder() }
                    .font(.system(size: 12))
                    .foregroundStyle(MtsTheme.dialogText)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(MtsTheme.dialogFieldBg)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(MtsTheme.dialogBorder, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                HStack(spacing: 10) {
                    Spacer()
                    MtsModalButton(title: "Cancel") { store.newFolderDialog = nil }
                    MtsModalButton(title: "Create", accent: true,
                                   enabled: !nameBinding.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty) {
                        store.confirmCreateFolder()
                    }
                }
            }
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
