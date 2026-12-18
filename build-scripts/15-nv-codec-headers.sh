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
# nv-codec-headers gives ffmpeg the NVIDIA encoders (h264_nvenc, hevc_nvenc,
# av1_nvenc).  It has headers only: ffmpeg loads the NVIDIA driver at run
# time.  The series of the headers sets the oldest NVIDIA driver that the
# encoders work with.  Series 12.1 needs driver 530.41.03 or newer, so it
# works with driver 535 of Debian 12.  sync-scripts/update-versions.sh keeps
# the pin in this series.  Linux only: macOS has no NVIDIA encoder.

set -e
set -x

[[ "$RUNNER_OS" == "Linux" ]] || exit 0

tag=$(repo-src/get-version.sh nv-codec-headers)
git clone --depth 1 https://github.com/FFmpeg/nv-codec-headers -b "$tag"
cd nv-codec-headers

make PREFIX=/usr/local
$SUDO make install PREFIX=/usr/local
