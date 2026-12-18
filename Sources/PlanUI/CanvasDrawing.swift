import AppKit
import DesignCore
import NookTheme
import PlanKit
import simd
import SwiftUI

/// Draws everything above the traced image.
final class PlanInkView: NSView {
  let editor: PlanEditor
  init(editor: PlanEditor) { self.editor = editor; super.init(frame: .zero); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var isOpaque: Bool { false }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

  override func draw(_ dirty: NSRect) {
    guard let g = NSGraphicsContext.current?.cgContext else { return }
    withObservationTracking { PlanPainter(editor: editor, g: g, size: bounds.size).paint() } onChange: { [weak self] in
      Task { @MainActor in self?.needsDisplay = true }
    }
  }
}

extension RoomKind {
  var tint: Color {
    switch self {
    case .living: Theme.dynamic("#F7E7C6", "#4A4230"); case .bedroom: Theme.dynamic("#DCE4F7", "#333C52"); case .dining: Theme.dynamic("#F8DDD0", "#4D3930")
    case .kitchen: Theme.dynamic("#DDF0DC", "#31483A"); case .bathroom: Theme.dynamic("#CFEAF0", "#2B4750"); case .office: Theme.dynamic("#E9DEF5", "#41374F")
    case .hallway: Theme.dynamic("#ECE9E2", "#3B3A37"); case .closet: Theme.dynamic("#E8E2D8", "#403B34"); case .other: Theme.dynamic("#FFFFFF", "#353D44")
    }
  }
}

@MainActor struct PlanPainter {
  let editor: PlanEditor, g: CGContext, size: CGSize
  let ink = NSColor(Theme.ink), muted = NSColor(Theme.muted), accent = NSColor(Theme.accent), panel = NSColor(Theme.panel), warn = NSColor(Theme.warn), bad = NSColor(Theme.bad)

  func paint() {
    let shape = editor.shape, p = shape.plan, traced = p.underlay != nil
    if !traced { rooms(shape, alpha: 1) }
    grid(over: traced)
    if traced { rooms(shape, alpha: 0.35) }
    fixtures()
    walls(shape, traced: traced)
    for o in p.openings { if let s = shape.byID[o.wall] { opening(o, s, color: colour(.opening(o.id)) ?? ink, solid: !traced || editor.draft == nil) } }
    if let d = editor.draft { ghosts(d) } else { roomNames(shape); dimensions() }
    corners(p)
    switch editor.tool {
    case .wall: chain()
    case .opening: if let o = editor.ghost, let s = p.wall(o.wall).flatMap({ p.segment($0) }) { opening(o, s, color: accent, solid: true); gaps(p, o, s) }
    case .calibrate: calibration(p)
    default: break
    }
    if case .opening(let id)? = editor.selection, let o = p.openings.first(where: { $0.id == id }), let s = p.wall(o.wall).flatMap({ p.segment($0) }) { gaps(p, o, s) }
    if editor.dragging { guides(); }
    if !traced, editor.draft == nil { overall(p) }
    if editor.tool == .room, editor.carry == nil { box() }
    if editor.tool == .measure { tape() }
    if let c = editor.carry, c.shown { carried(c) }
    fixtureGuides()
    rulers()
  }

  // MARK: Fixtures and furniture

