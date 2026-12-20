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
# Checks the build flags and the hardware encoders of ffmpeg, and that ffmpeg
# works on a computer with no GPU (the runners have none):
#  - the software encoders work and print no error;
#  - on Linux, an attempt to use each family of hardware encoders can fail,
#    but it must not end by a signal or wait forever;
#  - on Linux, VA-API works with a fake libva.  With no GPU, no other step
#    calls the libva stubs of build-scripts/17-libva-stubs.sh, so this run is
#    the proof that the stubs give each argument and each value to libva.

set -e
set -x

cd ffmpeg

fail() {
  echo "$*" >&2
  exit 1
}

# The encoders of the table "Hardware encoders" in README.md.  configure finds
# some of them (such as the AV1 encoders) by itself, so a new FFmpeg or header
# pin can remove one with no build error.
if [[ "$RUNNER_OS" == "Linux" ]]; then
  hardware_encoders="h264_nvenc hevc_nvenc av1_nvenc
    h264_vulkan hevc_vulkan av1_vulkan
    h264_vaapi hevc_vaapi av1_vaapi"
elif [[ "$RUNNER_OS" == "macOS" ]]; then
  hardware_encoders="h264_videotoolbox hevc_videotoolbox prores_videotoolbox"
else
  fail "No list of hardware encoders for $RUNNER_OS"
fi

# No network code, and a license that lets Dez distribute the programs.
build_flags=$(./ffmpeg -hide_banner -buildconf | awk '{print $1}')
for flag in --disable-network --enable-gpl --enable-version3; do
  grep -Fqx -- "$flag" <<< "$build_flags" || fail "ffmpeg is not built with $flag"
done
if grep -Fqx -- --enable-nonfree <<< "$build_flags"; then
  fail "ffmpeg is built with --enable-nonfree, so nobody can distribute it"
fi

# The second column of the list is the full name of each encoder.
encoders=$(./ffmpeg -hide_banner -encoders | awk '{print $2}')
for encoder in $hardware_encoders; do
  grep -Fqx "$encoder" <<< "$encoders" || fail "ffmpeg has no encoder $encoder"
done

input=(-f lavfi -i testsrc2=size=160x90:rate=10:duration=1)

software_encode() {
  local output
  if ! output=$(./ffmpeg -nostdin -v error -y "${input[@]}" "$@" 2>&1) ||
      [[ -n "$output" ]]; then
    echo "$output" >&2
    fail "This software encode failed or printed errors: $*"
  fi
}

software_encode -c:v libx264 check.mp4
software_encode -c:v libvpx -f null -
software_encode -c:v libvpx-vp9 -f null -
software_encode -frames:v 1 -c:v png -f null -

if [[ "$RUNNER_OS" == "Linux" ]]; then
  # With no GPU, an attempt ends with a normal FFmpeg error: the low byte of
  # a negative error code, such as 187, 218, or 255.  A signal gives 128 plus
  # its number.  An error code can also give a status in that range, but then
  # a person must look at it.  macOS has no timeout program, so the attempts
  # run only on Linux.
  hardware_attempt() {
    local status=0
    # timeout puts ffmpeg in a new process group.  On a terminal, that group
    # is in the background, and ffmpeg stops (SIGTTOU) when it sets up the
    # terminal.  With -nostdin, ffmpeg does not touch the terminal.
    timeout --kill-after=10 60 ./ffmpeg -nostdin -v error -y "$@" || status=$?
    if [[ "$status" -eq 124 ]]; then
      fail "This attempt did not end in 60 seconds: $*"
    fi
    if [[ "$status" -gt 128 && "$status" -lt 160 ]]; then
      fail "This attempt ended by signal $((status - 128)): $*"
    fi
  }

  hardware_attempt "${input[@]}" -c:v h264_nvenc -f null -
  hardware_attempt -init_hw_device vulkan=hw -filter_hw_device hw \
    "${input[@]}" -vf format=nv12,hwupload -c:v h264_vulkan -f null -
  hardware_attempt -init_hw_device vaapi=hw -filter_hw_device hw \
    "${input[@]}" -vf format=nv12,hwupload -c:v h264_vaapi -f null -
  hardware_attempt -hwaccel auto -i check.mp4 -f null -

  # The fake libva keeps the frames in memory and checks each argument.  It
  # makes vaDeriveImage() fail, so ffmpeg uses vaCreateImage(), vaPutImage(),
  # and vaGetImage().  On x64, the last arguments of vaCreateSurfaces() (8
  # arguments), vaGetImage() (7), and vaPutImage() (11) are on the stack.
  # A failed run leaves the folder.
  rm -rf fake-libva
  mkdir fake-libva
  cat > fake-libva/fake-va.c <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <va/va.h>

