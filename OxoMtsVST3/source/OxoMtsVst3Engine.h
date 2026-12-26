#pragma once

#include "MtsCore/MtsDocument.hpp"
#include "MtsCore/MtsGlide.hpp"
#include "MtsCore/MtsMasterBridge.hpp"
#include "MtsCore/MtsModel.hpp"
#include "MtsCore/MtsQuantizer.hpp"
#include "MtsCore/MtsScalaCodec.hpp"
#include "MtsCore/MtsSolver.hpp"
#include "OxoMtsParamIDs.h"
#include "editor/OxoMtsVst3Bridge.h"

#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivstevents.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <mutex>
#include <string>
#include <vector>

namespace oxo::vst3 {

class OxoMtsVst3Engine {
public:
    using ParamReportFn = std::function<void(Steinberg::Vst::ParamID, double normalized)>;
    using ResizeHandlerFn = std::function<void(double width, double height)>;

    OxoMtsVst3Engine() {
        master_.TryRegister();
        PushActiveTuningLocked();
    }

    ~OxoMtsVst3Engine() {
        master_.Deregister();
    }

    void SetParameterReportHandler(ParamReportFn fn) {
        std::lock_guard<std::mutex> lock(callbackMutex_);
        paramReportFn_ = std::move(fn);
    }

    void SetParameterSyncHandler(ParamReportFn fn) {
        std::lock_guard<std::mutex> lock(callbackMutex_);
        paramSyncFn_ = std::move(fn);
    }

    void SetEditorResizeHandler(ResizeHandlerFn fn) {
        std::lock_guard<std::mutex> lock(callbackMutex_);
        resizeFn_ = std::move(fn);
    }

    void RequestEditorResize(double width, double height) {
        ResizeHandlerFn fn;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            fn = resizeFn_;
        }
        if (fn) fn(width, height);
    }

    void SetLastEditorSize(double width, double height) {
        std::lock_guard<std::mutex> lock(stateMutex_);
        hasEditorSize_ = true;
        lastEditorWidth_ = width;
        lastEditorHeight_ = height;
    }

