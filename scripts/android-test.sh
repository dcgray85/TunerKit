#!/usr/bin/env bash
#
# Builds TunerKit for Android and runs its tests on a running emulator or a
# connected device, through adb.
#
#   scripts/android-test.sh            # build only
#   scripts/android-test.sh --run      # build, then test on the device adb sees
#
# Needs (see CLAUDE.md, "Android"):
#   - swiftly, with the Swift toolchain matching the Android SDK (SWIFT_VERSION)
#   - the Swift SDK for Android for that version, set up against NDK r30
#   - the Android SDK's adb, for --run
#
# Tests link the Swift runtime dynamically (Swift Testing ships only as a
# shared library in the SDK), so the runtime libraries and the NDK's
# libc++_shared.so are pushed next to the test runners.

set -euo pipefail

SWIFT_VERSION="${SWIFT_VERSION:-6.4.4}"
SWIFT_SDK="${SWIFT_SDK:-swift-${SWIFT_VERSION}-RELEASE_android}"
API_LEVEL="${API_LEVEL:-28}"
ARCH="${ARCH:-aarch64}"                     # aarch64 for phones and Apple-silicon emulators
ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
NDK="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}"
SWIFTLY="${SWIFTLY:-$HOME/.swiftly/bin/swiftly}"
ADB="$ANDROID_HOME/platform-tools/adb"
DEVICE_DIR=/data/local/tmp/tunerkit

cd "$(dirname "$0")/.."

echo "Building TunerKit and its tests for ${ARCH}-unknown-linux-android${API_LEVEL}…"
"$SWIFTLY" run swift build \
    --swift-sdk "$SWIFT_SDK" \
    --triple "${ARCH}-unknown-linux-android${API_LEVEL}" \
    --build-tests \
    "+${SWIFT_VERSION}"

[[ "${1:-}" == "--run" ]] || exit 0

products=".build/out/Products/Debug-android-${ARCH}"
runtime="$HOME/Library/org.swift.swiftpm/swift-sdks/${SWIFT_SDK}.artifactbundle/swift-android/swift-resources/usr/lib/swift-${ARCH}/android"
ndk_arch=$([[ "$ARCH" == "aarch64" ]] && echo aarch64-linux-android || echo "${ARCH}-linux-android")
libcxx="$NDK/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/${ndk_arch}/libc++_shared.so"

echo "Pushing to the device…"
"$ADB" shell "rm -rf $DEVICE_DIR && mkdir -p $DEVICE_DIR"
"$ADB" push "$runtime"/*.so "$libcxx" "$products"/*-test-runner "$products"/*Tests.so "$DEVICE_DIR/" >/dev/null 2>&1

status=0
for runner in "$products"/*-test-runner; do
    name=$(basename "$runner")
    echo "Running ${name}…"
    "$ADB" shell "cd $DEVICE_DIR && chmod +x $name && LD_LIBRARY_PATH=$DEVICE_DIR ./$name --testing-library swift-testing" || status=1
done
exit $status
