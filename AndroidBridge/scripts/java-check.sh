#!/usr/bin/env bash
#
# Calls AndroidTuner from Java through the generated wrapper and JNI
# (JavaCheck/TunerBridgeCheck.java), the path the Android app takes.
#
#   scripts/java-check.sh             # on the Mac's JVM
#   scripts/java-check.sh --android   # on Android's runtime (ART), on the
#                                     # emulator or device adb sees; no APK
#
# Needs JDK 25 (swift-java's plugin requires it; the Java compiles to 17,
# as Android does). --android also needs what ../scripts/android-test.sh
# needs, plus the Android SDK's build-tools (for d8).

set -euo pipefail
cd "$(dirname "$0")/.."

export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 25)}"
work=.build/java-check
rm -rf "$work" && mkdir -p "$work/classes"

compile_java() {
    local generated swiftkit
    generated=$(find .build/plugins/outputs -path "*JExtractSwiftPlugin/src/generated/java" -type d | head -1)
    swiftkit=.build/checkouts/swift-java/SwiftKitCore/src/main/java
    echo "Compiling SwiftKitCore, the generated wrapper and the check…"
    "$JAVA_HOME/bin/javac" --release 17 -nowarn -d "$work/classes" \
        $(find "$swiftkit" "$generated" JavaCheck -name "*.java") 2>&1 | grep -v "^Note:" || true
}

if [[ "${1:-}" != "--android" ]]; then
    echo "Building the bridge for the Mac…"
    swift build --product TunerAndroid
    compile_java
    echo "Running on the JVM…"
    exec "$JAVA_HOME/bin/java" -Djava.library.path="$(swift build --show-bin-path)" \
        --enable-native-access=ALL-UNNAMED -cp "$work/classes" TunerBridgeCheck
fi

SWIFT_VERSION="${SWIFT_VERSION:-6.4.4}"
SWIFT_SDK="${SWIFT_SDK:-swift-${SWIFT_VERSION}-RELEASE_android}"
API_LEVEL="${API_LEVEL:-28}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
NDK="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}"
SWIFTLY="${SWIFTLY:-$HOME/.swiftly/bin/swiftly}"
ADB="$ANDROID_HOME/platform-tools/adb"
D8=$(ls -d "$ANDROID_HOME"/build-tools/*/d8 | sort -V | tail -1)
DEVICE_DIR=/data/local/tmp/tunerbridge

echo "Building the bridge for aarch64-unknown-linux-android${API_LEVEL} (release)…"
"$SWIFTLY" run swift build --swift-sdk "$SWIFT_SDK" --triple "aarch64-unknown-linux-android${API_LEVEL}" \
    -c release --product TunerAndroid "+${SWIFT_VERSION}"
compile_java
"$D8" --min-api "$API_LEVEL" --output "$work" $(find "$work/classes" -name "*.class")

# The bridge, swift-java's runtime, the Swift runtime libraries they load,
# and the NDK's C++ library: what an APK's jniLibs/arm64-v8a will hold.
runtime="$HOME/Library/org.swift.swiftpm/swift-sdks/${SWIFT_SDK}.artifactbundle/swift-android/swift-resources/usr/lib/swift-aarch64/android"
libs=(
    .build/out/Products/Release-android-aarch64/libTunerAndroid.so
    .build/out/Products/Release-android-aarch64/libSwiftJava.so
    "$NDK"/toolchains/llvm/prebuilt/*/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so
)
for name in swiftCore FoundationEssentials swift_RegexParser swift_Concurrency swift_StringProcessing \
            dispatch swiftObservation swiftSynchronization swiftAndroid BlocksRuntime \
            swift_Builtin_float swift_math; do
    libs+=("$runtime/lib${name}.so")
done

echo "Pushing to the device…"
"$ADB" shell "rm -rf $DEVICE_DIR && mkdir -p $DEVICE_DIR"
"$ADB" push "${libs[@]}" "$work/classes.dex" "$DEVICE_DIR/" >/dev/null 2>&1

echo "Running on ART…"
"$ADB" shell "cd $DEVICE_DIR && LD_LIBRARY_PATH=$DEVICE_DIR dalvikvm64 -Djava.library.path=$DEVICE_DIR -cp classes.dex TunerBridgeCheck"
