//
//  PitchAnalyzer.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/6/26.
//

/// Turns chunks of audio into pitch readings, off the main thread.
/// A thin actor around `PitchTracker`, which has the logic; only readings
/// leave.
public actor PitchAnalyzer {

    private var tracker: PitchTracker

    /// See `PitchTracker.init` for what each setting does.
    public init(
        sampleRate: Double,
        windowSize: Int = 16_384,
        hopSize: Int = 2_048,
        tuning: Tuning? = nil,
        startRMS: Float = 0.002,
        followCents: Double = 100,
        followGrace: Int = 10
    ) {
        tracker = PitchTracker(sampleRate: sampleRate, windowSize: windowSize, hopSize: hopSize,
                               tuning: tuning, startRMS: startRMS,
                               followCents: followCents, followGrace: followGrace)
    }

    /// Matches readings from now on to `tuning`'s strings (nil: chromatic).
    public func setTuning(_ tuning: Tuning?) {
        tracker.setTuning(tuning)
    }

    /// Feeds one chunk of audio; see `PitchTracker.process(_:)`.
    public func process(_ chunk: [Float]) -> [PitchReading?] {
        tracker.process(chunk)
    }

    /// Analyzes an audio stream, producing a stream of readings that ends
    /// when the audio ends (or when the reader stop listening).
    nonisolated
    public static func readings(
        from audio: AudioStream,
        tuning: Tuning? = nil,
        windowSize: Int = 16_384,
        hopSize: Int = 2_048
    ) -> AsyncStream<PitchReading?> {
        
        PitchAnalyzer(
            sampleRate: audio.sampleRate,
            windowSize: windowSize,
            hopSize: hopSize,
            tuning: tuning
        ).readings(from: audio)
    }

    /// Like `readings(from:tuning:...)`, but with an analyzer you keep, so you
    /// can change its tuning while it runs. `audio` must be at the sample
    /// rate the analyzer was made for.
    nonisolated
    public func readings(from audio: AudioStream) -> AsyncStream<PitchReading?> {
        let analyzer = self
        let (readings, continuation) = AsyncStream.makeStream(of: PitchReading?.self)
        
        let task = Task {
            for await chunk in audio.chunks {
                for reading in await analyzer.process(chunk) {
                    continuation.yield(reading)
                }
            }
            continuation.finish()   // audio ended, so readings end too.
        }
        // If the reader stop listening (eg, the screen goes away), stop analyzing.
        continuation.onTermination = { _ in task.cancel() }
        return readings
    }
}
