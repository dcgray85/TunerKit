//
//  MicrophonePermission.swift
//  TunerKit
//

// Apple platforms only: elsewhere (Android) this module is empty.
#if canImport(AVFoundation)

import AVFoundation

/// Whether the app may record from the microphone.
public enum MicrophonePermission: Sendable {
    case undetermined
    case denied
    case granted

    /// The current setting.
    public static var current: MicrophonePermission {
        switch AVAudioApplication.shared.recordPermission {
        case .denied:   .denied
        case .granted:  .granted
        default:        .undetermined
        }
    }

    /// Shows the system alert (first time only), then returns the answer.
    public static func request() async -> MicrophonePermission {
        _ = await AVAudioApplication.requestRecordPermission()
        return current
    }
}

#endif
