import CoreGraphics
import DesignCore
import Foundation
import GeometryKit
import RealityKit
import simd

/// Everything derived from an asset's shape. Shared by every item with the same type, options and size.
final class ItemGeometry: Sendable {
  let parts: [MeshPart]
  let shape: ItemShape
  let lo: F3, hi: F3
  /// Where a stretched image goes, per channel.
  let uv: [String: UVRect]
  /// Centre of the shade or bulb, for lamps.
  let glow: F3?

  init(_ asset: Asset) {
    shape = FurnitureBuilder.shape(asset)
    var p = FurnitureBuilder.build(asset).filter { !$0.indices.isEmpty }
    if p.isEmpty { p = [MeshPart.boxes(shape.boxes, channel: asset.finishes.keys.sorted().first ?? "body")] }
    parts = p
    var a = F3(repeating: .infinity), b = -a
    for q in p { for v in q.positions { a = simd_min(a, v); b = simd_max(b, v) } }
    lo = a; hi = b
    uv = Dictionary(p.map { ($0.channel, $0.mainFaceUV) }, uniquingKeysWith: { x, _ in x })
    glow = p.first { asset.finishes[$0.channel]?.kind == .glow }.map { q in q.positions.reduce(F3.zero, +) / Float(max(1, q.positions.count)) }
  }
  /// Nearest triangle hit in item space.
  func hit(_ r: Ray) -> (t: Float, normal: F3, channel: String)? {
    guard r.box(lo - 0.01, hi + 0.01) != nil else { return nil }
    var best: (t: Float, normal: F3, channel: String)?
    for p in parts {
      p.positions.withUnsafeBufferPointer { v in
        p.indices.withUnsafeBufferPointer { ix in
          var i = 0
          while i + 2 < ix.count {
            let a = v[Int(ix[i])], e1 = v[Int(ix[i + 1])] - a, e2 = v[Int(ix[i + 2])] - a
            i += 3
            let h = simd_cross(r.direction, e2), det = simd_dot(e1, h)
            if abs(det) < 1e-12 { continue }
            let s = (r.origin - a) / det, u = simd_dot(s, h)
            if u < 0 || u > 1 { continue }
            let q = simd_cross(s, e1), w = simd_dot(r.direction, q)
            if w < 0 || u + w > 1 { continue }
            let t = simd_dot(e2, q)
            if t > 1e-4, t < best?.t ?? .infinity {
              let n = simd_normalize(simd_cross(e1, e2))
              best = (t, simd_dot(n, r.direction) > 0 ? -n : n, p.channel)
            }
          }
        }
      }
    }
    return best
  }
}

extension Ray {
  /// Entry distance and face normal of an axis-aligned box.
  func box(_ lo: F3, _ hi: F3) -> (t: Float, normal: F3)? {
    var near = -Float.infinity, far = Float.infinity, n = F3.zero
    for i in 0..<3 {
      if abs(direction[i]) < 1e-9 { if origin[i] < lo[i] || origin[i] > hi[i] { return nil }; continue }
      let a = (lo[i] - origin[i]) / direction[i], b = (hi[i] - origin[i]) / direction[i]
      if min(a, b) > near { near = min(a, b); n = .zero; n[i] = direction[i] > 0 ? -1 : 1 }
      far = min(far, max(a, b))
      if near > far { return nil }
    }
    return far < 0 ? nil : (max(near, 0), n)
  }
  /// The same ray in a frame placed at `origin` and turned by `angle` about +Y. Distances are unchanged.
  func local(to p: F3, _ angle: Double) -> Ray {
    let q = simd_quatf(angle: -Float(angle), axis: [0, 1, 0])
    return Ray(origin: q.act(origin - p), direction: q.act(direction))
  }
}

