import DesignCore
import Foundation
import simd

/// Where a person can walk. A 10 cm grid with one machine word per row, filled many cells at a time.
struct ReachGrid {
  let origin: Vec2, cell: Double, width: Int, height: Int
  /// Cells far enough from the walls for a person of this radius.
  let open: [UInt128]
  let radius: Double, start: (x: Int, y: Int)?
  var free: [UInt128], seen: [UInt128]

  /// Half a cell of slack by default, because the grid is coarse.
  let slack: Double

  init(_ s: RoomSpace, radius: Double, cell smallest: Double = 0.1, slack: Double = 0.5) {
    let b = s.bounds, cell = max(smallest, max(b.w, b.h) / 126)
    let w = min(127, Int(b.w / cell) + 1), h = Int(b.h / cell) + 1
    var rows = [UInt128](repeating: 0, count: h)
    let solid = s.obstacles.filter { $0.from < 1.8 }.map { $0.rect.grown(radius) }
    for y in 0..<h {
      for x in 0..<w {
        let p = Vec2(b.x0, b.y0) + Vec2(Double(x) + 0.5, Double(y) + 0.5) * cell
        if s.contains(p), distance(p, toPolygon: s.inner).0 >= radius - cell * slack, !solid.contains(where: { $0.contains(p) }) { rows[y] |= 1 << UInt128(x) }
      }
    }
    for d in s.doors { // A doorway is always walkable.
      let x = Int((d.entry.x - b.x0) / cell), y = Int((d.entry.y - b.y0) / cell)
      if x >= 0, x < w, y >= 0, y < h { rows[y] |= 1 << UInt128(x) }
    }
    self.cell = cell; self.slack = slack; self.radius = radius; width = w; height = h; open = rows; free = rows; seen = rows; origin = [b.x0, b.y0]
    if let d = s.doors.first { start = (min(w - 1, max(0, Int((d.entry.x - b.x0) / cell))), min(h - 1, max(0, Int((d.entry.y - b.y0) / cell)))) }
    else { start = nil }
  }
  @inline(__always) private func span(_ a: Double, _ b: Double, _ n: Int) -> (Int, Int) { // Cells whose centre is in a...b.
    (max(0, Int((a / cell - 0.5).rounded(.up))), min(n - 1, Int((b / cell - 0.5).rounded(.down))))
  }
  @inline(__always) private func mask(_ a: Int, _ b: Int) -> UInt128 { ((1 << UInt128(b - a + 1)) - 1) << UInt128(a) }
  mutating func clear() { for i in 0..<height { free[i] = open[i] } }
  mutating func block(_ r: Rect) {
    let m = radius - cell * slack, (a, b) = span(r.x0 - m - origin.x, r.x1 + m - origin.x, width), (c, d) = span(r.y0 - m - origin.y, r.y1 + m - origin.y, height)
    guard a <= b, c <= d else { return }
    let k = ~mask(a, b)
    for y in c...d { free[y] &= k }
  }
  mutating func flood() {
    for y in 0..<height { seen[y] = 0 }
    var s = start
    if s == nil { // No door: start wherever there is most open floor.
      var most = 0
      for y in 0..<height where free[y].nonzeroBitCount > most { most = free[y].nonzeroBitCount; s = (free[y].trailingZeroBitCount, y) }
    }
    guard let s else { return }
    seen[s.y] = spread((1 << UInt128(s.x)) & free[s.y], free[s.y])
    var changed = true
    while changed {
      changed = false
      for y in 0..<height { if step(y) { changed = true } }
      if !changed { break }
      changed = false
      for y in stride(from: height - 1, through: 0, by: -1) { if step(y) { changed = true } }
    }
  }
  @inline(__always) private mutating func step(_ y: Int) -> Bool {
    let f = free[y]
    var v = seen[y]
    if y > 0 { v |= seen[y - 1] }
    if y < height - 1 { v |= seen[y + 1] }
    v &= f
    if v == 0 || v == seen[y] { return false }
    seen[y] = spread(v, f)
    return true
  }
  /// Every free cell in the row connected to `v`.
  @inline(__always) private func spread(_ v: UInt128, _ f: UInt128) -> UInt128 {
    var up = v, p = f, down = v, q = f
    var n: UInt128 = 1
    while n < 128 { up |= p & (up << n); p &= p << n; down |= q & (down >> n); q &= q >> n; n <<= 1 }
    return up | down
  }
  /// True when some reached cell is within `d` of the box.
  func reaches(_ r: Rect, within d: Double) -> Bool {
    let (a, b) = span(r.x0 - d - origin.x, r.x1 + d - origin.x, width), (c, e) = span(r.y0 - d - origin.y, r.y1 + d - origin.y, height)
    guard a <= b, c <= e else { return false }
    for y in c...e {
      var v = seen[y] & mask(a, b)
      while v != 0 {
        let x = v.trailingZeroBitCount; v &= v - 1
        let p = origin + Vec2(Double(x) + 0.5, Double(y) + 0.5) * cell
        if Rect(p.x, p.y, p.x, p.y).gap(r) <= d { return true }
      }
    }
    return false
  }
  func touches(_ r: Rect) -> Bool {
    let (a, b) = span(r.x0 - origin.x, r.x1 - origin.x, width), (c, d) = span(r.y0 - origin.y, r.y1 - origin.y, height)
    guard a <= b, c <= d else { return false }
    let k = mask(a, b)
    for y in c...d where seen[y] & k != 0 { return true }
    return false
  }
}
