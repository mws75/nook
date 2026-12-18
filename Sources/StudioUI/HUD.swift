import DesignCore
import NookTheme
import RenderKit
import SwiftUI

/// Tool strip, view controls, hints and the list of things to check, around the edges of the 3D view.
struct HUD: View {
  let controller: StudioController, workspace: Workspace
  @State private var painting = false
  @State private var lighting = false
  @State private var showIssues = false
  @State private var showKeys = false
  var body: some View {
    let o = controller.overlay
    ZStack {
      tools.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      views.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      VStack(spacing: 8) {
        if let s = o.status { status(s) }
        if let h = hint { Text(h).font(.system(size: 12, design: .rounded)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.vertical, 6).panel().frame(maxWidth: 440).allowsHitTesting(false) }
        HStack(alignment: .bottom) {
          IssueList(controller: controller, open: $showIssues)
          Spacer()
          IconButton(icon: "keyboard", help: "Keyboard and mouse guide") { showKeys.toggle() }.panel().popover(isPresented: $showKeys) { KeyGuide() }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
    .padding(12)
  }
  private func status(_ s: StudioOverlay.Status) -> some View {
    Label(s.text, systemImage: s.level == .bad ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold, design: .rounded))
      .foregroundStyle(s.level == .bad ? Theme.bad : Theme.warn).padding(.horizontal, 14).padding(.vertical, 8).panel().allowsHitTesting(false)
  }
  private var hint: String? {
    if controller.isMoving {
      return workspace.carrying != nil ? "Click to place. Shift-click places more. Comma and period rotate. Esc cancels." : "Hold Option to move without snapping. Esc puts it back."
    }
    switch workspace.tool {
    case .select:
      if workspace.view == .walk { return "W A S D to walk, drag to look around. Esc leaves." }
      if controller.plan.walls.isEmpty { return "There are no walls yet. Open Floor plan to draw or import your rooms." }
      return controller.design.items.isEmpty ? "Pick something from the catalog, then click in a room to place it." : nil
    case .eyedropper: return "Click an item to copy it. Option-click copies only its finish."
    case .measure: return "Click two points to measure. Corners snap. Shift keeps the line straight."
    case .delete: return "Click an item to remove it."
    case .paint: return "Click a wall, floor or item. Shift-click paints every wall of the room. Option-click paints all matching items."
    }
  }
  private var isPainting: Bool { if case .paint = workspace.tool { true } else { false } }

  private var tools: some View {
    VStack(spacing: 2) {
      IconButton(icon: "cursorarrow", help: "Select and move (V)", on: workspace.tool == .select) { controller.use(.select) }
      IconButton(icon: "paintbrush", help: "Paint walls, floors and furniture", on: isPainting) { painting.toggle() }
        .popover(isPresented: $painting, arrowEdge: .trailing) { PaintPicker(controller: controller, workspace: workspace) }
      IconButton(icon: "eyedropper", help: "Copy an item or its finish (I)", on: workspace.tool == .eyedropper) { controller.use(.eyedropper) }
      IconButton(icon: "ruler", help: "Measure (Y)", on: workspace.tool == .measure) { controller.use(.measure) }
      IconButton(icon: "trash", help: "Remove with a click (K)", on: workspace.tool == .delete) { controller.use(.delete) }
      Divider().frame(width: 24).padding(.vertical, 3)
      IconButton(icon: workspace.snapping ? "dot.squareshape.split.2x2" : "square.dashed", help: workspace.snapping ? "Snapping is on. Hold Option to pause it" : "Snapping is off", on: workspace.snapping) { workspace.snapping.toggle() }
      IconButton(icon: "grid", help: "Show grid (G)", on: workspace.showGrid) { workspace.showGrid.toggle() }
      IconButton(icon: "arrow.left.and.right", help: "Show distances", on: workspace.showDimensions) { workspace.showDimensions.toggle(); controller.redraw() }
    }
    .padding(4).panel()
  }
  private var views: some View {
    HStack(spacing: 8) {
      HStack(spacing: 2) {
        IconButton(icon: "cube", help: "Dollhouse view", on: workspace.view == .dollhouse) { workspace.view = .dollhouse }
        IconButton(icon: "square.split.bottomrightquarter", help: "View from above (T)", on: workspace.view == .top) { workspace.view = .top }
        IconButton(icon: "figure.walk", help: "Walk through (Shift-Tab)", on: workspace.view == .walk) { workspace.view = .walk }
      }
      .padding(4).panel()
      HStack(spacing: 2) {
        IconButton(icon: "square.3.layers.3d", help: "Walls up (])", on: workspace.walls == .up) { workspace.walls = .up }
        IconButton(icon: "square.3.layers.3d.top.filled", help: "Hide walls that are in the way", on: workspace.walls == .cutaway) { workspace.walls = .cutaway }
        IconButton(icon: "square.3.layers.3d.bottom.filled", help: "Walls down ([)", on: workspace.walls == .down) { workspace.walls = .down }
      }
      .padding(4).panel().disabled(workspace.view == .walk).opacity(workspace.view == .walk ? 0.5 : 1)
      HStack(spacing: 2) {
        IconButton(icon: controller.design.timeOfDay < 7 || controller.design.timeOfDay > 18.25 ? "moon.stars" : "sun.max", help: "Time of day (L)") { lighting.toggle() }
          .popover(isPresented: $lighting) { TimePicker(controller: controller) }
        IconButton(icon: "arrow.up.left.and.down.right.magnifyingglass", help: workspace.selection.isEmpty ? "Show the whole home (F)" : "Zoom to selection (F)") { controller.frameSelection() }
      }
      .padding(4).panel()
    }
  }
}

struct TimePicker: View {
  let controller: StudioController
  var body: some View {
    let h = controller.design.timeOfDay
    VStack(alignment: .leading, spacing: 10) {
      HStack { Text("Time of day").font(Theme.title(14)); Spacer(); Text(Self.clock(h)).monospacedDigit().foregroundStyle(Theme.muted) }
      Slider(value: .init(get: { h }, set: { controller.setTime(($0 * 4).rounded() / 4) }), in: 5...23.5) { Text("Time of day") } minimumValueLabel: { Image(systemName: "sunrise") } maximumValueLabel: { Image(systemName: "moon") }.labelsHidden()
      HStack(spacing: 6) {
        ForEach([("Morning", 8.5), ("Midday", 13), ("Sunset", 19.5), ("Night", 22)], id: \.0) { n, t in Button(n) { controller.setTime(t) }.buttonStyle(SoftButton(active: abs(h - t) < 0.1)).fixedSize() }
      }
      Text("Lamps turn on by themselves in the evening.").font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.muted)
    }
    .font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.ink).padding(14).frame(width: 350)
  }
  static func clock(_ h: Double) -> String {
    let m = Int((h * 60).rounded()) % 1440
    return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now)?.formatted(date: .omitted, time: .shortened) ?? ""
  }
}

