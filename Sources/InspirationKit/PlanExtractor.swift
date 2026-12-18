import CoreGraphics
import DesignCore
import Foundation

/// Finds a first draft of walls, openings and room names in a picture of a floor plan.
/// Level and upright walls only: slanted and curved ones are left for the user to draw.
public enum PlanExtractor {
  /// Empty when the picture does not look like a floor plan. Tuned to miss a wall rather than invent one.
  public static func draft(_ image: CGImage, outlinedWalls: Bool = false) async -> PlanDraft {
    guard let found = analyse(image, outlined: outlinedWalls), !Task.isCancelled else { return PlanDraft() }
    let lines = if let picture = found.picture.cgImage { await PlanText.read(picture) } else { [PlanText.Line]() }
    return found.draft(lines)
  }

  struct Analysis {
    var picture: GrayImage, turn: Turn, plan: WallFinder

    func draft(_ lines: [PlanText.Line]) -> PlanDraft {
      var out = PlanDraft()
      func original(_ x: Double, _ y: Double) -> Vec2 { turn.source(x, y) / picture.scale }
      // Lettering heavy enough to pass for walls sits inside a text box.
      let text = lines.filter { $0.text.filter(\.isLetter).count > 2 }.map { $0.box.insetBy(dx: -4, dy: -4) }
      for w in plan.walls {
        let (p, q) = w.vertical ? ((w.c, w.a), (w.c, w.b)) : ((w.a, w.c), (w.b, w.c))
        if text.contains(where: { $0.contains(CGPoint(x: p.0, y: p.1)) && $0.contains(CGPoint(x: q.0, y: q.1)) }) { continue }
        out.walls.append(.init(a: original(p.0, p.1), b: original(q.0, q.1), thickness: w.t / picture.scale, confidence: plan.confidence(w)))
        for g in w.gaps {
          // Side A is right of a wall drawn downwards and above one drawn rightwards.
          out.openings.append(.init(wall: out.walls.count - 1, kind: g.kind, offset: ((g.from + g.to) / 2 - w.a) / picture.scale, width: (g.to - g.from) / picture.scale,
                                    hingeAtStart: g.hingeAtStart, swing: (g.side > 0) == w.vertical ? .a : .b, confidence: g.confidence))
        }
      }
      var sizes: [(printed: (Double, Double), pixels: (Double, Double))] = [], named: [Int32: [PlanDraft.RoomLabel]] = [:]
      for l in lines {
        guard let id = plan.room(at: l.box.midX, l.box.midY), let r = plan.rooms.first(where: { $0.id == id }) else { continue }
        if let d = PlanText.dimensions(l.text) { sizes.append((d, ((r.x1 - r.x0) / picture.scale, (r.y1 - r.y0) / picture.scale))) }
        if let n = PlanText.roomName(l.text) { named[id, default: []].append(.init(text: n, kind: PlanText.kind(n), center: original(l.box.midX, l.box.midY))) }
      }
      // Recognised names win; an unknown word is kept only when it is the room's single label.
      for id in named.keys.sorted() {
        let all = named[id] ?? [], known = all.filter { $0.kind != nil }
        out.labels += known.isEmpty ? (all.count == 1 ? all : []) : known
      }
      out.metresPerPixel = PlanText.scale(sizes)
      return out
    }
  }

  static func analyse(_ image: CGImage, outlined: Bool) -> Analysis? {
    guard let raw = GrayImage(image) else { return nil }
    let noisy = raw.isNoisy, calm = noisy ? raw.blurred() : raw, flat = calm.flattened()
    let turn = Turn(degrees: flat.ink(below: flat.thresholds()[0]).tilt(), w: raw.w, h: raw.h)
    let level = turn.degrees == 0 ? flat : flat.rotated(turn)
    var found = search(level, outlined: outlined, noisy: noisy)
    if !outlined, found?.rooms.isEmpty ?? true, let other = search(level, outlined: true, noisy: noisy), other.rooms.count > 1 { found = other }
    guard let best = found else { return nil }
    // Without one closed room there is nothing to tell a plan from any other picture.
    guard !best.rooms.isEmpty, best.walls.count >= 4, best.openShare < 0.6, best.walls.count < 10 || best.crowding < 0.5 else { return nil }
    return Analysis(picture: turn.degrees == 0 ? calm : calm.rotated(turn), turn: turn, plan: best)
  }

  /// Wall darkness and width vary between drawings, so try several and keep the most convincing plan.
  private static func search(_ level: GrayImage, outlined: Bool, noisy: Bool) -> WallFinder? {
    var tries: [(plan: WallFinder, score: Double)] = []
    for (n, t) in level.thresholds().enumerated() {
      let ink = level.ink(below: t), share = ink.inkShare
      guard share > 0.002, share < 0.5 else { continue }
      let faint = level.ink(below: t + Int(Double(250 - t) * 0.45)), soft = faint.inkShare < 1.8 * share ? faint : ink
      let line = ink.lineWidth(), filled = outlined ? ink.fillingCavities() : ink
      for k in [5, 7, 10, 14, 20] where Double(k) > 1.5 * Double(line) {
        if Task.isCancelled { return nil }
        let f = WallFinder(ink: filled, soft: soft, minWidth: k, lineWidth: line)
        // The plain two-level split is right for most drawings, so the others must do clearly better.
        // Tinted floors leave very thick or very pale false walls.
        tries.append((f, f.score * (n == 0 ? 1 : 0.75) * (f.T > 0.035 * Double(min(level.w, level.h)) || f.paleness(in: level) > 212 ? 0.4 : 1)))
      }
    }
    let top = tries.map(\.score).max() ?? 0
    guard top > 0 else { return nil }
    // Of nearly equal answers, the widest minimum lets in the least furniture.
    return tries.filter { $0.score > 0.93 * top }.max { $0.plan.minWidth < $1.plan.minWidth }?.plan
  }
}
