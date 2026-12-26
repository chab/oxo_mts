#pragma once

#include "public.sdk/source/vst/vstaudioeffect.h"

#include <memory>

namespace oxo {

namespace vst3 {
class OxoMtsVst3Engine;
}

class OxoMtsProcessor : public Steinberg::Vst::AudioEffect {
public:
    OxoMtsProcessor();
    ~OxoMtsProcessor() override;

    static Steinberg::FUnknown *createInstance(void *) {
        return static_cast<Steinberg::Vst::IAudioProcessor *>(new OxoMtsProcessor());
    }

    Steinberg::tresult PLUGIN_API initialize(Steinberg::FUnknown *context) override;
    Steinberg::tresult PLUGIN_API terminate() override;
    Steinberg::tresult PLUGIN_API setActive(Steinberg::TBool state) override;
    Steinberg::tresult PLUGIN_API connect(Steinberg::Vst::IConnectionPoint *other) override;
    Steinberg::tresult PLUGIN_API getState(Steinberg::IBStream *state) override;
    Steinberg::tresult PLUGIN_API setState(Steinberg::IBStream *state) override;
    Steinberg::tresult PLUGIN_API canProcessSampleSize(Steinberg::int32 symbolicSampleSize) override;
    Steinberg::tresult PLUGIN_API setupProcessing(Steinberg::Vst::ProcessSetup &setup) override;
    Steinberg::tresult PLUGIN_API process(Steinberg::Vst::ProcessData &data) override;

private:
    std::unique_ptr<vst3::OxoMtsVst3Engine> engine_;
};

} // namespace oxo