/// Finishes for the paint tool: the design's own colours first.
struct PaintPicker: View {
  let controller: StudioController, workspace: Workspace
  @State private var custom = Color(RGB("#C9D3C0"))
  private static let paints = ["#F6F3EC", "#EDE6D8", "#E2D5C3", "#D8C3A5", "#E7C9B5", "#D99A7C", "#B4533C", "#C9D3C0", "#8FA38A", "#4F6B57", "#CBD8DE", "#7E9CAB", "#2F5D73", "#D9CBE0", "#E8C766", "#3A3F45"].compactMap { RGB(hex: $0) }
  private static let floors: [(String, Finish)] = [
    ("Light oak", Finish(RGB("#CDAA7D"), .wood)), ("Oak", Finish(RGB("#B98B5A"), .wood)), ("Walnut", Finish(RGB("#75502F"), .wood)), ("Gray wash wood", Finish(RGB("#A59C90"), .wood)),
    ("Cream carpet", Finish(RGB("#DDD3C2"), .carpet)), ("Gray carpet", Finish(RGB("#A9A9A6"), .carpet)), ("White tile", Finish(RGB("#ECEAE4"), .tile)), ("Slate tile", Finish(RGB("#6E767B"), .tile)),
    ("Terracotta tile", Finish(RGB("#BE7350"), .tile)), ("Marble", Finish(RGB("#EDEBE7"), .stone)), ("Concrete", Finish(RGB("#B4B1AB"), .stone)), ("Painted white boards", Finish(RGB("#EFEBE3"), .wood))]
  private var current: Finish? { if case .paint(let f) = workspace.tool { f } else { nil } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let p = controller.design.palette, !p.swatches.isEmpty {
        head("Your palette")
        grid(p.swatches.map { ($0.role.map(Self.name) ?? $0.color.hex, Finish($0.color, .paint)) })
      }
      head("Paint"); grid(Self.paints.map { ($0.hex, Finish($0, .paint)) })
      ColorPicker("Any color", selection: $custom, supportsOpacity: false).onChange(of: custom) { pick(Finish(RGB(custom), .paint)) }
      head("Floors and surfaces"); grid(Self.floors)
      Text("Colors keep the material of furniture, so a sofa stays fabric.").font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    .font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.ink).padding(14).frame(width: 276)
  }
  private func head(_ t: String) -> some View { Text(t).font(Theme.title(13)) }
  private static func name(_ r: ColorRole) -> String { switch r { case .walls: "Walls"; case .floor: "Floor"; case .largeFurniture: "Large furniture"; case .accent: "Accent"; case .secondAccent: "Second accent" } }
  private func pick(_ f: Finish) { controller.cancel(); workspace.tool = .paint(f) }
  private func grid(_ list: [(String, Finish)]) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 5), count: 8), alignment: .leading, spacing: 5) {
      ForEach(Array(list.enumerated()), id: \.offset) { _, e in
        Button { pick(e.1) } label: {
          RoundedRectangle(cornerRadius: 7).fill(Color(e.1.color)).frame(width: 26, height: 26)
            .overlay { if let i = Self.symbol(e.1.kind) { Image(systemName: i).font(.system(size: 10)).foregroundStyle(e.1.color.oklab.x > 0.6 ? Color.black.opacity(0.45) : .white.opacity(0.7)) } }
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(current == e.1 ? Theme.accent : .black.opacity(0.15), lineWidth: current == e.1 ? 2.5 : 1))
        }
        .buttonStyle(.plain).help(e.0).accessibilityLabel(e.0)
      }
    }
  }
  private static func symbol(_ k: MaterialKind) -> String? { switch k { case .wood: "line.3.horizontal"; case .carpet: "circle.grid.3x3.fill"; case .tile: "square.grid.2x2"; case .stone: "mountain.2"; default: nil } }
}

