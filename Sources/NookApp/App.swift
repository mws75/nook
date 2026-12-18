import AppKit
import DesignCore
import GenerateUI
import InspireUI
import LibraryUI
import NookTheme
import PlanKit
import PlanUI
import RenderKit
import StudioUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class AppModel {
  static let shared = AppModel()
  let library = LibraryStore()
  var session: ProjectSession?
  var workspace = Workspace()
  var error: String?
  private var makingSample = false

  let thumbnail: @MainActor (Asset, FileVault, Int) async -> CGImage? = { await Snapshots.thumbnail($0, vault: $1, pixels: $2) }
  let preview: @MainActor (Project, FileVault, UUID?, CGSize) async -> CGImage? = { await Snapshots.design($0, vault: $1, room: $2, size: $3) }

  /// Carries on with what the user wanted once unsaved changes are dealt with.
  var waiting: (() -> Void)?

  func open(_ url: URL) {
    if let s = session, s.url.resolvingSymlinksInPath().standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path { return }
    attempt { let s = try ProjectSession.open(url); show(s, mode: s.project.plan.walls.isEmpty ? .plan : .design) }
  }
  func create(_ p: Project) { attempt { try show(ProjectSession.create(p), mode: p.plan.walls.isEmpty ? .plan : .design) } }
  func sample() {
    guard !makingSample else { return }
    makingSample = true
    Task { create(await SampleHome.make()); makingSample = false }
  }
  func close() { leave {} }
  /// Saves and closes the open project, then goes on. If saving fails the project stays open and the user decides.
  private func leave(discarding: Bool = false, _ next: @escaping () -> Void) {
    if let s = session {
      _ = workspace.cancelMove?()
      guard s.close(discarding: discarding) else { waiting = next; return }
      GenerateView.forget(); session = nil
    }
    waiting = nil; next()
  }
  func retryLeaving() { if let w = waiting { leave(w) } }
  func leaveWithoutSaving() { if let w = waiting { leave(discarding: true, w) } }
  func saveCopyAndLeave() {
    guard let s = session, let w = waiting else { return }
    if saveCopy(s) { leave(discarding: true, w) }
  }
  func saveCopy(_ s: ProjectSession) -> Bool {
    let panel = NSSavePanel(); panel.nameFieldStringValue = "\(s.project.name) copy.\(ProjectFile.ext)"
    guard panel.runModal() == .OK, let u = panel.url else { return false }
    do { try s.saveCopy(to: u); return true } catch { self.error = error.localizedDescription; return false }
  }
  /// Cmd-Z while something is on the pointer puts that back first.
  func undo() { if workspace.cancelMove?() != true { session?.undo() } }
  func toggle(_ edge: HorizontalEdge) { withAnimation(.easeInOut(duration: 0.18)) { if edge == .leading { workspace.showLeft.toggle() } else { workspace.showRight.toggle() } } }
  func toggleBoth() { let show = !(workspace.showLeft || workspace.showRight); withAnimation(.easeInOut(duration: 0.18)) { workspace.showLeft = show; workspace.showRight = show } }
  func redo() { if workspace.cancelMove?() != true { session?.redo() } }
  private func show(_ s: ProjectSession, mode: AppMode = .design) {
    leave { [self] in present(s, mode) }
  }
  private func present(_ s: ProjectSession, _ mode: AppMode) {
    workspace = Workspace()
    workspace.mode = mode
    workspace.thumbnail = thumbnail
    workspace.preview = preview
    workspace.portrait = { await Snapshots.portrait($0, vault: $1, yaw: $2, pitch: $3, pixels: $4, clear: $5) }
    session = s
  }
  private func attempt(_ f: () throws -> Void) { do { try f() } catch { self.error = error.localizedDescription } }
  /// What the 3D view shows, or the whole home from the other screens.
  private func picture(_ s: ProjectSession) async -> CGImage? {
    if workspace.mode == .design, let v = workspace.currentView { return await v() }
    return await Snapshots.design(s.project, vault: s.vault, room: nil, size: CGSize(width: 3840, height: 2160))
  }
  func exportPicture() {
    guard let s = session else { return }
    let panel = NSSavePanel(); panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "\(s.project.name).png"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      guard let i = await picture(s),
            let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { error = "The picture could not be made."; return }
      do { try d.write(to: url); workspace.toast = "Picture saved" } catch { self.error = error.localizedDescription }
    }
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ n: Notification) { 
    NSApp.setActivationPolicy(.regular); NSApp.activate()
    #if NOOK_DRIVER
    Driver.startIfAsked()
    #endif
  }
  func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
    guard let s = AppModel.shared.session else { return .terminateNow }
    s.endInteraction()
    while !s.save() {
      let alert = NSAlert(); alert.messageText = "Your last changes could not be saved"; alert.informativeText = s.saveError ?? ""
      for t in ["Try Again", "Save a Copy…", "Cancel", "Quit Without Saving"] { alert.addButton(withTitle: t) }
      switch alert.runModal() {
      case .alertFirstButtonReturn: continue
      case .alertSecondButtonReturn: if AppModel.shared.saveCopy(s) { return .terminateNow }
      case .alertThirdButtonReturn: return .terminateCancel
      default: return .terminateNow
      }
    }
    return .terminateNow
  }
  func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { AppModel.shared.open(u) } }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