    bool GetLastEditorSize(double &width, double &height) const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        if (!hasEditorSize_) return false;
        width = lastEditorWidth_;
        height = lastEditorHeight_;
        return true;
    }

    void SetupProcessing(double sampleRate) {
        sampleRate_.store(sampleRate > 1.0 ? sampleRate : 44100.0, std::memory_order_release);
    }

    void SetActive(bool active) {
        if (active) {
            std::lock_guard<std::mutex> lock(stateMutex_);
            if (!master_.IsRegistered()) {
                master_.TryRegister();
            }
            PushActiveTuningLocked();
        }
    }

    // ---- Audio thread ----

    void Process(Steinberg::Vst::ProcessData &data) {
        // Silence audio outputs (Instrument utility plugin).
        if (data.outputs != nullptr && data.numOutputs > 0 && data.numSamples > 0) {
            auto &bus = data.outputs[0];
            for (int ch = 0; ch < bus.numChannels; ++ch) {
                if (bus.channelBuffers32 != nullptr && bus.channelBuffers32[ch] != nullptr) {
                    std::memset(bus.channelBuffers32[ch], 0,
                                sizeof(float) * static_cast<size_t>(data.numSamples));
                }
            }
            bus.silenceFlags = (1ULL << static_cast<unsigned>(std::min(bus.numChannels, 63))) - 1ULL;
        }

        // Sample host transport.
        mts::HostTransport transport;
        if (data.processContext != nullptr) {
            const auto &ctx = *data.processContext;
            transport.playing = (ctx.state & Steinberg::Vst::ProcessContext::kPlaying) != 0;
            transport.beatValid = (ctx.state & Steinberg::Vst::ProcessContext::kProjectTimeMusicValid) != 0;
            transport.beatPosition = ctx.projectTimeMusic;
            if ((ctx.state & Steinberg::Vst::ProcessContext::kTempoValid) != 0 && ctx.tempo > 1.0) {
                transport.tempo = ctx.tempo;
            }
            if ((ctx.state & Steinberg::Vst::ProcessContext::kTimeSigValid) != 0 &&
                ctx.timeSigNumerator > 0 && ctx.timeSigDenominator > 0) {
                transport.timeSigNum = ctx.timeSigNumerator;
                transport.timeSigDen = ctx.timeSigDenominator;
            }
        }

        const bool hasParamChanges =
            data.inputParameterChanges != nullptr && data.inputParameterChanges->getParameterCount() > 0;
        const bool hasEvents =
            data.inputEvents != nullptr && data.inputEvents->getEventCount() > 0;
        const bool hasPending = pendingScene_.load(std::memory_order_acquire) >= 0;

        // Track incoming MIDI note-on/off counts per pitch class without locking.
        int midiTriggeredScene = -1;
        if (hasEvents) {
            const auto triggerMode = static_cast<mts::MidiSceneTrigger>(
                midiTriggerAtomic_.load(std::memory_order_acquire));
            const int baseNote = mts::MidiSceneTriggerBaseNote(triggerMode);
            const Steinberg::int32 count = data.inputEvents->getEventCount();
            for (Steinberg::int32 i = 0; i < count; ++i) {
                Steinberg::Vst::Event ev{};
                if (data.inputEvents->getEvent(i, ev) != Steinberg::kResultOk) continue;
                if (ev.type == Steinberg::Vst::Event::kNoteOnEvent) {
                    const int pitch = std::clamp<int>(ev.noteOn.pitch, 0, 127);
                    const int pc = pitch % 12;
                    if (ev.noteOn.velocity > 0.0f) {
                        ++noteCounts_[pc];
                        if (baseNote >= 0 && pitch >= baseNote && pitch < baseNote + mts::kSceneCount) {
                            midiTriggeredScene = pitch - baseNote;
                        }
                    } else if (noteCounts_[pc] > 0) {
                        --noteCounts_[pc];
                    }
                } else if (ev.type == Steinberg::Vst::Event::kNoteOffEvent) {
                    const int pitch = std::clamp<int>(ev.noteOff.pitch, 0, 127);
                    const int pc = pitch % 12;
                    if (noteCounts_[pc] > 0) --noteCounts_[pc];
                }
            }
            uint32_t mask = 0;
            for (int pc = 0; pc < 12; ++pc) {
                if (noteCounts_[pc] > 0) mask |= (1u << static_cast<unsigned>(pc));
            }
            midiPitchClassMask_.store(mask, std::memory_order_release);
        }

        // Cache latest transport for UI-initiated quantized scene requests.
        lastAudioProcessNs_.store(SteadyNowNs(), std::memory_order_release);
        {
            std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
            if (lock.owns_lock()) {
                lastTransport_ = transport;
                bool snapChanged = false;
                int transitionedFromScene = -1;

                if (hasParamChanges) {
                    const Steinberg::int32 paramCount = data.inputParameterChanges->getParameterCount();
                    for (Steinberg::int32 i = 0; i < paramCount; ++i) {
                        auto *queue = data.inputParameterChanges->getParameterData(i);
                        if (queue == nullptr) continue;
                        const Steinberg::int32 pointCount = queue->getPointCount();
                        if (pointCount <= 0) continue;
                        Steinberg::int32 offset = 0;
                        Steinberg::Vst::ParamValue val = 0.0;
                        if (queue->getPoint(pointCount - 1, offset, val) != Steinberg::kResultOk) continue;
                        const int prevScene = preset_.activeScene;
                        const auto res = ApplyHostParameterLocked(queue->getParameterId(), val, transport);
                        if (res == ParamApplyResult::SceneSwitched) {
                            if (transitionedFromScene < 0) transitionedFromScene = prevScene;
                        } else if (res == ParamApplyResult::SnapChanged) {
                            snapChanged = true;
                        }
                    }
                }

                if (midiTriggeredScene >= 0) {
                    const int prevScene = preset_.activeScene;
                    if (quantizer_.RequestScene(midiTriggeredScene, preset_.launchGridSixteenths, transport)) {
                        preset_.activeScene = quantizer_.ActiveScene();
                        if (transitionedFromScene < 0) transitionedFromScene = prevScene;
                    }
                    UpdateAtomicRuntimeLocked();
                }

                if (hasPending || quantizer_.PendingScene() >= 0) {
                    const int prevScene = preset_.activeScene;
                    if (quantizer_.AdvanceBlock(data.numSamples,
                                                sampleRate_.load(std::memory_order_acquire),
                                                preset_.launchGridSixteenths,
                                                transport)) {
                        preset_.activeScene = quantizer_.ActiveScene();
                        if (transitionedFromScene < 0) transitionedFromScene = prevScene;
                    }
                    UpdateAtomicRuntimeLocked();
                }

                if (snapChanged) {
                    PushActiveTuningLocked();
                    BumpGenerationLocked();
                } else if (transitionedFromScene >= 0) {
                    TransitionToSceneLocked(transitionedFromScene, preset_.activeScene);
                    BumpGenerationLocked();
                } else if (glide_.IsActive() && data.numSamples > 0) {
                    const double sr = sampleRate_.load(std::memory_order_acquire);
                    const double dt = static_cast<double>(data.numSamples) / (sr > 1.0 ? sr : 44100.0);
                    if (glide_.Advance(dt)) {
                        master_.PushFrequenciesOnly(glide_.Current().freqs);
                    }
                    glideActive_.store(glide_.IsActive(), std::memory_order_release);
                }
            }
        }
    }

    // ---- Host state (main thread) ----

    void SaveHostState(std::vector<uint8_t> &out) const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        nlohmann::json j = mts::EncodePresetJson(preset_);
        if (hasEditorSize_) {
            j["editor_width"] = lastEditorWidth_;
            j["editor_height"] = lastEditorHeight_;
        }
        const std::string s = j.dump();
        out.assign(s.begin(), s.end());
    }

    void LoadHostState(const uint8_t *data, size_t size) {
        if (data == nullptr || size == 0) return;
        const std::string text(reinterpret_cast<const char *>(data), size);
        const auto parsed = nlohmann::json::parse(text, nullptr, false);
        if (parsed.is_discarded()) return;
        mts::Preset loaded;
        if (mts::DecodePresetJson(parsed, loaded) != mts::DecodeError::Ok) return;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            preset_ = std::move(loaded);
            if (parsed.contains("editor_width") && parsed["editor_width"].is_number() &&
                parsed.contains("editor_height") && parsed["editor_height"].is_number()) {
                lastEditorWidth_ = parsed["editor_width"].get<double>();
                lastEditorHeight_ = parsed["editor_height"].get<double>();
                hasEditorSize_ = true;
            }
            quantizer_.SetActiveImmediate(preset_.activeScene);
            midiTriggerAtomic_.store(static_cast<int>(preset_.midiSceneTrigger), std::memory_order_release);
            PushActiveTuningLocked();
            UpdateAtomicRuntimeLocked();
            BumpGenerationLocked();
        }
        SyncAllParametersToController();
    }

    // ---- UI bridge API (main thread) ----

    std::string CopyPresetJson() const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        return mts::EncodePresetString(preset_, false);
    }

    bool ApplyPresetJson(const char *jsonUtf8) {
        if (jsonUtf8 == nullptr) return false;
        mts::Preset loaded;
        if (mts::DecodePresetString(jsonUtf8, loaded) != mts::DecodeError::Ok) {
            return false;
        }
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            preset_ = std::move(loaded);
            quantizer_.SetActiveImmediate(preset_.activeScene);
            midiTriggerAtomic_.store(static_cast<int>(preset_.midiSceneTrigger), std::memory_order_release);
            PushActiveTuningLocked();
            UpdateAtomicRuntimeLocked();
            BumpGenerationLocked();
        }
        SyncAllParametersToController();
        return true;
    }

    void RequestSceneFromUI(int sceneIndex) {
        bool switched = false;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            const int prevScene = preset_.activeScene;
            switched = quantizer_.RequestScene(sceneIndex, preset_.launchGridSixteenths, lastTransport_);
            if (switched) {
                preset_.activeScene = quantizer_.ActiveScene();
                TransitionToSceneLocked(prevScene, preset_.activeScene);
                BumpGenerationLocked();
            }
            UpdateAtomicRuntimeLocked();
        }
        if (switched) {
            ReportParameterToHost(mts_params::kParamScene, mts_params::SceneToNormalized(sceneIndex));
            SyncActiveSceneNoteParamsToController();
        }
    }

    void SetNoteFine(int noteIndex, int fine) {
        if (noteIndex < 0 || noteIndex >= mts::kNoteCount) return;
        const int clamped = std::clamp(fine, mts::kFineMin, mts::kFineMax);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto &n = preset_.scenes[preset_.activeScene].notes[noteIndex];
            if (n.fine == clamped) return;
            n.fine = clamped;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamFineBase + noteIndex, mts_params::FineToNormalized(clamped));
    }

    void SetNoteCoarse(int noteIndex, int coarse) {
        if (noteIndex < 0 || noteIndex >= mts::kNoteCount) return;
        const int clamped = std::clamp(coarse, mts::kCoarseMin, mts::kCoarseMax);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto &n = preset_.scenes[preset_.activeScene].notes[noteIndex];
            if (n.coarse == clamped) return;
            n.coarse = clamped;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamCoarseBase + noteIndex, mts_params::CoarseToNormalized(clamped));
    }

    void SetNoteOctave(int noteIndex, int octave) {
        if (noteIndex < 0 || noteIndex >= mts::kNoteCount) return;
        const int clamped = std::clamp(octave, mts::kOctaveMin, mts::kOctaveMax);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto &n = preset_.scenes[preset_.activeScene].notes[noteIndex];
            if (n.octave == clamped) return;
            n.octave = clamped;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamOctaveBase + noteIndex, mts_params::OctaveToNormalized(clamped));
    }

    void SetNotePlay(int noteIndex, int playMode) {
        if (noteIndex < 0 || noteIndex >= mts::kNoteCount) return;
        const mts::PlayMode mode = mts::ClampPlayMode(playMode);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto &n = preset_.scenes[preset_.activeScene].notes[noteIndex];
            if (n.play == mode) return;
            n.play = mode;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamPlayBase + noteIndex, mts_params::PlayToNormalized(mode));
    }

    void SetNoteSlide(int noteIndex, bool slide) {
        if (noteIndex < 0 || noteIndex >= mts::kNoteCount) return;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            auto &n = preset_.scenes[preset_.activeScene].notes[noteIndex];
            if (n.slide == slide) return;
            n.slide = slide;
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamSlideBase + noteIndex, slide ? 1.0 : 0.0);
    }

    void SetMasterTune(int deciHz) {
        const int clamped = std::clamp(deciHz, mts::kMasterTuneMinDeciHz, mts::kMasterTuneMaxDeciHz);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            if (preset_.masterTuneDeciHz == clamped) return;
            preset_.masterTuneDeciHz = clamped;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamMasterTune, mts_params::MasterTuneToNormalized(clamped));
    }

    void SetSlideTimeMs(int ms) {
        const int clamped = std::clamp(ms, mts::kSlideTimeMinMs, mts::kSlideTimeMaxMs);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            if (preset_.slideTimeMs == clamped) return;
            preset_.slideTimeMs = clamped;
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamSlideTime, mts_params::SlideTimeToNormalized(clamped));
    }

    void SetBypass(bool bypass) {
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            if (preset_.bypass == bypass) return;
            preset_.bypass = bypass;
            PushActiveTuningLocked();
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamBypass, bypass ? 1.0 : 0.0);
    }

    void SetLaunchGrid(int sixteenths) {
        const int s = mts::SanitizeLaunchGrid(sixteenths);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            if (preset_.launchGridSixteenths == s) return;
            preset_.launchGridSixteenths = s;
            BumpGenerationLocked();
        }
        ReportParameterToHost(mts_params::kParamLaunchGrid, mts_params::LaunchGridToNormalized(s));
    }

    void SetMidiSceneTrigger(int mode) {
        const auto m = mts::ClampMidiSceneTrigger(mode);
        std::lock_guard<std::mutex> lock(stateMutex_);
        preset_.midiSceneTrigger = m;
        midiTriggerAtomic_.store(static_cast<int>(m), std::memory_order_release);
        BumpGenerationLocked();
    }

    void GetRuntimeSnapshot(OxoMtsRuntimeSnapshot *out) {
        if (out == nullptr) return;
        // Fallback glide stepper if the DAW has suspended Process() while idle.
        if (glideActive_.load(std::memory_order_acquire)) {
            const int64_t nowNs = SteadyNowNs();
            const int64_t lastAudioNs = lastAudioProcessNs_.load(std::memory_order_acquire);
            if (nowNs - lastAudioNs > 100'000'000LL) {
                std::unique_lock<std::mutex> lock(stateMutex_, std::try_to_lock);
                if (lock.owns_lock() && glide_.IsActive()) {
                    const int64_t prevNs = lastFallbackTickNs_ > 0 ? lastFallbackTickNs_ : nowNs;
                    lastFallbackTickNs_ = nowNs;
                    const double dt = std::clamp(static_cast<double>(nowNs - prevNs) * 1e-9, 0.0, 0.1);
                    if (dt > 0.0 && glide_.Advance(dt)) {
                        master_.PushFrequenciesOnly(glide_.Current().freqs);
                    }
                    glideActive_.store(glide_.IsActive(), std::memory_order_release);
                }
            }
        }
        out->stateGeneration = stateGeneration_.load(std::memory_order_acquire);
        out->activeScene = activeScene_.load(std::memory_order_acquire);
        out->pendingScene = pendingScene_.load(std::memory_order_acquire);
        out->launchProgress = launchProgress_.load(std::memory_order_acquire);
        out->masterStatus = static_cast<int32_t>(master_.Status());
        out->numClients = master_.GetNumClients();
        out->shouldUpdateLibrary = master_.ShouldUpdateLibrary() ? 1 : 0;
        out->midiPitchClassMask = midiPitchClassMask_.load(std::memory_order_acquire);
    }

    int RetryMasterRegister() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        const auto st = master_.TryRegister();
        if (st == mts::MasterStatus::Connected) {
            PushActiveTuningLocked();
        }
        return static_cast<int>(st);
    }

    int ReinitMasterRegister() {
        std::lock_guard<std::mutex> lock(stateMutex_);
        const auto st = master_.ReinitializeAndRegister();
        if (st == mts::MasterStatus::Connected) {
            PushActiveTuningLocked();
        }
        return static_cast<int>(st);
    }

    std::string ExportScalaScl(int sceneIndex) const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        const int idx = std::clamp(sceneIndex, 0, mts::kSceneCount - 1);
        return mts::ExportScala(preset_.scenes[idx], preset_.MasterTuneHz(),
                                preset_.EffectiveSceneName(idx)).scl;
    }

    std::string ExportScalaKbm(int sceneIndex) const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        const int idx = std::clamp(sceneIndex, 0, mts::kSceneCount - 1);
        return mts::ExportScala(preset_.scenes[idx], preset_.MasterTuneHz(),
                                preset_.EffectiveSceneName(idx)).kbm;
    }

    bool ImportScala(int sceneIndex, const char *sclUtf8, const char *kbmUtf8OrNull, std::string &errOut) {
        if (sclUtf8 == nullptr) {
            errOut = "Missing .scl data";
            return false;
        }
        const int idx = std::clamp(sceneIndex, 0, mts::kSceneCount - 1);
        std::string kbmStr;
        const std::string *kbmPtr = nullptr;
        if (kbmUtf8OrNull != nullptr && kbmUtf8OrNull[0] != '\0') {
            kbmStr = kbmUtf8OrNull;
            kbmPtr = &kbmStr;
        }
        mts::Scene imported;
        double a4 = 440.0;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            a4 = preset_.MasterTuneHz();
        }
        if (!mts::ImportScala(sclUtf8, kbmPtr, a4, imported, errOut)) {
            return false;
        }
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            preset_.scenes[idx] = std::move(imported);
            if (idx == preset_.activeScene) {
                PushActiveTuningLocked();
            }
            BumpGenerationLocked();
        }
        SyncActiveSceneNoteParamsToController();
        return true;
    }

    std::string EncodeSceneClipboard(int sceneIndex) const {
        std::lock_guard<std::mutex> lock(stateMutex_);
        const int idx = std::clamp(sceneIndex, 0, mts::kSceneCount - 1);
        return mts::EncodeSceneClipboardString(preset_.scenes[idx]);
    }

    bool DecodeSceneClipboard(int sceneIndex, const char *jsonUtf8) {
        if (jsonUtf8 == nullptr) return false;
        mts::Scene decoded;
        if (mts::DecodeSceneClipboardString(jsonUtf8, decoded) != mts::DecodeError::Ok) {
            return false;
        }
        const int idx = std::clamp(sceneIndex, 0, mts::kSceneCount - 1);
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            preset_.scenes[idx] = std::move(decoded);
            if (idx == preset_.activeScene) {
                PushActiveTuningLocked();
            }
            BumpGenerationLocked();
        }
        SyncActiveSceneNoteParamsToController();
        return true;
    }

    void SyncAllParametersToController() {
        ParamReportFn sync;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            sync = paramSyncFn_;
        }
        if (!sync) return;

        mts::Preset copy;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            copy = preset_;
        }
        sync(mts_params::kParamScene, mts_params::SceneToNormalized(copy.activeScene));
        sync(mts_params::kParamBypass, copy.bypass ? 1.0 : 0.0);
        sync(mts_params::kParamMasterTune, mts_params::MasterTuneToNormalized(copy.masterTuneDeciHz));
        sync(mts_params::kParamLaunchGrid, mts_params::LaunchGridToNormalized(copy.launchGridSixteenths));
        sync(mts_params::kParamSlideTime, mts_params::SlideTimeToNormalized(copy.slideTimeMs));
        const auto &sc = copy.scenes[copy.activeScene];
        for (int pc = 0; pc < mts::kNoteCount; ++pc) {
            sync(mts_params::kParamFineBase + pc, mts_params::FineToNormalized(sc.notes[pc].fine));
            sync(mts_params::kParamCoarseBase + pc, mts_params::CoarseToNormalized(sc.notes[pc].coarse));
            sync(mts_params::kParamOctaveBase + pc, mts_params::OctaveToNormalized(sc.notes[pc].octave));
            sync(mts_params::kParamPlayBase + pc, mts_params::PlayToNormalized(sc.notes[pc].play));
            sync(mts_params::kParamSlideBase + pc, sc.notes[pc].slide ? 1.0 : 0.0);
        }
    }

