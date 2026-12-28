//
//  CheckCueTests.swift
//  TunerKit
//
//  The app's cues to chime and speak when a string earns its check, and
//  ignoring the microphone while it does.
//

import Testing
@testable import TunerDSP
@testable import TunerEngine

struct CheckCueTests {

    private func reading(_ note: Note, cents: Double = 0, level: Float = 0) -> PitchReading {
        PitchReading(frequency: note.frequency, note: note, cents: cents, level: level)
    }

    /// Plucks `note` and holds it in tune: 5 readings earn the check.
    private func tune(_ note: Note, in session: inout TunerSession) {
        session.handle(nil)
        for _ in 0..<5 { session.handle(reading(note)) }
    }

    @Test("Each check earned is one cue, however long the string is held")
    func oneCuePerCheck() {
        var session = TunerSession()
        let e2 = Tuning.standard.strings[0]
        #expect(session.checksEarned == 0)
        #expect(session.checkAnnouncement == nil)

        for _ in 0..<20 { session.handle(reading(e2)) }

        #expect(session.checksEarned == 1)
        #expect(session.checkAnnouncement == "E on the sixth string is now in tune.")
        // Playing a string that already has its check says nothing new.
        tune(e2, in: &session)
        #expect(session.checksEarned == 1)
    }

    @Test("A string that goes out and comes back is announced again")
    func earnedAgain() {
        var session = TunerSession(smoothing: 1)
        let e2 = Tuning.standard.strings[0]
        tune(e2, in: &session)
        for _ in 0..<5 { session.handle(reading(e2, cents: 20)) }
        #expect(session.tunedStrings.isEmpty)
        #expect(session.checksEarned == 1)

        for _ in 0..<5 { session.handle(reading(e2)) }

        #expect(session.checksEarned == 2)
    }

    @Test("The last string adds that they're all in tune")
    func allInTune() {
        var session = TunerSession()
        for note in Tuning.standard.strings { tune(note, in: &session) }

        #expect(session.checksEarned == 6)
        #expect(session.checkAnnouncement
                == "E on the first string is now in tune. All strings are in tune.")
    }

    @Test("Starting over or changing tuning clears the announcement, without a cue")
    func cleared() {
        var session = TunerSession()
        tune(Tuning.standard.strings[0], in: &session)

        session.startOver()

        #expect(session.checkAnnouncement == nil)
        #expect(session.checksEarned == 1)
    }

    @Test("Every six-string tuning's strings, sixth to first, with flats spoken")
    func sixString() {
        func said(_ tuning: Tuning) -> [String?] {
            tuning.strings.indices.map { tuning.checkAnnouncement(at: $0, tuned: [$0]) }
        }
        #expect(said(.standard) == [
            "E on the sixth string is now in tune",
            "A on the fifth string is now in tune",
            "D on the fourth string is now in tune",
            "G on the third string is now in tune",
            "B on the second string is now in tune",
            "E on the first string is now in tune",
        ])
        #expect(Tuning.named("Half Step Down")?.checkAnnouncement(at: 0, tuned: [0])
                == "E flat on the sixth string is now in tune")
        #expect(Tuning.named("Open D")?.checkAnnouncement(at: 3, tuned: [3])
                == "F sharp on the third string is now in tune")
        #expect(Tuning.standard.checkAnnouncement(at: 6, tuned: []) == nil)
    }

    @Test("A 12-string names the pair, and which of its strings")
    func twelveString() {
        let tuning = Tuning.standard.twelveString
        #expect(tuning.checkAnnouncement(at: 0, tuned: [0])
                == "E on the sixth pair, the thicker string, is now in tune")
        #expect(tuning.checkAnnouncement(at: 1, tuned: [1])
                == "E on the sixth pair, the thinner string, is now in tune")
        // In unison: which one was plucked can't be heard.
        #expect(tuning.checkAnnouncement(at: 8, tuned: [8])
                == "B on the second pair is now in tune, one string of two")
        #expect(tuning.checkAnnouncement(at: 9, tuned: [8, 9])
                == "B on the second pair is now in tune, both strings")
    }

    @Test("Every tuning can announce every string")
    func everyTuning() {
        for tuning in Tuning.all.flatMap({ [$0, $0.twelveString] }) {
            for index in tuning.strings.indices {
                let text = tuning.checkAnnouncement(at: index, tuned: [index])
                #expect(text?.first == tuning.name(of: tuning.strings[index]).first)
            }
        }
    }

    // MARK: Pausing

    @Test("While paused, a voice can't move the needle, take a check or fade the note")
    func pausedIgnoresReadings() {
        var session = TunerSession(smoothing: 1)
        let strings = Tuning.standard.strings
        tune(strings[0], in: &session)
        let before = session.state

        session.isPaused = true
        for _ in 0..<30 { session.handle(reading(strings[0], cents: 40)) }
        for _ in 0..<30 { session.handle(reading(strings[1])) }
        for _ in 0..<30 { session.handle(nil) }

        #expect(session.state == before)
        #expect(session.tunedStrings == [0])

        session.isPaused = false
        tune(strings[1], in: &session)
        #expect(session.tunedStrings == [0, 1])
    }

    @Test("One pluck ringing through a pause still checks only one of a unison pair")
    func pauseKeepsThePluck() {
        var session = TunerSession(tuning: .standard.twelveString)
        let b3 = session.tuning!.strings[8]
        for _ in 0..<5 { session.handle(reading(b3, level: 0.1)) }
        #expect(session.tunedStrings == [8])

        session.isPaused = true
        for _ in 0..<8 { session.handle(nil) }
        session.isPaused = false
        for _ in 0..<10 { session.handle(reading(b3, level: 0.05)) }

        #expect(session.tunedStrings == [8])
    }
}
