// swift-tools-version: 6.2
// The line above is required: it tells Swift Package Manager which manifest
// format this file uses. 6.2 is the Swift version that ships with Xcode 26.

import PackageDescription

/// ParchiCore holds everything that isn't UI or platform-specific: the data
/// types, the OpenAI client and prompts, and the rules for dates, questions,
/// the digest and search. The Mac app (and later the iPhone app) link it.
let package = Package(
    name: "ParchiCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "ParchiCore", targets: ["ParchiCore"]),
    ],
    targets: [
        .target(name: "ParchiCore"),
        // A small command-line tool for trying the prompts against the real
        // OpenAI API without building the app. Run it with:
        //   swift run ParchiDev --help
        .executableTarget(name: "ParchiDev", dependencies: ["ParchiCore"]),
        .testTarget(name: "ParchiCoreTests", dependencies: ["ParchiCore"]),
    ]
)
