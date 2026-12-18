import Foundation
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>

/// A bare triangle mesh used while assembling an item.
struct Solid {
  var p: [V3] = [], n: [V3] = [], uv: [V2] = [], i: [UInt32] = []

  mutating func append(_ s: Solid) {
    let o = UInt32(p.count)
    p += s.p; n += s.n; uv += s.uv
    i.reserveCapacity(i.count + s.i.count)
    for k in s.i { i.append(k + o) }
  }
  static func + (a: Solid, b: Solid) -> Solid { var r = a; r.append(b); return r }

  func moved(_ x: Float, _ y: Float, _ z: Float) -> Solid { moved([x, y, z]) }
  func moved(_ d: V3) -> Solid { var s = self; for k in s.p.indices { s.p[k] += d }; return s }
  func turned(_ q: simd_quatf) -> Solid {
    var s = self
    for k in s.p.indices { s.p[k] = q.act(s.p[k]); s.n[k] = q.act(s.n[k]) }
    return s
  }
  /// Rotates about the x, then y, then z axis through `about`. Radians.
  func turned(x: Float = 0, y: Float = 0, z: Float = 0, about c: V3 = .zero) -> Solid {
    let q = simd_quatf(angle: z, axis: [0, 0, 1]) * simd_quatf(angle: y, axis: [0, 1, 0]) * simd_quatf(angle: x, axis: [1, 0, 0])
    return moved(-c).turned(q).moved(c)
  }
  func scaled(_ k: V3) -> Solid {
    var s = self
    for j in s.p.indices { s.p[j] *= k; s.n[j] = unit(s.n[j] / k) }
    if k.x * k.y * k.z < 0 { for t in stride(from: 0, to: s.i.count, by: 3) { s.i.swapAt(t + 1, t + 2) } }
    return s
  }
  var mirrored: Solid { scaled([-1, 1, 1]) }
  /// Moves every vertex, then rebuilds smooth normals.
  func bent(crease: Float = 50, _ f: (V3) -> V3) -> Solid { .smooth(p.map(f), uv, i, crease: crease) }

  var bounds: (lo: V3, hi: V3) {
    guard let f = p.first else { return (.zero, .zero) }
    return p.reduce((f, f)) { (simd_min($0.0, $1), simd_max($0.1, $1)) }
  }
  /// Stretches to fill a box exactly.
  func fitted(_ lo: V3, _ hi: V3) -> Solid {
    let b = bounds, e = simd_max(b.hi - b.lo, V3(repeating: 1e-6)), k = simd_max(hi - lo, V3(repeating: 1e-5)) / e
    return moved(-b.lo).scaled(k).moved(lo)
  }

  /// Area-weighted normals that stay sharp where faces meet at more than `crease` degrees. Drops empty triangles.
  static func smooth(_ p: [V3], _ uv: [V2], _ tris: [UInt32], crease: Float) -> Solid {
    var weld = [Int32](repeating: 0, count: p.count), seen: [SIMD3<Int32>: Int32] = [:]
    seen.reserveCapacity(p.count)
    for (k, v) in p.enumerated() {
      // Out-of-range values would trap in the conversion. They are welded together here and left for the caller to see.
      guard (abs(v.x) + abs(v.y) + abs(v.z)) < 1e4 else { weld[k] = 0; if seen.isEmpty { seen[.zero] = 0 }; continue }
      let q = SIMD3<Int32>(Int32((v.x * 2e4).rounded()), Int32((v.y * 2e4).rounded()), Int32((v.z * 2e4).rounded()))
      if let w = seen[q] { weld[k] = w } else { weld[k] = Int32(seen.count); seen[q] = weld[k] }
    }
    var kept: [UInt32] = [], area: [V3] = [], dir: [V3] = []
    kept.reserveCapacity(tris.count)
    for t in stride(from: 0, to: tris.count, by: 3) {
      let (a, b, c) = (tris[t], tris[t + 1], tris[t + 2]), (u, v, w) = (weld[Int(a)], weld[Int(b)], weld[Int(c)])
      if u == v || v == w || u == w { continue } // at the poles of a lathe
      let x = simd_cross(p[Int(b)] - p[Int(a)], p[Int(c)] - p[Int(a)]), l = simd_length(x)
      guard l > 1e-10 else { continue }
      kept += [a, b, c]; area.append(x); dir.append(x / l)
    }
    var start = [Int](repeating: 0, count: seen.count + 1)
    for k in kept { start[Int(weld[Int(k)]) + 1] += 1 }
    for k in 1..<max(1, start.count) { start[k] += start[k - 1] }
    var fill = start, faces = [Int](repeating: 0, count: kept.count)
    for (c, k) in kept.enumerated() { let w = Int(weld[Int(k)]); faces[fill[w]] = c / 3; fill[w] += 1 }

    var s = Solid(), made = [[UInt32]](repeating: [], count: p.count)
    let limit = cos(crease * .pi / 180)
    s.i.reserveCapacity(kept.count)
    for (c, k) in kept.enumerated() {
      let own = dir[c / 3], w = Int(weld[Int(k)])
      var sum = V3.zero
      for f in start[w]..<start[w + 1] where simd_dot(dir[faces[f]], own) > limit { sum += area[faces[f]] }
      var m = unit(sum, own)
      if simd_dot(m, own) < 0.05 { m = own }
      if let e = made[Int(k)].first(where: { simd_dot(s.n[Int($0)], m) > 0.9995 }) { s.i.append(e); continue }
      let o = UInt32(s.p.count)
      s.p.append(p[Int(k)]); s.n.append(m); s.uv.append(uv[Int(k)]); made[Int(k)].append(o); s.i.append(o)
    }
    return s
  }
}

func unit(_ v: V3, _ fallback: V3 = [0, 1, 0]) -> V3 { let l = simd_length(v); return l > 1e-12 ? v / l : fallback }
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func clamp(_ v: Float, _ lo: Float, _ hi: Float) -> Float { max(lo, min(max(lo, hi), v)) }

/// Solids grouped by channel, in the order channels first appear.
struct Model {
  private(set) var order: [String] = []
  private(set) var solids: [String: Solid] = [:]
  mutating func add(_ channel: String, _ s: Solid) {
    guard !s.i.isEmpty else { return }
    if solids[channel] == nil { order.append(channel); solids[channel] = s } else { solids[channel]!.append(s) }
  }
  mutating func add(_ m: Model, _ f: (Solid) -> Solid = { $0 }) { for c in m.order { add(c, f(m.solids[c]!)) } }
  var bounds: (lo: V3, hi: V3) {
    let b = solids.values.map(\.bounds)
    guard let f = b.first else { return (.zero, .zero) }
    return b.reduce(f) { (simd_min($0.lo, $1.lo), simd_max($0.hi, $1.hi)) }
  }
  /// Makes the item fill its size exactly. Builders aim for this already, so the stretch is slight.
  mutating func fit(_ size: V3) {
    let b = bounds, lo = V3(-size.x / 2, 0, -size.z / 2), k = size / simd_max(b.hi - b.lo, V3(repeating: 1e-6))
    for c in order { solids[c] = solids[c]!.moved(-b.lo).scaled(k).moved(lo) }
  }
  var parts: [MeshPart] {
    order.map { c in
      var m = MeshPart(channel: c); let s = solids[c]!
      m.positions = s.p; m.normals = s.n; m.uvs = s.uv; m.indices = s.i
      return m
    }
  }
}
