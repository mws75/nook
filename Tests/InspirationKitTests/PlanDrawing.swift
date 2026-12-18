import CoreGraphics
import CoreText
import DesignCore
import Foundation
@testable import InspirationKit

/// How a drawn test plan looks.
struct PlanStyle {
  enum Text { case metres, feet, centimetres, none }
  var pxPerCm = 1.5, outer = 20.0, inner = 10.0, line = 2.0
  var wall = 0.1, hollow = false
  /// Pastel fills for rooms.
  var tinted = false
  var furniture = true
  /// Counters and stairs filled with grey or black.
  var filled = false
  var text = Text.metres, font = "Helvetica", title = false
  var skew = 0.0, noise = 0.0, blur = 0.0, shade = 0.0
}

/// A random apartment with known walls, openings and rooms, in centimetres.
struct SamplePlan {
  struct Edge { var v: Bool, c, a, b: Double, outer: Bool }
  struct Hole { var v: Bool, c, a, b: Double, kind: Opening.Kind, outer: Bool, start = true, side = 1.0 }
  var rooms: [CGRect] = [], names: [String] = [], edges: [Edge] = [], holes: [Hole] = []
  var size = CGSize.zero
  static let margin = 110.0

  init(seed: UInt64, rooms target: Int, lShaped: Bool) {
    var g = SplitMix64(seed: seed)
    let area = Double(target) * .random(in: 10...15, using: &g) * 10_000, ratio = Double.random(in: 0.8...1.6, using: &g)
    size = CGSize(width: (area * ratio).squareRoot().rounded(), height: (area / ratio).squareRoot().rounded())
    rooms = [CGRect(origin: .zero, size: size)]
    while rooms.count < target + (lShaped ? 1 : 0) {
      guard let i = rooms.indices.filter({ max(rooms[$0].width, rooms[$0].height) > 340 }).max(by: { rooms[$0].width * rooms[$0].height < rooms[$1].width * rooms[$1].height }) else { break }
      let r = rooms.remove(at: i), f = Double.random(in: 0.38...0.62, using: &g)
      if r.width > r.height { let x = (r.width * f).rounded(); rooms += [CGRect(x: r.minX, y: r.minY, width: x, height: r.height), CGRect(x: r.minX + x, y: r.minY, width: r.width - x, height: r.height)] }
      else { let y = (r.height * f).rounded(); rooms += [CGRect(x: r.minX, y: r.minY, width: r.width, height: y), CGRect(x: r.minX, y: r.minY + y, width: r.width, height: r.height - y)] }
    }
    if lShaped, let i = rooms.firstIndex(where: { $0.maxX == size.width && $0.minY == 0 }) { rooms.remove(at: i) }
    let pool = ["LIVING ROOM", "KITCHEN", "BEDROOM 1", "BATHROOM", "BEDROOM 2", "HALL", "OFFICE", "DINING", "CLOSET", "BEDROOM 3"]
    names = rooms.indices.map { pool[$0 % pool.count] }
    build(&g)
  }

  private mutating func build(_ g: inout SplitMix64) {
    func at(_ v: Bool, _ c: Double, _ m: Double) -> Int? { rooms.firstIndex { $0.contains(v ? CGPoint(x: c, y: m) : CGPoint(x: m, y: c)) } }
    var group = Array(rooms.indices), entrance = false, spans: [(Edge, Int?, Int?)] = []
    func root(_ i: Int) -> Int { var i = i; while group[i] != i { i = group[i] }; return i }
    for v in [true, false] {
      for c in Set(rooms.flatMap { v ? [$0.minX, $0.maxX] : [$0.minY, $0.maxY] }).sorted() {
        let cuts = Set(rooms.flatMap { v ? [$0.minY, $0.maxY] : [$0.minX, $0.maxX] }).sorted()
        for (a, b) in zip(cuts, cuts.dropFirst()) {
          let l = at(v, c - 1, (a + b) / 2), r = at(v, c + 1, (a + b) / 2)
          guard l != r else { continue }
          let outer = l == nil || r == nil
          if let k = spans.indices.last, spans[k].0.v == v, spans[k].0.c == c, spans[k].0.b == a, spans[k].1 == l, spans[k].2 == r { spans[k].0.b = b }
          else { spans.append((Edge(v: v, c: c, a: a, b: b, outer: outer), l, r)) }
        }
      }
    }
    for (e, l, r) in spans {
      if let k = edges.indices.last, edges[k].v == e.v, edges[k].c == e.c, edges[k].b == e.a, edges[k].outer == e.outer { edges[k].b = e.b } else { edges.append(e) }
      let free = e.b - e.a - 40
      func hole(_ w: Double, _ kind: Opening.Kind, _ side: Double) {
        let a = e.a + 20 + Double.random(in: 0...max(0, free - w), using: &g)
        holes.append(Hole(v: e.v, c: e.c, a: a.rounded(), b: (a + w).rounded(), kind: kind, outer: e.outer, start: .random(using: &g), side: side))
      }
      if let l, let r {
        if root(l) != root(r), free > 90 { group[root(l)] = root(r); hole(.random(in: 72...90, using: &g), .random(in: 0..<5, using: &g) == 0 ? .passage : .door, .random(using: &g) ? 1 : -1) }
      } else if !entrance, free > 100 { entrance = true; hole(92, .door, l == nil ? 1 : -1) }
      else if free > 90, .random(in: 0..<4, using: &g) > 0 { hole(min(free, .random(in: 80...200, using: &g)), .window, 1) }
    }
  }

