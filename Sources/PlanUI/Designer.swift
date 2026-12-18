import DesignCore
import Foundation
import PlanKit
import simd

/// Sizes and look of the next room from the Rooms panel. Width and depth are between wall faces.
struct NewRoom: Equatable {
  var shape = PlanPieces.Shape.rectangle
  var width = 12 * Length.foot, depth = 11 * Length.foot
  /// Nil names the room by its size.
  var kind: RoomKind?
}
/// A rectangle from one corner to the other, on wall centres.
struct RoomBox: Equatable { var a: Vec2, b: Vec2, fits = true }
struct Tape: Equatable { var a: Vec2, b: Vec2, done = false; var length: Double { simd_distance(a, b) } }

struct Carry {
  /// Where the piece started; `shift` is how far it has been taken.
  var piece: FloorPlan
  var rest: FloorPlan
  /// Pointer position that means no shift.
  var grab: Vec2
  var moving: UUID?
  var copies: [UUID: UUID] = [:]
  var edit: String
  var shift = Vec2.zero
  var shown = false
  var placed: FloorPlan?
  var guides: [(from: Vec2, to: Vec2)] = []
}

extension PlanEditor {
  // MARK: Drawing a rectangle

  func moveBox(_ p: Vec2, _ k: PointerKeys) {
    guard let b = box else {
      var s = PlanSnap.snap(p, in: plan, snapOptions(k))
      // Along a wall, stop at round places rather than anywhere.
      if s.kind == .wall, s.guides.isEmpty, let w = PlanSnap.nearestWall(plan, to: s.point, within: 0.01) {
        let d = w.segment.direction, flat = abs(d.y) < 1e-6, up = abs(d.x) < 1e-6
        if flat { s.point.x = (s.point.x / gridStep).rounded() * gridStep } else if up { s.point.y = (s.point.y / gridStep).rounded() * gridStep }
      }
      snap = s; return
    }
    let s = PlanSnap.rectangle(from: b.a, to: p, square: k.shift, in: plan, snapOptions(k))
    snap = s; box?.b = s.point
    box?.fits = !bigEnough(b.a, s.point) || placedBox(b.a, s.point) != nil
  }
  private func bigEnough(_ a: Vec2, _ b: Vec2) -> Bool { let d = simd_abs(b - a) - newThickness; return min(d.x, d.y) >= 0.4 }
  private func boxPiece(_ a: Vec2, _ b: Vec2) -> FloorPlan {
    let lo = simd_min(a, b), hi = simd_max(a, b)
    return PlanPieces.room([lo, [hi.x, lo.y], hi, [lo.x, hi.y]], kind: newRoom.kind, among: plan.rooms, thickness: newThickness, height: newHeight)
  }
  private func placedBox(_ a: Vec2, _ b: Vec2) -> (plan: FloorPlan, room: UUID)? {
    let p = boxPiece(a, b)
    guard let r = p.rooms.first?.id, let out = PlanPieces.place(p, shift: .zero, in: plan) else { return nil }
    return (out, r)
  }
  /// Inside width and depth of the rectangle being drawn.
  var boxSize: Vec2? { box.map { simd_max(simd_abs($0.b - $0.a) - newThickness, .zero) } }

  func finishBox() {
    guard let b = box else { return }
    guard bigEnough(b.a, b.b) else {
      // Two clicks on one spot, or a tiny drag: not a room.
      box = nil; typed = ""; return
    }
    box = nil; typed = ""; snap = nil
    guard let (next, room) = placedBox(b.a, b.b) else { overlap(); return }
    let first = plan.rooms.isEmpty
    edit("Draw room") { $0 = next }
    selection = .room(room)
    if first { workspace.toast = "Your first room. Drag out the next one from any of its walls, and they will share it." }
  }
  private func overlap() { workspace.toast = "That cuts across another room. Line it up along a wall, or keep it wholly inside one room." }

