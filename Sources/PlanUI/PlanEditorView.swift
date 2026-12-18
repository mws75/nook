import DesignCore
import NookTheme
import PlanKit
import SwiftUI
import UniformTypeIdentifiers

/// Full-window 2D floor plan editor.
public struct PlanEditorView: View {
  @State private var editor: PlanEditor
  public init(session: ProjectSession, workspace: Workspace, library: LibraryStore) {
    _editor = State(initialValue: PlanEditor(session: session, workspace: workspace, library: library))
  }
  init(editor: PlanEditor) { _editor = State(initialValue: editor) }
  public var body: some View { EditorLayout(editor: editor) }
}

struct EditorLayout: View {
  @Bindable var editor: PlanEditor
  @State private var dropping = false
  private var empty: Bool { editor.plan.walls.isEmpty && editor.plan.underlay == nil && editor.box == nil && editor.carry == nil && editor.chain.isEmpty }

  var body: some View {
    HStack(spacing: 0) {
      ToolRail(editor: editor)
      Divider()
      ZStack {
        PlanCanvas(editor: editor)
        if empty { BlankPage(editor: editor).allowsHitTesting(false) }
        VStack(spacing: 0) {
          banner.padding(.top, 34)
          Spacer(minLength: 0)
          HStack(alignment: .bottom, spacing: 10) {
            HintBar(editor: editor)
            Spacer(minLength: 0)
            SnapControls(editor: editor)
            ZoomButtons(editor: editor)
          }
        }
        .padding(.leading, 34).padding(.trailing, 14).padding(.bottom, 14)
        if editor.editing != nil { DimensionEditor(editor: editor) }
        if dropping {
          RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.accent, style: .init(lineWidth: 3, dash: [10, 7])).background(Theme.accent.opacity(0.08), in: .rect(cornerRadius: Theme.radius))
            .overlay { Text("Drop your floor plan here").font(Theme.title(20)).foregroundStyle(Theme.ink).padding(18).panel() }.padding(10).allowsHitTesting(false)
        }
      }
      .clipped()
      .onDrop(of: [.fileURL, .image, .pdf], isTargeted: $dropping) { editor.drop($0) }
      if editor.workspace.showRight { Divider() }
      SidePanel(editor: editor).sidePanel(editor.workspace.showRight, width: 272, edge: .trailing)
    }
    .background(Theme.canvas)
    .onAppear { editor.prepare() }.onDisappear { editor.finish() }
    .task(id: editor.plan.underlay?.file) { await editor.loadImage() }
    .onChange(of: editor.plan) { editor.tidySelection() }
    .sheet(item: $editor.sheet) { s in
      switch s { case .saved: SavedPlansSheet(editor: editor); case .save: SavePlanSheet(editor: editor) }
    }
    .confirmationDialog("Resize the walls too?", isPresented: .init(get: { editor.pendingScale != nil }, set: { if !$0 { editor.pendingScale = nil } }), presenting: editor.pendingScale) { s in
      Button("Resize picture and walls") { editor.finishScale(s, walls: true) }
      Button("Resize only the picture") { editor.finishScale(s, walls: false) }
      Button("Cancel", role: .cancel) { editor.pendingScale = nil }
    } message: { s in
      Text("The new scale makes the picture \(String(format: "%.0f%%", s.factor * 100)) of its current size. If you traced the walls from this picture, resize them together.")
    }
  }
  @ViewBuilder private var banner: some View {
    if editor.finding { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Looking for walls…") }.font(.system(size: 13, design: .rounded)).padding(14).panel() }
    else if editor.plan.underlay?.calibrated == false, editor.tool != .calibrate, editor.draft == nil {
      HStack(spacing: 12) {
        Label("Sizes are only a guess until you set the scale.", systemImage: "ruler").foregroundStyle(Theme.ink)
        Button("Set the scale") { editor.tool = .calibrate }.buttonStyle(PrimaryButton())
      }.font(.system(size: 13, design: .rounded)).padding(10).padding(.leading, 6).panel()
    }
  }
}

