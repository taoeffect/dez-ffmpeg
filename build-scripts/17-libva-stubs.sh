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

# Added for Dez, in the style of the Shaka Project's build scripts.
# The libva stubs give ffmpeg the VA-API encoders (h264_vaapi, hevc_vaapi),
# but the programs do not need libva to start: many computers have no libva.
# libva loads only when ffmpeg opens a VA-API device.
#  - libva.a: one stub from Implib.so for each function of libva.so.2.  The
#    first call of a stub loads libva.so.2.
#  - libva-drm.a: libva-drm-stub.c of this repository, which tells why it is
#    not an Implib.so stub too.
# The input is libva-dev 2.14 of Ubuntu 22.04 (build-scripts/00-packages.sh):
# its headers, and its libraries for the list of functions.  With a newer
# libva, ffmpeg would call functions that the oldest supported systems do not
# have.  pkg-config reads /usr/local/lib/pkgconfig before the files of Ubuntu,
# so ffmpeg links these archives, not libva.so.  Linux only: macOS has no
# VA-API.

set -e
set -x

[[ "$RUNNER_OS" == "Linux" ]] || exit 0

# Implib.so has no tags, so the pin is a commit.
commit=$(repo-src/get-version.sh implib)
git clone https://github.com/yugr/Implib.so
git -C Implib.so checkout "$commit"

system_libdir=/usr/lib/$(gcc -print-multiarch)
version=$(sed -n -e 's/^Version: //p' "$system_libdir/pkgconfig/libva.pc")

mkdir libva-stubs
cd libva-stubs

python3 ../Implib.so/implib-gen.py "$system_libdir/libva.so.2"
gcc -O2 -fPIC -c libva.so.2.tramp.S libva.so.2.init.c
ar rcs libva.a libva.so.2.tramp.o libva.so.2.init.o

# Hidden, as the stubs of Implib.so are: the programs export no libva name.
gcc -O2 -fPIC -fvisibility=hidden -c ../repo-src/libva-drm-stub.c
ar rcs libva-drm.a libva-drm-stub.o

$SUDO mkdir -p /usr/local/lib/pkgconfig
$SUDO cp libva.a libva-drm.a /usr/local/lib/

# The headers stay in /usr/include.  The stubs call dlopen(), and the stubs of
# Implib.so use a pthread mutex.
$SUDO tee /usr/local/lib/pkgconfig/libva.pc <<EOF
prefix=/usr/local
libdir=\${prefix}/lib

Name: libva
Description: Stubs that load libva.so.2 at the first call
Version: $version
Libs: -L\${libdir} -lva
Libs.private: -ldl -lpthread
EOF

$SUDO tee /usr/local/lib/pkgconfig/libva-drm.pc <<EOF
prefix=/usr/local
libdir=\${prefix}/lib

Name: libva-drm
Description: A stub that loads libva-drm.so.2 at the first call
Version: $version
Requires: libva
Libs: -L\${libdir} -lva-drm
Libs.private: -ldl
EOF
