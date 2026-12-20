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

# Changed for Dez: on Linux with glibc (Dez builds in ubuntu:22.04), check
# that the programs need only the base libraries of glibc, and no glibc newer
# than 2.35.

set -e
set -x

# Added for Dez.
fail() {
  echo "$*" >&2
  exit 1
}

# Added for Dez.  Stop when a glibc program needs a library that is not a part
# of glibc, or a symbol version that glibc 2.35 does not have.  The codec
# libraries and the C++ runtime are static, and FFmpeg loads the libraries of
# the GPUs only when they are used.  So a system with glibc 2.35 or newer can
# start the programs with no extra package.
check_glibc_program() {
  local program="$1"
  # The glibc of ubuntu:22.04, the oldest system for the programs.  The check
  # must fail when a person moves the build to a newer system.
  local max_glibc_version="GLIBC_2.35"
  local glibc_version_pattern='^GLIBC_[0-9]+(\.[0-9]+)+$'
  local ldd_output name rest versions version newest

  # glibc's ldd prints "statically linked" with status 0 for a static PIE
  # program, and ends with status 1 for a static program that is not PIE.
  if ! ldd_output=$(ldd "$program") ||
      [[ "$ldd_output" == *"statically linked"* ]]; then
    fail "$program is not a dynamic program, so it cannot load the libraries of a GPU"
  fi
  while read -r name rest; do
    case "${name##*/}" in
      # libmvec.so.1 is the vector math library of glibc, in the same package
      # as libc.so.6.  x265 builds with -ffast-math, so on x64 GCC makes some
      # of its loops call the vector forms of log and log2 there.
      linux-vdso.so.1|ld-linux-*.so.*|libc.so.6|libm.so.6|libmvec.so.1|libdl.so.2|libpthread.so.0|librt.so.1)
        ;;
      *)
        fail "$program needs a library that is not a part of glibc: $name $rest"
        ;;
    esac
    if [[ "$rest" == *"not found"* ]]; then
      fail "$program needs a library that this system does not have: $name"
    fi
  done <<< "$ldd_output"

  # All the symbol versions that the program needs.  A dynamic glibc program
  # always needs some.  With none, the output of readelf has changed.
  versions=$(readelf --version-info --wide "$program" |
    sed -n '/^Version needs section/,$ s/^.* Name: \([^ ]*\) .*$/\1/p' |
    sort -u)
  if [[ -z "$versions" ]]; then
    fail "No symbol version found in $program"
  fi

  # A version that is not GLIBC_<number> fails, for example GLIBCXX_ or
  # CXXABI_ of a dynamic C++ runtime.
  for version in $versions; do
    if [[ ! "$version" =~ $glibc_version_pattern ]]; then
      fail "$program needs a symbol version that is not GLIBC_<number>: $version"
    fi
  done

  newest=$(printf '%s\n' $versions "$max_glibc_version" | sort -V | tail -n 1)
  if [[ "$newest" != "$max_glibc_version" ]]; then
    fail "$program needs $newest, newer than $max_glibc_version"
  fi
}

cd ffmpeg

if [[ "$RUNNER_OS" == "Linux" ]]; then
  # We only check for static binaries on Alpine Linux.  In other distributions,
  # these are not possible due to the use of glibc.  We allow glibc builds here
  # because while tied to the distro, they at least give us the chance for
  # hardware encoding.
  if ../repo-src/is-alpine.sh; then
    # If ldd succeeds, then these are dynamic executables, so we fail
    # this step if ldd succeeds.  The output of ldd will still be logged.
    ldd ffmpeg && exit 1
    ldd ffprobe && exit 1
  else
    check_glibc_program ffmpeg
    check_glibc_program ffprobe
  fi
elif [[ "$RUNNER_OS" == "Windows" ]]; then
  # These will still be dynamic executables.
  # Capture the full list of DLL dependencies.
  # With set -x, this also gets logged.
  ffmpeg_deps=$(ldd ffmpeg.exe)
  ffprobe_deps=$(ldd ffprobe.exe)

  # These should not link against anything outside of /c/Windows.  The grep
  # command will succeed if it can find anything outside /c/Windows, and then
  # we fail if that succeeds.
  echo "$ffmpeg_deps" | grep -qvi /c/Windows/ && exit 1
  echo "$ffprobe_deps" | grep -qvi /c/Windows/ && exit 1
elif [[ "$RUNNER_OS" == "macOS" ]]; then
  # These will still be dynamic executables.
  # Capture the full list of dynamic library dependencies.
  # With set -x, this also gets logged.
  ffmpeg_deps=$(otool -L ffmpeg)
  ffprobe_deps=$(otool -L ffprobe)

  # These should not link against anything outside of /usr/lib or
  # /System/Library.  The grep command will succeed if it can find anything
  # outside these two folders, and then we fail if that succeeds.
  echo "$ffmpeg_deps" | grep '\t' | grep -Evq '(/System/Library|/usr/lib)' && exit 1
  echo "$ffprobe_deps" | grep '\t' | grep -Evq '(/System/Library|/usr/lib)' && exit 1
fi

# After commands that we expect to fail (greps and ldd commands
# above), we still need a successful command at the end of the script
# to make this step of the workflow a success.
true
