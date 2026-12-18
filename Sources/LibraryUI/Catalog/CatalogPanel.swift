import CatalogKit
import DesignCore
import MakerKit
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

/// Where the catalog was left, kept while switching modes.
@MainActor @Observable final class CatalogState {
  static let shared = CatalogState()
  var query = CatalogQuery()
  var showFit = false
  var fit = Vec3(1.5, 2, 1)
  @ObservationIgnored var hintedRoom: UUID?
  @ObservationIgnored private var last: (query: CatalogQuery, library: Library, found: [Asset])?
  /// The panel redraws on every project edit; the list only changes with the query or library.
  func results(_ library: Library) -> [Asset] {
    if let last, last.query == query, last.library == library { return last.found }
    let found = query.results(library: library)
    last = (query, library, found)
    return found
  }
}

/// Left-hand browser in design mode.
public struct CatalogPanel: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  @Bindable private var state = CatalogState.shared
  @State private var sheet: Sheet?
  @FocusState private var searching: Bool
  enum Sheet: Identifiable { case make([URL]), photo(URL?), model(URL?), manager(LibrarySection), applyRoom(StyledRoom)
    var id: String { switch self { case .make: "make"; case .photo: "photo"; case .model: "model"; case .manager: "manager"; case .applyRoom(let r): r.id.uuidString } } }

  public init(session: ProjectSession, workspace: Workspace, library: LibraryStore) { self.session = session; self.workspace = workspace; self.library = library }

  public var body: some View {
    let found = state.results(library.library)
    VStack(spacing: 0) {
      VStack(spacing: 9) {
        searchBar
        Tabs(items: [(CatalogTab.room, "By room"), (.type, "By type"), (.mine, "My Library")], selected: state.query.searching ? nil : state.query.tab) { state.query.tab = $0; state.query.text = "" }
        if state.showFit { fitPanel }
      }
      .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 9)
      if !state.query.searching { chips }
      if let id = workspace.replacing, let i = session.project.design.item(id) { swapBanner(i) }
      Rectangle().fill(Theme.line).frame(height: 1)
      content(found)
      Rectangle().fill(Theme.line).frame(height: 1)
      footer
    }
    .background(Theme.panel)
    .dropDestination(for: URL.self) { urls, _ in
      guard let u = urls.first, u.isFileURL else { return false }
      let pictures = urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) ?? false }
      // A finished or running item is shown rather than replaced.
      sheet = pictures.isEmpty ? .model(u) : .make(Maker.shared.phase == .empty ? pictures : [])
      return true
    }
    .onChange(of: Maker.shared.phase) { _, now in
      if case .make = sheet { return }
      switch now { case .ready: workspace.toast = "\(Maker.shared.current?.asset.name ?? "Your item") is ready. Click it at the bottom of the catalog."; case .failed: workspace.toast = "Your item could not be made. Click it at the bottom of the catalog to see why."; default: break }
    }
    .onChange(of: workspace.makerRequest) { sheet = .make([]) }
    .onAppear(perform: hintRoom).onChange(of: workspace.room) { hintRoom() }
    .onChange(of: state.showFit) { syncFit() }.onChange(of: state.fit) { syncFit() }
    .sheet(item: $sheet) { s in
      switch s {
      case .make(let u): MakerSheet(session: session, workspace: workspace, library: library, files: u, simple: { sheet = .photo(nil) }) { sheet = nil }
      case .photo(let u): PhotoSheet(session: session, workspace: workspace, library: library, file: u) { sheet = nil }
      case .model(let u): ModelSheet(session: session, workspace: workspace, library: library, file: u) { sheet = nil }
      case .manager(let section): LibraryManager(library: library, project: (session, workspace), section: section) { sheet = nil }
      case .applyRoom(let r): ApplyRoomSheet(styled: r, session: session, workspace: workspace, library: library) { sheet = nil }
      }
    }
  }

  private func syncFit() { state.query.fit = state.showFit ? state.fit : nil }
  /// Follow the room being worked on, once per change so the user's own choice is kept.
  private func hintRoom() {
    guard let id = workspace.room, id != state.hintedRoom, let r = session.project.plan.room(id), r.kind != .other else { return }
    state.hintedRoom = id; state.query.room = r.kind
  }

  private var searchBar: some View {
    HStack(spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.muted)
        TextField("Search furniture", text: $state.query.text, prompt: Text("")).textFieldStyle(.plain).font(.ui(12.5)).focused($searching).placeholder("Search furniture", shown: state.query.text.isEmpty, font: .ui(12.5)).onExitCommand { state.query.text = ""; searching = false }
        if !state.query.text.isEmpty { IconButton("Clear search", icon: "xmark.circle.fill", size: 18) { state.query.text = "" } }
      }
      .padding(.horizontal, 9).frame(height: 30).background(Theme.card, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(searching ? Theme.accent : Theme.line))
      IconButton("Only show things that fit a space", icon: "ruler", active: state.showFit, size: 30) { withAnimation(.snappy(duration: 0.18)) { state.showFit.toggle() } }
    }
  }
  private var fitPanel: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack { Text("Fits this space").font(.ui(12, .semibold)).foregroundStyle(Theme.ink); Spacer()
        if let i = selected { Button("Size of \(i.asset.name)") { state.fit = i.asset.size }.buttonStyle(.plain).font(.ui(11, .medium)).foregroundStyle(Theme.accent).lineLimit(1) } }
      LengthField("Width up to", value: state.fit.x, units: session.project.units, range: 0.05...20, live: true) { state.fit.x = $0 }
      LengthField("Depth up to", value: state.fit.z, units: session.project.units, range: 0.01...20, live: true) { state.fit.z = $0 }
      LengthField("Height up to", value: state.fit.y, units: session.project.units, range: 0.01...10, live: true) { state.fit.y = $0 }
    }
    .padding(10).background(Theme.card.opacity(0.6), in: .rect(cornerRadius: 10))
  }
  private var selected: PlacedItem? { (workspace.replacing ?? (workspace.selection.count == 1 ? workspace.selection.first : nil)).flatMap(session.project.design.item) }

  @ViewBuilder private var chips: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(spacing: 5) {
          switch state.query.tab {
          case .room: ForEach(RoomKind.allCases.filter { $0 != .other }, id: \.self) { r in Chip(r.title, icon: r.icon, active: state.query.room == r) { state.query.room = r }.id(r.rawValue) }
          case .type: ForEach(AssetCategory.allCases, id: \.self) { c in Chip(c.title, icon: c.icon, active: state.query.category == c) { state.query.category = c }.id(c.rawValue) }
          case .mine:
            ForEach([(MineFilter.saved, "Saved"), (.favourites, "Favorites"), (.recents, "Recent"), (.rooms, "Rooms")], id: \.0) { m, t in Chip(t, active: state.query.mine == m) { state.query.mine = m }.id(m.rawValue) }
          }
        }.padding(.horizontal, 12)
      }
      .scrollIndicators(.never).padding(.bottom, 9)
      .onAppear { scroll(proxy) }.onChange(of: state.query.tab) { scroll(proxy) }.onChange(of: state.query.room) { scroll(proxy) }.onChange(of: state.query.category) { scroll(proxy) }
    }
  }
  private func scroll(_ p: ScrollViewProxy) {
    let id = switch state.query.tab { case .room: state.query.room.rawValue; case .type: state.query.category.rawValue; case .mine: state.query.mine.rawValue }
    withAnimation(.snappy(duration: 0.2)) { p.scrollTo(id, anchor: .center) }
  }
  private func swapBanner(_ i: PlacedItem) -> some View {
    HStack(spacing: 8) {
      Image(systemName: "arrow.2.squarepath").foregroundStyle(Theme.accent)
      Text("Pick something to replace \(i.asset.name)").font(.ui(12, .medium)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      IconButton("Stop replacing", icon: "xmark", size: 22) { workspace.replacing = nil }
    }
    .padding(.horizontal, 12).padding(.vertical, 8).background(Theme.accent.opacity(0.13))
  }

  @ViewBuilder private func content(_ found: [Asset]) -> some View {
    if state.query.tab == .mine, state.query.mine == .rooms, !state.query.searching { rooms }
    else if found.isEmpty { ScrollView { empty.frame(maxWidth: .infinity).padding(.top, 30) } }
    else {
      let saved = Set(library.library.assets.map(\.id))
      ScrollView {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
          ForEach(found) { a in
            AssetCard(asset: a, vault: library.vault, units: session.project.units, favourite: library.library.favourites.contains(a.id), carrying: workspace.carrying?.id == a.id, make: workspace.thumbnail,
                      star: { CatalogActions.toggleFavourite(a.id, library) }) { CatalogActions.pick(a, from: library.vault, session, workspace, library) }
              .contextMenu {
                Button(workspace.replacing == nil ? "Place" : "Use as replacement") { CatalogActions.pick(a, from: library.vault, session, workspace, library) }
                Button(library.library.favourites.contains(a.id) ? "Remove from favorites" : "Add to favorites") { CatalogActions.toggleFavourite(a.id, library) }
                if saved.contains(a.id) { Divider(); Button("Rename or delete…") { sheet = .manager(.items) } }
              }
          }
        }.padding(12)
      }
      .id(scrollKey)
    }
  }
  /// A new list starts at the top.
  private var scrollKey: String { "\(state.query.tab)\(state.query.room)\(state.query.category)\(state.query.mine)\(state.query.text)" }

  @ViewBuilder private var empty: some View {
    if state.query.searching { Empty(icon: "magnifyingglass", title: "Nothing called “\(state.query.text)”", text: state.query.fit == nil ? "Try a simpler word, such as sofa, lamp or oak." : "Try a simpler word, or turn off the space filter.") }
    else if state.query.fit != nil { Empty(icon: "ruler", title: "Nothing fits that space", text: "Make the space a little bigger, or place something and shrink it in the panel on the right.") }
    else if state.query.tab == .mine {
      switch state.query.mine {
      case .favourites: Empty(icon: "star", title: "No favorites yet", text: "Point at anything in the catalog and click its star.")
      case .recents: Empty(icon: "clock", title: "Nothing used yet", text: "Things you place show up here.")
      default: Empty(icon: "books.vertical", title: "Your library is empty", text: "Select something in your home and choose Save to My Library, or make one from a photo below. You can use it in every project.")
      }
    } else { Empty(icon: "sofa", title: "Nothing here", text: "Try another group.") }
  }
  private var rooms: some View {
    ScrollView {
      if library.library.rooms.isEmpty {
        Empty(icon: "square.split.bottomrightquarter", title: "No styled rooms yet", text: "Furnish a room, then choose Save this styled room in the panel on the right.").frame(maxWidth: .infinity).padding(.top, 30)
      } else {
        LazyVStack(spacing: 9) {
          ForEach(library.library.rooms.reversed()) { r in
            Button { sheet = .applyRoom(r) } label: {
              HStack(spacing: 10) {
                StyledRoomPreview(room: r).frame(width: 92, height: 74).background(Theme.canvas, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                  Text(r.name).font(.ui(12.5, .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                  Text("\(r.kind.title), \(Words.count(r.items.count, "item"))").font(.ui(11)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
              }.padding(8).background(Theme.card, in: .rect(cornerRadius: 10)).contentShape(.rect)
            }.buttonStyle(.plain).help("Use this room")
          }
        }.padding(12)
      }
    }
  }
  private var footer: some View { VStack(spacing: 0) { making; bar } }
  /// The item being made while its window is closed.
  @ViewBuilder private var making: some View {
    let m = Maker.shared
    if m.phase != .empty {
      Button { sheet = .make([]) } label: {
        HStack(spacing: 8) {
          if let i = m.live ?? m.photos.first { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(width: 34, height: 34) }
          switch m.phase {
          case .working: Text(m.step).lineLimit(1); Spacer(); ProgressView().controlSize(.small)
          case .failed: Text("Could not make your item"); Spacer(); Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warn)
          default: Text("\(m.current?.asset.name ?? "Your item") is ready").lineLimit(1); Spacer(); Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
          }
        }.font(.ui(12, .medium)).foregroundStyle(Theme.ink).padding(.horizontal, 12).padding(.vertical, 7).background(Theme.accent.opacity(0.13)).contentShape(.rect)
      }.buttonStyle(.plain).help("Open the item being made from photos")
    }
  }
  private var bar: some View {
    HStack(spacing: 6) {
      Menu {
        Button("Make from photos with Claude…", systemImage: "sparkles") { sheet = .make([]) }
        Button("Match a photo to a catalog item…", systemImage: "photo") { sheet = .photo(nil) }
        Button("From a 3D model…", systemImage: "cube") { sheet = .model(nil) }
      } label: { Label("Add your own", systemImage: "plus").font(.ui(12, .medium)) }.menuStyle(.button).fixedSize().help("Make furniture from photos or a 3D file")
      Spacer()
      Button { sheet = .manager(.items) } label: { Text("Manage library").font(.ui(12, .medium)).foregroundStyle(Theme.accent) }.buttonStyle(.plain)
    }.padding(.horizontal, 12).padding(.vertical, 9)
  }
}

struct AssetCard: View {
  let asset: Asset, vault: FileVault, units: UnitSystem, favourite: Bool, carrying: Bool, make: Thumbnailer?
  let star: () -> Void, pick: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: pick) {
      VStack(alignment: .leading, spacing: 4) {
        AssetThumb(asset: asset, vault: vault, make: make).frame(height: 86)
        Text(asset.name).font(.ui(12, .semibold)).foregroundStyle(Theme.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
        Text(Words.size(asset.size, units)).font(.ui(10.5)).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
      }
      .padding(8).frame(maxWidth: .infinity, alignment: .leading)
      .background(Theme.card, in: .rect(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(carrying || hover ? Theme.accent : .clear, lineWidth: carrying ? 2 : 1))
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .help("\(asset.name): \(Words.longSize(asset.size, units))")
    .accessibilityLabel("\(asset.name), \(Words.longSize(asset.size, units))").accessibilityHint("Picks it up to place in the room")
    .overlay(alignment: .topTrailing) {
      if hover || favourite {
        Button(action: star) { Image(systemName: favourite ? "star.fill" : "star").font(.system(size: 11, weight: .semibold)).foregroundStyle(favourite ? Theme.warn : Theme.ink).frame(width: 24, height: 24).background(Theme.panel.opacity(0.9), in: .circle) }
          .buttonStyle(.plain).padding(5).help(favourite ? "Remove from favorites" : "Add to favorites").accessibilityLabel(favourite ? "Remove \(asset.name) from favorites" : "Add \(asset.name) to favorites")
      }
    }
    .onHover { hover = $0 }
  }
}
