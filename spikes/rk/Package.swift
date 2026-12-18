// swift-tools-version: 6.2
import PackageDescription
let package = Package(
  name: "RKSpike", platforms: [.macOS("26.0")],
  targets: [
    .target(name: "SpikeCore"),
    .executableTarget(name: "offscreen", dependencies: ["SpikeCore"]),
    .executableTarget(name: "bench", dependencies: ["SpikeCore"]),
    .executableTarget(name: "FloorSpike", dependencies: ["SpikeCore"]),
    .executableTarget(name: "quality", dependencies: ["SpikeCore"]),
    .testTarget(name: "SpikeTests", dependencies: ["SpikeCore"]),
  ])