  private func symbol(_ i: PlacedItem, ink c: NSColor, fill f: NSColor, alpha: Double = 1) {
    let p = pt(i.position), reach = simd_length(Vec2(i.asset.size.x, i.asset.size.z)) * editor.scale
    guard visible(p, p, reach) else { return }
    let cosine = cos(i.rotation), sine = sin(i.rotation)
    g.saveGState(); g.translateBy(x: p.x, y: p.y); g.concatenate(CGAffineTransform(a: cosine, b: -sine, c: sine, d: cosine, tx: 0, ty: 0))
    FixtureSymbol(g: g, k: editor.scale, ink: c, fill: f, alpha: alpha).draw(i.asset)
    g.restoreGState()
    if alpha == 1, let t = FixtureSymbol.label(i.asset.type), min(i.asset.size.x, i.asset.size.z) * editor.scale > 30 { label(NSAttributedString(string: t, attributes: [.font: rounded(10, .semibold), .foregroundColor: c]), at: p, angle: 0, pill: false) }
  }
  private func fixtures() {
    let all = editor.shownItems + (editor.stroke?.cabinets ?? []), fresh = Set(editor.stroke?.cabinets.map(\.id) ?? []), held = editor.carriedFixture?.result
    if editor.showFurniture {
      for i in all where !i.asset.isFixture && (i.asset.support == .floor || i.asset.support == .rug) { symbol(i, ink: muted, fill: panel, alpha: i.asset.support == .rug ? 0.25 : 0.45) }
    }
    for i in all.filter(\.asset.isFixture).sorted(by: { $0.elevation < $1.elevation }) {
      if i.id == held?.item.id || fresh.contains(i.id) { let c = held?.bad == true ? bad : accent; symbol(i, ink: c, fill: panel.blended(withFraction: 0.2, of: c) ?? panel) }
      else if editor.selection == .fixture(i.id) { symbol(i, ink: accent, fill: panel.blended(withFraction: 0.18, of: accent) ?? panel) }
      else { symbol(i, ink: editor.hover == .fixture(i.id) ? accent : ink, fill: panel) }
    }
  }
  private func fixtureGuides() {
    if let c = editor.carriedFixture, c.shown, let r = c.result {
      for l in r.guides where l.kind != .wall && l.kind != .grid { line(pt(l.from), pt(l.to), accent, 1, dash: [5, 4]) }
      for d in r.distances where d.metres > 0.03 && d.metres * editor.scale > 26 { measure(pt(d.from), pt(d.to), editor.text(d.metres), accent) }
    }
    if let s = editor.stroke {
      for p in s.parts { let n = simd_normalize(p.b - p.a), l = simd_distance(p.a, p.b); if l > 0.05 { let o = Vec2(-n.y, n.x) * 14 / editor.scale, q = l == 0 ? p.a : (p.a + p.b) / 2 - o * 2; line(pt(p.a), pt(p.b), accent, 3); tag(editor.text(l), at: pt(q), strong) } }
    } else if editor.tool == .fixtures, !editor.carrying, let h = editor.strokeHint {
      let w = h.walls[h.from.index], a = w.a + w.dir * h.from.t
      line(pt(a), pt(a + w.normal * (h.run.asset?.size.z ?? 0.6)), accent, 1.5, dash: [4, 3]); dot(pt(a), 5, fill: accent, stroke: panel)
    }
  }

  // MARK: Rooms on the way in

