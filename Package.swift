// swift-tools-version: 6.2
//
// TunerKit: a guitar tuner's pitch detection and logic, shared by the iOS
// Tuner app, other Apple apps, and (built with the Swift SDK for Android)
// the Android app.

import PackageDescription

/// The same approachable-concurrency settings the Tuner app uses.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "TunerKit",
    platforms: [
        .iOS("27.0"),
        .macOS("27.0"),
    ],
    products: [
        /// Notes, tunings, pitch detection and the audio-to-readings pipeline.
        .library(name: "TunerDSP", targets: ["TunerDSP"]),
        /// The tuner's logic: readings in, what to show out.
        .library(name: "TunerEngine", targets: ["TunerEngine"]),
        /// The device microphone and its permission (Apple platforms).
        .library(name: "TunerMicrophone", targets: ["TunerMicrophone"]),
    ],
    targets: [
        .target(name: "TunerDSP", swiftSettings: swiftSettings),
        .target(name: "TunerEngine", dependencies: ["TunerDSP"], swiftSettings: swiftSettings),
        .target(name: "TunerMicrophone", dependencies: ["TunerDSP"], swiftSettings: swiftSettings),
        .testTarget(name: "TunerDSPTests", dependencies: ["TunerDSP"], swiftSettings: swiftSettings),
        .testTarget(name: "TunerEngineTests", dependencies: ["TunerEngine", "TunerDSP"], swiftSettings: swiftSettings),
        .testTarget(name: "TunerMicrophoneTests", dependencies: ["TunerMicrophone"], swiftSettings: swiftSettings),
    ]
)
