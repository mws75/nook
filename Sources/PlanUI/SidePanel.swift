import DesignCore
import NookTheme
import PlanKit
import simd
import SwiftUI

/// Exact values for whatever is selected, or the whole plan.
struct SidePanel: View {
  @Bindable var editor: PlanEditor
  private var plan: FloorPlan { editor.plan }
  private var units: UnitSystem { editor.units }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if editor.draft != nil { DraftCard(editor: editor) }
        else if editor.tool == .calibrate, plan.underlay != nil { ScaleCard(editor: editor) }
        else if editor.tool == .wall { drawing } else {
          if editor.tool == .room { NewRoomPanel(editor: editor) }
          if editor.tool != .fixtures, case .fixture(let id)? = editor.selection, let i = editor.fixture(id) { FixturePanel(editor: editor, item: i).id(id) }
          if editor.tool == .fixtures { FixturesPanel(editor: editor) }
          switch editor.selection {
          case .wall(let id): if let w = plan.wall(id), let s = plan.segment(w) { wall(w, s).id(id) }
          case .opening(let id): if let o = plan.openings.first(where: { $0.id == id }), let s = plan.wall(o.wall).flatMap({ plan.segment($0) }) { opening(o, s).id(id) }
          case .room(let id): if let r = plan.room(id) { RoomPanel(editor: editor, room: r).id(id) }
          case .corner(let id): corner(id)
          case .fixture: EmptyView()
          case nil: if editor.tool != .room && editor.tool != .fixtures { overview }
          }
        }
        if plan.underlay != nil { PictureSettings(editor: editor) }
      }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
    // Below the pieces to drag, so they do not jump when one is put down.
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if editor.tool == .fixtures, case .fixture(let id)? = editor.selection, let i = editor.fixture(id) {
        VStack(spacing: 0) { Divider(); FixturePanel(editor: editor, item: i).id(id).padding(16).frame(maxWidth: .infinity, alignment: .leading) }.background(Theme.panel)
      }
    }
    .background(Theme.panel).font(.system(size: 12.5, design: .rounded))
  }

  // MARK: Nothing selected

  private var overview: some View {
    Group {
      VStack(alignment: .leading, spacing: 10) {
        Heading("Floor plan")
        Picker("Units", selection: .init(get: { units }, set: { u in editor.session.edit("Change units") { $0.units = u } })) { Text("Feet and inches").tag(UnitSystem.imperial); Text("Meters").tag(UnitSystem.metric) }.pickerStyle(.segmented).labelsHidden()
        if let s = PlanMetrics.overall(plan) {
          Row("Overall size", "\(editor.text(s.x)) × \(editor.text(s.y))").help("Measured to the outside of the walls")
          Row("Floor area", Length.formatArea(plan.rooms.reduce(0) { $0 + PlanMetrics.area(plan, $1) }, units))
        } else { Text("Nothing drawn yet. Drag out a room, draw walls, or trace a picture of your plan.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
      }
      if !plan.walls.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          Heading("Rooms")
          if plan.rooms.isEmpty { Text("A room appears when its walls form a closed loop.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
          ForEach(plan.rooms) { r in
            Button { editor.selection = .room(r.id) } label: {
              HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(r.kind.tint).stroke(Theme.line).frame(width: 14, height: 14)
                Text(r.name).foregroundStyle(Theme.ink).lineLimit(1); Spacer(); Text(Length.formatArea(PlanMetrics.area(plan, r), units)).foregroundStyle(Theme.muted)
              }.padding(.horizontal, 8).padding(.vertical, 6).background(Theme.card, in: .rect(cornerRadius: 7)).contentShape(.rect)
            }.buttonStyle(.plain)
          }
        }
        VStack(alignment: .leading, spacing: 8) {
          Heading("All walls")
          LengthField("Ceiling height", value: plan.walls.map(\.height).max() ?? 2.6, units: units, range: PlanEdits.ceilingRange, rooms: true) { v in
            editor.newHeight = v; editor.edit("Set ceiling height") { PlanEdits.setHeight(&$0, Set($0.walls.filter { !PlanEdits.isHalf($0) }.map(\.id)), v) }
          }
        }
        VStack(alignment: .leading, spacing: 8) {
          Button { editor.workspace.mode = .design } label: { Label("See it in 3D", systemImage: "cube") }.buttonStyle(PrimaryButton())
          Button { editor.sheet = .save } label: { Label("Save plan to my library", systemImage: "square.and.arrow.down") }.buttonStyle(SoftButton())
        }
      }
    }
  }
  private var drawing: some View {
    VStack(alignment: .leading, spacing: 10) {
      Heading("New walls")
      HStack(spacing: 6) {
        Button("Inside wall") { editor.newThickness = 0.12 }.buttonStyle(SoftButton(active: editor.newThickness == 0.12))
        Button("Outside wall") { editor.newThickness = 0.2 }.buttonStyle(SoftButton(active: editor.newThickness == 0.2))
      }
      LengthField("Thickness", value: editor.newThickness, units: units, range: PlanEdits.thicknessRange) { editor.newThickness = $0 }
      LengthField("Height", value: editor.newHeight, units: units, range: PlanEdits.ceilingRange, rooms: true) { editor.newHeight = $0 }
      Picker("Lengths are", selection: $editor.insideLengths) { Text("Inside the room").tag(true); Text("Wall centers").tag(false) }.pickerStyle(.segmented).labelsHidden()
      Text(editor.insideLengths ? "Lengths are from wall face to wall face, as a tape measure shows." : "Lengths are from the middle of one wall to the middle of the next.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      if !editor.chain.isEmpty { Button("Finish") { editor.endChain() }.buttonStyle(SoftButton()) }
    }
  }

  // MARK: Selection

  private func wall(_ w: Wall, _ s: WallSegment) -> some View {
    let dims = plan.rooms.compactMap { r in PlanMetrics.dimensions(plan, r).first { $0.walls.contains(w.id) }.map { (r, $0) } }
    return Group {
      VStack(alignment: .leading, spacing: 10) {
        Heading("Wall")
        ForEach(dims, id: \.0.id) { r, d in LengthField("In \(r.name)", value: d.length, units: units, range: 0.1...100, rooms: true) { editor.setDimension(d, $0) } }
        if dims.isEmpty { LengthField("Length", value: s.length, units: units, range: PlanEdits.shortestWall...100, rooms: true) { v in editor.edit("Set wall length") { PlanEdits.setDistance(&$0, from: editor.moveEnd ? w.start : w.end, to: editor.moveEnd ? w.end : w.start, v) } } }
        Button { editor.moveEnd.toggle() } label: { Label("Changing length moves the \(end(s)) end", systemImage: "arrow.left.arrow.right") }.buttonStyle(.plain).foregroundStyle(Theme.accent).help("Switch which end moves")
        LengthField("Thickness", value: w.thickness, units: units, range: PlanEdits.thicknessRange) { v in editor.edit("Set wall thickness") { PlanEdits.setThickness(&$0, PlanEdits.straightRun($0, w.id), v) } }
        LengthField("Height", value: w.height, units: units, range: PlanEdits.heightRange, rooms: true) { v in editor.edit("Set wall height") { p in PlanEdits.setHeight(&p, PlanEdits.straightRun(p, w.id).filter { id in p.wall(id).map { abs($0.height - w.height) < 0.001 } ?? false }, v) } }
        Toggle("Half wall", isOn: .init(get: { PlanEdits.isHalf(w) }, set: { on in
          let full = plan.walls.map(\.height).max() ?? 2.6
          editor.edit(on ? "Make half wall" : "Make full wall") { PlanEdits.setHeight(&$0, [w.id], on ? PlanEdits.halfWall : max(full, 2.4)) }
        })).toggleStyle(.switch).controlSize(.small).help("A low wall you can see over. Only this piece changes; use Add corner to split a wall first.")
        if PlanEdits.part(plan, w.id) != PlanEdits.straightRun(plan, w.id) {
          Toggle("Move only this part", isOn: $editor.partOnly).toggleStyle(.switch).controlSize(.small).help("Pushes this part in or out and leaves the rest of the line, for a wall that steps. Holding Command while dragging does the same.")
        }
        Text("Thickness applies to the whole straight wall, and height to the parts as high as this one.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Button { editor.edit("Add corner") { p in if let c = PlanEdits.split(&p, w.id, at: s.length / 2) { editor.selection = .corner(c) } } } label: { Label("Add corner", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.buttonStyle(SoftButton()).help("Add a corner in the middle so the wall can bend")
        remove
      }
    }
  }
  /// Which end of the wall moves, in words, for the dimension as the first room sees it.
  private func end(_ s: WallSegment) -> String {
    let d = plan.rooms.lazy.compactMap { r in PlanMetrics.dimensions(plan, r).first { $0.walls.contains(s.id) } }.first
    let v = (d.map { $0.b - $0.a } ?? s.b - s.a) * (editor.moveEnd ? 1 : -1)
    return abs(v.x) > abs(v.y) ? (v.x > 0 ? "right" : "left") : (v.y > 0 ? "bottom" : "top")
  }
  private func opening(_ o: Opening, _ s: WallSegment) -> some View {
    let g = editor.gaps(plan, o, s), flat = abs(s.direction.x) >= abs(s.direction.y), forward = flat ? s.direction.x > 0 : s.direction.y > 0
    func set(_ name: String, _ change: (inout Opening) -> Void) { var n = o; change(&n); editor.edit(name) { PlanEdits.setOpening(&$0, n) } }
    return Group {
      VStack(alignment: .leading, spacing: 10) {
        Heading(PlanEditor.name(o.kind))
        Picker("Type", selection: .init(get: { o.kind }, set: { k in set("Change type") { n in
          let d = Opening(wall: n.wall, kind: k, offset: 0)
          n.kind = k; if (k == .window) != (o.kind == .window) { n.sill = d.sill; n.height = d.height }; if k == .slidingDoor || k == .frenchDoor { n.width = max(n.width, d.width) }
        } })) { ForEach(Opening.Kind.allCases, id: \.self) { Text(PlanEditor.name($0)).tag($0) } }
        LengthField("Width", value: o.width, units: units, range: 0.3...max(0.3, o.width + g.before + g.after)) { v in set("Set width") { $0.width = v } }
        LengthField("Height", value: o.height, units: units, range: 0.3...max(0.3, s.height - o.sill)) { v in set("Set height") { $0.height = v } }
        if o.kind == .window { LengthField("Height above floor", value: o.sill, units: units, range: 0...max(0, s.height - 0.3)) { v in set("Set sill") { $0.sill = v } } }
      }
      VStack(alignment: .leading, spacing: 10) {
        Heading("Distance to the corners")
        let before = LengthField(flat ? (forward ? "On the left" : "On the right") : (forward ? "Above" : "Below"), value: g.before, units: units) { v in set("Move \(PlanEditor.name(o.kind).lowercased())") { $0.offset = g.low + v + o.width / 2 } }
        let after = LengthField(flat ? (forward ? "On the right" : "On the left") : (forward ? "Below" : "Above"), value: g.after, units: units) { v in set("Move \(PlanEditor.name(o.kind).lowercased())") { $0.offset = o.offset + g.after - v } }
        if forward { before; after } else { after; before }
        Button("Center on wall") { set("Center \(PlanEditor.name(o.kind).lowercased())") { $0.offset = g.middle } }.buttonStyle(SoftButton())
      }
      if o.kind == .door || o.kind == .frenchDoor {
        VStack(alignment: .leading, spacing: 8) {
          Heading("Opens")
          HStack {
            if o.kind == .door { Button { set("Flip hinge") { $0.hingeAtStart.toggle() } } label: { Label("Swap hinge", systemImage: "arrow.left.and.right") }.buttonStyle(SoftButton()).help("Move the hinge to the other side") }
            Button { set("Flip swing") { $0.swing = $0.swing == .a ? .b : .a } } label: { Label("Swap side", systemImage: "arrow.up.and.down") }.buttonStyle(SoftButton()).help("Open into the other room")
          }
        }
      }
      remove
    }
  }
  private func corner(_ id: UUID) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Heading("Corner")
      Text("\(plan.walls.filter { $0.start == id || $0.end == id }.count) walls meet here. Drag it to reshape the room. It snaps in line with other corners.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      remove
    }
  }
  private var remove: some View { Button { editor.deleteSelection() } label: { Label("Delete", systemImage: "trash") }.buttonStyle(SoftButton()).help("Delete (⌫)") }
}

private struct RoomPanel: View {
  let editor: PlanEditor, room: Room
  @State private var name = ""
  @FocusState private var focused: Bool
  var body: some View {
    Group {
      VStack(alignment: .leading, spacing: 10) {
        Heading("Room")
        TextField("Room name", text: $name).textFieldStyle(.plain).font(.system(size: 14, weight: .semibold, design: .rounded)).focused($focused)
          .padding(.horizontal, 9).padding(.vertical, 7).background(Theme.card, in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.accent : Theme.line)).onSubmit(rename)
        Picker("Type", selection: .init(get: { room.kind }, set: { k in editor.edit("Change room type") { PlanEdits.setKind(&$0, room.id, k) } })) { ForEach(RoomKind.allCases, id: \.self) { Text($0 == .other ? "Other" : PlanNames.title($0)).tag($0) } }
        Row("Floor area", Length.formatArea(PlanMetrics.area(editor.plan, room), editor.units))
      }
      VStack(alignment: .leading, spacing: 8) {
        Heading("Wall to wall")
        let d = PlanMetrics.dimensions(editor.plan, room)
        ForEach(d.indices, id: \.self) { i in LengthField(side(d[i]), value: d[i].length, units: editor.units, range: 0.1...100, rooms: true) { editor.setDimension(d[i], $0) } }
      }
      HStack(spacing: 6) {
        Button { editor.turnRoom(room.id) } label: { Label("Turn", systemImage: "rotate.right") }.help("Turn the room a quarter turn, with what is in it")
        Button { editor.flipRoom(room.id) } label: { Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }.help("Swap left and right")
        Button { editor.duplicate(room.id) } label: { Image(systemName: "plus.square.on.square") }.help("Duplicate (⌘D)").accessibilityLabel("Duplicate room")
      }.buttonStyle(SoftButton())
      Button { editor.deleteSelection() } label: { Label("Delete room", systemImage: "trash") }.buttonStyle(SoftButton()).help("Remove the walls only this room uses")
    }
    .onAppear { name = room.name }.onChange(of: room.name) { name = room.name }.onChange(of: focused) { if !focused { rename() } }
    .onChange(of: editor.renameRequest, initial: true) { old, new in if old != new { focused = true } }
  }
  private func side(_ d: InsideDimension) -> String { let v = d.b - d.a; return abs(v.x) > abs(v.y) * 2 ? (v.x > 0 ? "Top wall" : "Bottom wall") : abs(v.y) > abs(v.x) * 2 ? (v.y > 0 ? "Right wall" : "Left wall") : "Angled wall" }
  private func rename() {
    let n = name.trimmingCharacters(in: .whitespaces)
    if n.isEmpty { name = room.name } else if n != room.name { editor.edit("Rename room") { p in if let i = p.rooms.firstIndex(where: { $0.id == room.id }) { p.rooms[i].name = n } } }
  }
}

