#!/bin/bash

# Copyright 2021 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Changed for Dez: zlib (PNG); libfreetype, libharfbuzz, libfribidi, and
# libass (the drawtext, subtitles, and ass filters); librubberband (the
# rubberband filter), with -lc++ in place of -lstdc++ on macOS; and libvidstab
# (the vidstabdetect and vidstabtransform filters).  No network support, and
# so no mbedtls: Dez never lets ffmpeg use the network, so the binary needs no
# network code, and no TLS library that needs security fixes.  The MPEG-TS
# fix of ffmpeg-mpegts-stack.patch on every platform.  On Linux with glibc:
# the NVENC, Vulkan Video, and VA-API encoders, a static C++ runtime and
# libgcc, and no ffmpeg-nvenc-jammy.patch.

set -e
set -x

tag=$(repo-src/get-version.sh ffmpeg)
git clone --depth 1 https://git.ffmpeg.org/ffmpeg.git -b "$tag"
cd ffmpeg

# FFmpeg n9.0.2 puts a 134 KB struct on the stack of the demuxer thread in
# pat_cb() and pmt_cb().  The static musl builds that Dez used before (128 KiB
# thread stacks) crashed on every MPEG-TS input.  This upstream commit fixes
# it.  The patch stays until the pinned tag has the commit.  Then this patch
# fails: remove it.
# https://github.com/FFmpeg/FFmpeg/commit/6edbe0d5af28c31f97a7a9ae4aee94a8b9d102ce
patch -p1 -i ../repo-src/ffmpeg-mpegts-stack.patch

# Set some OS-specific environment variables and flags.
if [[ "$RUNNER_OS" == "Linux" ]]; then
  if ../repo-src/is-alpine.sh; then
    # Truly static builds are only possible in musl-based Alpine Linux.
    # Go for a completely static binary, but this prevents the use of hardware
    # acceleration.
    export CFLAGS="-static"
    export LDFLAGS="-static"
  else
    # Changed for Dez: the programs need only the base libraries of glibc at
    # start.  FFmpeg loads the library of each hardware encoder when it is
    # used: NVENC (the headers of 15-nv-codec-headers.sh), Vulkan Video (the
    # headers of 16-vulkan-headers.sh), and VA-API (the stubs of
    # 17-libva-stubs.sh).  An explicit --enable stops configure when a part is
    # not found, so an encoder cannot go away with no error.
    PLATFORM_CONFIGURE_FLAGS="--enable-nvenc --enable-vulkan --enable-vaapi"
    # TODO: Is AMF an option for us in this context?

    # Link the C++ runtime and libgcc static, so that a different C++ runtime
    # on an older system cannot stop the programs at start.  ffmpeg links with
    # gcc, not g++, and gets -lstdc++ from the librubberband check of
    # configure and from x265.pc, so -static-libstdc++ does nothing.  Change
    # both to -l:libstdc++.a.  libstdc++ and librubberband need libm, which
    # g++ adds after libstdc++ and rubberband.pc does not give, so add -lm.
    # (x265.pc has -lm already.)  The greps stop the build when a line
    # changes, so that this fix is not lost with no notice.
    export LDFLAGS="-static-libgcc"
    sed -i -e '/require_pkg_config librubberband/s/-lstdc++/-l:libstdc++.a -lm/g' configure
    grep -q 'append librubberband_extralibs "-l:libstdc++.a -lm"' configure
    $SUDO sed -i -e '/^Libs.private:/s/-lstdc++/-l:libstdc++.a/' /usr/local/lib/pkgconfig/x265.pc
    grep -q '^Libs.private:.*-l:libstdc++\.a' /usr/local/lib/pkgconfig/x265.pc
  fi
elif [[ "$RUNNER_OS" == "macOS" ]]; then
  export CFLAGS="-static"
  # You can't do a _truly_ static build on macOS except the kernel.
  # So don't set LDFLAGS.  See https://stackoverflow.com/a/3801032

  # Enable platform-specific hardware acceleration.
  PLATFORM_CONFIGURE_FLAGS="--enable-videotoolbox"

  # Disable x86 ASM on macOS.  It fails to build with an error about "32-bit
  # absolute addressing is not supported in 64-bit mode".  I'm not sure how
  # else to resolve this, and from my searches, it appears that others are not
  # having this problem with ffmpeg.  This is still a problem with n7.1
  PLATFORM_CONFIGURE_FLAGS="$PLATFORM_CONFIGURE_FLAGS --disable-x86asm --disable-inline-asm"

  # Enable position independent code (PIC).  This resolved a crash on arm64.
  PLATFORM_CONFIGURE_FLAGS="$PLATFORM_CONFIGURE_FLAGS --enable-pic"

  # The configure check of librubberband links -lstdc++, the C++ library
  # of GCC, and adds it to the libraries of ffmpeg.  The macOS SDK has no
  # libstdc++: the C++ library of macOS is libc++, which the Rubber Band
  # Library uses there.  The grep stops the build when the configure line
  # changes, so that this fix is not lost with no notice.
  sed -i.bak -e '/require_pkg_config librubberband/s/-lstdc++/-lc++/g' configure
  grep -q 'append librubberband_extralibs "-lc++"' configure
elif [[ "$RUNNER_OS" == "Windows" ]]; then
  # /usr/local/incude and /usr/local/lib are not in mingw's include
  # and linker paths by default, so add them.
  export CFLAGS="-static -I/usr/local/include"
  export LDFLAGS="-static -L/usr/local/lib"

  # Convince ffmpeg that we want to build for mingw64 (native
  # Windows), not msys (which involves some posix emulation).  Since
  # we're in an msys environment, ffmpeg reasonably assumes we're
  # building for that environment if we don't specify this.
  PLATFORM_CONFIGURE_FLAGS="--target-os=mingw64"
fi

if ! ./configure \
    --pkg-config-flags="--static" \
    --disable-ffplay \
    --enable-libvpx \
    --enable-libsvtav1 \
    --enable-libx264 \
    --enable-libx265 \
    --enable-libmp3lame \
    --enable-libopus \
    --disable-network \
    --enable-zlib \
    --enable-libfreetype \
    --enable-libharfbuzz \
    --enable-libfribidi \
    --enable-libass \
    --enable-librubberband \
    --enable-libvidstab \
    --enable-runtime-cpudetect \
    --enable-gpl \
    --enable-version3 \
    --enable-static \
    $PLATFORM_CONFIGURE_FLAGS; then
  cat ffbuild/config.log
  exit 1
fi

# configure checks libva-drm apart from libva.  With libva only, h264_vaapi
# is still built, but it cannot open a VA-API device.  So stop the build.
# The reason is only in config.log, so print it, as for a configure failure.
if [[ "$PLATFORM_CONFIGURE_FLAGS" == *--enable-vaapi* ]] &&
    ! grep -q '^#define HAVE_VAAPI_DRM 1$' config.h; then
  cat ffbuild/config.log
  echo "configure found libva, but not libva-drm (see config.log above)." >&2
  echo "Without libva-drm, VA-API cannot open a device." >&2
  exit 1
fi

make
# No "make install" for ffmpeg.
