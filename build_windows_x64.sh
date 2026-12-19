#!/usr/bin/env bash
# Builds the Windows x64 static libraries in lib/windows-x64/ with MSVC and the static /MT runtime.
# Run build_windows_x64.bat, which loads the MSVC environment and starts this script in MSYS2.
set -euo pipefail

FFMPEG_VERSION=8.1.4
EXPECTED_HASH=8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="$SCRIPT_DIR/lib/windows-x64"
# Source paths end up in the libraries (assert messages), so the default avoids user folders
BUILD_DIR="${FFMPEG_BUILD_DIR:-/tmp/nxemu-ffmpeg-windows-x64}"
JOBS="${JOBS:-${NUMBER_OF_PROCESSORS:-4}}"

for tool in cl.exe lib.exe nasm make curl tar; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: $tool is not on PATH. Run build_windows_x64.bat; install nasm and make" >&2
        echo "in MSYS2 with: pacman -S --needed nasm make" >&2
        exit 1
    fi
done

mkdir -p "$BUILD_DIR" "$OUTPUT_DIR"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
ARCHIVE="${FFMPEG_ARCHIVE:-$BUILD_DIR/ffmpeg-$FFMPEG_VERSION.tar.xz}"
if [ ! -f "$ARCHIVE" ]; then
    curl -fL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" -o "$ARCHIVE"
fi
test "$(sha256sum "$ARCHIVE" | awk '{print $1}')" = "$EXPECTED_HASH"
SOURCE_DIR="$BUILD_DIR/ffmpeg-$FFMPEG_VERSION"
rm -rf "$SOURCE_DIR" "$BUILD_DIR/objects" "$BUILD_DIR/install"
tar -xf "$ARCHIVE" -C "$BUILD_DIR"
# configure recognises MSVC by its English banner (VSLANG=1033), which needs Visual Studio's
# English language pack. Match the "Microsoft (R)" that every language prints instead.
sed -i "s/grep -q ^Microsoft/grep -q 'Microsoft (R)'/g; s/grep ^Microsoft/grep 'Microsoft (R)'/g" "$SOURCE_DIR/configure"
mkdir -p "$BUILD_DIR/objects"
cd "$BUILD_DIR/objects"

# configure under MSYS2 with MSVC needs relative temporary object paths
export TMPDIR=.

# The decoders nxemu's Host1x NVDEC emulation uses. AV1 is for Switch 2 games and decodes only
# through D3D11VA/DXVA2: FFmpeg's own AV1 decoder has no software path.
CONFIGURE_ARGS=(
    # The configure line is stored in the libraries: keep the prefix free of local paths
    --prefix=/ffmpeg
    --toolchain=msvc --arch=x86_64 --target-os=win32
    --enable-static --disable-shared --disable-debug --disable-programs
    --disable-doc --disable-htmlpages --disable-manpages --disable-podpages --disable-txtpages
    --disable-everything
    # nxemu's Windows link line names all seven libraries
    --enable-avcodec --enable-avdevice --enable-avfilter --enable-avformat --enable-avutil
    --enable-swresample --enable-swscale
    --enable-decoder=h264 --enable-decoder=hevc --enable-decoder=vp8 --enable-decoder=vp9
    --enable-decoder=av1
    --enable-parser=h264 --enable-parser=hevc --enable-parser=vp8 --enable-parser=vp9
    --enable-parser=av1
    # yadif runs in a filter graph; the buffer source and sink are always built in
    --enable-filter=yadif
    --enable-hwaccel=h264_d3d11va --enable-hwaccel=h264_d3d11va2 --enable-hwaccel=h264_dxva2
    --enable-hwaccel=hevc_d3d11va --enable-hwaccel=hevc_d3d11va2 --enable-hwaccel=hevc_dxva2
    --enable-hwaccel=vp9_d3d11va --enable-hwaccel=vp9_d3d11va2 --enable-hwaccel=vp9_dxva2
    --enable-hwaccel=av1_d3d11va --enable-hwaccel=av1_d3d11va2 --enable-hwaccel=av1_dxva2
    --extra-cflags=-MT
)
"$SOURCE_DIR/configure" "${CONFIGURE_ARGS[@]}"

for hwaccel in h264_d3d11va hevc_d3d11va vp9_d3d11va av1_d3d11va; do
    if ! grep -q "^#define CONFIG_${hwaccel^^}_HWACCEL 1" config_components.h; then
        echo "error: configure did not enable $hwaccel" >&2
        exit 1
    fi
done

# configure detects bcrypt, but nxemu does not link bcrypt.lib. There is no --disable-bcrypt;
# without it libavutil seeds its random numbers another way.
sed -i 's/#define HAVE_BCRYPT 1/#define HAVE_BCRYPT 0/' config.h
sed -i 's/^HAVE_BCRYPT=yes$/HAVE_BCRYPT=no/' ffbuild/config.mak
sed -i 's/%define HAVE_BCRYPT 1/%define HAVE_BCRYPT 0/' config.asm

make -j"$JOBS"
make install-libs install-headers DESTDIR="$BUILD_DIR/install"
INSTALL_DIR="$BUILD_DIR/install/ffmpeg"

# The MSVC build names its archives foo.lib; nxemu links libfoo.lib
for name in avcodec avdevice avfilter avformat avutil swresample swscale; do
    cp -f "$INSTALL_DIR/lib/$name.lib" "$OUTPUT_DIR/lib$name.lib"
done
cp -f "$SOURCE_DIR/COPYING.LGPLv2.1" "$OUTPUT_DIR/"

{
    echo "FFmpeg $FFMPEG_VERSION (sha256 $EXPECTED_HASH)"
    echo "Compiler: $(cl.exe 2>&1 | head -n 1 | tr -d '\r')"
    echo "NASM: $(nasm -v | tr -d '\r')"
    echo "Configure: ${CONFIGURE_ARGS[*]}"
} > "$OUTPUT_DIR/BUILDINFO.txt"

if ! diff -r -q --strip-trailing-cr "$INSTALL_DIR/include" "$SCRIPT_DIR/include" >/dev/null; then
    echo "warning: the installed headers differ from include/:" >&2
    diff -r -q --strip-trailing-cr "$INSTALL_DIR/include" "$SCRIPT_DIR/include" >&2 || true
fi

echo "Installed the Windows x64 libraries in $OUTPUT_DIR"