  func draw(_ s: PlanStyle, seed: UInt64 = 5) -> CGImage {
    var rng = SplitMix64(seed: seed)
    let k = s.pxPerCm, m = Self.margin, w = Int((size.width + 2 * m) * k), h = Int((size.height + 2 * m) * k)
    let image = Draw.canvas(w, h) { g in
      g.translateBy(x: 0, y: Double(h)); g.scaleBy(x: k, y: -k); g.translateBy(x: m, y: m)
      let px = 1 / k
      func band(_ v: Bool, _ c: Double, _ a: Double, _ b: Double, _ t: Double) -> CGRect { v ? CGRect(x: c - t / 2, y: a, width: t, height: b - a) : CGRect(x: a, y: c - t / 2, width: b - a, height: t) }
      func line(_ p: [(Double, Double)]) { g.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }); g.strokePath() }
      let tints = ["#F6E7D2", "#DDEBF3", "#E4F0DC", "#F3E1E6"].compactMap { RGB(hex: $0) }
      if s.tinted { for (i, r) in rooms.enumerated() { g.setFillColor(Draw.color(tints[i % 4])); g.fill(r) } }

      g.setStrokeColor(gray: 0.15, alpha: 1); g.setLineWidth(s.line * px)
      if s.furniture { for r in rooms { furnish(g, r, s, &rng) } }

      let ink = CGColor(gray: s.wall, alpha: 1), paper = CGColor(gray: 1, alpha: 1)
      func thickness(_ outer: Bool) -> Double { outer ? s.outer : s.inner }
      // Outer walls last, so inner walls stop at their inside face as in real drawings.
      let ordered = edges.sorted { !$0.outer && $1.outer }
      if s.hollow {
        let pen = max(2, s.line * 1.6) * px
        for e in ordered { let t = thickness(e.outer); g.setFillColor(ink); g.fill(band(e.v, e.c, e.a - t / 2, e.b + t / 2, t).insetBy(dx: -pen / 2, dy: -pen / 2)) }
        for e in ordered { let t = thickness(e.outer); g.setFillColor(paper); g.fill(band(e.v, e.c, e.a - t / 2, e.b + t / 2, t).insetBy(dx: pen / 2, dy: pen / 2)) }
      } else { g.setFillColor(ink); for e in ordered { let t = thickness(e.outer); g.fill(band(e.v, e.c, e.a - t / 2, e.b + t / 2, t)) } }

