//
//  SongTests.swift
//  TunerKit
//
//  The built-in song list: hand-typed, so check it for slips.
//

import Foundation
import Testing
@testable import TunerDSP

struct SongTests {

    @Test("No song is listed twice, whatever its capitals")
    func uniqueSongs() {
        let ids = Song.all.map { $0.id.lowercased() }

        #expect(!ids.isEmpty)
        #expect(Set(ids).count == ids.count)
    }

    /// The apps look tunings up by name, so a song must use a built-in one:
    /// never a 12-string version, which shares its six-string's name.
    @Test("Every song uses a built-in six-string tuning", arguments: Song.all)
    func builtInTuning(_ song: Song) {
        #expect(Tuning.named(song.tuning.name) == song.tuning)
        #expect(!song.tuning.isTwelveString)
    }

    @Test("Every tuning has a song", arguments: Tuning.all)
    func tuningHasSong(_ tuning: Tuning) {
        #expect(Song.all.contains { $0.tuning == tuning })
    }

    @Test("Songs are grouped by tuning, in the picker's order")
    func groupedByTuning() throws {
        let positions = try Song.all.map { song in
            try #require(Tuning.all.firstIndex(of: song.tuning))
        }

        #expect(positions == positions.sorted())
    }

    @Test("Capos are on a playable fret, or 0 for none", arguments: Song.all)
    func capo(_ song: Song) {
        #expect((0...12).contains(song.capo))
    }

    /// Straight apostrophes only, so the apps' search has one kind to handle.
    @Test("Text isn't empty, padded, or typed with curly quotes", arguments: Song.all)
    func cleanText(_ song: Song) {
        for text in [song.title, song.artist, song.note].compactMap(\.self) {
            #expect(!text.isEmpty)
            #expect(text == text.trimmingCharacters(in: .whitespacesAndNewlines))
            #expect(!text.contains { "‘’“”".contains($0) })
        }
    }

    @Test("A capo, a 12-string and a note are kept with the song")
    func details() throws {
        let hotel = try #require(Song.all.first { $0.title == "Hotel California" })
        #expect(hotel.artist == "Eagles")
        #expect(hotel.tuning == .standard)
        #expect(hotel.capo == 7)
        #expect(hotel.isTwelveString)
        #expect(hotel.note == nil)

        let sun = try #require(Song.all.first { $0.title == "Black Hole Sun" })
        #expect(sun.tuning == .dropD)
        #expect(sun.capo == 0)
        #expect(!sun.isTwelveString)
        #expect(sun.note == "Recorded slightly sharp")
    }
}
