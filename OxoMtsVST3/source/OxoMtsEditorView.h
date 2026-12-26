#pragma once

#include "public.sdk/source/common/pluginview.h"

namespace oxo {

namespace vst3 {
class OxoMtsVst3Engine;
}

class OxoMtsEditorView : public Steinberg::CPluginView {
public:
    explicit OxoMtsEditorView(vst3::OxoMtsVst3Engine *engine);
    ~OxoMtsEditorView() override;

    Steinberg::tresult PLUGIN_API isPlatformTypeSupported(Steinberg::FIDString type) override;
    Steinberg::tresult PLUGIN_API canResize() override;
    Steinberg::tresult PLUGIN_API checkSizeConstraint(Steinberg::ViewRect *newRect) override;
    Steinberg::tresult PLUGIN_API onSize(Steinberg::ViewRect *newSize) override;

    void attachedToParent() override;
    void removedFromParent() override;

private:
    void rememberSize();
    void requestHostResize(double width, double height);

    vst3::OxoMtsVst3Engine *engine_ = nullptr;
    void *nsView_ = nullptr;
    double settledAt_ = 0.0;
    int requestedWidth_ = -1;
};

} // namespace oxo