private struct PictureSettings: View {
  let editor: PlanEditor
  var body: some View {
    if let u = editor.plan.underlay {
      let degrees = u.rotation * 180 / .pi, quarter = (degrees / 90).rounded() * 90
      VStack(alignment: .leading, spacing: 10) {
        Heading("Plan picture")
        slider("Visibility", u.opacity, 0...1, "\(Int((u.opacity * 100).rounded()))%") { v in editor.editUnderlay("Picture visibility", coalesce: "opacity") { $0.opacity = v } }
        slider("Straighten", quarter - degrees, -10...10, String(format: "%.1f°", quarter - degrees + 0.0)) { v in editor.rotateImage(to: (quarter - v) * .pi / 180, coalesce: "rotate") }
        HStack(spacing: 6) {
          Button { editor.rotateImage(to: Geo.normalized(angle: u.rotation - .pi / 2)) } label: { Image(systemName: "rotate.right") }.buttonStyle(SoftButton()).help("Turn the picture right").accessibilityLabel("Turn the picture right")
          Button { editor.tool = editor.tool == .moveImage ? .select : .moveImage } label: { Label("Move", systemImage: "hand.draw") }.buttonStyle(SoftButton(active: editor.tool == .moveImage)).help("Drag the picture under your walls")
          Button { editor.removeImage() } label: { Image(systemName: "trash") }.buttonStyle(SoftButton()).help("Remove the picture. Your walls stay.").accessibilityLabel("Remove the picture")
        }
        Label(u.calibrated ? "Scale is set" : "Scale is not set yet", systemImage: u.calibrated ? "checkmark.circle" : "exclamationmark.triangle").foregroundStyle(u.calibrated ? Theme.muted : Theme.warn)
      }
    }
  }
  private func slider(_ t: String, _ v: Double, _ r: ClosedRange<Double>, _ s: String, _ set: @escaping @MainActor (Double) -> Void) -> some View {
    VStack(spacing: 2) {
      HStack { Text(t).foregroundStyle(Theme.muted); Spacer(); Text(s).foregroundStyle(Theme.ink).monospacedDigit() }
      Slider(value: .init(get: { min(r.upperBound, max(r.lowerBound, v)) }, set: { set($0) }), in: r).controlSize(.small).accessibilityLabel(t)
    }
  }
}

