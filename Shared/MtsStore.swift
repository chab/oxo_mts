import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Swift model mirroring MtsCore/MtsDocument.hpp

enum MtsPlayMode: String, Codable, CaseIterable {
    case yes
    case no
    case left
    case right

    var intValue: Int32 {
        switch self {
        case .yes: return 0
        case .no: return 1
        case .left: return 2
        case .right: return 3
        }
    }

    var next: MtsPlayMode {
        switch self {
        case .yes: return .no
        case .no: return .left
        case .left: return .right
        case .right: return .yes
        }
    }

    var previous: MtsPlayMode {
        switch self {
        case .yes: return .right
        case .no: return .yes
        case .left: return .no
        case .right: return .left
        }
    }

    var label: String {
        switch self {
        case .yes: return "Play"
        case .no: return "Mute"
        case .left: return "Left"
        case .right: return "Right"
        }
    }

    var symbolName: String {
        switch self {
        case .yes: return "checkmark"
        case .no: return "xmark"
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        }
    }
}

struct MtsNoteTuning: Codable, Equatable {
    var fine: Int = 0
    var coarse: Int = 0
    var octave: Int = 0
    var play: MtsPlayMode = .yes
    var slide: Bool = false

    enum CodingKeys: String, CodingKey {
        case fine, coarse, octave, play, slide
    }

    init(fine: Int = 0, coarse: Int = 0, octave: Int = 0, play: MtsPlayMode = .yes, slide: Bool = false) {
        self.fine = fine
        self.coarse = coarse
        self.octave = octave
        self.play = play
        self.slide = slide
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fine = try c.decodeIfPresent(Int.self, forKey: .fine) ?? 0
        coarse = try c.decodeIfPresent(Int.self, forKey: .coarse) ?? 0
        octave = try c.decodeIfPresent(Int.self, forKey: .octave) ?? 0
        play = try c.decodeIfPresent(MtsPlayMode.self, forKey: .play) ?? .yes
        slide = try c.decodeIfPresent(Bool.self, forKey: .slide) ?? false
    }

    var isDefault: Bool {
        fine == 0 && coarse == 0 && octave == 0 && play == .yes && !slide
    }

    mutating func resetKnobs() {
        fine = 0
        coarse = 0
        octave = 0
    }

    mutating func resetAll() {
        resetKnobs()
        play = .yes
        slide = false
    }
}

struct MtsScene: Codable, Equatable {
    var name: String = ""
    var notes: [MtsNoteTuning] = Array(repeating: MtsNoteTuning(), count: 12)

    var isDefaultTuning: Bool {
        notes.allSatisfy(\.isDefault)
    }

    mutating func resetKnobs() {
        for i in notes.indices { notes[i].resetKnobs() }
    }

    mutating func resetAll() {
        for i in notes.indices { notes[i].resetAll() }
    }

    mutating func rotateLeft() {
        guard notes.count == 12 else { return }
        let first = notes.removeFirst()
        notes.append(first)
    }

    mutating func rotateRight() {
        guard notes.count == 12 else { return }
        let last = notes.removeLast()
        notes.insert(last, at: 0)
    }
}

struct MtsPreset: Codable, Equatable {
    var format: String = "oxo_mts_preset"
    var version: Int = 1
    var name: String = "Init"
    var masterTuneDeciHz: Int = 4400
    var slideTimeMs: Int = 250
    var activeScene: Int = 0
    var launchGridSixteenths: Int = 16
    var bypass: Bool = false
    var midiSceneTrigger: Int = 0
    var scenes: [MtsScene] = Array(repeating: MtsScene(), count: 8)

    enum CodingKeys: String, CodingKey {
        case format, version, name
        case masterTuneDeciHz = "master_tune_deci_hz"
        case slideTimeMs = "slide_time_ms"
        case activeScene = "active_scene"
        case launchGridSixteenths = "launch_grid_sixteenths"
        case bypass
        case midiSceneTrigger = "midi_scene_trigger"
        case scenes
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? "oxo_mts_preset"
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Init"
        masterTuneDeciHz = try c.decodeIfPresent(Int.self, forKey: .masterTuneDeciHz) ?? 4400
        slideTimeMs = (try c.decodeIfPresent(Int.self, forKey: .slideTimeMs) ?? 250).clamped(to: 0...4000)
        activeScene = (try c.decodeIfPresent(Int.self, forKey: .activeScene) ?? 0).clamped(to: 0...7)
        launchGridSixteenths = try c.decodeIfPresent(Int.self, forKey: .launchGridSixteenths) ?? 16
        bypass = try c.decodeIfPresent(Bool.self, forKey: .bypass) ?? false
        midiSceneTrigger = try c.decodeIfPresent(Int.self, forKey: .midiSceneTrigger) ?? 0
        let decodedScenes = try c.decodeIfPresent([MtsScene].self, forKey: .scenes) ?? []
        var padded = Array(repeating: MtsScene(), count: 8)
        for i in 0..<min(decodedScenes.count, 8) {
            padded[i] = decodedScenes[i]
        }
        scenes = padded
    }

    static func defaultSceneName(_ index: Int) -> String {
        "Scene \(index + 1)"
    }

    func sceneLabel(_ index: Int) -> String {
        guard index >= 0, index < scenes.count else { return "" }
        let trimmed = scenes[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultSceneName(index) : trimmed
    }
}

// MARK: - 128-slot Preset Library (Oxo Simple bank convention)

struct MtsPresetBank: Identifiable, Equatable {
    let id: String
    let name: String
    let directoryURL: URL
    let readOnly: Bool
    var count: Int

