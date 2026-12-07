#!/bin/bash
# Linux port of android/ondevice/build.sh (zsh, macOS-specific).
# Builds the on-device packer's native side: Python 3.14, capstone, lz4,
# libnxpack.so, libzbicdec.so, libcra.so, libdmsh_spvn.so, libdmsh_rwspin.so,
# libunoodle.so, the translator (libdmsh_xlate.so), and SPIRV-Tools.
# Usage: build_linux.sh <work dir> [all|python|tools|zbic]
set -e

W=${1:?usage: build_linux.sh <work dir> [all|python|tools|zbic]}
WHAT=${2:-all}
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)

NDK=${ANDROID_NDK_HOME:-$(ls -d /home/mkager/Downloads/android-sdk/ndk/* 2>/dev/null | sort -V | tail -1)}
[ -d "$NDK/toolchains/llvm/prebuilt" ] || { echo "[RED] no Android NDK (set ANDROID_NDK_HOME)"; exit 1; }
BIN=$(ls -d "$NDK/toolchains/llvm/prebuilt"/*/bin | head -1)
CC="$BIN/clang --target=aarch64-linux-android33"
CXX="$BIN/clang++ --target=aarch64-linux-android33"
PYV=3.14.6

fetch() {
  local f=$W/dl/$(basename "$1")
  mkdir -p "$W/dl"
  [ -f "$f" ] || curl -sSfL -o "$f.part" "$1" && { [ -f "$f" ] || mv "$f.part" "$f"; }
  local actual=$(sha256sum "$f" | cut -d' ' -f1)
  [ "$actual" = "$2" ] || { echo "[RED] $f: SHA-256 mismatch"; exit 1; }
}

S=$W/stage

if [[ "$WHAT" == "all" || "$WHAT" == "python" ]]; then
  fetch "https://www.python.org/ftp/python/$PYV/python-$PYV-aarch64-linux-android.tar.gz" "38bbe77d3167b5cd554e03b1021324926f09f3825202b065951dd7638e9c37e5"
  fetch "https://files.pythonhosted.org/packages/dd/9c/28b11f64e2425774efb21c206a6e952cfce6e3e2ef3e4b63cdae32ccd8a5/capstone-5.0.7.tar.gz" "796bdd69b05fa124fc2aa2e74b9a0b3d4c4e7f3e02add5e583cf2f3bca282ede"
  fetch "https://files.pythonhosted.org/packages/57/51/f1b86d93029f418033dddf9b9f79c8d2641e7454080478ee2aab5123173e/lz4-4.4.5.tar.gz" "5f0b9e53c1e82e88c10d7c180069363980136b9d7a8306c4dca4f760d60c39f0"
  rm -rf "$W/src" "$W/py"; mkdir -p "$W/src" "$W/py"
  tar -xzf "$W/dl/python-$PYV-aarch64-linux-android.tar.gz" -C "$W/py"
  tar -xzf "$W/dl/capstone-5.0.7.tar.gz" -C "$W/src"
  tar -xzf "$W/dl/lz4-4.4.5.tar.gz" -C "$W/src"
  P=$W/py/prefix; INC=$P/include/python3.14; SFX=cpython-314-aarch64-linux-android.so
  S=$W/stage; rm -rf "$S" "$W/build"; mkdir -p "$S/lib" "$S/bin" "$S/python/lib" "$W/build"
  cp -R "$P/lib/python3.14" "$S/python/lib/"
  rm -rf "$S/python/lib/python3.14"/{test,idlelib,tkinter,turtledemo,ensurepip,lib2to3} "$S/python/lib/python3.14"/lib-dynload/_ctypes_test.$SFX "$S/python/lib/python3.14"/lib-dynload/*test*.$SFX
  SP=$S/python/lib/python3.14/site-packages; mkdir -p "$SP"

  # Capstone 5.0.7
  cmake -S "$W/src/capstone-5.0.7/src" -B "$W/build/capstone" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-33 \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DCAPSTONE_ARCHITECTURE_DEFAULT=OFF -DCAPSTONE_ARM64_SUPPORT=ON -DCAPSTONE_BUILD_TESTS=OFF -DCAPSTONE_BUILD_CSTOOL=OFF \
    -DCAPSTONE_INSTALL=OFF -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384" > "$W/build/capstone.log"
  ninja -C "$W/build/capstone" >> "$W/build/capstone.log"
  cp -R "$W/src/capstone-5.0.7/capstone" "$SP/"
  mkdir -p "$SP/capstone/lib"
  cp -L "$W/build/capstone/libcapstone.so" "$SP/capstone/lib/libcapstone.so"
  "$BIN/llvm-strip" --strip-debug "$SP/capstone/lib/libcapstone.so"

  # python-lz4 4.4.5
  L=$W/src/lz4-4.4.5; mkdir -p "$SP/lz4/block"
  cp "$L/lz4/__init__.py" "$L/lz4/version.py" "$SP/lz4/"
  cp "$L/lz4/block/__init__.py" "$SP/lz4/block/"
  EXT=(-shared -fPIC -O2 -I"$INC" -I"$L/lz4libs" -L"$P/lib" -lpython3.14 -Wl,-z,max-page-size=16384)
  $CC "${EXT[@]}" -o "$SP/lz4/_version.$SFX" "$L/lz4/_version.c" "$L/lz4libs/lz4.c" "$L/lz4libs/lz4hc.c"
  $CC "${EXT[@]}" -o "$SP/lz4/block/_block.$SFX" "$L/lz4/block/_block.c" "$L/lz4libs/lz4.c" "$L/lz4libs/lz4hc.c"
  mkdir -p "$SP/lz4/frame"; cp "$L/lz4/frame/"*.py "$SP/lz4/frame/"
  $CC "${EXT[@]}" -o "$SP/lz4/frame/_frame.$SFX" "$L/lz4/frame/_frame.c" "$L/lz4libs/lz4.c" "$L/lz4libs/lz4hc.c" "$L/lz4libs/lz4frame.c" "$L/lz4libs/xxhash.c"

  # libnxpack.so and test runner
  cp "$P/lib/libpython3.14.so" "$S/lib/"
  $CC -shared -fPIC -O2 -Wall -I"$INC" -o "$S/lib/libnxpack.so" "$HERE/dm_pack.c" -L"$P/lib" -lpython3.14 -Wl,-z,max-page-size=16384
  $CC -O2 -Wall -o "$S/bin/dm_pack_cli" "$HERE/dm_pack_cli.c" -L"$S/lib" -lnxpack -lpython3.14 -Wl,-rpath,'$ORIGIN/../lib'
  find "$S/python" -name __pycache__ -prune -exec rm -rf {} +

  # pack_worker (nxpack_worker, _nxaes, _nxyaz0)
  ANDROID_NDK_HOME="$NDK" sh "$REPO/dm/peanuts/pack_worker/build.sh" "$S" "$INC"
fi

if [[ "$WHAT" == "all" || "$WHAT" == "python" || "$WHAT" == "zbic" ]]; then
  [ -d "$S/lib" ] || { echo "[RED] $S has no lib/: run build_linux.sh $W python first"; exit 1; }
  rm -rf "$S/python/lib/python3.14/site-packages/zbic."* "$S/python/lib/python3.14/site-packages/zbic-"*.dist-info 2>/dev/null || true
  sh "$HERE/../../dm/third_party/zstd-zbic/build.sh" "$S/lib/libzbicdec.so" $CC -Wall
  "$BIN/llvm-strip" --strip-debug "$S/lib/libzbicdec.so"
  if grep -qaF "$HOME" "$S/lib/libzbicdec.so"; then echo "[RED] $S/lib/libzbicdec.so names this machine's home folder"; exit 1; fi

  # libcra.so
  $CC -shared -fPIC -O2 -Wall -Werror -ffile-prefix-map="$HERE/../.."=. -Wl,-soname,libcra.so -Wl,-z,max-page-size=16384 -o "$S/lib/libcra.so" "$HERE/../../dm/gfx/tools/cra_unscramble.c"
  "$BIN/llvm-strip" --strip-debug "$S/lib/libcra.so"
  if grep -qaF "$HOME" "$S/lib/libcra.so"; then echo "[RED] $S/lib/libcra.so names this machine's home folder"; exit 1; fi

  # libdmsh_spvn.so
  sh "$HERE/../../dm/gfx/tools/vk_android_spv_native/build.sh" "$S/lib/libdmsh_spvn.so" $CC
  "$BIN/llvm-strip" --strip-debug "$S/lib/libdmsh_spvn.so"
  if grep -qaF "$HOME" "$S/lib/libdmsh_spvn.so"; then echo "[RED] $S/lib/libdmsh_spvn.so names this machine's home folder"; exit 1; fi

  # libdmsh_rwspin.so
  sh "$HERE/../../dm/tools/rwspin_native/build.sh" "$S/lib/libdmsh_rwspin.so" $CC
  "$BIN/llvm-strip" --strip-debug "$S/lib/libdmsh_rwspin.so"
  if grep -qaF "$HOME" "$S/lib/libdmsh_rwspin.so"; then echo "[RED] $S/lib/libdmsh_rwspin.so names this machine's home folder"; exit 1; fi

  # libunoodle.so
  sh "$HERE/../../dm/third_party/ooz/build.sh" "$S/lib/libunoodle.so" $CXX
  "$BIN/llvm-strip" --strip-debug "$S/lib/libunoodle.so"
  if grep -qaF "$HOME" "$S/lib/libunoodle.so"; then echo "[RED] $S/lib/libunoodle.so names this machine's home folder"; exit 1; fi
fi

if [[ "$WHAT" == "all" || "$WHAT" == "tools" ]]; then
  [ -d "$S/lib" ] || { echo "[RED] $S has no lib/: run build_linux.sh $W python first"; exit 1; }
  G=$REPO/dm/gfx/tools/dmsh_xlate_android
  bash "$G/build_linux.sh" "$W/xlate" lib > "$W/xlate.log" 2>&1 || { tail -20 "$W/xlate.log"; echo "[RED] the translator did not build (log: $W/xlate.log)"; exit 1; }
  ANDROID_NDK_HOME="$NDK" bash "$G/build_spirv_tools.sh" "$W/spvtools" > "$W/spvtools.log" 2>&1 || { tail -20 "$W/spvtools.log"; echo "[RED] SPIRV-Tools did not build (log: $W/spvtools.log)"; exit 1; }
  cp "$W/xlate/lib/libdmsh_xlate.so" "$W/spvtools/libSPIRV-Tools-shared.so" "$S/lib/"
  python3 "$REPO/dm/gfx/tools/xlate_tree.py" --check-lib "$S/lib/libdmsh_xlate.so" || exit 1
fi

du -sh "$S/lib"/* "$S/python" "$S/bin"/* 2>/dev/null || true
echo "=== Stage complete: $S ==="
