import AppKit
import DesignCore
import Foundation
import RealityKit
import simd

/// What the sky and sun do at an hour of the day. Plan north is up the page.
public struct DayLight: Hashable, Sendable {
  public var sun: SIMD3<Float>, sunColor: RGB, sunPower: Float
  public var top: RGB, horizon: RGB, bounce: RGB
  /// Stops of exposure on the ambient light.
  public var ambient: Float
  public var lampsOn: Bool

  public init(hour: Double) {
    let h = min(24, max(0, hour)), rise = 6.0, set = 20.0
    let t = (h - rise) / (set - rise), day = t > 0 && t < 1
    let height = day ? sin(t * .pi) : 0
    // East in the morning, south at noon, west in the evening. Never lower than 14 degrees, so shadows stay in the room.
    let azimuth = (t * 1.1 - 0.05) * .pi, elevation = max(14, 12 + 46 * height) * .pi / 180
    let golden = day ? pow(1 - height, 2.2) : 1
    func k(_ a: RGB, _ b: RGB, _ c: Double) -> RGB { a.mixed(with: b, min(1, max(0, c))) }
    if day {
      sun = simd_normalize(F3(Float(cos(azimuth) * cos(elevation)), Float(sin(elevation)), Float(sin(azimuth) * cos(elevation))))
      sunColor = k(RGB(1, 0.94, 0.85), RGB(1, 0.66, 0.36), golden)
      sunPower = Float(1200 + 1150 * min(1, height * 2.2))
      top = k(RGB(0.80, 0.88, 0.98), RGB(0.62, 0.64, 0.78), golden)
      horizon = k(RGB(0.97, 0.95, 0.91), RGB(0.99, 0.86, 0.72), golden)
      bounce = k(RGB(0.80, 0.73, 0.65), RGB(0.78, 0.66, 0.56), golden)
      ambient = Float(0.12 - 0.2 * golden)
    } else {
      sun = simd_normalize([-0.5, 0.9, 0.45]); sunColor = RGB(0.62, 0.72, 1); sunPower = 220
      top = RGB(0.40, 0.44, 0.60); horizon = RGB(0.58, 0.52, 0.53); bounce = RGB(0.54, 0.44, 0.37); ambient = -0.25
    }
    lampsOn = h < 7 || h > 18.25
  }
  /// Page colour around the home: the app's canvas by day, dusk in the evening.
  func page(_ canvas: RGB) -> RGB {
    let dark = sunPower < 300 ? 1.0 : 0.0
    return canvas.mixed(with: RGB(0.17, 0.18, 0.25), dark * 0.88)
  }
  /// What is seen through a window in walk view.
  var sky: (top: RGB, horizon: RGB, ground: RGB) {
    let night = !(sunPower > 300)
    return night ? (RGB(0.05, 0.07, 0.15), RGB(0.14, 0.16, 0.27), RGB(0.07, 0.08, 0.10))
      : (top.mixed(with: RGB(0.42, 0.64, 0.90), 0.55), horizon.mixed(with: RGB(1, 1, 1), 0.25), RGB(0.62, 0.66, 0.56).mixed(with: horizon, 0.3))
  }
}

@MainActor final class LightRig {
  let root = Entity(), sun = DirectionalLight()
  private let sky = Entity()
  private var lamps: [PointLight] = []
  private var environments: [Int: EnvironmentResource] = [:]
  private(set) var day = DayLight(hour: 14)
  private(set) var environment: EnvironmentResource?
  private var skyFor: Int?
  static let lampLimit = 6

