#include "OxoMtsCIDs.h"
#include "OxoMtsController.h"
#include "OxoMtsProcessor.h"

#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivsteditcontroller.h"
#include "public.sdk/source/main/pluginfactory.h"

#define stringPluginName "Oxo MTS"

using namespace Steinberg;
using namespace Steinberg::Vst;

BEGIN_FACTORY_DEF("Oxo", "https://oxo-music.com", "mailto:contact@oxo-music.com")

DEF_CLASS2(INLINE_UID_FROM_FUID(oxo::kOxoMtsProcessorUID),
           PClassInfo::kManyInstances,
           kVstAudioEffectClass,
           stringPluginName,
           Vst::kDistributable,
           Vst::PlugType::kInstrument,
           "1.0.0",
           kVstVersionString,
           oxo::OxoMtsProcessor::createInstance)

DEF_CLASS2(INLINE_UID_FROM_FUID(oxo::kOxoMtsControllerUID),
           PClassInfo::kManyInstances,
           kVstComponentControllerClass,
           stringPluginName "Controller",
           0,
           "",
           "1.0.0",
           kVstVersionString,
           oxo::OxoMtsController::createInstance)

END_FACTORY
