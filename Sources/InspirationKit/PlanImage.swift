import CoreGraphics
import DesignCore
import Foundation

/// Grey pixels of a plan, resized so line and wall widths fall in a predictable range.
struct GrayImage {
  var w: Int, h: Int, p: [UInt8]
  /// Working pixels per original pixel.
  var scale = 1.0

  init(w: Int, h: Int, p: [UInt8]) { self.w = w; self.h = h; self.p = p }

  init?(_ image: CGImage) {
    let long = Double(max(image.width, image.height))
    guard long >= 80, min(image.width, image.height) >= 60 else { return nil }
    let k = long < 1500 ? min(4, 1500 / long) : min(1, 2200 / long)
    let w = Int((Double(image.width) * k).rounded()), h = Int((Double(image.height) * k).rounded())
    var b = [UInt8](repeating: 255, count: w * h)
    let ok = b.withUnsafeMutableBytes { m -> Bool in
      guard let g = CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
      g.setFillColor(gray: 1, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: w, height: h))
      g.interpolationQuality = .high
      g.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard ok else { return nil }
    self.init(w: w, h: h, p: b)
    scale = k
    // White lines on a dark sheet.
    var hist = [Int](repeating: 0, count: 256)
    for v in p { hist[Int(v)] += 1 }
    if hist[0..<110].reduce(0, +) * 2 > p.count { p = p.map { 255 - $0 } }
  }

