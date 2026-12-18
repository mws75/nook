import DesignCore
import Foundation
import simd

extension StudioController {
  private func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> StudioOverlay.Line? {
    guard let p = camera.project(a, size), let q = camera.project(b, size) else { return nil }
    return .init(a: p, b: q)
  }
  func refreshOverlay() {
    var o = StudioOverlay()
    o.marquee = overlay.marquee
    let active = carry ?? adjusted, item = active?.lead ?? (workspace.tool == .select ? soleSelection : nil)
    if let i = item, shownView != .walk || active != nil {
      let y: Float = i.asset.support == .wall ? Float(i.elevation + i.asset.size.y / 2) : Float(i.elevation) + 0.02
      func at(_ p: Vec2) -> SIMD3<Float> { p.floor + [0, y, 0] }
      if let r = active?.result { o.guides = r.guides.compactMap { line(at($0.from), at($0.to)) } }
      if workspace.showDimensions, active.map({ !$0.isNew || pointerInside }) ?? true {
        let all = active.map { $0.result?.distances ?? [] } ?? distancesAtRest(i)
        o.distances = all.enumerated().compactMap { k, d in
          guard let l = line(at(d.from), at(d.to)), d.metres > 0.02 else { return nil }
          let mid = CGPoint(x: (l.a.x + l.b.x) / 2, y: (l.a.y + l.b.y) / 2)
          return CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12).contains(mid) ? .init(id: k, at: mid, line: l, metres: d.metres, editable: active == nil && !i.locked) : nil
        }
      }
      if let r = active?.result, let worst = r.issues.max(by: { $0.severity < $1.severity }) { o.status = .init(text: describe(worst, about: i.id), level: level(r.issues)) }
      if active?.sticky != true, !i.locked, isTurning || active == nil {
        if i.asset.support == .wall { o.riser = camera.project((i.position.floor) + [0, Float(i.elevation + i.asset.size.y) + 0.14, 0], size) } else { o.ring = ring(i) }
      }
    }
    if active == nil, !workspace.selection.isEmpty, workspace.tool == .select, shownView != .walk { o.toolbar = toolbarPoint() }
    if workspace.tool == .measure {
      var ends = measure
      if ends.count == 1, pointerInside, let q = measurePoint(pointer, straight: false) { ends.append(q) }
      if ends.count == 2, let l = line(ends[0], ends[1]) { o.measures = [.init(id: 0, at: CGPoint(x: (l.a.x + l.b.x) / 2, y: (l.a.y + l.b.y) / 2), line: l, metres: Double(simd_distance(ends[0], ends[1])), editable: false)] }
      else if let f = ends.first, let l = line(f, f) { o.measures = [.init(id: 0, at: l.a, line: l, metres: 0, editable: false)] }
    }
    if o != overlay { overlay = o }
  }
  private var isTurning: Bool { if case .rotate = gesture { true } else if case .rise = gesture { true } else { false } }
  private func ring(_ i: PlacedItem) -> StudioOverlay.Ring? {
    let r = simd_length(i.footprint.half) + max(0.12, Double(camera.distance) * 0.018), y = Float(i.elevation) + 0.02
    func p(_ a: Double) -> CGPoint? { camera.project((i.position + Geo.facing(a) * r).floor + [0, y, 0], size) }
    let points = (0..<56).compactMap { p(Double($0) / 56 * 2 * .pi) }
    guard points.count == 56, let h = p(i.rotation), let c = camera.project(i.position.floor + [0, y, 0], size) else { return nil }
    return .init(points: points, handle: h, degrees: isTurning ? Int((Geo.normalized(angle: i.rotation) * 180 / .pi).rounded()) % 360 : nil, center: c)
  }
  private func distancesAtRest(_ i: PlacedItem) -> [DistanceLabel] {
    if let r = restDistances, r.item == i, restPlan == plan { return r.labels }
    let l = settled(i).distances
    restDistances = (i, l); restPlan = plan
    return l
  }
  /// Just above the selection, kept inside the view.
  private func toolbarPoint() -> CGPoint? {
    let tops = selectedItems.flatMap { i in i.footprint.corners.compactMap { camera.project($0.floor + [0, Float(i.elevation + i.asset.size.y), 0], size) } }
    guard let top = tops.map(\.y).min(), let lo = tops.map(\.x).min(), let hi = tops.map(\.x).max() else { return nil }
    return CGPoint(x: min(size.width - 210, max(210, (lo + hi) / 2)), y: min(size.height - 130, max(84, top - 50)))
  }

  /// One plain sentence, from the point of view of `about` when it is involved.
  public func describe(_ i: Issue, about: UUID? = nil) -> String {
    let d = carry.map { c in design.items.filter { !c.ids.contains($0.id) } + c.items } ?? design.items
    func name(_ id: UUID?) -> String { d.first { $0.id == id }?.asset.name ?? "item" }
    let me = about ?? i.items.first, other = i.items.first { $0 != me }, lead = about == nil ? name(me) + ": " : ""
    let amount = Length.format(i.amount, units), want = i.wanted.map { ", aim for \(Length.format($0, units))" } ?? ""
    let text: String
    switch i.kind {
    case .overlap: text = "Overlaps \(name(other).lowercased()) by \(amount)"
    case .throughWall: text = "Goes into the wall by \(amount)"
    case .outside: text = "Outside the rooms"
    case .doorBlocked: text = "In the way of a door"
    case .tightWalkway: text = other.map { "Only \(amount) to walk past \(name($0).lowercased())\(want)" } ?? "Only \(amount) to walk past\(want)"
    case .tightClearance: text = "Only \(amount) free in front\(want)"
    case .tooTall: text = "Too tall by \(amount)"
    }
    return lead + text
  }
}