@main struct NookMain: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var model = AppModel.shared
  var body: some Scene {
    Window("Nook", id: "main") {
      RootView(model: model).frame(minWidth: 1100, minHeight: 700)
        .alert("Something went wrong", isPresented: .init(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {} message: { Text(model.error ?? "") }
        .alert("Your last changes could not be saved", isPresented: .init(get: { model.waiting != nil }, set: { _ in })) {
          Button("Try Again") { model.retryLeaving() }
          Button("Save a Copy…") { model.saveCopyAndLeave() }
          Button("Close Without Saving", role: .destructive) { model.leaveWithoutSaving() }
          Button("Cancel", role: .cancel) { model.waiting = nil }
        } message: { Text(model.session?.saveError ?? "") }
    }
    .defaultSize(width: 1440, height: 900)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Home") { model.close() }.keyboardShortcut("n").disabled(model.session == nil)
        Button("Save") { model.session?.save() }.keyboardShortcut("s").disabled(model.session == nil)
        Button("Save Picture…") { model.exportPicture() }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.session == nil)
      }
      CommandGroup(replacing: .undoRedo) {
        // Text fields keep their own undo.
        Button("Undo \(model.session?.undoName ?? "")") { if !inText(redo: false) { model.undo() } }.keyboardShortcut("z")
        Button("Redo \(model.session?.redoName ?? "")") { if !inText(redo: true) { model.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
      }
      CommandGroup(before: .sidebar) {
        Button(model.workspace.showLeft ? "Hide Left Panel" : "Show Left Panel") { model.toggle(.leading) }.keyboardShortcut("0").disabled(model.session == nil || !model.workspace.mode.hasLeft)
        Button(model.workspace.showRight ? "Hide Right Panel" : "Show Right Panel") { model.toggle(.trailing) }.keyboardShortcut("0", modifiers: [.command, .option]).disabled(model.session == nil || !model.workspace.mode.hasRight)
        Button(model.workspace.showLeft || model.workspace.showRight ? "Hide Both Panels" : "Show Both Panels") { model.toggleBoth() }.keyboardShortcut("\\").disabled(model.session == nil)
        Divider()
      }
      CommandMenu("Mode") {
        ForEach(Array(AppMode.allCases.enumerated()), id: \.1) { i, m in
          Button(m.title) { model.workspace.mode = m }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))).disabled(model.session == nil)
        }
      }
    }
  }
  private func inText(redo: Bool) -> Bool {
    guard let t = NSApp.keyWindow?.firstResponder as? NSTextView, let u = t.undoManager, redo ? u.canRedo : u.canUndo else { return false }
    redo ? u.redo() : u.undo()
    return true
  }
}

extension AppMode {
  /// Which sides have a panel in this mode.
  var hasLeft: Bool { self == .design || self == .generate }
  var hasRight: Bool { self != .generate }
  var title: String { switch self { case .plan: "Floor plan"; case .design: "Design"; case .inspire: "Inspiration"; case .generate: "Generate" } }
  var icon: String { switch self { case .plan: "ruler"; case .design: "sofa"; case .inspire: "photo.on.rectangle.angled"; case .generate: "wand.and.stars" } }
}

struct RootView: View {
  let model: AppModel
  var body: some View {
    if let s = model.session { ProjectView(model: model, session: s, workspace: model.workspace).id(ObjectIdentifier(s)) }
    else { HomeView(library: model.library, open: model.open, create: model.create, sample: model.sample,
                  thumbnail: model.thumbnail, preview: model.preview) }
  }
}