  var cgImage: CGImage? {
    guard let d = CGDataProvider(data: Data(p) as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                   bitmapInfo: [], provider: d, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// Camera or scan noise, which clean drawings do not have.
  var isNoisy: Bool {
    let d = stride(from: w * 5 + 5, to: max(w * 5 + 6, p.count - w * 5), by: 97).map { abs(Int(p[$0]) - Int(p[$0 + 1])) }.sorted()
    return !d.isEmpty && d[d.count / 2] >= 1
  }

  /// Two 3 x 3 box blurs.
  func blurred() -> GrayImage {
    var out = self
    for _ in 0..<2 {
      let s = out.p
      s.withUnsafeBufferPointer { s in out.p.withUnsafeMutableBufferPointer { o in
        for y in 1..<h - 1 { for x in 1..<w - 1 {
          let i = y * w + x
          var t = Int(s[i - w - 1]) + Int(s[i - w]) + Int(s[i - w + 1])
          t += Int(s[i - 1]) + Int(s[i]) + Int(s[i + 1])
          t += Int(s[i + w - 1]) + Int(s[i + w]) + Int(s[i + w + 1])
          o[i] = UInt8(t / 9)
        } }
      } }
    }
    return out
  }

  /// Divides out uneven light: paper becomes 255 everywhere.
  func flattened() -> GrayImage {
    let block = 48, bw = (w + block - 1) / block, bh = (h + block - 1) / block
    var paper = [Double](repeating: 255, count: bw * bh)
    for by in 0..<bh { for bx in 0..<bw {
      var hist = [Int](repeating: 0, count: 256), n = 0
      for y in by * block..<min(h, (by + 1) * block) { for x in bx * block..<min(w, (bx + 1) * block) { hist[Int(p[y * w + x])] += 1; n += 1 } }
      var seen = 0, v = 255
      while v > 0 { seen += hist[v]; if seen > n / 20 { break }; v -= 1 }
      paper[by * bw + bx] = Double(v)
    } }
    var wide = paper
    for y in 0..<bh { for x in 0..<bw {
      var m = 0.0
      for j in max(0, y - 1)...min(bh - 1, y + 1) { for i in max(0, x - 1)...min(bw - 1, x + 1) { m = max(m, paper[j * bw + i]) } }
      wide[y * bw + x] = m
    } }
    var out = self
    out.p.withUnsafeMutableBufferPointer { o in
      for y in 0..<h {
        let fy = min(max(Double(y) / Double(block) - 0.5, 0), Double(bh - 1))
        let y0 = Int(fy), y1 = min(bh - 1, y0 + 1), ty = fy - Double(y0)
        for x in 0..<w {
          let fx = min(max(Double(x) / Double(block) - 0.5, 0), Double(bw - 1))
          let x0 = Int(fx), x1 = min(bw - 1, x0 + 1), tx = fx - Double(x0)
          let top = wide[y0 * bw + x0] * (1 - tx) + wide[y0 * bw + x1] * tx
          let bottom = wide[y1 * bw + x0] * (1 - tx) + wide[y1 * bw + x1] * tx
          let light = max(top * (1 - ty) + bottom * ty, 1)
          o[y * w + x] = UInt8(min(255, Double(p[y * w + x]) / light * 255))
        }
      }
    }
    return out
  }

  /// Turns the picture about its centre. Outside samples repeat the border, so no false edges appear.
  func rotated(_ t: Turn) -> GrayImage {
    var out = self
    p.withUnsafeBufferPointer { s in out.p.withUnsafeMutableBufferPointer { o in
      for y in 0..<h { for x in 0..<w {
        let q = t.source(Double(x), Double(y))
        let fx = min(max(q.x, 0), Double(w - 1)), fy = min(max(q.y, 0), Double(h - 1))
        let x0 = Int(fx), y0 = Int(fy), x1 = min(w - 1, x0 + 1), y1 = min(h - 1, y0 + 1), tx = fx - Double(x0), ty = fy - Double(y0)
        let a = Double(s[y0 * w + x0]) * (1 - tx) + Double(s[y0 * w + x1]) * tx
        let b = Double(s[y1 * w + x0]) * (1 - tx) + Double(s[y1 * w + x1]) * tx
        o[y * w + x] = UInt8(a * (1 - ty) + b * ty + 0.5)
      } }
    } }
    return out
  }

  /// Brightness levels that may separate wall ink from everything lighter, most likely first.
  func thresholds() -> [Int] {
    var count = [Double](repeating: 0, count: 257), mass = count
    for v in p { count[Int(v) + 1] += 1; mass[Int(v) + 1] += Double(v) }
    for i in 1...256 { count[i] += count[i - 1]; mass[i] += mass[i - 1] }
    /// Between-class term for grey levels a..<b.
    func term(_ a: Int, _ b: Int) -> Double { let n = count[b] - count[a]; return n > 0 ? (mass[b] - mass[a]) * (mass[b] - mass[a]) / n : 0 }
    var two = (0.0, 128), three = (0.0, 85, 170)
    for t in 1..<256 {
      let s = term(0, t) + term(t, 256)
      if s > two.0 { two = (s, t) }
      for u in stride(from: t + 1, to: 256, by: 2) {
        let s = term(0, t) + term(t, u) + term(u, 256)
        if s > three.0 { three = (s, t, u) }
      }
    }
    var out: [Int] = []
    for t in [two.1, three.2, three.1].map({ min($0, 245) }) where !out.contains(where: { abs($0 - t) < 12 }) { out.append(t) }
    return out
  }
  func ink(below t: Int) -> Bitmap { Bitmap(w: w, h: h, p: p.map { Int($0) < t ? 1 : 0 }) }
}

/// A small rotation about the image centre.
struct Turn {
  var degrees: Double, centre: SIMD2<Double>, c: Double, s: Double
  init(degrees: Double, w: Int, h: Int) {
    self.degrees = degrees; centre = [Double(w) / 2, Double(h) / 2]; c = cos(degrees * .pi / 180); s = sin(degrees * .pi / 180)
  }
  /// Where a pixel of the straightened picture came from.
  func source(_ x: Double, _ y: Double) -> SIMD2<Double> {
    let dx = x - centre.x, dy = y - centre.y
    return [centre.x + dx * c - dy * s, centre.y + dx * s + dy * c]
  }
}

/// Ink mask: 1 is ink.
struct Bitmap {
  var w: Int, h: Int, p: [UInt8]
  subscript(x: Int, y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h && p[y * w + x] == 1 }
  var inkShare: Double { Double(p.reduce(0) { $0 + Int($1) }) / Double(max(1, p.count)) }

  func transposed() -> Bitmap {
    var o = Bitmap(w: h, h: w, p: p)
    p.withUnsafeBufferPointer { s in o.p.withUnsafeMutableBufferPointer { d in
      for y in 0..<h { for x in 0..<w { d[x * h + y] = s[y * w + x] } }
    } }
    return o
  }

  /// Degrees the drawing is tilted by, from how sharply ink lines up into rows and columns.
  func tilt() -> Double {
    var pts: [(Double, Double)] = []
    // A random sample: taking every nth pixel would line up with the drawing itself.
    let step = UInt64((Double(p.count) * inkShare / 80_000).rounded(.up))
    var rng = SplitMix64(seed: 1)
    // A scan's own edge is always straight, so leave the rim out.
    let rim = max(2, min(w, h) / 50)
    for y in rim..<h - rim { for x in rim..<w - rim where p[y * w + x] == 1 && (step < 2 || rng.next() % step == 0) { pts.append((Double(x - w / 2), Double(y - h / 2))) } }
    guard pts.count > 200 else { return 0 }
    let size = (w + h), half = Double(size) / 2
    func sharpness(_ a: Double) -> Double {
      let c = cos(a * .pi / 180), s = sin(a * .pi / 180)
      var r = [Double](repeating: 0, count: size + 2), k = r
      for (x, y) in pts {
        let u = x * c + y * s + half, v = -x * s + y * c + half, ui = Int(u), vi = Int(v)
        guard ui >= 0, vi >= 0, ui < size, vi < size else { continue }
        k[ui] += 1 - (u - Double(ui)); k[ui + 1] += u - Double(ui)
        r[vi] += 1 - (v - Double(vi)); r[vi + 1] += v - Double(vi)
      }
      var e = 0.0
      for i in 1..<size { e += (r[i] - r[i - 1]) * (r[i] - r[i - 1]) + (k[i] - k[i - 1]) * (k[i] - k[i - 1]) }
      return e
    }
    let wide = stride(from: -7.0, through: 7, by: 0.5).map { ($0, sharpness($0)) }
    let coarse = wide.max { $0.1 < $1.1 }?.0 ?? 0
    let fine = stride(from: coarse - 0.4, through: coarse + 0.4, by: 0.1).map { ($0, sharpness($0)) }.max { $0.1 < $1.1 }?.0 ?? 0
    // Noise sharpens every angle equally, so compare above the floor.
    let floor = wide.map(\.1).min() ?? 0
    // A level reading that is nearly as good wins: straightening a straight plan only blurs it.
    return abs(fine) < 0.15 || sharpness(0) - floor > 0.95 * (sharpness(fine) - floor) ? 0 : fine
  }

  /// Most common narrow horizontal run: the width of the drawing's thin lines.
  func lineWidth() -> Int {
    var n = [Int](repeating: 0, count: 8)
    for y in stride(from: 0, to: h, by: 3) {
      var x = 0
      while x < w {
        if p[y * w + x] == 0 { x += 1; continue }
        var e = x
        while e < w, p[y * w + e] == 1 { e += 1 }
        if e - x < 8 { n[e - x] += 1 }
        x = e
      }
    }
    return n.max() == 0 ? 2 : (1..<8).max { n[$0] < n[$1] } ?? 2
  }

  /// Keeps only ink that a k x k square fits inside, which removes text, arcs and furniture outlines.
  func opened(_ k: Int) -> Bitmap {
    guard k > 1, w > k, h > k else { return self }
    var sums = [Int32](repeating: 0, count: (w + 1) * (h + 1)), eroded = [UInt8](repeating: 0, count: p.count), out = self
    let row = w + 1, full = Int32(k * k)
    func integrate(_ s: UnsafeBufferPointer<UInt8>, _ t: UnsafeMutableBufferPointer<Int32>) {
      for y in 0..<h { var r: Int32 = 0; for x in 0..<w { r += Int32(s[y * w + x]); t[(y + 1) * row + x + 1] = t[y * row + x + 1] + r } }
    }
    sums.withUnsafeMutableBufferPointer { t in
      p.withUnsafeBufferPointer { integrate($0, t) }
      eroded.withUnsafeMutableBufferPointer { e in
        for y in 0...(h - k) { for x in 0...(w - k) where t[(y + k) * row + x + k] - t[y * row + x + k] - t[(y + k) * row + x] + t[y * row + x] == full { e[y * w + x] = 1 } }
      }
      eroded.withUnsafeBufferPointer { integrate($0, t) }
      out.p.withUnsafeMutableBufferPointer { o in
        for y in 0..<h { for x in 0..<w {
          let x0 = max(0, x - k + 1), y0 = max(0, y - k + 1)
          o[y * w + x] = t[(y + 1) * row + x + 1] - t[y0 * row + x + 1] - t[(y + 1) * row + x0] + t[y0 * row + x0] > 0 ? 1 : 0
        } }
      }
    }
    return out
  }

  /// For each pixel with this value, the length of the horizontal run it belongs to.
  func runLengths(of value: UInt8) -> [UInt16] {
    var o = [UInt16](repeating: 0, count: p.count)
    for y in 0..<h {
      var x = 0
      while x < w {
        if p[y * w + x] != value { x += 1; continue }
        var e = x
        while e < w, p[y * w + e] == value { e += 1 }
        for i in x..<e { o[y * w + i] = UInt16(min(e - x, 65_535)) }
        x = e
      }
    }
    return o
  }

  private struct Cavity {
    var x0, y0, x1, y1: Int, pixels: [Int], width: Double
    var long: Double { Double(max(x1 - x0, y1 - y0) + 1) }
    var short: Double { Double(min(x1 - x0, y1 - y0) + 1) }
  }

  /// For walls drawn as two lines: fills the narrow closed spaces between them.
  /// Spaces stacked side by side are window panes or stair treads and stay empty.
  func fillingCavities() -> Bitmap {
    let across = runLengths(of: 0), down = transposed().runLengths(of: 0)
    let limit = Double(min(w, h)) * 0.045
    var seen = p, all: [Cavity] = []
    for start in p.indices where seen[start] == 0 {
      var region = [start], i = 0, open = false, x0 = w, y0 = h, x1 = 0, y1 = 0
      seen[start] = 1
      while i < region.count {
        let q = region[i], x = q % w, y = q / w
        i += 1
        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        if x == 0 || y == 0 || x == w - 1 || y == h - 1 { open = true; continue }
        for r in [q - 1, q + 1, q - w, q + w] where seen[r] == 0 { seen[r] = 1; region.append(r) }
      }
      guard !open, region.count > 60 else { continue }
      // The width most of the space stays under: small for a wall of any shape, large for a bed or a room.
      let widths = stride(from: 0, to: region.count, by: max(1, region.count / 2000)).map { min(across[region[$0]], down[(region[$0] % w) * h + region[$0] / w]) }.sorted()
      let width = Double(widths[widths.count * 4 / 5])
      let c = Cavity(x0: x0, y0: y0, x1: x1, y1: y1, pixels: region, width: width)
      if width >= 3, width < limit || c.long < 3 * width && width < 2 * limit && Double(region.count) > 0.72 * c.long * c.short { all.append(c) }
    }
    func stacked(_ a: Cavity, _ b: Cavity) -> Bool {
      func test(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int, _ between: Int) -> Bool {
        Double(min(a1, b1) - max(a0, b0)) > 0.85 * Double(max(a1 - a0, b1 - b0)) && between > 0 && Double(between) < max(6, 0.8 * max(a.width, b.width))
      }
      guard a.long > 1.5 * a.short else { return false }
      return a.x1 - a.x0 > a.y1 - a.y0 ? test(a.x0, a.x1, b.x0, b.x1, max(a.y0, b.y0) - min(a.y1, b.y1)) : test(a.y0, a.y1, b.y0, b.y1, max(a.x0, b.x0) - min(a.x1, b.x1))
    }
    let single = all.indices.filter { i in !all.indices.contains { $0 != i && stacked(all[i], all[$0]) } }.map { all[$0] }
    // Long spaces set the normal width; anything much narrower or wider is furniture.
    let walls = single.filter { $0.long > 3 * $0.width }.sorted { $0.width < $1.width }, half = walls.reduce(0) { $0 + $1.pixels.count } / 2
    var n = 0, normal = 0.0
    for c in walls { n += c.pixels.count; if n >= half { normal = c.width; break } }
    var out = self
    let widest = walls.map(\.width).filter { $0 < 2.5 * normal }.max() ?? 0
    for c in single where c.width > 0.28 * normal && c.width < (c.long > 3 * c.width ? 2.5 * normal : 2.3 * widest) { for q in c.pixels { out.p[q] = 1 } }
    return out
  }
}