  /// Walls, floor and size of a room that is not in the plan yet.
  private func preview(_ s: PlanShape, _ c: NSColor) {
    for r in s.rooms { poly(r.polygon); g.setFillColor(c.withAlphaComponent(0.14).cgColor); g.fillPath() }
    g.saveGState(); g.setAlpha(0.7); g.beginTransparencyLayer(auxiliaryInfo: nil)
    for w in s.segments { fill(w.footprint.corners, c) }
    for j in s.joints { fill(j, c) }
    g.endTransparencyLayer(); g.restoreGState()
    for o in s.plan.openings { if let w = s.byID[o.wall] { opening(o, w, color: c, solid: true) } }
  }
  private func carried(_ c: Carry) {
    var p = c.piece
    for i in p.corners.indices { p.corners[i].position += c.shift }
    let s = PlanShape(p), color = c.placed == nil ? bad : accent
    preview(s, color)
    for l in c.guides { line(pt(l.from), pt(l.to), color, 1, dash: [5, 4]) }
    guard let b = p.bounds, let r = s.rooms.last else { return }
    let t = (p.walls.first?.thickness ?? 0), d = b.max - b.min - t
    tag(r.room.name, at: pt(r.label), color)
    tag("\(editor.text(d.x)) × \(editor.text(d.y))", at: CGPoint(x: pt(r.label).x, y: pt(r.label).y + 22), color)
  }
  private func box() {
    guard let b = editor.box else { if let s = editor.snap { dot(pt(s.point), 5, fill: s.kind == .corner || s.kind == .wall ? accent : panel, stroke: accent) }; return }
    guides()
    let lo = simd_min(b.a, b.b), hi = simd_max(b.a, b.b), color = b.fits ? accent : bad
    if hi.x - lo.x > 0.02, hi.y - lo.y > 0.02 {
      var p = FloorPlan()
      let c = [lo, Vec2(hi.x, lo.y), hi, Vec2(lo.x, hi.y)].map { Corner($0) }
      p.corners = c; p.walls = c.indices.map { Wall(start: c[$0].id, end: c[($0 + 1) % 4].id, thickness: editor.newThickness) }
      preview(PlanShape(p), color); poly(c.map(\.position)); g.setFillColor(color.withAlphaComponent(0.14).cgColor); g.fillPath()
    }
    let m = pt((lo + hi) / 2), d = editor.boxSize ?? .zero
    if !editor.typed.isEmpty { tag(editor.typed + "▏", at: m, NSColor(Color(RGB("#B26A00")))) }
    else if d.x > 0.05 || d.y > 0.05 {
      tag(editor.text(d.x), at: CGPoint(x: m.x, y: pt(lo).y - 20), strong); tag(editor.text(d.y), at: CGPoint(x: pt(lo).x - 36, y: m.y), strong)
      if min(d.x, d.y) > 0.4 { label(NSAttributedString(string: Length.formatArea(d.x * d.y, editor.units), attributes: [.font: rounded(13, .semibold), .foregroundColor: ink]), at: m, angle: 0, pill: true) }
    }
    dot(pt(b.a), 5, fill: color, stroke: panel); dot(pt(b.b), 5, fill: panel, stroke: color)
  }
  private func tape() {
    if let t = editor.tape {
      let a = pt(t.a), b = pt(t.b), d = hypot(b.x - a.x, b.y - a.y)
      if d > 1 {
        let u = CGPoint(x: (b.x - a.x) / d, y: (b.y - a.y) / d)
        line(a, b, warn, 2)
        for e in [a, b] { line(CGPoint(x: e.x - u.y * 7, y: e.y + u.x * 7), CGPoint(x: e.x + u.y * 7, y: e.y - u.x * 7), warn, 2) }
        tag(editor.text(t.length), at: CGPoint(x: (a.x + b.x) / 2 - u.y * 18, y: (a.y + b.y) / 2 - abs(u.x) * 18), NSColor(Color(RGB("#B26A00"))))
      }
      if !t.done { dot(a, 4, fill: warn, stroke: panel) }
    }
    if editor.tape?.done ?? true || editor.tape != nil, let s = editor.snap, editor.pointer != nil { dot(pt(s.point), 5, fill: s.kind == .free || s.kind == .angle ? panel : warn, stroke: warn) }
  }

  // MARK: Rulers and outside size

