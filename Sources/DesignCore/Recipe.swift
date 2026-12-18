import Foundation

/// A shape described as a list of simple parts, so it can be written by Claude from photos and built by GeometryKit.
/// Nothing in it can run: it is numbers and names, checked by `problems`. Lengths are in centimetres, angles in degrees.
/// Axes: +x is the viewer's right when facing the item, +y is up, +z points out of its front.
public struct Recipe: Hashable, Codable, Sendable {
  public enum Shape: String, Codable, Sendable, CaseIterable { case box, soft, cylinder, ball, lathe, tube, extrude, loft, panel, foliage }
  public struct Part: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var shape: Shape
    /// Key into the asset's finishes.
    public var material: String
    /// Centre of box, soft, cylinder, ball, extrude, panel and foliage; origin of lathe, loft and tube.
    public var at: Vec3 = .zero
    public var size: Vec3?
    /// Turns about x, then y, then z, around `at`.
    public var turn: Vec3?
    /// Edge radius.
    public var round: Double?
    /// How far stuffing swells each pair of faces.
    public var puff: Double?
    /// Width and depth of the top as a share of the bottom.
    public var taper: Vec2?
    /// Curves a wide part around a vertical axis; positive brings its ends forward.
    public var bend: Double?
    /// Raises the middle of the top edge, as on an arched or camel back.
    public var crown: Double?
    /// Soft: button spacing (across, along) of deep buttoning on its broad face, and how it is laid out.
    public var tuft: Vec2?, tuftDepth: Double?, tuftStyle: String?
    /// Lathe: (radius, height), from the bottom up.
    public var profile: [Vec2]?
    /// Lathe: "top" or "both" makes it hollow with walls `wall` thick.
    public var open: String?
    public var wall: Double?
    public var ribs: Int?, ribDepth: Double?
    /// Sides of a lathe or cylinder, for facets.
    public var sides: Int?
    public var path: [Vec3]?
    /// Tube radii, spread evenly along the path.
    public var radius: [Double]?
    public var flat: Double?
    public var closed: Bool?
    public var smooth: Bool?
    /// Extrude: points in the plane seen from `plane`.
    public var outline: [Vec2]?
    public var plane: String?
    public var depth: Double?
    /// Loft: [height, width, depth, x, z, roundness 0...1], from the bottom up. The last three may be left out.
    public var sections: [[Double]]?
    public var count: Int?
    public var leaf: Vec2?
    /// "x" repeats the part on the other side, "z" front to back, "xz" both.
    public var mirror: String?
    public var copies: Int?, step: Vec3?, spin: Double?
    /// Other things can stand on top.
    public var rest: Bool?
    public init(id: String, shape: Shape, material: String, at: Vec3 = .zero, size: Vec3? = nil) { self.id = id; self.shape = shape; self.material = material; self.at = at; self.size = size }
  }
  public var parts: [Part]
  /// What each material is called, such as "Seat fabric".
  public var titles: [String: String]
  /// A finished shape made in Blender, as a file in the vault. When set, `parts` is not used.
  public var mesh: String?
  /// The Blender script that made `mesh`, kept so the item can be changed later. Nook never runs it outside the boxed-in Blender.
  public var script: String?
  public init(parts: [Part] = [], titles: [String: String] = [:], mesh: String? = nil, script: String? = nil) { self.parts = parts; self.titles = titles; self.mesh = mesh; self.script = script }

  public static let maxParts = 160, maxPieces = 900

  /// What is wrong with one part, in words its author can act on.
  public static func problem(_ p: Part) -> String? {
    func bad(_ v: [Double], _ limit: Double = 1500) -> Bool { v.contains { !$0.isFinite || abs($0) > limit } }
    func v(_ a: Vec3?) -> [Double] { a.map { [$0.x, $0.y, $0.z] } ?? [] }
    let single: [Double?] = [p.round, p.puff, p.bend, p.wall, p.ribDepth, p.flat, p.depth, p.spin, p.crown, p.tuftDepth]
    var all: [Double] = single.compactMap { $0 }
    for a in [p.at, p.size, p.turn, p.step] { all += v(a) }
    for q in (p.profile ?? []) + (p.outline ?? []) { all += [q.x, q.y] }
    for q in p.path ?? [] { all += v(q) }
    all += p.radius ?? []
    for q in p.sections ?? [] { all += q }
    if let t = p.taper { all += [t.x, t.y] }; if let l = p.leaf { all += [l.x, l.y] }; if let l = p.tuft { all += [l.x, l.y] }
    if bad(all) { return "a number is missing, not finite or over 1500" }
    if (p.copies ?? 1) < 1 || (p.copies ?? 1) > 80 { return "copies must be 1 to 80" }
    if [p.profile?.count, p.outline?.count, p.path?.count, p.sections?.count].contains(where: { ($0 ?? 0) > 120 }) { return "use at most 120 points" }
    switch p.shape {
    case .box, .soft, .cylinder, .ball, .panel, .foliage:
      guard let s = p.size else { return "\(p.shape.rawValue) needs size [width, height, depth]" }
      if s.x <= 0 || s.y <= 0 || s.z < 0 || s.z == 0 && p.shape != .panel { return "size must be above zero" }
    case .lathe: if (p.profile?.count ?? 0) < 2 { return "lathe needs a profile of at least 2 [radius, height] points" }
    case .tube: if (p.path?.count ?? 0) < 2 || p.radius?.isEmpty ?? true { return "tube needs a path of at least 2 points and a radius" }
    case .extrude: if (p.outline?.count ?? 0) < 3 || (p.depth ?? 0) <= 0 { return "extrude needs an outline of at least 3 points and a depth" }
    case .loft: if (p.sections?.count ?? 0) < 2 || p.sections!.contains(where: { $0.count < 3 }) { return "loft needs at least 2 sections of [height, width, depth, ...]" }
    }
    return nil
  }
  /// How many separate pieces mirroring and copying make.
  public static func pieces(_ p: Part) -> Int { (p.mirror == "xz" ? 4 : p.mirror == nil ? 1 : 2) * max(1, p.copies ?? 1) }
}
