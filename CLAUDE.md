# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

TunerKit is a Swift package with a guitar tuner's pitch detection and tuner logic. It was moved out of the iOS **Tuner** app (`../Tuner`) so that it can be shared:
- the Tuner app uses all three products;
- other Apple apps can use the DSP and the microphone;
- an Android app (Kotlin/Compose, its own repo) builds TunerDSP and TunerEngine with the Swift SDK for Android and calls them over JNI.

The plan for the Android work is `docs/plans/tunerkit-and-android.md` in the Tuner repo.

**TunerDSP and TunerEngine must stay portable.** They don't import Foundation (Android apps would have to ship its large libraries). For math, import the C library with the `#if canImport(Darwin) / Android / Glibc` block the existing files use. Any Apple-only framework must sit behind `#if canImport(...)`, with a portable fallback; Accelerate is the only one so far, in `Spectrum.swift`.

## Products

| Product | What | Platforms |
|---|---|---|
| `TunerDSP` | `Note`, `Tuning`, `Song`, `PitchReading`, `PitchDetector`, `SlidingWindow`, `PitchTracker`, `PitchAnalyzer`, `AudioStream`, `AudioSource`, `FakeAudioSource` | All |
| `TunerEngine` | `TunerSession`: readings in, what to show out (smoothing, fading, per-string checks, celebrations) | All |
| `TunerMicrophone` | `MicrophoneSource` (AVAudioEngine), `MicrophonePermission` | Apple (empty elsewhere: its files sit inside `#if canImport(AVFoundation)`) |

## Build and test

Swift tools 6.2+, Swift 6 language mode, Swift Testing (not XCTest).

```sh
swift build
swift test
swift test --filter TunerDSPTests.PitchDetectorTests

# Every test on the portable FFT, as Android runs it
swift test -Xswiftc -DTUNERKIT_PORTABLE_FFT
```

**CI** (`.github/workflows/ci.yml`, on pushes to `main` and on pull requests):
- **macOS** on GitHub's `xcode-27` runner: `swift test` with both FFTs, and the bridge's tests (`AndroidBridge`, with JDK 25 for jextract).
- **Android** through Swift's official `swiftlang/github-workflows` `swift_package_test.yml`, pinned to a release tag: it builds for ARM64 and x86_64 with the Swift 6.4 SDK for Android, then runs the tests on an x86_64 emulator. When moving to a new Swift version, update `android_sdk_versions` and the tag.

### Android

The package also builds with the **Swift SDK for Android**. Xcode's toolchain can't target Android, so this uses the open-source toolchain from `swiftly`, whose version must match the SDK's exactly.

- **Installed here:**
  - `swiftly` in `~/.swiftly` (the shell profile isn't changed: call `~/.swiftly/bin/swiftly`, and select the toolchain with `+6.4.4`);
  - the Swift 6.4.4 toolchain and the `swift-6.4.4-RELEASE_android` SDK;
  - NDK r30 in `~/Library/Android/sdk/ndk/30.0.16248370`, linked into the SDK by its `scripts/setup-android-sdk.sh` (rerun it with `ANDROID_NDK_HOME` set after moving or updating the NDK).
- **Build and test:** `scripts/android-test.sh` builds the package and its tests for `aarch64-unknown-linux-android28`. With `--run`, it pushes them to the emulator or device `adb` sees and runs them with Swift Testing. Start an emulator first, for example `emulator -avd Pixel_9_Pro -no-window`. `ARCH=x86_64` builds for Intel emulators.
- **Build products** go to `.build/out/Products/Debug-android-<arch>/`, not the usual `.build/<triple>/`.
- **Linking:** tests link the Swift runtime dynamically, because the SDK ships Swift Testing only as a shared library. The script pushes the runtime `.so` files and the NDK's `libc++_shared.so` with them. An app links with `--static-swift-stdlib` instead (see the plan's step 6).

### The Kotlin bridge (`AndroidBridge/`)

A separate package, `TunerAndroidBridge`, that depends on this one by path. Keeping it separate means iOS apps using TunerKit never fetch or build swift-java, because SwiftPM resolves every dependency a package declares.

- **`AndroidTuner`** (target `TunerAndroid`, a dynamic library) is the tuner behind one class: `PitchTracker` plus `TunerSession`.
  - **Input:** `process(samples:)` with `[Float]` chunks, `setTuning(name:twelveString:)`, `startOver()` and `setPaused(_:)`.
  - **Output:** plain values such as `stateKind`, `noteName`, `octave`, `cents`, `isInTune`, `heardMask` and `tunedMask` (bit *n* for string *n*), `allInTune`, `celebrations`, `stringNames` and `stringsPerCourse`; plus the static `tuningNames()` and `stringNames(tuningName:twelveString:)`, and the songs one value at a time (`songCount()`, `songTitle(index:)` and so on).
  - It isn't thread-safe: call it from one thread.
- **Keep its public API to JNI-friendly types:** numbers, `Bool`, `String`, `[Float]` and `[String]`. Every public declaration in the target is exported to Java, so keep everything else internal.
- **The Java wrapper:** swift-java's `JExtractSwiftPlugin` (pinned at 0.7.0, JNI mode, configured in `Sources/TunerAndroid/swift-java.config`) generates `com.dcgray.tunerkit.AndroidTuner` at each build. The output goes to `.build/plugins/outputs/androidbridge/TunerAndroid/destination/JExtractSwiftPlugin/src/generated/java`.
  - The Java targets level 17.
  - Memory is explicit: `AndroidTuner.init(sampleRate, tuningName, twelveString, arena)` with a `SwiftArena`, freed when the arena closes.
  - The Java side also needs **SwiftKitCore** (`org.swift.swiftkit.core`), which isn't published yet. Compile it from `.build/checkouts/swift-java/SwiftKitCore`, or publish it to Maven Local.
