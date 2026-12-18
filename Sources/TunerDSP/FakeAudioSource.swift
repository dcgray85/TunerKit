//
//  FakeAudioSource.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/6/26.
//

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#endif

/// Plays a synthetic guitar string instead of the microphone, for previews
/// and the simulator.  The pitch drifts slowly around `note` so the needle moves,
/// or follows a fixed script of `Step`s (for repeatable states like screenshots).
@MainActor
public final class FakeAudioSource: AudioSource {

    /// One held pitch in a script: `note`, `cents` off from it, for `seconds`.
    nonisolated public struct Step: Sendable {
        public let note: Note
        public let cents: Double
        public let seconds: Double

        public init(note: Note, cents: Double = 0, seconds: Double = 1.5) {
            self.note = note
            self.cents = cents
            self.seconds = seconds
        }
    }
    
    /// Everything the generator needs, bundled as a Sendable value
    /// so it can be handed to background work.
    nonisolated private struct Settings: Sendable {
        let frequency: Double       // Hz when in tune
        let driftCents: Double      // How far it wanders, +/- cents
        let driftPeriod: Double     // seconds per full wander cycle
        let steps: [Step]           // when not empty, play these instead of drifting
        let sampleRate = 48_000.0
        let chunkSize = 4_000       // 0.1 s, same as the real mic delivered

        /// The base frequency and cents offset to play `time` seconds in.
        /// A script plays each step in turn and then holds the last one.
        func pitch(at time: Double) -> (frequency: Double, cents: Double) {
            guard let last = steps.last else {
                return (frequency, driftCents * sin(2 * .pi * time / driftPeriod))
            }
            var stepEnd = 0.0
            for step in steps {
                stepEnd += step.seconds
                if time < stepEnd {
                    return (step.note.frequency, step.cents)
                }
            }
            return (last.note.frequency, last.cents)
        }
    }
    
    private let settings: Settings
    private var task: Task<Void, Never>?
    
    public init(
        note: Note = Note(midiNumber: 45),
        driftCents: Double = 15,
        driftPeriod: Double = 6
    ) {
        settings = Settings(
            frequency: note.frequency,
            driftCents: driftCents,
            driftPeriod: driftPeriod,
            steps: []
        )
    }

    /// Plays `steps` in order, each at a fixed pitch with no drift, then
    /// holds the last one. For repeatable states, e.g. App Store screenshots.
    public init(steps: [Step]) {
        precondition(!steps.isEmpty, "A script needs at least one step")
        settings = Settings(
            frequency: steps[0].note.frequency,
            driftCents: 0,
            driftPeriod: 1,
            steps: steps
        )
    }
    
    public func start() async throws -> AudioStream {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [Float].self,
            bufferingPolicy: .bufferingNewest(8)
        )
        let settings = settings
        let task = Task { await Self.play(settings, into: continuation) }
        self.task = task
        continuation.onTermination = { _ in task.cancel() }
        return AudioStream(
            sampleRate: settings.sampleRate,
            chunks: stream
        )
    }
    
    public func stop() {
        task?.cancel()
        task = nil
    }
    
    /// Generates 0.1 s chunks at real-time speed until cancelled.
    /// @concurrent: run on a background thread, not the main actor.
    @concurrent
    nonisolated
    private static func play(
        _ s: Settings,
        into continuation: AsyncStream<[Float]>.Continuation
    ) async {
        let harmonics: [(multiple: Double, amplitude: Float)] = [(1, 0.5), (2, 0.25), (3, 0.12), (4, 0.06)]
        var phase = 0.0     // where we are in the wave, carried across chunks
        var time = 0.0      // seconds since start
        
        while !Task.isCancelled {
            // This chunk's pitch: scripted, or drifting +/- driftCents along a slow sine.
            let pitch = s.pitch(at: time)
            let frequency = pitch.frequency * pow(2, pitch.cents / 1200)
            let phaseStep = 2 * .pi * frequency / s.sampleRate
            
            var chunk = [Float](repeating: 0, count: s.chunkSize)
            for i in 0..<s.chunkSize {
                chunk[i] = harmonics.reduce(0) { sum, h in
                    sum + h.amplitude * Float(sin(phase * h.multiple))
                }
                phase += phaseStep
            }
            phase = phase.truncatingRemainder(dividingBy: 2 * .pi)
            time += Double(s.chunkSize) / s.sampleRate
            
            continuation.yield(chunk)
            try? await Task.sleep(for: .milliseconds(100))  // real-time pacing
        }
        continuation.finish()
    }
}
