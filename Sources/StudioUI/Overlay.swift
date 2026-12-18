import DesignCore
import NookTheme
import RenderKit
import SwiftUI

/// Guides, distances, the rotation ring and the selection box. Follows the 3D view frame by frame.
struct OverlayLayer: View {
  let controller: StudioController, workspace: Workspace
  @State private var editing: Int?
  var body: some View {
    let o = controller.overlay
    ZStack(alignment: .topLeading) {
      Canvas { g, _ in
        for l in o.guides { stroke(&g, l, Theme.accent, 2, dash: [6, 4]) }
        for d in o.distances { dimension(&g, d.line, Theme.ink.opacity(0.75)) }
        for d in o.measures { dimension(&g, d.line, Theme.accent, 2.5) }
        if let r = o.ring {
          var p = Path(); p.addLines(r.points); p.closeSubpath()
          g.stroke(p, with: .color(.black.opacity(0.18)), lineWidth: 5)
          g.stroke(p, with: .color(.white), lineWidth: 2.5)
          if r.degrees != nil { var h = Path(); h.move(to: r.center); h.addLine(to: r.handle); g.stroke(h, with: .color(Theme.accent), lineWidth: 2) }
        }
        if let m = o.marquee {
          g.fill(Path(m), with: .color(Theme.accent.opacity(0.12)))
          g.stroke(Path(m), with: .color(Theme.accent), lineWidth: 1.5)
        }
      }
      .allowsHitTesting(false).accessibilityHidden(true)
      if let r = o.ring { knob("arrow.trianglehead.2.clockwise.rotate.90", r.handle) }
      if let p = o.riser { knob("arrow.up.and.down", p) }
      if let r = o.ring, let d = r.degrees { chip("\(d)°").position(r.center).allowsHitTesting(false) }
      ForEach(o.distances) { d in
        let text = Length.format(d.metres, controller.units)
        if d.editable {
          Button { editing = d.id } label: { chip(text) }.buttonStyle(.plain)
            .help("Click to type an exact distance").accessibilityLabel("Distance \(text). Change")
            .popover(isPresented: .init(get: { editing == d.id }, set: { if !$0 { editing = nil } })) {
              LengthField("Distance", value: d.metres, units: controller.units, range: 0...30) { controller.setDistance(d.id, to: $0); editing = nil }.frame(width: 190).padding(12)
            }
            .position(d.at)
        } else { chip(text).position(d.at).allowsHitTesting(false) }
      }
      ForEach(o.measures) { d in
        if d.metres > 0 { chip(Length.format(d.metres, controller.units), strong: true).position(d.at).allowsHitTesting(false) }
        else { Circle().fill(Theme.accent).stroke(.white, lineWidth: 2).frame(width: 11, height: 11).position(d.at).allowsHitTesting(false) }
      }
    }
  }
  private func stroke(_ g: inout GraphicsContext, _ l: StudioOverlay.Line, _ c: Color, _ w: CGFloat, dash: [CGFloat] = []) {
    var p = Path(); p.move(to: l.a); p.addLine(to: l.b)
    g.stroke(p, with: .color(.white.opacity(0.65)), lineWidth: w + 2)
    g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: w, dash: dash))
  }
  private func dimension(_ g: inout GraphicsContext, _ l: StudioOverlay.Line, _ c: Color, _ w: CGFloat = 1.5) {
    stroke(&g, l, c, w)
    let dx = l.b.x - l.a.x, dy = l.b.y - l.a.y, n = max(0.001, hypot(dx, dy)), t = CGSize(width: -dy / n * 5, height: dx / n * 5)
    for e in [l.a, l.b] { var p = Path(); p.move(to: CGPoint(x: e.x - t.width, y: e.y - t.height)); p.addLine(to: CGPoint(x: e.x + t.width, y: e.y + t.height)); g.stroke(p, with: .color(c), lineWidth: w) }
  }
  private func chip(_ t: String, strong: Bool = false) -> some View {
    Text(t).font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(strong ? Color.white : Theme.ink).fixedSize()
      .padding(.horizontal, 7).padding(.vertical, 3).background(strong ? Color(RGB("#1E8E5A")) : Theme.panel, in: .capsule).overlay(Capsule().strokeBorder(Theme.line))
      .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
  }
  /// Only drawn here; the controller handles the drag.
  private func knob(_ icon: String, _ p: CGPoint) -> some View {
    Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24)
      .background(Color(RGB("#1E8E5A")), in: .circle).overlay(Circle().strokeBorder(.white, lineWidth: 2)).shadow(color: .black.opacity(0.25), radius: 3, y: 1)
      .position(p).allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// Actions for the selection, floating just above it.
