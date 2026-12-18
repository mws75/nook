import DesignCore
import Foundation
@testable import RenderKit

/// Two rooms, 5 x 4 m and 4 x 4 m, with a door between them and a window in the back wall.
func twoRooms() -> (project: Project, back: UUID, middle: UUID) {
  var p = Project(name: "Test"), plan = FloorPlan()
  func corner(_ x: Double, _ y: Double) -> UUID { let c = Corner([x, y]); plan.corners.append(c); return c.id }
  func wall(_ a: UUID, _ b: UUID) -> UUID { let w = Wall(start: a, end: b); plan.walls.append(w); return w.id }
  let a = corner(0, 0), b = corner(5, 0), c = corner(9, 0), d = corner(9, 4), e = corner(5, 4), f = corner(0, 4)
  let back = wall(a, b), _ = wall(b, c), _ = wall(c, d), _ = wall(d, e), _ = wall(e, f), _ = wall(f, a), middle = wall(b, e)
  plan.openings = [Opening(wall: back, kind: .window, offset: 2.5, width: 1.6, height: 1.2, sill: 0.9), Opening(wall: middle, kind: .door, offset: 2, width: 0.9)]
  plan.rooms = [Room(name: "Living", kind: .living, corners: [a, b, e, f]), Room(name: "Bedroom", kind: .bedroom, corners: [b, c, d, e])]
  p.plan = plan
  return (p, back, middle)
}
func thing(_ name: String, _ size: Vec3, _ support: Support = .floor, kind: MaterialKind = .fabric) -> Asset {
  Asset(name: name, category: .decor, source: .parametric(type: "test_" + name, options: [:]), size: size, support: support, finishes: ["body": Finish(RGB("#7C8F7A"), kind)])
}
extension StudioServices {
  /// Follows the pointer exactly and rests things on whatever is under it.
  static let plain = StudioServices(resolve: { q, _, items in
    var i = q.item; i.position = q.target; i.parent = nil
    if i.asset.support == .surface { i.elevation = 0; if let on = items.first(where: { $0.id == q.surfaceItem }) { i.parent = on.id; i.elevation = on.elevation + on.asset.size.y } }
    if i.asset.support == .wall, let e = q.elevation { i.elevation = e }
    return DragResult(item: i)
  }, issues: { _, _ in [] })
}
@MainActor final class Studio {
  let session: ProjectSession, workspace = Workspace(), c: StudioController
  var time = 0.0
  init(_ p: Project) {
    session = ProjectSession(project: p, url: FileManager.default.temporaryDirectory.appending(path: "nook-test-\(UUID().uuidString).nook"))
    c = StudioController(session: session, workspace: workspace, services: .plain)
    c.reduceMotion = true
    c.resize(CGSize(width: 1000, height: 700)); _ = c.step(0.016)
  }
  var items: [PlacedItem] { session.project.design.items }
  func at(_ p: Vec2, _ y: Double = 0) -> CGPoint { c.camera.project([Float(p.x), Float(y), Float(p.y)], c.size) ?? .zero }
  func move(_ p: CGPoint, _ m: InputModifiers = []) { time += 0.016; c.pointerMoved(p, m, time: time) }
  func down(_ p: CGPoint, _ m: InputModifiers = [], clicks: Int = 1) { time += 0.016; c.pointerDown(p, m, clicks: clicks, time: time) }
  func up(_ p: CGPoint, _ m: InputModifiers = []) { time += 0.016; c.pointerUp(p, m, time: time) }
  func click(_ p: CGPoint, _ m: InputModifiers = []) { down(p, m); up(p, m); _ = c.step(0.016) }
  func drag(_ a: CGPoint, _ b: CGPoint, _ m: InputModifiers = [], release: Bool = true) {
    down(a, m)
    for k in 1...10 { time += 0.016; let f = CGFloat(k) / 10; c.pointerDragged(CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), m, time: time); _ = c.step(0.016) }
    if release { up(b, m) }
    _ = c.step(0.016)
  }
}
