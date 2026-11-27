#!/bin/bash
# Downloads and checks the sources listed in sources.txt, applies the patches.
# Usage: macos/fetch.sh <workdir>
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
W=$1; S=$W/src
mkdir -p $S/dl
grep -v '^#' $H/sources.txt | while IFS='|' read -r name url sha; do
  [ -z "$name" ] && continue
  f=$S/dl/$(basename "$url")
  [ -f $f ] || curl -fsSL --retry 3 -o $f "$url"
  echo "$sha  $f" | shasum -a 256 -c -
  [ -d $S/$name ] || tar xf $f -C $S
done
if [ ! -d $S/libplacebo ]; then
  git clone -q --depth 1 --branch v7.387.0 --recurse-submodules --shallow-submodules \
    https://code.videolan.org/videolan/libplacebo.git $S/libplacebo
  [ "$(git -C $S/libplacebo rev-parse HEAD)" = 275f7dea27924cdd34ab2e6c20e448b6bc4fab65 ]
fi
if [ ! -d $S/dav1d ]; then
  git clone -q --depth 1 --branch 1.5.1 https://code.videolan.org/videolan/dav1d.git $S/dav1d
  [ "$(git -C $S/dav1d rev-parse HEAD)" = 42b2b24fb8819f1ed3643aa9cf2a62f03868e3aa ]
fi
if [ ! -d $S/mpv ]; then
  git clone -q --depth 1 --branch v0.42.0 https://github.com/mpv-player/mpv.git $S/mpv
  [ "$(git -C $S/mpv rev-parse HEAD)" = b0841e8c4d156b8403dc1876c4cbd9011eb583f3 ]
fi
if [ ! -d $S/luajit ]; then
  git clone -q --branch v2.1 https://github.com/LuaJIT/LuaJIT.git $S/luajit
  git -C $S/luajit checkout -q 3bfb8fa4ab970b36d42d108ead04e92341c49998
fi
cd $S/mpv
for p in $H/patches/*.patch; do
  patch -p1 -N -l --dry-run -s < $p && patch -p1 -N -l -s < $p || echo "already applied: $p"
done
grep -q "if isApplication { DispatchQueue.main.sync" osdep/mac/app_hub.swift
grep -q "#if HAVE_VULKAN" video/out/mac/view.swift
# the open dialogs on macOS 10.15 (UTType is macOS 11+) are fixed in mpv itself since 0.41
grep -q "#available(macOS 11.0, \*)" osdep/mac/dialog.swift