private:
    enum class ParamApplyResult {
        None,
        SnapChanged,
        SceneSwitched,
    };

    static int64_t SteadyNowNs() {
        return std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count();
    }

    ParamApplyResult ApplyHostParameterLocked(Steinberg::Vst::ParamID id,
                                              double norm,
                                              const mts::HostTransport &transport) {
        if (id == mts_params::kParamScene) {
            const int sc = mts_params::NormalizedToScene(norm);
            if (sc == preset_.activeScene && quantizer_.PendingScene() < 0) return ParamApplyResult::None;
            quantizer_.SetActiveImmediate(sc);
            preset_.activeScene = sc;
            UpdateAtomicRuntimeLocked();
            return ParamApplyResult::SceneSwitched;
        }
        if (id == mts_params::kParamProgramChange) {
            const int sc = mts_params::NormalizedToScene(norm);
            const bool switched = quantizer_.RequestScene(sc, preset_.launchGridSixteenths, transport);
            if (switched) preset_.activeScene = quantizer_.ActiveScene();
            UpdateAtomicRuntimeLocked();
            return switched ? ParamApplyResult::SceneSwitched : ParamApplyResult::None;
        }
        if (id == mts_params::kParamBypass) {
            const bool b = norm >= 0.5;
            if (preset_.bypass == b) return ParamApplyResult::None;
            preset_.bypass = b;
            return ParamApplyResult::SnapChanged;
        }
        if (id == mts_params::kParamMasterTune) {
            const int d = mts_params::NormalizedToMasterTune(norm);
            if (preset_.masterTuneDeciHz == d) return ParamApplyResult::None;
            preset_.masterTuneDeciHz = d;
            return ParamApplyResult::SnapChanged;
        }
        if (id == mts_params::kParamLaunchGrid) {
            const int g = mts_params::NormalizedToLaunchGrid(norm);
            if (preset_.launchGridSixteenths == g) return ParamApplyResult::None;
            preset_.launchGridSixteenths = g;
            return ParamApplyResult::SnapChanged;
        }
        if (id == mts_params::kParamSlideTime) {
            const int ms = mts_params::NormalizedToSlideTime(norm);
            if (preset_.slideTimeMs == ms) return ParamApplyResult::None;
            preset_.slideTimeMs = ms;
            BumpGenerationLocked();
            return ParamApplyResult::None;
        }
        if (id >= mts_params::kParamFineBase && id < mts_params::kParamFineBase + mts::kNoteCount) {
            const int pc = static_cast<int>(id - mts_params::kParamFineBase);
            const int v = mts_params::NormalizedToFine(norm);
            auto &n = preset_.scenes[preset_.activeScene].notes[pc];
            if (n.fine == v) return ParamApplyResult::None;
            n.fine = v;
            return ParamApplyResult::SnapChanged;
        }
        if (id >= mts_params::kParamCoarseBase && id < mts_params::kParamCoarseBase + mts::kNoteCount) {
            const int pc = static_cast<int>(id - mts_params::kParamCoarseBase);
            const int v = mts_params::NormalizedToCoarse(norm);
            auto &n = preset_.scenes[preset_.activeScene].notes[pc];
            if (n.coarse == v) return ParamApplyResult::None;
            n.coarse = v;
            return ParamApplyResult::SnapChanged;
        }
        if (id >= mts_params::kParamOctaveBase && id < mts_params::kParamOctaveBase + mts::kNoteCount) {
            const int pc = static_cast<int>(id - mts_params::kParamOctaveBase);
            const int v = mts_params::NormalizedToOctave(norm);
            auto &n = preset_.scenes[preset_.activeScene].notes[pc];
            if (n.octave == v) return ParamApplyResult::None;
            n.octave = v;
            return ParamApplyResult::SnapChanged;
        }
        if (id >= mts_params::kParamPlayBase && id < mts_params::kParamPlayBase + mts::kNoteCount) {
            const int pc = static_cast<int>(id - mts_params::kParamPlayBase);
            const auto v = mts_params::NormalizedToPlay(norm);
            auto &n = preset_.scenes[preset_.activeScene].notes[pc];
            if (n.play == v) return ParamApplyResult::None;
            n.play = v;
            return ParamApplyResult::SnapChanged;
        }
        if (id >= mts_params::kParamSlideBase && id < mts_params::kParamSlideBase + mts::kNoteCount) {
            const int pc = static_cast<int>(id - mts_params::kParamSlideBase);
            const bool v = norm >= 0.5;
            auto &n = preset_.scenes[preset_.activeScene].notes[pc];
            if (n.slide == v) return ParamApplyResult::None;
            n.slide = v;
            BumpGenerationLocked();
            return ParamApplyResult::None;
        }
        return ParamApplyResult::None;
    }

    void PushActiveTuningLocked() {
        const int idx = std::clamp(preset_.activeScene, 0, mts::kSceneCount - 1);
        const auto solved = mts::Solve(preset_.scenes[idx], preset_.MasterTuneHz(), preset_.bypass);
        glide_.SnapTo(solved);
        glideActive_.store(false, std::memory_order_release);
        const std::string scaleName = preset_.bypass
            ? "12-TET (Bypass)"
            : preset_.EffectiveSceneName(idx);
        master_.PushTuning(glide_.Current(), scaleName);
    }

    void TransitionToSceneLocked(int fromSceneIndex, int toSceneIndex) {
        const int toIdx = std::clamp(toSceneIndex, 0, mts::kSceneCount - 1);
        const int fromIdx = std::clamp(fromSceneIndex, 0, mts::kSceneCount - 1);
        const auto solved = mts::Solve(preset_.scenes[toIdx], preset_.MasterTuneHz(), preset_.bypass);
        if (preset_.bypass || fromIdx == toIdx || preset_.slideTimeMs <= 0) {
            glide_.SnapTo(solved);
        } else {
            glide_.TransitionTo(preset_.scenes[fromIdx], solved, preset_.slideTimeMs);
            lastFallbackTickNs_ = SteadyNowNs();
        }
        glideActive_.store(glide_.IsActive(), std::memory_order_release);
        const std::string scaleName = preset_.bypass
            ? "12-TET (Bypass)"
            : preset_.EffectiveSceneName(toIdx);
        master_.PushTuning(glide_.Current(), scaleName);
    }

    void UpdateAtomicRuntimeLocked() {
        activeScene_.store(quantizer_.ActiveScene(), std::memory_order_release);
        pendingScene_.store(quantizer_.PendingScene(), std::memory_order_release);
        launchProgress_.store(quantizer_.Progress(), std::memory_order_release);
    }

    void BumpGenerationLocked() {
        stateGeneration_.fetch_add(1, std::memory_order_acq_rel);
    }

    void ReportParameterToHost(Steinberg::Vst::ParamID id, double norm) {
        ParamReportFn fn;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            fn = paramReportFn_;
        }
        if (fn) fn(id, norm);
    }

    void SyncActiveSceneNoteParamsToController() {
        ParamReportFn sync;
        {
            std::lock_guard<std::mutex> lock(callbackMutex_);
            sync = paramSyncFn_;
        }
        if (!sync) return;
        mts::Scene sc;
        {
            std::lock_guard<std::mutex> lock(stateMutex_);
            sc = preset_.scenes[preset_.activeScene];
        }
        for (int pc = 0; pc < mts::kNoteCount; ++pc) {
            sync(mts_params::kParamFineBase + pc, mts_params::FineToNormalized(sc.notes[pc].fine));
            sync(mts_params::kParamCoarseBase + pc, mts_params::CoarseToNormalized(sc.notes[pc].coarse));
            sync(mts_params::kParamOctaveBase + pc, mts_params::OctaveToNormalized(sc.notes[pc].octave));
            sync(mts_params::kParamPlayBase + pc, mts_params::PlayToNormalized(sc.notes[pc].play));
            sync(mts_params::kParamSlideBase + pc, sc.notes[pc].slide ? 1.0 : 0.0);
        }
    }

    mutable std::mutex stateMutex_;
    mts::Preset preset_;
    mts::SceneQuantizer quantizer_;
    mts::TuningGlide glide_;
    mts::MtsMasterBridge master_;
    mts::HostTransport lastTransport_;
    bool hasEditorSize_ = false;
    double lastEditorWidth_ = 0.0;
    double lastEditorHeight_ = 0.0;
    int64_t lastFallbackTickNs_ = 0;

    std::atomic<double> sampleRate_{44100.0};
    std::atomic<uint64_t> stateGeneration_{1};
    std::atomic<int> activeScene_{0};
    std::atomic<int> pendingScene_{-1};
    std::atomic<double> launchProgress_{0.0};
    std::atomic<int> midiTriggerAtomic_{0};
    std::atomic<uint32_t> midiPitchClassMask_{0};
    std::atomic<bool> glideActive_{false};
    std::atomic<int64_t> lastAudioProcessNs_{0};
    std::array<int, 12> noteCounts_{};

    std::mutex callbackMutex_;
    ParamReportFn paramReportFn_;
    ParamReportFn paramSyncFn_;
    ResizeHandlerFn resizeFn_;
};

