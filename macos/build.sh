#!/bin/zsh
# Builds libmpv and its dependencies for one architecture.
# Usage: MIN=<macOS> arch -<ARCH> /bin/zsh macos/build.sh <arm64|x86_64> <workdir>
# (run fetch.sh and tools.sh first)
set -euo pipefail
A=$1
W=$2
S=$W/src
B=$W/build/$A
P=$W/prefix/$A
T=$W/tools
mkdir -p $B $P

export PATH=$T/bin:$T/venv/bin:/usr/bin:/bin:/usr/sbin:/sbin
MIN=${MIN:-11.0}
export MACOSX_DEPLOYMENT_TARGET=$MIN
export CC="clang -arch $A" CXX="clang++ -arch $A" OBJC="clang -arch $A"
export CFLAGS="-O2 -mmacosx-version-min=$MIN"
export CXXFLAGS="$CFLAGS" OBJCFLAGS="$CFLAGS"
export LDFLAGS="-mmacosx-version-min=$MIN -headerpad_max_install_names -L$P/lib"
export CPPFLAGS="-I$P/include"
export PKG_CONFIG_LIBDIR=$P/lib/pkgconfig PKG_CONFIG_PATH=
J=$(sysctl -n hw.ncpu)

msetup() { # srcdir builddir [opts...]
  local src=$1 bld=$2; shift 2
  rm -rf $bld
  meson setup $bld $src --prefix=$P --libdir=lib --buildtype=release \
    --default-library=shared -Db_ndebug=true "$@"
  ninja -C $bld -j$J install
}

STEPS=(freetype fribidi harfbuzz libass dav1d ffmpeg libplacebo luajit mpv)
FROM=${FROM:-freetype}
step() { # skip until $FROM is reached
  (( ${STEPS[(Ie)$1]} >= ${STEPS[(Ie)$FROM]} )) || return 1
  echo "\n===== [$A] $1 =====" ; }

if step freetype; then
msetup $S/freetype-2.13.3 $B/freetype -Dzlib=internal -Dpng=disabled \
  -Dbzip2=disabled -Dbrotli=disabled -Dharfbuzz=disabled -Dtests=disabled
fi

if step fribidi; then
msetup $S/fribidi-1.0.16 $B/fribidi -Ddocs=false -Dtests=false -Dbin=false
fi

if step harfbuzz; then
msetup $S/harfbuzz-10.4.0 $B/harfbuzz -Dfreetype=enabled -Dglib=disabled \
  -Dgobject=disabled -Dcairo=disabled -Dchafa=disabled -Dicu=disabled \
  -Dgraphite2=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled \
  -Dintrospection=disabled -Dcoretext=disabled
fi

if step libass; then
rm -rf $B/libass; mkdir -p $B/libass; cd $B/libass
$S/libass-0.17.3/configure --prefix=$P --enable-shared --disable-static \
  --disable-fontconfig --enable-coretext --disable-require-system-font-provider \
  --disable-libunibreak --host=$( [[ $A == arm64 ]] && echo aarch64 || echo x86_64 )-apple-darwin
make -j$J
make install
fi

# FFmpeg's own av1 decoder only works with a hardware decoder (VideoToolbox
# decodes AV1 only on M3 and later), so without dav1d an AV1 video (a WebM from
# YouTube, for example) is black: mpv plays the audio and has no video.
if step dav1d; then
msetup $S/dav1d $B/dav1d -Denable_tools=false -Denable_examples=false \
  -Denable_tests=false -Denable_docs=false -Dlogging=false
fi

if step ffmpeg; then
rm -rf $B/ffmpeg; mkdir -p $B/ffmpeg; cd $B/ffmpeg
$S/ffmpeg-7.1.1/configure --prefix=$P --arch=$A --cc="clang -arch $A" \
  --cxx="clang++ -arch $A" --objcc="clang -arch $A" \
  --extra-cflags="$CFLAGS" --extra-ldflags="$LDFLAGS" \
  --enable-shared --disable-static --disable-programs --disable-doc \
  --disable-debug --enable-pic --enable-videotoolbox --enable-audiotoolbox \
  --enable-libdav1d \
  --disable-sdl2 --disable-xlib --disable-libxcb --disable-avdevice \
  --disable-postproc --pkg-config=pkg-config \
  --install-name-dir='@rpath'
make -j$J
make install
fi

if step libplacebo; then
msetup $S/libplacebo $B/libplacebo -Dvulkan=disabled -Dopengl=enabled \
  -Dd3d11=disabled -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled \
  -Ddovi=disabled -Dlibdovi=disabled -Ddemos=false -Dtests=false -Dbench=false \
  -Dfuzz=false -Dunwind=disabled -Dxxhash=disabled
fi

if step luajit; then
# static (linked into libmpv, one dylib less): the ytdl_hook of mpv is a Lua
# script, without Lua URLs (YouTube...) can't be opened
make -C $S/luajit clean
make -C $S/luajit -j$J amalg PREFIX=$P CC=clang TARGET_FLAGS="-arch $A" \
  MACOSX_DEPLOYMENT_TARGET=$MIN BUILDMODE=static
make -C $S/luajit install PREFIX=$P MACOSX_DEPLOYMENT_TARGET=$MIN
# (N): no error when nothing matches (zsh), the static build makes no dylib
rm -f $P/lib/libluajit-5.1*.dylib(N) $P/bin/luajit*(N)
fi

if step mpv; then
LDFLAGS="$LDFLAGS -Wl,-weak_framework,UniformTypeIdentifiers" msetup $S/mpv $B/mpv -Dlibmpv=true -Dcplayer=false -Dlua=luajit \
  -Djavascript=disabled -Dswift-build=enabled -Dmacos-media-player=disabled \
  -Dswift-flags="-target $( [[ $A == arm64 ]] && echo arm64 || echo x86_64 )-apple-macos$MIN" \
  -Dmanpage-build=disabled -Dvulkan=disabled -Dsdl2-audio=disabled \
  -Dsdl2-video=disabled -Dsdl2-gamepad=disabled -Dlibavdevice=disabled \
  -Dlibarchive=disabled -Duchardet=disabled -Dlcms2=disabled -Djpeg=disabled \
  -Dcdda=disabled -Ddvdnav=disabled -Dlibbluray=disabled -Drubberband=disabled \
  -Dzimg=disabled -Dvapoursynth=disabled -Ddvda=disabled -Dlibcurl=disabled \
  -Dsubrandr=disabled
fi

echo "\n===== [$A] DONE ====="