struct ProjectView: View {
  let model: AppModel, session: ProjectSession
  @Bindable var workspace: Workspace
  @State private var renaming = false
  @State private var name = ""
  var body: some View {
    VStack(spacing: 0) {
      bar
      Divider()
      switch workspace.mode {
      case .plan: PlanEditorView(session: session, workspace: workspace, library: model.library)
      case .design:
        HStack(spacing: 0) {
          CatalogPanel(session: session, workspace: workspace, library: model.library).sidePanel(workspace.showLeft, width: 290, edge: .leading)
          if workspace.showLeft { Divider() }
          StudioView(session: session, workspace: workspace)
          if workspace.showRight { Divider() }
          InspectorPanel(session: session, workspace: workspace, library: model.library).sidePanel(workspace.showRight, width: 280, edge: .trailing)
        }
      case .inspire: InspireView(session: session, workspace: workspace, library: model.library)
      case .generate: GenerateView(session: session, workspace: workspace, library: model.library)
      }
    }
    .background(Theme.canvas)
    // Replacing an item is done by picking from the catalog, so bring the catalog back for it.
    .onChange(of: workspace.replacing) { _, r in if r != nil, !workspace.showLeft { model.toggle(.leading) } }
    .overlay(alignment: .bottom) {
      if let t = workspace.toast {
        Text(t).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(Theme.ink).padding(.horizontal, 16).padding(.vertical, 10).panel().padding(24).padding(.bottom, workspace.mode == .plan ? 44 : 0)
          .task(id: t) { try? await Task.sleep(for: .seconds(3.5)); if !Task.isCancelled { workspace.toast = nil } }
      }
    }
  }
  private var bar: some View {
    HStack(spacing: 10) {
      Button { model.close() } label: { Image(systemName: "house") }.buttonStyle(SoftButton()).help("All projects").accessibilityLabel("All projects")
      Button { name = session.project.name; renaming = true } label: { Text(session.project.name).font(Theme.title(15)).foregroundStyle(Theme.ink).lineLimit(1) }.buttonStyle(.plain).help("Rename this project")
        .alert("Rename project", isPresented: $renaming) {
          TextField("Name", text: $name)
          Button("Rename") { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { session.edit("Rename project") { $0.name = n } } }
          Button("Cancel", role: .cancel) {}
        }
      if workspace.mode.hasLeft { Button { model.toggle(.leading) } label: { Image(systemName: "sidebar.left") }.buttonStyle(SoftButton(active: workspace.showLeft)).help(workspace.showLeft ? "Hide the left panel (⌘0)" : "Show the left panel (⌘0)").accessibilityLabel(workspace.showLeft ? "Hide left panel" : "Show left panel") }
      if let e = session.saveError { Label("Not saved", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad).help(e) }
      Spacer()
      ForEach(AppMode.allCases, id: \.self) { m in
        Button { workspace.mode = m } label: { Label(m.title, systemImage: m.icon) }.buttonStyle(SoftButton(active: workspace.mode == m))
      }
      Spacer()
      VersionMenu(session: session)
      Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(SoftButton()).disabled(!session.canUndo).accessibilityLabel("Undo")
      Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }.buttonStyle(SoftButton()).disabled(!session.canRedo).accessibilityLabel("Redo")
      if workspace.mode.hasRight { Button { model.toggle(.trailing) } label: { Image(systemName: "sidebar.right") }.buttonStyle(SoftButton(active: workspace.showRight)).help(workspace.showRight ? "Hide the right panel (⌥⌘0)" : "Show the right panel (⌥⌘0)").accessibilityLabel(workspace.showRight ? "Hide right panel" : "Show right panel") }
    }
    .padding(.horizontal, 14).padding(.vertical, 9).background(Theme.panel)
  }
}

/// Saved looks for the same walls.
struct VersionMenu: View {
  let session: ProjectSession
  @State private var renaming = false
  @State private var name = ""
  var body: some View {
    Menu {
      ForEach(session.project.designs) { d in
        Button { session.editWithoutUndo { $0.activeDesign = d.id } } label: {
          if d.id == session.project.activeDesign { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
        }
      }
      Divider()
      Button("Save as new version") {
        session.edit("New version") { p in
          var d = p.design; d.id = UUID(); d.name = "Version \(p.designs.count + 1)"
          p.designs.append(d); p.activeDesign = d.id
        }
      }
      Button("Rename…") { name = session.project.design.name; renaming = true }
      Button("Delete this version", role: .destructive) {
        session.edit("Delete version") { p in p.designs.removeAll { $0.id == p.activeDesign }; p.activeDesign = p.designs[0].id }
      }.disabled(session.project.designs.count < 2)
    } label: { Label(session.project.design.name, systemImage: "square.stack") }
    .menuStyle(.button).fixedSize()
    .alert("Rename version", isPresented: $renaming) {
      TextField("Name", text: $name)
      Button("Rename") { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { session.editDesign("Rename version") { $0.name = n } } }
      Button("Cancel", role: .cancel) {}
    }
  }
}
