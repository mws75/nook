import Foundation
import simd

public struct Corner: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var position: Vec2
  public init(id: UUID = UUID(), _ position: Vec2) { self.id = id; self.position = position }
}

/// Side A has normal (d.y, -d.x) where d is the unit direction start -> end. Side B is the opposite.
public enum WallSide: String, Codable, Sendable, CaseIterable { case a, b }

public struct Wall: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var start: UUID, end: UUID
  public var thickness: Double
  public var height: Double
  public init(id: UUID = UUID(), start: UUID, end: UUID, thickness: Double = 0.12, height: Double = 2.6) {
    self.id = id; self.start = start; self.end = end; self.thickness = thickness; self.height = height
  }
}

public struct Opening: Hashable, Codable, Sendable, Identifiable {
  public enum Kind: String, Codable, Sendable, CaseIterable { case door, frenchDoor, slidingDoor, window, passage }
  public var id = UUID()
  public var wall: UUID
  public var kind: Kind
  /// Distance from the wall's start corner to the opening's centre.
  public var offset: Double
  public var width: Double
  public var height: Double
  /// Height of the bottom edge above the floor. 0 for doors.
  public var sill: Double
  /// Door hinge is at the end nearer the wall's start.
  public var hingeAtStart: Bool
  /// Side the door leaf swings into.
  public var swing: WallSide
  public init(wall: UUID, kind: Kind, offset: Double, width: Double? = nil, height: Double? = nil, sill: Double? = nil,
              hingeAtStart: Bool = true, swing: WallSide = .a) {
    self.wall = wall; self.kind = kind; self.offset = offset
    self.width = width ?? (kind == .window ? 1.2 : kind == .slidingDoor ? 1.6 : kind == .frenchDoor ? 1.52 : 0.81)
    self.height = height ?? (kind == .window ? 1.2 : 2.03)
    self.sill = sill ?? (kind == .window ? 0.9 : 0)
    self.hingeAtStart = hingeAtStart; self.swing = swing
  }
  /// How far a door reaches into the room on its swing side. Nil for openings that do not swing. French doors are a pair, each half as wide.
  public var reach: Double? { switch kind { case .door: width; case .frenchDoor: width / 2; default: nil } }
}

public enum RoomKind: String, Codable, Sendable, CaseIterable {
  case living, bedroom, dining, kitchen, bathroom, office, hallway, closet, other
}

/// A closed wall loop. The loop is derived; name, kind and id persist while the loop is recognisably the same.
public struct Room: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var kind: RoomKind
  /// Corner ids in order around the wall centrelines.
  public var corners: [UUID]
  public init(id: UUID = UUID(), name: String, kind: RoomKind, corners: [UUID]) { self.id = id; self.name = name; self.kind = kind; self.corners = corners }
}

/// The traced image beneath the plan.
public struct Underlay: Hashable, Codable, Sendable {
  public var file: String
  public var pixelSize: Vec2
  /// Plan position of the image's top-left pixel.
  public var origin: Vec2
  public var metresPerPixel: Double
  /// Radians, same convention as items, about `origin`.
  public var rotation: Double
  public var opacity: Double
  /// False until the user has set the scale from a known length.
  public var calibrated: Bool
  public init(file: String, pixelSize: Vec2, origin: Vec2 = .zero, metresPerPixel: Double, rotation: Double = 0, opacity: Double = 0.6, calibrated: Bool = false) {
    self.file = file; self.pixelSize = pixelSize; self.origin = origin; self.metresPerPixel = metresPerPixel
    self.rotation = rotation; self.opacity = opacity; self.calibrated = calibrated
  }
  public func planPoint(pixel p: Vec2) -> Vec2 { origin + Geo.rotate(p * metresPerPixel, rotation) }
  public func pixel(planPoint p: Vec2) -> Vec2 { Geo.rotate(p - origin, -rotation) / metresPerPixel }
}

public struct FloorPlan: Hashable, Codable, Sendable {
  public var corners: [Corner] = []
  public var walls: [Wall] = []
  public var openings: [Opening] = []
  public var rooms: [Room] = []
  public var underlay: Underlay?
  public init() {}

  public func corner(_ id: UUID) -> Vec2? { corners.first { $0.id == id }?.position }
  public func wall(_ id: UUID) -> Wall? { walls.first { $0.id == id } }
  public func room(_ id: UUID) -> Room? { rooms.first { $0.id == id } }
  public func openings(on wall: UUID) -> [Opening] { openings.filter { $0.wall == wall } }
  public func segment(_ w: Wall) -> WallSegment? {
    guard let a = corner(w.start), let b = corner(w.end), simd_distance(a, b) > 1e-6 else { return nil }
    return WallSegment(id: w.id, a: a, b: b, thickness: w.thickness, height: w.height)
  }
  public var segments: [WallSegment] {
    let p = Dictionary(corners.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
    return walls.compactMap { w in
      guard let a = p[w.start], let b = p[w.end], simd_distance(a, b) > 1e-6 else { return nil }
      return WallSegment(id: w.id, a: a, b: b, thickness: w.thickness, height: w.height)
    }
  }
  /// Centreline polygon.
  public func polygon(_ r: Room) -> [Vec2] { r.corners.compactMap(corner) }
  public func room(at p: Vec2) -> Room? { rooms.first { Geo.contains(polygon($0), p) } }
  public var bounds: (min: Vec2, max: Vec2)? {
    guard let f = corners.first?.position else { return nil }
    return corners.reduce((f, f)) { (simd_min($0.0, $1.position), simd_max($0.1, $1.position)) }
  }
}

/// A wall with its endpoints resolved.
public struct WallSegment: Hashable, Sendable, Identifiable {
  public var id: UUID, a: Vec2, b: Vec2, thickness: Double, height: Double
  public init(id: UUID, a: Vec2, b: Vec2, thickness: Double, height: Double) { self.id = id; self.a = a; self.b = b; self.thickness = thickness; self.height = height }
  public var length: Double { simd_distance(a, b) }
  public var direction: Vec2 { simd_normalize(b - a) }
  public func normal(_ s: WallSide) -> Vec2 { let d = direction; return s == .a ? Vec2(d.y, -d.x) : Vec2(-d.y, d.x) }
  public func side(of p: Vec2) -> WallSide { simd_dot(p - a, normal(.a)) >= 0 ? .a : .b }
  public func point(at offset: Double) -> Vec2 { a + direction * offset }
  public var footprint: Footprint {
    Footprint(center: (a + b) / 2, half: [length / 2, thickness / 2], rotation: atan2(-direction.y, direction.x))
  }
}
