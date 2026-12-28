//
//  TunerSession.swift
//  TunerKit
//
//  The tuner's logic, free of any UI framework or audio: readings in, what
//  to show out. Shared by the iOS view model and, later, the Android app.
//

import TunerDSP

/// What the tuner shows, from one reading to the next: the note and its
/// smoothed cents, fading after silence, and a check on each string that has
/// been held in tune, with a celebration when they all have.
///
/// A value type with no clock: feed it readings with `handle(_:)`, about ten
/// a second, and read its properties.
nonisolated public struct TunerSession: Sendable {

    public enum State: Equatable, Sendable {
        case idle               // not started yet
        case listening          // running, nothing heard
        case hearing(note: Note, cents: Double)  // showing a note
        case faded(note: Note, cents: Double)    // last note heard; string is now silent
        case failed(String)     // couldn't start audio
    }

    public private(set) var state: State = .idle

    /// True when the displayed note is within `inTuneCents` of perfect.
    public var isInTune: Bool {
        switch state {
        case .hearing(_, let cents), .faded(_, let cents):
            abs(cents) <= inTuneCents
        default:
            false
        }
    }

    /// Strings to match readings to; nil is chromatic mode (nearest note).
    /// What's shown belonged to the old tuning, so changing it starts over.
    public var tuning: Tuning? {
        didSet {
            guard tuning != oldValue else { return }
            startOver()             // checks and note were for the old tuning's strings
        }
    }

    /// Positions in `tuning.strings` that have been held in tune: each one
    /// gets a check mark. Cleared when the tuning changes; never saved,
    /// since strings drift between sessions.
    ///
    /// Strings tuned to the same note (a 12-string's unison pairs, or the
    /// three D4s of 12-string DADGAD) can't be told apart by ear, so each
    /// pluck held in tune checks one more of them, lowest position first.
    public private(set) var tunedStrings: Set<Int> = []

    /// Every string of the tuning has its check. Off in chromatic mode.
    public var allInTune: Bool {
        guard let tuning, !tuning.strings.isEmpty else { return false }
        return tunedStrings.count == tuning.strings.count
    }

    /// Goes up by one each time `allInTune` becomes true: the UI's cue to
    /// celebrate, once per achievement.
    public private(set) var celebrations = 0

    /// Goes up by one each time a string earns its check: the app's cue to
    /// chime, and to say `checkAnnouncement` for a screen reader.
    public private(set) var checksEarned = 0

    /// What to say about the last check earned, e.g. "E on the sixth string
    /// is now in tune", then "All strings are in tune" if it was the last
    /// one. Nil before any, or once a new tuning or a fresh start clears them.
    public private(set) var checkAnnouncement: String?

    /// Ignores readings, keeping everything as it is. Set it while the app
    /// itself makes a sound the microphone would hear: a voice falls in the
    /// guitar's range, and could move the needle or take a check away.
    public var isPaused = false

    private var isFailed: Bool {
        if case .failed = state { true } else { false }
    }

    private let smoothing: Double
    private let silenceWindows: Int
    private let inTuneCents: Double
    private let outOfTuneCents: Double
    private let holdReadings: Int
    private let pluckRise: Float

    /// How many quiet windows in a row we've seen.
    private var quietCount = 0

    /// The current pluck: its note, and how many readings in a row it has
    /// been in tune, or clearly out of tune.
    private var runNote: Note?
    private var inTuneRun = 0
    private var outOfTuneRun = 0

    /// The string whose check this pluck earned or lost, once it has. A
    /// pluck counts for one string only, even when several share its note.
    private var runString: Int?

    /// The quietest the pluck has been: a reading `pluckRise` times louder
    /// is a fresh pluck.
    private var runQuietest = Float.infinity

    /// - Parameters:
    ///   - tuning: Strings to match readings to (guitar mode).
    ///     Pass nil for chromatic mode (nearest note).
    ///   - smoothing: How far each reading moves the shown cents toward
    ///     itself, for the same note: 0.3 is 30% of the way.
    ///   - silenceWindows: Quiet readings in a row before the display fades.
    ///     At ~10 readings a second, 20 is ~2 s: long enough to keep turning
    ///     the peg after the string goes quiet, without dimming mid-tune.
    ///   - inTuneCents: Within this, a note is in tune.
    ///   - outOfTuneCents: How far out a string must be to lose its check.
    ///     Wider than `inTuneCents`, so a string sitting at the edge doesn't
    ///     flicker, and a fresh pluck's few cents of sharpness don't count.
    ///   - holdReadings: Readings in a row needed to earn or lose a check.
    ///     5 is ~0.5 s: a needle sweeping through zero doesn't count.
    ///   - pluckRise: How many times louder than the quietest so far a
    ///     reading must be to count as a fresh pluck, even with no silence
    ///     between: the next string of a unison pair, plucked while the
    ///     first still rings. 3 (about 10 dB) is far more than a ringing
    ///     string wavers by.
    public init(tuning: Tuning? = .standard,
         smoothing: Double = 0.3,
         silenceWindows: Int = 20,
         inTuneCents: Double = 2,
         outOfTuneCents: Double = 5,
         holdReadings: Int = 5,
         pluckRise: Float = 3
    ) {
        self.tuning = tuning
        self.smoothing = smoothing
        self.silenceWindows = silenceWindows
        self.inTuneCents = inTuneCents
        self.outOfTuneCents = outOfTuneCents
        self.holdReadings = holdReadings
        self.pluckRise = pluckRise
    }

    /// The audio has started: nothing heard yet.
    public mutating func begin() {
        state = .listening
    }

    /// The audio couldn't start.
    public mutating func fail(_ message: String) {
        state = .failed(message)
    }

    /// Updates the state for one reading, or nil for a quiet window. Does
    /// nothing while paused.
    public mutating func handle(_ reading: PitchReading?) {
        guard !isPaused else { return }
        // A reading analyzed just before a tuning change can still arrive
        // after it. Its string isn't in the new tuning, so don't show it.
        if let reading, let tuning, !tuning.strings.contains(reading.note) {
            return
        }
        guard let reading else {
            resetRun()              // a gap breaks a run; faded readings don't count
            quietCount += 1
            if quietCount >= silenceWindows,
                case .hearing(let note, let cents) = state {
                state = .faded(note: note, cents: cents)
            }
            return
        }
        quietCount = 0

        // Same note as on screen: blend toward the new value.
        // New note, or coming out of silence: show it as-is
        if case .hearing(let note, let cents) = state, note == reading.note {
            let smoothed = cents + smoothing * (reading.cents - cents)
            state = .hearing(note: note, cents: smoothed)
        } else {
            state = .hearing(note: reading.note, cents: reading.cents)
        }

        if case .hearing(let note, let cents) = state {
            track(note, cents: cents, level: reading.level)
        }
    }

    /// Clears every check and the note on screen, keeping the tuning. For a
    /// fresh start: a new tuning, or coming back to the app after a while,
    /// when the strings may have drifted. Doesn't celebrate.
    public mutating func startOver() {
        quietCount = 0
        tunedStrings = []
        checkAnnouncement = nil
        resetRun()
        if state != .idle, !isFailed { state = .listening }
    }

    /// Earns or loses a check for the heard note's string. Judged on the
    /// smoothed cents, the same value the needle shows.
    private mutating func track(_ note: Note, cents: Double, level: Float) {
        // Every string tuned to this note: the one plucked could be any of them.
        guard let strings = tuning?.strings else { return }
        let candidates = strings.indices.filter { strings[$0] == note }
        guard !candidates.isEmpty else { return }

        // A level of 0 is unknown, and never a fresh pluck.
        let isFreshPluck = level > 0 && level >= pluckRise * runQuietest
        if note != runNote || isFreshPluck {
            resetRun()
            runNote = note
        }
        if level > 0 { runQuietest = min(runQuietest, level) }

        if abs(cents) <= inTuneCents {
            inTuneRun += 1
            outOfTuneRun = 0
        } else if abs(cents) > outOfTuneCents {
            outOfTuneRun += 1
            inTuneRun = 0
        } else {
            // Close, but not in tune: neither earns nor loses the check.
            inTuneRun = 0
            outOfTuneRun = 0
        }

        let wasAllInTune = allInTune
        if inTuneRun >= holdReadings {
            // A pluck held in tune checks the first string of its note still
            // without a check; plucking the next one checks the next.
            runString = runString ?? candidates.first { !tunedStrings.contains($0) }
            if let runString, tunedStrings.insert(runString).inserted { earned(runString) }
        } else if outOfTuneRun >= holdReadings {
            // One of them is out of tune: take a check away, the last given.
            runString = runString ?? candidates.last { tunedStrings.contains($0) }
            if let runString { tunedStrings.remove(runString) }
        }
        if allInTune, !wasAllInTune {
            celebrations += 1
        }
    }

    /// Records a check just earned, for the app to chime and announce.
    private mutating func earned(_ index: Int) {
        checksEarned += 1
        checkAnnouncement = tuning?.checkAnnouncement(at: index, tuned: tunedStrings).map {
            allInTune ? "\($0). All strings are in tune." : "\($0)."
        }
    }

    private mutating func resetRun() {
        runNote = nil
        runString = nil
        inTuneRun = 0
        outOfTuneRun = 0
        runQuietest = .infinity
    }
}
