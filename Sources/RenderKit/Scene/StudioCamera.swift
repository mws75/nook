import CoreGraphics
import DesignCore
import Foundation
import simd

typealias F3 = SIMD3<Float>
extension Vec2 {
  var floor: F3 { F3(Float(x), 0, Float(y)) }
  /// World points at two heights above a plan point, for framing.
  func post(_ low: Double, _ high: Double) -> [F3] { [F3(Float(x), Float(low), Float(y)), F3(Float(x), Float(high), Float(y))] }
}
extension SIMD3<Float> {
  var plan: Vec2 { Vec2(Double(x), Double(z)) }
}

public struct Ray: Sendable {
  public var origin: SIMD3<Float>, direction: SIMD3<Float>
  public func at(_ t: Float) -> SIMD3<Float> { origin + direction * t }
  /// Where the ray meets the horizontal plane at `y`, in front of the origin only.
  public func plane(y: Float) -> SIMD3<Float>? {
    guard abs(direction.y) > 1e-5 else { return nil }
    let t = (y - origin.y) / direction.y
    return t > 0 ? at(t) : nil
  }
}

/// All three views are one orbit camera, so transitions are plain interpolation. Walk is an orbit of radius 0 around the eye.
public struct StudioCamera: Hashable, Sendable {
  public var target: SIMD3<Float> = [0, 0.5, 0]
  public var distance: Float = 9
  public var yaw: Float = 0.5
  /// Positive looks down.
  public var pitch: Float = 0.85
  public var fovY: Float = Self.dollhouseFov
  public var ortho = false

  public static let dollhouseFov: Float = 36, walkFov: Float = 68, eyeHeight: Float = 1.6
  static let pitchLimits: ClosedRange<Float> = 0.17...1.55, distanceLimits: ClosedRange<Float> = 0.8...45
  public init() {}

  public var rotation: simd_quatf { simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -pitch, axis: [1, 0, 0]) }
  public var position: SIMD3<Float> { target + rotation.act([0, 0, distance]) }
  public var forward: SIMD3<Float> { rotation.act([0, 0, -1]) }
  var tangent: Float { tan(fovY * .pi / 360) }
  /// Height in metres of the picture plane through the target. Orthographic and perspective views match there.
  public var viewHeight: Float { 2 * distance * tangent }

  /// `p` has a top-left origin.
  public func ray(_ p: CGPoint, _ size: CGSize) -> Ray {
    let w = max(1, size.width), h = max(1, size.height)
    let nx = Float(p.x / w) * 2 - 1, ny = 1 - Float(p.y / h) * 2, aspect = Float(w / h), r = rotation
    if ortho {
      let k = viewHeight / 2
      // Start far back so that tall things beside the camera plane are still hit.
      return Ray(origin: target + r.act([nx * k * aspect, ny * k, max(distance, 30)]), direction: r.act([0, 0, -1]))
    }
    return Ray(origin: position, direction: normalize(r.act([nx * tangent * aspect, ny * tangent, -1])))
  }
  /// Screen position of a world point, or nil when it is behind the eye.
  public func project(_ q: SIMD3<Float>, _ size: CGSize) -> CGPoint? {
    let l = rotation.inverse.act(q - position), aspect = Float(size.width / max(1, size.height))
    let d = ortho ? distance : -l.z
    guard d > 0.02 else { return nil }
    let k = d * tangent
    return CGPoint(x: CGFloat((l.x / (k * aspect) + 1) / 2) * size.width, y: CGFloat((1 - l.y / k) / 2) * size.height)
  }
  /// World metres per screen point at `q`.
  public func metresPerPoint(at q: SIMD3<Float>, _ size: CGSize) -> Double {
    let d = ortho ? distance : max(0.1, simd_dot(q - position, forward))
    return Double(2 * d * tangent) / Double(max(1, size.height))
  }

  // MARK: moves

  public mutating func orbit(dx: Double, dy: Double) {
    yaw -= Float(dx) * 0.0075
    if !ortho { pitch = min(Self.pitchLimits.upperBound, max(Self.pitchLimits.lowerBound, pitch + Float(dy) * 0.0075)) }
  }
  public mutating func look(dx: Double, dy: Double) {
    yaw -= Float(dx) * 0.004
    pitch = min(1.2, max(-1.2, pitch + Float(dy) * 0.004))
  }
  /// Content follows the fingers.
  public mutating func pan(dx: Double, dy: Double, _ size: CGSize) {
    let k = viewHeight / Float(max(1, size.height))
    let turn = simd_quatf(angle: yaw, axis: [0, 1, 0])
    target -= turn.act([Float(dx) * k, 0, Float(dy) * k / max(0.35, sin(pitch))])
  }
  /// `factor` below 1 moves closer. The point under the pointer stays put.
  public mutating func zoom(_ factor: Float, at p: CGPoint, _ size: CGSize) {
    let d = min(Self.distanceLimits.upperBound, max(Self.distanceLimits.lowerBound, distance * factor)), f = d / distance
    if var anchor = ray(p, size).plane(y: target.y) {
      let away = anchor - target, l = simd_length(away)
      if l > distance * 1.5 { anchor = target + away * (distance * 1.5 / l) }
      target = anchor + (target - anchor) * f
    }
    distance = d
  }
  public mutating func clamp(to bounds: (min: Vec2, max: Vec2)?) {
    guard let b = bounds else { return }
    target.x = min(Float(b.max.x) + 2, max(Float(b.min.x) - 2, target.x))
    target.z = min(Float(b.max.y) + 2, max(Float(b.min.y) - 2, target.z))
  }
  /// Fits every point in the view with `margin` of the half-size left free.
  public mutating func frame(_ points: [SIMD3<Float>], _ size: CGSize, margin: Float = 0.12) {
    guard let f = points.first else { return }
    var lo = f, hi = f
    for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
    target = (lo + hi) / 2
    let inv = rotation.inverse, ty = tangent * (1 - margin), tx = ty * Float(size.width / max(1, size.height))
    // Two passes: fit, recentre on the picture, fit again.
    for pass in 0..<3 {
      var d: Float = 0.5
      let local = points.map { inv.act($0 - target) }
      for l in local { d = max(d, max(abs(l.x) / tx, abs(l.y) / ty) + (ortho ? 0 : l.z)) }
      distance = min(Self.distanceLimits.upperBound, max(Self.distanceLimits.lowerBound, d))
      if pass == 2 { break }
      var a = SIMD2<Float>(repeating: .infinity), b = -a
      for l in local {
        let k = ortho ? 1 : distance / max(0.05, distance - l.z), s = SIMD2(l.x, l.y) * k
        a = simd_min(a, s); b = simd_max(b, s)
      }
      let c = (a + b) / 2
      target += rotation.act([c.x, c.y, 0])
    }
  }

  /// `t` is already eased.
  public static func mix(_ a: StudioCamera, _ b: StudioCamera, _ t: Float) -> StudioCamera {
    var c = b
    c.target = simd_mix(a.target, b.target, F3(repeating: t))
    c.distance = a.distance + (b.distance - a.distance) * t
    c.yaw = a.yaw + remainder(b.yaw - a.yaw, 2 * .pi) * t
    c.pitch = a.pitch + (b.pitch - a.pitch) * t
    c.fovY = a.fovY + (b.fovY - a.fovY) * t
    // Perspective while moving, so a change to top view does not flatten at once.
    c.ortho = a.ortho && b.ortho
    return c
  }
}
