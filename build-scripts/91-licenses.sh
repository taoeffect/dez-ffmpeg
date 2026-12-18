#!/bin/bash

# Copyright 2026 The Dez Authors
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

# Added for Dez.
# Writes LICENSES.txt: the license texts of ffmpeg and of each library that
# the programs hold, copied from the source code that the build scripts got.
# Run it after them, in the same folder.  The GPL, the LGPL, and the Apache
# License ask that a copy of the programs comes with the license, and the BSD,
# MIT, ISC, and FreeType licenses that it carries their notice.  A missing
# file stops the build: then a library moved or renamed its license file.
#
# Each part starts with a rule line, the line "<name> <version>: <file>" (the
# name and the version of versions.txt, or dez-ffmpeg and the commit of this
# repository), and another rule line.  Dez reads these lines
# (scripts/update-ffmpeg.js in the Dez repository), so keep their form, and
# tell Dez when the set of names changes: it must name the same set.

set -e
set -x

out=LICENSES.txt
rule="================================================================================"

# Adds one part: its name, its version, and the text after the colon of its
# head line, then the text on standard input.
add_part() {
  {
    echo "$rule"
    echo "$1 $2: $3"
    echo "$rule"
    echo
    cat
    echo
  } >> "$out"
}

# Adds the license files of one library: its versions.txt name, its version,
# the folder of its source, and the files in that folder.
add_licenses() {
  name="$1"
  version="$2"
  folder="$3"
  shift 3
  for file in "$@"; do
    add_part "$name" "$version" "$file" < "$folder/$file"
  done
}

cat > "$out" <<EOF
The license texts of the ffmpeg and ffprobe programs of dez-ffmpeg
(https://github.com/taoeffect/dez-ffmpeg), and of each library that they
hold, copied from the source code of the build.  nv-codec-headers,
Vulkan-Headers, Implib.so, and libva-drm-stub.c of dez-ffmpeg are only in
the Linux programs, and sse2neon (a part of vid.stab) only in the macOS
programs.

EOF

add_licenses ffmpeg "$(repo-src/get-version.sh ffmpeg)" ffmpeg \
  LICENSE.md COPYING.GPLv3
add_licenses libvpx "$(repo-src/get-version.sh libvpx)" libvpx \
  LICENSE PATENTS
add_licenses svt-av1 "$(repo-src/get-version.sh svt-av1)" SVT-AV1 \
  LICENSE.md PATENTS.md
add_licenses x264 "$(repo-src/get-version.sh x264)" x264 \
  COPYING
add_licenses x265 "$(repo-src/get-version.sh x265)" x265_git \
  COPYING
lame_version=$(repo-src/get-version.sh lame)
add_licenses lame "$lame_version" lame-"$lame_version" \
  COPYING
add_licenses opus "$(repo-src/get-version.sh opus)" opus \
  COPYING
add_licenses zlib "$(repo-src/get-version.sh zlib)" zlib \
  LICENSE
# FreeType gives a choice of the FreeType License and the GPLv2.  Dez takes
# the FreeType License (docs/FTL.TXT).
add_licenses freetype "$(repo-src/get-version.sh freetype)" freetype \
  LICENSE.TXT docs/FTL.TXT
add_licenses harfbuzz "$(repo-src/get-version.sh harfbuzz)" harfbuzz \
  COPYING
add_licenses fribidi "$(repo-src/get-version.sh fribidi)" fribidi \
  COPYING
add_licenses libass "$(repo-src/get-version.sh libass)" libass \
  COPYING
add_licenses rubberband "$(repo-src/get-version.sh rubberband)" rubberband \
  COPYING
# vid.stab's LICENSE file is only the GPLv2-or-later notice; the GPLv2 text
# is in the parts of x264 and the Rubber Band Library.
vidstab_version=$(repo-src/get-version.sh vidstab)
add_licenses vidstab "$vidstab_version" vid.stab \
  LICENSE

# vid.stab includes src/sse2neon.h (MIT) where the compiler defines
# __ARM_NEON__: clang on macOS arm64 does, GCC on Linux arm64 does not.  The
# notice is the comment at the top of that file, so copy only the comment.
# An empty or a changed comment stops the build.
sse2neon_notice=$(sed -n '/^\/\/ This header file provides/,/^ \*\/$/p' vid.stab/src/sse2neon.h)
[[ "$sse2neon_notice" == *"sse2neon is freely redistributable under the MIT License"*"THE SOFTWARE IS PROVIDED \"AS IS\""* ]]
add_part vidstab "$vidstab_version" "src/sse2neon.h (its license notice)" \
  <<< "$sse2neon_notice"

# The parts below are only in the Linux programs.  The programs load glibc and
# libva from the system and hold no code of them, so these have no part.  The
# C++ runtime and libgcc in the programs fall under the GCC Runtime Library
# Exception, which asks for no notice.
if [[ "$RUNNER_OS" == "Linux" ]]; then
  # nv-codec-headers has no license file.  The notice of each header is the
  # MIT comment at its top, and the notices name different holders, so copy
  # the comment of each header.  An empty or a changed comment stops the
  # build.
  nv_codec_headers_version=$(repo-src/get-version.sh nv-codec-headers)
  for header in nv-codec-headers/include/ffnvcodec/*.h; do
    nv_codec_notice=$(sed -n '1,/^ \*\/$/p' "$header")
    [[ "$nv_codec_notice" == "/*"*"Permission is hereby granted"*"THE SOFTWARE IS PROVIDED \"AS IS\""*" */" ]]
    add_part nv-codec-headers "$nv_codec_headers_version" \
      "${header#nv-codec-headers/} (its license notice)" <<< "$nv_codec_notice"
  done

  vulkan_headers_version=$(repo-src/get-version.sh vulkan-headers)
  add_licenses vulkan-headers "$vulkan_headers_version" Vulkan-Headers \
    LICENSE.md LICENSES/Apache-2.0.txt LICENSES/MIT.txt

  # The stubs in libva.a are code of Implib.so (17-libva-stubs.sh).
  add_licenses implib "$(repo-src/get-version.sh implib)" Implib.so \
    LICENSE.txt

  # libva-drm.a holds libva-drm-stub.c of this repository.  This repository
  # has no version in versions.txt, so the version is the commit of the build.
  dez_ffmpeg_commit=$(git -C repo-src rev-parse --short HEAD)
  add_licenses dez-ffmpeg "$dez_ffmpeg_commit" repo-src \
    LICENSE
fi

wc -c "$out"
