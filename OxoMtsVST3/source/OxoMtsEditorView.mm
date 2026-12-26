#include "OxoMtsEditorView.h"

#include "OxoMtsVst3Engine.h"
#include "editor/OxoMtsVst3Bridge.h"
#include "pluginterfaces/gui/iplugview.h"

#import <AppKit/AppKit.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>

using namespace Steinberg;

namespace oxo {

namespace {
constexpr int kDefaultEditorWidth = 780;
constexpr int kFallbackEditorHeight = 344;
constexpr int kMinEditorWidth = 546; // 70%
constexpr int kMinEditorHeight = 1;

NSString *const kDefaultsSuiteName = @"com.oxo.music.oxomts";
NSString *const kEditorWidthDefaultsKey = @"oxo.editorWidth";

NSUserDefaults *SharedDefaults() {
    static NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kDefaultsSuiteName];
    return defaults ?: [NSUserDefaults standardUserDefaults];
}

int PreferredEditorWidth() {
    const NSInteger saved = [SharedDefaults() integerForKey:kEditorWidthDefaultsKey];
    return saved >= kMinEditorWidth ? static_cast<int>(saved) : kDefaultEditorWidth;
}

void RememberEditorWidth(int width) {
    if (width < kMinEditorWidth) return;
    NSUserDefaults *defaults = SharedDefaults();
    if ([defaults integerForKey:kEditorWidthDefaultsKey] != width) {
        [defaults setInteger:width forKey:kEditorWidthDefaultsKey];
    }
}

constexpr double kSettleSeconds = 1.0;

double Now() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}
} // namespace

OxoMtsEditorView::OxoMtsEditorView(vst3::OxoMtsVst3Engine *engine)
    : CPluginView(nullptr), engine_(engine) {
    double lastWidth = 0.0;
    double lastHeight = 0.0;
    if (engine != nullptr && engine->GetLastEditorSize(lastWidth, lastHeight)) {
        const int w = std::max(static_cast<int>(std::lround(lastWidth)), kMinEditorWidth);
        const double fitH = OxoMtsEditorFitContentHeight(static_cast<double>(w));
        const int h = fitH > 0
            ? std::max(static_cast<int>(std::lround(fitH)), kMinEditorHeight)
            : std::max(static_cast<int>(std::lround(lastHeight)), kMinEditorHeight);
        rect = ViewRect(0, 0, w, h);
        return;
    }
    const int width = PreferredEditorWidth();
    const double fitHeight = OxoMtsEditorFitContentHeight(static_cast<double>(width));
    const int height = fitHeight > 0
        ? std::max(static_cast<int>(std::lround(fitHeight)), kMinEditorHeight)
        : kFallbackEditorHeight;
    rect = ViewRect(0, 0, width, height);
    if (engine != nullptr) {
        engine->SetLastEditorSize(static_cast<double>(width), static_cast<double>(height));
    }
}

OxoMtsEditorView::~OxoMtsEditorView() {
    removedFromParent();
}

void OxoMtsEditorView::rememberSize() {
    if (engine_ != nullptr) {
        engine_->SetLastEditorSize(static_cast<double>(rect.getWidth()), static_cast<double>(rect.getHeight()));
    }
    RememberEditorWidth(rect.getWidth());
}

tresult PLUGIN_API OxoMtsEditorView::isPlatformTypeSupported(FIDString type) {
    if (type != nullptr && std::strcmp(type, kPlatformTypeNSView) == 0) {
        return kResultTrue;
    }
    return kResultFalse;
}

tresult PLUGIN_API OxoMtsEditorView::canResize() {
    return kResultTrue;
}

tresult PLUGIN_API OxoMtsEditorView::checkSizeConstraint(ViewRect *newRect) {
    if (newRect == nullptr) return kInvalidArgument;
    const int clampedWidth = std::max(newRect->getWidth(), kMinEditorWidth);
    const double fitHeight = OxoMtsEditorFitContentHeight(static_cast<double>(clampedWidth));
    const int clampedHeight = fitHeight > 0
        ? std::max(static_cast<int>(std::lround(fitHeight)), kMinEditorHeight)
        : std::max(newRect->getHeight(), kMinEditorHeight);
    newRect->right = newRect->left + clampedWidth;
    newRect->bottom = newRect->top + clampedHeight;
    return kResultTrue;
}

tresult PLUGIN_API OxoMtsEditorView::onSize(ViewRect *newSize) {
    if (newSize == nullptr) return kInvalidArgument;
    const bool changed = newSize->getWidth() != rect.getWidth();
    rect = *newSize;

    if (requestedWidth_ >= 0 && std::abs(requestedWidth_ - rect.getWidth()) <= 1) {
        requestedWidth_ = -1;
        rememberSize();
    } else if (changed && nsView_ != nullptr && Now() >= settledAt_) {
        rememberSize();
    }

    if (nsView_ != nullptr) {
        NSView *view = (__bridge NSView *)nsView_;
        NSRect frame = NSMakeRect(0, 0,
                                  static_cast<CGFloat>(rect.getWidth()),
                                  static_cast<CGFloat>(rect.getHeight()));
        if (!NSEqualRects(view.frame, frame)) {
            [view setFrame:frame];
        }
        [view setNeedsLayout:YES];
    }
    return kResultTrue;
}

void OxoMtsEditorView::attachedToParent() {
    NSView *parent = (__bridge NSView *)systemWindow;
    if (parent == nil || engine_ == nullptr || nsView_ != nullptr) return;
    OxoMtsVst3Hooks hooks = vst3::MakeEngineHooks(engine_);
    void *created = OxoMtsEditorViewCreate(&hooks,
                                           static_cast<double>(rect.getWidth()),
                                           static_cast<double>(rect.getHeight()));
    if (created == nullptr) return;
    NSView *view = (__bridge NSView *)created;
    view.frame = parent.bounds;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [parent addSubview:view];
    nsView_ = created;
    settledAt_ = Now() + kSettleSeconds;
    engine_->SetEditorResizeHandler([this](double width, double height) {
        requestHostResize(width, height);
    });
}

void OxoMtsEditorView::removedFromParent() {
    if (engine_ != nullptr) {
        engine_->SetEditorResizeHandler(nullptr);
    }
    if (nsView_ != nullptr) {
        OxoMtsEditorViewRelease(nsView_);
        nsView_ = nullptr;
    }
}

void OxoMtsEditorView::requestHostResize(double width, double height) {
    if (plugFrame == nullptr) return;
    ViewRect newRect(0, 0,
                     static_cast<int32>(std::lround(width)),
                     static_cast<int32>(std::lround(height)));
    checkSizeConstraint(&newRect);
    requestedWidth_ = newRect.getWidth();
    if (plugFrame->resizeView(this, &newRect) != kResultOk) {
        requestedWidth_ = -1;
    }
}

} // namespace oxo