  /// `12 x 10`, `12'6" x 10'`, `3.5 x 4`.
  private func typedBox() {
    let part = typed.lowercased().split(whereSeparator: { "x×".contains($0) }).map { Length.parse(String($0), bare: units == .imperial ? .feet : .metres) }
    guard let b = box, part.count == 2, let w = part[0], let d = part[1], (0.4...60).contains(w), (0.4...60).contains(d) else {
      workspace.toast = "Type width x depth, such as \(units == .imperial ? "12 x 10'6\"" : "3.8 x 4.2")."; return
    }
    let v = b.b - b.a
    box?.b = b.a + Vec2((w + newThickness) * (v.x < 0 ? -1 : 1), (d + newThickness) * (v.y < 0 ? -1 : 1))
    finishBox()
  }

  // MARK: Carrying a room

  func startNewRoom() {
    if tool != .room { tool = .room }
    let n = newRoom
    let p = PlanPieces.room(n.shape, width: n.width, depth: n.depth, kind: n.kind, among: plan.rooms, thickness: newThickness, height: newHeight)
    box = nil; selection = nil
    carry = Carry(piece: p, rest: plan, grab: .zero, edit: "Add room")
    focusCanvas()
  }
  func duplicate(_ room: UUID) {
    guard let l = PlanPieces.lift(plan, room: room), let b = l.piece.bounds else { return }
    carry = Carry(piece: PlanPieces.copy(l.piece, among: plan.rooms), rest: plan, grab: (b.min + b.max) / 2, edit: "Duplicate room")
    selection = nil; focusCanvas()
  }
  func liftRoom(_ room: UUID, at p: Vec2) -> Bool {
    guard let l = PlanPieces.lift(plan, room: room) else { return false }
    carry = Carry(piece: l.piece, rest: l.rest, grab: p, moving: room, copies: l.copies, edit: "Move room")
    moveCarry(p, .init()); return true
  }
  func moveCarry(_ p: Vec2, _ k: PointerKeys) {
    guard var c = carry else { return }
    let s = PlanPieces.snap(c.piece, shift: p - c.grab, in: c.rest, snapOptions(k))
    if c.shown, c.shift == s.shift { return }
    c.shift = s.shift; c.guides = s.guides; c.shown = true
    c.placed = PlanPieces.place(c.piece, shift: c.shift, in: c.rest)
    carry = c
  }
  func dropCarry() {
    guard let c = carry, c.shown else { return }
    guard let placed = c.placed else {
      // A new room stays on the pointer; one being moved goes back.
      if c.moving != nil { carry = nil }
      overlap(); return
    }
    carry = nil; snap = nil
    if c.moving != nil, simd_length(c.shift) < 1e-6 { return }
    commit(placed, lifted: c.moving == nil ? nil : c, name: c.edit) { $0.position += c.shift }
    if let r = c.piece.rooms.last?.id { selection = .room(c.moving ?? r) }
  }
  /// Puts back whatever is on the pointer. True when there was something.
  @discardableResult func cancelCarry() -> Bool {
    guard carrying || stroke != nil else { return false }
    carry = nil; carriedFixture = nil; stroke = nil; return true
  }
  var carrying: Bool { carry != nil || carriedFixture != nil }
  func moveCarried(_ p: Vec2, _ k: PointerKeys) { if carriedFixture != nil { moveFixture(p, k) } else { moveCarry(p, k) } }
  func dropCarried() { if carriedFixture != nil { dropFixture() } else { dropCarry() } }
  /// The design's items as they look now, with whatever is being carried.
  var shownItems: [PlacedItem] {
    if let f = carriedFixture { return f.preview }
    guard let c = carry, c.moving != nil else { return items }
    let areas = c.piece.rooms.map { c.piece.polygon($0) }
    return items.map { i in var i = i; if areas.contains(where: { Geo.contains($0, i.position) }) { i.position += c.shift }; return i }
  }

