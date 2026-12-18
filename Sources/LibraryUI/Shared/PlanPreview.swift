import DesignCore
import NookTheme
import SwiftUI

/// Small top-down drawing of a plan and what is in it.
struct PlanPreview: View {
  let plan: FloorPlan
  var design: Design?
  var dimensions: UnitSystem?
  var body: some View {
    Canvas { g, size in
      guard let b = plan.bounds else { return }
      let pad = dimensions == nil ? 10.0 : 30.0, w = max(b.max.x - b.min.x, 0.5), h = max(b.max.y - b.min.y, 0.5)
      let s: Double = max(1, min((Double(size.width) - 2 * pad) / w, (Double(size.height) - 2 * pad) / h))
      let ox = (Double(size.width) - w * s) / 2 - b.min.x * s, oy = (Double(size.height) - h * s) / 2 - b.min.y * s
      func pt(_ p: Vec2) -> CGPoint { CGPoint(x: ox + p.x * s, y: oy + p.y * s) }
      func poly(_ p: [Vec2]) -> Path { Path { q in q.addLines(p.map(pt)); q.closeSubpath() } }
      for r in plan.rooms {
        g.fill(poly(plan.polygon(r)), with: .color(Color((design?.floorFinish(r.id) ?? Design.defaultFloor).color).opacity(0.75)))
      }
      for i in (design?.items ?? []).sorted(by: { ($0.asset.support == .rug ? -1 : $0.elevation) < ($1.asset.support == .rug ? -1 : $1.elevation) }) { Self.draw(i, in: g, poly: poly) }
      let segments = plan.segments
      for e in segments {
        let d = e.direction, t = max(e.thickness, 2.2 / s) / 2
        g.stroke(Path { $0.move(to: pt(e.a - d * t * 0.9)); $0.addLine(to: pt(e.b + d * t * 0.9)) }, with: .color(Theme.ink), lineWidth: t * 2 * s)
        for op in plan.openings(on: e.id) {
          let gap = Path { $0.move(to: pt(e.point(at: op.offset - op.width / 2))); $0.addLine(to: pt(e.point(at: op.offset + op.width / 2))) }
          g.stroke(gap, with: .color(op.kind == .window ? Color(RGB("#A9D3E6")) : Theme.card), lineWidth: t * 2 * s * 0.8)
        }
      }
      if let u = dimensions {
        // Between wall faces, as a tape would measure it.
        let t = plan.walls.map(\.thickness).max() ?? 0
        let style = { (t: String) in Text(t).font(.ui(11, .semibold)).foregroundStyle(Theme.muted) }
        g.draw(style(Length.format(max(0, w - t), u)), at: CGPoint(x: size.width / 2, y: pt(b.min).y - 14))
        var side = g
        side.translateBy(x: pt(b.min).x - 14, y: size.height / 2); side.rotate(by: .degrees(-90))
        side.draw(style(Length.format(max(0, h - t), u)), at: .zero)
      }
    }
    .accessibilityHidden(true)
  }
  static func draw(_ i: PlacedItem, in g: GraphicsContext, poly: ([Vec2]) -> Path) {
    let c = Channels.ordered(i.asset).first.flatMap { i.asset.finishes[$0]?.color } ?? RGB("#B9B2A6")
    let p = poly(i.footprint.corners)
    g.fill(p, with: .color(Color(c)))
    g.stroke(p, with: .color(.black.opacity(0.35)), lineWidth: 0.7)
  }
}

/// Top-down drawing of a saved furnished room.
struct StyledRoomPreview: View {
  let room: StyledRoom
  var body: some View {
    Canvas { g, size in
      let w = max(room.size.x, 0.5), h = max(room.size.y, 0.5), s = max(1, min((size.width - 16) / w, (size.height - 16) / h))
      func pt(_ p: Vec2) -> CGPoint { CGPoint(x: size.width / 2 + p.x * s, y: size.height / 2 + p.y * s) }
      func poly(_ p: [Vec2]) -> Path { Path { q in q.addLines(p.map(pt)); q.closeSubpath() } }
      let box = poly([-room.size / 2, [w / 2, -h / 2], room.size / 2, [-w / 2, h / 2]])
      g.fill(box, with: .color(Color((room.floor ?? Design.defaultFloor).color).opacity(0.75)))
      for i in room.items.sorted(by: { ($0.asset.support == .rug ? -1 : $0.elevation) < ($1.asset.support == .rug ? -1 : $1.elevation) }) { PlanPreview.draw(i, in: g, poly: poly) }
      g.stroke(box, with: .color(Theme.ink), lineWidth: 3)
    }
    .accessibilityHidden(true)
  }
}