  private static let band = 20.0
  private func overall(_ p: FloorPlan) {
    let pts = p.segments.flatMap { $0.footprint.corners }
    guard let f = pts.first, editor.box == nil else { return }
    let lo = pt(pts.reduce(f) { simd_min($0, $1) }), hi = pt(pts.reduce(f) { simd_max($0, $1) })
    guard hi.x - lo.x > 70, hi.y - lo.y > 50, let s = PlanMetrics.overall(p) else { return }
    measure(CGPoint(x: lo.x, y: lo.y - 26), CGPoint(x: hi.x, y: lo.y - 26), editor.text(s.x), muted)
    measure(CGPoint(x: lo.x - 26, y: lo.y), CGPoint(x: lo.x - 26, y: hi.y), editor.text(s.y), muted)
  }
  /// Feet or meters along the top and left, counted from the plan's top left corner.
  private func rulers() {
    let w = Self.band, from = editor.plan.bounds?.min ?? .zero, unit = editor.units == .metric ? 1.0 : Length.foot
    guard let step = [0.5, 1, 2, 5, 10, 20, 50, 100].first(where: { $0 * unit * editor.scale >= 46 }) else { return }
    g.setFillColor(panel.cgColor); g.fill(CGRect(x: 0, y: 0, width: size.width, height: w)); g.fill(CGRect(x: 0, y: 0, width: w, height: size.height))
    let faint = muted.withAlphaComponent(0.5), small = step / (step == 0.5 ? 2 : step == 1 || step == 10 || step == 100 ? 2 : 5) * 1.0
    for axis in 0...1 {
      let length = axis == 0 ? size.width : size.height, zero = from[axis] * editor.scale + editor.offset[axis], px = small * unit * editor.scale
      var i = ((w - zero) / px).rounded(.up)
      while true {
        let at = zero + i * px
        guard at < length else { break }
        let v = i * small, main = abs(v / step - (v / step).rounded()) < 1e-6, l = main ? 8.0 : 4.0
        line(axis == 0 ? CGPoint(x: at, y: w - l) : CGPoint(x: w - l, y: at), axis == 0 ? CGPoint(x: at, y: w) : CGPoint(x: w, y: at), faint, 1)
        if main {
          let t = NSAttributedString(string: String(format: step < 1 ? "%.1f" : "%.0f", v + 0.0), attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium), .foregroundColor: muted])
          if axis == 0 { t.draw(at: CGPoint(x: at + 3, y: 2)) } else { g.saveGState(); g.translateBy(x: 2, y: at - 3); g.rotate(by: -.pi / 2); t.draw(at: .zero); g.restoreGState() }
        }
        i += 1
      }
      if let p = editor.snap?.point ?? (editor.tool == .select ? nil : editor.pointer), editor.tool != .select {
        let at = p[axis] * editor.scale + editor.offset[axis]
        line(axis == 0 ? CGPoint(x: at, y: 0) : CGPoint(x: 0, y: at), axis == 0 ? CGPoint(x: at, y: w) : CGPoint(x: w, y: at), accent, 2)
      }
    }
    g.setFillColor(panel.cgColor); g.fill(CGRect(x: 0, y: 0, width: w, height: w))
    line(CGPoint(x: 0, y: w), CGPoint(x: size.width, y: w), NSColor(Theme.line), 1); line(CGPoint(x: w, y: 0), CGPoint(x: w, y: size.height), NSColor(Theme.line), 1)
    label(NSAttributedString(string: editor.units == .metric ? "m" : "ft", attributes: [.font: rounded(9, .semibold), .foregroundColor: muted]), at: CGPoint(x: w / 2, y: w / 2), angle: 0, pill: false)
  }

  private func pt(_ p: Vec2) -> CGPoint { editor.toScreen(p) }
  private func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: Double, dash: [CGFloat] = []) {
    g.setStrokeColor(c.cgColor); g.setLineWidth(w); g.setLineDash(phase: 0, lengths: dash)
    g.move(to: a); g.addLine(to: b); g.strokePath(); g.setLineDash(phase: 0, lengths: [])
  }
  private func poly(_ p: [Vec2]) { guard let f = p.first else { return }; g.move(to: pt(f)); for q in p.dropFirst() { g.addLine(to: pt(q)) }; g.closePath() }
  private func visible(_ a: CGPoint, _ b: CGPoint, _ m: Double) -> Bool { max(a.x, b.x) > -m && min(a.x, b.x) < size.width + m && max(a.y, b.y) > -m && min(a.y, b.y) < size.height + m }

  // MARK: Grid and rooms

  private func grid(over traced: Bool) {
    let steps = editor.units == .metric ? [0.1, 0.5, 1, 5, 10] : [0.5, 1, 5, 10, 50].map { $0 * Length.foot }
    guard let i = steps.firstIndex(where: { $0 * editor.scale >= 14 }) else { return }
    for (step, alpha) in [(steps[i], 0.07), (steps[min(i + 1, steps.count - 1)], 0.09)] {
      let a = editor.toPlan(.zero), b = editor.toPlan(CGPoint(x: size.width, y: size.height))
      // Separate rectangles: stroking one path with hundreds of crossings is several times slower.
      var lines: [CGRect] = [], x = (a.x / step).rounded(.up) * step, y = (a.y / step).rounded(.up) * step
      while x < b.x { lines.append(CGRect(x: (x * editor.scale + editor.offset.x).rounded(), y: 0, width: 1, height: size.height)); x += step }
      while y < b.y { lines.append(CGRect(x: 0, y: (y * editor.scale + editor.offset.y).rounded(), width: size.width, height: 1)); y += step }
      g.setFillColor(ink.withAlphaComponent(traced ? alpha * 0.5 : alpha).cgColor)
      for l in lines { g.fill(l) }
    }
  }
  private func rooms(_ p: PlanShape, alpha: Double) {
    // Nested rooms come first in the list, so paint from the back.
    for s in p.rooms.reversed() {
      let r = s.room, on = editor.selection == .room(r.id), over = editor.hover == .room(r.id)
      poly(s.polygon); g.setFillColor(NSColor(r.kind.tint).withAlphaComponent(alpha).cgColor); g.fillPath()
      if on || over { poly(s.polygon); g.setFillColor(accent.withAlphaComponent(on ? 0.2 : 0.07).cgColor); g.fillPath() }
    }
  }
  private func roomNames(_ p: PlanShape) {
    for s in p.rooms {
      let r = s.room, c = pt(s.label), xs = s.inner.map(\.x), w = ((xs.max() ?? 0) - (xs.min() ?? 0)) * editor.scale
      guard w > 46, visible(c, c, 100) else { continue }
      let name = NSMutableAttributedString(string: r.name, attributes: [.font: rounded(13, .semibold), .foregroundColor: ink])
      let area = NSAttributedString(string: Length.formatArea(s.area, editor.units), attributes: [.font: rounded(11, .regular), .foregroundColor: muted])
      let a = name.size(), b = area.size()
      guard a.width < w * 1.1 else { if b.width < w { label(area, at: c, angle: 0, pill: false) }; continue }
      name.draw(at: CGPoint(x: c.x - a.width / 2, y: c.y - a.height)); area.draw(at: CGPoint(x: c.x - b.width / 2, y: c.y + 1))
    }
  }

  // MARK: Walls

  private func colour(_ k: PlanPick) -> NSColor? { editor.selection == k ? accent : editor.hover == k ? accent.blended(withFraction: 0.45, of: ink) ?? accent : nil }

  private func walls(_ p: PlanShape, traced: Bool) {
    let segs = p.segments.filter { visible(pt($0.a), pt($0.b), 40) }
    if traced { g.saveGState(); g.setAlpha(0.72); g.beginTransparencyLayer(auxiliaryInfo: nil) }
    for s in segs { fill(s.footprint.corners, ink) }
    for j in p.joints { fill(j, ink) }
    // Half walls are lighter, so they do not read as closed.
    let low = Set(p.plan.walls.filter(PlanEdits.isHalf).map(\.id))
    for s in segs where low.contains(s.id) { fill(s.footprint.corners, ink); let n = s.normal(.a) * (s.thickness / 2 - min(s.thickness * 0.2, 1.5 / editor.scale)), e = s.direction * min(0.02, 1.5 / editor.scale); poly([s.a + n + e, s.b + n - e, s.b - n - e, s.a - n + e]); g.setFillColor((ink.blended(withFraction: 0.62, of: panel) ?? ink).cgColor); g.fillPath() }
    var picked: Set<UUID> = [], over: Set<UUID> = []
    if case .wall(let id)? = editor.selection { picked = [id]; if editor.dragging { picked = PlanEdits.straightRun(p.plan, id) } }
    if case .wall(let id)? = editor.hover { over = [id] }
    for s in segs where picked.contains(s.id) || over.contains(s.id) { fill(s.footprint.corners, picked.contains(s.id) ? accent : accent.blended(withFraction: 0.45, of: ink) ?? accent) }
    if traced { g.endTransparencyLayer(); g.restoreGState() }
  }
  private func fill(_ p: [Vec2], _ c: NSColor) {
    poly(p); g.setFillColor(c.cgColor); g.setStrokeColor(c.cgColor); g.setLineWidth(0.6); g.drawPath(using: .fillStroke)
  }
  private func corners(_ p: FloorPlan) {
    let show = editor.tool == .wall || editor.draft != nil ? false : true
    for c in p.corners {
      let on = editor.selection == .corner(c.id), over = editor.hover == .corner(c.id)
      guard on || over || editor.tool == .wall || (show && touches(p, c.id)) else { continue }
      dot(pt(c.position), on || over ? 6 : 4, fill: on ? accent : panel, stroke: accent)
    }
    if let e = editor.editing, let c = p.corner(editor.moveEnd ? e.to : e.from) { dot(pt(c), 7, fill: accent, stroke: panel) }
  }
  private func touches(_ p: FloorPlan, _ c: UUID) -> Bool { if case .wall(let id)? = editor.selection, let w = p.wall(id) { w.start == c || w.end == c } else { false } }
  private func dot(_ c: CGPoint, _ r: Double, fill f: NSColor, stroke: NSColor) {
    g.setFillColor(f.cgColor); g.setStrokeColor(stroke.cgColor); g.setLineWidth(2)
    g.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); g.drawPath(using: .fillStroke)
  }

  // MARK: Openings

  private func opening(_ o: Opening, _ s: WallSegment, color: NSColor, solid: Bool) {
    let d = s.direction, n = s.normal(o.swing), t = s.thickness / 2, a = s.point(at: o.offset - o.width / 2), b = s.point(at: o.offset + o.width / 2)
    guard visible(pt(a), pt(b), 200) else { return }
    if solid { fill([a + n * t, b + n * t, b - n * t, a - n * t], panel) }
    let w = max(1, min(2, editor.scale * 0.02))
    for e in [a, b] { line(pt(e + n * t), pt(e - n * t), color, w + 0.5) }
    switch o.kind {
    case .window:
      for k in [-1.0, 0, 1] { line(pt(a + n * t * k), pt(b + n * t * k), color, w) }
    case .door: leaf(o.hingeAtStart ? a : b, o.hingeAtStart ? d : -d, n, o.width, color, w)
    case .frenchDoor:
      leaf(a, d, n, o.width / 2, color, w); leaf(b, -d, n, o.width / 2, color, w)
    case .slidingDoor:
      let m = s.point(at: o.offset), lap = d * min(0.06, o.width * 0.05), q = t * 0.35
      line(pt(a + n * q), pt(m + lap + n * q), color, w + 1.5); line(pt(m - lap - n * q), pt(b - n * q), color, w + 1.5)
    case .passage:
      for k in [-1.0, 1] { line(pt(a + n * t * k), pt(b + n * t * k), color.withAlphaComponent(0.6), 1, dash: [4, 4]) }
    }
  }
  /// One door leaf standing open, and the arc it swings through.
  private func leaf(_ h: Vec2, _ along: Vec2, _ n: Vec2, _ r: Double, _ color: NSColor, _ w: Double) {
    line(pt(h), pt(h + n * r), color, w + 1)
    let steps = 24
    g.setStrokeColor(color.withAlphaComponent(0.7).cgColor); g.setLineWidth(w); g.move(to: pt(h + along * r))
    for i in 1...steps { let q = Double(i) / Double(steps) * .pi / 2; g.addLine(to: pt(h + along * (r * cos(q)) + n * (r * sin(q)))) }
    g.strokePath()
  }
  /// Distance from an opening to the corners on each side.
  private func gaps(_ p: FloorPlan, _ o: Opening, _ s: WallSegment) {
    let v = editor.gaps(p, o, s), n = -s.normal(o.swing) * (s.thickness / 2 + 13 / editor.scale)
    let left = o.offset - o.width / 2, right = o.offset + o.width / 2
    for (a, b, l) in [(left - v.before, left, v.before), (left, right, o.width), (right, right + v.after, v.after)] where l > 0.03 {
      measure(pt(s.point(at: a) + n), pt(s.point(at: b) + n), editor.text(l), l == o.width ? accent : muted)
    }
  }

  // MARK: Measurements

  private func rounded(_ s: CGFloat, _ w: NSFont.Weight) -> NSFont {
    let f = NSFont.systemFont(ofSize: s, weight: w); return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: s) } ?? f
  }
  private func dimensions() {
    for l in editor.dimensionLabels(muted) where visible(l.a, l.b, 40) {
      let on = editor.editing == l.dimension, c = on ? accent : muted
      let h = l.size.width / 2 + 5, u = CGPoint(x: cos(l.angle), y: sin(l.angle))
      let flip = (l.b.x - l.a.x) * u.x + (l.b.y - l.a.y) * u.y < 0, a = flip ? l.b : l.a, b = flip ? l.a : l.b
      line(a, CGPoint(x: l.center.x - u.x * h, y: l.center.y - u.y * h), c.withAlphaComponent(0.5), 1)
      line(CGPoint(x: l.center.x + u.x * h, y: l.center.y + u.y * h), b, c.withAlphaComponent(0.5), 1)
      for e in [a, b] { line(CGPoint(x: e.x - u.y * 4, y: e.y + u.x * 4), CGPoint(x: e.x + u.y * 4, y: e.y - u.x * 4), c.withAlphaComponent(0.7), 1) }
      label(l.text, at: l.center, angle: l.angle, pill: editor.plan.underlay != nil || !editor.items.isEmpty)
    }
  }
  private func measure(_ a: CGPoint, _ b: CGPoint, _ s: String, _ c: NSColor) {
    line(a, b, c, 1)
    let d = hypot(b.x - a.x, b.y - a.y), u = CGPoint(x: (b.x - a.x) / max(d, 1), y: (b.y - a.y) / max(d, 1))
    for e in [a, b] { line(CGPoint(x: e.x - u.y * 4, y: e.y + u.x * 4), CGPoint(x: e.x + u.y * 4, y: e.y - u.x * 4), c, 1) }
    let t = NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: c])
    let off = t.size().width + 12 > d && abs(u.y) < 0.5 ? 13.0 : 0
    label(t, at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + off), angle: 0, pill: true)
  }
  private func label(_ t: NSAttributedString, at c: CGPoint, angle: Double, pill: Bool, back: NSColor? = nil) {
    let s = t.size()
    g.saveGState(); g.translateBy(x: c.x, y: c.y); g.rotate(by: angle)
    if pill {
      g.setFillColor((back ?? panel.withAlphaComponent(0.92)).cgColor)
      g.addPath(CGPath(roundedRect: CGRect(x: -s.width / 2 - 5, y: -s.height / 2 - 1, width: s.width + 10, height: s.height + 2), cornerWidth: 6, cornerHeight: 6, transform: nil)); g.fillPath()
    }
    t.draw(at: CGPoint(x: -s.width / 2, y: -s.height / 2)); g.restoreGState()
  }
  private func tag(_ s: String, at c: CGPoint, _ back: NSColor) {
    label(NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]), at: c, angle: 0, pill: true, back: back)
  }

  // MARK: Tools

  private var strong: NSColor { NSColor(Color(RGB("#1E8E5A"))) }
  private func guides() { for l in editor.snap?.guides ?? [] { line(pt(l.from), pt(l.to), accent, 1, dash: [5, 4]) } }
  private func chain() {
    guides()
    guard let s = editor.snap else { if let l = editor.chain.last { dot(pt(l), 5, fill: accent, stroke: panel) }; return }
    if let a = editor.chain.last {
      let d = s.point - a, l = simd_length(d)
      if l > 1e-6 {
        let n = Vec2(-d.y, d.x) / l * editor.newThickness / 2
        poly([a + n, s.point + n, s.point - n, a - n]); g.setFillColor(accent.withAlphaComponent(0.55).cgColor); g.fillPath()
        let m = pt((a + s.point) / 2), typing = !editor.typed.isEmpty
        tag(typing ? editor.typed + "▏" : editor.text(editor.liveLength ?? l), at: CGPoint(x: m.x, y: m.y - 24), typing ? NSColor(Color(RGB("#B26A00"))) : strong)
      }
      dot(pt(a), 5, fill: accent, stroke: panel)
    }
    dot(pt(s.point), s.kind == .corner ? 7 : 5, fill: s.kind == .corner || s.kind == .wall ? accent : panel, stroke: accent)
  }
  private func calibration(_ p: FloorPlan) {
    guard let u = p.underlay else { return }
    let pts = editor.calibration.points.map(u.planPoint(pixel:))
    if let a = pts.first {
      let b = pts.count > 1 ? pts[1] : editor.pointer ?? a
      line(pt(a), pt(b), NSColor.white.withAlphaComponent(0.8), 5); line(pt(a), pt(b), bad, 2.5, dash: pts.count > 1 ? [] : [7, 5])
      for e in pts { let c = pt(e); dot(c, 8, fill: NSColor.white.withAlphaComponent(0.35), stroke: bad); line(CGPoint(x: c.x - 4, y: c.y), CGPoint(x: c.x + 4, y: c.y), bad, 1); line(CGPoint(x: c.x, y: c.y - 4), CGPoint(x: c.x, y: c.y + 4), bad, 1) }
    }
    if let q = editor.pointer, !editor.calibration.settled { loupe(u, q) }
  }
  /// Magnified view beside the pointer for exact placement.
  private func loupe(_ u: Underlay, _ p: Vec2) {
    let px = u.pixel(planPoint: p)
    guard let image = editor.image, px.x > 0, px.y > 0, px.x < u.pixelSize.x, px.y < u.pixelSize.y else { return }
    let r = 58.0, at = pt(p), c = CGPoint(x: at.x + (at.x > size.width - 170 ? -92 : 92), y: at.y + (at.y < 170 ? 92 : -92)), k = max(2, 3 * u.metresPerPixel * editor.scale)
    let circle = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    g.saveGState(); g.addEllipse(in: circle); g.clip()
    g.setFillColor(.white); g.fill(circle)
    g.translateBy(x: c.x, y: c.y); g.rotate(by: -u.rotation); g.scaleBy(x: k, y: -k); g.translateBy(x: -px.x, y: px.y)
    g.interpolationQuality = .low
    g.draw(image, in: CGRect(x: 0, y: -u.pixelSize.y, width: u.pixelSize.x, height: u.pixelSize.y))
    g.restoreGState()
    line(CGPoint(x: c.x - 14, y: c.y), CGPoint(x: c.x + 14, y: c.y), bad, 1); line(CGPoint(x: c.x, y: c.y - 14), CGPoint(x: c.x, y: c.y + 14), bad, 1)
    g.setStrokeColor(bad.cgColor); g.setLineWidth(2); g.strokeEllipse(in: circle)
  }

  private func ghosts(_ r: DraftReview) {
    guard let u = editor.plan.underlay else { return }
    for (i, w) in r.draft.walls.enumerated() where !r.drawn.contains(i) {
      let l = DraftMerge.line(w, u), on = r.walls.contains(i), sure = w.confidence >= DraftReview.sure, c = sure ? accent : warn
      let width = max(4, w.thickness * u.metresPerPixel * editor.scale)
      if on { line(pt(l.a), pt(l.b), c.withAlphaComponent(0.65), width) }
      else { line(pt(l.a), pt(l.b), c.withAlphaComponent(0.15), width); line(pt(l.a), pt(l.b), c, 1.5, dash: [5, 5]) }
      if !sure { tag("?", at: pt((l.a + l.b) / 2), NSColor(Color(RGB("#B26A00")))) }
    }
    for (i, o) in r.draft.openings.enumerated() where r.walls.contains(o.wall) {
      guard let l = editor.draftLine(o) else { continue }
      let on = r.openings.contains(i), a = pt(l.a), b = pt(l.b)
      line(a, b, panel.withAlphaComponent(on ? 1 : 0.4), 7); line(a, b, on ? accent : muted, 2, dash: o.kind == .window ? [] : [6, 3])
      let t = PlanEditor.name(o.kind) + (o.confidence < DraftReview.sure ? "?" : "")
      label(NSAttributedString(string: t, attributes: [.font: rounded(10, .semibold), .foregroundColor: on ? ink : muted, .strikethroughStyle: on ? 0 : 1]), at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + 12), angle: 0, pill: true)
    }
  }
}
