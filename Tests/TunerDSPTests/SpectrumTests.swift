//
//  SpectrumTests.swift
//  TunerKit
//
//  The portable FFT must agree with the textbook DFT, and with Accelerate,
//  so that Android detects exactly the pitches iOS does.
//

import Foundation
import Testing
@testable import TunerDSP

#if canImport(Accelerate)
import Accelerate
#endif

/// `|X[k]|²` for `k < N/2`, straight from the definition: slow, but obviously right.
private func textbookPowerSpectrum(_ samples: [Float]) -> [Float] {
    let n = samples.count
    return (0..<n / 2).map { k in
        var real = 0.0, imaginary = 0.0
        for (index, sample) in samples.enumerated() {
            let angle = -2 * Double.pi * Double(k * index) / Double(n)
            real += Double(sample) * cos(angle)
            imaginary += Double(sample) * sin(angle)
        }
        return Float(real * real + imaginary * imaginary)
    }
}

/// The largest difference between two spectra, relative to the largest bin.
private func relativeDifference(_ a: [Float], _ b: [Float]) -> Float {
    let peak = max(a.max() ?? 0, b.max() ?? 0)
    guard peak > 0 else { return 0 }
    return zip(a, b).map { abs($0 - $1) }.max()! / peak
}

/// Signals a tuner meets: pure, harmonic, weak fundamental, noisy, silent.
private let signals: [(name: String, samples: [Float])] = [
    ("sine 110 Hz", TestSignal.sine(frequency: 110, count: 16_384)),
    ("sine between bins", TestSignal.sine(frequency: 196.7, phase: 0.4, count: 16_384)),
    ("plucked low E", TestSignal.tone(fundamental: 82.4069, harmonics: TestSignal.pluckedString, count: 16_384)),
    ("weak fundamental", TestSignal.tone(fundamental: 110, harmonics: TestSignal.weakFundamental, count: 16_384)),
    ("noise", TestSignal.noise(amplitude: 0.1, count: 16_384)),
    ("string in noise", TestSignal.mix(
        TestSignal.tone(fundamental: 146.8324, harmonics: TestSignal.pluckedString, count: 16_384),
        TestSignal.noise(amplitude: 0.05, count: 16_384))),
]

struct PortableFFTTests {

    @Test("Matches the textbook DFT", arguments: [4, 8, 16, 64, 256])
    func matchesTextbook(_ size: Int) {
        var random = SplitMix64(seed: UInt64(size))
        let samples = (0..<size).map { _ in Float.random(in: -1...1, using: &random) }

        let fast = PortableRealFFT(count: size).powerSpectrum(samples)
        let slow = textbookPowerSpectrum(samples)

        #expect(relativeDifference(fast, slow) < 1e-5)
    }

    @Test("A pure tone on a bin lands on that bin only")
    func toneOnBin() {
        let size = 1_024
        let bin = 37
        let samples = (0..<size).map { Float(sin(2 * Double.pi * Double(bin * $0) / Double(size))) }

        let spectrum = PortableRealFFT(count: size).powerSpectrum(samples)

        #expect(spectrum.indices.max { spectrum[$0] < spectrum[$1] } == bin)
        // A unit sine of N samples has |X| = N/2 at its bin.
        #expect(abs(spectrum[bin] - Float(size * size / 4)) / Float(size * size / 4) < 1e-5)
    }

    /// `swift test -Xswiftc -DTUNERKIT_PORTABLE_FFT` runs every detector test
    /// on the portable FFT, as Android does. This checks the flag took effect.
    @Test("The build flag picks the backend")
    func preferredBackend() {
        #if canImport(Accelerate) && !TUNERKIT_PORTABLE_FFT
        #expect(SpectrumBackendKind.preferred == .accelerate)
        #else
        #expect(SpectrumBackendKind.preferred == .portable)
        #endif
    }

    @Test("The Hann window is periodic: 0 at the start, 1 in the middle")
    func hannShape() {
        let window = Signal.hannWindow(count: 8)
        #expect(window[0] == 0)
        #expect(abs(window[4] - 1) < 1e-7)
        #expect(abs(window[2] - 0.5) < 1e-7)
        #expect(abs(window[6] - 0.5) < 1e-7)
    }
}

