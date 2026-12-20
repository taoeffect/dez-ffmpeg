# dez-ffmpeg

The `ffmpeg` and `ffprobe` programs that [Dez][dez] ships.  This repository
is a copy of the Shaka Project's [static-ffmpeg-binaries][shaka], with these
changes:

 - It builds only the three targets of Dez: Linux x64, Linux arm64, and
   macOS arm64.
 - It builds the Linux programs in `ubuntu:22.04` with glibc, not in Alpine
   with musl, and gives them the hardware video encoders of NVIDIA, Vulkan
   Video, and VA-API.  See "The Linux programs" and "Hardware encoders"
   below.
 - It adds zlib, FreeType, HarfBuzz, FriBidi, and libass, for PNG and for the
   `drawtext`, `subtitles`, and `ass` filters.  libass has no system font
   provider, so give the fonts in the filter options: `fontfile` (drawtext)
   or `fontsdir` (subtitles, ass).
 - It adds the Rubber Band Library, for the `rubberband` filter (tempo and
   pitch of audio), and vid.stab, for the `vidstabdetect` and
   `vidstabtransform` filters (video stabilization).  The Rubber Band
   Library uses its own FFT and resampler on every target, and vid.stab has
   no OpenMP.  The build workflow checks that `ffmpeg` runs these filters.
 - It has no network support, and so no mbedtls: Dez never lets ffmpeg use
   the network.  Only local protocols such as `file`, `pipe`, and `concat`
   are left.
 - It applies `ffmpeg-mpegts-stack.patch`, an upstream fix that is not in
   FFmpeg n9.0.2: without it, ffmpeg crashes on every MPEG-TS input when its
   threads have small stacks, as in the musl programs that Dez shipped
   before.  The build workflow checks that `ffmpeg` reads an MPEG-TS file.
 - Each release has the file `LICENSES.txt`: the license texts of ffmpeg and
   of each library in the programs, copied from the source code of the build
   (`build-scripts/91-licenses.sh`).  Dez ships it with the programs.  A
   library that moves or renames its license file stops the build.  The
   parts of nv-codec-headers, Vulkan-Headers, Implib.so, and dez-ffmpeg (for
   `libva-drm-stub.c`) are only in the Linux programs.  Dez checks the names
   of the parts against the `LIBRARIES` list of its `scripts/update-ffmpeg.js`:
   when a part comes or goes, change that list in the same way.
 - It does not have the issue and label workflows of the Shaka Project.
 - Its release files are named `macos` in place of `osx` (as in
   `ffmpeg-macos-arm64`), and the build logs and release notes give SHA-256
   sums in place of MD5 sums.
 - Once a week, the "Sync upstream" workflow merges the new commits of the
   Shaka Project, and moves the ffmpeg pin and each library that Dez adds to
   its newest stable tag that is at least 14 days old.  When both sides
   moved the ffmpeg pin, the merge keeps the newer one.  nv-codec-headers
   stays in its series 12.1 (see "Hardware encoders"), and Implib.so has no
   tags, so a person moves its pin, a commit.  A person moves the
   Vulkan-Headers pin too for now: FFmpeg n9.0.2, n9.0.3, and n9.1 do not
   compile with Vulkan-Headers 1.4.370 or newer (the comment in
   `sync-scripts/update-versions.sh` tells when the sync can move it again).
   The sync puts the result in one pull request, with a build of all
   targets.  It never tags: merge the pull request, then tag the release by
   hand.  Its steps are the scripts of `sync-scripts/`; you can run
   `update-versions.sh` and `merge-versions.sh` by hand too.

Each changed file has a "Changed for Dez" note, and each new file an "Added
for Dez" note.  The rest of this file, from "static-ffmpeg-binaries" on, is
the README of the Shaka Project.

## The Linux programs

A static musl program cannot load a GPU driver.  So the Linux programs are
built in an `ubuntu:22.04` container, and they use the glibc of the system.
The codec and filter libraries, the C++ runtime, and libgcc are still
static in the programs.  So the programs need:

 - glibc 2.35 or newer: Ubuntu 22.04, Debian 12, Fedora 36, and newer.
 - No library that is not a part of glibc.

