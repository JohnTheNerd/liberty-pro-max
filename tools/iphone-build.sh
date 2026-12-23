#!/bin/bash
# One-time source checkout preparation, also used after runtime changes.
# Xcode builds, signs, installs and runs the application independently.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/out/host/bin:/opt/homebrew/bin:$PATH"
[[ ! -f tools/local.env ]] || . tools/local.env
: "${LPM_TEAM:?Set LPM_TEAM in tools/local.env}"
: "${GTAIV_GAME_DIR:?Set GTAIV_GAME_DIR in tools/local.env}"
if [[ ! -s generated/table.cpp || ! -d generated/native ]]; then
  echo "Translate the PC copy with tools/lift.sh before generating the project." >&2
  exit 1
fi
[[ -d out/apple/prefix-ios ]] || PLATFORMS=ios tools/apple_deps.sh
args=()
if [[ -f out/apple/llvm22/include/llvm/Demangle/Demangle.h ]]; then
  args+=("-DRECOMP_LLVM_ROOT=$PWD/out/apple/llvm22")
fi
for lib in coremath softfloat; do
  if [[ -d out/apple/local-src/$lib-src ]]; then
    name=$(printf '%s' "$lib" | tr '[:lower:]' '[:upper:]')
    args+=("-DFETCHCONTENT_SOURCE_DIR_$name=$PWD/out/apple/local-src/$lib-src")
  fi
done
cmake --preset iphoneos -DFETCHCONTENT_UPDATES_DISCONNECTED=ON "${args[@]}"
cmake --build --preset iphoneos --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-6}" --target \
  recomp_runtime recomp_dsound recomp_bink recomp_dinput8 recomp_xinput recomp_d3d9 \
  recomp_xlive recomp_dbghelp recomp_wmvcore recomp_gfx
export GTAIV_GAME_DIR
out/venv/bin/python tools/prepare-iphone-resources.py
bundle_id=${LPM_BUNDLE_ID:-io.github.$(printf '%s' "$LPM_TEAM" | tr '[:upper:]' '[:lower:]').libertypromax}
printf 'DEVELOPMENT_TEAM = %s\nLPM_BUNDLE_ID = %s\n' "$LPM_TEAM" "$bundle_id" > out/iphone/Local.xcconfig
xcodegen generate --spec iphone.yml
