import DesignCore
import GeometryKit
import NookTheme
import SwiftUI

/// A top-down drawing of a design: one room, or the whole plan. Instant, and used whenever a 3D picture is not ready.
struct PlanPicture: View {
  let plan: FloorPlan, design: Design
  var room: UUID?
  var labels = false

  var body: some View {
    Canvas { g, size in
      let rings = plan.rooms.filter { room == nil || $0.id == room }.map { ($0, plan.polygon($0)) }, points = rings.flatMap(\.1)
      guard let first = points.first else { return }
      let lo = points.reduce(first, { Vec2(min($0.x, $1.x), min($0.y, $1.y)) }) - 0.3, hi = points.reduce(first, { Vec2(max($0.x, $1.x), max($0.y, $1.y)) }) + 0.3
      let s = min(size.width / (hi.x - lo.x), size.height / (hi.y - lo.y)), shift = CGPoint(x: (size.width - (hi.x - lo.x) * s) / 2, y: (size.height - (hi.y - lo.y) * s) / 2)
      func at(_ p: Vec2) -> CGPoint { CGPoint(x: (p.x - lo.x) * s + shift.x, y: (p.y - lo.y) * s + shift.y) }
      func path(_ p: [Vec2]) -> Path { var q = Path(); q.addLines(p.map(at)); q.closeSubpath(); return q }
      for (r, ring) in rings { g.fill(path(ring), with: .color(Color(design.floorFinish(r.id).color))) }
      let shown = design.items.filter { i in rings.contains { Geo.contains($0.1, i.position) } }
      func draw(_ i: PlacedItem) {
        let shape = FurnitureBuilder.shape(i.asset), round = ["coffee_table_round", "dining_table_round", "rug_round", "pouf", "floor_lamp", "table_lamp", "plant_small", "plant_medium", "plant_tree", "pendant", "chandelier", "ceiling_light", "vase", "vase_floor", "candles", "globe", "fruit_bowl", "basket", "smart_speaker"].contains(i.asset.type ?? "")
        let f = i.footprint
        var outlines = [f.corners]
        if ["sectional_l", "sofa_chaise", "desk_l"].contains(i.asset.type ?? "") {
          outlines = shape.boxes.filter { $0.max.y - $0.min.y > 0.1 || $0.max.y > 0.5 }.map { b in [Vec2(b.min.x, b.min.z), [b.max.x, b.min.z], [b.max.x, b.max.z], [b.min.x, b.max.z]].map { i.position + Geo.rotate($0, i.rotation) } }
        }
        let main = i.asset.finishes["body"] ?? i.asset.finishes.sorted { $0.key < $1.key }.first?.value, color = Color((i.asset.category == .beds ? i.asset.finishes["bedding"] : i.asset.category == .plants ? i.asset.finishes["leaves"] : main)?.color ?? RGB("#B8B2A8"))
        var paths = outlines.map(path)
        if round {
          let c = at(i.position), w = i.asset.size.x * s, h = i.asset.size.z * s
          paths = [Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)).applying(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: -i.rotation))]
        }
        if i.asset.support == .ceiling { for p in paths { g.stroke(p, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }; return }
        if i.asset.support == .floor { for p in paths { g.fill(p.offsetBy(dx: 0, dy: max(1, 0.03 * s)), with: .color(.black.opacity(0.18))) } }
        for p in paths { g.fill(p, with: .color(color)) }
        for p in paths { g.stroke(p, with: .color(.black.opacity(0.35)), lineWidth: 0.8) }
        let x = f.axes
        if i.asset.support == .floor, i.asset.category == .seating, i.asset.size.x > 0.4 { // The back rest shows which way it faces.
          let d = min(0.2, i.asset.size.z * 0.25), c = f.center - x.front * (f.half.y - d / 2)
          g.fill(path(Footprint(center: c, half: [f.half.x, d / 2], rotation: f.rotation).corners), with: .color(.black.opacity(0.22)))
        }
        if i.asset.category == .beds { // Pillows
          for k in i.asset.size.x > 1.25 ? [-0.5, 0.5] : [0.0] { g.fill(path(Footprint(center: f.center - x.front * (f.half.y - 0.32) + x.right * (k * f.half.x), half: [min(0.32, f.half.x * 0.42), 0.17], rotation: f.rotation).corners), with: .color(.white.opacity(0.9))) }
        }
        if labels, i.asset.support == .floor, min(i.asset.size.x, i.asset.size.z) * s > 34 {
          let dark = (main?.color.oklab.x ?? 0.6) < 0.62
          let text = g.resolve(Text(i.asset.name).font(.system(size: 9.5, weight: .medium, design: .rounded)).foregroundStyle(dark ? .white : .black))
          let turned = abs(sin(i.rotation)) > 0.7, room = CGSize(width: (turned ? i.asset.size.z : i.asset.size.x) * s * 0.92, height: 30), c = at(f.center), used = text.measure(in: room)
          g.draw(text, in: CGRect(x: c.x - used.width / 2, y: c.y - used.height / 2, width: used.width, height: used.height))
        }
      }
      for k in [Support.rug, .floor, .surface, .wall, .ceiling] { for i in shown where i.asset.support == k { draw(i) } }
      let walls = plan.segments.filter { w in room == nil || rings.contains(where: { r in r.1.indices.contains { k in let c = Geo.closest(on: r.1[k], r.1[(k + 1) % r.1.count], to: (w.a + w.b) / 2); return simd_distance_squared(c.point, (w.a + w.b) / 2) < 0.0025 } }) }
      var solid = Path() // One shape, so corners do not show through each other.
      for w in walls { solid.addPath(path(Footprint(center: w.footprint.center, half: w.footprint.half + [w.thickness / 2, 0], rotation: w.footprint.rotation).corners)) }
      g.fill(solid, with: .color(Theme.ink))
      for w in walls {
        for o in plan.openings(on: w.id) {
          let m = w.point(at: o.offset), f = Footprint(center: m, half: [o.width / 2, w.thickness / 2], rotation: w.footprint.rotation)
          g.fill(path(f.corners), with: .color(o.kind == .window ? Color(RGB("#BFE0EE")) : Theme.card))
        }
      }
    }
    .accessibilityLabel("Top-down drawing of the layout")
  }
}
private func simd_distance_squared(_ a: Vec2, _ b: Vec2) -> Double { ((a - b) * (a - b)).sum() }
