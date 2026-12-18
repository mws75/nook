import DesignCore

/// What sort of thing is being made, chosen by the person so Nook can ask for the measurements that matter for it.
public enum ObjectKind: String, CaseIterable, Sendable, Identifiable {
  case chair, sofa, table, desk, bed, shelf, cabinet, lamp, rug, plant, wallArt, other
  public var id: String { rawValue }
  /// One thing to measure. `axis` (0 width, 1 height, 2 depth) marks the outside sizes Nook matches exactly; the rest are told to Claude.
  public struct Field: Identifiable, Sendable, Equatable { public var key: String, label: String, axis: Int? = nil, count = false; public var id: String { key } }
  public var title: String {
    switch self {
    case .chair: "Chair or stool"; case .sofa: "Sofa or couch"; case .table: "Table"; case .desk: "Desk"; case .bed: "Bed"; case .shelf: "Shelf or bookcase"
    case .cabinet: "Cabinet or dresser"; case .lamp: "Lamp"; case .rug: "Rug"; case .plant: "Plant"; case .wallArt: "Wall art or mirror"; case .other: "Something else"
    }
  }
  /// How Claude is told.
  var words: String {
    switch self {
    case .chair: "a chair or stool"; case .sofa: "a sofa"; case .table: "a table"; case .desk: "a desk"; case .bed: "a bed"; case .shelf: "a shelf unit or bookcase"
    case .cabinet: "a cabinet or dresser"; case .lamp: "a lamp"; case .rug: "a rug"; case .plant: "a plant in its pot"; case .wallArt: "something that hangs on a wall, such as art or a mirror"; case .other: ""
    }
  }
  public var category: AssetCategory? {
    switch self {
    case .chair, .sofa: .seating; case .table, .desk: .tables; case .bed: .beds; case .shelf, .cabinet: .storage; case .lamp: .lighting; case .rug: .rugs; case .plant: .plants; case .wallArt: .decor; case .other: nil
    }
  }
  public var fields: [Field] {
    let w = Field(key: "width", label: "Width", axis: 0), d = Field(key: "depth", label: "Depth", axis: 2), h = Field(key: "height", label: "Height", axis: 1)
    switch self {
    case .chair: return [w, d, h, Field(key: "seat height", label: "Seat height"), Field(key: "arm height", label: "Arm height")]
    case .sofa: return [w, d, h, Field(key: "seat height", label: "Seat height"), Field(key: "seat depth", label: "Seat depth"), Field(key: "arm height", label: "Arm height")]
    case .table: return [Field(key: "width", label: "Length", axis: 0), Field(key: "depth", label: "Width", axis: 2), h, Field(key: "top thickness", label: "Top thickness")]
    case .desk: return [w, d, h, Field(key: "top thickness", label: "Top thickness"), Field(key: "leg room height under the top", label: "Leg room height"), Field(key: "number of drawers", label: "Drawers", count: true)]
    case .bed: return [w, Field(key: "depth", label: "Length", axis: 2), Field(key: "height", label: "Headboard height", axis: 1), Field(key: "height of the top of the mattress", label: "Mattress top height")]
    case .shelf: return [w, d, h, Field(key: "number of shelves", label: "Shelves", count: true), Field(key: "depth of each shelf board", label: "Shelf depth"), Field(key: "gap between shelves", label: "Gap between shelves")]
    case .cabinet: return [w, d, h, Field(key: "number of drawers", label: "Drawers", count: true), Field(key: "number of doors", label: "Doors", count: true), Field(key: "leg height", label: "Leg height")]
    case .lamp: return [h, Field(key: "shade width", label: "Shade width"), Field(key: "shade height", label: "Shade height"), Field(key: "base width", label: "Base width")]
    case .rug: return [w, Field(key: "depth", label: "Length", axis: 2)]
    case .plant: return [h, Field(key: "pot width", label: "Pot width"), Field(key: "pot height", label: "Pot height")]
    case .wallArt: return [w, h, Field(key: "depth", label: "Thickness", axis: 2)]
    case .other: return [w, d, h]
    }
  }
}
