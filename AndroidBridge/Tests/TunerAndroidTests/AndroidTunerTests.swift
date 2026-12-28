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
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        #expect(tuner.stateKind == 0)
        #expect(tuner.noteName == "")
        #expect(tuner.heardMask == 0)
        #expect(tuner.stringsPerCourse == 1)
        #expect(tuner.tunedMask == 0)
        #expect(tuner.tuningName == "Standard")
        #expect(tuner.stringNames == ["E", "A", "D", "G", "B", "E"])
    }

    @Test("Reports the note, octave, string and cents of a slightly flat A")
    func hearsNote() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        play(tuner, 110 * pow(2, -15.0 / 1200))

        #expect(tuner.stateKind == 1)
        #expect(tuner.noteName == "A")
        #expect(tuner.octave == 2)
        #expect(tuner.heardMask == 1 << 1)
        #expect(abs(tuner.cents + 15) < 1)
        #expect(!tuner.isInTune)
        #expect(tuner.tunedMask == 0)
    }

    @Test("A string held in tune gets its bit in the mask")
    func checksString() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        play(tuner, Note(midiNumber: 50).frequency)   // D3, string 2

        #expect(tuner.isInTune)
        #expect(tuner.tunedMask == 1 << 2)
        #expect(!tuner.allInTune)
    }

    @Test("All six strings in tune: the mask fills and celebrations goes up once")
    func celebrates() throws {
        let tuning = try #require(Tuning.named("Drop D"))
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: tuning.name, twelveString: false)
        for string in tuning.strings {
            play(tuner, string.frequency)
            silence(tuner, seconds: 3)   // let the string fade, as between plucks
        }

        #expect(tuner.tunedMask == 0b111111)
        #expect(tuner.allInTune)
        #expect(tuner.celebrations == 1)
    }

    @Test("A check earned is a cue, with its words; paused, nothing changes")
    func cues() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        #expect(tuner.checksEarned == 0)
        #expect(tuner.checkAnnouncement == "")
        play(tuner, 82.4069)
        #expect(tuner.checksEarned == 1)
        #expect(tuner.checkAnnouncement == "E on the sixth string is now in tune.")

        tuner.setPaused(true)
        play(tuner, 110)
        #expect(tuner.noteName == "E")
        #expect(tuner.checksEarned == 1)

        tuner.setPaused(false)
        play(tuner, 110)
        #expect(tuner.checksEarned == 2)
    }

    @Test("When the string goes quiet the note stays, faded")
    func fades() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        play(tuner, 82.4069)
        silence(tuner, seconds: 4)

        #expect(tuner.stateKind == 2)
        #expect(tuner.noteName == "E")
    }

    @Test("Notes use the tuning's flats")
    func flats() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Half Step Down", twelveString: false)
        play(tuner, Note(midiNumber: 39).frequency)   // Eb2

        #expect(tuner.noteName == "Eb")
        #expect(tuner.heardMask == 1 << 0)
        #expect(tuner.stringNames.first == "Eb")
    }

    @Test("Changing tuning or starting over clears the checks and the note")
    func clears() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        play(tuner, 110)
        #expect(tuner.tunedMask != 0)

        tuner.startOver()
        #expect(tuner.tunedMask == 0)
        #expect(tuner.stateKind == 0)
        #expect(tuner.tuningName == "Standard")

        play(tuner, 110)
        tuner.setTuning(name: "DADGAD", twelveString: false)
        #expect(tuner.tunedMask == 0)
        #expect(tuner.tuningName == "DADGAD")
        #expect(tuner.stringNames == ["D", "A", "D", "G", "A", "D"])
    }

    @Test("An unknown tuning name means chromatic: nearest note, no strings")
    func chromatic() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "", twelveString: false)
        play(tuner, 440)

        #expect(tuner.noteName == "A")
        #expect(tuner.octave == 4)
        #expect(tuner.heardMask == 0)
        #expect(tuner.stringsPerCourse == 0)
        #expect(tuner.stringNames.isEmpty)
        #expect(tuner.tuningName == "")
    }

    @Test("Lists every song with its details")
    func songs() {
        let positions = 0..<AndroidTuner.songCount()

        #expect(positions.map(AndroidTuner.songTitle(index:)) == Song.all.map(\.title))
        #expect(positions.map(AndroidTuner.songArtist(index:)) == Song.all.map(\.artist))
        #expect(positions.map(AndroidTuner.songTuningName(index:)) == Song.all.map(\.tuning.name))
        #expect(positions.map(AndroidTuner.songCapo(index:)) == Song.all.map { Int32($0.capo) })
        #expect(positions.map(AndroidTuner.songIsTwelveString(index:)) == Song.all.map(\.isTwelveString))
        #expect(positions.map(AndroidTuner.songNote(index:)) == Song.all.map { $0.note ?? "" })
    }

    @Test("A position outside the song list is empty, not a crash", arguments: [-1, AndroidTuner.songCount()])
    func songOutsideList(_ index: Int32) {
        #expect(AndroidTuner.songTitle(index: index) == "")
        #expect(AndroidTuner.songArtist(index: index) == "")
        #expect(AndroidTuner.songTuningName(index: index) == "")
        #expect(AndroidTuner.songCapo(index: index) == 0)
        #expect(!AndroidTuner.songIsTwelveString(index: index))
        #expect(AndroidTuner.songNote(index: index) == "")
    }

    @Test("Lists the tunings and their strings")
    func tunings() {
        #expect(AndroidTuner.tuningNames() == Tuning.all.map(\.name))
        #expect(AndroidTuner.stringNames(tuningName: "Open G", twelveString: false) == ["D", "G", "D", "G", "B", "D"])
        #expect(AndroidTuner.stringNames(tuningName: "nope", twelveString: true).isEmpty)
    }

    @Test("A 12-string lists its strings in pairs, the thicker string first")
    func twelveStringNames() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: true)

        #expect(tuner.stringsPerCourse == 2)
        #expect(tuner.stringNames == ["E", "E", "A", "A", "D", "D", "G", "G", "B", "B", "E", "E"])
        #expect(AndroidTuner.stringNames(tuningName: "Half Step Down", twelveString: true).count == 12)
    }

    @Test("A unison pair is heard as both strings; each pluck held in tune checks one")
    func unisonPair() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: true)
        let b3 = Note(midiNumber: 59).frequency

        play(tuner, b3)
        #expect(tuner.heardMask == 0b11 << 8)
        #expect(tuner.tunedMask == 1 << 8)

        silence(tuner, seconds: 3)
        play(tuner, b3)
        #expect(tuner.tunedMask == 0b11 << 8)
    }

    @Test("The octave string is told apart from its partner")
    func octaveString() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: true)

        play(tuner, Note(midiNumber: 55 + 12).frequency)   // G4, the G pair's octave string

        #expect(tuner.heardMask == 1 << 7)
        #expect(tuner.octave == 4)
        #expect(tuner.tunedMask == 1 << 7)
    }

    @Test("Switching to 12 strings clears the checks")
    func switchToTwelve() {
        let tuner = AndroidTuner(sampleRate: Int32(sampleRate), tuningName: "Standard", twelveString: false)
        play(tuner, 110)
        #expect(tuner.tunedMask != 0)

        tuner.setTuning(name: "Standard", twelveString: true)

        #expect(tuner.tunedMask == 0)
        #expect(tuner.stringsPerCourse == 2)
    }
}
