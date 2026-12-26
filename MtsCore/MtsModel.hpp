#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <string>

namespace oxo::mts {

inline constexpr int kNoteCount = 12;
inline constexpr int kMidiNoteCount = 128;
inline constexpr int kSceneCount = 8;

inline constexpr int kFineMin = -100;
inline constexpr int kFineMax = 100;
inline constexpr int kCoarseMin = -12;
inline constexpr int kCoarseMax = 12;
inline constexpr int kOctaveMin = -2;
inline constexpr int kOctaveMax = 2;

// Master tune in tenths of a Hz: 415.0 Hz .. 465.0 Hz, default 440.0 Hz (dead center).
inline constexpr int kMasterTuneMinDeciHz = 4150;
inline constexpr int kMasterTuneMaxDeciHz = 4650;
inline constexpr int kMasterTuneDefaultDeciHz = 4400;

// Scene-to-scene per-note pitch slide duration in milliseconds.
inline constexpr int kSlideTimeMinMs = 0;
inline constexpr int kSlideTimeMaxMs = 4000;
inline constexpr int kSlideTimeDefaultMs = 250;

inline constexpr std::array<int, 6> kLaunchGrids = {0, 4, 8, 16, 32, 64};

inline constexpr const char *kNoteNames[kNoteCount] = {
    "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"
};

inline constexpr bool kNoteIsBlack[kNoteCount] = {
    false, true, false, true, false, false, true, false, true, false, true, false
};

enum class PlayMode : int {
    Yes = 0,
    No = 1,
    Left = 2,
    Right = 3,
};

inline PlayMode ClampPlayMode(int value) {
    if (value < 0 || value > 3) return PlayMode::Yes;
    return static_cast<PlayMode>(value);
}

inline const char *PlayModeToString(PlayMode mode) {
    switch (mode) {
        case PlayMode::Yes: return "yes";
        case PlayMode::No: return "no";
        case PlayMode::Left: return "left";
        case PlayMode::Right: return "right";
    }
    return "yes";
}

inline PlayMode PlayModeFromString(const std::string &s) {
    if (s == "no") return PlayMode::No;
    if (s == "left") return PlayMode::Left;
    if (s == "right") return PlayMode::Right;
    return PlayMode::Yes;
}

enum class MidiSceneTrigger : int {
    Off = 0,
    C0 = 1, // MIDI 24..31
    C1 = 2, // MIDI 36..43
    C2 = 3, // MIDI 48..55
};

inline MidiSceneTrigger ClampMidiSceneTrigger(int value) {
    if (value < 0 || value > 3) return MidiSceneTrigger::Off;
    return static_cast<MidiSceneTrigger>(value);
}

inline int MidiSceneTriggerBaseNote(MidiSceneTrigger trigger) {
    switch (trigger) {
        case MidiSceneTrigger::Off: return -1;
        case MidiSceneTrigger::C0: return 24;
        case MidiSceneTrigger::C1: return 36;
        case MidiSceneTrigger::C2: return 48;
    }
    return -1;
}

inline int SanitizeLaunchGrid(int sixteenths) {
    for (int g : kLaunchGrids) {
        if (g == sixteenths) return g;
    }
    return 16;
}

inline int LaunchGridIndex(int sixteenths) {
    const int s = SanitizeLaunchGrid(sixteenths);
    for (int i = 0; i < (int)kLaunchGrids.size(); ++i) {
        if (kLaunchGrids[i] == s) return i;
    }
    return 3; // 1 bar
}

struct NoteTuning {
    int fine = 0;
    int coarse = 0;
    int octave = 0;
    PlayMode play = PlayMode::Yes;
    bool slide = false;

    void Clamp() {
        fine = std::clamp(fine, kFineMin, kFineMax);
        coarse = std::clamp(coarse, kCoarseMin, kCoarseMax);
        octave = std::clamp(octave, kOctaveMin, kOctaveMax);
        play = ClampPlayMode(static_cast<int>(play));
    }

    void ResetKnobs() {
        fine = 0;
        coarse = 0;
        octave = 0;
    }

    void ResetAll() {
        ResetKnobs();
        play = PlayMode::Yes;
        slide = false;
    }

    double TotalCents() const {
        return octave * 1200.0 + coarse * 100.0 + fine;
    }

    bool IsDefault() const {
        return fine == 0 && coarse == 0 && octave == 0 && play == PlayMode::Yes && !slide;
    }

    bool operator==(const NoteTuning &other) const {
        return fine == other.fine && coarse == other.coarse &&
               octave == other.octave && play == other.play && slide == other.slide;
    }
    bool operator!=(const NoteTuning &other) const { return !(*this == other); }
};

struct Scene {
    std::string name;
    std::array<NoteTuning, kNoteCount> notes{};

    void Clamp() {
        for (auto &n : notes) n.Clamp();
    }

    void ResetKnobs() {
        for (auto &n : notes) n.ResetKnobs();
    }

    void ResetAll() {
        for (auto &n : notes) n.ResetAll();
    }

    void RotateLeft() {
        std::rotate(notes.begin(), notes.begin() + 1, notes.end());
    }

    void RotateRight() {
        std::rotate(notes.rbegin(), notes.rbegin() + 1, notes.rend());
    }

    bool IsDefaultTuning() const {
        for (const auto &n : notes) {
            if (!n.IsDefault()) return false;
        }
        return true;
    }

    bool operator==(const Scene &other) const {
        return name == other.name && notes == other.notes;
    }
    bool operator!=(const Scene &other) const { return !(*this == other); }
};

struct Preset {
    std::string name = "Init";
    int masterTuneDeciHz = kMasterTuneDefaultDeciHz;
    int slideTimeMs = kSlideTimeDefaultMs;
    int activeScene = 0;
    int launchGridSixteenths = 16;
    bool bypass = false;
    MidiSceneTrigger midiSceneTrigger = MidiSceneTrigger::Off;
    std::array<Scene, kSceneCount> scenes{};

    double MasterTuneHz() const {
        return static_cast<double>(std::clamp(masterTuneDeciHz, kMasterTuneMinDeciHz, kMasterTuneMaxDeciHz)) / 10.0;
    }

    void Clamp() {
        masterTuneDeciHz = std::clamp(masterTuneDeciHz, kMasterTuneMinDeciHz, kMasterTuneMaxDeciHz);
        slideTimeMs = std::clamp(slideTimeMs, kSlideTimeMinMs, kSlideTimeMaxMs);
        activeScene = std::clamp(activeScene, 0, kSceneCount - 1);
        launchGridSixteenths = SanitizeLaunchGrid(launchGridSixteenths);
        midiSceneTrigger = ClampMidiSceneTrigger(static_cast<int>(midiSceneTrigger));
        for (auto &s : scenes) s.Clamp();
    }

    static std::string DefaultSceneName(int index) {
        return "Scene " + std::to_string(std::clamp(index, 0, kSceneCount - 1) + 1);
    }

    std::string EffectiveSceneName(int index) const {
        const int i = std::clamp(index, 0, kSceneCount - 1);
        return scenes[i].name.empty() ? DefaultSceneName(i) : scenes[i].name;
    }

    bool operator==(const Preset &other) const {
        return name == other.name &&
               masterTuneDeciHz == other.masterTuneDeciHz &&
               slideTimeMs == other.slideTimeMs &&
               activeScene == other.activeScene &&
               launchGridSixteenths == other.launchGridSixteenths &&
               bypass == other.bypass &&
               midiSceneTrigger == other.midiSceneTrigger &&
               scenes == other.scenes;
    }
    bool operator!=(const Preset &other) const { return !(*this == other); }
};

} // namespace oxo::mts
