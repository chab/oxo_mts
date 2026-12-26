#pragma once

#include "MtsModel.hpp"
#include "MtsSolver.hpp"

#include <algorithm>
#include <array>
#include <cmath>

namespace oxo::mts {

// Per-note logarithmic-pitch (cents-linear) glide between scenes.
// Pitch classes with `fromScene.notes[pc].slide == true` glide smoothly across
// all octaves from their current frequency to the destination scene's frequency;
// all other pitch classes snap immediately at the scene switch.
class TuningGlide {
public:
    static constexpr double kMinPushIntervalSec = 0.004; // ~250 Hz max MTS push rate

    void SnapTo(const SolvedTuning &target) {
        current_ = target;
        startFreqs_ = target.freqs;
        targetFreqs_ = target.freqs;
        gliding_.fill(false);
        elapsedSec_ = 0.0;
        durationSec_ = 0.0;
        sincePushSec_ = 0.0;
        active_ = false;
        initialized_ = true;
    }

    void TransitionTo(const Scene &fromScene, const SolvedTuning &target, int slideTimeMs) {
        if (!initialized_ || slideTimeMs <= 0) {
            SnapTo(target);
            return;
        }

        current_.filtered = target.filtered;
        bool anyGliding = false;
        for (int m = 0; m < kMidiNoteCount; ++m) {
            const int pc = m % kNoteCount;
            const double f0 = current_.freqs[m];
            const double f1 = target.freqs[m];
            if (fromScene.notes[pc].slide && f0 > 0.0 && f1 > 0.0 && std::abs(f1 - f0) > 1e-6) {
                startFreqs_[m] = f0;
                targetFreqs_[m] = f1;
                gliding_[m] = true;
                anyGliding = true;
            } else {
                startFreqs_[m] = f1;
                targetFreqs_[m] = f1;
                current_.freqs[m] = f1;
                gliding_[m] = false;
            }
        }

        elapsedSec_ = 0.0;
        durationSec_ = static_cast<double>(std::clamp(slideTimeMs, kSlideTimeMinMs, kSlideTimeMaxMs)) * 0.001;
        sincePushSec_ = 0.0;
        active_ = anyGliding;
    }

    // Advances the active glide by `dtSec`. Returns true when `Current().freqs`
    // has updated and should be pushed to MTS-ESP.
    bool Advance(double dtSec) {
        if (!active_) return false;
        if (dtSec > 0.0) {
            elapsedSec_ += dtSec;
            sincePushSec_ += dtSec;
        }
        const double t = durationSec_ > 0.0
            ? std::clamp(elapsedSec_ / durationSec_, 0.0, 1.0)
            : 1.0;
        const bool finished = (t >= 1.0);
        if (!finished && sincePushSec_ < kMinPushIntervalSec) {
            return false;
        }
        sincePushSec_ = 0.0;

        for (int m = 0; m < kMidiNoteCount; ++m) {
            if (!gliding_[m]) continue;
            if (finished) {
                current_.freqs[m] = targetFreqs_[m];
            } else {
                current_.freqs[m] = startFreqs_[m] * std::pow(targetFreqs_[m] / startFreqs_[m], t);
            }
        }

        if (finished) {
            active_ = false;
            gliding_.fill(false);
        }
        return true;
    }

    bool IsActive() const { return active_; }
    const SolvedTuning &Current() const { return current_; }

private:
    SolvedTuning current_{};
    std::array<double, kMidiNoteCount> startFreqs_{};
    std::array<double, kMidiNoteCount> targetFreqs_{};
    std::array<bool, kMidiNoteCount> gliding_{};
    double elapsedSec_ = 0.0;
    double durationSec_ = 0.0;
    double sincePushSec_ = 0.0;
    bool active_ = false;
    bool initialized_ = false;
};

} // namespace oxo::mts
