import CoreGraphics
import DesignCore
import Foundation
import simd

typealias Lab = SIMD3<Double>
extension Lab {
  var chroma: Double { (y * y + z * z).squareRoot() }
  /// Degrees, 0..<360.
  var hue: Double { let h = atan2(z, y) * 180 / .pi; return h < 0 ? h + 360 : h }
  static func hueGap(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 360); return Swift.min(d, 360 - d) }
  /// Tan and oak tones, which read as material rather than as a colour choice.
  var isWoody: Bool { (40...88).contains(hue) && chroma < 0.115 }
}

/// OKLab k-means for the main colours plus a separate pass for accents, which k-means averages away.
public enum PaletteExtractor {
  /// Deterministic. Each image has equal weight. 5 to 8 swatches with roles assigned.
  /// A neutral board gets no accent roles; see `isNeutral` and `suggestedAccents`. Empty only when there is nothing to read.
  public static func extract(_ images: [CGImage], name: String) -> Palette {
    let boards = images.map { Pixels.oklab($0, side: 160) }.filter { !$0.isEmpty }
    guard !boards.isEmpty else { return Palette(name: name, swatches: []) }
    return Palette(name: name, swatches: swatches(clusters(boards), accents(boards)))
  }

  /// True when nothing in the palette is colourful enough to be an accent.
  public static func isNeutral(_ palette: Palette) -> Bool {
    guard !palette.swatches.isEmpty else { return false }
    return !palette.swatches.contains { $0.role == .accent || $0.role == .secondAccent }
      && !palette.swatches.contains { $0.color.oklab.chroma > 0.1 }
  }

  /// Four accents that sit well with the palette, least similar to what it already has first.
  public static func suggestedAccents(for palette: Palette) -> [RGB] {
    let labs = palette.swatches.map(\.color.oklab)
    let warmth = labs.reduce(0) { $0 + $1.z } / Double(max(1, labs.count))
    let warm = [RGB("#B5563B"), RGB("#4F6B52"), RGB("#3F5D7D"), RGB("#C9973F")]
    let cool = [RGB("#3F5D7D"), RGB("#C77B58"), RGB("#5B7F73"), RGB("#D0A33C")]
    return (warmth > 0.01 ? warm : cool).enumerated().sorted {
      let (a, b) = (nearest($0.element.oklab, labs), nearest($1.element.oklab, labs))
      return abs(a - b) > 0.05 ? a > b : $0.offset < $1.offset
    }.map(\.element)
  }
  private static func nearest(_ c: Lab, _ all: [Lab]) -> Double { all.map { simd_distance($0, c) }.min() ?? 1 }

  // MARK: Clusters

  struct Cluster { var color: Lab, weight: Double }

  static func clusters(_ boards: [[Lab]], seed: UInt64 = 1) -> [Cluster] {
    var bins: [SIMD3<Int32>: (sum: Lab, weight: Double)] = [:]
    for board in boards {
      let w = 1 / Double(board.count * boards.count)
      for c in board {
        let q = (c / 0.02).rounded(.toNearestOrAwayFromZero)
        bins[SIMD3(Int32(q.x), Int32(q.y), Int32(q.z)), default: (.zero, 0)].sum += c * w
        bins[SIMD3(Int32(q.x), Int32(q.y), Int32(q.z)), default: (.zero, 0)].weight += w
      }
    }
    // Sorted because dictionary order changes between runs.
    let points = bins.sorted { ($0.key.x, $0.key.y, $0.key.z) < ($1.key.x, $1.key.y, $1.key.z) }
      .map { Cluster(color: $0.value.sum / $0.value.weight, weight: $0.value.weight) }
    return merge(kMeans(points, k: 12, seed: seed))
      .filter { $0.weight > 0.015 || ($0.color.chroma > 0.1 && $0.weight > 0.005) }
      .sorted { $0.weight > $1.weight }
  }

  private static func kMeans(_ points: [Cluster], k: Int, seed: UInt64) -> [Cluster] {
    guard let first = points.max(by: { $0.weight < $1.weight }) else { return [] }
    var rng = SplitMix64(seed: seed), centres = [first.color]
    while centres.count < min(k, points.count) {
      let d = points.map { $0.weight.squareRoot() * pow(nearest($0.color, centres), 2) }, total = d.reduce(0, +)
      guard total > 1e-12 else { break }
      var t = Double.random(in: 0..<1, using: &rng) * total, i = 0
      while i < d.count - 1 { t -= d[i]; if t <= 0 { break }; i += 1 }
      centres.append(points[i].color)
    }
    var weights = [Double](repeating: 0, count: centres.count)
    for _ in 0..<30 {
      var sums = [Lab](repeating: .zero, count: centres.count)
      weights = weights.map { _ in 0 }
      for p in points {
        var best = 0, distance = Double.infinity
        for j in centres.indices { let d = simd_distance_squared(centres[j], p.color); if d < distance { distance = d; best = j } }
        sums[best] += p.color * p.weight; weights[best] += p.weight
      }
      var moved = 0.0
      for j in centres.indices where weights[j] > 0 {
        let c = sums[j] / weights[j]
        moved = max(moved, simd_distance(c, centres[j])); centres[j] = c
      }
      if moved < 1e-4 { break }
    }
    return zip(centres, weights).filter { $0.1 > 0 }.map { Cluster(color: $0, weight: $1) }
  }

