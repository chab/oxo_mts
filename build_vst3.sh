#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR/OxoMtsVST3"
BUILD_DIR="$PROJECT_DIR/build"
PLUGIN_SRC="$BUILD_DIR/VST3/Release/OxoMts.vst3"
PLUGIN_DST_DIR="$HOME/Library/Audio/Plug-Ins/VST3"
DEVELOPER_DIR_PATH="/Applications/Xcode.app/Contents/Developer"

INSTALL=1
RUN_VALIDATOR=1
for arg in "$@"; do
  case "$arg" in
    --no-install) INSTALL=0 ;;
    --skip-validator) RUN_VALIDATOR=0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

echo "==> Repo root: $SCRIPT_DIR"
echo "==> Configuring VST3 project (Xcode generator)"
DEVELOPER_DIR="$DEVELOPER_DIR_PATH" cmake -S "$PROJECT_DIR" -B "$BUILD_DIR" -GXcode -DSMTG_CREATE_PLUGIN_LINK=OFF

echo "==> Building VST3 (Release)"
DEVELOPER_DIR="$DEVELOPER_DIR_PATH" cmake --build "$BUILD_DIR" --config Release -j 8

if [[ ! -d "$PLUGIN_SRC" ]]; then
  echo "ERROR: Built plugin not found at: $PLUGIN_SRC" >&2
  exit 1
fi

if [[ $RUN_VALIDATOR -eq 1 ]]; then
  VALIDATOR="$BUILD_DIR/bin/Release/validator"
  if [[ -x "$VALIDATOR" ]]; then
    echo "==> Running VST3 validator"
    "$VALIDATOR" "$PLUGIN_SRC"
  fi
fi

if [[ $INSTALL -eq 0 ]]; then
  echo "==> Done (--no-install: nothing copied to ~/Library)"
  exit 0
fi

echo "==> Installing to $PLUGIN_DST_DIR/OxoMts.vst3"
mkdir -p "$PLUGIN_DST_DIR"
rsync -a --delete "$PLUGIN_SRC" "$PLUGIN_DST_DIR/"
echo "==> Done"
echo "Installed: $PLUGIN_DST_DIR/OxoMts.vst3"