    var deletable: Bool {
        !readOnly && name.caseInsensitiveCompare("User") != .orderedSame
    }
}

struct MtsPresetSlot: Identifiable, Equatable {
    let id: Int // 0..<128
    var name: String
    var fileURL: URL?

    var isEmpty: Bool { fileURL == nil }
}

enum MtsPresetLibrary {
    static let bankSlots = 128
    static let fileExtension = "oxm"

    static var userPresetsRootURL: URL {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        let dir = music
            .appendingPathComponent("Oxo Music", isDirectory: true)
            .appendingPathComponent("Oxo MTS", isDirectory: true)
            .appendingPathComponent("Presets", isDirectory: true)
        let userDir = dir.appendingPathComponent("User", isDirectory: true)
        if !FileManager.default.fileExists(atPath: userDir.path) {
            try? FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var factoryPresetsRootURL: URL? {
        let bundle = Bundle(for: MtsStore.self)
        guard let res = bundle.resourceURL else { return nil }
        let url = res.appendingPathComponent("Factory", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func banks() -> [MtsPresetBank] {
        var result: [MtsPresetBank] = []

        if let factoryRoot = factoryPresetsRootURL {
            let dirs = subDirectories(in: factoryRoot)
            for dir in dirs {
                let name = dir.lastPathComponent
                let count = scanSlots(in: dir).filter { !$0.isEmpty }.count
                result.append(MtsPresetBank(
                    id: "factory:\(name)",
                    name: name,
                    directoryURL: dir,
                    readOnly: true,
                    count: count
                ))
            }
        }

        let userRoot = userPresetsRootURL
        let userDirs = subDirectories(in: userRoot)
        for dir in userDirs {
            let name = dir.lastPathComponent
            let count = scanSlots(in: dir).filter { !$0.isEmpty }.count
            result.append(MtsPresetBank(
                id: "user:\(name)",
                name: name,
                directoryURL: dir,
                readOnly: false,
                count: count
            ))
        }
        return result
    }

    private static func subDirectories(in root: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func scanSlots(in dir: URL) -> [MtsPresetSlot] {
        var slots = (0..<bankSlots).map { MtsPresetSlot(id: $0, name: "", fileURL: nil) }
        let urls = ((try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? [])
            .filter { $0.pathExtension.lowercased() == fileExtension }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        var unnumbered: [(name: String, url: URL)] = []
        for url in urls {
            let stem = url.deletingPathExtension().lastPathComponent
            if let (slotIdx, displayName) = parseNumberedStem(stem),
               slotIdx >= 0, slotIdx < bankSlots, slots[slotIdx].isEmpty {
                slots[slotIdx] = MtsPresetSlot(id: slotIdx, name: displayName, fileURL: url)
            } else {
                unnumbered.append((stem, url))
            }
        }
        for item in unnumbered {
            if let free = slots.firstIndex(where: \.isEmpty) {
                slots[free] = MtsPresetSlot(id: free, name: item.name, fileURL: item.url)
            }
        }
        return slots
    }

    private static func parseNumberedStem(_ stem: String) -> (Int, String)? {
        guard stem.count >= 5 else { return nil }
        let prefix = stem.prefix(3)
        let sepIdx = stem.index(stem.startIndex, offsetBy: 3)
        guard stem[sepIdx] == "_", let num = Int(prefix), num >= 1, num <= bankSlots else {
            return nil
        }
        let name = String(stem[stem.index(after: sepIdx)...])
        return (num - 1, name.isEmpty ? "Preset \(num)" : name)
    }

    static func sanitizedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|")
        let cleaned = trimmed.unicodeScalars.map { forbidden.contains($0) ? "_" : String($0) }.joined()
        return String(cleaned.prefix(32))
    }

    static func slotFileName(slot: Int, name: String) -> String {
        String(format: "%03d_%@.%@", slot + 1, sanitizedName(name), fileExtension)
    }

    @discardableResult
    static func save(slot: Int, name: String, in bank: MtsPresetBank, data: Data) -> Bool {
        guard !bank.readOnly, slot >= 0, slot < bankSlots else { return false }
        let clean = sanitizedName(name)
        guard !clean.isEmpty else { return false }
        let current = scanSlots(in: bank.directoryURL)
        let existing = current[slot].fileURL
        let target = bank.directoryURL.appendingPathComponent(slotFileName(slot: slot, name: clean))
        do {
            try FileManager.default.createDirectory(at: bank.directoryURL, withIntermediateDirectories: true)
            if let existing, existing.lastPathComponent != target.lastPathComponent,
               existing.lastPathComponent.caseInsensitiveCompare(target.lastPathComponent) == .orderedSame {
                try? FileManager.default.removeItem(at: existing)
            }
            try data.write(to: target, options: .atomic)
            if let existing, existing.lastPathComponent != target.lastPathComponent {
                try? FileManager.default.removeItem(at: existing)
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func delete(slot: Int, in bank: MtsPresetBank) -> Bool {
        guard !bank.readOnly, slot >= 0, slot < bankSlots else { return false }
        let current = scanSlots(in: bank.directoryURL)
        guard let url = current[slot].fileURL else { return false }
        if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
            return true
        }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    @discardableResult
    static func createFolder(named rawName: String) -> Bool {
        let name = sanitizedName(rawName)
        guard !name.isEmpty else { return false }
        let url = userPresetsRootURL.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: url.path) else { return false }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func deleteBank(_ bank: MtsPresetBank) -> Bool {
        guard bank.deletable else { return false }
        if (try? FileManager.default.trashItem(at: bank.directoryURL, resultingItemURL: nil)) != nil {
            return true
        }
        return (try? FileManager.default.removeItem(at: bank.directoryURL)) != nil
    }
}

// MARK: - Dialog request types

struct MtsSceneEditorRequest: Identifiable {
    let id = UUID()
    let sceneIndex: Int
    var name: String
    var resetKnobs: Bool = false
}

struct MtsPresetDialogRequest: Identifiable {
    let id = UUID()
    var isSaveMode: Bool
}

struct MtsNewFolderRequest: Identifiable {
    let id = UUID()
    var name: String = ""
}

struct MtsDeleteBankRequest: Identifiable {
    let id = UUID()
    let bank: MtsPresetBank
}

struct MtsStatusDialogRequest: Identifiable {
    let id = UUID()
}

struct MtsLastChangedInfo: Equatable {
    let name: String
    let value: String
}

// MARK: - Main Store

@Observable
@MainActor
final class MtsStore {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let noteIsBlack = [false, true, false, true, false, false, true, false, true, false, true, false]
    static let launchGrids = [0, 4, 8, 16, 32, 64]
    static let sceneClipboardType = NSPasteboard.PasteboardType("com.oxo.music.mts_scene")

    var preset = MtsPreset()
    var pendingScene: Int = -1
    var launchProgress: Double = 0
    var masterStatus: Int = 0
    var numClients: Int = 0
    var shouldUpdateLibrary: Bool = false
    var midiPitchClassMask: UInt32 = 0

    // UI transient state
    var lastChanged: MtsLastChangedInfo?
    var noticeText: String?
    var dropdown: MtsDropdownRequest?
    var sceneEditor: MtsSceneEditorRequest?
    var presetDialog: MtsPresetDialogRequest?
    var newFolderDialog: MtsNewFolderRequest?
    var deleteBankDialog: MtsDeleteBankRequest?
    var statusDialog: MtsStatusDialogRequest?

    // Scene drag state
    var sceneDragSource: Int?
    var sceneDropTarget: Int?

    // Preset browser state
    var currentPresetBankID: String = ""
    var currentPresetSlot: Int? = nil
    var presetBanks: [MtsPresetBank] = []
    var presetDialogBankID: String = ""
    var presetDialogSlots: [MtsPresetSlot] = []
    var presetDialogTargetSlot: Int? = nil
    var presetDialogSaveName: String = ""
    var presetDialogNotice: String? = nil

    // Undo / Redo
    @ObservationIgnored private var undoStack: [MtsPreset] = []
    @ObservationIgnored private var redoStack: [MtsPreset] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    @ObservationIgnored private var hooks: OxoMtsVst3Hooks?
    @ObservationIgnored private var lastSeenGeneration: UInt64 = 0
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var lastChangedClearWork: DispatchWorkItem?
    @ObservationIgnored private var noticeClearWork: DispatchWorkItem?
    @ObservationIgnored private var isApplyingFromEngine = false
    @ObservationIgnored private var optionDragStartValues: [Int] = []

    let wheelGate = MtsWheelGate()

    var activeScene: MtsScene {
        let idx = preset.activeScene.clamped(to: 0...7)
        return preset.scenes[idx]
    }

    static func launchGridLabel(_ sixteenths: Int) -> String {
        switch sixteenths {
        case 0: return "Now"
        case 4: return "1 beat"
        case 8: return "2 beats"
        case 16: return "1 bar"
        case 32: return "2 bars"
        case 64: return "4 bars"
        default: return "\(sixteenths)/16"
        }
    }

    static func midiTriggerLabel(_ mode: Int) -> String {
        switch mode {
        case 1: return "Notes C0–G0"
        case 2: return "Notes C1–G1"
        case 3: return "Notes C2–G2"
        default: return "Off"
        }
    }

    static func formatMasterTune(_ deciHz: Int) -> String {
        let hz = Double(deciHz) / 10.0
        let cents = 1200.0 * log2(hz / 440.0)
        if abs(cents) < 0.05 {
            return String(format: "%.1f Hz", hz)
        }
        return String(format: "%.1f Hz (%+.1f ct)", hz, cents)
    }

    static func formatSigned(_ v: Int, unit: String) -> String {
        if v == 0 { return "0 \(unit)" }
        return String(format: "%+d %@", v, unit)
    }

    // MARK: - Engine wiring

    func attach(hooks: OxoMtsVst3Hooks) {
        self.hooks = hooks
        pullPresetFromEngine()
        pollRuntime()
        startPolling()
    }

    func detach() {
        pollTimer?.invalidate()
        pollTimer = nil
        lastChangedClearWork?.cancel()
        noticeClearWork?.cancel()
        hooks = nil
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollRuntime()
            }
        }
        if let pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }
    }

    private func pollRuntime() {
        guard let hooks, let fn = hooks.getRuntimeSnapshot else { return }
        var snap = OxoMtsRuntimeSnapshot()
        fn(hooks.context, &snap)

        if snap.stateGeneration != lastSeenGeneration {
            lastSeenGeneration = snap.stateGeneration
            pullPresetFromEngine()
        }
        let nextPending = Int(snap.pendingScene)
        if pendingScene != nextPending { pendingScene = nextPending }
        if nextPending >= 0 {
            if abs(launchProgress - snap.launchProgress) > 0.004 {
                launchProgress = snap.launchProgress
            }
        } else if launchProgress != 0 {
            launchProgress = 0
        }
        if masterStatus != Int(snap.masterStatus) { masterStatus = Int(snap.masterStatus) }
        if numClients != Int(snap.numClients) { numClients = Int(snap.numClients) }
        let upd = snap.shouldUpdateLibrary != 0
        if shouldUpdateLibrary != upd { shouldUpdateLibrary = upd }
        if midiPitchClassMask != snap.midiPitchClassMask { midiPitchClassMask = snap.midiPitchClassMask }
    }

    private func pullPresetFromEngine() {
        guard let hooks, let copyFn = hooks.copyPresetJson, let freeFn = hooks.freeString else { return }
        guard let cStr = copyFn(hooks.context) else { return }
        defer { freeFn(cStr) }
        let str = String(cString: cStr)
        guard let data = str.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(MtsPreset.self, from: data) else { return }
        isApplyingFromEngine = true
        preset = decoded
        isApplyingFromEngine = false
    }

    private func pushFullPresetToEngine() {
        guard !isApplyingFromEngine, let hooks, let applyFn = hooks.applyPresetJson else { return }
        guard let data = try? JSONEncoder().encode(preset),
              let str = String(data: data, encoding: .utf8) else { return }
        _ = str.withCString { applyFn(hooks.context, $0) }
        var snap = OxoMtsRuntimeSnapshot()
        hooks.getRuntimeSnapshot?(hooks.context, &snap)
        lastSeenGeneration = snap.stateGeneration
    }

    // MARK: - Readout & Notices

    func showReadout(_ name: String, _ value: String) {
        lastChanged = MtsLastChangedInfo(name: name, value: value)
        lastChangedClearWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.lastChanged = nil
        }
        lastChangedClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func showNotice(_ text: String) {
        noticeText = text
        noticeClearWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.noticeText = nil
        }
        noticeClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    // MARK: - Undo / Redo

    func beginUndoableEdit() {
        if undoStack.last != preset {
            undoStack.append(preset)
            if undoStack.count > 64 { undoStack.removeFirst() }
            redoStack.removeAll()
        }
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(preset)
        preset = prev
        pushFullPresetToEngine()
        showReadout("UNDO", "Restored")
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(preset)
        preset = next
        pushFullPresetToEngine()
        showReadout("REDO", "Applied")
    }

    // MARK: - Parameter edits

    func setNoteFine(_ pc: Int, _ fine: Int) {
        let clamped = fine.clamped(to: -100...100)
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].notes[pc].fine = clamped
        hooks?.setNoteFine?(hooks?.context, Int32(pc), Int32(clamped))
        syncGenerationAfterDirectEdit()
        showReadout("\(Self.noteNames[pc]) FINE", Self.formatSigned(clamped, unit: "ct"))
    }

    func setNoteCoarse(_ pc: Int, _ coarse: Int) {
        let clamped = coarse.clamped(to: -12...12)
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].notes[pc].coarse = clamped
        hooks?.setNoteCoarse?(hooks?.context, Int32(pc), Int32(clamped))
        syncGenerationAfterDirectEdit()
        showReadout("\(Self.noteNames[pc]) COARSE", Self.formatSigned(clamped, unit: "st"))
    }

    func setNoteOctave(_ pc: Int, _ octave: Int) {
        let clamped = octave.clamped(to: -2...2)
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].notes[pc].octave = clamped
        hooks?.setNoteOctave?(hooks?.context, Int32(pc), Int32(clamped))
        syncGenerationAfterDirectEdit()
        showReadout("\(Self.noteNames[pc]) OCTAVE", Self.formatSigned(clamped, unit: "oct"))
    }

    enum MtsKnobRow {
        case octave
        case coarse
        case fine

        var range: ClosedRange<Int> {
            switch self {
            case .octave: return -2...2
            case .coarse: return -12...12
            case .fine: return -100...100
            }
        }

        var label: String {
            switch self {
            case .octave: return "ALL OCTAVE"
            case .coarse: return "ALL COARSE"
            case .fine: return "ALL FINE"
            }
        }

        var unit: String {
            switch self {
            case .octave: return "oct"
            case .coarse: return "st"
            case .fine: return "ct"
            }
        }
    }

    func beginOptionRowDrag(_ row: MtsKnobRow) {
        let notes = activeScene.notes
        optionDragStartValues = notes.map { n in
            switch row {
            case .octave: return n.octave
            case .coarse: return n.coarse
            case .fine: return n.fine
            }
        }
        showReadout(row.label, "±0 \(row.unit)")
    }

    func applyOptionRowDragDelta(_ row: MtsKnobRow, delta: Int) {
        guard optionDragStartValues.count == 12 else { return }
        let idx = preset.activeScene.clamped(to: 0...7)
        let r = row.range
        for pc in 0..<12 {
            let v = (optionDragStartValues[pc] + delta).clamped(to: r)
            switch row {
            case .octave: preset.scenes[idx].notes[pc].octave = v
            case .coarse: preset.scenes[idx].notes[pc].coarse = v
            case .fine: preset.scenes[idx].notes[pc].fine = v
            }
        }
        pushFullPresetToEngine()
        showReadout(row.label, Self.formatSigned(delta, unit: row.unit))
    }

    func applyOptionRowWheelDelta(_ row: MtsKnobRow, delta: Int) {
        let idx = preset.activeScene.clamped(to: 0...7)
        let r = row.range
        for pc in 0..<12 {
            switch row {
            case .octave:
                preset.scenes[idx].notes[pc].octave = (preset.scenes[idx].notes[pc].octave + delta).clamped(to: r)
            case .coarse:
                preset.scenes[idx].notes[pc].coarse = (preset.scenes[idx].notes[pc].coarse + delta).clamped(to: r)
            case .fine:
                preset.scenes[idx].notes[pc].fine = (preset.scenes[idx].notes[pc].fine + delta).clamped(to: r)
            }
        }
        pushFullPresetToEngine()
        showReadout(row.label, Self.formatSigned(delta, unit: row.unit))
    }

    func resetRow(_ row: MtsKnobRow) {
        let idx = preset.activeScene.clamped(to: 0...7)
        for pc in 0..<12 {
            switch row {
            case .octave: preset.scenes[idx].notes[pc].octave = 0
            case .coarse: preset.scenes[idx].notes[pc].coarse = 0
            case .fine: preset.scenes[idx].notes[pc].fine = 0
            }
        }
        pushFullPresetToEngine()
        showReadout(row.label, "Reset 0")
    }

    func setAllNotesPlay(_ mode: MtsPlayMode) {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        for pc in 0..<12 {
            preset.scenes[idx].notes[pc].play = mode
        }
        pushFullPresetToEngine()
        showReadout("ALL PLAY", mode.label)
    }

    func setAllNotesSlide(_ slide: Bool) {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        for pc in 0..<12 {
            preset.scenes[idx].notes[pc].slide = slide
        }
        pushFullPresetToEngine()
        showReadout("ALL SLIDE", slide ? "On" : "Off")
    }

    func setNotePlay(_ pc: Int, _ mode: MtsPlayMode) {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].notes[pc].play = mode
        hooks?.setNotePlay?(hooks?.context, Int32(pc), mode.intValue)
        syncGenerationAfterDirectEdit()
        showReadout("\(Self.noteNames[pc]) PLAY", resolvedPlayDescription(pc: pc, mode: mode))
    }

    func setNoteSlide(_ pc: Int, _ slide: Bool) {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].notes[pc].slide = slide
        hooks?.setNoteSlide?(hooks?.context, Int32(pc), slide ? 1 : 0)
        syncGenerationAfterDirectEdit()
        showReadout("\(Self.noteNames[pc]) SLIDE", slide ? "On" : "Off")
    }

