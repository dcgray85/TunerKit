//
//  AndroidTuner.swift
//  TunerAndroid
//
//  The whole tuner behind one class, for Kotlin: audio in, what to show out.
//  jextract turns its public API into a Java class (com.dcgray.tunerkit),
//  so that API sticks to types JNI carries well: numbers, Bool, String,
//  float[] and String[]. Everything else stays internal.
//
//  Not thread-safe: call it from one thread (the app's audio thread).
//

import TunerDSP
import TunerEngine

public final class AndroidTuner {

    private var tracker: PitchTracker
    private var session: TunerSession

    /// Starts listening in `tuningName` (see `tuningNames()`), on a
    /// 12-string guitar if `twelveString`; an unknown name means chromatic,
    /// matching readings to the nearest note.
    public init(sampleRate: Int32, tuningName: String, twelveString: Bool) {
        let tuning = Tuning.named(tuningName, twelveString: twelveString)
        tracker = PitchTracker(sampleRate: Double(sampleRate), tuning: tuning)
        session = TunerSession(tuning: tuning)
        session.begin()
    }

    // MARK: Input

    /// Feeds one chunk of mono audio, -1...1, at the sample rate given to
    /// `init`. Any length works; 0.1 s chunks match iOS.
    public func process(samples: [Float]) {
        for reading in tracker.process(samples) {
            session.handle(reading)
        }
    }

    /// Switches tuning, or between six and 12 strings; clears the checks,
    /// as on iOS.
    public func setTuning(name: String, twelveString: Bool) {
        let tuning = Tuning.named(name, twelveString: twelveString)
        tracker.setTuning(tuning)
        session.tuning = tuning
    }

    /// Clears the note and the checks, keeping the tuning: for when the
    /// app comes back from the background.
    public func startOver() {
        session.startOver()
    }

    /// While true, `process` changes nothing. Set it while the app itself
    /// makes a sound the microphone would hear.
    public func setPaused(_ paused: Bool) {
        session.isPaused = paused
    }

    // MARK: What to show

    /// The tuning in use ("" in chromatic mode).
    public var tuningName: String { session.tuning?.name ?? "" }

    /// Strings in each course: 1 on a six-string, 2 on a 12-string (0 in
    /// chromatic mode). `stringNames` lists each course's strings together.
    public var stringsPerCourse: Int32 { Int32(session.tuning?.stringsPerCourse ?? 0) }

    /// 0 listening (nothing heard yet), 1 hearing a note, 2 faded (the
    /// last note, its string now silent).
    public var stateKind: Int32 {
        switch session.state {
        case .hearing: 1
        case .faded: 2
        case .idle, .listening, .failed: 0
        }
    }

    /// The note heard, with the tuning's sharps or flats ("" when none).
    public var noteName: String {
        guard let note = heardNote else { return "" }
        return session.tuning?.name(of: note) ?? note.name
    }

    /// The heard note's octave (E2 is 2); 0 when none.
    public var octave: Int32 { heardNote.map { Int32($0.octave) } ?? 0 }

    /// Smoothed cents off the note: + sharp, - flat; 0 when none.
    public var cents: Double {
        switch session.state {
        case .hearing(_, let cents), .faded(_, let cents): cents
        default: 0
        }
    }

    /// The note shown is within the in-tune band (±2 cents).
    public var isInTune: Bool { session.isInTune }

    /// One bit per string, as in `stringNames` (bit 0 first): set for the
    /// string being heard. Strings tuned to the same note (a 12-string's
    /// unison pairs) can't be told apart, so all of theirs are set. 0 when
    /// nothing is heard.
    public var heardMask: Int32 {
        guard let note = heardNote, let strings = session.tuning?.strings else { return 0 }
        return strings.indices.reduce(0) { strings[$1] == note ? $0 | (1 << Int32($1)) : $0 }
    }

    /// One bit per string, as in `stringNames` (bit 0 first): set once that
    /// string has been held in tune.
    public var tunedMask: Int32 {
        session.tunedStrings.reduce(0) { $0 | (1 << Int32($1)) }
    }

    /// Every string of the tuning has its check.
    public var allInTune: Bool { session.allInTune }

    /// Goes up by one each time all strings come into tune: celebrate when
    /// it changes.
    public var celebrations: Int32 { Int32(session.celebrations) }

    /// Goes up by one each time a string earns its check: chime when it changes.
    public var checksEarned: Int32 { Int32(session.checksEarned) }

    /// What a screen reader should say about the last check earned, e.g.
    /// "E on the sixth string is now in tune." ("" when none). Starts with
    /// the note's letter.
    public var checkAnnouncement: String { session.checkAnnouncement ?? "" }

    /// The current tuning's strings, low to high, named as guitarists name
    /// them in that tuning (e.g. "Eb" in Half Step Down). On a 12-string,
    /// each pair together, its thicker string first. Empty in chromatic mode.
    public var stringNames: [String] {
        session.tuning.map { tuning in tuning.strings.map { tuning.name(of: $0) } } ?? []
    }

    // MARK: Tunings

    /// The tunings the picker offers, in order; each name is also its id.
    public static func tuningNames() -> [String] {
        Tuning.all.map(\.name)
    }

    /// `tuningName`'s strings, low to high, as `stringNames` lists them;
    /// empty for an unknown name.
    public static func stringNames(tuningName: String, twelveString: Bool) -> [String] {
        guard let tuning = Tuning.named(tuningName, twelveString: twelveString) else { return [] }
        return tuning.strings.map { tuning.name(of: $0) }
    }

    // MARK: Songs

    // One value at a time, by position in `Song.all`: JNI passes only simple
    // types. A position outside the list gives "", 0 or false.

    /// How many songs there are: positions run from 0 to one less.
    public static func songCount() -> Int32 { Int32(Song.all.count) }

    public static func songTitle(index: Int32) -> String { song(index)?.title ?? "" }

    public static func songArtist(index: Int32) -> String { song(index)?.artist ?? "" }

    /// The tuning to use, one of `tuningNames()`.
    public static func songTuningName(index: Int32) -> String { song(index)?.tuning.name ?? "" }

    /// The capo's fret, 0 when there's none or it isn't known.
    public static func songCapo(index: Int32) -> Int32 { Int32(song(index)?.capo ?? 0) }

    /// The recording features a 12-string guitar.
    public static func songIsTwelveString(index: Int32) -> Bool { song(index)?.isTwelveString ?? false }

    /// Anything else worth knowing before playing along ("" when nothing).
    public static func songNote(index: Int32) -> String { song(index)?.note ?? "" }

    // MARK: Private

    private static func song(_ index: Int32) -> Song? {
        Song.all.indices.contains(Int(index)) ? Song.all[Int(index)] : nil
    }

    private var heardNote: Note? {
        switch session.state {
        case .hearing(let note, _), .faded(let note, _): note
        default: nil
        }
    }
}
