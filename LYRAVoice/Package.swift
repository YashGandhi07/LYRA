// swift-tools-version: 6.2
// LYRAVoice: LYRA's signature voice, rendered on-device with Qwen3-TTS (Apache-2.0) through mlx-audio-swift (MIT).
// Kept apart from LYRAKit so LYRAKit stays free of third-party dependencies.
import PackageDescription

let package = Package(
    name: "LYRAVoice",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "LYRAVoice", targets: ["LYRAVoice"])],
    dependencies: [
        // Pinned to a reviewed commit (20 Dec 2026).
        .package(url: "https://github.com/Blaizzy/mlx-audio-swift.git", revision: "ea001a1087a813abd1d73d7267fb9f807bddb319"),
        .package(url: "https://github.com/ml-explore/mlx-swift.git", .upToNextMajor(from: "0.33.0")),
    ],
    targets: [
        .executableTarget(name: "voice-probe", dependencies: ["LYRAVoice"]),
        .target(name: "LYRAVoice", dependencies: [
            .product(name: "MLXAudioTTS", package: "mlx-audio-swift"),
            .product(name: "MLXAudioCore", package: "mlx-audio-swift"),
            .product(name: "MLX", package: "mlx-swift"),
        ]),
    ]
)