    func toggleAllNoteSlides() {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        let enableAll = !preset.scenes[idx].notes.allSatisfy(\.slide)
        for pc in 0..<12 {
            preset.scenes[idx].notes[pc].slide = enableAll
            hooks?.setNoteSlide?(hooks?.context, Int32(pc), enableAll ? 1 : 0)
        }
        syncGenerationAfterDirectEdit()
        showReadout("SLIDE ALL", enableAll ? "On" : "Off")
    }

    func resolvedPlayDescription(pc: Int, mode: MtsPlayMode) -> String {
        switch mode {
        case .yes: return "Play"
        case .no: return "Mute"
        case .left:
            if let t = nearestActiveNote(from: pc, step: -1) {
                return "Left -> \(Self.noteNames[t])"
            }
            return "Left (none)"
        case .right:
            if let t = nearestActiveNote(from: pc, step: 1) {
                return "Right -> \(Self.noteNames[t])"
            }
            return "Right (none)"
        }
    }

    private func nearestActiveNote(from pc: Int, step: Int) -> Int? {
        let notes = activeScene.notes
        for d in 1...12 {
            let cand = (pc + step * d + 12) % 12
            if notes[cand].play == .yes { return cand }
        }
        return nil
    }

    func setMasterTune(_ deciHz: Int) {
        let clamped = deciHz.clamped(to: 4150...4650)
        preset.masterTuneDeciHz = clamped
        hooks?.setMasterTune?(hooks?.context, Int32(clamped))
        syncGenerationAfterDirectEdit()
        showReadout("MASTER TUNE", Self.formatMasterTune(clamped))
    }

