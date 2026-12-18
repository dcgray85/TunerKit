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

    /// Starts listening in `tuningName` (see `tuningNames()`); an unknown
    /// name means chromatic, matching readings to the nearest note.
    public init(sampleRate: Int32, tuningName: String) {
        let tuning = Tuning.named(tuningName)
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

    /// Switches tuning; clears the checks, as on iOS.
    public func setTuning(name: String) {
        let tuning = Tuning.named(name)
        tracker.setTuning(tuning)
        session.tuning = tuning
    }

    /// Clears the note and the checks, keeping the tuning: for when the
    /// app comes back from the background.
    public func startOver() {
        session.startOver()
    }

    // MARK: What to show

    /// The tuning in use ("" in chromatic mode).
    public var tuningName: String { session.tuning?.name ?? "" }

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

    /// The position in `stringNames` of the string being heard, or -1.
    public var heardString: Int32 {
        guard let note = heardNote,
              let index = session.tuning?.strings.firstIndex(of: note) else { return -1 }
        return Int32(index)
    }

    /// One bit per string, low string first (bit 0): set once that string
    /// has been held in tune.
    public var tunedMask: Int32 {
        session.tunedStrings.reduce(0) { $0 | (1 << Int32($1)) }
    }

    /// Every string of the tuning has its check.
    public var allInTune: Bool { session.allInTune }

    /// Goes up by one each time all strings come into tune: celebrate when
    /// it changes.
    public var celebrations: Int32 { Int32(session.celebrations) }

    /// The current tuning's strings, low to high, named as guitarists name
    /// them in that tuning (e.g. "Eb" in Half Step Down). Empty in chromatic mode.
    public var stringNames: [String] {
        session.tuning.map { tuning in tuning.strings.map { tuning.name(of: $0) } } ?? []
    }

    // MARK: Tunings

    /// The tunings the picker offers, in order; each name is also its id.
    public static func tuningNames() -> [String] {
        Tuning.all.map(\.name)
    }

    /// `tuningName`'s strings, low to high; empty for an unknown name.
    public static func stringNames(tuningName: String) -> [String] {
        guard let tuning = Tuning.named(tuningName) else { return [] }
        return tuning.strings.map { tuning.name(of: $0) }
    }

    // MARK: Private

    private var heardNote: Note? {
        switch session.state {
        case .hearing(let note, _), .faded(let note, _): note
        default: nil
        }
    }
}