/// Shapes to drag in, and the size the next one gets.
private struct NewRoomPanel: View {
  @Bindable var editor: PlanEditor
  private static let sizes: [(RoomKind, Double, Double)] = [(.living, 16, 13), (.bedroom, 12, 11), (.kitchen, 11, 10), (.dining, 11, 11), (.bathroom, 8, 5), (.office, 10, 9), (.hallway, 12, 3.5), (.closet, 6, 3)]
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Heading("Add a room")
      Text("Drag on the page to draw one, or drag a shape in.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) { ForEach(PlanPieces.Shape.allCases, id: \.self, content: tile) }
      Picker("Type", selection: $editor.newRoom.kind) {
        Text("Decide by size").tag(RoomKind?.none)
        ForEach(RoomKind.allCases, id: \.self) { Text($0 == .other ? "Other" : PlanNames.title($0)).tag(RoomKind?.some($0)) }
      }.onChange(of: editor.newRoom.kind) { if let s = Self.sizes.first(where: { $0.0 == editor.newRoom.kind }) { editor.newRoom.width = s.1 * Length.foot; editor.newRoom.depth = s.2 * Length.foot } }
      LengthField("Width", value: editor.newRoom.width, units: editor.units, range: 0.5...40, rooms: true, live: true) { editor.newRoom.width = $0 }
      LengthField("Depth", value: editor.newRoom.depth, units: editor.units, range: 0.5...40, rooms: true, live: true) { editor.newRoom.depth = $0 }
      Button { editor.startNewRoom() } label: { Label("Add this size", systemImage: "plus") }.buttonStyle(SoftButton()).help("Puts a room of this size on the pointer")
    }
    VStack(alignment: .leading, spacing: 10) {
      Heading("Walls")
      HStack(spacing: 6) {
        Button("Inside") { editor.newThickness = 0.12 }.buttonStyle(SoftButton(active: editor.newThickness == 0.12))
        Button("Outside") { editor.newThickness = 0.2 }.buttonStyle(SoftButton(active: editor.newThickness == 0.2))
      }
      LengthField("Thickness", value: editor.newThickness, units: editor.units, range: PlanEdits.thicknessRange) { editor.newThickness = $0 }
      LengthField("Height", value: editor.newHeight, units: editor.units, range: PlanEdits.ceilingRange, rooms: true) { editor.newHeight = $0 }
    }
  }
  private func tile(_ s: PlanPieces.Shape) -> some View {
    let on = editor.newRoom.shape == s
    let press = { editor.newRoom.shape = s; editor.startNewRoom() }
    return Button(action: press) {
      Canvas { g, size in
        let p = PlanPieces.room(s, width: 4, depth: 3.4, kind: .other, among: [], thickness: 0.1, height: 2.6)
        guard let r = p.rooms.first, let b = p.bounds else { return }
        let k = min((size.width - 18) / (b.max.x - b.min.x), (size.height - 18) / (b.max.y - b.min.y))
        var path = Path(); path.addLines(p.polygon(r).map { CGPoint(x: size.width / 2 + $0.x * k, y: size.height / 2 + $0.y * k) }); path.closeSubpath()
        g.fill(path, with: .color(Theme.accent.opacity(0.15))); g.stroke(path, with: .color(on ? Theme.accent : Theme.ink), lineWidth: 2.5)
      }.frame(height: 50).background(Theme.card, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Theme.accent : Theme.line)).contentShape(.rect)
    }
    .buttonStyle(.plain).accessibilityLabel(Self.name(s))
    .draggedIn(editor, help: "Drag onto the page, or click and then click where it goes", press: press,
               drag: { if editor.newRoom.shape != s { editor.newRoom.shape = s }; editor.dragIn(.room, at: $0) }, drop: { editor.dropIn(.room, at: $0) })
  }
  static func name(_ s: PlanPieces.Shape) -> String { switch s { case .rectangle: "Rectangle room"; case .ell: "L-shaped room"; case .tee: "T-shaped room"; case .you: "U-shaped room" } }
}