    func setSlideTimeMs(_ ms: Int) {
        let clamped = ms.clamped(to: 0...4000)
        preset.slideTimeMs = clamped
        hooks?.setSlideTimeMs?(hooks?.context, Int32(clamped))
        syncGenerationAfterDirectEdit()
        showReadout("SLIDE TIME", Self.formatSlideTime(clamped))
    }

    static func slideTimeStep(forMs ms: Int) -> Int {
        let norm = sqrt(Double(ms.clamped(to: 0...4000)) / 4000.0)
        return Int((norm * 200.0).rounded()).clamped(to: 0...200)
    }

    static func slideTimeMs(forStep step: Int) -> Int {
        let t = Double(step.clamped(to: 0...200)) / 200.0
        return Int((4000.0 * t * t).rounded()).clamped(to: 0...4000)
    }

    static func formatSlideTime(_ ms: Int) -> String {
        if ms < 1000 {
            return "\(ms) ms"
        }
        return String(format: "%.2f s", Double(ms) / 1000.0)
    }

    static func formatSlideTimeCompact(_ ms: Int) -> String {
        if ms < 1000 {
            return "\(ms)ms"
        }
        return String(format: "%.1fs", Double(ms) / 1000.0)
    }

    func toggleBypass() {
        beginUndoableEdit()
        preset.bypass.toggle()
        hooks?.setBypass?(hooks?.context, preset.bypass ? 1 : 0)
        syncGenerationAfterDirectEdit()
        showReadout("BYPASS", preset.bypass ? "12-TET ON" : "OFF")
    }

