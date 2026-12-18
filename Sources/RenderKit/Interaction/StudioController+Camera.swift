import AppKit
import DesignCore
import Foundation
import simd

extension StudioController {
  /// The whole home from above and in front.
  func overview() -> StudioCamera {
    var c = homeCamera ?? camera
    c.ortho = false; c.fovY = StudioCamera.dollhouseFov; c.pitch = min(1.2, max(0.5, c.pitch))
    c.frame(plan.corners.flatMap { $0.position.post(0, 2.2) }, size, margin: 0.1)
    return c
  }
  func animate(to c: StudioCamera, _ seconds: Float = 0.32) {
    if reduceMotion { tween = nil; camera = c } else { tween = (camera, c, 0, seconds) }
    redraw()
  }
  func change(to view: ViewMode, animated: Bool = true) {
    let old = shownView
    shownView = view
    if old == .dollhouse { homeCamera = tween?.to ?? camera }
    var c = camera
    switch view {
    case .dollhouse:
      c = homeCamera ?? overview()
      // Come back over the spot the user was looking at.
      if old == .walk { c.target = [camera.position.x, c.target.y, camera.position.z] }
    case .top:
      if old == .walk { c = homeCamera ?? overview() }
      c.pitch = .pi / 2; c.yaw = (c.yaw / (.pi / 2)).rounded() * .pi / 2; c.fovY = StudioCamera.dollhouseFov; c.ortho = true
      c.frame(plan.corners.map(\.position.floor), size, margin: 0.1)
    case .walk:
      let looking = camera.target.plan, inside = plan.room(at: looking) ?? workspace.room.flatMap(plan.room) ?? plan.rooms.first
      var spot = looking
      if let r = inside {
        // Come in at the free corner nearest the camera and face the room, so the view does not swing round.
        let poly = plan.polygon(r), mid = Geo.centroid(poly), from = camera.position.plan
        let corners = poly.map { walker.settle($0 + simd_normalize(mid - $0 + Vec2(1e-9, 0)) * min(0.9, simd_distance(mid, $0) * 0.5)) }.filter { q in
          Geo.contains(poly, q) && !design.items.contains { $0.asset.support == .floor && $0.footprint.contains(q) }
        }
        spot = corners.min { simd_distance($0, from) < simd_distance($1, from) } ?? mid
        let d = mid - spot
        if simd_length(d) > 0.2 { c.yaw = Float(atan2(-d.x, -d.y)) }
      }
      spot = walker.settle(spot)
      c.target = [Float(spot.x), StudioCamera.eyeHeight, Float(spot.y)]; c.distance = 0; c.pitch = 0.14; c.fovY = StudioCamera.walkFov; c.ortho = false
      hover = nil
    }
    if animated { animate(to: c, 0.4) } else { tween = nil; camera = c }
    held = []
  }
  func stepCamera(_ dt: Float) -> Bool {
    if var t = tween {
      t.t = min(1, t.t + dt / t.seconds)
      camera = StudioCamera.mix(t.from, t.to, 1 - pow(1 - t.t, 3))
      tween = t.t >= 1 ? nil : t
      if tween == nil { camera = t.to }
    }
    if !held.isEmpty { moveByKeys(dt) }
    return tween != nil || !held.isEmpty
  }
  private func moveByKeys(_ dt: Float) {
    func axis(_ plus: Character, _ minus: Character) -> Float { (held.contains(plus) ? 1 : 0) - (held.contains(minus) ? 1 : 0) }
    let x = axis("d", "a"), z = axis("s", "w"), turn = axis("q", "e")
    if shownView == .walk {
      walk(right: Double(x) * Double(dt) * (fast ? 3 : 1.5), back: Double(z) * Double(dt) * (fast ? 3 : 1.5))
      camera.yaw += turn * dt * 1.7
    } else {
      if fast { camera.orbit(dx: 0, dy: Double(-z * dt * 160)) } else {
        let d = simd_quatf(angle: camera.yaw, axis: [0, 1, 0]).act([x, 0, z]) * camera.distance * 0.75 * dt
        camera.target += d
      }
      camera.yaw += turn * dt * 1.7
      let zoom = axis("x", "z")
      if zoom != 0 { camera.zoom(exp(zoom * dt * 1.5), at: CGPoint(x: size.width / 2, y: size.height / 2), size) }
      camera.clamp(to: plan.bounds)
    }
    pointerFollows()
  }
  func walk(right: Double, back: Double) {
    let yaw = Double(camera.yaw), p = camera.target.plan
    let q = walker.move(p, by: Geo.rotate(Vec2(right, back), yaw))
    guard q != p, let b = plan.bounds else { return }
    camera.target.x = Float(min(b.max.x + 3, max(b.min.x - 3, q.x))); camera.target.z = Float(min(b.max.y + 3, max(b.min.y - 3, q.y)))
  }
  private func userMovesCamera() { if let t = tween { tween = nil; if t.to.ortho != camera.ortho || shownView == .walk { camera = t.to } } }
  /// A carried item stays under the pointer while the view moves.
  private func pointerFollows() { if let c = carry, c.sticky, pointerInside { moveCarry(to: pointer, snapping: c.snapping) }; redraw() }

