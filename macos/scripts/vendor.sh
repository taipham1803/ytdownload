#!/bin/bash
# Prepares the tools that ship inside the app, in build/vendor/runtime (Apple silicon).
# ffmpeg and LAME are built from source without GPL parts, so the result is LGPL.
set -euo pipefail
cd "$(dirname "$0")/.."
FFMPEG=9.1  FFMPEG_SHA=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
LAME=4.1    LAME_SHA=9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
NODE=v24.24.0 NODE_SHA=b44dda7ea8b483f634fc68905757ce3f75f20a52467d748a12dfc364eb605960
PYTHON=3.13
export MACOSX_DEPLOYMENT_TARGET=14.0
vendor=$PWD/build/vendor; runtime=$vendor/runtime
rm -rf "$vendor/src" "$vendor/out" "$runtime"
mkdir -p "$vendor"/{downloads,src,out} "$runtime"

fetch() { # url sha256
  local file="$vendor/downloads/$(basename "$1")"
  [ -f "$file" ] || curl -fsSL --retry 3 -o "$file" "$1"
  echo "$2  $file" | shasum -a 256 -c - >/dev/null || { echo "Bad checksum: $file" >&2; exit 1; }
}
fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" $FFMPEG_SHA & a=$!
fetch "https://downloads.sourceforge.net/project/lame/lame/$LAME/lame-$LAME.tar.gz" $LAME_SHA & b=$!
fetch "https://nodejs.org/dist/$NODE/node-$NODE-darwin-arm64.tar.xz" $NODE_SHA & c=$!
wait $a; wait $b; wait $c
for f in ffmpeg-$FFMPEG.tar.xz lame-$LAME.tar.gz node-$NODE-darwin-arm64.tar.xz; do tar -xf "$vendor/downloads/$f" -C "$vendor/src"; done
licenses=$runtime/licenses; mkdir -p "$licenses"

cd "$vendor/src/lame-$LAME"
./configure --prefix="$vendor/out" --disable-shared --enable-static --disable-frontend --disable-decoder >/dev/null
make -j6 >/dev/null 2>&1; make install >/dev/null 2>&1
cp COPYING "$licenses/LAME.txt"

cd "$vendor/src/ffmpeg-$FFMPEG"
./configure --prefix="$vendor/out" --disable-autodetect --disable-doc --disable-debug --disable-ffplay \
  --disable-network --disable-avdevice --enable-zlib --enable-libmp3lame \
  --extra-cflags="-I$vendor/out/include" --extra-ldflags="-L$vendor/out/lib" >/dev/null
make -j6 >/dev/null 2>"$vendor/ffmpeg.log"; make install >/dev/null 2>&1
cp COPYING.LGPLv2.1 "$licenses/ffmpeg.txt"
cp "$vendor/out/bin/ffmpeg" "$vendor/out/bin/ffprobe" "$runtime/"

cp "$vendor/src/node-$NODE-darwin-arm64/bin/node" "$runtime/"
cp "$vendor/src/node-$NODE-darwin-arm64/LICENSE" "$licenses/Node.js.txt"

UV_PYTHON_INSTALL_DIR="$vendor/python" uv python install --quiet --no-bin --managed-python $PYTHON
source=$(cd "$vendor"/python/cpython-$PYTHON.*-macos-aarch64-none && pwd -P)
cp -R "$source" "$runtime/python"
cd "$runtime/python"
cp lib/python$PYTHON/LICENSE.txt "$licenses/Python.txt"
rm -rf include share lib/pkgconfig lib/*.a lib/tcl* lib/tk* lib/libtcl* lib/libtk* lib/itcl* lib/thread* lib/python$PYTHON/{test,idlelib,tkinter,turtledemo,ensurepip,site-packages,lib2to3} lib/python$PYTHON/config-*
rm -f lib/python$PYTHON/lib-dynload/_tkinter*
find bin -type f ! -name "python$PYTHON" -delete; find bin -type l ! -name python3 -delete
find . -name __pycache__ -type d -prune -exec rm -rf {} +
otool -L bin/python$PYTHON | grep -q libpython || rm -f lib/libpython*
du -sh "$runtime"/*