    func setLaunchGrid(_ sixteenths: Int) {
        preset.launchGridSixteenths = sixteenths
        hooks?.setLaunchGrid?(hooks?.context, Int32(sixteenths))
        syncGenerationAfterDirectEdit()
        showReadout("LAUNCH", Self.launchGridLabel(sixteenths))
    }

    func setMidiSceneTrigger(_ mode: Int) {
        preset.midiSceneTrigger = mode
        hooks?.setMidiSceneTrigger?(hooks?.context, Int32(mode))
        syncGenerationAfterDirectEdit()
        showReadout("MIDI TRIGGER", Self.midiTriggerLabel(mode))
    }

    func rotateActiveSceneLeft() {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].rotateLeft()
        pushFullPresetToEngine()
        showReadout("ROTATE", "Left (-1 st)")
    }

    func rotateActiveSceneRight() {
        beginUndoableEdit()
        let idx = preset.activeScene.clamped(to: 0...7)
        preset.scenes[idx].rotateRight()
        pushFullPresetToEngine()
        showReadout("ROTATE", "Right (+1 st)")
    }

    private func syncGenerationAfterDirectEdit() {
        guard let hooks, let fn = hooks.getRuntimeSnapshot else { return }
        var snap = OxoMtsRuntimeSnapshot()
        fn(hooks.context, &snap)
        lastSeenGeneration = snap.stateGeneration
    }

