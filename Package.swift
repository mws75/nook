// swift-tools-version: 6.2
import PackageDescription
import Foundation

// name -> dependencies. Lower layers never import upper ones.
let graph: [(name: String, deps: [String])] = [
  ("DesignCore", []),
  ("NookTheme", ["DesignCore"]),
  ("PlanKit", ["DesignCore"]),
  ("GeometryKit", ["DesignCore"]),
  ("CatalogKit", ["DesignCore", "GeometryKit"]),
  ("LayoutKit", ["DesignCore"]),
  ("InspirationKit", ["DesignCore"]),
  ("MakerKit", ["DesignCore", "GeometryKit", "InspirationKit"]),
  ("RenderKit", ["DesignCore", "GeometryKit"]),
  ("PlanUI", ["DesignCore", "NookTheme", "PlanKit", "InspirationKit", "GeometryKit", "CatalogKit", "LayoutKit"]),
  ("StudioUI", ["DesignCore", "NookTheme", "GeometryKit", "LayoutKit", "RenderKit"]),
  ("LibraryUI", ["DesignCore", "NookTheme", "PlanKit", "GeometryKit", "CatalogKit", "InspirationKit", "MakerKit"]),
  ("InspireUI", ["DesignCore", "NookTheme", "InspirationKit"]),
  ("GenerateUI", ["DesignCore", "PlanKit", "NookTheme", "GeometryKit", "CatalogKit", "LayoutKit", "InspirationKit"]),
]
let tested: Set<String> = ["DesignCore", "PlanKit", "GeometryKit", "CatalogKit", "LayoutKit", "InspirationKit", "MakerKit", "RenderKit", "PlanUI", "LibraryUI", "GenerateUI"]
let withResources: Set<String> = ["CatalogKit"]

// NOOK_ONLY=LayoutKit,GenerateUI limits the package to those targets and their
// dependencies, so one module can be built and tested while another is mid-edit.
var wanted = Set(graph.map(\.name)), buildApp = true
if let only = ProcessInfo.processInfo.environment["NOOK_ONLY"], !only.isEmpty {
  buildApp = false
  wanted = []
  var queue = only.split(separator: ",").map(String.init)
  while let n = queue.popLast() {
    if wanted.insert(n).inserted { queue += graph.first { $0.name == n }?.deps ?? [] }
  }
}
let roots = Set((ProcessInfo.processInfo.environment["NOOK_ONLY"] ?? "").split(separator: ",").map(String.init))

var targets: [Target] = graph.filter { wanted.contains($0.name) }.map {
  .target(name: $0.name, dependencies: $0.deps.map { .init(stringLiteral: $0) },
          resources: withResources.contains($0.name) ? [.process("Resources")] : nil)
}
targets += graph.filter { tested.contains($0.name) && (buildApp || roots.contains($0.name)) }.map {
  .testTarget(name: $0.name + "Tests", dependencies: [.init(stringLiteral: $0.name)] + ($0.name == "MakerKit" ? ["RenderKit"] : []))
}
if buildApp {
  targets.append(.executableTarget(name: "NookApp", dependencies: graph.map { .init(stringLiteral: $0.name) }))
}

let package = Package(name: "Nook", platforms: [.macOS("26.0")], targets: targets)
