import AppKit
import DesignCore
import InspirationKit
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

/// Start screen: recent projects and ways to begin.
public struct HomeView: View {
  let library: LibraryStore, open: (URL) -> Void, create: (Project) -> Void, sample: () -> Void
  let thumbnail: (@MainActor (Asset, FileVault, Int) async -> CGImage?)?, preview: (@MainActor (Project, FileVault, UUID?, CGSize) async -> CGImage?)?
  private let shelf = ProjectShelf()
  @State private var projects: [ProjectInfo]?
  @State private var sheet: Sheet?
  @State private var trashing: ProjectInfo?
  @State private var renaming: ProjectInfo?
  @State private var newName = ""
  @State private var error: String?
  @State private var busy = false
  @State private var dropping = false
  enum Sheet: String, Identifiable { case library, plans; var id: String { rawValue } }

  /// `thumbnail` and `preview` are the same closures the app gives `Workspace`. Without them drawings are used.
  public init(library: LibraryStore, open: @escaping (URL) -> Void, create: @escaping (Project) -> Void, sample: @escaping () -> Void,
              thumbnail: (@MainActor (Asset, FileVault, Int) async -> CGImage?)? = nil, preview: (@MainActor (Project, FileVault, UUID?, CGSize) async -> CGImage?)? = nil) {
    self.library = library; self.open = open; self.create = create; self.sample = sample; self.thumbnail = thumbnail; self.preview = preview
  }

