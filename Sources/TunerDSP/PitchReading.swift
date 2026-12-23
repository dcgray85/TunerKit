//
//  PitchReading.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/6/26.
//


/// One pitch measurement: what was heard, the nearest note, and how far off.
nonisolated
public struct PitchReading: Sendable, Equatable {
    public let frequency: Double   // Hz, as measured
    public let note: Note          // nearest note
    public let cents: Double       // + sharp, - flat

    /// How loud the pitch is (RMS of it and its overtones); 0 when unknown.
    /// A sudden rise means a fresh pluck.
    public let level: Float

    public init(frequency: Double, note: Note, cents: Double, level: Float = 0) {
        self.frequency = frequency
        self.note = note
        self.cents = cents
        self.level = level
    }
}
