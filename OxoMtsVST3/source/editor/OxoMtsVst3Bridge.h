#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OxoMtsRuntimeSnapshot {
    uint64_t stateGeneration;
    int32_t activeScene;
    int32_t pendingScene;
    double launchProgress;
    int32_t masterStatus; // 0=Disconnected, 1=Connected, 2=ConflictNoIPC, 3=ConflictWithIPC, 4=LibraryMissing
    int32_t numClients;
    int32_t shouldUpdateLibrary;
    uint32_t midiPitchClassMask; // bits 0..11 for C..B
} OxoMtsRuntimeSnapshot;

typedef struct OxoMtsVst3Hooks {
    void *context;

    char *(*copyPresetJson)(void *context);
    int32_t (*applyPresetJson)(void *context, const char *jsonUtf8);

    void (*requestScene)(void *context, int32_t sceneIndex);
    void (*setNoteFine)(void *context, int32_t noteIndex, int32_t fine);
    void (*setNoteCoarse)(void *context, int32_t noteIndex, int32_t coarse);
    void (*setNoteOctave)(void *context, int32_t noteIndex, int32_t octave);
    void (*setNotePlay)(void *context, int32_t noteIndex, int32_t playMode);
    void (*setNoteSlide)(void *context, int32_t noteIndex, int32_t slide);
    void (*setMasterTune)(void *context, int32_t deciHz);
    void (*setSlideTimeMs)(void *context, int32_t slideTimeMs);
    void (*setBypass)(void *context, int32_t bypass);
    void (*setLaunchGrid)(void *context, int32_t sixteenths);
    void (*setMidiSceneTrigger)(void *context, int32_t triggerMode);

    void (*getRuntimeSnapshot)(void *context, OxoMtsRuntimeSnapshot *outSnapshot);
    int32_t (*retryMasterRegister)(void *context);
    int32_t (*reinitMasterRegister)(void *context);

    char *(*exportScalaScl)(void *context, int32_t sceneIndex);
    char *(*exportScalaKbm)(void *context, int32_t sceneIndex);
    int32_t (*importScala)(void *context,
                           int32_t sceneIndex,
                           const char *sclUtf8,
                           const char *kbmUtf8OrNull,
                           char *errBuf,
                           int32_t errBufSize);

    char *(*encodeSceneClipboard)(void *context, int32_t sceneIndex);
    int32_t (*decodeSceneClipboard)(void *context, int32_t sceneIndex, const char *jsonUtf8);

    void (*requestResize)(void *context, double width, double height);
    void (*freeString)(char *str);
} OxoMtsVst3Hooks;

// Implemented in Swift (OxoMtsVst3EditorBridge.swift) on macOS.
void *OxoMtsEditorViewCreate(const OxoMtsVst3Hooks *hooks, double width, double height);
void OxoMtsEditorViewRelease(void *nsViewHandle);
double OxoMtsEditorFitContentHeight(double width);

#ifdef __cplusplus
}
#endif
