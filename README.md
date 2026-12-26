<p align="center"><img src="oxo_mts_preview.png" width="720" alt="Oxo MTS"></p>

YouTube demo: https://youtu.be/5puuMdWnUhM

# Oxo MTS

Quick open-source prototype messing around with [MTS-ESP](https://oddsound.com/mtsesp.php) — work in progress.

An **MTS-ESP Master** VST3 plugin built around a fast 12-note tuning and keyboard-mapping table with 8 host-quantized scenes, instead of a static `.scl`/`.kbm` loader.

Format: **macOS 14+ (VST3)** for now.

## Features

- **12-note scene table (`C`–`B`):**
  - **Octave** (`-2` to `+2`), **Coarse** (`-12` to `+12` st), **Fine** (`-100` to `+100` ct) — `Shift` for fine precision, double-click to reset, `Option`/`Alt` to edit all 12 columns relatively.
  - **Play:** `Yes` (play), `No` (mute / filter), `Left` / `Right` (snap to the closest active note on the left/right, wrapping across octaves). `Option`/`Alt` applies to all 12 columns.
  - **Slide:** per-note pitch glide into the next scene over **Slide Time** (`0 ms`–`4.0 s`), while unchecked notes change instantly. Click the `SLIDE` label or `Option`/`Alt`-click to toggle all 12.
  - **Rotate** (`<` / `>`) to shift the 12-note scale left or right by semitone.
- **8 quantized scenes:**
  - Host-synced launch grid (`Now`, `1 beat`, `2 beats`, `1 bar`, `2 bars`, `4 bars`).
  - Drag to swap, `Option`/`Alt`-drag to copy, double-click to rename (with optional knob reset).
  - Right-click to Copy/Paste across instances, Rename, Reset, and Import/Export `.scl` + `.kbm`.
  - Host automation, MIDI Program Change (`0–7`), and optional MIDI note scene triggers (`C0`–`C2`).
- **Top bar:** 128-slot preset banks (`~/Music/Oxo Music/Oxo MTS/Presets/`), **Master Tune** (`415.0`–`465.0 Hz`, default `440.0 Hz`), **Slide Time**, **Bypass (12-TET)**, and live MTS-ESP client count.

## Requirements

- [ODDSound MTS-ESP](https://github.com/ODDSound/MTS-ESP) runtime (`libMTS.dylib` installed in `/Library/Application Support/MTS-ESP`)
- macOS with Xcode and CMake 3.25+
- Steinberg VST3 SDK (`v3.7.12_build_20`) in `third_party/vst3sdk`:

```sh
git clone --depth 1 --branch v3.7.12_build_20 --recurse-submodules --shallow-submodules \
  https://github.com/steinbergmedia/vst3sdk.git third_party/vst3sdk
```

## Building

```sh
make -C MtsCoreTests test   # C++17 core unit tests
./build_vst3.sh             # builds, validates, and installs OxoMts.vst3 into ~/Library/Audio/Plug-Ins/VST3
```

Pass `--no-install` to skip installing, or `--skip-validator` to skip the Steinberg VST3 validator.

## License

MIT License — see [LICENSE](LICENSE).

Third-party components: Steinberg VST3 SDK (MIT), ODDSound MTS-ESP C++ wrapper (0BSD/MIT-style permissive), nlohmann/json (MIT), Michroma font (SIL OFL).