/// Build-mode tools down the left side.
struct ToolRail: View {
  let editor: PlanEditor
  private var hasImage: Bool { editor.plan.underlay != nil }
  var body: some View {
    ScrollView(.vertical) {
      VStack(spacing: 4) {
        tool("Select", "cursorarrow", .select, "Select, move and edit (V)")
        tool("Room", "plus.square.dashed", .room, "Draw a room by dragging (R)")
        tool("Walls", "pencil.and.ruler", .wall, "Draw walls (W)")
        tool("Door", "door.left.hand.open", .opening(.door), "Add a door (D)")
        tool("French", "door.french.closed", .opening(.frenchDoor), "Add a pair of French doors")
        tool("Sliding", "rectangle.split.2x1", .opening(.slidingDoor), "Add a sliding door")
        tool("Window", "window.vertical.closed", .opening(.window), "Add a window (N)")
        tool("Opening", "rectangle.portrait", .opening(.passage), "Add an opening with no door (O)")
        tool("Fixtures", "sink", .fixtures, "Add counters, sinks, showers and appliances (C)")
        tool("Measure", "ruler", .measure, "Measure any distance (M)")
        Divider().padding(.vertical, 4)
        action("Plan image", "photo.badge.plus", "Choose a picture or PDF of your plan") { editor.chooseImage() }
        if hasImage {
          tool("Set scale", "scalemass", .calibrate, "Set the real size of the picture")
          action("Find walls", "wand.and.sparkles", "Look for walls in the picture") { editor.findWalls() }.disabled(editor.finding || editor.image == nil)
        }
        action("My plans", "books.vertical", "Save this plan or use a saved one") { editor.sheet = .saved }
      }.padding(8)
    }.scrollIndicators(.never).frame(width: 84).background(Theme.panel)
  }
  private func tool(_ t: String, _ icon: String, _ tool: PlanTool, _ help: String) -> some View {
    let pick = { editor.draft = nil; editor.tool = tool; editor.focusCanvas() }, b = button(t, icon, help, on: editor.tool == tool && editor.draft == nil, pick)
    return Group { if case .opening = tool { b.draggedIn(editor, help: help, press: pick, drag: { editor.dragIn(tool, at: $0) }, drop: { editor.dropIn(tool, at: $0) }) } else { b } }
  }
  private func action(_ t: String, _ icon: String, _ help: String, _ run: @escaping () -> Void) -> some View { button(t, icon, help, on: false, run) }
  private func button(_ t: String, _ icon: String, _ help: String, on: Bool, _ run: @escaping () -> Void) -> some View {
    Button(action: run) {
      VStack(spacing: 3) { Image(systemName: icon).font(.system(size: 17)).frame(height: 21); Text(t).font(.system(size: 10.5, weight: .medium, design: .rounded)).lineLimit(1) }
        .foregroundStyle(on ? Theme.accent : Theme.ink).frame(width: 68, height: 47)
        .background(on ? Theme.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 9)).contentShape(.rect)
    }.buttonStyle(.plain).help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected : [])
  }
}

struct ZoomButtons: View {
  let editor: PlanEditor
  var body: some View {
    HStack(spacing: 2) {
      icon("minus", "Zoom out (-)") { editor.zoomCentre(0.8) }
      icon("plus", "Zoom in (+)") { editor.zoomCentre(1.25) }
      icon("arrow.up.left.and.arrow.down.right", "Show everything (0)") { editor.fit() }
    }.padding(4).panel()
  }
  private func icon(_ n: String, _ help: String, _ run: @escaping () -> Void) -> some View {
    Button(action: run) { Image(systemName: n).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 30, height: 28).contentShape(.rect) }.buttonStyle(.plain).help(help).accessibilityLabel(help)
  }
}

