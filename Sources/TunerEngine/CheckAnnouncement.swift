//
//  CheckAnnouncement.swift
//  TunerKit
//
//  What to say aloud when a string earns its check, for players using a
//  screen reader. Here so the iOS and Android apps say the same thing.
//

import TunerDSP

extension Tuning {

    /// "E on the sixth string is now in tune", for the string at `index` in
    /// `strings`. Guitarists count from the thinnest string, so the lowest
    /// is the sixth.
    ///
    /// A 12-string counts pairs, and says which string of the pair. Two
    /// strings in unison can't be told apart by ear, so for those it says
    /// how many of the pair are done, which is what `tuned` is for.
    ///
    /// Always starts with the note's letter, so an app can have it read as a
    /// letter ("A" is otherwise read as a word).
    ///
    /// - Parameter tuned: Positions with a check, this one's included.
    /// - Returns: nil for a position the tuning doesn't have.
    nonisolated func checkAnnouncement(at index: Int, tuned: Set<Int>) -> String? {
        guard strings.indices.contains(index),
              let course = courses.firstIndex(where: { $0.contains(index) }) else { return nil }
        let name = Self.spoken(name(of: strings[index]))
        let place = Self.ordinal(courses.count - course)
        let pair = courses[course]

        guard pair.count > 1 else { return "\(name) on the \(place) string is now in tune" }
        if Set(pair.map { strings[$0] }).count == 1 {
            return pair.allSatisfy(tuned.contains)
                ? "\(name) on the \(place) pair is now in tune, both strings"
                : "\(name) on the \(place) pair is now in tune, one string of two"
        }
        // Each pair lists its thicker string first.
        let which = index == pair.lowerBound ? "thicker" : "thinner"
        return "\(name) on the \(place) pair, the \(which) string, is now in tune"
    }

    /// "Eb" as "E flat", "F#" as "F sharp".
    private static func spoken(_ name: String) -> String {
        switch name.dropFirst() {
        case "b": "\(name.prefix(1)) flat"
        case "#": "\(name.prefix(1)) sharp"
        default: name
        }
    }

    private static func ordinal(_ number: Int) -> String {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]
        return words.indices.contains(number - 1) ? words[number - 1] : "number \(number)"
    }
}
