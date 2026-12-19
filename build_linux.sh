#!/usr/bin/env bash
# Usage: ./build_linux.sh x64|arm64
set -euo pipefail

FFMPEG_VERSION=8.1.4
FFMPEG_COMMIT=b591b1fc0f69af869a2462963b96ef8aeeb456b6
NV_CODEC_HEADERS_COMMIT=c69278340ab1d5559c7d7bf0edf615dc33ddbba7 # n12.2.72.0
VULKAN_HEADERS_COMMIT=2642d51e1e9230720a74d8c76bc7b301e69881bf # v1.4.317
ARCH="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JOBS="${JOBS:-$(nproc)}"
CROSS_PREFIX="${CROSS_PREFIX:-}"

case "$ARCH" in
    x64) host_machine=x86_64 ffmpeg_arch=x86_64 cpu=x86-64 elf_machine="Advanced Micro Devices X86-64" simd=X86ASM ;;
    arm64) host_machine=aarch64 ffmpeg_arch=aarch64 cpu=armv8-a elf_machine=AArch64 simd=NEON ;;
    *) echo "usage: $0 x64|arm64" >&2; exit 1 ;;
esac
OUTPUT_DIR="$SCRIPT_DIR/lib/linux-$ARCH"

if [[ "$(uname -s)" != Linux ]]; then
    echo "error: run this script on Linux" >&2
    exit 1
fi

toolchain=()
if [[ -n "$CROSS_PREFIX" ]]; then
    : "${PKG_CONFIG_LIBDIR:?Set PKG_CONFIG_LIBDIR to the target pkg-config directories}"
    toolchain=(--enable-cross-compile "--cross-prefix=$CROSS_PREFIX")
elif [[ "$(uname -m)" != "$host_machine" ]]; then
    echo "error: set CROSS_PREFIX (e.g. aarch64-linux-gnu-) to cross-compile from this host" >&2
    exit 1
fi

if ! pkg-config --exists libva libva-drm; then
    echo "error: install the target libva and libva-drm development files" >&2
    exit 1
fi
if [[ "$ARCH" == x64 ]] && ! command -v nasm >/dev/null; then
    echo "error: install nasm" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nxemu-ffmpeg-linux-$ARCH.XXXXXX")"
cleanup() {
    if [[ "${KEEP_BUILD:-0}" == 1 ]]; then
        printf 'Keeping FFmpeg build directory: %s\n' "$WORK_DIR"
    else
        rm -rf -- "$WORK_DIR"
    fi
}
trap cleanup EXIT

fetch_commit() {
    local url="$1" commit="$2" dest="$3"
    git init -q "$dest"
    git -C "$dest" fetch -q --depth 1 "$url" "$commit"
    git -C "$dest" checkout -q --detach FETCH_HEAD
    test "$(git -C "$dest" rev-parse HEAD)" = "$commit"
}

fetch_commit https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_COMMIT" "$WORK_DIR/source"
# A shallow checkout has no tag, so give av_version_info() the release number like a tarball.
printf '%s\n' "$FFMPEG_VERSION" > "$WORK_DIR/source/VERSION"
fetch_commit https://github.com/FFmpeg/nv-codec-headers.git "$NV_CODEC_HEADERS_COMMIT" "$WORK_DIR/nv-codec-headers"
fetch_commit https://github.com/KhronosGroup/Vulkan-Headers.git "$VULKAN_HEADERS_COMMIT" "$WORK_DIR/vulkan-headers"
make -s -C "$WORK_DIR/nv-codec-headers" PREFIX="$WORK_DIR/headers" install
export PKG_CONFIG_PATH="$WORK_DIR/headers/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"

libraries=(avfilter avformat avcodec swscale swresample avutil)
decoders=h264,hevc,vp8,vp9,av1
filters=yadif,scale,format
hwaccels=h264_vaapi,hevc_vaapi,vp8_vaapi,vp9_vaapi,av1_vaapi
hwaccels+=,h264_nvdec,hevc_nvdec,vp8_nvdec,vp9_nvdec,av1_nvdec
hwaccels+=,h264_vulkan,hevc_vulkan,vp9_vulkan,av1_vulkan

