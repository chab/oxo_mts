#pragma once

#include "MtsCore/MtsModel.hpp"
#include "pluginterfaces/vst/vsttypes.h"

namespace oxo::mts_params {

inline constexpr Steinberg::Vst::ParamID kParamScene = 1;
inline constexpr Steinberg::Vst::ParamID kParamBypass = 2;
inline constexpr Steinberg::Vst::ParamID kParamMasterTune = 3;
inline constexpr Steinberg::Vst::ParamID kParamLaunchGrid = 4;

inline constexpr Steinberg::Vst::ParamID kParamFineBase = 100;   // 100..111 (C..B)
inline constexpr Steinberg::Vst::ParamID kParamCoarseBase = 112; // 112..123 (C..B)
inline constexpr Steinberg::Vst::ParamID kParamOctaveBase = 124; // 124..135 (C..B)
inline constexpr Steinberg::Vst::ParamID kParamPlayBase = 136;   // 136..147 (C..B)

inline constexpr Steinberg::Vst::ParamID kParamProgramChange = 200;

inline constexpr Steinberg::Vst::UnitID kUnitFine = 1;
inline constexpr Steinberg::Vst::UnitID kUnitCoarse = 2;
inline constexpr Steinberg::Vst::UnitID kUnitOctave = 3;
inline constexpr Steinberg::Vst::UnitID kUnitPlay = 4;

inline double FineToNormalized(int fine) {
    return static_cast<double>(fine - oxo::mts::kFineMin) /
           static_cast<double>(oxo::mts::kFineMax - oxo::mts::kFineMin);
}
inline int NormalizedToFine(double norm) {
    const double v = oxo::mts::kFineMin + norm * (oxo::mts::kFineMax - oxo::mts::kFineMin);
    return std::clamp(static_cast<int>(std::lround(v)), oxo::mts::kFineMin, oxo::mts::kFineMax);
}

inline double CoarseToNormalized(int coarse) {
    return static_cast<double>(coarse - oxo::mts::kCoarseMin) /
           static_cast<double>(oxo::mts::kCoarseMax - oxo::mts::kCoarseMin);
}
inline int NormalizedToCoarse(double norm) {
    const double v = oxo::mts::kCoarseMin + norm * (oxo::mts::kCoarseMax - oxo::mts::kCoarseMin);
    return std::clamp(static_cast<int>(std::lround(v)), oxo::mts::kCoarseMin, oxo::mts::kCoarseMax);
}

inline double OctaveToNormalized(int octave) {
    return static_cast<double>(octave - oxo::mts::kOctaveMin) /
           static_cast<double>(oxo::mts::kOctaveMax - oxo::mts::kOctaveMin);
}
inline int NormalizedToOctave(double norm) {
    const double v = oxo::mts::kOctaveMin + norm * (oxo::mts::kOctaveMax - oxo::mts::kOctaveMin);
    return std::clamp(static_cast<int>(std::lround(v)), oxo::mts::kOctaveMin, oxo::mts::kOctaveMax);
}

inline double PlayToNormalized(oxo::mts::PlayMode play) {
    return static_cast<double>(static_cast<int>(play)) / 3.0;
}
inline oxo::mts::PlayMode NormalizedToPlay(double norm) {
    return oxo::mts::ClampPlayMode(static_cast<int>(std::lround(norm * 3.0)));
}

inline double MasterTuneToNormalized(int deciHz) {
    return static_cast<double>(deciHz - oxo::mts::kMasterTuneMinDeciHz) /
           static_cast<double>(oxo::mts::kMasterTuneMaxDeciHz - oxo::mts::kMasterTuneMinDeciHz);
}
inline int NormalizedToMasterTune(double norm) {
    const double v = oxo::mts::kMasterTuneMinDeciHz +
                     norm * (oxo::mts::kMasterTuneMaxDeciHz - oxo::mts::kMasterTuneMinDeciHz);
    return std::clamp(static_cast<int>(std::lround(v)),
                      oxo::mts::kMasterTuneMinDeciHz,
                      oxo::mts::kMasterTuneMaxDeciHz);
}

inline double SceneToNormalized(int scene) {
    return static_cast<double>(std::clamp(scene, 0, oxo::mts::kSceneCount - 1)) /
           static_cast<double>(oxo::mts::kSceneCount - 1);
}
inline int NormalizedToScene(double norm) {
    return std::clamp(static_cast<int>(std::lround(norm * (oxo::mts::kSceneCount - 1))),
                      0, oxo::mts::kSceneCount - 1);
}

inline double LaunchGridToNormalized(int sixteenths) {
    const int idx = oxo::mts::LaunchGridIndex(sixteenths);
    return static_cast<double>(idx) / static_cast<double>(oxo::mts::kLaunchGrids.size() - 1);
}
inline int NormalizedToLaunchGrid(double norm) {
    const int maxIdx = static_cast<int>(oxo::mts::kLaunchGrids.size()) - 1;
    const int idx = std::clamp(static_cast<int>(std::lround(norm * maxIdx)), 0, maxIdx);
    return oxo::mts::kLaunchGrids[idx];
}

} // namespace oxo::mts_params
