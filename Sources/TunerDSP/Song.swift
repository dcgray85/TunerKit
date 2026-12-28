//
//  Song.swift
//  TunerKit
//

/// A well-known song and the tuning its studio recording uses, so a player
/// can pick the song instead of having to know the tuning.
nonisolated public struct Song: Hashable, Identifiable, Sendable {
    public let title: String
    public let artist: String

    /// How the open strings are tuned, before any capo goes on. Always the
    /// six-string tuning, even when the recording has a 12-string: which
    /// guitar to tune for is the player's choice (see `Tuning.twelveString`).
    public let tuning: Tuning

    /// The fret the capo goes on after tuning; 0 when there's none, or when
    /// it isn't known.
    public let capo: Int

    /// The recording features a 12-string guitar.
    public let isTwelveString: Bool

    /// Anything else worth knowing before playing along, as a short phrase:
    /// "Recorded slightly sharp".
    public let note: String?

    public init(title: String, artist: String, tuning: Tuning, capo: Int = 0,
                isTwelveString: Bool = false, note: String? = nil) {
        self.title = title
        self.artist = artist
        self.tuning = tuning
        self.capo = capo
        self.isTwelveString = isTwelveString
        self.note = note
    }

    /// Title and artist: different songs can share a title.
    public var id: String { "\(title)|\(artist)" }

    /// The built-in songs, grouped by tuning in `Tuning.all`'s order.
    ///
    /// Only add a song with a source for its tuning, checked by playing
    /// along with the recording: song lists online often disagree.
    public static let all: [Song] = [
        // Standard
        Song(title: "Wish You Were Here", artist: "Pink Floyd", tuning: .standard, isTwelveString: true),
        Song(title: "Hotel California", artist: "Eagles", tuning: .standard, capo: 7, isTwelveString: true),
        Song(title: "Wonderwall", artist: "Oasis", tuning: .standard, capo: 2),
        Song(title: "Nothing Else Matters", artist: "Metallica", tuning: .standard,
             note: "Half step down live"),

        // Drop D
        Song(title: "Harvest Moon", artist: "Neil Young", tuning: .dropD),
        Song(title: "Never Going Back Again", artist: "Fleetwood Mac", tuning: .dropD, capo: 4),
        Song(title: "Killing in the Name", artist: "Rage Against the Machine", tuning: .dropD),
        Song(title: "Spoonman", artist: "Soundgarden", tuning: .dropD),
        Song(title: "Outshined", artist: "Soundgarden", tuning: .dropD),
        Song(title: "Black Hole Sun", artist: "Soundgarden", tuning: .dropD,
             note: "Recorded slightly sharp"),
        Song(title: "Monkey Wrench", artist: "Foo Fighters", tuning: .dropD),
        Song(title: "Everlong", artist: "Foo Fighters", tuning: .dropD),
        Song(title: "Dear Prudence", artist: "The Beatles", tuning: .dropD),

        // Half Step Down
        Song(title: "Little Wing", artist: "Jimi Hendrix", tuning: .halfStepDown),
        Song(title: "Pride and Joy", artist: "Stevie Ray Vaughan", tuning: .halfStepDown),
        Song(title: "Sweet Child O' Mine", artist: "Guns N' Roses", tuning: .halfStepDown),
        Song(title: "Welcome to the Jungle", artist: "Guns N' Roses", tuning: .halfStepDown),
        Song(title: "Paradise City", artist: "Guns N' Roses", tuning: .halfStepDown),
        Song(title: "The Boys Are Back in Town", artist: "Thin Lizzy", tuning: .halfStepDown),

        // Whole Step Down
        Song(title: "Yesterday", artist: "The Beatles", tuning: .wholeStepDown),
        Song(title: "Lithium", artist: "Nirvana", tuning: .wholeStepDown),
        Song(title: "Come as You Are", artist: "Nirvana", tuning: .wholeStepDown),
        Song(title: "Dogs", artist: "Pink Floyd", tuning: .wholeStepDown),

        // DADGAD
        Song(title: "Kashmir", artist: "Led Zeppelin", tuning: .dadgad),
        Song(title: "Black Mountain Side", artist: "Led Zeppelin", tuning: .dadgad),
        Song(title: "White Summer", artist: "The Yardbirds", tuning: .dadgad),

        // Open D
        Song(title: "Both Sides, Now", artist: "Joni Mitchell", tuning: .openD, capo: 4),
        Song(title: "The Cave", artist: "Mumford & Sons", tuning: .openD, capo: 2),
        Song(title: "Even Flow", artist: "Pearl Jam", tuning: .openD,
             note: "Rhythm guitar; recorded slightly sharp"),
        // Keith Richards has said both Open D with a capo and Open E. Capo 2
        // makes them the same notes; no reliable source names the fret.
        Song(title: "Jumpin' Jack Flash", artist: "The Rolling Stones", tuning: .openD, capo: 2,
             note: "Open G live"),

        // Open G
        Song(title: "Start Me Up", artist: "The Rolling Stones", tuning: .openG,
             note: "Five strings, no low D"),
        Song(title: "Brown Sugar", artist: "The Rolling Stones", tuning: .openG,
             note: "Five strings, no low D"),
        Song(title: "Honky Tonk Women", artist: "The Rolling Stones", tuning: .openG,
             note: "Five strings, no low D"),
        Song(title: "Little Green", artist: "Joni Mitchell", tuning: .openG, capo: 4),
        Song(title: "Romeo and Juliet", artist: "Dire Straits", tuning: .openG, capo: 3),
        Song(title: "Dancing Days", artist: "Led Zeppelin", tuning: .openG),

        // Open E
        Song(title: "Gimme Shelter", artist: "The Rolling Stones", tuning: .openE,
             note: "Rhythm guitar"),
        Song(title: "She Talks to Angels", artist: "The Black Crowes", tuning: .openE),
        Song(title: "Statesboro Blues", artist: "The Allman Brothers Band", tuning: .openE,
             note: "Slide guitar"),
        Song(title: "Little Martha", artist: "The Allman Brothers Band", tuning: .openE),
        Song(title: "Midnight in Harlem", artist: "Tedeschi Trucks Band", tuning: .openE,
             note: "Slide guitar"),
    ]
}