extension View {
  /// Press it as a button, or drag it onto the plan.
  /// `drag` and `drop` get a point on the canvas, or nil outside it.
  func draggedIn(_ editor: PlanEditor, help: String, press: @escaping () -> Void, drag: @escaping (CGPoint?) -> Void, drop: @escaping (CGPoint?) -> Void) -> some View {
    overlay { DragSource(editor: editor, help: help, press: press, drag: drag, drop: drop).accessibilityHidden(true) }
  }
}
/// Plain mouse handling, so the drag carries on over the canvas.
private struct DragSource: NSViewRepresentable {
  let editor: PlanEditor, help: String, press: () -> Void, drag: (CGPoint?) -> Void, drop: (CGPoint?) -> Void
  func makeNSView(context: Context) -> Source { Source() }
  func updateNSView(_ v: Source, context: Context) { v.source = self; v.toolTip = help }
  final class Source: NSView {
    var source: DragSource?
    private var from: NSPoint?, dragging = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { from = e.locationInWindow; dragging = false }
    override func mouseDragged(with e: NSEvent) {
      guard let from, let s = source else { return }
      let p = e.locationInWindow
      if !dragging { guard hypot(p.x - from.x, p.y - from.y) > 5 else { return }; dragging = true; NSCursor.closedHand.push() }
      s.drag(s.editor.onCanvas(p))
    }
    override func mouseUp(with e: NSEvent) {
      guard from != nil, let s = source else { return }
      from = nil
      if dragging { dragging = false; NSCursor.pop(); s.drop(s.editor.onCanvas(e.locationInWindow)) }
      else if bounds.contains(convert(e.locationInWindow, from: nil)) { s.press() }
    }
  }
}

/// Snapping, grid step and units.
struct SnapControls: View {
  @Bindable var editor: PlanEditor
  var body: some View {
    HStack(spacing: 10) {
      Toggle("Snap", isOn: $editor.snapping).toggleStyle(.switch).controlSize(.mini).help("Line things up with walls, corners and the grid. Hold Option to do the opposite for a moment.")
      Picker("Grid", selection: $editor.gridChoice) {
        Text("Auto grid").tag(Double?.none)
        ForEach(editor.gridSteps, id: \.self) { Text(editor.text($0)).tag(Double?.some($0)) }
      }.labelsHidden().fixedSize().disabled(!editor.snapping).help("How far things jump when dragged")
      Toggle(isOn: $editor.showFurniture) { Image(systemName: "sofa") }.toggleStyle(.button).help("Show outlines of your furniture").accessibilityLabel("Show furniture")
      Picker("Units", selection: .init(get: { editor.units }, set: { u in editor.gridChoice = nil; editor.session.edit("Change units") { $0.units = u } })) { Text("ft").tag(UnitSystem.imperial); Text("m").tag(UnitSystem.metric) }
        .pickerStyle(.segmented).labelsHidden().fixedSize().help("Feet and inches, or meters")
    }.font(.system(size: 12, design: .rounded)).controlSize(.small).padding(.horizontal, 10).frame(height: 36).panel()
  }
}

/// What an empty page says. Clicks go through to the page.
struct BlankPage: View {
  let editor: PlanEditor
  var body: some View {
    VStack(spacing: 10) {
      RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.accent, style: .init(lineWidth: 2, dash: [7, 5])).frame(width: 120, height: 84)
        .overlay(alignment: .bottomTrailing) { Image(systemName: "cursorarrow").font(.system(size: 20)).foregroundStyle(Theme.ink).offset(x: 14, y: 16) }.padding(.bottom, 14)
      Text(title).font(Theme.title(22)).foregroundStyle(Theme.ink)
      Text("Or drag a shape in from the right. To trace a picture instead, drop it here.").font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.muted)
    }
  }
  private var title: String {
    switch editor.tool {
    case .wall: "Click from corner to corner to draw walls"
    case .room: "Drag anywhere to draw your first room"
    default: "Pick Room on the left, then drag out your first room"
    }
  }
}

