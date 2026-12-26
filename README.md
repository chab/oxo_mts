# Oxo MTS

An open-source **MTS-ESP Master** VST3 plugin built around a fast, visual 12-note tuning & mapping table with 8 host-quantized scenes.

## Features

- **12-note Scene Table** (`C` to `B`):
  - **Fine** (`-100` to `+100` cents)
  - **Coarse** (`-12` to `+12` semitones)
  - **Octave** (`-2` to `+2` octaves)
  - **Play**: `Yes` (play), `No` (mute / filter), `Left` (snap to closest active key on the left, wrapping across octaves), `Right` (snap to closest active key on the right)
  - **Rotate** (`<` / `>`) to shift a scale or mode across the 12 keys
- **8 Quantized Scenes**:
  - Host-synced launch grid (`Now`, `1 beat`, `2 beats`, `1 bar`, `2 bars`, `4 bars`)
  - Drag to swap, `Option`/`Alt` + drag to copy
  - Double-click to rename (with optional reset of all knobs to 0)
  - Right-click to Copy / Paste across plugin instances, Rename, Reset, and Import / Export `.scl` + `.kbm`
  - Host automation (`Scene`, `Bypass`, `Master Tune`, `Launch Grid`, and active-scene note controls) + MIDI Program Change (`0..7`) / optional MIDI note triggers
- **Global Master Tune** (`415.0` to `465.0` Hz, default `440.0` Hz) + **Bypass (12-TET)**
- **128-slot Preset Banks** (folder = bank, Factory + User presets)

## Requirements

- [ODDSound MTS-ESP](https://github.com/ODDSound/MTS-ESP) runtime library (`libMTS.dylib` on macOS, `LIBMTS.dll` on Windows, `libMTS.so` on Linux)
- Steinberg VST3 SDK (`v3.7.12_build_20`) in `third_party/vst3sdk`

```bash
git clone --depth 1 --branch v3.7.12_build_20 --recurse-submodules --shallow-submodules \
  https://github.com/steinbergmedia/vst3sdk.git third_party/vst3sdk
```

## Build & Test (macOS)

```bash
make -C MtsCoreTests test
./build_vst3.sh
```

## Architecture & Contributing (Windows / Linux)

`MtsCore/` is pure header-only C++17 with zero platform dependencies (model, solver, quantized launcher, JSON preset codec, Scala `.scl`/`.kbm` codec, and `libMTSMaster` wrapper). `OxoMtsVST3/source/` contains the cross-platform VST3 processor, controller, and engine; only `OxoMtsEditorView.*` and `Shared/*.swift` are macOS-specific, making it straightforward to add a VSTGUI editor for Windows and Linux.