  init() {
    root.addChild(sun); root.addChild(sky)
    for _ in 0..<Self.lampLimit { let l = PointLight(); l.isEnabled = false; root.addChild(l); lamps.append(l) }
  }
  /// `radius` covers the home, so shadow detail does not depend on the zoom.
  func set(hour: Double, center: F3, radius: Float, walking: Bool) {
    day = DayLight(hour: hour)
    sun.light.color = NSColor(day.sunColor); sun.light.intensity = day.sunPower * (walking ? 1.5 : 1)
    var s = DirectionalLightComponent.Shadow(maximumDistance: 60, depthBias: 1.5)
    s.shadowProjection = .fixed(zNear: 0.5, zFar: radius * 4 + 20, orthographicScale: radius * 2)
    sun.shadow = s
    sun.look(at: center, from: center + day.sun * (radius * 2 + 8), relativeTo: nil)
    // Quarter hours are fine enough, and each map is kept.
    let key = Int((hour * 4).rounded())
    if let e = environments[key] { environment = e } else if let i = Self.equirect(day), let e = try? EnvironmentResource(equirectangular: i) {
      if environments.count > 24 { environments = [:] }
      environments[key] = e; environment = e
    }
    sky.isEnabled = walking
    if walking, skyFor != key { skyFor = key; buildSky(center) }
  }
  /// Nearest lamps to the point of interest win when there are more than the budget allows.
  func light(_ bulbs: [(at: F3, color: RGB, size: Float)], near p: F3) {
    let chosen = day.lampsOn ? bulbs.sorted { simd_distance_squared($0.at, p) < simd_distance_squared($1.at, p) }.prefix(Self.lampLimit) : []
    for (i, l) in lamps.enumerated() {
      l.isEnabled = i < chosen.count
      guard i < chosen.count else { continue }
      let b = chosen[i]
      l.position = b.at
      l.light.color = NSColor(b.color.mixed(with: RGB(1, 0.76, 0.48), 0.6))
      l.light.intensity = 16000 * b.size; l.light.attenuationRadius = 8; l.light.attenuationFalloffExponent = 1.35
    }
  }
  static func gradient(_ w: Int, _ h: Int, _ stops: [(RGB, CGFloat)]) -> CGContext? {
    guard let s = CGColorSpace(name: CGColorSpace.sRGB),
          let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: s, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let g = CGGradient(colorsSpace: s, colors: stops.map { CGColor(srgbRed: $0.0.r, green: $0.0.g, blue: $0.0.b, alpha: 1) } as CFArray, locations: stops.map(\.1)) else { return nil }
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
    return c
  }
  /// Image for ambient light: warm from below, sky from above, brighter on the sun's side so that forms read.
  static func equirect(_ d: DayLight) -> CGImage? {
    let w = 256, h = 128
    guard let c = gradient(w, h, [(d.bounce, 0), (d.bounce.mixed(with: d.horizon, 0.5), 0.42), (d.horizon, 0.55), (d.top, 1)]) else { return nil }
    let u = 0.5 + atan2(Double(d.sun.x), Double(-d.sun.z)) / (2 * .pi), x = u * Double(w), y = Double(h) * 0.68
    if let s = c.colorSpace, let g = CGGradient(colorsSpace: s, colors: [CGColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 0.85), CGColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 0)] as CFArray, locations: [0, 1]) {
      for o in [-w, 0, w] { let p = CGPoint(x: x + Double(o), y: y); c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: 64, options: []) }
    }
    return c.makeImage()
  }
  private func buildSky(_ center: F3) {
    for c in Array(sky.children) { c.removeFromParent() }
    let s = day.sky
    guard let i = Self.gradient(8, 256, [(s.ground, 0), (s.ground, 0.485), (s.horizon, 0.5), (s.top, 0.75), (s.top, 1)])?.makeImage(),
          let t = try? TextureResource(image: i, options: .init(semantic: .color)) else { return }
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: .white, texture: .init(t)); m.faceCulling = .front
    let dome = ModelEntity(mesh: .generateSphere(radius: 60), materials: [m])
    dome.components.set(DynamicLightShadowComponent(castsShadow: false)); dome.position = [center.x, 1.5, center.z]
    sky.addChild(dome)
  }
}
extension LightRig {
  /// Soft three-quarter key light for catalog pictures.
  func studio(radius: Float, center: F3) {
    set(hour: 11.5, center: center, radius: radius, walking: false)
    sun.light.intensity = 2600
    sun.look(at: center, from: center + simd_normalize([-0.7, 1.3, 0.8]) * (radius * 2 + 2), relativeTo: nil)
  }
}