#if canImport(Accelerate)
struct BackendParityTests {

    @Test("The Hann window matches vDSP's")
    func hannMatchesVDSP() {
        let ours = Signal.hannWindow(count: 16_384)
        let theirs = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                                 count: 16_384, isHalfWindow: false)

        #expect(zip(ours, theirs).map { abs($0 - $1) }.max()! < 1e-6)
    }

    @Test("Portable and Accelerate spectra agree", arguments: signals.indices)
    func spectraAgree(_ index: Int) {
        let samples = Signal.multiply(signals[index].samples, Signal.hannWindow(count: 16_384))

        let accelerate = PowerSpectrum(count: 16_384, kind: .accelerate)(samples)
        let portable = PowerSpectrum(count: 16_384, kind: .portable)(samples)

        #expect(relativeDifference(accelerate, portable) < 1e-4, "\(signals[index].name)")
    }

    @Test("Both backends detect the same pitch, within 0.1 cent",
          arguments: [82.4069, 110.0, 146.8324, 195.9977, 246.9417, 329.6276], [-40.0, -7.0, 0.0, 3.0, 25.0])
    func pitchesAgree(_ hz: Double, _ offset: Double) throws {
        let played = hz * pow(2, offset / 1200)
        let samples = TestSignal.tone(fundamental: played, harmonics: TestSignal.pluckedString, count: 16_384)

        let accelerate = try #require(
            PitchDetector(sampleRate: TestSignal.defaultSampleRate, windowSize: 16_384, backend: .accelerate)
                .detect(samples))
        let portable = try #require(
            PitchDetector(sampleRate: TestSignal.defaultSampleRate, windowSize: 16_384, backend: .portable)
                .detect(samples))

        #expect(abs(1200 * log2(portable / accelerate)) < 0.1)
    }

    @Test("Both backends agree that noise has no pitch")
    func noiseAgrees() {
        let samples = TestSignal.noise(amplitude: 0.2, count: 16_384)
        for kind in SpectrumBackendKind.available {
            let detector = PitchDetector(sampleRate: TestSignal.defaultSampleRate, windowSize: 16_384, backend: kind)
            #expect(detector.detect(samples) == nil, "\(kind)")
        }
    }
}
#endif

struct PitchTrackerTests {

    /// One second of a plucked string in 0.1 s chunks, as the mic delivers.
    private func chunks(of hz: Double) -> [[Float]] {
        let samples = TestSignal.tone(fundamental: hz, harmonics: TestSignal.pluckedString,
                                      count: Int(TestSignal.defaultSampleRate))
        return stride(from: 0, to: samples.count, by: 4_800).map {
            Array(samples[$0..<min($0 + 4_800, samples.count)])
        }
    }

    @Test("Synchronously gives the same readings as the analyzer actor")
    func matchesAnalyzer() async {
        let played = 110.0 * pow(2, -12.0 / 1200)
        var tracker = PitchTracker(sampleRate: TestSignal.defaultSampleRate, tuning: .standard)
        let analyzer = PitchAnalyzer(sampleRate: TestSignal.defaultSampleRate, tuning: .standard)

        var fromTracker: [PitchReading?] = []
        var fromAnalyzer: [PitchReading?] = []
        for chunk in chunks(of: played) {
            fromTracker += tracker.process(chunk)
            fromAnalyzer += await analyzer.process(chunk)
        }

        #expect(!fromTracker.isEmpty)
        #expect(fromTracker == fromAnalyzer)
    }

    @Test("A tuning change applies to the next reading")
    func tuningChange() throws {
        let lowD = Note(midiNumber: 38)
        var tracker = PitchTracker(sampleRate: TestSignal.defaultSampleRate, tuning: .standard)
        let all = chunks(of: lowD.frequency)

        var before: [PitchReading?] = []
        for chunk in all[..<5] { before += tracker.process(chunk) }
        tracker.setTuning(.dropD)
        var after: [PitchReading?] = []
        for chunk in all[5...] { after += tracker.process(chunk) }

        #expect(try #require(before.last ?? nil).note == Note(midiNumber: 40))   // low E, 200 flat
        #expect(try #require(after.last ?? nil).note == lowD)
    }
}