struct SelectionBar: View {
  let controller: StudioController, workspace: Workspace
  @State private var typing = false
  @State private var angle = ""
  var body: some View {
    let items = controller.design.items.filter { workspace.selection.contains($0.id) }
    if let p = controller.overlay.toolbar, !items.isEmpty {
      let locked = items.allSatisfy(\.locked), turns = !locked && items.contains { $0.asset.support != .wall }
      HStack(spacing: 2) {
        Text(items.count == 1 ? items[0].asset.name : "\(items.count) items").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.ink)
          .lineLimit(1).truncationMode(.tail).frame(maxWidth: 130).fixedSize(horizontal: true, vertical: false).padding(.leading, 8).padding(.trailing, 4)
        if turns {
          icon("rotate.left", "Rotate left 45° (,)") { controller.rotate(clockwise: false, step: 45) }
          Button { angle = items.count == 1 ? "\(Int((items[0].rotation * 180 / .pi).rounded()) % 360)" : ""; typing = true } label: {
            Text(items.count == 1 ? "\(Int((items[0].rotation * 180 / .pi).rounded()) % 360)°" : "…").font(.system(size: 11.5, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(Theme.ink).frame(minWidth: 32, minHeight: 28).contentShape(.rect)
          }
          .buttonStyle(.plain).help("Type an angle").accessibilityLabel("Angle")
          .popover(isPresented: $typing) {
            HStack(spacing: 6) {
              TextField("Angle", text: $angle).textFieldStyle(.roundedBorder).frame(width: 70).onSubmit(applyAngle)
              Text("degrees").foregroundStyle(Theme.muted)
              Button("Set", action: applyAngle).buttonStyle(SoftButton()).disabled(Double(angle.replacingOccurrences(of: ",", with: ".")) == nil)
            }
            .font(.system(size: 12, design: .rounded)).padding(12)
          }
          icon("rotate.right", "Rotate right 45° (.)") { controller.rotate(clockwise: true, step: 45) }
        }
        if !locked, items.allSatisfy({ $0.asset.support == .wall }) {
          icon("arrow.up", "Raise (up arrow)") { controller.raise(by: 0.05) }
          icon("arrow.down", "Lower (down arrow)") { controller.raise(by: -0.05) }
        }
        icon("plus.square.on.square", "Duplicate (⌘D)") { controller.duplicate() }
        icon(locked ? "lock.fill" : "lock.open", locked ? "Unlock (⌘L)" : "Lock in place (⌘L)", on: locked) { controller.toggleLock() }
        if !locked { icon("trash", "Remove (Delete)", tint: Theme.bad) { controller.delete() } }
      }
      .padding(4).panel().fixedSize().position(p)
    }
  }
  private func applyAngle() {
    guard let d = Double(angle.replacingOccurrences(of: ",", with: ".")), d.isFinite else { return }
    controller.setRotation(degrees: d); typing = false
  }
  private func icon(_ name: String, _ help: String, on: Bool = false, tint: Color = Theme.ink, _ run: @escaping () -> Void) -> some View {
    IconButton(icon: name, help: help, on: on, tint: tint, size: 28, action: run)
  }
}

struct IconButton: View {
  let icon: String, help: String
  var on = false, tint: Color = Theme.ink, size: CGFloat = 34
  let action: () -> Void
  @State private var over = false
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: size * 0.43, weight: .medium)).foregroundStyle(on ? Theme.accent : tint).frame(width: size, height: size)
        .background(on ? Theme.accent.opacity(0.16) : over ? Theme.card : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
    }
    .buttonStyle(.plain).onHover { over = $0 }.help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected : [])
  }
}