  /// One undo step for the walls and, when a room moved, the furniture and paint in it.
  private func commit(_ next: FloorPlan, lifted: Carry?, name: String, mirrored: Bool = false, _ move: (inout PlacedItem) -> Void) {
    session.edit(name) { p in
      let old = p.plan
      p.plan = next
      if let c = lifted {
        let areas = c.piece.rooms.map { c.piece.polygon($0) }
        for i in p.designs.indices {
          var ids: Set<UUID> = []
          for item in p.designs[i].items where areas.contains(where: { Geo.contains($0, item.position) }) {
            ids.insert(item.id); ids.formUnion(p.designs[i].descendants(of: item.id).map(\.id))
          }
          for j in p.designs[i].items.indices where ids.contains(p.designs[i].items[j].id) { move(&p.designs[i].items[j]) }
          for (new, original) in c.copies { for s in WallSide.allCases { p.designs[i].wallFinishes[Design.wallKey(new, s)] = p.designs[i].wallFinishes[Design.wallKey(original, s)] } }
          if mirrored {
            for w in c.piece.walls {
              let a = Design.wallKey(w.id, .a), b = Design.wallKey(w.id, .b), f = p.designs[i].wallFinishes
              p.designs[i].wallFinishes[a] = f[b]; p.designs[i].wallFinishes[b] = f[a]
            }
          }
        }
      }
      PlanEdits.carryFinishes(from: old, to: p.plan, in: &p.designs)
    }
    tidySelection()
  }

  // MARK: Turn and flip

  func turnRoom(_ room: UUID? = nil) { change(room, "Turn room", PlanPieces.turned) { i, c in i.position = c + Vec2(-(i.position.y - c.y), i.position.x - c.x); i.rotation = Geo.normalized(angle: i.rotation - .pi / 2) } }
  func flipRoom(_ room: UUID? = nil) { change(room, "Flip room", mirrored: true, PlanPieces.mirrored) { i, c in i.position.x = 2 * c.x - i.position.x; i.rotation = Geo.normalized(angle: -i.rotation) } }

  private func change(_ room: UUID?, _ name: String, mirrored: Bool = false, _ shape: (FloorPlan, Vec2) -> FloorPlan, _ move: (inout PlacedItem, Vec2) -> Void) {
    guard let room else {
      // On the pointer: only rooms with nothing in them yet, so there is no furniture to take along.
      guard var c = carry, c.moving == nil else { return }
      let b = c.piece.bounds.map { ($0.min + $0.max) / 2 } ?? .zero
      c.piece = shape(c.piece, b); c.grab = b; c.shown = false
      carry = c
      if let p = pointer { moveCarry(p, .init()) }
      return
    }
    guard let l = PlanPieces.lift(plan, room: room), let b = l.piece.bounds else { return }
    let center = (b.min + b.max) / 2
    let turned = shape(l.piece, center)
    // Where it was, or pushed against the walls it shares.
    let tries = [Vec2.zero] + [b.min, b.max, [b.min.x, b.max.y], [b.max.x, b.min.y]].compactMap { at -> Vec2? in
      guard let n = turned.bounds else { return nil }
      return at - Vec2(at.x == b.min.x ? n.min.x : n.max.x, at.y == b.min.y ? n.min.y : n.max.y)
    }
    guard let (shift, next) = tries.lazy.compactMap({ s in PlanPieces.place(turned, shift: s, in: l.rest).map { (s, $0) } }).first else {
      workspace.toast = "There is no space to turn it here. Drag the room clear first."; return
    }
    let c = Carry(piece: l.piece, rest: l.rest, grab: center, moving: room, copies: l.copies, edit: name)
    commit(next, lifted: c, name: name, mirrored: mirrored) { move(&$0, center); $0.position += shift }
    selection = .room(room)
  }

  // MARK: Measuring

