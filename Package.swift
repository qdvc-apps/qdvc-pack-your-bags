// swift-tools-version: 5.10
//
// QDVC Pack Your Bags for macOS: plan and pack for an overseas trip in 3D. Bags and items
// (all modelled in code with RealityKit) are packed into pouches and bags, matched to airline
// allowances, and weighed as you go. One trip per .packyourbags file (JSON).
//
// Build:   swift build            (or open this folder in Xcode)
// Test:    swift test
// Bundle:  scripts/build-app.sh   (ad-hoc signed .app, no Apple account needed)

import PackageDescription

var products: [Product] = [
    .library(name: "PackYourBagsCore", targets: ["PackYourBagsCore"]),
]
var targets: [Target] = [
    // Pure model layer: Foundation only (trip model, rules, checks, layout, packing list),
    // no AppKit/SwiftUI/RealityKit, so it and its tests also build with a Linux toolchain.
    .target(name: "PackYourBagsCore", path: "Sources/PackYourBagsCore"),
    .testTarget(
        name: "PackYourBagsCoreTests",
        dependencies: ["PackYourBagsCore"],
        path: "Tests/PackYourBagsCoreTests"
    ),
]

#if os(macOS)
// The SwiftUI/AppKit/RealityKit front-end. Declared on macOS only.
products.insert(.executable(name: "QDVCPackYourBags", targets: ["QDVCPackYourBags"]), at: 0)
targets.append(
    .executableTarget(name: "QDVCPackYourBags", dependencies: ["PackYourBagsCore"], path: "Sources/QDVCPackYourBags")
)
#endif

let package = Package(
    name: "QDVCPackYourBags",
    // A string, not `.v15`: that constant only exists from tools version 6.0.
    platforms: [.macOS("15.0")],
    products: products,
    targets: targets
)