/// Quiet until something needs attention.
struct IssueList: View {
  let controller: StudioController
  @Binding var open: Bool
  var body: some View {
    let list = controller.issues, worst = list.map(\.severity).max()
    if !list.isEmpty, !controller.isMoving {
      VStack(alignment: .leading, spacing: 0) {
        if open {
          ScrollView {
            VStack(alignment: .leading, spacing: 2) {
              ForEach(Array(list.enumerated()), id: \.offset) { _, i in
                Button { controller.show(i) } label: {
                  HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: symbol(i.severity)).foregroundStyle(tint(i.severity)).accessibilityHidden(true)
                    Text(controller.describe(i)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                  }
                  .padding(.horizontal, 8).padding(.vertical, 6).contentShape(.rect)
                }
                .buttonStyle(.plain).help("Show it")
              }
            }
            .padding(6)
          }
          .frame(width: 290).frame(maxHeight: min(230, CGFloat(list.count) * 46 + 14))
          Text("Clearances are for comfort. They are not building code.").font(.system(size: 10.5, design: .rounded)).foregroundStyle(Theme.muted).padding(.horizontal, 14).padding(.bottom, 6)
          Divider()
        }
        Button { open.toggle() } label: {
          HStack(spacing: 7) {
            Image(systemName: symbol(worst ?? .hint)).foregroundStyle(tint(worst ?? .hint))
            Text(list.count == 1 ? "1 thing to check" : "\(list.count) things to check")
            Image(systemName: open ? "chevron.down" : "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
          }
          .padding(.horizontal, 12).padding(.vertical, 8).contentShape(.rect)
        }
        .buttonStyle(.plain).help(open ? "Close the list" : "Show overlaps and tight spots").frame(maxWidth: open ? 290 : nil, alignment: .leading)
      }
      .font(.system(size: 12, design: .rounded)).foregroundStyle(Theme.ink).fixedSize(horizontal: true, vertical: false).panel()
    }
  }
  private func symbol(_ s: Issue.Severity) -> String { switch s { case .error: "xmark.octagon.fill"; case .warning: "exclamationmark.triangle.fill"; case .hint: "info.circle" } }
  private func tint(_ s: Issue.Severity) -> Color { switch s { case .error: Theme.bad; case .warning: Theme.warn; case .hint: Theme.muted } }
}

struct KeyGuide: View {
  private let rows: [(String, [(String, String)])] = [
    ("Look around", [("Orbit", "Right-drag, or Option with two fingers"), ("Move", "Two fingers, middle-drag, or W A S D"), ("Zoom", "Pinch, wheel, or Z X"), ("Turn", "Q E"), ("Frame", "F, or double-click"), ("Above / walk", "T / Shift-Tab"), ("Walls", "[ and ]")]),
    ("Furniture", [("Move", "Drag, or M to pick up"), ("Rotate", "Comma and period, Shift for 15°"), ("Nudge", "Arrows, Shift for more, Option for less"), ("No snapping", "Hold Option"), ("Duplicate", "⌘D, or Option-drag"), ("Lock", "⌘L"), ("Remove", "Delete"), ("Next color", "C")]),
    ("Tools", [("Select", "V"), ("Copy", "I"), ("Measure", "Y"), ("Remove", "K"), ("Grid", "G"), ("Time of day", "L"), ("Cancel", "Esc")])]
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(rows, id: \.0) { title, list in
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(Theme.title(13))
          ForEach(list, id: \.0) { a, b in HStack(alignment: .firstTextBaseline) { Text(a).foregroundStyle(Theme.muted).frame(width: 90, alignment: .leading); Text(b) } }
        }
      }
    }
    .font(.system(size: 12, design: .rounded)).foregroundStyle(Theme.ink).padding(16).fixedSize()
  }
}
