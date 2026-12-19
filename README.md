# FFmpeg static libraries for nxemu

Pre-built FFmpeg 8.1.4 static libraries for every platform nxemu builds on. All
platforms share the headers in `include/`.

Each build is a slim decode-only build: the H.264, HEVC, VP8, VP9 and AV1 decoders,
the `yadif` filter (with `buffer` and `buffersink`), and swscale. No debug
symbols. Automatic external-library detection is disabled, so a rebuild cannot
silently pick up libraries from the build machine.

FFmpeg's own AV1 decoder only decodes through a hardware decoder, so AV1 needs a
GPU with AV1 support. AV1 is used by Switch 2 titles.

| Platform | Folder | Hardware decoding |
| --- | --- | --- |
| Windows x64 | `lib/windows-x64/` | D3D11VA, DXVA2: H.264, HEVC, VP9, AV1 |
| Linux x64 | `lib/linux-x64/` | VA-API, NVDEC: H.264, HEVC, VP8, VP9, AV1. Vulkan: H.264, HEVC, VP9, AV1 |
| Linux ARM64 | `lib/linux-arm64/` | Same as Linux x64 |
| macOS ARM64 | `lib/macos-arm64/` | VideoToolbox: H.264, HEVC, VP9, AV1 |
| Android arm64-v8a | `lib/arm64-v8a/` | MediaCodec decoders: H.264, HEVC, VP9, AV1 |

Every folder has a `BUILDINFO.txt` with the FFmpeg version, the toolchain and the
configuration of the build, and the LGPL licence.

## Windows x64

Built with MSVC and the static `/MT` runtime. The folder has `libavcodec.lib`,
`libavfilter.lib`, `libavutil.lib` and `libswscale.lib`, and also
`libavformat.lib`, `libavdevice.lib` and `libswresample.lib` so existing Visual
Studio link lines keep working.

In Visual Studio:
1. Add to Additional Include Directories: `$(SolutionDir)external\ffmpeg\include`
2. Add to Additional Library Directories: `$(SolutionDir)external\ffmpeg\lib\windows-x64`
3. Add to Additional Dependencies: `libavcodec.lib libavfilter.lib libavutil.lib libswscale.lib`
4. Set Runtime Library to `/MT`

To rebuild, install Visual Studio 2022 with the C++ desktop workload and
[MSYS2](https://www.msys2.org/) with NASM and Make (`pacman -S --needed nasm make`),
then run:

```bat
build_windows_x64.bat
```

The script loads the MSVC x64 environment, then runs `build_windows_x64.sh` in
MSYS2. It downloads the FFmpeg release, checks its SHA-256, configures and builds
it, and copies the libraries, `BUILDINFO.txt` and the LGPL licence to
`lib/windows-x64/`. It warns if the built headers differ from `include/`. It also
works with a non-English Visual Studio.

Optional environment variables:
- `VCVARS` - path to `vcvars64.bat` (default: Visual Studio 2022 Community)
- `MSYS2_ROOT` - MSYS2 install folder (default: `C:\msys64`)
- `FFMPEG_BUILD_DIR` - build folder (default: `/tmp/nxemu-ffmpeg-windows-x64` in MSYS2).
  Source paths are stored in the libraries, so avoid folders that contain personal names.
- `FFMPEG_ARCHIVE` - an already downloaded `ffmpeg-8.1.4.tar.xz`
- `JOBS` - parallel build jobs (default: number of processors)

## Linux x64 and ARM64

`lib/linux-x64/` and `lib/linux-arm64/` contain six static libraries. Link them in
dependency order, `avfilter avformat avcodec swscale swresample avutil`, followed by
`-lva-drm -lva -lm -pthread -ldl`.

VA-API needs libva, libva-drm and a compatible driver. NVDEC and Vulkan Video load
their drivers at runtime. Hardware codec and profile support depends on the
installed driver and GPU. Software decoding remains available for H.264, HEVC,
VP8 and VP9. x64 uses the x86 assembly, ARM64 targets ARMv8-A with NEON. Both
build with size optimization and strip unneeded symbols.

Install a C toolchain, Git, Make, pkg-config, NASM (x64) and the libva development
files, for example `build-essential git pkg-config nasm libva-dev` on Debian or
Ubuntu, then run:

```sh
./build_linux.sh x64
./build_linux.sh arm64
```

For cross-compiling ARM64 from x64, set `CROSS_PREFIX=aarch64-linux-gnu-` and point
`PKG_CONFIG_LIBDIR` to the ARM64 libva pkg-config directories. Set
`PKG_CONFIG_SYSROOT_DIR` if those files are in a separate sysroot. If the linker
cannot find libva's indirect dependencies, pass
`LDFLAGS="-L/path/to/arm64/lib -Wl,-rpath-link,/path/to/arm64/lib"`.
The script fetches pinned FFmpeg, NVIDIA codec headers and Vulkan headers commits,
and records the build in `BUILDINFO.txt`. The published libraries were built on
Ubuntu 24.04, like nxemu's Linux CI.

## macOS ARM64

`lib/macos-arm64/` has `libavcodec.a`, `libavfilter.a`, `libavutil.a` and
`libswscale.a`. Link the CoreFoundation, CoreMedia, CoreVideo and VideoToolbox
frameworks. Streams that VideoToolbox does not support fall back to software
decoding, except AV1, which needs an Apple GPU with AV1 decoding (M3 and later).

On an Apple Silicon Mac, rebuild with:

```sh
./build_macos_arm64.sh
```

`MACOSX_DEPLOYMENT_TARGET` may be set when rebuilding. It defaults to `11.0`, the
first macOS release supporting Apple Silicon. The rebuild checks that the requested
hardware accelerators were enabled before installing the archives.

The `Build macOS arm64 libraries` workflow runs the same script on a GitHub macOS
runner, links a test program against the archives, and uploads `lib/macos-arm64/`
as an artifact. It runs when the script or the workflow changes, or by hand.

## Android arm64-v8a

`lib/arm64-v8a/` contains the same six libraries as Linux, built with the Android
NDK for API level 28. They include the `h264_mediacodec`, `hevc_mediacodec`,
`vp9_mediacodec` and `av1_mediacodec` decoders, which nxemu selects with
`NXEMU_ENABLE_ANDROID_MEDIACODEC`, and the software H.264, HEVC, VP8 and VP9
decoders. VP8 stays on software decoding, because VP8 MediaCodec has
game-specific crashes. Link `-landroid -lmediandk -llog -lm`.

On Linux or macOS, rebuild with:

```sh
ANDROID_NDK_HOME=/path/to/ndk ./build_android_arm64.sh
```

The published libraries were built with NDK 30.0.16248370, the version nxemu's
Android CI uses.
