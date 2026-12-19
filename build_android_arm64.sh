#!/usr/bin/env bash
# Usage: ANDROID_NDK_HOME=/path/to/ndk NXEMU_BUILD_JOBS=4 ./build_android_arm64.sh
set -euo pipefail
FFMPEG_VERSION=8.1.4
EXPECTED_HASH=8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${FFMPEG_BUILD_DIR:-${TMPDIR:-/tmp}/nxemu-ffmpeg-android-$FFMPEG_VERSION}"
OUTPUT_DIR="$SCRIPT_DIR/lib/arm64-v8a"
case "$(uname -s)" in
    Darwin) HOST_TAG=darwin-x86_64 ;;
    Linux) HOST_TAG=linux-x86_64 ;;
    *) echo 'Build Android archives on macOS or Linux.' >&2; exit 1 ;;
esac
TOOLCHAIN="${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/$HOST_TAG/bin"
CC="$TOOLCHAIN/aarch64-linux-android28-clang"
test -x "$CC"
mkdir -p "$BUILD_DIR"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
ARCHIVE="${FFMPEG_ARCHIVE:-$BUILD_DIR/ffmpeg-$FFMPEG_VERSION.tar.xz}"
if [ ! -f "$ARCHIVE" ]; then curl -fL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" -o "$ARCHIVE"; fi
if command -v sha256sum >/dev/null; then HASH_TOOL=sha256sum; else HASH_TOOL='shasum -a 256'; fi
test "$($HASH_TOOL "$ARCHIVE" | awk '{print $1}')" = "$EXPECTED_HASH"
if [ ! -f "$BUILD_DIR/ffmpeg-$FFMPEG_VERSION/configure" ]; then tar -xf "$ARCHIVE" -C "$BUILD_DIR"; fi
rm -rf "$BUILD_DIR/objects" "$BUILD_DIR/install"
mkdir -p "$BUILD_DIR/objects"
cd "$BUILD_DIR/objects"
# VP8 stays on the FFmpeg software decoder: VP8 MediaCodec has game-specific crashes.
# FFmpeg's own AV1 decoder only works through a hwaccel, so AV1 uses av1_mediacodec.
DECODERS=h264,hevc,vp8,vp9,aac,mp3,h264_mediacodec,hevc_mediacodec,vp9_mediacodec,av1_mediacodec
PARSERS=h264,hevc,vp8,vp9,av1,aac,mpegaudio
CONFIGURE_ARGS=(
    "--prefix=$BUILD_DIR/install"
    --enable-cross-compile --target-os=android --arch=aarch64 --cpu=armv8-a
    "--cc=$CC" "--cxx=$TOOLCHAIN/aarch64-linux-android28-clang++"
    --host-cc=/usr/bin/cc "--ar=$TOOLCHAIN/llvm-ar"
    "--ranlib=$TOOLCHAIN/llvm-ranlib" "--nm=$TOOLCHAIN/llvm-nm" "--strip=$TOOLCHAIN/llvm-strip"
    --enable-static --disable-shared --enable-pic --disable-programs --disable-doc
    --disable-debug --disable-network --disable-autodetect --disable-everything
    --disable-avdevice --enable-avcodec --enable-avformat
    --enable-avutil --enable-avfilter --enable-swscale --enable-swresample
    --enable-mediacodec --enable-jni
    "--enable-decoder=$DECODERS"
    --enable-demuxer=mov,matroska "--enable-parser=$PARSERS"
    --enable-protocol=file,pipe --enable-bsf=h264_mp4toannexb --enable-filter=yadif
)
"$BUILD_DIR/ffmpeg-$FFMPEG_VERSION/configure" "${CONFIGURE_ARGS[@]}"
for feature in H264_MEDIACODEC_DECODER HEVC_MEDIACODEC_DECODER VP9_MEDIACODEC_DECODER AV1_MEDIACODEC_DECODER NEON; do
    grep -qE "^#define (CONFIG|HAVE)_${feature} 1$" config_components.h config.h
done
! grep -q '^#define CONFIG_VP8_MEDIACODEC_DECODER 1$' config_components.h
make -j"${NXEMU_BUILD_JOBS:-2}"
make install
# Replace all six archives together; retain the shared headers and other platforms.
for library in avcodec avformat avfilter avutil swscale swresample; do
    test -s "$BUILD_DIR/install/lib/lib$library.a"
done
cat > "$BUILD_DIR/BUILDINFO.txt" <<INFO
version=$FFMPEG_VERSION
sha256=$EXPECTED_HASH
platform=android-arm64-v8a
api_level=28
ndk=$(sed -n 's/^Pkg.Revision *= *//p' "$ANDROID_NDK_HOME/source.properties")
cpu=armv8-a
decoders=$DECODERS
parsers=$PARSERS
demuxers=mov,matroska
filters=buffer,buffersink,yadif
link_flags=-landroid -lmediandk -llog -lm
shared=disabled
autodetect=disabled
INFO
mkdir -p "$OUTPUT_DIR"
cp "$BUILD_DIR/install/lib/"*.a "$BUILD_DIR/BUILDINFO.txt" "$OUTPUT_DIR/"
cp "$BUILD_DIR/ffmpeg-$FFMPEG_VERSION/COPYING.LGPLv2.1" "$OUTPUT_DIR/"
