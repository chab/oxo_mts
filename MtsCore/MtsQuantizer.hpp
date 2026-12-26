#pragma once

#include "MtsModel.hpp"

#include <algorithm>
#include <cmath>

namespace oxo::mts {

struct HostTransport {
    bool playing = false;
    bool beatValid = false;
    double beatPosition = 0.0; // in quarter notes (beats)
    double tempo = 120.0;
    int timeSigNum = 4;
    int timeSigDen = 4;
};

class SceneQuantizer {
public:
    static double GridBeats(int launchGridSixteenths, int timeSigNum, int timeSigDen) {
        const int s = SanitizeLaunchGrid(launchGridSixteenths);
        if (s <= 0) return 0.0;
        if (s < 16) {
            return static_cast<double>(s) / 4.0;
        }
        const int num = timeSigNum > 0 ? timeSigNum : 4;
        const int den = timeSigDen > 0 ? timeSigDen : 4;
        const double barBeats = static_cast<double>(num) * (4.0 / static_cast<double>(den));
        const double bars = static_cast<double>(s) / 16.0;
        return barBeats * bars;
    }

    int ActiveScene() const { return activeScene_; }
    int PendingScene() const { return pendingScene_; }
    double Progress() const { return progress_; }

    void SetActiveImmediate(int scene) {
        activeScene_ = std::clamp(scene, 0, kSceneCount - 1);
        pendingScene_ = -1;
        progress_ = 0.0;
    }

    // Request a scene change. Returns true if activeScene_ changed immediately.
    bool RequestScene(int scene, int launchGridSixteenths, const HostTransport &transport) {
        const int target = std::clamp(scene, 0, kSceneCount - 1);
        if (target == activeScene_) {
            pendingScene_ = -1;
            progress_ = 0.0;
            return false;
        }
        const double gridBeats = GridBeats(launchGridSixteenths, transport.timeSigNum, transport.timeSigDen);
        if (gridBeats <= 0.0 || !transport.playing || !transport.beatValid) {
            activeScene_ = target;
            pendingScene_ = -1;
            progress_ = 0.0;
            return true;
        }
        pendingScene_ = target;
        armBeat_ = transport.beatPosition;
        const double currentCell = std::floor((transport.beatPosition + 1e-6) / gridBeats);
        targetBeat_ = (currentCell + 1.0) * gridBeats;
        if (targetBeat_ <= armBeat_ + 1e-6) {
            targetBeat_ += gridBeats;
        }
        progress_ = 0.0;
        return false;
    }

    // Advance one audio block. Returns true if a pending scene launched.
    bool AdvanceBlock(int numSamples, double sampleRate, int launchGridSixteenths, const HostTransport &transport) {
        if (pendingScene_ < 0) {
            progress_ = 0.0;
            return false;
        }
        const double gridBeats = GridBeats(launchGridSixteenths, transport.timeSigNum, transport.timeSigDen);
        if (gridBeats <= 0.0 || !transport.playing || !transport.beatValid) {
            activeScene_ = pendingScene_;
            pendingScene_ = -1;
            progress_ = 0.0;
            return true;
        }
        const double tempo = transport.tempo > 1.0 ? transport.tempo : 120.0;
        const double sr = sampleRate > 1.0 ? sampleRate : 44100.0;
        const double blockBeats = (static_cast<double>(std::max(numSamples, 0)) / sr) * (tempo / 60.0);
        const double blockStart = transport.beatPosition;
        const double blockEnd = blockStart + blockBeats;

        // Host rewound or looped past our arm point: fire cleanly on wrap/jump.
        if (blockStart + 1e-4 < armBeat_) {
            activeScene_ = pendingScene_;
            pendingScene_ = -1;
            progress_ = 0.0;
            return true;
        }

        if (blockEnd >= targetBeat_ - 1e-6) {
            activeScene_ = pendingScene_;
            pendingScene_ = -1;
            progress_ = 0.0;
            return true;
        }

        const double span = targetBeat_ - armBeat_;
        progress_ = span > 1e-6 ? std::clamp((blockStart - armBeat_) / span, 0.0, 1.0) : 0.0;
        return false;
    }

private:
    int activeScene_ = 0;
    int pendingScene_ = -1;
    double armBeat_ = 0.0;
    double targetBeat_ = 0.0;
    double progress_ = 0.0;
};

} // namespace oxo::mts