  private var first: Bool { projects?.isEmpty ?? false }
  private var page: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        top
        starts
        if let projects, !projects.isEmpty { recent(projects) } else if first { steps }
      }
      .padding(.horizontal, 44).padding(.vertical, 34).frame(maxWidth: 1180).frame(maxWidth: .infinity)
      .padding(.top, first ? 60 : 0)
    }
  }
  private func recent(_ projects: [ProjectInfo]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Your projects").font(Theme.title(17)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader); Spacer()
        Button("Open another…", action: openOther).buttonStyle(SoftButton())
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 16)], alignment: .leading, spacing: 16) { ForEach(projects) { card($0) } }
    }
  }
  private var screen: some View {
    page
    .background(Theme.canvas)
    .overlay { if dropping { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 7])).padding(12).allowsHitTesting(false) } }
    .dropDestination(for: URL.self) { u, _ in guard let f = u.first, f.isFileURL else { return false }
      if f.pathExtension.lowercased() == ProjectFile.ext { go(f) } else { importPlan(f) }; return true } isTargeted: { dropping = $0 }
    .task { await reload() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await reload() } }
  }
  public var body: some View {
    screen
    .sheet(item: $sheet) { s in
      switch s {
      case .library: LibraryManager(library: library, thumbnail: thumbnail, start: startFrom) { sheet = nil }
      case .plans: LibraryManager(library: library, thumbnail: thumbnail, section: .plans, start: startFrom) { sheet = nil }
      }
    }
    .alert(trashing.map { "Move “\($0.name)” to the Trash?" } ?? "", isPresented: .init(get: { trashing != nil }, set: { if !$0 { trashing = nil } }), presenting: trashing) { p in
      Button("Move to Trash", role: .destructive) { attempt { _ = try shelf.trash(p.url) } }; Button("Cancel", role: .cancel) {}
    } message: { _ in Text("You can put it back from the Trash until you empty it.") }
    .alert("Rename project", isPresented: .init(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { p in
      TextField("Name", text: $newName)
      Button("Rename") { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { attempt { _ = try shelf.rename(p.url, to: n) } } }
      Button("Cancel", role: .cancel) {}
    }
    .alert("That did not work", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
  }

  private var top: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 6) {
        Text(first ? "Welcome to Nook" : "What are we designing today?").font(.system(size: first ? 34 : 27, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
        Text(first ? "Build your own home in 3D, then play with furniture until it feels right. Everything is to scale and stays on this Mac." : "Pick up where you left off, or start something new.")
          .font(.ui(14.5)).foregroundStyle(Theme.muted).frame(maxWidth: 560, alignment: .leading).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      if busy { ProgressView().controlSize(.small).padding(8) }
      if first { Button("Open a project…", action: openOther).buttonStyle(SoftButton()) }
      Button { sheet = .library } label: { Label("My Library", systemImage: "books.vertical") }.buttonStyle(SoftButton())
    }
  }
  private var starts: some View {
    HStack(spacing: 14) {
      StartCard(icon: "doc.viewfinder", title: "Use my floor plan", text: "A picture or PDF of your plan, traced to scale", tint: RGB("#1E8E5A"), action: choosePlan)
      StartCard(icon: "pencil.and.ruler", title: "Draw a floor plan", text: "Drag out rooms, walls, doors and windows on a grid", tint: RGB("#3E7CB1"), action: draw)
      StartCard(icon: "sofa", title: first ? "Explore a sample" : "Sample apartment", text: "A one-bedroom home you can change freely", tint: RGB("#C9772B"), action: sample)
      if !library.library.plans.isEmpty { StartCard(icon: "square.stack.3d.up", title: "Saved plan", text: "The same walls with a fresh look", tint: RGB("#8A5FA8"), action: { sheet = .plans }) }
    }.disabled(busy)
  }
  private var steps: some View {
    HStack(alignment: .top, spacing: 28) {
      ForEach([("1", "Set up your rooms", "Bring in a plan, or draw your own."), ("2", "Gather ideas", "Drop in photos and saved Pinterest pictures to get a palette."), ("3", "Furnish", "Drag furniture in, or let Nook suggest a layout you can change.")], id: \.0) { n, t, d in
        HStack(alignment: .top, spacing: 11) {
          Text(n).font(.ui(13, .bold)).foregroundStyle(Theme.accent).frame(width: 26, height: 26).background(Theme.accent.opacity(0.15), in: .circle)
          VStack(alignment: .leading, spacing: 3) { Text(t).font(.ui(13.5, .semibold)).foregroundStyle(Theme.ink); Hint(d) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
      }
    }.padding(20).background(Theme.panel, in: .rect(cornerRadius: 14))
  }
  private func card(_ p: ProjectInfo) -> some View {
    ProjectCard(info: p, preview: preview) { if p.project != nil { go(p.url) } else { error = p.problem } } menu: {
      if p.project != nil {
        Button("Open") { go(p.url) }
        Button("Rename…") { newName = p.name; renaming = p }
        Button("Duplicate") { attempt { _ = try shelf.duplicate(p.url) } }
      }
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([p.url]) }
      Divider()
      Button("Move to Trash…", role: .destructive) { trashing = p }
    }
  }

  private func reload() async {
    let s = shelf
    projects = await Task.detached(priority: .userInitiated) { s.list() }.value
  }
  private func attempt(_ f: () throws -> Void) { do { try f() } catch { self.error = error.localizedDescription }; Task { await reload() } }
  private func go(_ u: URL) { shelf.remember(u); open(u) }
  private func openOther() { if let u = Panels.open(UTTypeBox.projects, message: "Choose a Nook project") { go(u) } }
  private func startFrom(_ s: SavedPlan) {
    var p = Project(name: s.name); p.plan = s.plan; p.design.useFixtures(s.fixtures ?? [])
    let files = (s.fixtures ?? []).reduce(into: Set([s.plan.underlay?.file].compactMap { $0 })) { $0.formUnion($1.asset.files) }
    if !files.isEmpty { do { open(try shelf.create(p, files: files.map { ($0, library.vault) })) } catch { self.error = error.localizedDescription } } else { create(p) }
  }
  /// A project with no walls opens in the floor plan designer.
  private func draw() {
    let base = "My floor plan", taken = Set((projects ?? []).map(\.name))
    create(Project(name: taken.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0) } ?? base : base))
  }
  private func choosePlan() { if let u = Panels.open(UTTypeBox.plans, message: "Choose a picture or PDF of your floor plan") { importPlan(u) } }
  private func importPlan(_ u: URL) {
    busy = true
    Task {
      defer { busy = false }
      let r = await Task.detached(priority: .userInitiated) { () -> (Data, CGSize)? in
        guard let d = try? Data(contentsOf: u), let i = ImageLoader.load(d), let png = ImageLoader.png(i) else { return nil }
        return (png, CGSize(width: i.width, height: i.height))
      }.value
      guard let (data, size) = r else { error = "“\(u.lastPathComponent)” could not be opened. Use a PNG, JPG, HEIC or PDF."; return }
      do { open(try shelf.create(planImage: data, ext: "png", pixels: [size.width, size.height], name: Words.plain(u.deletingPathExtension().lastPathComponent), units: .imperial)) } catch { self.error = error.localizedDescription }
    }
  }
}

private struct StartCard: View {
  let icon: String, title: String, text: String, tint: RGB, action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 10) {
        Image(systemName: icon).font(.system(size: 21, weight: .medium)).foregroundStyle(.white).frame(width: 46, height: 46).background(Color(tint), in: .rect(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.ui(15, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
          Text(text).font(.ui(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading).lineLimit(2, reservesSpace: true)
        }
      }
      .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.panel, in: .rect(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(hover ? Color(tint) : Theme.line)).shadow(color: .black.opacity(hover ? 0.12 : 0.04), radius: hover ? 10 : 4, y: 2).contentShape(.rect)
    }
    .buttonStyle(.plain).onHover { hover = $0 }.animation(.easeOut(duration: 0.12), value: hover)
  }
}

private struct ProjectCard<M: View>: View {
  let info: ProjectInfo, preview: Previewer?, open: () -> Void
  @ViewBuilder let menu: () -> M
  @State private var image: CGImage?
  @State private var hover = false
  var body: some View {
    Button(action: open) {
      VStack(alignment: .leading, spacing: 0) {
        ZStack {
          Theme.card
          if let image { Color.clear.overlay { Image(decorative: image, scale: 2).resizable().scaledToFill() } }
          else if let p = info.project, !p.plan.walls.isEmpty { PlanPreview(plan: p.plan, design: p.design) }
          else { Image(systemName: info.project == nil ? "exclamationmark.triangle" : "pencil.and.ruler").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.muted) }
        }.frame(height: 150).clipped()
        VStack(alignment: .leading, spacing: 3) {
          Text(info.name).font(.ui(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).padding(.trailing, 26)
          Text(detail).font(.ui(11.5)).foregroundStyle(info.project == nil ? Theme.bad : Theme.muted).lineLimit(1)
          if info.modified > .distantPast { Text("Changed \(info.modified.formatted(.relative(presentation: .named)))").font(.ui(11.5)).foregroundStyle(Theme.muted).lineLimit(1) }
        }.padding(12)
      }
      .background(Theme.panel).clipShape(.rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(hover ? Theme.accent : Theme.line)).contentShape(.rect)
    }
    .buttonStyle(.plain).contextMenu { menu() }.onHover { hover = $0 }.help("Open \(info.name)")
    .overlay(alignment: .bottomTrailing) {
      Menu(content: menu) { Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 28, height: 28).contentShape(.rect) }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().padding(.trailing, 8).padding(.bottom, 40).help("Rename, duplicate and more").accessibilityLabel("More for \(info.name)")
    }
    .task(id: info.modified) {
      guard let p = info.project, !p.plan.walls.isEmpty, let preview, let i = await preview(p, ProjectFile.vault(info.url), nil, CGSize(width: 640, height: 384)), !Task.isCancelled else { return }
      image = i
    }
  }
  private var detail: String {
    guard let p = info.project else { return info.problem ?? "Cannot be read" }
    let area = p.plan.rooms.reduce(0) { $0 + (RoomFacts(p.plan, $1.id)?.area ?? 0) }
    if p.plan.rooms.isEmpty { return p.plan.underlay == nil ? "No walls yet" : "Plan ready to trace" }
    return "\(Length.formatArea(area, p.units)) · \(Words.count(p.plan.rooms.count, "room")) · \(Words.count(p.design.items.count, "item"))"
  }
}