    // MARK: - Scenes

    func tapScene(_ index: Int) {
        guard index >= 0, index < 8 else { return }
        if let hooks, let req = hooks.requestScene {
            req(hooks.context, Int32(index))
            pollRuntime()
        } else {
            preset.activeScene = index
        }
        showReadout("SCENE", preset.sceneLabel(index))
    }

    func dropScene(_ source: Int, onto target: Int, copy: Bool) {
        guard source != target, (0..<8).contains(source), (0..<8).contains(target) else { return }
        beginUndoableEdit()
        if copy {
            preset.scenes[target] = preset.scenes[source]
            showReadout("COPY SCENE", "\(source + 1) -> \(target + 1)")
        } else {
            preset.scenes.swapAt(source, target)
            showReadout("SWAP SCENE", "\(source + 1) <-> \(target + 1)")
        }
        pushFullPresetToEngine()
    }

    func openSceneEditor(_ index: Int) {
        guard (0..<8).contains(index) else { return }
        sceneEditor = MtsSceneEditorRequest(
            sceneIndex: index,
            name: preset.scenes[index].name,
            resetKnobs: false
        )
    }

    func confirmSceneEditor() {
        guard let req = sceneEditor else { return }
        sceneEditor = nil
        beginUndoableEdit()
        let trimmed = req.name.trimmingCharacters(in: .whitespacesAndNewlines)
        preset.scenes[req.sceneIndex].name = String(trimmed.prefix(24))
        if req.resetKnobs {
            preset.scenes[req.sceneIndex].resetKnobs()
        }
        pushFullPresetToEngine()
        showReadout("SCENE \(req.sceneIndex + 1)", req.resetKnobs ? "Renamed + Reset" : "Renamed")
    }

    func resetScene(_ index: Int) {
        guard (0..<8).contains(index) else { return }
        beginUndoableEdit()
        preset.scenes[index].resetAll()
        pushFullPresetToEngine()
        showReadout("SCENE \(index + 1)", "Reset")
    }

    // MARK: - Scene Clipboard (cross-instance)

    func copySceneToClipboard(_ index: Int) {
        guard (0..<8).contains(index),
              let hooks, let enc = hooks.encodeSceneClipboard, let freeFn = hooks.freeString,
              let cStr = enc(hooks.context, Int32(index)) else { return }
        defer { freeFn(cStr) }
        let json = String(cString: cStr)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(json, forType: Self.sceneClipboardType)
        pb.setString(json, forType: .string)
        showReadout("COPIED", preset.sceneLabel(index))
    }

    var canPasteSceneFromClipboard: Bool {
        let pb = NSPasteboard.general
        if let s = pb.string(forType: Self.sceneClipboardType), s.contains("oxo_mts_scene") {
            return true
        }
        if let s = pb.string(forType: .string), s.contains("oxo_mts_scene") {
            return true
        }
        return false
    }

    func pasteSceneFromClipboard(_ index: Int) {
        guard (0..<8).contains(index), let hooks, let dec = hooks.decodeSceneClipboard else { return }
        let pb = NSPasteboard.general
        guard let json = pb.string(forType: Self.sceneClipboardType) ?? pb.string(forType: .string) else { return }
        beginUndoableEdit()
        let ok = json.withCString { dec(hooks.context, Int32(index), $0) != 0 }
        if ok {
            pullPresetFromEngine()
            syncGenerationAfterDirectEdit()
            showReadout("PASTED", "Scene \(index + 1)")
        } else {
            _ = undoStack.popLast()
            showNotice("Clipboard does not hold a valid Oxo MTS scene")
        }
    }

    // MARK: - Scala .scl + .kbm Import & Export

