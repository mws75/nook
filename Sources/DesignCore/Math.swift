import Foundation
import simd

/// Plan coordinates in metres. Plan (x, y) is world (x, 0, z = y): +y is down the page and towards the default camera.
public typealias Vec2 = SIMD2<Double>
/// World coordinates in metres, y up. For sizes: x = width, y = height, z = depth.
public typealias Vec3 = SIMD3<Double>

public enum Geo {
  /// Rotation convention for the whole app: radians about world +Y. At 0 an item faces plan +y (world +Z).
  /// Identical to `simd_quatf(angle:axis:[0,1,0])` on world points.
  public static func rotate(_ v: Vec2, _ angle: Double) -> Vec2 {
    let c = cos(angle), s = sin(angle)
    return Vec2(v.x * c + v.y * s, -v.x * s + v.y * c)
  }
  /// Unit direction an item faces at `angle`.
  public static func facing(_ angle: Double) -> Vec2 { Vec2(sin(angle), cos(angle)) }
  /// Angle whose `facing` is `direction`.
  public static func angle(facing direction: Vec2) -> Double { atan2(direction.x, direction.y) }
  public static func normalized(angle: Double) -> Double {
    var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
    if a < 0 { a += 2 * .pi }
    return a
  }
  public static func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x * b.y - a.y * b.x }

  public static func signedArea(_ p: [Vec2]) -> Double {
    guard p.count > 2 else { return 0 }
    return p.indices.reduce(0) { $0 + cross(p[$1], p[($1 + 1) % p.count]) } / 2
  }
  public static func contains(_ p: [Vec2], _ q: Vec2) -> Bool {
    var inside = false
    var j = p.count - 1
    for i in p.indices {
      if (p[i].y > q.y) != (p[j].y > q.y),
         q.x < (p[j].x - p[i].x) * (q.y - p[i].y) / (p[j].y - p[i].y) + p[i].x { inside.toggle() }
      j = i
    }
    return inside
  }
  public static func centroid(_ p: [Vec2]) -> Vec2 {
    let a = signedArea(p)
    guard abs(a) > 1e-9 else { return p.isEmpty ? .zero : p.reduce(.zero, +) / Double(p.count) }
    var c = Vec2.zero
    for i in p.indices {
      let q = p[(i + 1) % p.count]
      c += (p[i] + q) * cross(p[i], q)
    }
    return c / (6 * a)
  }
  /// Closest point on segment ab, with its parameter 0...1.
  public static func closest(on a: Vec2, _ b: Vec2, to p: Vec2) -> (point: Vec2, t: Double) {
    let d = b - a, l = simd_length_squared(d)
    guard l > 1e-12 else { return (a, 0) }
    let t = min(1, max(0, simd_dot(p - a, d) / l))
    return (a + d * t, t)
  }
}

/// Oriented rectangle on the plan. `half` is (half width, half depth).
public struct Footprint: Hashable, Sendable {
  public var center: Vec2, half: Vec2, rotation: Double
  public init(center: Vec2, half: Vec2, rotation: Double) { self.center = center; self.half = half; self.rotation = rotation }
  public var axes: (right: Vec2, front: Vec2) { (Geo.rotate([1, 0], rotation), Geo.rotate([0, 1], rotation)) }
  public var corners: [Vec2] {
    [Vec2(-half.x, -half.y), Vec2(half.x, -half.y), Vec2(half.x, half.y), Vec2(-half.x, half.y)].map { center + Geo.rotate($0, rotation) }
  }
  public func contains(_ p: Vec2) -> Bool {
    let l = Geo.rotate(p - center, -rotation)
    return abs(l.x) <= half.x && abs(l.y) <= half.y
  }
  /// Separating-axis penetration depth in metres; 0 when apart or just touching.
  public func penetration(_ o: Footprint) -> Double {
    let d = o.center - center
    var best = Double.infinity
    for a in [axes.right, axes.front, o.axes.right, o.axes.front] {
      let r = abs(simd_dot(axes.right, a)) * half.x + abs(simd_dot(axes.front, a)) * half.y
      let s = abs(simd_dot(o.axes.right, a)) * o.half.x + abs(simd_dot(o.axes.front, a)) * o.half.y
      let p = r + s - abs(simd_dot(d, a))
      if p <= 0 { return 0 }
      best = min(best, p)
    }
    return best
  }
}

/// Deterministic generator. Use this, never `SystemRandomNumberGenerator`, where results must repeat.
public struct SplitMix64: RandomNumberGenerator, Sendable {
  var state: UInt64
  public init(seed: UInt64) { state = seed }
  public mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
