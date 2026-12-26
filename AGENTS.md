# oxo_mts — AI catchup

Open-source (MIT) **MTS-ESP Master** VST3 instrument plugin: a fast 12-note
visual tuning & keyboard-mapping table with 8 host-quantized scenes.

STATUS: macOS VST3 (`OxoMts.vst3`, SwiftUI editor, macOS 14+). Platform-agnostic
C++17 core (`MtsCore/`) and cross-platform VST3 processor/controller ready for
Windows / Linux VSTGUI editors. No iPad/AUv3 target (iOS sandboxing prevents
cross-plugin `libMTS` IPC).

## Session rules

- Commit at every significant step. COMMIT MESSAGES: subject + body only,
  NO AI attribution lines/trailers.
- Keep `Shared/` and `MtsCore/` compiling with zero warnings.
- Answers terse. Filter build/test output.

## Repo layout

- `MtsCore/` — header-only C++17, zero OS deps:
  - `MtsModel.hpp` — `NoteTuning` (`fine` -100..+100, `coarse` -12..+12,
    `octave` -2..+2, `PlayMode`: `Yes`/`No`/`Left`/`Right`, `slide` bool),
    `Scene` (12 notes, `RotateLeft`/`RotateRight`, `ResetKnobs`, `ResetAll`),
    `Preset` (8 scenes, `masterTuneDeciHz` 4150..4650 default 4400 = 440.0 Hz,
    `slideTimeMs` 0..4000 default 250, `launchGridSixteenths`, `bypass`,
    `midiSceneTrigger`).
  - `MtsSolver.hpp` — computes 128-note Hz table + 128-note filter mask.
    `Left`/`Right` wrap across octaves and inherit the target active key's
    full tuning; `No` filters and supplies nearest lower active fallback Hz.
  - `MtsGlide.hpp` — per-note logarithmic-pitch (cents-linear) glide across
    scene switches for pitch classes with `fromScene.notes[pc].slide == true`.
  - `MtsQuantizer.hpp` — host-transport quantized scene launch
    (`0`=Now, `4`=1 beat, `8`=2 beats, `16`=1 bar, `32`=2 bars, `64`=4 bars),
    respecting host time signature; reports launch progress `[0, 1]`.
  - `MtsDocument.hpp` — JSON v1 (`oxo_mts_preset`, clipboard `oxo_mts_scene`).
  - `MtsScalaCodec.hpp` — Scala `.scl` + `.kbm` export & import (up to 12 notes).
  - `MtsMasterBridge.hpp` — RAII wrapper over ODDSound `libMTSMaster` (single
    master check, IPC crash-recovery reinit, missing library detection, client
    count, v1.03 metadata).
- `MtsCoreTests/` — standalone C++17 tests including live `libMTSMaster` ->
  `libMTSClient` roundtrip. `make -C MtsCoreTests test` (11 tests).
- `OxoMtsVST3/` — cross-platform VST3 Instrument plugin (`PlugType::kInstrument`,
  stereo silent out + 16-ch MIDI In, 65 automatable params + Program Change):
  - `source/OxoMtsCIDs.h`, `OxoMtsParamIDs.h`, `OxoMtsVst3Engine.h`,
    `OxoMtsProcessor.{h,mm}`, `OxoMtsController.{h,mm}`, `OxoMtsEntry.cpp`
  - macOS SwiftUI view: `OxoMtsEditorView.{h,mm}`, `editor/OxoMtsVst3Bridge.h`,
    `editor/OxoMtsVst3EditorBridge.swift`
- `Shared/` — macOS SwiftUI UI (`780x344` aspect-locked canvas):
  - Row order: `OCTAVE`, `COARSE`, `FINE` (`MtsMiniKnob`), `PLAY` (4 icons),
    `SLIDE` (per-note checkbox; click `SLIDE` label to toggle all 12)
  - Rotate `<` / `>` scale buttons, live MIDI key highlight
  - 8 Scene chips: click=quantized launch, double-click=rename + reset knobs
    dialog, drag=swap, Option+drag=copy, right-click=Copy/Paste (pasteboard
    `com.oxo.music.mts_scene`), Rename, Reset, Import/Export `.scl`+`.kbm`
  - 128-slot (4x32) Preset browser: folder = bank (`NNN_<name>.oxm`), bundled
    `Factory/` + user `~/Music/Oxo Music/Oxo MTS/Presets/<Bank>/`.
- `third_party/` — vendored `mts_esp/` (`libMTSMaster`/`libMTSClient`, permissive)
  and `nlohmann_json/` (MIT); gitignored `vst3sdk/` (v3.7.12_build_20).

## Build & verify

- Unit tests: `make -C MtsCoreTests test`
- macOS VST3 (Release + Steinberg validator + install to `~/Library/Audio/Plug-Ins/VST3/OxoMts.vst3`):
  `./build_vst3.sh` (`--no-install`, `--skip-validator`)