    func exportScala(sceneIndex: Int) {
        guard (0..<8).contains(sceneIndex),
              let hooks,
              let sclFn = hooks.exportScalaScl,
              let kbmFn = hooks.exportScalaKbm,
              let freeFn = hooks.freeString else { return }
        guard let sclPtr = sclFn(hooks.context, Int32(sceneIndex)),
              let kbmPtr = kbmFn(hooks.context, Int32(sceneIndex)) else { return }
        let sclText = String(cString: sclPtr)
        let kbmText = String(cString: kbmPtr)
        freeFn(sclPtr)
        freeFn(kbmPtr)

        let panel = NSSavePanel()
        panel.title = "Export Scala Tuning (.scl + .kbm)"
        let baseName = MtsPresetLibrary.sanitizedName(preset.sceneLabel(sceneIndex))
        panel.nameFieldStringValue = (baseName.isEmpty ? "scene" : baseName) + ".scl"
        panel.canCreateDirectories = true

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            let sclURL = url.pathExtension.lowercased() == "scl" ? url : url.appendingPathExtension("scl")
            let kbmURL = sclURL.deletingPathExtension().appendingPathExtension("kbm")
            do {
                try sclText.write(to: sclURL, atomically: true, encoding: .utf8)
                try kbmText.write(to: kbmURL, atomically: true, encoding: .utf8)
                Task { @MainActor in
                    self?.showNotice("Exported \(sclURL.lastPathComponent) + .kbm")
                }
            } catch {
                Task { @MainActor in
                    self?.showNotice("Export failed: \(error.localizedDescription)")
                }
            }
        }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: win, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    func importScala(sceneIndex: Int) {
        guard (0..<8).contains(sceneIndex) else { return }
        let panel = NSOpenPanel()
        panel.title = "Import Scala Tuning (.scl and optional .kbm)"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let sclType = UTType(filenameExtension: "scl") ?? .plainText
        let kbmType = UTType(filenameExtension: "kbm") ?? .plainText
        panel.allowedContentTypes = [sclType, kbmType]

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            Task { @MainActor in
                self?.performScalaImport(sceneIndex: sceneIndex, urls: panel.urls)
            }
        }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: win, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    private func performScalaImport(sceneIndex: Int, urls: [URL]) {
        guard let hooks, let importFn = hooks.importScala else { return }
        guard let sclURL = urls.first(where: { $0.pathExtension.lowercased() == "scl" }) else {
            showNotice("Select a .scl file (optionally with its .kbm file)")
            return
        }
        var kbmURL = urls.first(where: { $0.pathExtension.lowercased() == "kbm" })
        if kbmURL == nil {
            let sibling = sclURL.deletingPathExtension().appendingPathExtension("kbm")
            if FileManager.default.fileExists(atPath: sibling.path) {
                kbmURL = sibling
            }
        }
        guard let sclText = try? String(contentsOf: sclURL, encoding: .utf8) else {
            showNotice("Could not read \(sclURL.lastPathComponent)")
            return
        }
        let kbmText = kbmURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }

