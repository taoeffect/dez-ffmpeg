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
# Vulkan-Headers gives ffmpeg the Vulkan Video encoders (h264_vulkan,
# hevc_vulkan, av1_vulkan).  It has headers only: ffmpeg loads libvulkan.so.1
# at run time.  The headers of Ubuntu 22.04 (1.3.204) are too old for ffmpeg.
# The CMake install of the project copies the same two header folders; a
# plain copy needs no CMake version.  ffmpeg finds the headers with no
# vulkan.pc.  Linux only: Dez has no Vulkan on macOS.

set -e
set -x

[[ "$RUNNER_OS" == "Linux" ]] || exit 0

tag=$(repo-src/get-version.sh vulkan-headers)
git clone --depth 1 https://github.com/KhronosGroup/Vulkan-Headers -b "$tag"
cd Vulkan-Headers

$SUDO mkdir -p /usr/local/include
$SUDO cp -R include/vulkan include/vk_video /usr/local/include/
