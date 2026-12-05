// swift-tools-version: 6.2
// LYRAKit: the app's logic, independent of any UI. No third-party dependencies.
import PackageDescription

let package = Package(
    name: "LYRAKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "LYRAKit", targets: ["LYRAKit"]),
        .executable(name: "lyra-probe", targets: ["lyra-probe"]),
        .executable(name: "lyra-adversarial", targets: ["lyra-adversarial"]),
    ],
    targets: [
        // Sentinel's development split ships with the package (synthetic data only).
        .target(name: "LYRAKit", resources: [.copy("Sentinel/Resources/dev.jsonl"), .copy("Sentinel/Resources/dev-embeddings.bin")]),
        // Mac-only test harness: runs ONE request through the real pipeline (exactly one model call).
        .executableTarget(name: "lyra-probe", dependencies: ["LYRAKit"]),
        // Mac-only live adversarial suite. Prints its plan by default; model calls only with --run (owner approval).
        .executableTarget(name: "lyra-adversarial", dependencies: ["LYRAKit"]),
        // Fixtures are read from disk by path (see Fixtures/validator/README.md), not bundled.
        .testTarget(name: "LYRAKitTests", dependencies: ["LYRAKit"], exclude: ["Fixtures"]),
    ]
)
