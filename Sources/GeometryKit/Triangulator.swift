import DesignCore

/// Ear clipping for simple polygons of either winding.
enum Triangulator {
  /// Index triples, counter-clockwise when x points right and y points up.
  static func triangles(_ p: [Vec2]) -> [(Int, Int, Int)] {
    var ring = Array(p.indices), out: [(Int, Int, Int)] = []
    guard p.count > 2 else { return [] }
    if Geo.signedArea(p) < 0 { ring.reverse() }
    let span = p.reduce(0.0) { max($0, abs($1.x - p[0].x), abs($1.y - p[0].y)) }, tiny = max(1e-14, span * span * 1e-10)
    func turn(_ a: Int, _ b: Int, _ c: Int) -> Double { Geo.cross(p[b] - p[a], p[c] - p[a]) }
    if ring.indices.allSatisfy({ turn(ring[$0], ring[($0 + 1) % ring.count], ring[($0 + 2) % ring.count]) > tiny }), convexOnce(p, ring) {
      return (1..<(ring.count - 1)).map { (ring[0], ring[$0], ring[$0 + 1]) }
    }
    while ring.count > 3 {
      var best: (at: Int, quality: Double)?
      for k in ring.indices {
        let a = ring[(k + ring.count - 1) % ring.count], b = ring[k], c = ring[(k + 1) % ring.count], area = turn(a, b, c)
        guard area > tiny else { continue }
        let blocked = ring.contains { q in
          q != a && q != b && q != c && p[q] != p[a] && p[q] != p[b] && p[q] != p[c]
            && turn(a, b, q) >= -tiny && turn(b, c, q) >= -tiny && turn(c, a, q) >= -tiny
        }
        if blocked { continue }
        // Prefer plump ears: slivers shade badly.
        let e = p[c] - p[a], f = p[b] - p[a], g = p[c] - p[b]
        let quality = area / max(e.x * e.x + e.y * e.y, f.x * f.x + f.y * f.y, g.x * g.x + g.y * g.y)
        if best == nil || quality > best!.quality { best = (k, quality) }
      }
      if let best {
        let k = best.at
        out.append((ring[(k + ring.count - 1) % ring.count], ring[k], ring[(k + 1) % ring.count]))
        ring.remove(at: k)
      } else {
        // Only flat or self-crossing corners are left: drop the flattest.
        let k = ring.indices.min { l, r in
          abs(turn(ring[(l + ring.count - 1) % ring.count], ring[l], ring[(l + 1) % ring.count])) < abs(turn(ring[(r + ring.count - 1) % ring.count], ring[r], ring[(r + 1) % ring.count]))
        }!
        ring.remove(at: k)
      }
    }
    if turn(ring[0], ring[1], ring[2]) > tiny { out.append((ring[0], ring[1], ring[2])) }
    return out
  }
  /// All left turns and only one lap (a pentagram also turns left everywhere).
  private static func convexOnce(_ p: [Vec2], _ ring: [Int]) -> Bool {
    var flips = 0
    for k in ring.indices {
      let d = p[ring[(k + 1) % ring.count]].x - p[ring[k]].x, e = p[ring[(k + 2) % ring.count]].x - p[ring[(k + 1) % ring.count]].x
      if (d >= 0) != (e >= 0) { flips += 1 }
    }
    return flips <= 2
  }
}
