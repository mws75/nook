import AppKit
import DesignCore
import GeometryKit
import LayoutKit
import NookTheme
import RenderKit
import SwiftUI

/// The 3D viewport with its overlays and tool strip. The shell puts the catalog and inspector around it.
public struct StudioView: View {
  let session: ProjectSession, workspace: Workspace
  @State private var controller: StudioController?
  public init(session: ProjectSession, workspace: Workspace) { self.session = session; self.workspace = workspace }
  public var body: some View {
    ZStack {
      Theme.canvas
      if let c = controller {
        ViewportHost(controller: c)
        GeometryReader { g in
          OverlayLayer(controller: c, workspace: workspace)
          SelectionBar(controller: c, workspace: workspace)
          HUD(controller: c, workspace: workspace).frame(width: g.size.width, height: g.size.height)
        }
      }
    }
    .clipped()
    .onAppear { if controller == nil { controller = StudioController(session: session, workspace: workspace, services: .live) } }
  }
}

public extension StudioServices {
  static let live = StudioServices(
    resolve: { DragResolver.resolve($0, plan: $1, items: $2, shape: FurnitureBuilder.shape) },
    issues: { IssueFinder.find(plan: $0, items: $1, shape: FurnitureBuilder.shape) })
}

struct ViewportHost: NSViewRepresentable {
  let controller: StudioController
  func makeNSView(context: Context) -> ViewportView {
    let v = ViewportView(controller: controller)
    v.contextMenu = { [weak controller] in controller.map(StudioMenu.make) }
    return v
  }
  func updateNSView(_ v: ViewportView, context: Context) {}
  static func dismantleNSView(_ v: ViewportView, coordinator: ()) { v.close() }
}

/// Right-click menu, built for what is selected.
@MainActor enum StudioMenu {
  static func make(_ c: StudioController) -> NSMenu {
    let m = NSMenu(), items = c.design.items.filter { c.workspace.selection.contains($0.id) }
    func add(_ title: String, _ key: String = "", _ mask: NSEvent.ModifierFlags = [], _ run: @escaping @MainActor () -> Void) {
      let i = NSMenuItem(title: title, action: #selector(Runner.go), keyEquivalent: key), r = Runner(run)
      // The item keeps its target alive; `target` alone is weak.
      i.target = r; i.representedObject = r; i.keyEquivalentModifierMask = mask; m.addItem(i)
    }
    if items.isEmpty {
      if let r = c.workspace.room { add("Zoom to room") { c.frameRoom(r) } }
      add("Show whole home") { c.frameAll() }
      if !c.design.items.isEmpty { add("Select everything in the room", "a", .command) { c.selectAll() } }
    } else {
      let locked = items.allSatisfy(\.locked)
      if !locked {
        add("Pick up", "m") { c.pickUpSelection() }
        if items.contains(where: { $0.asset.support != .wall }) {
          add("Rotate left", ",") { c.rotate(clockwise: false, step: 45) }
          add("Rotate right", ".") { c.rotate(clockwise: true, step: 45) }
        }
      }
      add("Duplicate", "d", .command) { c.duplicate() }
      add(locked ? "Unlock" : "Lock in place", "l", .command) { c.toggleLock() }
      add("Zoom to selection", "f") { c.frameSelection() }
      if !locked { m.addItem(.separator()); add("Remove", "\u{8}") { c.delete() } }
    }
    return m
  }
  @MainActor final class Runner: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func go() { run() }
  }
}