- **Building it needs JDK 25,** which the plugin requires: set `JAVA_HOME`, for example with `$(/usr/libexec/java_home -v 25)`.
- **Tests:**
  - `swift test` in `AndroidBridge/` runs the Swift tests.
  - `scripts/java-check.sh` calls the bridge from Java through JNI on the Mac's JVM.
  - `scripts/java-check.sh --android` does the same on Android's runtime (ART) on an emulator, with no APK: the Java is converted with `d8` and run with `dalvikvm64`.
- **What ships on Android:** `libTunerAndroid.so`, `libSwiftJava.so`, the Swift runtime libraries they load, and the NDK's `libc++_shared.so`. The list is in `java-check.sh`. swift-java brings in FoundationEssentials, but not the full Foundation or ICU. Stripped, the libraries are about 19 MB per architecture, 6.6 MB compressed.

## Concurrency

Package code is `nonisolated` by default (unlike the app, which defaults to MainActor). The value types are `Sendable` and run anywhere. `AudioSource`, `MicrophoneSource` and `FakeAudioSource` are explicitly `@MainActor`, because the UI drives them. `PitchAnalyzer` is an actor. Use `@concurrent` for work that must leave the caller's actor (`FakeAudioSource.play`, `setAudioSessionActive`). The approachable-concurrency upcoming features are on for every target (see `Package.swift`).

## Pipeline

1. **`AudioSource`** gives an `AudioStream`: the hardware's sample rate, and mono `[Float]` chunks. Its buffering is `.bufferingNewest(8)`, because a tuner drops old audio rather than catching up.
2. **`PitchTracker`** (a synchronous value type, which the Android bridge calls directly) feeds chunks into a `SlidingWindow` (16,384 samples, hop of 2,048), and analyzes only the newest complete window. A new note needs `startRMS` on the pitch's own level (`Detection.level`). Quieter windows only continue a note within `followCents`, with `followGrace` missed windows allowed. **`PitchAnalyzer`** is a thin actor around it, for Swift concurrency: `readings(from:)` turns an `AudioStream` into a stream of readings.
3. **`PitchDetector`**: RMS floor → Hann window and FFT → harmonic product spectrum → loudest-bin fallback (`fundamentalThreshold`) → clarity check (`minimumClarity`) → parabolic refinement, only on a true hilltop. Searches 60–1500 Hz. The FFT is `PowerSpectrum` (`Spectrum.swift`): vDSP where Accelerate exists, otherwise `PortableRealFFT`, pure Swift. Both return the textbook `|X[k]|²` scale. The window, multiply and RMS are plain Swift (`Signal`) everywhere, so only the FFT differs between platforms. `PitchDetector`'s internal `init(..., backend:)` picks one, for tests.
4. **Matching:** `Tuning.nearestString(to:)` matches by cents, and gives nothing more than 300 cents from every string. `Note.nearest(to:)` is the chromatic version. `Note` is MIDI-based (A4 = 69 = 440 Hz). `Tuning.name(of:)` spells notes with the tuning's sharps or flats.
   - **12-string:** `tuning.twelveString` pairs each string, as on a standard 12-string: the four low strings with one an octave up, the top two in unison. `strings` then lists all 12, each pair together, thicker string first; `stringsPerCourse` is 2 and `courses` gives each pair's positions. Strings can share a note (the unison pairs, and across pairs in tunings like DADGAD), and readings can't tell those apart.
5. **`TunerSession`** (value type): `idle`, `listening`, `hearing`, `faded` or `failed`.
   - Smoothing blends the cents of the same note.
   - After `silenceWindows` quiet readings, the note fades.
   - Per-string checks: earned after `holdReadings` readings in a row within `inTuneCents`, lost after as many past `outOfTuneCents`.
   - Strings that share a note get their checks one pluck at a time: a pluck held in tune checks the first of them still unchecked, and one held out of tune takes the last check given. A new pluck is a different note, a quiet reading, or a reading `pluckRise` (3) times louder than the pluck's quietest so far (`PitchReading.level`), which catches the second string of a pair plucked while the first still rings.
   - `celebrations` goes up once each time all strings are checked.
   - `startOver()` clears the checks and note, and a tuning change calls it.
   - **Cues**: `checksEarned` goes up when a string earns its check, and `checkAnnouncement` is what a screen reader should say (wording in `CheckAnnouncement.swift`, so both apps match). The app makes the sounds, and sets `isPaused` until they're over, because the microphone hears them. That's also why `MicrophoneSource` uses `.playAndRecord`.

## Tests

- `Tests/TunerDSPTests/TestSignal.swift` makes deterministic synthetic audio: sines, `pluckedString` and `weakFundamental` presets, seeded noise. Use it instead of recordings.
- Session tests call `handle(_:)` with handmade `PitchReading`s, with no audio or timing.
- `SpectrumTests.swift` keeps the two FFTs honest:
  - the portable FFT is checked against the textbook DFT;
  - on Apple platforms, the two FFTs' spectra must agree, and detected pitches within 0.1 cent;
  - the Hann window must match vDSP's.
