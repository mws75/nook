import AppKit
import DesignCore
import NookTheme
import simd
import SwiftUI

/// Fixtures from above, in the usual floor plan shorthand. Drawn around the origin with the back at the top; `k` is points per metre.
struct FixtureSymbol {
  let g: CGContext, k: Double
  var ink: NSColor, fill: NSColor, alpha = 1.0

  func draw(_ a: Asset) {
    let w = a.size.x * k, d = a.size.z * k, r = CGRect(x: -w / 2, y: -d / 2, width: w, height: d)
    g.setLineWidth(1.2); g.setStrokeColor(ink.withAlphaComponent(alpha).cgColor); g.setFillColor(fill.withAlphaComponent(alpha * 0.92).cgColor)
    switch a.type {
    case "wall_cabinet", "range_hood":
      // Overhead, so dashed and see-through.
      dashed { g.stroke(r.insetBy(dx: 0.5, dy: 0.5)) }
      if a.type == "range_hood" { dashed { line(r.minX, r.minY, r.maxX, r.maxY); line(r.minX, r.maxY, r.maxX, r.minY) } }
    case "base_cabinet": box(r); thin { line(r.minX, r.maxY - 0.04 * k, r.maxX, r.maxY - 0.04 * k) }
    case "tall_cabinet": box(r); thin { line(r.minX, r.minY, r.maxX, r.maxY); line(r.minX, r.maxY, r.maxX, r.minY) }
    case "sink_cabinet":
      box(r)
      let bw = min(0.6 * k, w - 0.16 * k), bd = d * 0.62, b = CGRect(x: -bw / 2, y: -bd / 2 + d * 0.06, width: bw, height: bd)
      round(b, 0.06 * k); dot(0, b.midY, 0.025 * k); line(0, r.minY + 0.05 * k, 0, b.minY + 0.1 * k); dot(0, r.minY + 0.06 * k, 0.022 * k)
    case "kitchen_island": box(r); thin { g.stroke(r.insetBy(dx: 0.05 * k, dy: 0.05 * k)) }
    case "range":
      box(r); line(r.minX, r.minY + d * 0.1, r.maxX, r.minY + d * 0.1)
      for x in [-1.0, 1] { for (y, s) in [(-0.14, 0.11), (0.26, 0.14)] { ring(x * w * 0.24, y * d, min(w, d) * s) } }
    case "refrigerator": box(r); line(r.minX, r.maxY - d * 0.12, r.maxX, r.maxY - d * 0.12); line(0, r.maxY - d * 0.12, 0, r.maxY)
    case "dishwasher": box(r); line(r.minX, r.maxY - d * 0.1, r.maxX, r.maxY - d * 0.1)
    case "washer", "dryer":
      box(r); line(r.minX, r.minY + d * 0.14, r.maxX, r.minY + d * 0.14); ring(0, d * 0.07, min(w, d) * 0.34)
      if a.type == "washer" { ring(0, d * 0.07, min(w, d) * 0.08) }
    case "toilet":
      let t = d * 0.26, bowl = CGRect(x: -w * 0.36, y: r.minY + t + d * 0.02, width: w * 0.72, height: d * 0.72)
      rounded(CGRect(x: r.minX, y: r.minY, width: w, height: t), 0.03 * k, fill: true)
      g.addEllipse(in: bowl); g.drawPath(using: .fillStroke); thin { g.strokeEllipse(in: bowl.insetBy(dx: w * 0.1, dy: d * 0.1)) }
    case "bathtub":
      rounded(r, 0.05 * k, fill: true); let i = r.insetBy(dx: 0.07 * k, dy: 0.07 * k); round(i, i.height * 0.36); dot(i.minX + 0.16 * k, 0, 0.028 * k)
    case "shower": box(r); thin { line(r.minX, r.minY, r.maxX, r.maxY); line(r.minX, r.maxY, r.maxX, r.minY) }; g.setFillColor(fill.withAlphaComponent(alpha).cgColor); g.fillEllipse(in: at(0, 0, 0.07 * k)); ring(0, 0, 0.06 * k)
    case "bath_vanity", "pedestal_sink":
      a.type == "bath_vanity" ? box(r) : rounded(r, d * 0.3, fill: true)
      let bw = min(0.5 * k, w * 0.66), bd = d * 0.58; g.strokeEllipse(in: CGRect(x: -bw / 2, y: -bd / 2 + d * 0.07, width: bw, height: bd)); dot(0, d * 0.07, 0.02 * k); dot(0, r.minY + d * 0.1, 0.022 * k)
    default: box(r)
    }
  }
  /// Short label for boxes that look alike.
  static func label(_ type: String?) -> String? { switch type { case "refrigerator": "Fridge"; case "dishwasher": "DW"; case "washer": "Wash"; case "dryer": "Dry"; default: nil } }

  private func box(_ r: CGRect) { g.fill(r); g.stroke(r.insetBy(dx: 0.5, dy: 0.5)) }
  private func rounded(_ r: CGRect, _ c: Double, fill: Bool) {
    let c = min(c, r.width / 2, r.height / 2)
    g.addPath(CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)); g.drawPath(using: fill ? .fillStroke : .stroke)
  }
  private func round(_ r: CGRect, _ c: Double) { if r.width > 1, r.height > 1 { rounded(r, c, fill: false) } }
  private func at(_ x: Double, _ y: Double, _ r: Double) -> CGRect { CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r) }
  private func ring(_ x: Double, _ y: Double, _ r: Double) { g.strokeEllipse(in: at(x, y, r)) }
  private func dot(_ x: Double, _ y: Double, _ r: Double) { g.setFillColor(ink.withAlphaComponent(alpha).cgColor); g.fillEllipse(in: at(x, y, max(1, r))) }
  private func line(_ a: Double, _ b: Double, _ c: Double, _ d: Double) { g.move(to: CGPoint(x: a, y: b)); g.addLine(to: CGPoint(x: c, y: d)); g.strokePath() }
  private func thin(_ f: () -> Void) { g.setLineWidth(0.7); f(); g.setLineWidth(1.2) }
  private func dashed(_ f: () -> Void) { g.setLineDash(phase: 0, lengths: [5, 3]); f(); g.setLineDash(phase: 0, lengths: []) }
}

/// A fixture small enough for a button.
struct FixtureIcon: View {
  let asset: Asset
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    Canvas { c, size in
      let k = min((size.width - 12) / asset.size.x, (size.height - 12) / asset.size.z, 46)
      c.withCGContext { g in
        (NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance).performAsCurrentDrawingAppearance {
          g.translateBy(x: size.width / 2, y: size.height / 2)
          FixtureSymbol(g: g, k: k, ink: NSColor(Theme.ink), fill: NSColor(Theme.panel)).draw(asset)
        }
      }
    }
  }
}
