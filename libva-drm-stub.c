// Copyright 2026 The Dez Authors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Added for Dez.  build-scripts/17-libva-stubs.sh puts this file in
// libva-drm.a, which the Linux programs link in place of libva-drm.so.2.
// So the programs start on a computer that has no libva.
//
// ffmpeg calls vaGetDisplayDRM() before every other libva function, and it
// calls the others only with the display that it gives.  This version loads
// libva-drm.so.2 at that call.  When the library does not load, it gives no
// display, and ffmpeg gives its normal error for a VA-API device that does not
// open.  libva-drm.so.2 needs libva.so.2, so when it loads, the Implib.so
// stubs of libva.a also find libva.so.2.  Those stubs end the program with
// abort() when libva.so.2 does not load, so they must never be called first.

#include <dlfcn.h>
#include <stdio.h>

#include <va/va_drm.h>

VADisplay vaGetDisplayDRM(int fd) {
  void *library = dlopen("libva-drm.so.2", RTLD_NOW | RTLD_LOCAL);
  if (!library) {
    fprintf(stderr, "VA-API is not available: %s\n", dlerror());
    return NULL;
  }

  VADisplay (*get_display)(int) =
      (VADisplay (*)(int))dlsym(library, "vaGetDisplayDRM");
  if (!get_display) {
    fprintf(stderr, "VA-API is not available: %s\n", dlerror());
    dlclose(library);
    return NULL;
  }

  return get_display(fd);
}
