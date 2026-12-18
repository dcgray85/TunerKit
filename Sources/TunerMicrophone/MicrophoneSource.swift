//
//  MicrophoneSource.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/2/26.
//

// Apple platforms only: elsewhere (Android) this module is empty.
#if canImport(AVFoundation)

import Foundation
import AVFoundation
import TunerDSP

public enum MicrophoneError: LocalizedError {
    /// `start()` was called again before `stop()`.
    case alreadyRunning
    /// The audio session came up with no usable input: usually another app
    /// or a phone call has the microphone, or the audio route was changing.
    case noInputAvailable

    /// Shown to the user, after "Couldn't start the microphone:".
    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            "It's already listening."
        case .noInputAvailable:
            "No microphone input is available. Another app or a phone call may be using it. Close it, then quit and reopen the tuner."
        }
    }
}

/// Captures audio from the device microphone.
@MainActor
public final class MicrophoneSource: AudioSource {
    
    private let engine = AVAudioEngine()
    
    /// The "push" end of the stream: the tap pushes chunks in, and
    /// whoever loops over `AudioStream.chunks` receives them.
    private var continuation: AsyncStream<[Float]>.Continuation?

    public init() {}
    
    public func start() async throws -> AudioStream {
        guard continuation == nil else {
            throw MicrophoneError.alreadyRunning
        }
        
        try await setAudioSessionActive(true)
        
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw MicrophoneError.noInputAvailable
        }
        
        // If the analyzer falls behind, keep only the newest chunks:
        // a tuner should know what you're playing now, no catch up
        // on the past.
        let (stream, continuation) = AsyncStream.makeStream(
            of: [Float].self,
            bufferingPolicy: .bufferingNewest(8)
        )
        self.continuation = continuation
        
        try input.installAudioTap(
            onBus: 0,
            bufferSize: 4_096,
            format: format,
            tapProvider: Self.makeTapBlock(sendingTo: continuation)
        )
        
        engine.prepare()
        try engine.start()
        
        return AudioStream(
            sampleRate: format.sampleRate,
            chunks: stream
        )
    }
    
    public func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        continuation = nil
        Task {
            try? await setAudioSessionActive(false)
        }
    }
    
    nonisolated
    private static func makeTapBlock(
        sendingTo continuation: AsyncStream<[Float]>.Continuation
    ) -> @Sendable (AVReadOnlyAudioPCMBuffer, AVAudioTime) -> Void {
        { buffer, _ in
            guard case .float(let span) = buffer.channelData(0) else {
                return
            }
            let samples = span.withUnsafeBufferPointer { Array($0) }
            continuation.yield(samples)
        }
    }
}


/// Sets up (or releases) the app's audio session for measuring input. Only
/// iOS has audio sessions; elsewhere there's nothing to do.
@concurrent
private func setAudioSessionActive(_ active: Bool) async throws {
    #if os(iOS)
    let session = AVAudioSession.sharedInstance()
    if active {
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
    } else {
        try session.setActive(false, options: .notifyOthersOnDeactivation)
    }
    #endif
}

#endif
