// swift-tools-version: 6.0
// ForgetfulChat — in-memory LLM chat for macOS.
// Build with the Swift 6.4 toolchain (CommandLineTools only).
import PackageDescription

let package = Package(
    name: "ForgetfulChat",
    platforms: [
        .macOS(.v14)
    ],
    // Explicit product so other packages (e.g. scratch integration probes)
    // can depend on the core module; a package with no declared products
    // exposes none to external dependents.
    products: [
        .library(name: "ForgetfulChat", targets: ["ForgetfulChat"]),
        .executable(name: "ForgetfulChatApp", targets: ["ForgetfulChatApp"]),
        .executable(name: "ForgetfulChatConfig", targets: ["ForgetfulChatConfig"])
    ],
    targets: [
        .executableTarget(
            name: "ForgetfulChatConfig",
            dependencies: ["ForgetfulChat"],
            path: "Sources/ForgetfulChatConfig",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ForgetfulChatApp",
            dependencies: ["ForgetfulChat"],
            path: "Sources/ForgetfulChatApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .target(
            name: "ForgetfulChat",
            path: "Sources/ForgetfulChat",
            swiftSettings: [
                // Language mode v5 keeps strict-concurrency diagnostics as
                // warnings while the store layer enforces @MainActor
                // serialization explicitly (spec: state ownership).
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "ForgetfulChatTests",
            dependencies: ["ForgetfulChat", "ForgetfulChatApp"],
            path: "Tests/ForgetfulChatTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
