import DesignCore
import MakerKit
import InspirationKit
import NookTheme
import SwiftUI

enum LibrarySection: String, CaseIterable, Identifiable {
  case items = "Items", palettes = "Palettes", finishes = "Finishes", plans = "Floor plans", rooms = "Styled rooms"
  var id: String { rawValue }
  var icon: String { switch self { case .items: "sofa"; case .palettes: "paintpalette"; case .finishes: "circle.lefthalf.filled"; case .plans: "ruler"; case .rooms: "square.split.bottomrightquarter" } }
}

/// See, rename, delete and use everything saved. `project` is nil on the home screen.
struct LibraryManager: View {
  let library: LibraryStore
  var project: (session: ProjectSession, workspace: Workspace)?
  var thumbnail: Thumbnailer?
  /// Home screen only: start a project from a saved plan.
  var start: ((SavedPlan) -> Void)?
  @State var section = LibrarySection.items
  let close: () -> Void
  @State private var applyRoom: StyledRoom?
  @State private var deleting: Deletion?
  @State private var replacingPlan: SavedPlan?
  @State private var importing = false
  @State private var error: String?
  struct Deletion: Identifiable { var id = UUID(); var name: String, detail: String, run: (inout Library) -> Void }

  init(library: LibraryStore, project: (session: ProjectSession, workspace: Workspace)? = nil, thumbnail: Thumbnailer? = nil, section: LibrarySection = .items, start: ((SavedPlan) -> Void)? = nil, close: @escaping () -> Void) {
    self.library = library; self.project = project; self.thumbnail = thumbnail ?? project?.workspace.thumbnail; self.start = start; _section = State(initialValue: section); self.close = close
  }
  private var lib: Library { library.library }
  private var units: UnitSystem { project?.session.project.units ?? .imperial }
  private func count(_ s: LibrarySection) -> Int { switch s { case .items: lib.assets.count; case .palettes: lib.palettes.count; case .finishes: lib.finishes.count; case .plans: lib.plans.count; case .rooms: lib.rooms.count } }

