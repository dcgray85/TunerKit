// swift-tools-version: 6.2
//
// The Kotlin bridge for the Android app: `AndroidTuner`, plus the Java
// wrapper that swift-java's jextract generates for it (JNI mode).
//
// A package of its own, so that iOS apps using TunerKit never fetch or
// build swift-java: SwiftPM resolves every dependency a package declares.

import PackageDescription

let package = Package(
    name: "TunerAndroidBridge",
    platforms: [.macOS("27.0")],   // macOS only so the bridge can be tested on the Mac
    products: [
        .library(name: "TunerAndroid", type: .dynamic, targets: ["TunerAndroid"]),
    ],
    dependencies: [
        .package(path: ".."),
        .package(url: "https://github.com/swiftlang/swift-java", exact: "0.7.0"),
    ],
    targets: [
        .target(
            name: "TunerAndroid",
            dependencies: [
                .product(name: "TunerDSP", package: "TunerKit"),
                .product(name: "TunerEngine", package: "TunerKit"),
                .product(name: "SwiftJava", package: "swift-java"),
            ],
            exclude: ["swift-java.config"],
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ],
            plugins: [
                .plugin(name: "JExtractSwiftPlugin", package: "swift-java"),
            ]
        ),
        .testTarget(
            name: "TunerAndroidTests",
            dependencies: ["TunerAndroid", .product(name: "TunerDSP", package: "TunerKit")]
        ),
    ]
)