/// Counters to drag out, and everything else to drag in.
private struct FixturesPanel: View {
  let editor: PlanEditor
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Heading("Drag along a wall")
      HStack(spacing: 8) { ForEach(Fixtures.Run.allCases, id: \.self) { r in run(r) } }
      Text("Counter goes round corners, stops at doors, and fills in around what is there.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    group("Kitchen", Fixtures.kitchen)
    group("Bathroom", Fixtures.bathroom)
    group("Laundry", Fixtures.laundry)
  }
  private func run(_ r: Fixtures.Run) -> some View {
    let on = editor.run == r && editor.carriedFixture == nil
    return Button { editor.cancelCarry(); editor.run = r; editor.focusCanvas() } label: {
      VStack(spacing: 4) {
        if let a = r.asset { HStack(spacing: 0) { ForEach(0..<2, id: \.self) { _ in FixtureIcon(asset: a).frame(width: 40) } }.frame(height: 40) }
        Text(r == .counter ? "Counter" : "Upper cabinets").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(on ? Theme.accent : Theme.ink)
      }.frame(maxWidth: .infinity).padding(.vertical, 6).background(on ? Theme.accent.opacity(0.14) : Theme.card, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Theme.accent : Theme.line)).contentShape(.rect)
    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
  private func group(_ title: String, _ types: [String]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Heading(title)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { ForEach(types, id: \.self, content: tile) }
    }
  }
  private func tile(_ type: String) -> some View {
    let press = { editor.cancelCarry(); editor.startFixture(type) }, on = editor.carriedFixture.map { !$0.moving && $0.item.asset.type == type } ?? false
    return Button(action: press) {
      VStack(spacing: 2) {
        if let a = Fixtures.new(type)?.asset { FixtureIcon(asset: a).frame(height: 46) }
        Text(Fixtures.name(type)).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.ink).lineLimit(1)
      }.padding(.vertical, 6).frame(maxWidth: .infinity).background(Theme.card, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Theme.accent : Theme.line)).contentShape(.rect)
    }.buttonStyle(.plain).accessibilityLabel("Add \(Fixtures.name(type).lowercased())")
      .draggedIn(editor, help: "Drag onto the page, or click and then click where it goes", press: press, drag: { editor.dragFixture(type, at: $0) }, drop: { editor.dropFixture(type, at: $0) })
  }
}

