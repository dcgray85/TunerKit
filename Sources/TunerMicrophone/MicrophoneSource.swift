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
            "No microphone input is available. Another app or a phone call may be using it. Close it, then switch back to GetN2n."
        }
    }
}

/// Captures audio from the device microphone.
///
/// If the audio is cut off while running (an interruption such as a phone
/// call or Siri ends, or the route changes, e.g. AirPods connect), the
/// engine has stopped and the format may have changed, so the stream
/// finishes: call `stop()`, then `start()` again for a fresh one.
@MainActor
public final class MicrophoneSource: AudioSource {
    
    private let engine = AVAudioEngine()
    
    /// The "push" end of the stream: the tap pushes chunks in, and
    /// whoever loops over `AudioStream.chunks` receives them.
    private var continuation: AsyncStream<[Float]>.Continuation?

    /// Watches for the audio being cut off while running.
    private var observers: [any NSObjectProtocol] = []

    /// The audio session's release after the last `stop()`. Releasing can
    /// take a moment, so it runs in the background; `start()` waits for it,
    /// or it could land after the new start and switch the session off.
    private var deactivation: Task<Void, Never>?

    public init() {}
    
    public func start() async throws -> AudioStream {
        guard continuation == nil else {
            throw MicrophoneError.alreadyRunning
        }
        
        await deactivation?.value
        deactivation = nil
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
        watchForCutOff()
        
        return AudioStream(
            sampleRate: format.sampleRate,
            chunks: stream
        )
    }
    
    public func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        continuation = nil
        let previous = deactivation
        deactivation = Task {
            await previous?.value
            try? await setAudioSessionActive(false)
        }
    }

    /// Finishes the stream when the audio is cut off for good: the engine
    /// configuration changed (a new route; the engine has stopped), or an
    /// interruption ended (the engine stopped when it began). While the
    /// interruption lasts, the stream just goes quiet and the note fades.
    ///
    /// An interruption's end arrives as a resumption recommendation (iOS 27).
    /// The tuner restarts whatever it recommends: the recommendation is about
    /// resuming playback, and the user is in the app waiting to tune. If the
    /// microphone still isn't available, the restart says so.
    private func watchForCutOff() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.continuation?.finish() }
        })
        #if os(iOS)
        observers.append(center.addObserver(
            forName: AVAudioSession.resumptionRecommendationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.continuation?.finish() }
        })
        #endif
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
        // Playback too, so the app can chime while it listens (`.record`
        // silences it): from the speaker, not the earpiece, or headphones.
        // A2DP is output only, so Bluetooth headphones don't take over the
        // microphone.
        try session.setCategory(.playAndRecord, mode: .measurement,
                                options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
    } else {
        try session.setActive(false, options: .notifyOthersOnDeactivation)
    }
    #endif
}

#endif