        beginUndoableEdit()
        var errBuf = [CChar](repeating: 0, count: 256)
        let ok: Bool = sclText.withCString { sclPtr in
            if let kbmText {
                return kbmText.withCString { kbmPtr in
                    importFn(hooks.context, Int32(sceneIndex), sclPtr, kbmPtr, &errBuf, 256) != 0
                }
            } else {
                return importFn(hooks.context, Int32(sceneIndex), sclPtr, nil, &errBuf, 256) != 0
            }
        }
        if ok {
            pullPresetFromEngine()
            syncGenerationAfterDirectEdit()
            let suffix = kbmText != nil ? " + .kbm" : ""
            showNotice("Imported \(sclURL.lastPathComponent)\(suffix)")
        } else {
            _ = undoStack.popLast()
            let err = String(cString: errBuf)
            showNotice(err.isEmpty ? "Scala import failed" : err)
        }
    }

    // MARK: - MTS-ESP Master Actions

    func retryMasterRegister() {
        guard let hooks, let fn = hooks.retryMasterRegister else { return }
        masterStatus = Int(fn(hooks.context))
        showNotice(masterStatus == 1 ? "MTS-ESP Master active" : "Still unable to register as Master")
    }

    func reinitMasterRegister() {
        guard let hooks, let fn = hooks.reinitMasterRegister else { return }
        masterStatus = Int(fn(hooks.context))
        showNotice(masterStatus == 1 ? "Reinitialized MTS-ESP Master" : "Reinitialize did not connect")
    }

    // MARK: - Presets (128-slot banks)

    func initPreset() {
        beginUndoableEdit()
        preset = MtsPreset()
        currentPresetSlot = nil
        pushFullPresetToEngine()
        showReadout("PRESET", "Init")
    }

    func refreshPresetDialog() {
        presetBanks = MtsPresetLibrary.banks()
        if !presetBanks.contains(where: { $0.id == presetDialogBankID }) {
            if presetDialog?.isSaveMode == true,
               let writable = presetBanks.first(where: { !$0.readOnly }) {
                presetDialogBankID = writable.id
            } else {
                presetDialogBankID = presetBanks.first?.id ?? ""
            }
        }
        loadPresetDialogSlots()
    }

    var currentDialogBank: MtsPresetBank? {
        presetBanks.first(where: { $0.id == presetDialogBankID })
    }

    private func loadPresetDialogSlots() {
        guard let bank = currentDialogBank else {
            presetDialogSlots = []
            return
        }
        presetDialogSlots = MtsPresetLibrary.scanSlots(in: bank.directoryURL)
        if presetDialog?.isSaveMode == true {
            if presetDialogBankID == currentPresetBankID, let s = currentPresetSlot, s >= 0, s < 128 {
                presetDialogTargetSlot = s
            } else if let firstEmpty = presetDialogSlots.firstIndex(where: \.isEmpty) {
                presetDialogTargetSlot = firstEmpty
            } else {
                presetDialogTargetSlot = 0
            }
        }
    }

    func openPresetLoadDialog() {
        presetDialogNotice = nil
        presetDialog = MtsPresetDialogRequest(isSaveMode: false)
        if !currentPresetBankID.isEmpty {
            presetDialogBankID = currentPresetBankID
        }
        refreshPresetDialog()
    }

    func openPresetSaveDialog() {
        presetDialogNotice = nil
        presetDialogSaveName = preset.name
        presetDialog = MtsPresetDialogRequest(isSaveMode: true)
        presetBanks = MtsPresetLibrary.banks()
        if let cur = presetBanks.first(where: { $0.id == currentPresetBankID && !$0.readOnly }) {
            presetDialogBankID = cur.id
        } else if let user = presetBanks.first(where: { !$0.readOnly && $0.name.caseInsensitiveCompare("User") == .orderedSame })
                    ?? presetBanks.first(where: { !$0.readOnly }) {
            presetDialogBankID = user.id
        }
        loadPresetDialogSlots()
    }

    func closePresetDialog() {
        presetDialog = nil
        presetDialogNotice = nil
    }

    func selectPresetDialogBank(_ bankID: String) {
        presetDialogBankID = bankID
        presetDialogNotice = nil
        loadPresetDialogSlots()
    }

    func loadPreset(from slot: MtsPresetSlot, in bank: MtsPresetBank, closeAfter: Bool = false) {
        guard let url = slot.fileURL,
              let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(MtsPreset.self, from: data) else {
            presetDialogNotice = "Could not load preset"
            return
        }
        beginUndoableEdit()
        decoded.name = slot.name
        preset = decoded
        currentPresetBankID = bank.id
        currentPresetSlot = slot.id
        pushFullPresetToEngine()
        showReadout("PRESET", slot.name)
        if closeAfter { closePresetDialog() }
    }

    func confirmPresetSave() {
        guard let target = presetDialogTargetSlot,
              let bank = currentDialogBank, !bank.readOnly else { return }
        let name = MtsPresetLibrary.sanitizedName(presetDialogSaveName)
        guard !name.isEmpty else { return }
        preset.name = name
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(preset) else { return }
        if MtsPresetLibrary.save(slot: target, name: name, in: bank, data: data) {
            currentPresetBankID = bank.id
            currentPresetSlot = target
            pushFullPresetToEngine()
            refreshPresetDialog()
            closePresetDialog()
            showReadout("SAVED", name)
        } else {
            presetDialogNotice = "Failed to save preset"
        }
    }

    func deletePresetSlot(_ slotIndex: Int) {
        guard let bank = currentDialogBank, !bank.readOnly else { return }
        if MtsPresetLibrary.delete(slot: slotIndex, in: bank) {
            if currentPresetBankID == bank.id && currentPresetSlot == slotIndex {
                currentPresetSlot = nil
            }
            refreshPresetDialog()
        }
    }

    func requestDeleteBank(_ bank: MtsPresetBank) {
        guard bank.deletable else { return }
        deleteBankDialog = MtsDeleteBankRequest(bank: bank)
    }

    func confirmDeleteBank() {
        guard let req = deleteBankDialog else { return }
        deleteBankDialog = nil
        if MtsPresetLibrary.deleteBank(req.bank) {
            if currentPresetBankID == req.bank.id {
                currentPresetBankID = ""
                currentPresetSlot = nil
            }
            refreshPresetDialog()
        } else {
            presetDialogNotice = "Could not delete bank"
        }
    }

    func confirmCreateFolder() {
        guard let req = newFolderDialog else { return }
        let name = MtsPresetLibrary.sanitizedName(req.name)
        newFolderDialog = nil
        guard !name.isEmpty else { return }
        if MtsPresetLibrary.createFolder(named: name) {
            presetDialogBankID = "user:\(name)"
            refreshPresetDialog()
        } else {
            presetDialogNotice = "Folder already exists or invalid name"
        }
    }

    func stepPreset(delta: Int) {
        let banks = MtsPresetLibrary.banks()
        guard !banks.isEmpty else { return }
        let bank = banks.first(where: { $0.id == currentPresetBankID }) ?? banks[0]
        let occupied = MtsPresetLibrary.scanSlots(in: bank.directoryURL).filter { !$0.isEmpty }
        guard !occupied.isEmpty else { return }
        if let cur = currentPresetSlot, let idx = occupied.firstIndex(where: { $0.id == cur }) {
            let nextIdx = (idx + delta + occupied.count) % occupied.count
            loadPreset(from: occupied[nextIdx], in: bank)
        } else {
            loadPreset(from: delta >= 0 ? occupied[0] : occupied[occupied.count - 1], in: bank)
        }
    }

    // MARK: - Window zoom

    func requestZoom(percent: Int) {
        let width = (MtsL.canvas.width * CGFloat(percent) / 100.0).rounded()
        let height = MtsL.contentHeight(forWidth: width)
        hooks?.requestResize?(hooks?.context, Double(width), Double(height))
    }
}
