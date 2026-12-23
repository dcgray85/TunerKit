//
//  TuningTests.swift
//  TunerKit
//
//  Guitar-string mode: always match one of the tuning's strings,
//  even when the string is far out of tune.
//

import Foundation
import Testing
@testable import TunerDSP

private let e2 = Note(midiNumber: 40)
private let a2 = Note(midiNumber: 45)
private let d3 = Note(midiNumber: 50)
private let e4 = Note(midiNumber: 64)

/// The frequency `cents` away from `note`.
private func frequency(_ note: Note, offsetBy cents: Double) -> Double {
    note.frequency * pow(2, cents / 1200)
}

struct TuningTests {

    @Test("Standard tuning is E2 A2 D3 G3 B3 E4, low to high")
    func standardStrings() {
        let names = Tuning.standard.strings.map { "\($0.name)\($0.octave)" }

        #expect(names == ["E2", "A2", "D3", "G3", "B3", "E4"])
    }

    @Test("Each string in tune matches itself with 0 cents",
          arguments: Tuning.standard.strings)
    func inTune(_ string: Note) throws {
        let match = try #require(Tuning.standard.nearestString(to: string.frequency))

        #expect(match.note == string)
        #expect(abs(match.cents) < 0.001)
    }

    /// The reason this mode exists: chromatically, 80 cents flat of A2 is
    /// closer to G#2, but while tuning the A string you want to see "A, −80".
    @Test("A very flat A string still reads as the A string")
    func veryFlatA() throws {
        let played = frequency(a2, offsetBy: -80)

        let match = try #require(Tuning.standard.nearestString(to: played))

        #expect(match.note == a2)
        #expect(abs(match.cents - (-80)) < 0.001)
        #expect(Note.nearest(to: played)?.note == Note(midiNumber: 44))   // chromatic says G#2
    }

    @Test("A very sharp low E still reads as the low E string")
    func verySharpLowE() throws {
        let played = frequency(e2, offsetBy: 150)

        let match = try #require(Tuning.standard.nearestString(to: played))

        #expect(match.note == e2)
        #expect(abs(match.cents - 150) < 0.001)
    }

    /// E2 to A2 is 500 cents, so the switch-over point is 250 cents above E2.
    @Test("Between two strings, the closer one wins", arguments: [
        (240.0, 40), (260.0, 45),
    ] as [(Double, Int)])
    func betweenStrings(_ centsAboveE2: Double, _ expectedMidi: Int) throws {
        let match = try #require(Tuning.standard.nearestString(to: frequency(e2, offsetBy: centsAboveE2)))

        #expect(match.note.midiNumber == expectedMidi)
    }

    @Test("Low E and high E are told apart by octave")
    func octaves() throws {
        #expect(Tuning.standard.nearestString(to: e2.frequency)?.note == e2)
        #expect(Tuning.standard.nearestString(to: e4.frequency)?.note == e4)
    }

    @Test("Just above the highest string, it matches the highest string")
    func aboveHighestString() throws {
        let match = try #require(Tuning.standard.nearestString(to: frequency(e4, offsetBy: 250)))

        #expect(match.note == e4)
        #expect(abs(match.cents - 250) < 0.001)
    }

    /// A crying baby around A4 (440 Hz) is 500 cents above the high E:
    /// not a string, so no match rather than "E4, +500".
    @Test("Far outside the strings, nothing matches", arguments: [400.0, 500.0, 1200.0])
    func farAboveHighestString(_ cents: Double) {
        #expect(Tuning.standard.nearestString(to: frequency(e4, offsetBy: cents)) == nil)
    }

    @Test("Far below the lowest string, nothing matches")
    func farBelowLowestString() {
        #expect(Tuning.standard.nearestString(to: frequency(e2, offsetBy: -400)) == nil)
    }

    // MARK: Drop D

    @Test("Drop D is D2 A2 D3 G3 B3 E4, low to high")
    func dropDStrings() {
        let names = Tuning.dropD.strings.map { "\($0.name)\($0.octave)" }

        #expect(names == ["D2", "A2", "D3", "G3", "B3", "E4"])
    }

    @Test("Drop D only changes the lowest string")
    func dropDChangesOnlyLowString() {
        #expect(Tuning.dropD.strings.dropFirst() == Tuning.standard.strings.dropFirst())
        #expect(Tuning.standard.strings[0].midiNumber - Tuning.dropD.strings[0].midiNumber == 2)   // a whole step
    }

    /// The usual situation: retuning from standard. The low string still sits
    /// at E2, 200 cents above its new D2 target, and should read as "D, +200".
    @Test("In Drop D, a low string still at E reads as the D string, 200 cents sharp")
    func lowStringStillAtE() throws {
        let match = try #require(Tuning.dropD.nearestString(to: e2.frequency))

        #expect(match.note == Note(midiNumber: 38))          // D2
        #expect(abs(match.cents - 200) < 0.001)
    }

    @Test("In Drop D, a low D matches the low string, not the D an octave up")
    func lowDNotHighD() throws {
        let lowD = Note(midiNumber: 38)

        let match = try #require(Tuning.dropD.nearestString(to: lowD.frequency))

        #expect(match.note == lowD)
        #expect(match.note != d3)
    }

