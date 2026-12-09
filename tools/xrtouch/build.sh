#!/bin/bash
# Builds the touch controls add-on, libxrtouch.dylib (src/xrEngine/xr_touch_controls.mm), for arm64 iOS without Xcode:
# any clang + lld with an iPhoneOS SDK. Put the result in anomaly.app/Frameworks/ and re-sign the app.
#   tools/xrtouch/build.sh <iPhoneOS.sdk> [out.dylib]
set -e
root="$(cd "$(dirname "$0")/../.." && pwd)"
sdk="${1:?usage: build.sh <iPhoneOS.sdk> [out.dylib]}"
out="${2:-$root/build/xrtouch/libxrtouch.dylib}"
mkdir -p "$(dirname "$out")"
clang++ -target arm64-apple-ios17.0 -isysroot "$sdk" -std=c++17 -O2 -fobjc-arc -fvisibility=hidden \
    -I "$root/external/SDL/include" -I "$root/src/xrEngine" \
    -dynamiclib -fuse-ld=lld -install_name @rpath/libxrtouch.dylib \
    "$root/src/xrEngine/xr_touch_controls.mm" -o "$out" -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation
echo "built $out"