#define MAX_OBJECTS 64
#define FAILED VA_STATUS_ERROR_INVALID_PARAMETER

// On a wrong argument, count it, tell which, and return the error value.
#define CHECK(condition, error_value)                                       \
  do {                                                                      \
    if (!(condition)) {                                                     \
      fprintf(stderr, "fake libva: %s: not true: %s\n", __func__,           \
              #condition);                                                  \
      wrong_arguments++;                                                    \
      return error_value;                                                   \
    }                                                                       \
  } while (0)

static int display_object;
#define DISPLAY ((VADisplay)&display_object)

// The size of the first surface.  All surfaces and images must have it.
static unsigned int width, height;
// The NV12 data of each surface and of each image.  An id is the index plus
// one.  The buffer of an image has the id of the image.
static unsigned char *surfaces[MAX_OBJECTS];
static unsigned char *images[MAX_OBJECTS];
static int uploads, downloads, wrong_arguments;

static size_t frame_size(void) { return (size_t)width * height * 3 / 2; }

static int is_object(unsigned char **objects, unsigned int id) {
  return id >= 1 && id <= MAX_OBJECTS && objects[id - 1];
}

// Gives the id of a new object, or 0 when the list is full.
static unsigned int new_object(unsigned char **objects) {
  for (unsigned int i = 0; i < MAX_OBJECTS; i++) {
    if (!objects[i]) {
      objects[i] = calloc(frame_size(), 1);
      return objects[i] ? i + 1 : 0;
    }
  }
  return 0;
}

static int objects_left(void) {
  int count = 0;
  for (int i = 0; i < MAX_OBJECTS; i++)
    count += (surfaces[i] != NULL) + (images[i] != NULL);
  return count;
}

// The fake libva-drm.so.2 gives this display.
VADisplay fake_display(void) { return DISPLAY; }

VAMessageCallback vaSetErrorCallback(VADisplay dpy, VAMessageCallback callback,
                                     void *context) {
  CHECK(dpy == DISPLAY && callback && context, NULL);
  return NULL;
}

VAMessageCallback vaSetInfoCallback(VADisplay dpy, VAMessageCallback callback,
                                    void *context) {
  CHECK(dpy == DISPLAY && callback && context, NULL);
  return NULL;
}

VAStatus vaInitialize(VADisplay dpy, int *major, int *minor) {
  CHECK(dpy == DISPLAY && major && minor, FAILED);
  *major = VA_MAJOR_VERSION;
  *minor = VA_MINOR_VERSION;
  return VA_STATUS_SUCCESS;
}

VAStatus vaTerminate(VADisplay dpy) {
  CHECK(dpy == DISPLAY, FAILED);
  fprintf(stderr,
          "fake libva: %d uploads, %d downloads, %d objects left, "
          "%d wrong arguments\n",
          uploads, downloads, objects_left(), wrong_arguments);
  return VA_STATUS_SUCCESS;
}

const char *vaErrorStr(VAStatus status) {
  return status == VA_STATUS_SUCCESS ? "success" : "error of the fake libva";
}

const char *vaQueryVendorString(VADisplay dpy) {
  CHECK(dpy == DISPLAY, NULL);
  return "fake libva of dez-ffmpeg";
}

int vaMaxNumImageFormats(VADisplay dpy) {
  CHECK(dpy == DISPLAY, 0);
  return 1;
}

VAStatus vaQueryImageFormats(VADisplay dpy, VAImageFormat *formats,
                             int *count) {
  CHECK(dpy == DISPLAY && formats && count, FAILED);
  memset(formats, 0, sizeof(*formats));
  formats[0].fourcc = VA_FOURCC_NV12;
  formats[0].byte_order = VA_LSB_FIRST;
  formats[0].bits_per_pixel = 12;
  *count = 1;
  return VA_STATUS_SUCCESS;
}

VAStatus vaCreateSurfaces(VADisplay dpy, unsigned int format,
                          unsigned int surface_width,
                          unsigned int surface_height, VASurfaceID *ids,
                          unsigned int count, VASurfaceAttrib *attributes,
                          unsigned int attribute_count) {
  int nv12 = 0;
  CHECK(dpy == DISPLAY && format == VA_RT_FORMAT_YUV420 && ids && count >= 1,
        FAILED);
  if (!width) {
    width = surface_width;
    height = surface_height;
  }
  CHECK(surface_width == width && surface_height == height && width > 0 &&
            height > 0 && width % 2 == 0 && height % 2 == 0,
        FAILED);
  CHECK(attributes && attribute_count >= 1 && attribute_count <= 8, FAILED);
  for (unsigned int i = 0; i < attribute_count; i++) {
    if (attributes[i].type == VASurfaceAttribPixelFormat &&
        attributes[i].value.value.i == VA_FOURCC_NV12)
      nv12 = 1;
  }
  CHECK(nv12, FAILED);
  for (unsigned int i = 0; i < count; i++) {
    ids[i] = new_object(surfaces);
    CHECK(ids[i], VA_STATUS_ERROR_ALLOCATION_FAILED);
  }
  return VA_STATUS_SUCCESS;
}

VAStatus vaDestroySurfaces(VADisplay dpy, VASurfaceID *ids, int count) {
  CHECK(dpy == DISPLAY && ids && count >= 1, FAILED);
  for (int i = 0; i < count; i++) {
    CHECK(is_object(surfaces, ids[i]), VA_STATUS_ERROR_INVALID_SURFACE);
    free(surfaces[ids[i] - 1]);
    surfaces[ids[i] - 1] = NULL;
  }
  return VA_STATUS_SUCCESS;
}

VAStatus vaSyncSurface(VADisplay dpy, VASurfaceID surface) {
  CHECK(dpy == DISPLAY && is_object(surfaces, surface), FAILED);
  return VA_STATUS_SUCCESS;
}

VAStatus vaDeriveImage(VADisplay dpy, VASurfaceID surface, VAImage *image) {
  CHECK(dpy == DISPLAY && is_object(surfaces, surface) && image, FAILED);
  return VA_STATUS_ERROR_OPERATION_FAILED;
}

VAStatus vaCreateImage(VADisplay dpy, VAImageFormat *format, int image_width,
                       int image_height, VAImage *image) {
  CHECK(dpy == DISPLAY && format && format->fourcc == VA_FOURCC_NV12 &&
            image_width == (int)width && image_height == (int)height && image,
        FAILED);
  unsigned int id = new_object(images);
  CHECK(id, VA_STATUS_ERROR_ALLOCATION_FAILED);
  memset(image, 0, sizeof(*image));
  image->image_id = id;
  image->format = *format;
  image->buf = id;
  image->width = width;
  image->height = height;
  image->data_size = frame_size();
  image->num_planes = 2;
  image->pitches[0] = width;
  image->pitches[1] = width;
  image->offsets[1] = width * height;
  return VA_STATUS_SUCCESS;
}

VAStatus vaDestroyImage(VADisplay dpy, VAImageID image) {
  CHECK(dpy == DISPLAY && is_object(images, image), FAILED);
  free(images[image - 1]);
  images[image - 1] = NULL;
  return VA_STATUS_SUCCESS;
}

VAStatus vaMapBuffer(VADisplay dpy, VABufferID buffer, void **data) {
  CHECK(dpy == DISPLAY && is_object(images, buffer) && data, FAILED);
  *data = images[buffer - 1];
  return VA_STATUS_SUCCESS;
}

VAStatus vaUnmapBuffer(VADisplay dpy, VABufferID buffer) {
  CHECK(dpy == DISPLAY && is_object(images, buffer), FAILED);
  return VA_STATUS_SUCCESS;
}

VAStatus vaPutImage(VADisplay dpy, VASurfaceID surface, VAImageID image,
                    int src_x, int src_y, unsigned int src_width,
                    unsigned int src_height, int dest_x, int dest_y,
                    unsigned int dest_width, unsigned int dest_height) {
  CHECK(dpy == DISPLAY && is_object(surfaces, surface) &&
            is_object(images, image),
        FAILED);
  CHECK(src_x == 0 && src_y == 0 && src_width == width &&
            src_height == height,
        FAILED);
  CHECK(dest_x == 0 && dest_y == 0 && dest_width == width &&
            dest_height == height,
        FAILED);
  memcpy(surfaces[surface - 1], images[image - 1], frame_size());
  uploads++;
  return VA_STATUS_SUCCESS;
}

VAStatus vaGetImage(VADisplay dpy, VASurfaceID surface, int x, int y,
                    unsigned int image_width, unsigned int image_height,
                    VAImageID image) {
  CHECK(dpy == DISPLAY && is_object(surfaces, surface) &&
            is_object(images, image),
        FAILED);
  CHECK(x == 0 && y == 0 && image_width == width && image_height == height,
        FAILED);
  memcpy(images[image - 1], surfaces[surface - 1], frame_size());
  downloads++;
  return VA_STATUS_SUCCESS;
}
EOF
  cat > fake-libva/fake-va-drm.c <<'EOF'
#include <va/va_drm.h>

VADisplay fake_display(void);

VADisplay vaGetDisplayDRM(int fd) { return fd >= 0 ? fake_display() : NULL; }
EOF
  (
    cd fake-libva
    gcc -O2 -Wall -Werror -fPIC -shared -Wl,-soname,libva.so.2 \
      -o libva.so.2 fake-va.c
    gcc -O2 -Wall -Werror -fPIC -shared -Wl,-soname,libva-drm.so.2 \
      -o libva-drm.so.2 fake-va-drm.c ./libva.so.2
  )

  # Each frame goes to a surface and back.  The frames must not change.
  fake_input=(-f lavfi -i testsrc2=size=64x48:rate=5:duration=1)
  expected_output="fake libva: 5 uploads, 5 downloads, 0 objects left, 0 wrong arguments"
  reference_md5=$(./ffmpeg -nostdin -v error "${fake_input[@]}" \
    -vf format=nv12 -f md5 -)
  status=0
  fake_md5=$(LD_LIBRARY_PATH="$PWD/fake-libva" ./ffmpeg -nostdin -v error \
    -init_hw_device vaapi=va:/dev/null -filter_hw_device va \
    "${fake_input[@]}" -vf format=nv12,hwupload,hwdownload,format=nv12 \
    -f md5 - 2> fake-libva/output) || status=$?
  cat fake-libva/output >&2
  if [[ "$status" -ne 0 ]]; then
    fail "VA-API with the fake libva ended with status $status"
  fi
  if [[ "$(cat fake-libva/output)" != "$expected_output" ]]; then
    fail "VA-API with the fake libva did not give: $expected_output"
  fi
  if [[ "$fake_md5" != "$reference_md5" ]]; then
    fail "The frames changed in VA-API with the fake libva"
  fi
  rm -r fake-libva
fi

rm check.mp4
