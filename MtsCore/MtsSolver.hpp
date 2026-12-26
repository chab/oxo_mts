#pragma once

#include "MtsModel.hpp"

#include <algorithm>
#include <array>
#include <cmath>

namespace oxo::mts {

struct SolvedTuning {
    std::array<double, kMidiNoteCount> freqs{};
    std::array<bool, kMidiNoteCount> filtered{};
    // For each pitch class 0..11: the target pitch class 0..11 that supplies
    // its sounding frequency (-1 if no key in the scene has PlayMode::Yes).
    std::array<int, kNoteCount> resolvedPitchClass{};
    int activeNoteCount = 0;
};

inline double Standard12TetHz(int midiNote, double a4Hz) {
    const double hz = a4Hz * std::pow(2.0, static_cast<double>(midiNote - 69) / 12.0);
    return std::clamp(hz, 1.0, 25000.0);
}

inline double TunedNoteHz(int midiNote, const NoteTuning &tuning, double a4Hz) {
    const double semitones = static_cast<double>(midiNote - 69)
        + static_cast<double>(tuning.octave) * 12.0
        + static_cast<double>(tuning.coarse)
        + static_cast<double>(tuning.fine) / 100.0;
    const double hz = a4Hz * std::pow(2.0, semitones / 12.0);
    return std::clamp(hz, 1.0, 25000.0);
}

inline SolvedTuning Solve(const Scene &scene, double masterTuneHz, bool bypass = false) {
    SolvedTuning out;
    const double a4 = std::clamp(masterTuneHz, 400.0, 480.0);

    if (bypass) {
        out.activeNoteCount = kNoteCount;
        for (int pc = 0; pc < kNoteCount; ++pc) {
            out.resolvedPitchClass[pc] = pc;
        }
        for (int m = 0; m < kMidiNoteCount; ++m) {
            out.freqs[m] = Standard12TetHz(m, a4);
            out.filtered[m] = false;
        }
        return out;
    }

    int activeCount = 0;
    for (int pc = 0; pc < kNoteCount; ++pc) {
        if (scene.notes[pc].play == PlayMode::Yes) {
            ++activeCount;
        }
    }
    out.activeNoteCount = activeCount;

    if (activeCount == 0) {
        out.resolvedPitchClass.fill(-1);
        for (int m = 0; m < kMidiNoteCount; ++m) {
            out.freqs[m] = Standard12TetHz(m, a4);
            out.filtered[m] = true;
        }
        return out;
    }

    // Precompute delta in semitones from each pitch class to its target active key.
    std::array<int, kNoteCount> targetDelta{};
    for (int pc = 0; pc < kNoteCount; ++pc) {
        const PlayMode mode = scene.notes[pc].play;
        if (mode == PlayMode::Yes) {
            targetDelta[pc] = 0;
            out.resolvedPitchClass[pc] = pc;
        } else if (mode == PlayMode::Left || mode == PlayMode::No) {
            // Left: closest active pitch class to the left (wrapping down across octaves).
            // No: per libMTSMaster.h, unmapped notes still supply the next lowest
            // mapped note's frequency for clients that ignore MTS_FilterNote.
            int delta = 0;
            int targetPc = pc;
            for (int d = 1; d <= kNoteCount; ++d) {
                const int candidate = (pc - d + kNoteCount) % kNoteCount;
                if (scene.notes[candidate].play == PlayMode::Yes) {
                    delta = -d;
                    targetPc = candidate;
                    break;
                }
            }
            targetDelta[pc] = delta;
            out.resolvedPitchClass[pc] = targetPc;
        } else { // PlayMode::Right
            int delta = 0;
            int targetPc = pc;
            for (int d = 1; d <= kNoteCount; ++d) {
                const int candidate = (pc + d) % kNoteCount;
                if (scene.notes[candidate].play == PlayMode::Yes) {
                    delta = d;
                    targetPc = candidate;
                    break;
                }
            }
            targetDelta[pc] = delta;
            out.resolvedPitchClass[pc] = targetPc;
        }
    }

    for (int m = 0; m < kMidiNoteCount; ++m) {
        const int pc = m % kNoteCount;
        const PlayMode mode = scene.notes[pc].play;
        const int targetPc = out.resolvedPitchClass[pc];
        const int targetMidi = m + targetDelta[pc];
        out.filtered[m] = (mode == PlayMode::No);
        out.freqs[m] = TunedNoteHz(targetMidi, scene.notes[targetPc], a4);
    }

    return out;
}

} // namespace oxo::mts
