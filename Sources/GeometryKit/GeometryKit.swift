import DesignCore
import Foundation
import simd

/// One mesh per material channel. UVs are in metres. Triangles wind counter-clockwise seen from outside.
///
/// UV direction: wood grain and weave run along u, which follows the longest side of each board. Surfaces that can
/// carry one picture ("picture" on art, "body" on rugs) start at u = v = 0 in the lower left, with v pointing up the picture.
public struct MeshPart: Sendable {
  public var channel: String
  public var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], indices: [UInt32] = []
  public init(channel: String) { self.channel = channel }
}

/// Channel names used by furniture. Every type has `body`: the surface that sets its overall colour.
public enum Channel {
  public static let body = "body"
  public static let legs = "legs"
  /// Handles, knobs, taps and other small metalwork.
  public static let hardware = "hardware"
  /// Throw cushions, blankets, bins: the small pop of colour.
  public static let accent = "accent"
  /// Seat pad of a wooden or metal chair or bench.
  public static let seat = "seat"
  /// Duvet or bedspread.
  public static let bedding = "bedding"
  /// Mattress, sheets and pillows.
  public static let linen = "linen"
  /// Worktop or tabletop when it differs from the body.
  public static let top = "top"
  public static let shade = "shade"
  /// Light-emitting surface. Its bounds tell the renderer where the lamp is.
  public static let glow = "glow"
  public static let glass = "glass"
  public static let mirror = "mirror"
  public static let screen = "screen"
  public static let leaves = "leaves"
  public static let soil = "soil"
  /// The image on framed art.
  public static let picture = "picture"
  public static let mat = "mat"
  public static let border = "border"
  public static let books = "books"
  public static let paper = "paper"
  /// A further bright colour, on toys and the like.
  public static let second = "second"
  public static let skin = "skin"
  public static let hair = "hair"
  /// Painted parts of a doll's face.
  public static let makeup = "makeup"
  public static let eyes = "eyes"
  public static let eyeWhite = "eyeWhite"
  public static let lashes = "lashes"
}

public enum FurnitureBuilder {
  /// Item space: origin at the footprint centre on the base, +y up, +z front. Fits inside asset.size exactly.
  public static func build(_ asset: Asset) -> [MeshPart] {
    if case .recipe(let r) = asset.source { var m = RecipeBuilder.made(r).model; m.fit(V3(asset.size.sane)); return m.parts }
    guard case .parametric(let type, let options) = asset.source else { return [] }
    let size = asset.size.sane
    // Far outside the asset's own limits, build at the nearest sensible size and stretch. Keeps part counts bounded.
    let near = simd_clamp(size, (asset.minSize * 0.6).sane, simd_max(asset.minSize * 0.6, asset.maxSize * 1.6).sane)
    var m = model(Spec(type: type, options: options, size: V3(near)))
    m.fit(V3(size))
    return m.parts
  }
  /// Cheap; called often while dragging.
  public static func shape(_ asset: Asset) -> ItemShape {
    if case .recipe(let r) = asset.source { return RecipeBuilder.made(r).shape(V3(asset.size.sane)) }
    guard case .parametric(let type, let options) = asset.source else { return .bounding(asset) }
    return shape(Spec(type: type, options: options, size: V3(asset.size.sane)))
  }
}

extension Vec3 {
  /// Guards the builders against zero, negative and non-finite sizes.
  var sane: Vec3 {
    func f(_ v: Double) -> Double { v.isFinite ? Swift.min(50, Swift.max(0.002, v)) : 0.1 }
    return [f(x), f(y), f(z)]
  }
}
