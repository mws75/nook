import DesignCore
import InspirationKit
import NookTheme
import SwiftUI

/// Shown when nothing is selected: the room or whole home.
struct RoomInspector: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  @State private var openFinish: String?
  @State private var wall: UUID?
  @State private var sheet: Sheet?
  enum Sheet: String, Identifiable { case items, saveRoom; var id: String { rawValue } }

  private var plan: FloorPlan { session.project.plan }
  private var design: Design { session.project.design }
  private var units: UnitSystem { session.project.units }
  private var room: Room? { workspace.room.flatMap(plan.room) }
  private var facts: RoomFacts? { room.flatMap { RoomFacts(plan, $0.id) } }
  private var items: [PlacedItem] { RoomFacts.items(in: room?.id, design, plan) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      if plan.rooms.isEmpty {
        Block { Hint("There are no rooms yet. Draw walls in Floor plan until they close into a loop, and the room appears here.")
          Button("Go to Floor plan") { workspace.mode = .plan }.buttonStyle(SoftButton()) }
      } else {
        surfaces
        palette
      }
      light
      contents
    }
    .onChange(of: workspace.room) { wall = nil }
    .sheet(item: $sheet) { s in
      switch s {
      case .items: ItemListSheet(session: session, workspace: workspace, room: room?.id) { sheet = nil }
      case .saveRoom: if let room { SaveRoomSheet(room: room, session: session, workspace: workspace, library: library) { sheet = nil } }
      }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      Menu {
        Button { workspace.room = nil } label: { if room == nil { Label("Whole home", systemImage: "checkmark") } else { Text("Whole home") } }
        Divider()
        ForEach(plan.rooms) { r in Button { workspace.room = r.id } label: { if r.id == room?.id { Label(r.name, systemImage: "checkmark") } else { Text(r.name) } } }
      } label: {
        HStack(spacing: 6) { Text(room?.name ?? "Whole home").font(Theme.title(16)).foregroundStyle(Theme.ink).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted) }.contentShape(.rect)
      }
      .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Choose which room to work on").accessibilityLabel("Room").accessibilityValue(room?.name ?? "Whole home")
      VStack(alignment: .leading, spacing: 3) {
        if let f = facts {
          Text("\(Length.format(f.interior.x, units)) × \(Length.format(f.interior.y, units)) · \(Length.formatArea(f.area, units))")
        } else if !plan.rooms.isEmpty {
          Text("\(Words.count(plan.rooms.count, "room")) · \(Length.formatArea(plan.rooms.reduce(0) { $0 + (RoomFacts(plan, $1.id)?.area ?? 0) }, units))")
        }
        Text(Words.count(items.count, "item"))
      }.font(.ui(12)).foregroundStyle(Theme.muted).monospacedDigit()
    }.padding(14)
  }

  private var surfaces: some View {
    Block("Walls and floor") {
      if let f = facts, room != nil {
        HStack {
          Text("Paint").font(.ui(12)).foregroundStyle(Theme.muted)
          Spacer()
          Menu {
            Button("All walls") { wall = nil }
            Divider()
            ForEach(f.edges) { e in Button("\(e.name), \(Length.format(max(0, e.length - e.thickness), units))") { wall = e.wall } }
          } label: { Text(f.edges.first { $0.wall == wall }?.name ?? "All walls").font(.ui(12, .medium)) }.menuStyle(.button).fixedSize().help("Walls are named as they appear on the floor plan")
        }
      }
      FinishEditor(title: "Walls", finish: wallFinish, kinds: FinishPresets.walls, palette: InspectorActions.palette(session), library: library, vault: session.vault, open: $openFinish, apply: { n in
        session.editDesign(wall == nil ? "Paint walls" : "Paint wall", coalesce: "walls\(wall?.uuidString ?? "")\(room?.id.uuidString ?? "")") { RoomPaint.walls(n, room: room?.id, wall: wall, plan: plan, in: &$0) }
      }, units: units)
      if wall != nil { Button("Use this on every wall") { session.editDesign("Paint walls") { RoomPaint.walls(wallFinish, room: room?.id, plan: plan, in: &$0) } }.buttonStyle(.plain).font(.ui(11.5, .medium)).foregroundStyle(Theme.accent) }
      FinishEditor(title: "Floor", finish: design.floorFinish(room?.id ?? plan.rooms[0].id), kinds: FinishPresets.floors, palette: InspectorActions.palette(session), library: library, vault: session.vault, open: $openFinish, apply: { n in
        session.editDesign("Change floor", coalesce: "floor\(room?.id.uuidString ?? "")") { RoomPaint.floor(n, room: room?.id, plan: plan, in: &$0) }
      }, units: units)
      Hint("To paint by clicking in the 3D view, use the paint tool there.")
    }
  }
  private var wallFinish: Finish {
    if let e = facts?.edges.first(where: { $0.wall == wall }) { return design.wallFinish(e.wall, e.side) }
    return RoomPaint.mainWall(room: room?.id, plan: plan, design: design)
  }

  private var palette: some View {
    Block("Palette") {
      if let p = InspectorActions.palette(session), !p.swatches.isEmpty {
        PaletteStrip(palette: p).frame(height: 30)
        HStack(spacing: 8) {
          if let room { Button("Use in this room") { apply(p, room.id) } }
          Button("Use everywhere") { apply(p, nil) }
        }.buttonStyle(SoftButton())
      } else { Hint("No palette yet. Add pictures in Inspiration and Nook picks one out, or choose a saved one.") }
      if !library.library.palettes.isEmpty {
        Menu("Saved palettes") {
          ForEach(library.library.palettes) { p in Button(p.name) { session.editDesign("Choose palette") { $0.palette = p } } }
        }.menuStyle(.button).fixedSize().font(.ui(12))
      } else if InspectorActions.palette(session) == nil { Button("Open Inspiration") { workspace.mode = .inspire }.buttonStyle(SoftButton()) }
    }
  }
  private func apply(_ p: Palette, _ room: UUID?) {
    session.editDesign("Apply palette") { d in d.palette = p; PaletteApplier.apply(p, to: &d, plan: plan, room: room) }
    workspace.toast = "Palette applied. Undo puts the old colors back."
  }

  private var light: some View {
    Block("Time of day") {
      HStack(spacing: 8) {
        Image(systemName: design.timeOfDay < 6.5 || design.timeOfDay > 19.5 ? "moon.stars.fill" : "sun.max.fill").foregroundStyle(design.timeOfDay < 6.5 || design.timeOfDay > 19.5 ? Theme.muted : Theme.warn).frame(width: 20)
        Slider(value: Binding(get: { design.timeOfDay }, set: { v in session.editWithoutUndo { $0.design.timeOfDay = (v * 4).rounded() / 4 } }), in: 0...24).controlSize(.small).tint(Theme.accent)
          .accessibilityLabel("Time of day").accessibilityValue(Words.time(design.timeOfDay))
        Text(Words.time(design.timeOfDay)).font(.ui(12, .medium)).foregroundStyle(Theme.ink).monospacedDigit().frame(width: 62, alignment: .trailing)
      }
    }
  }
  private var contents: some View {
    Block("Items") {
      Button { sheet = .items } label: { Label("Item list and prices", systemImage: "list.bullet.rectangle") }.buttonStyle(SoftButton())
      if room != nil {
        Button { sheet = .saveRoom } label: { Label("Save this styled room", systemImage: "square.and.arrow.down") }.buttonStyle(SoftButton()).disabled(items.isEmpty)
        if items.isEmpty { Hint("Add some furniture first, then you can save the room and reuse it.") }
      }
    }
  }
}

struct PaletteStrip: View {
  let palette: Palette
  var body: some View {
    HStack(spacing: 0) {
      ForEach(palette.swatches) { s in Color(s.color).help(s.role.map { "\($0.title) \(s.color.hex)" } ?? s.color.hex) }
    }
    .clipShape(.rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
    .accessibilityElement(children: .ignore).accessibilityLabel("Palette \(palette.name), \(Words.count(palette.swatches.count, "color"))")
  }
}
