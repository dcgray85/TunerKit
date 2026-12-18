//
//  MicrophoneErrorTests.swift
//  TunerKit
//
//  The app shows these errors' localizedDescription, so it must be words,
//  not "MicrophoneError error 1".
//

// TunerMicrophone is empty off Apple platforms (Android).
#if canImport(AVFoundation)

import Foundation
import Testing
import TunerMicrophone

struct MicrophoneErrorTests {

    @Test("Errors describe themselves in words", arguments: [
        MicrophoneError.alreadyRunning, .noInputAvailable,
    ])
    func readableDescription(_ error: MicrophoneError) {
        let description = (error as Error).localizedDescription
        #expect(!description.contains("MicrophoneError"))
        #expect(!description.contains("error"))
        #expect(description.hasSuffix("."))
    }

    @Test("No input suggests what to do")
    func noInputAdvice() {
        let description = (MicrophoneError.noInputAvailable as Error).localizedDescription
        #expect(description.contains("Another app or a phone call"))
    }
}

#endif
