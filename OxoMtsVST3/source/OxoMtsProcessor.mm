#include "OxoMtsProcessor.h"

#include "OxoMtsCIDs.h"
#include "OxoMtsVst3Engine.h"
#include "pluginterfaces/base/ibstream.h"
#include "pluginterfaces/vst/ivstmessage.h"

#include <vector>

using namespace Steinberg;

namespace oxo {

OxoMtsProcessor::OxoMtsProcessor()
    : engine_(std::make_unique<vst3::OxoMtsVst3Engine>()) {
    setControllerClass(kOxoMtsControllerUID);
}

OxoMtsProcessor::~OxoMtsProcessor() = default;

tresult PLUGIN_API OxoMtsProcessor::initialize(FUnknown *context) {
    tresult result = AudioEffect::initialize(context);
    if (result != kResultOk) {
        return result;
    }
    addAudioOutput(STR16("Stereo Out"), Vst::SpeakerArr::kStereo);
    addEventInput(STR16("MIDI In"), 16);
    return kResultOk;
}

tresult PLUGIN_API OxoMtsProcessor::terminate() {
    return AudioEffect::terminate();
}

tresult PLUGIN_API OxoMtsProcessor::setActive(TBool state) {
    engine_->SetActive(state != 0);
    return AudioEffect::setActive(state);
}

tresult PLUGIN_API OxoMtsProcessor::connect(Vst::IConnectionPoint *other) {
    tresult result = AudioEffect::connect(other);
    if (result != kResultOk) {
        return result;
    }
    if (Vst::IMessage *message = allocateMessage()) {
        message->setMessageID("OxoMtsEngineHooks");
        if (Vst::IAttributeList *attributes = message->getAttributes()) {
            attributes->setInt("enginePtr", static_cast<int64>(reinterpret_cast<intptr_t>(engine_.get())));
        }
        sendMessage(message);
        message->release();
    }
    return kResultOk;
}

tresult PLUGIN_API OxoMtsProcessor::getState(IBStream *state) {
    if (state == nullptr) return kResultFalse;
    std::vector<uint8_t> buffer;
    engine_->SaveHostState(buffer);
    if (buffer.empty()) return kResultOk;
    int32 written = 0;
    return state->write(buffer.data(), static_cast<int32>(buffer.size()), &written);
}

tresult PLUGIN_API OxoMtsProcessor::setState(IBStream *state) {
    if (state == nullptr) return kResultFalse;
    std::vector<uint8_t> buffer;
    uint8_t chunk[4096];
    while (true) {
        int32 read = 0;
        if (state->read(chunk, static_cast<int32>(sizeof(chunk)), &read) != kResultOk || read <= 0) {
            break;
        }
        buffer.insert(buffer.end(), chunk, chunk + read);
        if (read < static_cast<int32>(sizeof(chunk))) {
            break;
        }
    }
    if (!buffer.empty()) {
        engine_->LoadHostState(buffer.data(), buffer.size());
    }
    return kResultOk;
}

tresult PLUGIN_API OxoMtsProcessor::canProcessSampleSize(int32 symbolicSampleSize) {
    return symbolicSampleSize == Vst::kSample32 ? kResultTrue : kResultFalse;
}

tresult PLUGIN_API OxoMtsProcessor::setupProcessing(Vst::ProcessSetup &setup) {
    engine_->SetupProcessing(setup.sampleRate);
    return AudioEffect::setupProcessing(setup);
}

tresult PLUGIN_API OxoMtsProcessor::process(Vst::ProcessData &data) {
    engine_->Process(data);
    return kResultOk;
}

} // namespace oxo
