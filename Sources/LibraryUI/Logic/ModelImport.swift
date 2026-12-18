import DesignCore
import Foundation
import ModelIO
import RealityKit
import SceneKit
import SceneKit.ModelIO

enum ModelImportError: LocalizedError, Equatable {
  case unsupported(String), empty, unreadable, export
  var errorDescription: String? {
    switch self {
    case .unsupported(let e):
      let what = e.isEmpty ? "This file" : ".\(e) files"
      let verb = e.isEmpty ? "is" : "are"
      return "\(what) \(verb) not supported. Nook opens USDZ and OBJ models. Most 3D apps and download sites can save one of those; in Blender use File > Export."
    case .empty: return "That file opened, but there is no 3D shape in it."
    case .unreadable: return "That model could not be read. It may be damaged or incomplete."
    case .export: return "The model opened, but could not be converted."
    }
  }
}

/// A loaded model. Only one task touches the scene at a time.
struct ImportedModel: @unchecked Sendable {
  let scene: SCNScene, url: URL, triangles: Int
  /// Width, height, depth as drawn in the file, in metres when the file says so.
  let size: Vec3
  /// True when the file does not record its units, so the size is a guess.
  let guessed: Bool
}

enum ModelImport {
  static func load(_ url: URL) async throws -> ImportedModel {
    let ext = url.pathExtension.lowercased()
    guard ["usdz", "obj"].contains(ext) else { throw ModelImportError.unsupported(ext) }
    let asset = MDLAsset(url: url)
    asset.loadTextures()
    guard asset.count > 0 else { throw ModelImportError.unreadable }
    let raw = SCNScene(mdlAsset: asset), scene = SCNScene(), holder = SCNNode()
    for n in raw.rootNode.childNodes { holder.addChildNode(n) }
    scene.rootNode.addChildNode(holder)
    // SceneKit ignores which way is up in a USDZ; the renderer does not.
    if asset.upAxis.z > 0.5, ext == "usdz" { holder.simdOrientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0]) }
    let drawn = extent(holder)
    guard drawn.max() > 1e-9, drawn.max().isFinite else { throw ModelImportError.empty }
    var unit = guessUnit(drawn.max()), guessed = true
    // SceneKit also ignores the file's units, so ask RealityKit how big it really is.
    if ext == "usdz", let real = await metres(url), (0.01...12).contains(real) { unit = real / drawn.max(); guessed = false }
    holder.name = "nook"
    holder.simdScale = SIMD3(repeating: Float(unit))
    let n = triangles(holder)
    guard n > 0 else { throw ModelImportError.empty }
    recentre(holder)
    return ImportedModel(scene: scene, url: url, triangles: n, size: drawn * unit, guessed: guessed)
  }
  @MainActor private static func metres(_ url: URL) async -> Double? {
    guard let e = try? await Entity(contentsOf: url) else { return nil }
    let m = Double(e.visualBounds(relativeTo: nil).extents.max())
    return m.isFinite && m > 0 ? m : nil
  }
  /// Furniture is rarely over 8 m, so larger numbers must be centimetres, inches or millimetres.
  static func guessUnit(_ largest: Double) -> Double { largest <= 8 ? 1 : largest <= 800 ? 0.01 : 0.001 }

  static func triangles(_ node: SCNNode) -> Int {
    var n = 0
    node.enumerateHierarchy { c, _ in n += c.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }
    return n
  }
  /// Tight bounds in the parent's space, from the vertices' boxes.
  static func bounds(_ node: SCNNode) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
    var lo = SIMD3<Float>(repeating: .infinity), hi = -lo
    node.enumerateHierarchy { c, _ in
      guard let g = c.geometry else { return }
      var m = c.simdTransform, up = c.parent
      if c !== node { while let p = up { m = p.simdTransform * m; if p === node { break }; up = p.parent } }
      let (a, b) = g.boundingBox
      for i in 0..<8 {
        let p = m * SIMD4<Float>(Float(i & 1 == 0 ? a.x : b.x), Float(i & 2 == 0 ? a.y : b.y), Float(i & 4 == 0 ? a.z : b.z), 1)
        lo = simd_min(lo, [p.x, p.y, p.z]); hi = simd_max(hi, [p.x, p.y, p.z])
      }
    }
    return lo.x.isFinite && hi.x.isFinite ? (lo, hi) : nil
  }
  static func extent(_ node: SCNNode) -> Vec3 { bounds(node).map { Vec3($0.max - $0.min) } ?? .zero }
  /// Base on the floor, centred on the origin.
  static func recentre(_ node: SCNNode) {
    guard let b = bounds(node) else { return }
    node.simdPosition -= SIMD3((b.min.x + b.max.x) / 2, b.min.y, (b.min.z + b.max.z) / 2)
  }
  /// A quarter turn: `tip` stands a lying model up, otherwise the front moves round.
  static func turn(_ m: ImportedModel, tip: Bool) -> Vec3 {
    guard let n = m.scene.rootNode.childNode(withName: "nook", recursively: false) else { return m.size }
    n.simdOrientation = simd_quatf(angle: tip ? -.pi / 2 : .pi / 2, axis: tip ? [1, 0, 0] : [0, 1, 0]) * n.simdOrientation
    recentre(n)
    return extent(n)
  }
  /// An unturned USDZ is kept exactly; everything else is written as a new USDZ in metres.
  static func usdz(_ m: ImportedModel, turned: Bool) throws -> Data {
    if m.url.pathExtension.lowercased() == "usdz", !turned { return try Data(contentsOf: m.url) }
    let tmp = FileManager.default.temporaryDirectory.appending(path: "nook-\(UUID().uuidString).usdz")
    defer { try? FileManager.default.removeItem(at: tmp) }
    // A copy, so the preview's camera is left out.
    let out = SCNScene()
    if let n = m.scene.rootNode.childNode(withName: "nook", recursively: false) { out.rootNode.addChildNode(n.clone()) }
    guard out.write(to: tmp, options: nil, delegate: nil, progressHandler: nil), let d = try? Data(contentsOf: tmp), !d.isEmpty else { throw ModelImportError.export }
    return d
  }
  static func asset(file: String, name: String, size: Vec3, category: AssetCategory, support: Support) -> Asset {
    Asset(name: name, category: category, source: .model(file: file), size: size, minSize: size * 0.25, maxSize: size * 4, support: support,
          mountHeight: support == .wall ? 1.2 : support == .ceiling ? max(0.2, 2.6 - size.y) : 0, tags: ["imported"])
  }
}
