import CoreGraphics
import CoreText
import DesignCore
import Foundation
import ImageIO
@testable import LayoutKit
import simd
import UniformTypeIdentifiers

/// Simple top-down pictures for checking layouts by eye. Set NOOK_PICTURES to a folder to write them.
enum Picture {
  static var folder: URL? { ProcessInfo.processInfo.environment["NOOK_PICTURES"].map { URL(filePath: $0) } }

  static func sheet(_ name: String, _ cells: [(title: String, plan: FloorPlan, items: [PlacedItem])], columns: Int = 4) {
    guard let folder, !cells.isEmpty else { return }
    let scale = 70.0, pad = 0.35
    let size = cells.reduce(Vec2(1, 1)) { m, c in c.plan.bounds.map { simd_max(m, $0.max - $0.min) } ?? m } + 2 * pad + Vec2(0, 0.3)
    let rows = (cells.count + columns - 1) / columns, W = Int(size.x * scale) * min(columns, cells.count), H = Int(size.y * scale) * rows
    guard let g = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
    g.setFillColor(gray: 1, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: W, height: H))
    for (k, c) in cells.enumerated() {
      let o = c.plan.bounds?.min ?? .zero
      func pt(_ p: Vec2) -> CGPoint {
        let q = (p - o + pad + Vec2(Double(k % columns) * size.x, Double(k / columns) * size.y + 0.3)) * scale
        return CGPoint(x: q.x, y: Double(H) - q.y)
      }
      func poly(_ p: [Vec2], _ fill: CGColor?, _ line: CGColor? = nil, _ w: Double = 1) {
        g.beginPath(); g.addLines(between: p.map(pt)); g.closePath()
        if let fill { g.setFillColor(fill); g.fillPath(); g.addLines(between: p.map(pt)); g.closePath() }
        if let line { g.setStrokeColor(line); g.setLineWidth(w); g.strokePath() }
      }
      func text(_ s: String, _ p: CGPoint, _ points: Double, _ gray: Double = 0.1) {
        let a = NSAttributedString(string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Helvetica" as CFString, points, nil), kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: gray, alpha: 1)])
        let l = CTLineCreateWithAttributedString(a), w = CTLineGetTypographicBounds(l, nil, nil, nil)
        g.textPosition = CGPoint(x: p.x - w / 2, y: p.y - points * 0.3); CTLineDraw(l, g)
      }
      let geo = PlanGeometry(c.plan)
      for d in geo.doors { poly(d.poly, CGColor(red: 1, green: 0.88, blue: 0.86, alpha: 1)) }
      for w in geo.walls { poly(w.foot.corners, CGColor(gray: 0.25, alpha: 1)) }
      for s in c.plan.segments { for op in c.plan.openings(on: s.id) {
        let a = s.point(at: op.offset - op.width / 2), b = s.point(at: op.offset + op.width / 2), n = s.normal(.a) * s.thickness / 2
        poly([a - n, b - n, b + n, a + n], op.kind == .window ? CGColor(red: 0.6, green: 0.8, blue: 1, alpha: 1) : CGColor(gray: 0.95, alpha: 1))
      } }
      let order: [Support: Int] = [.rug: 0, .floor: 1, .surface: 2, .wall: 3, .ceiling: 4]
      for i in c.items.sorted(by: { order[$0.asset.support]! < order[$1.asset.support]! }) {
        let f = i.footprint
        if i.asset.support == .ceiling {
          let p = pt(i.position), r = i.asset.size.x / 2 * scale; g.setStrokeColor(CGColor(red: 0.8, green: 0.5, blue: 0, alpha: 1)); g.setLineDash(phase: 0, lengths: [3, 3]); g.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)); g.setLineDash(phase: 0, lengths: []); continue
        }
        let fill: CGColor = switch i.asset.support {
        case .rug: CGColor(red: 0.95, green: 0.91, blue: 0.82, alpha: 1)
        case .surface: CGColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
        case .wall: CGColor(red: 0.75, green: 0.3, blue: 0.75, alpha: 1)
        default: switch i.asset.category {
          case .seating: CGColor(red: 0.55, green: 0.72, blue: 0.62, alpha: 1)
          case .tables: CGColor(red: 0.78, green: 0.62, blue: 0.45, alpha: 1)
          case .beds: CGColor(red: 0.6, green: 0.68, blue: 0.85, alpha: 1)
          case .plants: CGColor(red: 0.5, green: 0.8, blue: 0.4, alpha: 1)
          case .lighting: CGColor(red: 1, green: 0.9, blue: 0.5, alpha: 1)
          default: CGColor(red: 0.8, green: 0.72, blue: 0.68, alpha: 1)
          }
        }
        var solids = [f]
        if i.asset.type == "sectional_l" || i.asset.type == "desk_l" { solids = IssueChecker.solids(i, Fix.shape(i.asset)).map(\.foot) }
        for s in solids { poly(s.corners, fill, CGColor(gray: 0.3, alpha: 1), 0.7) }
        if i.asset.support == .floor {
          g.setStrokeColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)); g.setLineWidth(1.5)
          g.move(to: pt(f.center + f.axes.front * f.half.y * 0.6)); g.addLine(to: pt(f.center + f.axes.front * f.half.y)); g.strokePath()
        }
        if i.asset.support == .floor && min(f.half.x, f.half.y) > 0.14 { text((i.asset.type ?? "").replacingOccurrences(of: "_", with: " "), pt(f.center), 8) }
      }
      text(c.title, pt(Vec2(o.x + (size.x - 2 * pad) / 2, o.y - 0.45)), 11)
    }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let i = g.makeImage(), let d = CGImageDestinationCreateWithURL(folder.appending(path: name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
  }
}
