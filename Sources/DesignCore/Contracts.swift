import CoreGraphics
import Foundation

// Types passed between modules. Implementations live in the module named in each comment.

// MARK: LayoutKit - dragging

public struct DragQuery: Sendable {
  public var item: PlacedItem
  /// Raw wanted centre, already corrected for the grab offset.
  public var target: Vec2
  /// Item directly under the pointer, if any, and whether the pointer is on one of its upward surfaces.
  public var surfaceItem: UUID?
  /// Wall directly under the pointer, for wall-mounted items.
  public var wall: (id: UUID, side: WallSide)?
  /// Wanted base height for wall-mounted items.
  public var elevation: Double?
  /// World metres per screen point at the item, used to size snap distances.
  public var metresPerPoint: Double
  public var snapping: Bool
  public var grid: Double?
  /// False once the user has rotated by hand during this carry.
  public var autoRotate: Bool
  /// Screen points per second.
  public var pointerSpeed: Double
  /// Snaps from the previous result, for hysteresis.
  public var active: [SnapGuide]
  public init(item: PlacedItem, target: Vec2, surfaceItem: UUID? = nil, wall: (id: UUID, side: WallSide)? = nil, elevation: Double? = nil,
              metresPerPoint: Double = 0.01, snapping: Bool = true, grid: Double? = nil, autoRotate: Bool = true, pointerSpeed: Double = 0, active: [SnapGuide] = []) {
    self.item = item; self.target = target; self.surfaceItem = surfaceItem; self.wall = wall; self.elevation = elevation
    self.metresPerPoint = metresPerPoint; self.snapping = snapping; self.grid = grid; self.autoRotate = autoRotate; self.pointerSpeed = pointerSpeed; self.active = active
  }
}
public struct SnapGuide: Hashable, Sendable {
  public enum Kind: String, Sendable { case wall, corner, edge, center, align, spacing, gap, grid }
  public var kind: Kind
  /// Guide line to draw on the plan.
  public var from: Vec2, to: Vec2
  public var key: String
  public init(kind: Kind, from: Vec2, to: Vec2, key: String) { self.kind = kind; self.from = from; self.to = to; self.key = key }
}
public struct DistanceLabel: Hashable, Sendable {
  public var from: Vec2, to: Vec2, metres: Double
  public init(from: Vec2, to: Vec2, metres: Double) { self.from = from; self.to = to; self.metres = metres }
}
public struct DragResult: Sendable {
  /// Position, rotation, elevation and parent resolved.
  public var item: PlacedItem
  public var guides: [SnapGuide]
  /// Up to four: nearest wall or item on each side.
  public var distances: [DistanceLabel]
  public var issues: [Issue]
  public init(item: PlacedItem, guides: [SnapGuide] = [], distances: [DistanceLabel] = [], issues: [Issue] = []) {
    self.item = item; self.guides = guides; self.distances = distances; self.issues = issues
  }
}

public struct Issue: Hashable, Sendable, Identifiable {
  public enum Kind: String, Sendable { case overlap, throughWall, outside, doorBlocked, tightWalkway, tightClearance, tooTall }
  public enum Severity: Int, Sendable, Comparable { case hint, warning, error
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue } }
  public var kind: Kind
  public var severity: Severity
  public var items: [UUID]
  /// Size of the overlap, or of the clearance actually available.
  public var amount: Double
  /// Recommended value, for clearances.
  public var wanted: Double?
  public var id: String { "\(kind.rawValue):\(items.map(\.uuidString).joined(separator: ","))" }
  public init(kind: Kind, severity: Severity, items: [UUID], amount: Double, wanted: Double? = nil) {
    self.kind = kind; self.severity = severity; self.items = items; self.amount = amount; self.wanted = wanted
  }
}

// MARK: LayoutKit - generate

public struct LayoutPreferences: Hashable, Codable, Sendable {
  /// 0...1 each; 0.5 is neutral.
  public var openness = 0.5
  public var symmetry = 0.5
  public var faceWindow = 0.5
  public init() {}
}
public struct LayoutRequest: Sendable {
  public var plan: FloorPlan
  public var room: UUID
  /// Assets to place. An asset repeated N times is placed N times. Order is importance, most important first.
  public var assets: [Asset]
  /// Items already in the room that must not move.
  public var fixed: [PlacedItem]
  public var preferences: LayoutPreferences
  public var seed: UInt64
  public var variants: Int
  public init(plan: FloorPlan, room: UUID, assets: [Asset], fixed: [PlacedItem] = [], preferences: LayoutPreferences = .init(), seed: UInt64 = 1, variants: Int = 4) {
    self.plan = plan; self.room = room; self.assets = assets; self.fixed = fixed; self.preferences = preferences; self.seed = seed; self.variants = variants
  }
}
public struct LayoutVariant: Sendable, Identifiable {
  public var id = UUID()
  public var items: [PlacedItem]
  public var unplaced: [(asset: Asset, reason: String)]
  /// Lower is better.
  public var cost: Double
  public init(items: [PlacedItem], unplaced: [(asset: Asset, reason: String)] = [], cost: Double) { self.items = items; self.unplaced = unplaced; self.cost = cost }
}

// MARK: InspirationKit

public struct PlanDraft: Sendable {
  public struct WallDraft: Hashable, Sendable { public var a: Vec2, b: Vec2, thickness: Double, confidence: Double
    public init(a: Vec2, b: Vec2, thickness: Double, confidence: Double) { self.a = a; self.b = b; self.thickness = thickness; self.confidence = confidence } }
  public struct OpeningDraft: Hashable, Sendable { public var wall: Int, kind: Opening.Kind, offset: Double, width: Double, hingeAtStart: Bool, swing: WallSide, confidence: Double
    public init(wall: Int, kind: Opening.Kind, offset: Double, width: Double, hingeAtStart: Bool = true, swing: WallSide = .a, confidence: Double) {
      self.wall = wall; self.kind = kind; self.offset = offset; self.width = width; self.hingeAtStart = hingeAtStart; self.swing = swing; self.confidence = confidence } }
  public struct RoomLabel: Hashable, Sendable { public var text: String, kind: RoomKind?, center: Vec2
    public init(text: String, kind: RoomKind?, center: Vec2) { self.text = text; self.kind = kind; self.center = center } }
  /// All lengths are in pixels of the ORIGINAL image. `opening.wall` indexes `walls`.
  public var walls: [WallDraft], openings: [OpeningDraft], labels: [RoomLabel]
  /// Only when several printed dimensions agree.
  public var metresPerPixel: Double?
  public init(walls: [WallDraft] = [], openings: [OpeningDraft] = [], labels: [RoomLabel] = [], metresPerPixel: Double? = nil) {
    self.walls = walls; self.openings = openings; self.labels = labels; self.metresPerPixel = metresPerPixel
  }
}
public struct StyleGuess: Sendable {
  public var style: DesignStyle, confidence: Double, reason: String, tags: [String]
  public init(style: DesignStyle, confidence: Double, reason: String, tags: [String]) { self.style = style; self.confidence = confidence; self.reason = reason; self.tags = tags }
}