  /// Joins centres closer than 0.06, nearest pair first.
  private static func merge(_ clusters: [Cluster]) -> [Cluster] {
    var c = clusters
    while true {
      var pair: (Int, Int)?, distance = 0.06
      for i in c.indices { for j in c.indices where j > i {
        let d = simd_distance(c[i].color, c[j].color)
        if d < distance { distance = d; pair = (i, j) }
      } }
      guard let (i, j) = pair else { return c }
      let b = c.remove(at: j), a = c[i], w = a.weight + b.weight
      c[i] = Cluster(color: (a.color * a.weight + b.color * b.weight) / w, weight: w)
    }
  }

  // MARK: Accents

  /// Colourful pixels grouped by hue, best first. `weight` is their share of the board's area.
  static func accents(_ boards: [[Lab]]) -> [Cluster] {
    let n = 24
    var sum = [Lab](repeating: .zero, count: n), strength = [Double](repeating: 0, count: n)
    var area = strength, votes = strength
    for board in boards {
      var local = [Double](repeating: 0, count: n)
      for c in board where c.chroma > 0.08 && c.x > 0.3 && c.x < 0.92 {
        let b = min(n - 1, Int(c.hue / 360 * Double(n))), k = c.chroma / Double(board.count)
        sum[b] += c * k; strength[b] += k; local[b] += k; area[b] += 1 / Double(board.count * boards.count)
      }
      // Neighbouring bins count, so a colour on a bin edge is not split and lost.
      for b in 0..<n where local[b] + local[(b + 1) % n] + local[(b + n - 1) % n] > 0.0006 { votes[b] += 1 }
    }
    func around(_ b: Int) -> [Int] { [(b + n - 1) % n, b, (b + 1) % n] }
    var found: [(cluster: Cluster, score: Double)] = []
    for b in 0..<n where strength[b] > 0 && votes[b] > 0 {
      let near = around(b), s = near.reduce(0) { $0 + strength[$1] }
      guard strength[b] >= (near.map { strength[$0] }.max() ?? 0) else { continue }
      let color = near.reduce(Lab.zero) { $0 + sum[$1] } / s
      let score = s * votes[b] / Double(boards.count) * (color.isWoody ? 0.15 : 1)
      found.append((Cluster(color: color, weight: near.reduce(0) { $0 + area[$1] }), score))
    }
    return found.sorted { $0.score > $1.score }.map(\.cluster)
  }

  // MARK: Roles

  static func swatches(_ clusters: [Cluster], _ accents: [Cluster]) -> [Swatch] {
    var left = clusters, out: [Swatch] = []
    func add(_ c: Cluster, _ role: ColorRole?) { out.append(Swatch(color: RGB(oklab: c.color), role: role, weight: c.weight)) }
    func take(_ score: (Cluster) -> Double) -> Cluster? {
      left.indices.max { score(left[$0]) < score(left[$1]) }.map { left.remove(at: $0) }
    }
    let walls = take { 1.2 * $0.color.x - 4 * $0.color.chroma + 0.6 * $0.weight.squareRoot() }

    // Wood tones alone do not make an accent: that board is neutral.
    let colourful = accents.filter { !$0.color.isWoody }
    let accent = colourful.first
    var second = accents.first { a in accent.map { Lab.hueGap($0.color.hue, a.color.hue) >= 40 } ?? false }
    if let accent { left.removeAll { simd_distance($0.color, accent.color) < 0.06 } }
    let large = take { $0.weight.squareRoot() - $0.color.chroma - 0.6 * abs($0.color.x - 0.6) }
    let floor = take { ((30...100).contains($0.color.hue) && $0.color.chroma > 0.015 ? 0.5 : 0) - abs($0.color.x - 0.55) + 0.3 * $0.weight.squareRoot() }
    if accent != nil, second == nil {
      second = take { 4 * $0.color.chroma + 0.2 * $0.weight.squareRoot() }
    }

    // A nearly flat board still gets a usable base, flagged by zero weight.
    let wall = walls ?? Cluster(color: RGB("#F1EDE6").oklab, weight: 0)
    add(wall, .walls)
    add(floor ?? Cluster(color: RGB("#B98F63").oklab, weight: 0), .floor)
    add(large ?? Cluster(color: [wall.color.x > 0.6 ? wall.color.x - 0.25 : wall.color.x + 0.25, wall.color.y, wall.color.z], weight: 0), .largeFurniture)
    if let accent { add(accent, .accent) }
    if let second { add(second, .secondAccent) }

    for c in left where out.count < 7 && !out.contains(where: { simd_distance($0.color.oklab, c.color) < 0.06 }) { add(c, nil) }
    for step in [0.12, -0.12, 0.2, -0.2, 0.3, -0.3] where out.count < 5 {
      let c = Lab(min(0.97, max(0.15, wall.color.x + step)), wall.color.y, wall.color.z)
      if !out.contains(where: { simd_distance($0.color.oklab, c) < 0.04 }) { add(Cluster(color: c, weight: 0), nil) }
    }
    return out
  }
}
