# FFmpeg Static Libraries for Windows

Pre-built FFmpeg 7.0.3 static libraries compiled with MSVC and the static `/MT` runtime.

Slim build for nxemu: the H.264, HEVC, VP8, VP9 and AV1 decoders, the `yadif`,
`buffer` and `buffersink` filters, and swscale. D3D11VA and DXVA2 hardware
decoding is enabled for H.264, HEVC, VP9 and AV1. VP8 decodes in software.
FFmpeg's AV1 decoder only decodes through a hardware decoder, so AV1 needs a GPU
with AV1 support. AV1 is used by Switch 2 titles. No debug symbols (`--disable-debug`).

## Contents
The libraries are in `lib/windows-x64/`:
- **libavcodec.lib** - Decoding
- **libavfilter.lib** - Filters (yadif deinterlace)
- **libavutil.lib** - Utilities
- **libswscale.lib** - Scaling/conversion (VIC)
- **BUILDINFO.txt** - FFmpeg version and SHA-256, compiler and NASM versions,
  and the configure line of the build

`libavformat.lib`, `libavdevice.lib`, and `libswresample.lib` are also
installed so existing Visual Studio link lines keep working.

## Configuration
- FFmpeg version: 7.0.3
- Compiler: MSVC (Visual Studio 2022)
- Runtime: `/MT` (static)
- Platform: x64
- Debug symbols: disabled

## Rebuilding on Windows

Requirements:
- Visual Studio 2022 with the C++ desktop workload
- [MSYS2](https://www.msys2.org/) with NASM and Make: `pacman -S --needed nasm make`

Run:

```bat
build_windows_x64.bat
```

The script loads the MSVC x64 environment, then runs `build_windows_x64.sh` in
MSYS2. It downloads the FFmpeg 7.0.3 release, checks its SHA-256, configures and
builds it, and copies the libraries, `BUILDINFO.txt` and the LGPL licence to
`lib/windows-x64/`.
It warns if the built headers differ from `include/`.

Optional environment variables:
- `VCVARS` - path to `vcvars64.bat` (default: Visual Studio 2022 Community)
- `MSYS2_ROOT` - MSYS2 install folder (default: `C:\msys64`)
- `FFMPEG_BUILD_DIR` - build folder (default: `/tmp/nxemu-ffmpeg-windows-x64` in MSYS2).
  Source paths are stored in the libraries, so avoid folders that contain personal names.
- `FFMPEG_ARCHIVE` - an already downloaded `ffmpeg-7.0.3.tar.xz`
- `JOBS` - parallel build jobs (default: number of processors)

## Usage in Visual Studio
1. Add to Additional Include Directories: `$(SolutionDir)external\ffmpeg\include`
2. Add to Additional Library Directories: `$(SolutionDir)external\ffmpeg\lib\windows-x64`
3. Add to Additional Dependencies: `libavcodec.lib libavfilter.lib libavutil.lib libswscale.lib`
4. Set Runtime Library to `/MT`

## macOS Apple Silicon

On an Apple Silicon Mac, rebuild the archives with:

```sh
./build_macos_arm64.sh
```

The script writes these files to `lib/macos-arm64/`:

- `libavcodec.a`
- `libavfilter.a`
- `libavutil.a`
- `libswscale.a`
- `BUILDINFO.txt`

The macOS build is intentionally minimal: static ARM64 libraries with the
H.264, HEVC, VP8 and VP9 decoders, the `yadif` filter, and swscale.
VideoToolbox is enabled explicitly for H.264 and VP9; unsupported
streams retain software decoding. CMake links the CoreFoundation, CoreMedia,
CoreVideo and VideoToolbox frameworks. The rebuild checks that the requested
hardware accelerators were enabled before installing the archives. Automatic
external-library detection is disabled so a rebuild cannot silently acquire
Homebrew or MacPorts dependencies.

`MACOSX_DEPLOYMENT_TARGET` may be set when rebuilding. It defaults to `11.0`,
the first macOS release supporting Apple Silicon.

## Linux ARM64

`lib/linux-arm64/` contains the same six static libraries as `lib/linux-x64/`.
Use the shared `include/` directory and link the archives in dependency order:
`avfilter avformat avcodec swscale swresample avutil`. Link
`-lva-drm -lva -lm -pthread -ldl` after the archives.

The build targets ARMv8-A with NEON, keeps the H.264, HEVC, VP8 and VP9 software
decoders, and includes `yadif`, `scale` and `format`. It builds with size
optimization and strips unneeded symbols. The enabled hardware decoders are:

| Backend | Codecs |
| --- | --- |
| VA-API via DRM render nodes | H.264, HEVC, VP8, VP9 |
| NVIDIA NVDEC | H.264, HEVC, VP8, VP9 |
| Vulkan Video | H.264, HEVC |

VA-API requires libva, libva-drm and a compatible driver. NVDEC and Vulkan
Video load their drivers at runtime. Hardware codec and profile support
depends on the installed driver and GPU. Software decoding remains available.

On Linux ARM64, install a C toolchain, Git, Make, pkg-config, and the libva
development files (for example `build-essential git pkg-config libva-dev`
on Debian or Ubuntu), then run:

```sh
./build_linux_arm64.sh
```

For cross-compiling, set `CROSS_PREFIX=aarch64-linux-gnu-` and point
`PKG_CONFIG_LIBDIR` to the target libva pkg-config directories. Set
`PKG_CONFIG_SYSROOT_DIR` if those files are in a separate sysroot.
If the linker cannot find libva's indirect dependencies in that sysroot, pass
`LDFLAGS="-Wl,-rpath-link,/path/to/arm64/lib"` with the target library directory.
The script fetches pinned FFmpeg 7.0.3, NVIDIA codec headers and Vulkan headers,
and records the build configuration in `lib/linux-arm64/BUILDINFO.txt`.