/// One line saying what to do next.
struct HintBar: View {
  let editor: PlanEditor
  var body: some View {
    Text(text).font(.system(size: 12, design: .rounded)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.vertical, 8).panel()
  }
  private var text: String {
    if editor.draft != nil { return "Click a wall or door to leave it out or put it back." }
    if editor.editing != nil { return "Type the size you measured. The end with the green dot moves." }
    if let f = editor.carriedFixture { return f.moving ? "Let go to put it down. Press R to turn it, Esc to put it back." : "Click to put it down. Walls and counters pull it into place. Press R to turn it, Esc to cancel." }
    if editor.stroke != nil { return "Drag along the wall, and round the corner if you like. Let go to finish." }
    if editor.carry?.moving != nil { return "Let go to put the room down. Esc puts it back." }
    if editor.carry != nil { return "Click to put the room down. Press R to turn it, F to flip it, Esc to cancel." }
    switch editor.tool {
    case .room:
      if editor.box == nil { return "Drag out a room. Start from a wall or corner to share it with the room next door." }
      return "Let go or click to finish, or type a size such as \(editor.units == .imperial ? "12 x 10" : "3.5 x 4") and press Return. Shift makes a square."
    case .fixtures:
      if case .fixture? = editor.selection { return "Drag to move it, or press Delete to remove it." }
      return editor.run == .counter ? "Drag along a wall to add counter. Drop a sink or stove into it from the right." : "Drag along a wall to add upper cabinets."
    case .measure: return editor.tape?.done == false ? "Click where to measure to." : "Click or drag between two points. It snaps to wall faces."
    case .wall:
      if editor.chain.isEmpty { return editor.plan.underlay == nil ? "Drag out a wall, or click from corner to corner." : "Click the middle of a wall at one of its corners." }
      return "Click the next corner, or type a length and press Return. Double-click or Esc to finish. Shift keeps it straight."
    case .opening(let k): return "Click a wall to add \(k == .passage ? "an opening" : k == .window ? "a window" : "a door"), or drag one in from the toolbar."
    case .calibrate: 
      return switch editor.calibration.points.count {
      case 0: editor.calibration.door ? "Click one side of a door opening." : "Click one end of a length you know."
      case 1: "Now click the other end."
      default: "Type the length on the right. Drag either end of the line to adjust it."
      }
    case .moveImage: return "Drag the picture to line it up with your walls."
    case .select:
      switch editor.selection {
      case .wall: return "Drag the wall to move it. Hold ⌘ to push out just this part."
      case .corner: return "Drag the corner, or use the arrow keys for tiny steps."
      case .opening: return "Drag to slide it along the wall, or type the distances on the right."
      case .fixture: return "Drag to move it. Drop it on a counter to fit it in."
      case .room: return "Drag the room to move it. Click any measurement to type the exact size."
      case nil: return "Click a wall, door or room to change it, or drag to move it. Click a measurement to type the exact size."
      }
    }
  }
}

/// Field that opens over a clicked measurement.
struct DimensionEditor: View {
  let editor: PlanEditor
  @State private var text = ""
  @State private var invalid = false
  @FocusState private var focused: Bool
  var body: some View {
    if let d = editor.editing {
      let a = editor.toScreen(d.a), b = editor.toScreen(d.b), x = (a.x + b.x) / 2, y = (a.y + b.y) / 2
      VStack(alignment: .leading, spacing: 8) {
        Text("Wall to wall").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.muted)
        HStack(spacing: 6) {
          TextField("Length", text: $text).textFieldStyle(.plain).focused($focused).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
            .padding(.horizontal, 8).padding(.vertical, 5).frame(width: 96).background(Theme.card, in: .rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(invalid ? Theme.bad : Theme.accent)).onSubmit(apply).onExitCommand { editor.editing = nil }
          Button("Set", action: apply).buttonStyle(PrimaryButton())
        }
        Button { editor.moveEnd.toggle() } label: { Label("Move the other end", systemImage: "arrow.left.arrow.right") }.buttonStyle(.plain).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.accent)
        if invalid { Text("Try \(editor.units == .imperial ? "12' 6\"" : "3.8 m")").font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.bad) }
      }
      .padding(12).panel().fixedSize()
      .position(x: min(max(100, x), editor.size.width - 100), y: min(max(80, y + 50), editor.size.height - 80))
      .onAppear { show(d) }.onChange(of: editor.editing) { if let d = editor.editing { show(d) } }
    }
  }
  private func show(_ d: InsideDimension) { text = editor.text(d.length); invalid = false; focused = true }
  private func apply() {
    guard let d = editor.editing else { return }
    if text == editor.text(d.length) { editor.editing = nil; return }
    guard let v = Length.parse(text, bare: editor.units == .imperial ? .feet : .metres), (0.1...100).contains(v) else { invalid = true; return }
    editor.setDimension(d, v)
  }
}
