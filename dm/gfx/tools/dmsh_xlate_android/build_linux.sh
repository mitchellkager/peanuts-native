#!/bin/bash
# Linux port of dm/gfx/tools/dmsh_xlate_android/build.sh (zsh → bash)
# Usage: build.sh <output dir> [exe|lib|run|all]   (default all)
set -e
O=${1:?usage: build.sh <output dir> [exe|lib|run|all]}
WHAT=${2:-all}
HERE="$(cd "$(dirname "$0")" && pwd)"
NDK=${ANDROID_NDK_HOME:-/home/mkager/Downloads/android-sdk/ndk/28.2.13676358}
[ -d "$NDK/toolchains/llvm/prebuilt" ] || { echo "[RED] no Android NDK (set ANDROID_NDK_HOME)"; exit 1; }
export PATH="$(ls -d $NDK/toolchains/llvm/prebuilt/*/bin | head -1):$PATH"
export DOTNET_ROOT=/home/mkager/orca/banana-work/bananative/lib/dotnet
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1
mkdir -p "$O"; O="$(cd "$O" && pwd)"
mkdir -p "$HERE/obj" && python3 "$HERE/../xlate_tree.py" > "$HERE/obj/tree.sha"
pub() {
  local f=$1; shift
  rm -rf "$HERE/obj/Release/net10.0/linux-bionic-arm64/native"
  dotnet publish "$HERE/dmsh_xlate_android.csproj" -c Release -nologo -v quiet -o "$O/$f" "$@"
}
if [ "$WHAT" = "exe" ] || [ "$WHAT" = "all" ]; then pub exe; fi
if [ "$WHAT" = "lib" ] || [ "$WHAT" = "all" ]; then
  pub lib -p:NativeLib=Shared -p:OutputType=Library
  mv -f "$O/lib/dmsh_xlate.so" "$O/lib/libdmsh_xlate.so"
fi
if [ "$WHAT" = "run" ] || [ "$WHAT" = "all" ]; then
  mkdir -p "$O/run"
  clang --target=aarch64-linux-android33 -O2 -Wall -o "$O/run/xlate_run" "$HERE/xlate_run.c" -ldl
  clang --target=aarch64-linux-android33 -O2 -Wall -o "$O/run/spv_val_run" "$HERE/spv_val_run.c" -ldl
fi
ls -la "$O/exe" "$O/lib" "$O/run" 2>/dev/null | grep -E 'dmsh_xlate($|\.so$)|xlate_run$' || true