extension MeshPart {
  mutating func quad(_ p: [F3], _ n: F3, _ t: [SIMD2<Float>]) {
    let o = UInt32(positions.count)
    positions += p; normals += Array(repeating: n, count: 4); uvs += t
    indices += [o, o + 1, o + 2, o, o + 2, o + 3]
  }
  /// Plain boxes, for types the furniture builder does not know.
  static func boxes(_ list: [LocalBox], channel: String) -> MeshPart {
    var m = MeshPart(channel: channel)
    for b in list {
      let lo = F3(b.min), hi = F3(b.max), c = (lo + hi) / 2, h = (hi - lo) / 2
      for axis in 0..<3 { for sign in [Float(-1), 1] {
        var n = F3.zero; n[axis] = sign
        let up: F3 = axis == 1 ? [0, 0, -sign] : [0, 1, 0], right = simd_cross(up, n)
        let p = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (x: Float, y: Float) in c + (n + right * x + up * y) * h }
        m.quad(p, n, p.map { SIMD2(simd_dot($0, right), simd_dot($0, up)) })
      } }
    }
    return m
  }
  /// UV extent of the side with the most area, so an image fills a picture's face and not its edges.
  var mainFaceUV: UVRect {
    var area = [Float](repeating: 0, count: 6)
    func side(_ n: F3) -> Int { let a = abs(n), i = a.x > a.y && a.x > a.z ? 0 : a.y > a.z ? 1 : 2; return i * 2 + (n[i] > 0 ? 1 : 0) }
    func corner(_ i: Int) -> Int { Int(indices[i]) }
    var crosses: [F3] = []
    for i in stride(from: 0, to: indices.count - 2, by: 3) {
      let a = positions[corner(i)], c = simd_cross(positions[corner(i + 1)] - a, positions[corner(i + 2)] - a)
      crosses.append(c); area[side(c)] += simd_length(c)
    }
    // Ties go to the front and the top.
    let best = [5, 3, 1, 4, 2, 0].max { area[$0] < area[$1] - 1e-5 } ?? 5
    var lo = SIMD2<Float>(repeating: .infinity), hi = -lo
    for (k, c) in crosses.enumerated() where side(c) == best && simd_length(c) > 1e-9 {
      for j in 0..<3 { let t = uvs[corner(k * 3 + j)]; lo = simd_min(lo, t); hi = simd_max(hi, t) }
    }
    return lo.x < hi.x && lo.y < hi.y ? UVRect(min: lo, max: hi) : UVRect()
  }
  @MainActor func mesh() -> MeshResource? {
    guard !indices.isEmpty else { return nil }
    var d = MeshDescriptor(name: channel)
    d.positions = .init(positions); d.normals = .init(normals); d.textureCoordinates = .init(uvs); d.primitives = .triangles(indices)
    return try? .generate(from: [d])
  }
  /// Grown along averaged normals; drawn inside out it becomes an outline.
  static func hull(_ parts: [MeshPart], by width: Float) -> MeshPart {
    struct Cell: Hashable { var x, y, z: Int32; init(_ p: F3) { x = Int32((p.x * 2000).rounded()); y = Int32((p.y * 2000).rounded()); z = Int32((p.z * 2000).rounded()) } }
    var m = MeshPart(channel: "outline"), sum: [Cell: F3] = [:]
    for p in parts { for (v, n) in zip(p.positions, p.normals) { sum[Cell(v), default: .zero] += n } }
    for p in parts {
      let o = UInt32(m.positions.count)
      for (v, n) in zip(p.positions, p.normals) {
        let s = sum[Cell(v)] ?? n, dir = simd_length(s) > 0.2 ? simd_normalize(s) : n
        var q = v + dir * width; q.y = max(q.y, 0.004)
        m.positions.append(q); m.normals.append(dir); m.uvs.append(.zero)
      }
      m.indices += p.indices.map { $0 + o }
    }
    return m
  }
}
extension SIMD3<Float> { init(_ v: Vec3) { self.init(Float(v.x), Float(v.y), Float(v.z)) } }

