import AppKit
import DesignCore
import Foundation
import GeometryKit
import Observation
import simd

/// Rules the studio borrows from the layout engine, passed in so that this module does not depend on it.
public struct StudioServices: Sendable {
  public var resolve: @Sendable (DragQuery, FloorPlan, [PlacedItem]) -> DragResult
  public var issues: @Sendable (FloorPlan, [PlacedItem]) -> [Issue]
  public init(resolve: @escaping @Sendable (DragQuery, FloorPlan, [PlacedItem]) -> DragResult, issues: @escaping @Sendable (FloorPlan, [PlacedItem]) -> [Issue]) {
    self.resolve = resolve; self.issues = issues
  }
}

public struct InputModifiers: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let shift = Self(rawValue: 1), option = Self(rawValue: 2), command = Self(rawValue: 4), control = Self(rawValue: 8)
}

/// What SwiftUI draws over the 3D view, in view points.
public struct StudioOverlay: Equatable, Sendable {
  public struct Line: Equatable, Sendable { public var a: CGPoint, b: CGPoint }
  public struct Label: Equatable, Sendable, Identifiable { public var id: Int, at: CGPoint, line: Line, metres: Double, editable: Bool }
  public struct Ring: Equatable, Sendable { public var points: [CGPoint], handle: CGPoint, degrees: Int?, center: CGPoint }
  public struct Status: Equatable, Sendable { public var text: String, level: FootprintStatus }
  public var guides: [Line] = [], distances: [Label] = [], measures: [Label] = []
  public var ring: Ring?
  /// Vertical handle for things on walls.
  public var riser: CGPoint?
  public var toolbar: CGPoint?
  public var marquee: CGRect?
  public var status: Status?
  public init() {}
}
public enum StudioCursor: Sendable { case arrow, open, closed, cross }

/// Everything the studio does in answer to input. It has no view: tests call it directly with points and keys.
@MainActor @Observable public final class StudioController {
  public let session: ProjectSession, workspace: Workspace
  @ObservationIgnored public let scene: SceneModel
  @ObservationIgnored let services: StudioServices
  public internal(set) var overlay = StudioOverlay()
  public internal(set) var issues: [Issue] = []
  /// Moving something, by drag or stuck to the pointer.
  public internal(set) var isMoving = false
  public internal(set) var cursor: StudioCursor = .arrow

  @ObservationIgnored public internal(set) var camera = StudioCamera()
  @ObservationIgnored public private(set) var size = CGSize(width: 900, height: 600)
  /// Set by the viewport: asks for a new frame.
  @ObservationIgnored public var redraw: () -> Void = {}
  /// Set by the viewport: takes keyboard focus, so Esc and the rotate keys work right after a pick in the catalog.
  @ObservationIgnored public var takeFocus: () -> Void = {}
  @ObservationIgnored public var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

  // Camera
  @ObservationIgnored var tween: (from: StudioCamera, to: StudioCamera, t: Float, seconds: Float)?
  @ObservationIgnored var held: Set<Character> = []
  @ObservationIgnored var fast = false
  @ObservationIgnored var homeCamera: StudioCamera?
  @ObservationIgnored var walker = WalkCollider(FloorPlan())
  @ObservationIgnored var shownView: ViewMode = .dollhouse
  @ObservationIgnored var framed = false
  // Pointer
  @ObservationIgnored var gesture: Gesture = .none
  @ObservationIgnored var carry: Carry?
  /// An item being turned or raised by its handle.
  @ObservationIgnored var adjusted: Carry?
  @ObservationIgnored var pointer = CGPoint.zero
  @ObservationIgnored var pointerInside = false
  @ObservationIgnored var pointerTime = 0.0
  @ObservationIgnored var pointerSpeed = 0.0
  @ObservationIgnored public var spaceDown = false
  @ObservationIgnored var hover: UUID?
  @ObservationIgnored var lift: (ids: Set<UUID>, now: Float, goal: Float) = ([], 0, 0)
  @ObservationIgnored var lastHaptic = 0.0
  @ObservationIgnored var measure: [SIMD3<Float>] = []
  @ObservationIgnored var restDistances: (item: PlacedItem, labels: [DistanceLabel])?
  @ObservationIgnored var restPlan: FloorPlan?
  // Sync
  @ObservationIgnored private var seen: Project?
  @ObservationIgnored private var seenFrame = 0
  @ObservationIgnored private var seenGrid = false
  @ObservationIgnored private var issueTask: Task<Void, Never>?
  @ObservationIgnored private var watching = false

  public init(session: ProjectSession, workspace: Workspace, services: StudioServices) {
    self.session = session; self.workspace = workspace; self.services = services
    scene = SceneModel(vault: session.vault)
    camera.yaw = 0.45; seenFrame = workspace.frameRequest
    scene.onChange = { [weak self] in self?.redraw() }
    sync()
  }
  public var plan: FloorPlan { session.project.plan }
  public var design: Design { session.project.design }
  public var units: UnitSystem { session.project.units }