      for o in holes {
        let t = thickness(o.outer), pad = s.hollow ? 3 * s.line * px : 2 * px
        g.setFillColor(paper); g.fill(band(o.v, o.c, o.a, o.b, t + pad))
        func p(_ along: Double, _ across: Double) -> (Double, Double) { o.v ? (o.c + across, along) : (along, o.c + across) }
        if s.hollow { for e in [o.a, o.b] { line([p(e, -t / 2), p(e, t / 2)]) } }
        switch o.kind {
        case .window, .slidingDoor, .frenchDoor: for d in [-t / 2, 0, t / 2] { line([p(o.a, d), p(o.b, d)]) }
        case .door:
          let hinge = o.start ? o.a : o.b, dir = o.start ? 1.0 : -1.0, r = o.b - o.a
          line([p(hinge, 0), p(hinge, o.side * r)])
          line(stride(from: 0.0, through: 90, by: 3).map { a in p(hinge + dir * r * cos(a * .pi / 180), o.side * r * sin(a * .pi / 180)) })
        case .passage: break
        }
      }
      label(g, s)
    }
    return s.skew == 0 && s.noise == 0 && s.blur == 0 && s.shade == 0 ? image : photograph(image, s, &rng)
  }

  private func furnish(_ g: CGContext, _ r: CGRect, _ s: PlanStyle, _ rng: inout SplitMix64) {
    let i = r.insetBy(dx: s.outer / 2 + 6, dy: s.outer / 2 + 6)
    guard i.width > 120, i.height > 120 else { return }
    switch Int.random(in: 0..<5, using: &rng) {
    case 0: // bed with pillows
      let b = CGRect(x: i.midX - 70, y: i.minY, width: min(140, i.width), height: min(200, i.height * 0.7))
      g.stroke(b); g.stroke(CGRect(x: b.minX + 10, y: b.minY + 8, width: 50, height: 30)); g.stroke(CGRect(x: b.minX + 75, y: b.minY + 8, width: 50, height: 30))
    case 1: // counter along a wall
      let c = CGRect(x: i.minX - 6, y: i.maxY - 54, width: i.width * 0.8, height: 60)
      if s.filled { g.setFillColor(gray: 0.55, alpha: 1); g.fill(c) }
      g.stroke(c); g.strokeEllipse(in: CGRect(x: c.minX + 30, y: c.minY + 12, width: 36, height: 36))
    case 2: // stairs
      for n in 0..<8 { g.stroke(CGRect(x: i.minX, y: i.minY + Double(n) * 12, width: 80, height: 12)) }
      if s.filled { g.setFillColor(gray: 0, alpha: 1); g.fill(CGRect(x: i.maxX - 45, y: i.maxY - 45, width: 40, height: 40)) }
    case 3: // round table and chairs
      g.strokeEllipse(in: CGRect(x: i.midX - 45, y: i.midY - 45, width: 90, height: 90))
      for d in [-70.0, 45] { g.stroke(CGRect(x: i.midX + d, y: i.midY - 12, width: 25, height: 25)) }
    default: // sofa and floor tiles
      g.stroke(CGRect(x: i.minX, y: i.midY - 80, width: 85, height: 160)); g.stroke(CGRect(x: i.minX, y: i.midY - 80, width: 20, height: 160))
      for n in 0..<5 { g.addLines(between: [CGPoint(x: i.maxX - 90, y: i.minY + Double(n) * 22), CGPoint(x: i.maxX, y: i.minY + Double(n) * 22)]); g.strokePath() }
    }
  }

  private func label(_ g: CGContext, _ s: PlanStyle) {
    func write(_ t: String, _ x: Double, _ y: Double, _ size: Double) {
      let f = CTFontCreateWithName(s.font as CFString, size, nil)
      let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): f]))
      let w = CTLineGetTypographicBounds(l, nil, nil, nil)
      g.saveGState(); g.translateBy(x: x - w / 2, y: y); g.scaleBy(x: 1, y: -1); g.textMatrix = .identity; g.textPosition = .zero; CTLineDraw(l, g); g.restoreGState()
    }
    if s.title { write("FLOOR PLAN", size.width / 2, -50, 46); g.setFillColor(gray: 0, alpha: 1); for i in 0..<3 { g.fill(CGRect(x: Double(i) * 100, y: size.height + 60, width: 50, height: 10)) } }
    guard s.text != .none else { return }
    for (i, r) in rooms.enumerated() {
      write(names[i], r.midX, r.midY - 4, 17)
      guard min(r.width, r.height) > 170 else { continue }
      // Inner sizes: walls take half their thickness from each side.
      func inner(_ lo: Double, _ hi: Double, _ v: Bool) -> Double {
        func t(_ c: Double) -> Double { (edges.first { $0.v == v && $0.c == c && $0.a < (v ? r.midY : r.midX) && $0.b > (v ? r.midY : r.midX) }?.outer ?? false) ? s.outer : s.inner }
        return hi - lo - (t(lo) + t(hi)) / 2
      }
      let w = inner(r.minX, r.maxX, true) / 100, d = inner(r.minY, r.maxY, false) / 100
      func feet(_ m: Double) -> String { let n = Int((m / 0.0254).rounded()); return "\(n / 12)'\(n % 12)\"" }
      switch s.text {
      case .metres: write(String(format: "%.2f x %.2f m", w, d), r.midX, r.midY + 18, 15)
      case .feet: write("\(feet(w)) x \(feet(d))", r.midX, r.midY + 18, 15)
      case .centimetres: write("\(Int((w * 100).rounded())) x \(Int((d * 100).rounded()))", r.midX, r.midY + 18, 15)
      case .none: break
      }
    }
  }

  /// Tilt, blur, uneven light, noise and JPEG, like a phone picture of a printout.
  private func photograph(_ image: CGImage, _ s: PlanStyle, _ rng: inout SplitMix64) -> CGImage {
    guard var g = GrayImage(full: image) else { return image }
    if s.skew != 0 { g = g.rotated(Turn(degrees: s.skew, w: g.w, h: g.h)) }
    if s.blur > 0 { g = g.blurred() }
    for y in 0..<g.h { for x in 0..<g.w {
      let light = 1 - s.shade * Double(x + y) / Double(g.w + g.h), n = s.noise * (Double.random(in: -1...1, using: &rng) + .random(in: -1...1, using: &rng))
      g.p[y * g.w + x] = UInt8(min(255, max(0, Double(g.p[y * g.w + x]) * light + n)))
    } }
    guard let c = g.cgImage, let d = Draw.encode(c, "public.jpeg", [kCGImageDestinationLossyCompressionQuality: 0.5]) else { return image }
    return ImageLoader.load(d) ?? image
  }
}
import ImageIO
extension GrayImage {
  /// Original size, for drawing tests.
  init?(full image: CGImage) {
    var b = [UInt8](repeating: 255, count: image.width * image.height)
    guard let g = CGContext(data: &b, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
    g.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    self.init(w: image.width, h: image.height, p: b)
  }
}

/// How well a draft matches the drawing, in lengths rather than counts.
struct PlanScore: CustomStringConvertible {
  var found = 0.0, real = 0.0, right = 0.0, drafted = 0.0
  var openingsRight = 0, openingsReal = 0, openingsDrafted = 0, rooms = 0, roomsReal = 0
  var recall: Double { found / max(1, real) }
  var precision: Double { drafted == 0 ? 1 : right / drafted }
  var scaleError: Double?
  var missed = ""
  var description: String {
    String(format: "walls found %3.0f%% correct %3.0f%%  openings %d/%d (%d drafted)  labels %d/%d  scale %@", recall * 100, precision * 100, openingsRight, openingsReal, openingsDrafted, rooms, roomsReal,
           scaleError.map { String(format: "%.1f%%", $0 * 100) } ?? "-")
  }