  func moveTape(_ p: Vec2, _ k: PointerKeys) {
    let from = tape.flatMap { $0.done ? nil : $0.a }, s = tapePoint(p, from: from, k)
    snap = s
    if from != nil { tape?.b = s.point }
  }
  /// Snaps to what a tape measure would touch: the faces and corners of walls.
  private func tapePoint(_ p: Vec2, from: Vec2?, _ k: PointerKeys) -> PlanSnap.Result {
    guard snaps(k) else { return .init(point: p, kind: .free) }
    let reach = 10 / scale
    let loops = shape.rooms.map(\.inner) + shape.segments.map { $0.footprint.corners }
    let edges = loops.flatMap { l in l.indices.map { (l[$0], l[($0 + 1) % l.count]) } }
    let others = loops.flatMap { $0 }.filter { c in from == nil || simd_distance(from!, c) > 0.02 }
    if let c = others.min(by: { simd_distance($0, p) < simd_distance($1, p) }), simd_distance(c, p) < reach { return .init(point: c, kind: .corner) }
    var q = p, along: Vec2?
    if let f = from {
      let v = p - f
      if abs(v.y) < max(reach, 0.1 * abs(v.x)) { q = [p.x, f.y]; along = [1, 0] } else if abs(v.x) < max(reach, 0.1 * abs(v.y)) { q = [f.x, p.y]; along = [0, 1] }
    }
    let faces = edges.compactMap { a, b -> Vec2? in
      if let along { return WallCross.point(q - along * reach, q + along * reach, a, b) }
      return Geo.closest(on: a, b, to: q).point
    }
    if let f = faces.min(by: { simd_distance($0, q) < simd_distance($1, q) }), simd_distance(f, q) < reach { return .init(point: f, kind: .wall) }
    return .init(point: q, kind: along == nil ? .free : .angle)
  }

  // MARK: Dragging in from the toolbar and panel

  /// `at` is on the canvas, or nil while the pointer is anywhere else.
  func dragIn(_ what: PlanTool, at: CGPoint?) {
    guard let at else { ghost = nil; carry?.shown = false; return }
    if what == .room { if carry == nil { startNewRoom() } } else if tool != what { draft = nil; tool = what }
    pointerMoved(at)
  }
  func dropIn(_ what: PlanTool, at: CGPoint?) {
    guard let at else { cancelCarry(); if what != .room, tool == what { tool = .select }; return }
    dragIn(what, at: at)
    // Nothing stays on the pointer after a drag, even when the spot was no good.
    if what == .room { dropCarry(); cancelCarry() } else {
      pointerDown(at); pointerUp(at)
      let picked = selection
      tool = .select; selection = picked
    }
    focusCanvas()
  }

  func dragFixture(_ type: String, at: CGPoint?) {
    guard let at else { carriedFixture?.shown = false; return }
    if carriedFixture == nil { startFixture(type) }
    pointerMoved(at)
  }
  func dropFixture(_ type: String, at: CGPoint?) {
    if at != nil { dragFixture(type, at: at); dropFixture() }
    cancelCarry(); focusCanvas()
  }

  // MARK: Keys

  func designerKey(_ chars: String, code: UInt16) -> Bool {
    if carriedFixture != nil { if chars.lowercased() == "r" { turnFixture(); return true }; return false }
    if carry != nil {
      switch chars.lowercased() { case "r": turnRoom(); return true; case "f": flipRoom(); return true; default: return false }
    }
    guard tool == .room, box != nil else { return false }
    if code == 36 || code == 76 { typed.isEmpty ? finishBox() : typedBox(); return true }
    if code == 51 { if typed.isEmpty { box = nil } else { typed.removeLast() }; return true }
    guard let c = chars.first, c.isNumber || "'\"./ ”’cmftinxX×".contains(c), !(typed.isEmpty && !c.isNumber && c != ".") else { return false }
    typed.append(c); return true
  }
}

enum WallCross {
  /// Where two stretches cross.
  static func point(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Vec2? {
    let r = b - a, s = d - c, k = Geo.cross(r, s)
    guard abs(k) > 1e-12 else { return nil }
    let t = Geo.cross(c - a, s) / k, u = Geo.cross(c - a, r) / k
    return (0...1).contains(t) && (0...1).contains(u) ? a + r * t : nil
  }
}