private struct FixturePanel: View {
  let editor: PlanEditor, item: PlacedItem
  var body: some View {
    let a = item.asset
    VStack(alignment: .leading, spacing: 10) {
      Heading(Fixtures.name(a))
      LengthField("Width", value: a.size.x, units: editor.units, range: min(a.minSize.x, a.size.x)...max(a.maxSize.x, a.size.x)) { editor.resizeFixture(item.id, width: $0) }
      LengthField("Depth", value: a.size.z, units: editor.units, range: min(a.minSize.z, a.size.z)...max(a.maxSize.z, a.size.z)) { editor.resizeFixture(item.id, depth: $0) }
      Row("Height", editor.text(a.size.y))
      HStack(spacing: 6) {
        Button { editor.turnFixture(item.id) } label: { Label("Turn", systemImage: "rotate.right") }
        Button { editor.liftFixture(item.id, at: .zero, copy: true) } label: { Image(systemName: "plus.square.on.square") }.help("Duplicate (⌘D)").accessibilityLabel("Duplicate")
        Button { editor.deleteFixture(item.id) } label: { Image(systemName: "trash") }.help("Delete (⌫)").accessibilityLabel("Delete")
      }.buttonStyle(SoftButton())
      Text("The same piece is in your 3D design, where you can change its color and doors.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct Heading: View {
  let text: String
  init(_ t: String) { text = t }
  var body: some View { Text(text).font(Theme.title(14)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
}
struct Row: View {
  let label: String, value: String
  init(_ l: String, _ v: String) { label = l; value = v }
  var body: some View { HStack(alignment: .firstTextBaseline) { Text(label).foregroundStyle(Theme.muted); Spacer(); Text(value).foregroundStyle(Theme.ink).monospacedDigit().multilineTextAlignment(.trailing) } }
}