  // MARK: gestures

  public func orbit(dx: Double, dy: Double) {
    userMovesCamera()
    if shownView == .walk { camera.look(dx: dx, dy: dy) } else { camera.orbit(dx: dx, dy: dy) }
    pointerFollows()
  }
  public func pan(dx: Double, dy: Double) {
    userMovesCamera()
    if shownView == .walk { camera.look(dx: -dx, dy: -dy) } else { camera.pan(dx: dx, dy: dy, size); camera.clamp(to: plan.bounds) }
    pointerFollows()
  }
  public func zoom(_ factor: Double, at p: CGPoint) {
    userMovesCamera()
    if shownView == .walk { walk(right: 0, back: log(factor) * 2) } else { camera.zoom(Float(factor), at: p, size); camera.clamp(to: plan.bounds) }
    pointerFollows()
  }
  /// `precise` is true for trackpads and Magic Mouse.
  public func scroll(dx: Double, dy: Double, precise: Bool, at p: CGPoint, _ m: InputModifiers) {
    if m.contains(.command) { zoom(exp(-dy * (precise ? 0.008 : 0.08)), at: p) }
    else if !precise { zoom(exp(-dy * 0.06), at: p) }
    else if m.contains(.option) { orbit(dx: -dx, dy: -dy) }
    else { pan(dx: dx, dy: dy) }
  }
  public func turn(degrees: Double) { userMovesCamera(); camera.yaw += Float(degrees * .pi / 180); pointerFollows() }

  // MARK: framing

  public func frameAll() { if shownView == .walk { workspace.view = .dollhouse; sync() } else { var c = overview(); if shownView == .top { c = camera; c.frame(plan.corners.map(\.position.floor), size, margin: 0.1) }; animate(to: c) } }
  public func frameSelection() {
    let items = design.items.filter { workspace.selection.contains($0.id) }
    guard !items.isEmpty else { frameAll(); return }
    let points = items.flatMap { i in i.footprint.corners.flatMap { $0.post(i.elevation, i.elevation + i.asset.size.y) } }
    frame(points, margin: 0.5)
  }
  public func frameRoom(_ id: UUID) {
    guard let r = plan.room(id) else { return }
    frame(plan.polygon(r).flatMap { $0.post(0, 1) }, margin: 0.14)
  }
  private func frame(_ points: [SIMD3<Float>], margin: Float) {
    if shownView == .walk { workspace.view = .dollhouse; shownView = .dollhouse; camera = homeCamera ?? overview() }
    var c = tween?.to ?? camera
    c.frame(points, size, margin: margin); c.distance = max(c.distance, 2.5); c.target.y = max(0, c.target.y)
    animate(to: c)
  }
}