  init() {}
  /// `turn` undoes the test's own tilt.
  init(_ d: PlanDraft, _ p: SamplePlan, _ s: PlanStyle, _ image: CGImage) {
    let t = Turn(degrees: s.skew, w: image.width, h: image.height)
    func cm(_ q: Vec2) -> Vec2 { (s.skew == 0 ? q : t.source(q.x, q.y)) / s.pxPerCm - Vec2(repeating: SamplePlan.margin) }
    let walls = d.walls.map { w -> (v: Bool, c: Double, a: Double, b: Double) in
      let a = cm(w.a), b = cm(w.b), v = abs(a.x - b.x) < abs(a.y - b.y)
      return v ? (v, (a.x + b.x) / 2, a.y, b.y) : (v, (a.y + b.y) / 2, a.x, b.x)
    }
    let near = 6.0
    for e in p.edges { real += e.b - e.a; for q in stride(from: e.a + 1, to: e.b, by: 2) where walls.contains(where: { $0.v == e.v && abs($0.c - e.c) < near && $0.a - 2 <= q && q <= $0.b + 2 }) { found += 2 } }
    for w in walls { drafted += w.b - w.a; for q in stride(from: w.a + 1, to: w.b, by: 2) where p.edges.contains(where: { $0.v == w.v && abs($0.c - w.c) < near && $0.a - 3 <= q && q <= $0.b + 3 }) { right += 2 } }
    found = min(found, real); right = min(right, drafted)
    let holes = d.openings.map { o -> SamplePlan.Hole in
      let w = walls[o.wall], m = w.a + o.offset / s.pxPerCm, h = o.width / s.pxPerCm / 2
      return .init(v: w.v, c: w.c, a: m - h, b: m + h, kind: o.kind, outer: false, start: o.hingeAtStart, side: (o.swing == .a) == w.v ? 1 : -1)
    }
    openingsReal = p.holes.count; openingsDrafted = holes.count
    let hit = p.holes.filter { g in holes.contains { $0.v == g.v && abs($0.c - g.c) < near + 2 && abs($0.a - g.a) < 9 && abs($0.b - g.b) < 9 && $0.kind == g.kind && (g.kind != .door || $0.start == g.start && $0.side == g.side) } }
    openingsRight = hit.count
    missed = p.holes.filter { g in !hit.contains { $0.c == g.c && $0.a == g.a && $0.v == g.v } }.map { g in
      let got = holes.first { $0.v == g.v && abs($0.c - g.c) < 12 && $0.a < g.b && $0.b > g.a }
      return "\(g.kind)\(g.v ? "V" : "H") \(Int(g.c)):\(Int(g.a))-\(Int(g.b)) -> " + (got.map { "\($0.kind) \(Int($0.c)):\(Int($0.a))-\(Int($0.b))\($0.start == g.start ? "" : " hinge")\($0.side == g.side ? "" : " side")" } ?? "none")
    }.joined(separator: "; ") + holes.filter { h in !p.holes.contains { $0.v == h.v && abs($0.c - h.c) < 12 && $0.a < h.b && $0.b > h.a } }.map { " EXTRA \($0.kind)\($0.v ? "V" : "H") \(Int($0.c)):\(Int($0.a))-\(Int($0.b))" }.joined()
    roomsReal = s.text == .none ? 0 : p.rooms.count
    rooms = s.text == .none ? 0 : p.rooms.indices.filter { i in d.labels.contains { l in let c = cm(l.center); return p.rooms[i].contains(CGPoint(x: c.x, y: c.y)) && l.kind != nil } }.count
    scaleError = d.metresPerPixel.map { abs($0 * s.pxPerCm * 100 - 1) }
  }
}

/// Draws the draft over the picture: walls green, doors orange, windows blue, passages grey.
func overlay(_ d: PlanDraft, _ image: CGImage) -> CGImage {
  Draw.canvas(image.width, image.height) { g in
    g.setAlpha(0.45); g.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); g.setAlpha(1)
    g.translateBy(x: 0, y: Double(image.height)); g.scaleBy(x: 1, y: -1)
    func p(_ v: Vec2) -> CGPoint { CGPoint(x: v.x, y: v.y) }
    for w in d.walls { g.setStrokeColor(Draw.color(w.confidence > 0.7 ? RGB("#12934F") : RGB("#D02020"))); g.setLineWidth(max(3, w.thickness * 0.5)); g.addLines(between: [p(w.a), p(w.b)]); g.strokePath() }
    for o in d.openings {
      let w = d.walls[o.wall], u = simd_normalize(w.b - w.a), m = w.a + u * o.offset, n = o.swing == .a ? Vec2(u.y, -u.x) : Vec2(-u.y, u.x)
      g.setStrokeColor(Draw.color(o.kind == .door ? RGB("#F08000") : o.kind == .window ? RGB("#2070E0") : o.kind == .slidingDoor ? RGB("#A030C0") : RGB("#707070")))
      g.setLineWidth(max(3, w.thickness * 0.6)); g.addLines(between: [p(m - u * o.width / 2), p(m + u * o.width / 2)]); g.strokePath()
      if o.kind == .door { let h = m + u * (o.hingeAtStart ? -1 : 1) * o.width / 2; g.setLineWidth(3); g.addLines(between: [p(h), p(h + n * o.width)]); g.strokePath() }
    }
    for l in d.labels { g.setFillColor(Draw.color(RGB("#D010A0"))); g.fillEllipse(in: CGRect(x: l.center.x - 6, y: l.center.y - 6, width: 12, height: 12)) }
  }
}
import simd