  var body: some View {
    SheetFrame(title: "My Library", width: 860, height: 580, close: close) {
      HStack(spacing: 0) {
        VStack(spacing: 3) {
          ForEach(LibrarySection.allCases) { s in
            Button { section = s } label: {
              HStack(spacing: 8) { Image(systemName: s.icon).frame(width: 18); Text(s.rawValue); Spacer(); Text("\(count(s))").foregroundStyle(Theme.muted).monospacedDigit() }
                .font(.ui(13, section == s ? .semibold : .regular)).foregroundStyle(section == s ? Theme.accent : Theme.ink).padding(.horizontal, 10).padding(.vertical, 8)
                .background(section == s ? Theme.accent.opacity(0.14) : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityAddTraits(section == s ? .isSelected : [])
          }
          Spacer()
        }.padding(12).frame(width: 190).background(Theme.card.opacity(0.5))
        Rectangle().fill(Theme.line).frame(width: 1)
        if count(section) == 0 { empty.frame(maxWidth: .infinity, maxHeight: .infinity) } else { ScrollView { grid.padding(16) } }
      }
    } buttons: {
      if let e = error ?? library.saveError { Text(e).font(.ui(12)).foregroundStyle(Theme.bad).lineLimit(2) }
      Spacer()
      if section == .items { Button("Import a 3D model…") { importing = true }.buttonStyle(SoftButton()) }
      if section == .plans, let p = project, !p.session.project.plan.walls.isEmpty { Button("Save this project's plan") { savePlan(p.session) }.buttonStyle(SoftButton()) }
      Button("Done", action: close).buttonStyle(PrimaryButton())
    }
    .sheet(item: $applyRoom) { r in if let p = project { ApplyRoomSheet(styled: r, session: p.session, workspace: p.workspace, library: library) { applyRoom = nil } } }
    .sheet(isPresented: $importing) { ModelSheet(session: nil, workspace: project?.workspace, library: library) { importing = false } }
    .alert(deleting.map { "Delete \($0.name)?" } ?? "", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { d in
      Button("Delete", role: .destructive) { library.edit(d.run) }; Button("Cancel", role: .cancel) {}
    } message: { Text($0.detail) }
    .alert("Replace this project's floor plan?", isPresented: .init(get: { replacingPlan != nil }, set: { if !$0 { replacingPlan = nil } }), presenting: replacingPlan) { p in
      Button("Replace plan", role: .destructive) { usePlan(p) }; Button("Cancel", role: .cancel) {}
    } message: { _ in Text("Counters, showers and appliances are replaced too. Furniture stays where it is, and may end up outside the new walls. You can undo this.") }
  }

  @ViewBuilder private var empty: some View {
    switch section {
    case .items: Empty(icon: section.icon, title: "No saved items", text: "Select something in your home and choose Save to My Library. It is then ready for every project.")
    case .palettes: Empty(icon: section.icon, title: "No saved palettes", text: "Make a palette from your pictures in Inspiration, then save it there.")
    case .finishes: Empty(icon: section.icon, title: "No saved finishes", text: "Open any color in the panel on the right and choose Save to My finishes.")
    case .plans: Empty(icon: section.icon, title: "No saved floor plans", text: "Save a project's plan to start other projects from the same walls.")
    case .rooms: Empty(icon: section.icon, title: "No styled rooms", text: "Furnish a room, then choose Save this styled room in the panel on the right.")
    }
  }
  @ViewBuilder private var grid: some View {
    let wide = [GridItem(.adaptive(minimum: 190), spacing: 12)]
    switch section {
    case .items:
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) { ForEach(lib.assets.reversed()) { a in
        tile(a.name, Words.size(a.size, units), rename: { n in change(\.assets, a.id) { $0.name = n } }, use: project.map { p in ("Place", { CatalogActions.pick(a, from: library.vault, p.session, p.workspace, library); close() }) }, more: project.flatMap { p in blender(a, p.workspace) },
             delete: .init(name: a.name, detail: "Copies already placed in projects stay.") { $0.assets.removeAll { $0.id == a.id }; $0.favourites.remove(a.id); $0.recents.removeAll { $0 == a.id } }) { AssetThumb(asset: a, vault: library.vault, make: thumbnail) }
      } }
    case .palettes:
      LazyVGrid(columns: wide, spacing: 12) { ForEach(lib.palettes.reversed()) { p in
        tile(p.name, Words.count(p.swatches.count, "color"), rename: { n in change(\.palettes, p.id) { $0.name = n } }, use: project.map { pr in ("Use everywhere", {
          pr.session.editDesign("Apply palette") { d in d.palette = p; PaletteApplier.apply(p, to: &d, plan: pr.session.project.plan, room: nil) }
          pr.workspace.toast = "\(p.name) applied"; close() }) },
             delete: .init(name: p.name, detail: "Projects that use it keep their colors.") { $0.palettes.removeAll { $0.id == p.id } }) { PaletteStrip(palette: p).padding(14) }
      } }
    case .finishes:
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(Array(lib.finishes.enumerated()), id: \.offset) { _, f in
        tile(FinishEditor.describe(f), f.image == nil ? f.color.hex : "Uses a photo", rename: nil, use: finishUse(f), delete: .init(name: FinishEditor.describe(f).lowercased(), detail: "Anything already painted with it stays.") { $0.finishes.removeAll { $0 == f } }) { FinishSwatch(finish: f, vault: library.vault) }
      } }
    case .plans:
      LazyVGrid(columns: wide, spacing: 12) { ForEach(lib.plans.reversed()) { p in
        tile(p.name, "\(Words.count(p.plan.rooms.count, "room")) · \(Length.formatArea(p.plan.rooms.reduce(0) { $0 + (RoomFacts(p.plan, $1.id)?.area ?? 0) }, units))", rename: { n in change(\.plans, p.id) { $0.name = n } },
             use: start.map { s in ("New project", { close(); s(p) }) } ?? project.map { pr in ("Use here", { if pr.session.project.plan.walls.isEmpty { usePlan(p) } else { replacingPlan = p } }) },
             delete: .init(name: p.name, detail: "Projects made from it stay.") { $0.plans.removeAll { $0.id == p.id } }) { PlanPreview(plan: p.plan) }
      } }
    case .rooms:
      LazyVGrid(columns: wide, spacing: 12) { ForEach(lib.rooms.reversed()) { r in
        tile(r.name, "\(r.kind.title), \(Words.count(r.items.count, "item"))", rename: { n in change(\.rooms, r.id) { $0.name = n } }, use: project.map { _ in ("Use…", { applyRoom = r }) },
             delete: .init(name: r.name, detail: "Rooms already furnished with it stay.") { $0.rooms.removeAll { $0.id == r.id } }) { StyledRoomPreview(room: r).padding(6) }
      } }
    }
  }
  /// Paints the chosen items when there are any, otherwise the walls.
  private func finishUse(_ f: Finish) -> (String, () -> Void)? {
    guard let p = project else { return nil }
    return ("Paint", {
      do { if let i = f.image { try library.vault.copy([i], to: p.session.vault) } } catch { self.error = "That finish's picture is missing."; return }
      p.workspace.tool = .paint(f); p.workspace.mode = .design; p.workspace.toast = "Click a wall, floor or item to paint it"; close()
    })
  }
  private func change<T: Identifiable>(_ list: WritableKeyPath<Library, [T]>, _ id: T.ID, _ body: (inout T) -> Void) {
    library.edit { l in if let i = l[keyPath: list].firstIndex(where: { $0.id == id }) { body(&l[keyPath: list][i]) } }
  }
  /// Opens a saved item in Blender, with the window that brings the edit back. Not for imported 3D files, which Nook cannot rebuild.
  private func blender(_ a: Asset, _ workspace: Workspace) -> (String, () -> Void)? {
    if case .model = a.source { return nil }
    guard Blender.find() != nil else { return nil }
    return ("Edit in Blender", {
      let m = Maker.shared
      guard m.phase == .empty else { error = "Finish or save the item you are making from photos first. It is at the bottom of the catalog."; return }
      m.reopen(a, files: library.vault, replacing: true); m.openInBlender()
      close(); workspace.makerRequest += 1
    })
  }
  private func tile(_ name: String, _ detail: String, rename: ((String) -> Void)?, use: (String, () -> Void)?, more: (String, () -> Void)? = nil, delete: Deletion, @ViewBuilder picture: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      picture().frame(height: 104).frame(maxWidth: .infinity).background(Theme.canvas, in: .rect(cornerRadius: 8))
      if let rename { CommitField(label: "Name", value: name, font: .ui(12.5, .semibold), commit: rename).help("Type to rename") }
      else { Text(name).font(.ui(12.5, .semibold)).foregroundStyle(Theme.ink).lineLimit(1) }
      Text(detail).font(.ui(11)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.75)
      HStack {
        if let use { Button(use.0, action: use.1).buttonStyle(SoftButton()) }
        if let more { Button(more.0, action: more.1).buttonStyle(SoftButton()).lineLimit(1).help("Open it in Blender to change it by hand, then bring it back") }
        Spacer()
        IconButton("Delete \(name)", icon: "trash") { deleting = delete }
      }
    }
    .padding(10).background(Theme.card, in: .rect(cornerRadius: 11))
  }
  private func savePlan(_ s: ProjectSession) {
    do {
      if let f = s.project.plan.underlay?.file { try s.vault.copy([f], to: library.vault) }
      let saved = SavedPlan(name: s.project.name, project: s.project)
      try s.vault.copy((saved.fixtures ?? []).reduce(into: Set<String>()) { $0.formUnion($1.asset.files) }, to: library.vault)
      library.edit { $0.plans.append(saved) }; error = nil
    } catch { self.error = "Could not save the plan's pictures." }
  }
  private func usePlan(_ p: SavedPlan) {
    guard let pr = project else { return }
    do {
      if let f = p.plan.underlay?.file { try library.vault.copy([f], to: pr.session.vault) }
      try library.vault.copy((p.fixtures ?? []).reduce(into: Set<String>()) { $0.formUnion($1.asset.files) }, to: pr.session.vault)
    } catch { self.error = "The plan's picture is missing from the library."; return }
    pr.session.edit("Use saved plan") { $0.plan = p.plan; $0.design.useFixtures(p.fixtures ?? []) }
    pr.workspace.room = nil; pr.workspace.selection = []; pr.workspace.frameRequest += 1; pr.workspace.toast = "Floor plan replaced"; close()
  }
}

struct FinishSwatch: View {
  let finish: Finish, vault: FileVault
  @State private var image: CGImage?
  var body: some View {
    ZStack { Color(finish.color); if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
      .frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(.rect(cornerRadius: 8))
      .task(id: finish) { if let d = finish.image.flatMap(vault.data) { image = await Task.detached { ImageLoader.load(d, maxPixels: 400) }.value } }
  }
}