/// Soft dark patch where things meet the floor. RealityKit has no ambient occlusion for this.
enum ContactShadow {
  static let reach: Float = 0.32, margin: Float = 0.22
  /// Darkness over the footprint grown by `margin`, row 0 at the back (-z).
  static func image(_ g: ItemGeometry) -> CGImage? {
    let n = 64, lo = SIMD2(g.lo.x, g.lo.z) - margin, size = SIMD2(g.hi.x - g.lo.x, g.hi.z - g.lo.z) + margin * 2
    var v = [Float](repeating: 0, count: n * n)
    for p in g.parts {
      for i in stride(from: 0, to: p.indices.count - 2, by: 3) {
        let t = (0..<3).map { p.positions[Int(p.indices[i + $0])] }
        let y = min(t[0].y, t[1].y, t[2].y); if y >= reach { continue }
        let dark = 1 - y / reach, q = t.map { (SIMD2($0.x, $0.z) - lo) / size * Float(n) }
        let a = simd_min(q[0], simd_min(q[1], q[2])), b = simd_max(q[0], simd_max(q[1], q[2]))
        let det = simd_cross(q[1] - q[0], q[2] - q[0]).z
        for yy in max(0, Int(a.y))...min(n - 1, max(0, Int(b.y))) { for xx in max(0, Int(a.x))...min(n - 1, max(0, Int(b.x))) {
          let c = SIMD2(Float(xx) + 0.5, Float(yy) + 0.5)
          // Thin legs may miss every pixel centre, so a near miss counts.
          let slack: Float = 0.6 / max(1, abs(det).squareRoot())
          if abs(det) > 0.02 {
            let w1 = simd_cross(c - q[0], q[2] - q[0]).z / det, w2 = simd_cross(q[1] - q[0], c - q[0]).z / det
            if w1 < -slack || w2 < -slack || w1 + w2 > 1 + slack { continue }
          }
          v[yy * n + xx] = max(v[yy * n + xx], dark)
        } }
      }
    }
    let px = SIMD2(Float(n)) / size
    return alpha(blur(v, n, n, rx: max(1, Int(0.055 * px.x)), ry: max(1, Int(0.055 * px.y))), n, n)
  }
  static func blur(_ source: [Float], _ w: Int, _ h: Int, rx: Int, ry: Int, passes: Int = 3) -> [Float] {
    var a = source, b = a
    for _ in 0..<passes {
      for y in 0..<h { var s: Float = 0; for x in -rx..<(w + rx) {
        if x + rx < w { s += a[y * w + x + rx] }; if x - rx - 1 >= 0 { s -= a[y * w + x - rx - 1] }
        if x >= 0, x < w { b[y * w + x] = s / Float(2 * rx + 1) } } }
      for x in 0..<w { var s: Float = 0; for y in -ry..<(h + ry) {
        if y + ry < h { s += b[(y + ry) * w + x] }; if y - ry - 1 >= 0 { s -= b[(y - ry - 1) * w + x] }
        if y >= 0, y < h { a[y * w + x] = s / Float(2 * ry + 1) } } }
    }
    return a
  }
  /// Grey picture used as an opacity map.
  static func alpha(_ v: [Float], _ w: Int, _ h: Int) -> CGImage? {
    let bytes = Data(v.map { UInt8(max(0, min(1, $0)) * 255) })
    guard let p = CGDataProvider(data: bytes as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
private func simd_cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> F3 { [0, 0, a.x * b.y - a.y * b.x] }
extension SIMD2<Float> { init(_ v: Float) { self.init(repeating: v) } }

@MainActor final class GeometryCache {
  static let shared = GeometryCache()
  struct Key: Hashable { var source: AssetSource, size: Vec3, glow: [String] }
  struct Entry { var geometry: ItemGeometry, meshes: [(channel: String, mesh: MeshResource)], shadow: TextureResource? }
  private var entries: [Key: Entry] = [:], order: [Key] = []
  private var hulls: [Key: [Int: MeshResource]] = [:]

  static func key(_ a: Asset) -> Key { Key(source: a.source, size: a.size, glow: a.finishes.filter { $0.value.kind == .glow }.keys.sorted()) }
  func entry(_ a: Asset) -> Entry {
    let k = Self.key(a)
    if let e = entries[k] { return e }
    let g = ItemGeometry(a)
    let e = Entry(geometry: g, meshes: g.parts.compactMap { p in p.mesh().map { (p.channel, $0) } },
                  shadow: ContactShadow.image(g).flatMap { try? TextureResource(image: $0, options: .init(semantic: .raw)) })
    entries[k] = e; order.append(k)
    // Dragging a size slider makes many one-off shapes.
    if order.count > 600 { for old in order.prefix(200) { entries[old] = nil; hulls[old] = nil }; order.removeFirst(200) }
    return e
  }
  func hull(_ a: Asset, width: Float) -> MeshResource? {
    let k = Self.key(a), w = Int((width * 1000).rounded())
    if let m = hulls[k]?[w] { return m }
    let m = MeshPart.hull(entry(a).geometry.parts, by: width).mesh()
    hulls[k, default: [:]][w] = m
    return m
  }
}