`build-scripts/99-check-static.sh` stops the build when a program needs a
library other than `libc.so.6`, `libm.so.6`, `libmvec.so.1` (the vector
math library of glibc; the x64 programs need it), `libdl.so.2`,
`libpthread.so.0`, `librt.so.1`, and the loader (`ld-linux-*.so.*`), or a
glibc symbol newer than 2.35.

FFmpeg loads the libraries of a GPU only when it uses them.  So a computer
with no GPU, no GPU driver, and none of the libraries of "Hardware
encoders" runs the programs as before, with the software encoders.

To build with `build.sh` (see "Docker builds" below), use `ubuntu:22.04` in
place of `ubuntu:24.04`.  The programs of a newer Ubuntu can need its newer
glibc, and then the check fails.

## Hardware encoders

| Target | Encoders | What the computer needs |
| --- | --- | --- |
| Linux | NVENC: `h264_nvenc`, `hevc_nvenc`, `av1_nvenc` | An NVIDIA GPU, and the NVIDIA driver 530.41.03 or newer |
| Linux | Vulkan Video: `h264_vulkan`, `hevc_vulkan`, `av1_vulkan` | `libvulkan.so.1`, and a Vulkan 1.3 driver of the GPU with Vulkan Video encode |
| Linux | VA-API: `h264_vaapi`, `hevc_vaapi`, `av1_vaapi`, and more | libva 2.14 or newer (`libva.so.2`, `libva-drm.so.2`), a VA-API driver of the GPU, and a DRM render node such as `/dev/dri/renderD128` |
| macOS | VideoToolbox: `h264_videotoolbox`, `hevc_videotoolbox`, `prores_videotoolbox` | Nothing more |

The programs can also decode with these GPUs (`-hwaccel cuda`, `vaapi`,
`vulkan`, or `videotoolbox`), with the same needs.  They have no AMF, Intel
QSV, or VDPAU, and no Vulkan filters (these need a SPIR-V compiler in the
build).

NVENC: the build takes the headers of nv-codec-headers
(`build-scripts/15-nv-codec-headers.sh`).  The series of the headers sets
the oldest NVIDIA driver that works.  Series 12.1 needs driver 530.41.03.
It is the newest series that works with driver 535 of Debian 12, so the
weekly sync keeps the pin in this series.  With an older driver, FFmpeg
gives an error that names the driver it needs.

Vulkan Video: the build takes the headers of Vulkan-Headers
(`build-scripts/16-vulkan-headers.sh`).  The Vulkan headers of Ubuntu 22.04
are too old for FFmpeg.

VA-API: the programs do not need libva to start.  libva is not on every
Linux computer that runs Dez (on Ubuntu 22.04, WebKitGTK does not need it),
and with a normal link the programs would not start there, also not for a
software encode.  So the programs link stubs in place of libva
(`build-scripts/17-libva-stubs.sh`): the stubs of Implib.so for
`libva.so.2`, and `libva-drm-stub.c` for `libva-drm.so.2`.  They load libva
when FFmpeg opens a VA-API device.  With no libva, the stub prints "VA-API
is not available: libva-drm.so.2: cannot open shared object file", and
FFmpeg gives its normal error.  The stubs are made from libva 2.14 of Ubuntu
22.04.  With an older libva, a function that libva does not have ends the
program with `abort()`.  Ubuntu 22.04, Debian 12, and newer have libva 2.14
or newer.

`build-scripts/99-check-hwaccel.sh` checks the build flags and the hardware
encoders of each target, and that ffmpeg works with no GPU (the build
runners have none).  On Linux, it also tries each family of hardware
encoders (the attempt can fail, but not by a signal), and it runs VA-API
with a fake libva, to test the stubs.

[dez]: https://github.com/taoeffect/dez
[shaka]: https://github.com/shaka-project/static-ffmpeg-binaries


