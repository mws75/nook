import Foundation

public enum DesignStyle: String, Codable, Sendable, CaseIterable {
  case modern, minimalist, scandinavian, midCentury, industrial, bohemian, traditional, farmhouse, japandi, coastal, maximalist, eclectic
}

/// One saved look for the plan: furniture and finishes. The walls live in the project, not here.
public struct Design: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var items: [PlacedItem] = []
  /// Key from `wallKey`.
  public var wallFinishes: [String: Finish] = [:]
  /// Keys are room id strings.
  public var floorFinishes: [String: Finish] = [:]
  public var palette: Palette?
  public var style: DesignStyle?
  /// 0...24.
  public var timeOfDay: Double = 14
  public init(name: String) { self.name = name }

  public static func wallKey(_ wall: UUID, _ side: WallSide) -> String { "\(wall.uuidString):\(side.rawValue)" }
  public static let defaultWall = Finish(RGB("#F1EDE6"), .paint)
  public static let defaultFloor = Finish(RGB("#C19A6B"), .wood)
  public func wallFinish(_ wall: UUID, _ side: WallSide) -> Finish { wallFinishes[Self.wallKey(wall, side)] ?? Self.defaultWall }
  public func floorFinish(_ room: UUID) -> Finish { floorFinishes[room.uuidString] ?? Self.defaultFloor }
  /// What a saved floor plan takes along.
  public var fixtures: [PlacedItem] { items.filter(\.asset.isFixture).map { var i = $0; i.parent = nil; i.builtIn = true; return i } }
  /// Swaps the fixtures for those of a saved plan. Furniture stays.
  public mutating func useFixtures(_ new: [PlacedItem]) {
    let gone = Set(fixtures.map(\.id))
    items.removeAll { gone.contains($0.id) }
    for i in items.indices { if let p = items[i].parent, gone.contains(p) { items[i].parent = nil; items[i].elevation = 0 } }
    items += new.map { var i = $0; i.id = UUID(); return i }
  }
  public func item(_ id: UUID) -> PlacedItem? { items.first { $0.id == id } }
  /// Everything resting on `id`, directly or not.
  public func descendants(of id: UUID) -> [PlacedItem] {
    var found: [PlacedItem] = [], seen: Set<UUID> = [id], queue = [id]
    while let p = queue.popLast() {
      for i in items where i.parent == p && seen.insert(i.id).inserted { found.append(i); queue.append(i.id) }
    }
    return found
  }
}

public struct BoardImage: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var file: String
  public var pixelSize: Vec2
  public var note: String
  public var source: String?
  public init(file: String, pixelSize: Vec2, note: String = "", source: String? = nil) { self.file = file; self.pixelSize = pixelSize; self.note = note; self.source = source }
}
public struct RoomPhoto: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var image: BoardImage
  public var room: UUID?
  public init(image: BoardImage, room: UUID? = nil) { self.image = image; self.room = room }
}
public struct Moodboard: Hashable, Codable, Sendable {
  public var images: [BoardImage] = []
  /// Saved links with no image, such as a Pinterest page.
  public var links: [String] = []
  public var palette: Palette?
  public var style: DesignStyle?
  public init() {}
}

public struct Project: Hashable, Codable, Sendable, Identifiable {
  public static let currentFormat = 1
  public var format = Project.currentFormat
  public var id = UUID()
  public var name: String
  public var units: UnitSystem = .imperial
  public var plan = FloorPlan()
  public var designs: [Design]
  public var activeDesign: UUID
  public var moodboard = Moodboard()
  public var photos: [RoomPhoto] = []
  public var created = Date()
  public var modified = Date()

  public init(name: String) {
    let d = Design(name: "My design")
    self.name = name; designs = [d]; activeDesign = d.id
  }
  /// The design being edited. There is always at least one.
  public var design: Design {
    get { designs.first { $0.id == activeDesign } ?? designs[0] }
    set { designs[designs.firstIndex { $0.id == activeDesign } ?? 0] = newValue }
  }
}

/// A furnished room saved for reuse. Items are relative to the middle of the room's bounds, with its longest wall level.
public struct StyledRoom: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var kind: RoomKind
  public var items: [PlacedItem]
  public var wall: Finish?
  public var floor: Finish?
  public var size: Vec2
  public init(name: String, kind: RoomKind, items: [PlacedItem], wall: Finish?, floor: Finish?, size: Vec2) {
    self.name = name; self.kind = kind; self.items = items; self.wall = wall; self.floor = floor; self.size = size
  }
}
public struct SavedPlan: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var plan: FloorPlan
  /// Counters, showers, appliances and the like. Missing in older files.
  public var fixtures: [PlacedItem]?
  public init(name: String, plan: FloorPlan, fixtures: [PlacedItem] = []) { self.name = name; self.plan = plan; self.fixtures = fixtures.isEmpty ? nil : fixtures }
  public init(name: String, project p: Project) { self.init(name: name, plan: p.plan, fixtures: p.design.fixtures) }
}

/// Shared across projects.
public struct Library: Hashable, Codable, Sendable {
  public var format = 1
  public var assets: [Asset] = []
  public var palettes: [Palette] = []
  public var finishes: [Finish] = []
  public var plans: [SavedPlan] = []
  public var rooms: [StyledRoom] = []
  /// Asset ids, built-in or saved.
  public var favourites: Set<UUID> = []
  public var recents: [UUID] = []
  public init() {}
}
