# TunerKit

[![CI](https://github.com/dcgray85/TunerKit/actions/workflows/ci.yml/badge.svg)](https://github.com/dcgray85/TunerKit/actions/workflows/ci.yml)

A guitar tuner's pitch detection and logic, in Swift. It's the shared core of GetN2n, a guitar tuner for [iPhone and iPad](https://github.com/dcgray85/getn2n) and [Android](https://github.com/dcgray85/getn2n-android): both apps run this same code.

You give it microphone audio. It tells you the note being played, how many cents sharp or flat it is, and which strings of the chosen tuning have been held in tune.

## What's in it

| Product | What it does | Platforms |
|---|---|---|
| **TunerDSP** | Notes, tunings, and pitch detection: an FFT with a harmonic product spectrum and peak interpolation, from 60 Hz to 1.5 kHz, which covers every guitar string, down to drop and open tunings. `PitchAnalyzer` turns a stream of audio into pitch readings. | All |
| **TunerEngine** | `TunerSession`: what a tuner screen shows. It smooths the readings, fades a note when its string goes quiet, keeps a check on each string held in tune, and notices when they all are. | All |
| **TunerMicrophone** | The device microphone (`MicrophoneSource`, using AVAudioEngine) and its permission. When a call, Siri or a route change cuts the audio off, its stream ends, so you know to start it again. | Apple |
| **AndroidBridge** (a separate package in `AndroidBridge/`) | A Kotlin/Java API for Android, generated with [swift-java](https://github.com/swiftlang/swift-java). | Android |

The tunings are Standard, Drop D, Half Step Down, Whole Step Down, DADGAD, Open D, Open G and Open E, plus chromatic (any note). Each tuning also has a 12-string version (`Tuning.standard.twelveString`), with the four low strings paired an octave up and the top two in unison. Strings that share a note get their check marks one pluck at a time.

`Song.all` lists well-known songs with the tuning each one was recorded in, and the capo's fret where it's known.

## Requirements

- Swift 6.2 or later.
- **Apple:** iOS 27 or macOS 27. On Apple platforms the FFT uses Accelerate.
- **Android:** the [Swift SDK for Android](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html) (Swift 6.4), API 28 or later. Off Apple platforms, a portable FFT written in Swift takes Accelerate's place. TunerDSP and TunerEngine use no Foundation, which keeps the Android app small.

## Using it

Add the package:

```swift
.package(url: "https://github.com/dcgray85/TunerKit", branch: "main"),
```

and the products you need, such as `.product(name: "TunerDSP", package: "TunerKit")`.

Then listen and tune:

```swift
import TunerDSP
import TunerEngine
import TunerMicrophone

@MainActor
func tune() async throws {
    guard await MicrophonePermission.request() == .granted else { return }

    let source = MicrophoneSource()
    let audio = try await source.start()
    defer { source.stop() }

    let tuning = Tuning.named("Drop D") ?? .standard
    let analyzer = PitchAnalyzer(sampleRate: audio.sampleRate, tuning: tuning)
    var session = TunerSession(tuning: tuning)
    session.begin()

    for await reading in analyzer.readings(from: audio) {
        session.handle(reading)
        if case .hearing(let note, let cents) = session.state {
            print(tuning.name(of: note), note.octave, cents, session.isInTune ? "in tune" : "")
        }
        if session.allInTune { break }
    }
}
```

A stream that ends on its own means the audio was cut off, for example by a phone call. Call `stop()`, then `start()` again. `FakeAudioSource` plays a synthetic string, for SwiftUI previews and screenshots.

### From Kotlin

`AndroidBridge` wraps all of this in one class, `com.dcgray.tunerkit.AndroidTuner`. You call it on one thread, with chunks of audio from `AudioRecord`:

```kotlin
SwiftArena.ofConfined().use { arena ->
    val tuner = AndroidTuner.init(48_000, "Standard", false, arena)  // true: 12-string
    tuner.process(samples)            // a FloatArray of microphone audio
    if (tuner.stateKind == 1) {       // 1: hearing a note
        println("${tuner.noteName}${tuner.octave} ${tuner.cents} cents")
    }
}
```

[GetN2n for Android](https://github.com/dcgray85/getn2n-android) shows the whole setup: building the bridge with Gradle, the microphone and the threading. `AndroidBridge/` and [CLAUDE.md](CLAUDE.md) cover the details.

## Building and testing

```sh
swift build
swift test

# The tests again, on the portable FFT that Android uses
swift test -Xswiftc -DTUNERKIT_PORTABLE_FFT

# The Kotlin bridge's tests (needs JDK 25)
cd AndroidBridge && swift test

# The tests on an Android emulator or device
scripts/android-test.sh --run
```

The tests use [Swift Testing](https://developer.apple.com/xcode/swift-testing/). They play synthetic guitar strings, with harmonics, detuning and decay, and check the detected pitch to a fraction of a cent.

[CI](.github/workflows/ci.yml) runs them on every push and pull request: on macOS, and on an Android emulator through Swift's official [github-workflows](https://github.com/swiftlang/github-workflows).

## Design notes

[CLAUDE.md](CLAUDE.md) explains the pipeline, the concurrency model and the rules that keep the code portable.