mkdir "$WORK_DIR/build"
cd "$WORK_DIR/build"
"$WORK_DIR/source/configure" \
    --target-os=linux "--arch=$ffmpeg_arch" "--cpu=$cpu" --pkg-config=pkg-config "${toolchain[@]}" \
    --enable-static --disable-shared --enable-pic --enable-small \
    --disable-programs --disable-doc --disable-debug --disable-network \
    --disable-autodetect --disable-everything --disable-avdevice --disable-iconv \
    --enable-avcodec --enable-avfilter --enable-avformat --enable-avutil \
    --enable-swscale --enable-swresample \
    "--enable-decoder=$decoders" "--enable-parser=$decoders" \
    "--enable-filter=$filters" --enable-protocol=file \
    --enable-ffnvcodec --enable-cuda --enable-nvdec --enable-vaapi --enable-vulkan \
    "--enable-hwaccel=$hwaccels" \
    "--extra-cflags=-I../headers/include -I../vulkan-headers/include" \
    "--extra-ldflags=${LDFLAGS:-}"

# FFmpeg can silently drop an explicitly requested accelerator if a probe fails.
IFS=, read -ra accelerators <<< "$hwaccels"
for accel in "${accelerators[@]}"; do
    if ! grep -qx "#define CONFIG_${accel^^}_HWACCEL 1" config_components.h; then
        echo "error: FFmpeg configured without $accel" >&2
        exit 1
    fi
done
for feature in VAAPI_DRM "$simd"; do
    if ! grep -qx "#define HAVE_$feature 1" config.h; then
        echo "error: FFmpeg configured without $feature (see ffbuild/config.log with KEEP_BUILD=1)" >&2
        exit 1
    fi
done

make -j"$JOBS"
make install-headers DESTDIR="$WORK_DIR/install" prefix=/ >/dev/null
archives=()
for library in "${libraries[@]}"; do
    archive="lib$library/lib$library.a"
    "${CROSS_PREFIX}strip" --strip-unneeded "$archive"
    # Check every object in the archive, since the archive itself has no ELF machine field.
    machines="$(LC_ALL=C "${CROSS_PREFIX}readelf" -h "$archive" | sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p' | sort -u)"
    if [[ "$machines" != "$elf_machine" ]]; then
        echo "error: $archive does not contain only $elf_machine objects" >&2
        exit 1
    fi
    archives+=("$archive")
done

cat > BUILDINFO.txt <<INFO
version=$FFMPEG_VERSION
commit=$FFMPEG_COMMIT
platform=linux-$ARCH
cpu=$cpu
simd=$(tr '[:upper:]' '[:lower:]' <<< "$simd")
compiler=$("${CROSS_PREFIX}gcc" --version | head -n 1)
nv_codec_headers_commit=$NV_CODEC_HEADERS_COMMIT
vulkan_headers_commit=$VULKAN_HEADERS_COMMIT
libva_api_version=$(pkg-config --modversion libva)
link_flags=-lva-drm -lva -lm -pthread -ldl
decoders=$decoders
parsers=$decoders
filters=buffer,buffersink,$filters
hwaccels=$hwaccels
shared=disabled
autodetect=disabled
size_optimization=enabled
strip=unneeded
INFO

mkdir -p "$OUTPUT_DIR"
install -m 644 "${archives[@]}" BUILDINFO.txt "$WORK_DIR/source/COPYING.LGPLv2.1" "$OUTPUT_DIR/"

# The headers are shared by every platform. Report differences instead of
# overwriting them; generated platform headers may legitimately differ.
if ! diff -rq "$WORK_DIR/install/include" "$SCRIPT_DIR/include" >/dev/null 2>&1; then
    echo "warning: built headers differ from include/ (compare $WORK_DIR/install/include with KEEP_BUILD=1)" >&2
fi
printf 'Built FFmpeg %s for Linux %s in %s\n' "$FFMPEG_VERSION" "$ARCH" "$OUTPUT_DIR"
