//
//  PitchReading.swift
//  TunerKit
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation

/// One pitch measurement: what was heard, the nearest note, and how far off.
nonisolated
public struct PitchReading: Sendable, Equatable {
    public let frequency: Double   // Hz, as measured
    public let note: Note          // nearest note
    public let cents: Double       // + sharp, - flat

    public init(frequency: Double, note: Note, cents: Double) {
        self.frequency = frequency
        self.note = note
        self.cents = cents
    }
}