inline char *DupCString(const std::string &s) {
    char *buf = static_cast<char *>(std::malloc(s.size() + 1));
    if (buf != nullptr) {
        std::memcpy(buf, s.data(), s.size());
        buf[s.size()] = '\0';
    }
    return buf;
}

inline OxoMtsVst3Hooks MakeEngineHooks(OxoMtsVst3Engine *engine) {
    OxoMtsVst3Hooks h{};
    h.context = engine;
    h.copyPresetJson = [](void *ctx) -> char * {
        return DupCString(static_cast<OxoMtsVst3Engine *>(ctx)->CopyPresetJson());
    };
    h.applyPresetJson = [](void *ctx, const char *json) -> int32_t {
        return static_cast<OxoMtsVst3Engine *>(ctx)->ApplyPresetJson(json) ? 1 : 0;
    };
    h.requestScene = [](void *ctx, int32_t idx) {
        static_cast<OxoMtsVst3Engine *>(ctx)->RequestSceneFromUI(idx);
    };
    h.setNoteFine = [](void *ctx, int32_t pc, int32_t v) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetNoteFine(pc, v);
    };
    h.setNoteCoarse = [](void *ctx, int32_t pc, int32_t v) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetNoteCoarse(pc, v);
    };
    h.setNoteOctave = [](void *ctx, int32_t pc, int32_t v) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetNoteOctave(pc, v);
    };
    h.setNotePlay = [](void *ctx, int32_t pc, int32_t v) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetNotePlay(pc, v);
    };
    h.setNoteSlide = [](void *ctx, int32_t pc, int32_t v) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetNoteSlide(pc, v != 0);
    };
    h.setMasterTune = [](void *ctx, int32_t deciHz) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetMasterTune(deciHz);
    };
    h.setSlideTimeMs = [](void *ctx, int32_t ms) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetSlideTimeMs(ms);
    };
    h.setBypass = [](void *ctx, int32_t bypass) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetBypass(bypass != 0);
    };
    h.setLaunchGrid = [](void *ctx, int32_t s) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetLaunchGrid(s);
    };
    h.setMidiSceneTrigger = [](void *ctx, int32_t m) {
        static_cast<OxoMtsVst3Engine *>(ctx)->SetMidiSceneTrigger(m);
    };
    h.getRuntimeSnapshot = [](void *ctx, OxoMtsRuntimeSnapshot *out) {
        static_cast<OxoMtsVst3Engine *>(ctx)->GetRuntimeSnapshot(out);
    };
    h.retryMasterRegister = [](void *ctx) -> int32_t {
        return static_cast<OxoMtsVst3Engine *>(ctx)->RetryMasterRegister();
    };
    h.reinitMasterRegister = [](void *ctx) -> int32_t {
        return static_cast<OxoMtsVst3Engine *>(ctx)->ReinitMasterRegister();
    };
    h.exportScalaScl = [](void *ctx, int32_t idx) -> char * {
        return DupCString(static_cast<OxoMtsVst3Engine *>(ctx)->ExportScalaScl(idx));
    };
    h.exportScalaKbm = [](void *ctx, int32_t idx) -> char * {
        return DupCString(static_cast<OxoMtsVst3Engine *>(ctx)->ExportScalaKbm(idx));
    };
    h.importScala = [](void *ctx, int32_t idx, const char *scl, const char *kbm,
                       char *errBuf, int32_t errCap) -> int32_t {
        std::string err;
        const bool ok = static_cast<OxoMtsVst3Engine *>(ctx)->ImportScala(idx, scl, kbm, err);
        if (!ok && errBuf != nullptr && errCap > 0) {
            const size_t n = std::min<size_t>(err.size(), static_cast<size_t>(errCap - 1));
            std::memcpy(errBuf, err.data(), n);
            errBuf[n] = '\0';
        }
        return ok ? 1 : 0;
    };
    h.encodeSceneClipboard = [](void *ctx, int32_t idx) -> char * {
        return DupCString(static_cast<OxoMtsVst3Engine *>(ctx)->EncodeSceneClipboard(idx));
    };
    h.decodeSceneClipboard = [](void *ctx, int32_t idx, const char *json) -> int32_t {
        return static_cast<OxoMtsVst3Engine *>(ctx)->DecodeSceneClipboard(idx, json) ? 1 : 0;
    };
    h.requestResize = [](void *ctx, double w, double h) {
        static_cast<OxoMtsVst3Engine *>(ctx)->RequestEditorResize(w, h);
    };
    h.freeString = [](char *s) { std::free(s); };
    return h;
}

} // namespace oxo::vst3
