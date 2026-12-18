import DesignCore
import Foundation

public enum PlanTemplates {
  /// Rectangle or L-shape with centreline size in metres, one door and one window.
  public static func room(width: Double, depth: Double, lShaped: Bool, name: String, kind: RoomKind) -> FloorPlan {
    room(width: width, depth: depth, notch: lShaped ? [width * 0.4, depth * 0.4] : nil, name: name, kind: kind)
  }
  /// `notch` is the size cut from the far right corner for an L-shape. All sizes are to wall centres.
  public static func room(width: Double, depth: Double, notch: Vec2?, name: String, kind: RoomKind, thickness: Double = 0.12, height: Double = 2.6) -> FloorPlan {
    let w = max(0.8, width.isFinite ? width : 4), d = max(0.8, depth.isFinite ? depth : 4)
    var loop: [Vec2] = [[0, 0], [w, 0], [w, d], [0, d]]
    if let n = notch {
      let x = min(w - 0.4, max(0.4, n.x)), y = min(d - 0.4, max(0.4, n.y))
      loop = [[0, 0], [w - x, 0], [w - x, y], [w, y], [w, d], [0, d]]
    }
    var plan = FloorPlan()
    PlanEdits.addWalls(&plan, loop + [loop[0]], thickness: thickness, height: height)
    // Window at the back, door at the front left.
    add(&plan, .window, at: [(loop[0].x + loop[1].x) / 2, 0], width: min(1.5, (loop[1].x - loop[0].x) * 0.5))
    add(&plan, .door, at: [0.75, d], into: [0.75, d / 2])
    if !plan.rooms.isEmpty { plan.rooms[0].name = name; plan.rooms[0].kind = kind }
    return plan
  }

  /// A realistic one-bedroom apartment: living, kitchen, bedroom, bathroom, hallway, office nook.
  public static func sampleApartment() -> FloorPlan {
    var p = FloorPlan()
    let w = 9.6, d = 6.6, mid = 2.6, outer = 0.2, inner = 0.12
    PlanEdits.addWalls(&p, [[0, 0], [w, 0], [w, d], [0, d], [0, 0]], thickness: outer)
    PlanEdits.addWalls(&p, [[0, mid], [w, mid]], thickness: inner)
    PlanEdits.addWalls(&p, [[5.6, 0], [5.6, d]], thickness: inner)
    PlanEdits.addWalls(&p, [[3.2, 0], [3.2, mid]], thickness: inner)
    PlanEdits.addWalls(&p, [[7.6, 0], [7.6, mid]], thickness: inner)

    add(&p, .door, at: [4.4, 0], width: 0.91, into: [4.4, 1], hinge: [3.9, 0])      // front door
    add(&p, .passage, at: [4.4, mid], width: 1.3, height: 2.2)                        // hall to living
    add(&p, .passage, at: [1.9, mid], width: 1.5, height: 2.2)                        // kitchen to living
    add(&p, .door, at: [5.6, 1.9], width: 0.76, into: [6, 1.9], hinge: [5.6, 2.3])  // bathroom
    add(&p, .door, at: [5.6, 3.3], into: [6, 3.3], hinge: [5.6, 2.9])               // bedroom
    add(&p, .passage, at: [8.6, mid], width: 1.2, height: 2.2)                        // bedroom to office

    add(&p, .window, at: [1.6, 0], width: 1.2, height: 1.05, sill: 1.1)
    add(&p, .window, at: [6.6, 0], width: 0.7, height: 0.7, sill: 1.5)
    add(&p, .window, at: [w, 1.3], width: 1.2)
    add(&p, .window, at: [2.8, d], width: 2.4, height: 1.6, sill: 0.6)
    add(&p, .window, at: [0, 4.6], width: 1.4)
    add(&p, .window, at: [7.6, d], width: 1.8, height: 1.4, sill: 0.8)

    for (at, name, kind) in [([1.6, 1.3], "Kitchen", .kitchen), ([4.4, 1.3], "Hallway", .hallway), ([6.6, 1.3], "Bathroom", .bathroom),
                             ([8.6, 1.3], "Office nook", .office), ([2.8, 4.6], "Living room", .living), ([7.6, 4.6], "Bedroom", .bedroom)] as [(Vec2, String, RoomKind)] {
      if let r = p.room(at: at), let i = p.rooms.firstIndex(where: { $0.id == r.id }) { p.rooms[i].name = name; p.rooms[i].kind = kind }
    }
    return p
  }

  /// Adds an opening at a plan point. `into` is a point on the side the door swings to; `hinge` is near the hinged end.
  private static func add(_ p: inout FloorPlan, _ kind: Opening.Kind, at: Vec2, width: Double? = nil, height: Double? = nil, sill: Double? = nil, into: Vec2? = nil, hinge: Vec2? = nil) {
    guard let hit = PlanSnap.nearestWall(p, to: at, within: 0.1) else { return }
    var o = Opening(wall: hit.segment.id, kind: kind, offset: hit.offset, width: width, height: height, sill: sill)
    if let into { o.swing = hit.segment.side(of: into) }
    if let hinge, let h = PlanSnap.nearestWall(p, to: hinge, within: 0.1) { o.hingeAtStart = h.offset < hit.offset }
    PlanEdits.setOpening(&p, o)
  }
}
