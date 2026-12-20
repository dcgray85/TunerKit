//
//  AudioSource.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/2/26.
//


/// A running audio capture:  where the samples come from and how fast.
nonisolated
public struct AudioStream: Sendable {
    /// Samples per second, read from the actual hardware.  never assumed.
    public let sampleRate: Double
    
    /// Chunks of mono samples, in order, as they arrive.
    public let chunks: AsyncStream<[Float]>

    public init(sampleRate: Double, chunks: AsyncStream<[Float]>) {
        self.sampleRate = sampleRate
        self.chunks = chunks
    }
}

/// Anything that can supply audio:  the real microphone, or a fake for tests and previews.
/// The stream normally runs until `stop()`. If it finishes on its own, the audio
/// was cut off (an interruption, a route change): call `stop()`, then `start()` again.
/// Main-actor isolated, as the app's UI drives it.
@MainActor
public protocol AudioSource {
    func start() async throws -> AudioStream
    func stop()
}