# static-ffmpeg-binaries

Static binaries of FFmpeg, for multiple OS &amp; CPU combinations, built from
source in a GitHub Actions workflow.

To download binaries, visit the [releases page][releases].


# License

The GitHub Actions workflows and other scripts in this repo are covered by the
Apache license.
Please see the [workflow source][workflow], [API client source][api-client],
[version script source][version-script], and see [the Apache license][apache]
for license details.

The resulting FFmpeg binaries are built using GPL libraries, and are therefore
published under the GPL license.
Please see the [releases page][releases] for binaries, and see [FFmpeg's GPL
license][gpl] for license details.


# How are they built?

FFmpeg and its key dependencies are all built from source and linked statically.
Each run of the GitHub Actions workflow logs the SHA-256 sums of the binaries,
and it places the SHA-256 sums into the release notes.  You can see how they
were built, and you can verify that they haven't been tampered with.  The sums
in the workflow logs, release notes, and the binaries should all match.
You can read the details in the [workflow source][workflow].

Minimal third-party GitHub Actions have been used in this workflow, to protect
against supply-chain attacks.  The following actions are used:

 - mxschmitt/action-tmate: Used only on failure to debug failed builds, and
   only if debug is configured at the repo level.


# Triggering a build

Update the version numbers as needed in the [version file][version-file], then
create a tag on the new commit.  Full builds will be triggered, and binaries
will be attached to a release on the new tag.


# Tag names

Tag names should follow the form of `$FFMPEG_VERSION-$WORKFLOW_RELEASE_NUMBER`.
For example, the first time we release a build based on FFmpeg n4.4, the tag
should be "n4.4-1".  If we need to update the dependencies, or change the
configuration, or make any other changes to the workflow that don't change the
FFmpeg version, the next release would be "n4.4-2".  When FFmpeg n4.5 is
released upstream, we could update to that and then tag "n4.5-1".


# Local builds

You can do these steps on your actual device, or on a virtual device or
container to avoid polluting your system.

1. Set up a build environment (packages, tools, etc) similar to what is done in
   the [workflow source][workflow] for your OS.
2. If you are using Linux or macOS, run `export SUDO=sudo`.
3. If you are using Linux, run `export RUNNER_OS=Linux`.
4. If you are using macOS, run `export RUNNER_OS=macOS`.
5. If you are using Linux, run `export RUNNER_OS=Windows`.
6. Set a temp path for `GITHUB_ENV`, for example `export GITHUB_ENV=/tmp/github.env`.
7. Create a build folder.  For example, `mkdir -p build`.  It does not need to
   be in the git working directory.
8. Change into that build directory.
9. Create a symlink to the repo root called `repo-src` to emulate the structure
   used by the workflow.  For example, if `build` is inside the repo, use
   `ln -s ../ repo-src`.
10. Run the build scripts in [`build-scripts`][] in numerical order.


# Docker builds

You can run the above steps automatically in an Ubuntu Docker container with:

```sh
rm -rf build
docker run --rm -v $(pwd):/src -w /src ubuntu:24.04 /src/build.sh
```

The build outputs will be in the `build/` folder, e.g.
`build/ffmpeg/ffmpeg` and `build/ffmpeg/ffprobe`.


[releases]: https://github.com/taoeffect/dez-ffmpeg/releases
[workflow]: https://github.com/taoeffect/dez-ffmpeg/blob/main/.github/workflows/release.yaml
[api-client]: https://github.com/shaka-project/static-ffmpeg-binaries/blob/main/api-client/main.js
[version-script]: https://github.com/taoeffect/dez-ffmpeg/blob/main/get-version.sh
[version-file]: https://github.com/taoeffect/dez-ffmpeg/blob/main/versions.txt
[apache]: https://github.com/taoeffect/dez-ffmpeg/blob/main/LICENSE
[gpl]: https://github.com/FFmpeg/FFmpeg/blob/master/COPYING.GPLv3
