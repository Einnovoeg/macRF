// swift-tools-version: 5.9
import Foundation
import PackageDescription

// SDRKit is the platform-independent core of macRF: DSP, demodulation,
// protocol decoders, device capability modelling and radio planning. It builds
// on macOS and Linux so its algorithms can be unit tested without hardware.
//
// The SwiftUI application is an additional executable target that exists only
// on macOS; on Linux `swift build` and `swift test` exercise the core alone.
// The public app snapshot intentionally does not ship the author's test
// corpus. Keep the manifest buildable from that snapshot while still exposing
// the tests to the full local working tree.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let hasLocalTests = FileManager.default.fileExists(
    atPath: packageRoot.appendingPathComponent("Tests/SDRKitTests").path
)

var targets: [Target] = [
    .target(
        name: "SDRKit",
        path: "Sources/SDRKit"
    )
]

if hasLocalTests {
    targets.append(
        .testTarget(
            name: "SDRKitTests",
            dependencies: ["SDRKit"],
            path: "Tests/SDRKitTests",
            // Committed IQ captures for the end-to-end decode tests. They live
            // in the test bundle only; the app target cannot reach them.
            resources: [.copy("Fixtures")]
        )
    )
}

#if os(macOS)
targets.append(
    .executableTarget(
        name: "macRF",
        dependencies: ["SDRKit", "CSoapyBridge"],
        path: "Sources/macRF"
    )
)
targets.append(
    .target(
        name: "CSoapyBridge",
        path: "Sources/CSoapyBridge",
        publicHeadersPath: "include"
    )
)
if hasLocalTests {
    targets.append(
        .testTarget(
            name: "macRFTests",
            dependencies: ["macRF", "SDRKit"],
            path: "Tests/macRFTests",
            // The same committed ADS-B capture the core tests use, so the
            // second-radio proof decodes a real frame instead of a stub.
            resources: [.copy("Fixtures")]
        )
    )
}
#endif

let package = Package(
    name: "macRF",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SDRKit", targets: ["SDRKit"])
    ] + {
        #if os(macOS)
        return [.executable(name: "macRF", targets: ["macRF"])]
        #else
        return []
        #endif
    }(),
    targets: targets
)
