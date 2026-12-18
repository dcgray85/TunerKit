//
//  AndroidTunerTests.swift
//  TunerAndroidBridge
//
//  AndroidTuner is what Kotlin sees, so these play it audio the way the
//  Android app will: 0.1 s chunks of a plucked string.
//

import Foundation
import Testing
import TunerAndroid
import TunerDSP

private let sampleRate = 48_000

/// `seconds` of a plucked string at `hz`, in 0.1 s chunks.
private func pluck(_ hz: Double, seconds: Double = 2) -> [[Float]] {
    let count = Int(seconds * Double(sampleRate))
    let samples: [Float] = (0..<count).map { n in
        let t = Double(n) / Double(sampleRate)
        let partials = [(1.0, 0.50), (2.0, 0.25), (3.0, 0.12), (4.0, 0.06)]
        return Float(partials.reduce(0) { $0 + $1.1 * sin(2 * .pi * hz * $1.0 * t) })
    }
    return stride(from: 0, to: count, by: sampleRate / 10).map {
        Array(samples[$0..<min($0 + sampleRate / 10, count)])
    }
}

private func play(_ tuner: AndroidTuner, _ hz: Double, seconds: Double = 2) {
    for chunk in pluck(hz, seconds: seconds) { tuner.process(samples: chunk) }
}

private func silence(_ tuner: AndroidTuner, seconds: Double) {
    for _ in 0..<Int(seconds * 10) { tuner.process(samples: [Float](repeating: 0, count: sampleRate / 10)) }
}

struct AndroidTunerTests {

    @Test("Starts listening, with nothing heard")
    func startsListening() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard")
        #expect(tuner.stateKind == 0)
        #expect(tuner.noteName == "")
        #expect(tuner.heardString == -1)
        #expect(tuner.tunedMask == 0)
        #expect(tuner.tuningName == "Standard")
        #expect(tuner.stringNames == ["E", "A", "D", "G", "B", "E"])
    }

    @Test("Reports the note, octave, string and cents of a slightly flat A")
    func hearsNote() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard")
        play(tuner, 110 * pow(2, -15.0 / 1200))

        #expect(tuner.stateKind == 1)
        #expect(tuner.noteName == "A")
        #expect(tuner.octave == 2)
        #expect(tuner.heardString == 1)
        #expect(abs(tuner.cents + 15) < 1)
        #expect(!tuner.isInTune)
        #expect(tuner.tunedMask == 0)
    }

    @Test("A string held in tune gets its bit in the mask")
    func checksString() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard")
        play(tuner, Note(midiNumber: 50).frequency)   // D3, string 2

        #expect(tuner.isInTune)
        #expect(tuner.tunedMask == 1 << 2)
        #expect(!tuner.allInTune)
    }

    @Test("All six strings in tune: the mask fills and celebrations goes up once")
    func celebrates() throws {
        let tuning = try #require(Tuning.named("Drop D"))
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: tuning.name)
        for string in tuning.strings {
            play(tuner, string.frequency)
            silence(tuner, seconds: 3)   // let the string fade, as between plucks
        }

        #expect(tuner.tunedMask == 0b111111)
        #expect(tuner.allInTune)
        #expect(tuner.celebrations == 1)
    }

    @Test("When the string goes quiet the note stays, faded")
    func fades() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard")
        play(tuner, 82.4069)
        silence(tuner, seconds: 4)

        #expect(tuner.stateKind == 2)
        #expect(tuner.noteName == "E")
    }

    @Test("Notes use the tuning's flats")
    func flats() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Half Step Down")
        play(tuner, Note(midiNumber: 39).frequency)   // Eb2

        #expect(tuner.noteName == "Eb")
        #expect(tuner.heardString == 0)
        #expect(tuner.stringNames.first == "Eb")
    }

    @Test("Changing tuning or starting over clears the checks and the note")
    func clears() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard")
        play(tuner, 110)
        #expect(tuner.tunedMask != 0)

        tuner.startOver()
        #expect(tuner.tunedMask == 0)
        #expect(tuner.stateKind == 0)
        #expect(tuner.tuningName == "Standard")

        play(tuner, 110)
        tuner.setTuning(name: "DADGAD")
        #expect(tuner.tunedMask == 0)
        #expect(tuner.tuningName == "DADGAD")
        #expect(tuner.stringNames == ["D", "A", "D", "G", "A", "D"])
    }

    @Test("An unknown tuning name means chromatic: nearest note, no strings")
    func chromatic() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "")
        play(tuner, 440)

        #expect(tuner.noteName == "A")
        #expect(tuner.octave == 4)
        #expect(tuner.heardString == -1)
        #expect(tuner.stringNames.isEmpty)
        #expect(tuner.tuningName == "")
    }

    @Test("Lists the tunings and their strings")
    func tunings() {
        #expect(AndroidTuner.tuningNames() == Tuning.all.map(\.name))
        #expect(AndroidTuner.stringNames(tuningName: "Open G") == ["D", "G", "D", "G", "B", "D"])
        #expect(AndroidTuner.stringNames(tuningName: "nope").isEmpty)
    }
}
