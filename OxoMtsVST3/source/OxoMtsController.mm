#include "OxoMtsController.h"

#include "MtsCore/MtsDocument.hpp"
#include "MtsCore/MtsModel.hpp"
#include "OxoMtsParamIDs.h"
#include "OxoMtsVst3Engine.h"
#include "pluginterfaces/base/ibstream.h"
#include "pluginterfaces/base/ustring.h"
#include "pluginterfaces/vst/ivstmessage.h"
#include "public.sdk/source/vst/vstparameters.h"

#if SMTG_OS_MACOS
#include "OxoMtsEditorView.h"
#endif

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

using namespace Steinberg;

namespace oxo {

OxoMtsController::~OxoMtsController() {
    detachEngine();
}

void OxoMtsController::detachEngine() {
    if (engine_ != nullptr) {
        engine_->SetParameterReportHandler(nullptr);
        engine_->SetParameterSyncHandler(nullptr);
        engine_ = nullptr;
    }
}

tresult PLUGIN_API OxoMtsController::initialize(FUnknown *context) {
    tresult result = EditControllerEx1::initialize(context);
    if (result != kResultOk) {
        return result;
    }

    // Top-level parameters
    {
        auto *sceneParam = new Vst::StringListParameter(
            USTRING("Scene"), mts_params::kParamScene, nullptr,
            Vst::ParameterInfo::kCanAutomate);
        for (int i = 0; i < mts::kSceneCount; ++i) {
            char buf[16];
            snprintf(buf, sizeof(buf), "Scene %d", i + 1);
            sceneParam->appendString(USTRING(buf));
        }
        parameters.addParameter(sceneParam);
    }

    {
        auto *bypassParam = new Vst::StringListParameter(
            USTRING("Bypass"), mts_params::kParamBypass, nullptr,
            Vst::ParameterInfo::kCanAutomate | Vst::ParameterInfo::kIsBypass);
        bypassParam->appendString(USTRING("OFF"));
        bypassParam->appendString(USTRING("ON"));
        parameters.addParameter(bypassParam);
    }

    {
        auto *tuneParam = new Vst::RangeParameter(
            USTRING("Master Tune"), mts_params::kParamMasterTune, USTRING("Hz"),
            415.0, 465.0, 440.0,
            mts::kMasterTuneMaxDeciHz - mts::kMasterTuneMinDeciHz,
            Vst::ParameterInfo::kCanAutomate);
        tuneParam->setPrecision(1);
        parameters.addParameter(tuneParam);
    }

    {
        auto *gridParam = new Vst::StringListParameter(
            USTRING("Launch Grid"), mts_params::kParamLaunchGrid, nullptr,
            Vst::ParameterInfo::kCanAutomate);
        static const char *const kGridLabels[] = {
            "Now", "1 beat", "2 beats", "1 bar", "2 bars", "4 bars"
        };
        for (const char *lbl : kGridLabels) {
            gridParam->appendString(USTRING(lbl));
        }
        const double defNorm = gridParam->toNormalized(3.0); // 1 bar
        gridParam->getInfo().defaultNormalizedValue = defNorm;
        gridParam->setNormalized(defNorm);
        parameters.addParameter(gridParam);
    }

    {
        auto *slideParam = new Vst::Parameter(
            USTRING("Slide Time"), mts_params::kParamSlideTime, USTRING("ms"),
            mts_params::SlideTimeToNormalized(mts::kSlideTimeDefaultMs),
            0, Vst::ParameterInfo::kCanAutomate);
        parameters.addParameter(slideParam);
    }

    // Active-scene note parameter units
    addUnit(new Vst::Unit(USTRING("Fine"), mts_params::kUnitFine, Vst::kRootUnitId));
    addUnit(new Vst::Unit(USTRING("Coarse"), mts_params::kUnitCoarse, Vst::kRootUnitId));
    addUnit(new Vst::Unit(USTRING("Octave"), mts_params::kUnitOctave, Vst::kRootUnitId));
    addUnit(new Vst::Unit(USTRING("Play"), mts_params::kUnitPlay, Vst::kRootUnitId));
    addUnit(new Vst::Unit(USTRING("Slide"), mts_params::kUnitSlide, Vst::kRootUnitId));

    for (int pc = 0; pc < mts::kNoteCount; ++pc) {
        char title[32];
        snprintf(title, sizeof(title), "%s Fine", mts::kNoteNames[pc]);
        parameters.addParameter(new Vst::RangeParameter(
            USTRING(title), mts_params::kParamFineBase + pc, USTRING("ct"),
            mts::kFineMin, mts::kFineMax, 0.0,
            mts::kFineMax - mts::kFineMin,
            Vst::ParameterInfo::kCanAutomate, mts_params::kUnitFine));

        snprintf(title, sizeof(title), "%s Coarse", mts::kNoteNames[pc]);
        parameters.addParameter(new Vst::RangeParameter(
            USTRING(title), mts_params::kParamCoarseBase + pc, USTRING("st"),
            mts::kCoarseMin, mts::kCoarseMax, 0.0,
            mts::kCoarseMax - mts::kCoarseMin,
            Vst::ParameterInfo::kCanAutomate, mts_params::kUnitCoarse));

        snprintf(title, sizeof(title), "%s Octave", mts::kNoteNames[pc]);
        parameters.addParameter(new Vst::RangeParameter(
            USTRING(title), mts_params::kParamOctaveBase + pc, USTRING("oct"),
            mts::kOctaveMin, mts::kOctaveMax, 0.0,
            mts::kOctaveMax - mts::kOctaveMin,
            Vst::ParameterInfo::kCanAutomate, mts_params::kUnitOctave));

        snprintf(title, sizeof(title), "%s Play", mts::kNoteNames[pc]);
        auto *playParam = new Vst::StringListParameter(
            USTRING(title), mts_params::kParamPlayBase + pc, nullptr,
            Vst::ParameterInfo::kCanAutomate, mts_params::kUnitPlay);
        playParam->appendString(USTRING("Yes"));
        playParam->appendString(USTRING("No"));
        playParam->appendString(USTRING("Left"));
        playParam->appendString(USTRING("Right"));
        parameters.addParameter(playParam);

        snprintf(title, sizeof(title), "%s Slide", mts::kNoteNames[pc]);
        auto *noteSlideParam = new Vst::StringListParameter(
            USTRING(title), mts_params::kParamSlideBase + pc, nullptr,
            Vst::ParameterInfo::kCanAutomate, mts_params::kUnitSlide);
        noteSlideParam->appendString(USTRING("Off"));
        noteSlideParam->appendString(USTRING("On"));
        parameters.addParameter(noteSlideParam);
    }

    // MIDI Program Change -> Scene 1..8
    {
        auto *pcParam = new Vst::StringListParameter(
            USTRING("Program Change"), mts_params::kParamProgramChange, nullptr,
            Vst::ParameterInfo::kNoFlags);
        for (int i = 0; i < mts::kSceneCount; ++i) {
            char buf[16];
            snprintf(buf, sizeof(buf), "Scene %d", i + 1);
            pcParam->appendString(USTRING(buf));
        }
        parameters.addParameter(pcParam);
    }

    return kResultOk;
}

tresult PLUGIN_API OxoMtsController::terminate() {
    detachEngine();
    return EditControllerEx1::terminate();
}

tresult PLUGIN_API OxoMtsController::disconnect(Vst::IConnectionPoint *other) {
    detachEngine();
    return EditControllerEx1::disconnect(other);
}

tresult PLUGIN_API OxoMtsController::notify(Vst::IMessage *message) {
    if (message != nullptr && std::strcmp(message->getMessageID(), "OxoMtsEngineHooks") == 0) {
        if (Vst::IAttributeList *attrs = message->getAttributes()) {
            int64 ptr = 0;
            if (attrs->getInt("enginePtr", ptr) == kResultOk && ptr != 0) {
                detachEngine();
                engine_ = reinterpret_cast<vst3::OxoMtsVst3Engine *>(static_cast<intptr_t>(ptr));
                engine_->SetParameterReportHandler([this](Vst::ParamID id, double norm) {
                    beginEdit(id);
                    performEdit(id, norm);
                    setParamNormalized(id, norm);
                    endEdit(id);
                });
                engine_->SetParameterSyncHandler([this](Vst::ParamID id, double norm) {
                    setParamNormalized(id, norm);
                });
                engine_->SyncAllParametersToController();
                return kResultOk;
            }
        }
    }
    return EditControllerEx1::notify(message);
}

tresult PLUGIN_API OxoMtsController::setComponentState(IBStream *state) {
    if (state == nullptr) return kResultFalse;
    std::vector<uint8_t> buffer;
    uint8_t chunk[4096];
    while (true) {
        int32 read = 0;
        if (state->read(chunk, static_cast<int32>(sizeof(chunk)), &read) != kResultOk || read <= 0) {
            break;
        }
        buffer.insert(buffer.end(), chunk, chunk + read);
        if (read < static_cast<int32>(sizeof(chunk))) break;
    }
    if (buffer.empty()) return kResultOk;
    const std::string text(reinterpret_cast<const char *>(buffer.data()), buffer.size());
    mts::Preset p;
    if (mts::DecodePresetString(text, p) != mts::DecodeError::Ok) {
        return kResultOk;
    }
    setParamNormalized(mts_params::kParamScene, mts_params::SceneToNormalized(p.activeScene));
    setParamNormalized(mts_params::kParamBypass, p.bypass ? 1.0 : 0.0);
    setParamNormalized(mts_params::kParamMasterTune, mts_params::MasterTuneToNormalized(p.masterTuneDeciHz));
    setParamNormalized(mts_params::kParamLaunchGrid, mts_params::LaunchGridToNormalized(p.launchGridSixteenths));
    setParamNormalized(mts_params::kParamSlideTime, mts_params::SlideTimeToNormalized(p.slideTimeMs));
    const auto &sc = p.scenes[p.activeScene];
    for (int pc = 0; pc < mts::kNoteCount; ++pc) {
        setParamNormalized(mts_params::kParamFineBase + pc, mts_params::FineToNormalized(sc.notes[pc].fine));
        setParamNormalized(mts_params::kParamCoarseBase + pc, mts_params::CoarseToNormalized(sc.notes[pc].coarse));
        setParamNormalized(mts_params::kParamOctaveBase + pc, mts_params::OctaveToNormalized(sc.notes[pc].octave));
        setParamNormalized(mts_params::kParamPlayBase + pc, mts_params::PlayToNormalized(sc.notes[pc].play));
        setParamNormalized(mts_params::kParamSlideBase + pc, sc.notes[pc].slide ? 1.0 : 0.0);
    }
    return kResultOk;
}

IPlugView *PLUGIN_API OxoMtsController::createView(FIDString name) {
    if (name != nullptr && std::strcmp(name, Vst::ViewType::kEditor) == 0) {
#if SMTG_OS_MACOS
        return new OxoMtsEditorView(engine_);
#else
        return nullptr;
#endif
    }
    return nullptr;
}

tresult PLUGIN_API OxoMtsController::getMidiControllerAssignment(
    int32 busIndex,
    int16 /*channel*/,
    Vst::CtrlNumber midiControllerNumber,
    Vst::ParamID &id) {
    if (busIndex == 0 && midiControllerNumber == Vst::kCtrlProgramChange) {
        id = mts_params::kParamProgramChange;
        return kResultTrue;
    }
    return kResultFalse;
}

} // namespace oxo