    @Test("All built-in tunings are listed, standard first")
    func allTunings() {
        #expect(Tuning.all.map(\.name) == [
            "Standard", "Drop D", "Half Step Down", "Whole Step Down",
            "DADGAD", "Open D", "Open G", "Open E",
        ])
    }

    /// The name is what's saved, so two tunings with one name would be a bug.
    @Test("Built-in tuning names are unique")
    func uniqueNames() {
        #expect(Set(Tuning.all.map(\.name)).count == Tuning.all.count)
    }

    @Test("Every built-in tuning has six strings, low to high",
          arguments: Tuning.all)
    func sixStringsAscending(_ tuning: Tuning) {
        let midi = tuning.strings.map(\.midiNumber)
        #expect(midi.count == 6)
        #expect(midi == midi.sorted())
    }

    @Test("Each tuning has the expected strings", arguments: [
        (Tuning.halfStepDown, "Eb2 Ab2 Db3 Gb3 Bb3 Eb4"),   // flats, as guitarists say it
        (Tuning.wholeStepDown, "D2 G2 C3 F3 A3 D4"),
        (Tuning.dadgad, "D2 A2 D3 G3 A3 D4"),
        (Tuning.openD, "D2 A2 D3 F#3 A3 D4"),
        (Tuning.openG, "D2 G2 D3 G3 B3 D4"),
        (Tuning.openE, "E2 B2 E3 G#3 B3 E4"),
    ] as [(Tuning, String)])
    func tuningStrings(_ tuning: Tuning, _ expected: String) {
        let names = tuning.strings.map { "\(tuning.name(of: $0))\($0.octave)" }.joined(separator: " ")
        #expect(names == expected)
    }

    /// Open D's F# and Open E's G# are sharps, as in the keys of D and E.
    @Test("Only half step down is spelled with flats")
    func flatTunings() {
        #expect(Tuning.all.filter { $0.accidentals == .flats }.map(\.name) == ["Half Step Down"])
    }

    @Test("A saved name finds its tuning; an unknown one finds nothing")
    func named() {
        #expect(Tuning.named("Open G") == .openG)
        #expect(Tuning.named("Nashville") == nil)
    }

    @Test("No match for silence or invalid input",
          arguments: [0, -110, .nan, .infinity] as [Double])
    func invalidInput(_ hz: Double) {
        #expect(Tuning.standard.nearestString(to: hz) == nil)
    }
}

struct TwelveStringTuningTests {

    private func spelled(_ tuning: Tuning) -> String {
        tuning.strings.map { "\(tuning.name(of: $0))\($0.octave)" }.joined(separator: " ")
    }

    @Test("12-string standard: the four low pairs in octaves, B and E in unison")
    func standard() {
        #expect(spelled(Tuning.standard.twelveString)
                == "E2 E3 A2 A3 D3 D4 G3 G4 B3 B3 E4 E4")
    }

    @Test("Every tuning's 12-string version pairs its strings the same way",
          arguments: Tuning.all)
    func everyTuning(_ six: Tuning) {
        let twelve = six.twelveString

        #expect(twelve.name == six.name)
        #expect(twelve.accidentals == six.accidentals)
        #expect(twelve.isTwelveString)
        #expect(twelve.strings.count == 12)
        #expect(twelve.courses.count == 6)
        for (course, range) in twelve.courses.enumerated() {
            let main = six.strings[course]
            let pair = twelve.strings[range]
            let gap = course < 4 ? 12 : 0          // an octave up, or unison
            #expect(pair.map(\.midiNumber) == [main.midiNumber, main.midiNumber + gap])
        }
    }

    @Test("Half step down keeps its flats on 12 strings")
    func halfStepDown() {
        #expect(spelled(Tuning.halfStepDown.twelveString)
                == "Eb2 Eb3 Ab2 Ab3 Db3 Db4 Gb3 Gb4 Bb3 Bb3 Eb4 Eb4")
    }

    @Test("A six-string has one string per course; a 12-string, pairs")
    func courses() {
        #expect(Tuning.standard.courses == [0..<1, 1..<2, 2..<3, 3..<4, 4..<5, 5..<6])
        #expect(Tuning.standard.twelveString.courses
                == [0..<2, 2..<4, 4..<6, 6..<8, 8..<10, 10..<12])
        #expect(!Tuning.standard.isTwelveString)
    }

    @Test("A 12-string's 12-string version is itself")
    func idempotent() {
        let twelve = Tuning.dadgad.twelveString
        #expect(twelve.twelveString == twelve)
    }

    @Test("A 12-string tuning isn't equal to its six-string version")
    func distinct() {
        #expect(Tuning.standard.twelveString != Tuning.standard)
    }

    @Test("A saved name finds the 12-string version when asked")
    func named() {
        #expect(Tuning.named("Open G", twelveString: true) == Tuning.openG.twelveString)
        #expect(Tuning.named("Open G", twelveString: false) == .openG)
        #expect(Tuning.named("Nashville", twelveString: true) == nil)
    }

    @Test("Each string of a 12-string is matched, the high octave strings included",
          arguments: Tuning.standard.twelveString.strings)
    func matchesEveryString(_ string: Note) throws {
        let match = try #require(Tuning.standard.twelveString.nearestString(to: string.frequency))
        #expect(match.note == string)
        #expect(abs(match.cents) < 0.001)
    }

    @Test("The low E and its octave string are told apart")
    func octavePair() throws {
        let twelve = Tuning.standard.twelveString
        let low = try #require(twelve.nearestString(to: frequency(e2, offsetBy: -20)))
        let high = try #require(twelve.nearestString(to: frequency(Note(midiNumber: 52), offsetBy: 20)))
        #expect(low.note == e2)
        #expect(high.note == Note(midiNumber: 52))
    }
}