  public func start() async {
    watch()
    workspace.cancelMove = { [weak self] in
      guard let self, self.carry != nil || self.adjusted != nil || self.workspace.carrying != nil else { return false }
      self.cancel(); return true
    }
    workspace.currentView = { [weak self] in
      guard let self else { return nil }
      let s = self.size, k = 3840 / max(s.width, s.height, 1)
      return await Snapshots.picture(self.session.project, vault: self.session.vault, camera: self.camera, view: self.shownView, walls: self.workspace.walls, size: CGSize(width: s.width * k, height: s.height * k))
    }
    await scene.prepare()
  }
  /// Leaves nothing half done when the studio goes away.
  public func stop() { watching = false; cancel(); held = []; workspace.cancelMove = nil; workspace.currentView = nil }

  private func watch() {
    watching = true
    withObservationTracking {
      _ = session.project
      _ = (workspace.view, workspace.walls, workspace.tool, workspace.selection, workspace.carrying, workspace.finishPreview?.finish, workspace.showDimensions, workspace.showGrid, workspace.frameRequest)
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.watching { self.sync(); self.watch() } } }
    }
  }

  /// Brings the picture in line with the project and the shared settings. Cheap when nothing changed.
  public func sync() {
    let p = session.project
    if seen != p {
      let oldPlan = seen?.plan
      seen = p; scene.apply(p)
      if oldPlan != p.plan { walker = WalkCollider(p.plan) }
      let alive = Set(p.design.items.map(\.id))
      if !workspace.selection.isSubset(of: alive) { workspace.selection.formIntersection(alive) }
      // Someone else edited the project during a carry, such as undo.
      if let c = carry, !c.isNew, !c.start.allSatisfy({ alive.contains($0.id) }) { cancel() } else if let c = carry { scene.place(c.items) }
      checkIssues(p)
    }
    if let a = workspace.carrying, carry?.asset != a { pickUp(a) }
    if workspace.carrying == nil, let c = carry, c.fromCatalog { cancel() }
    if workspace.view != shownView { change(to: workspace.view) }
    if workspace.showGrid != seenGrid { seenGrid = workspace.showGrid; scene.setGrid(seenGrid) }
    if workspace.frameRequest != seenFrame { seenFrame = workspace.frameRequest; frameSelection() }
    scene.previewFinish(workspace.selection, workspace.finishPreview)
    if workspace.tool != .measure { measure = [] }
    if case .paint = workspace.tool {} else { scene.previewSurfaces(walls: [], floor: nil, finish: nil) }
    if workspace.tool != .select, carry != nil, workspace.carrying == nil { cancel() }
    refreshHighlight(); updateCursor(); redraw()
  }
  private func checkIssues(_ p: Project) {
    issueTask?.cancel()
    let plan = p.plan, items = p.design.items, find = services.issues
    issueTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(300))
      if Task.isCancelled { return }
      let found = await Task.detached(priority: .utility) { find(plan, items) }.value
      if !Task.isCancelled, let self, self.issues != found { self.issues = found }
    }
  }
  @ObservationIgnored private var shownOutline: Float = 0
  func refreshHighlight() {
    let problems = carry.map { c in Set((c.result?.issues ?? []).filter { $0.severity == .error }.flatMap(\.items)).subtracting(c.ids) } ?? []
    scene.highlight(selected: carry?.ids ?? workspace.selection, hover: hover, problems: problems, cameraDistance: camera.distance)
  }

  // MARK: frame

  public func resize(_ s: CGSize) {
    guard s.width > 1, s.height > 1, s != size || !framed else { return }
    size = s
    if !framed, plan.bounds != nil { framed = true; camera = overview(); if workspace.view != .dollhouse { change(to: workspace.view, animated: false) } }
    redraw()
  }
  /// Called before each frame. Returns true when another frame is needed.
  public func step(_ dt: Double) -> Bool {
    var busy = stepCamera(Float(dt))
    let after = SceneModel.outlineWidth(camera.distance)
    if after != shownOutline { shownOutline = after; refreshHighlight() }
    if lift.now != lift.goal {
      let d = Float(dt) / 0.1 * 0.04
      lift.now = reduceMotion ? lift.goal : lift.goal > lift.now ? min(lift.goal, lift.now + d) : max(lift.goal, lift.now - d)
      scene.setLift(lift.ids, lift.now); busy = busy || lift.now != lift.goal
    }
    scene.look(camera, view: shownView, walls: workspace.walls, animated: !reduceMotion)
    if scene.step(Float(dt)) { busy = true }
    refreshOverlay()
    return busy
  }
}
