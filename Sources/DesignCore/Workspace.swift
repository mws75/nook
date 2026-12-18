import CoreGraphics
import Foundation
import Observation

public enum AppMode: String, Sendable, CaseIterable { case plan, design, inspire, generate }
public enum ViewMode: String, Sendable, CaseIterable { case dollhouse, top, walk }
public enum WallMode: String, Sendable, CaseIterable { case up, cutaway, down }
public enum StudioTool: Hashable, Sendable {
  case select, eyedropper, measure, delete
  /// Click a wall, floor or furniture channel to apply; Shift-click fills the room.
  case paint(Finish)
}

/// Transient UI state shared by the feature modules. Never saved.
@MainActor @Observable public final class Workspace {
  public var mode: AppMode = .design
  public var view: ViewMode = .dollhouse
  public var walls: WallMode = .cutaway
  public var tool: StudioTool = .select
  public var selection: Set<UUID> = []
  /// Room the user is working in: target for generate, "apply palette to room" and catalog hints.
  public var room: UUID?
  /// Set by the catalog, consumed by the studio: the asset is stuck to the pointer until placed. Its files are already in the project vault.
  public var carrying: Asset?
  /// Set by the inspector's Replace button: the catalog's next pick swaps this item in place.
  public var replacing: UUID?
  /// Finish shown live on the selection while hovering a swatch. (channel, finish); nil reverts.
  public var finishPreview: (channel: String, finish: Finish)?
  public var showDimensions = true
  public var showGrid = false
  public var snapping = true
  /// Short message for the user, shown by the shell for a few seconds.
  public var toast: String?
  /// Increment to ask the studio to frame the selection, or the whole plan.
  public var frameRequest = 0

  /// Whether the side panels are showing. Hidden, the drawing gets the whole window. Remembered between launches.
  public var showLeft = !UserDefaults.standard.bool(forKey: "nook.hideLeft") { didSet { UserDefaults.standard.set(!showLeft, forKey: "nook.hideLeft") } }
  public var showRight = !UserDefaults.standard.bool(forKey: "nook.hideRight") { didSet { UserDefaults.standard.set(!showRight, forKey: "nook.hideRight") } }
  /// Increment to open the window that makes things from photos.
  public var makerRequest = 0

  /// Wired by the app to RenderKit so UI modules need not import it. (asset, vault, pixel size)
  @ObservationIgnored public var thumbnail: (@MainActor (Asset, FileVault, Int) async -> CGImage?)?
  /// One asset from any side on white, or on nothing: yaw 0 looks at its front, 90 at its right side; pitch looks down. Degrees.
  @ObservationIgnored public var portrait: (@MainActor (Asset, FileVault, _ yaw: Double, _ pitch: Double, _ pixels: Int, _ clear: Bool) async -> CGImage?)?
  /// Renders a design of the open project. (project, vault, focus room, pixel size)
  @ObservationIgnored public var preview: (@MainActor (Project, FileVault, UUID?, CGSize) async -> CGImage?)?
  /// Wired by the studio while it is open. Puts back whatever is being moved; true when there was something.
  @ObservationIgnored public var cancelMove: (@MainActor () -> Bool)?
  /// Wired by the studio while it is open. A large picture of exactly what it shows.
  @ObservationIgnored public var currentView: (@MainActor () async -> CGImage?)?
  public init() {}

  /// Copies the asset's files into the project, then sticks it to the pointer.
  public func pickUp(_ asset: Asset, from source: FileVault, into session: ProjectSession) {
    do {
      try source.copy(asset.files, to: session.vault)
      if let id = replacing {
        replacing = nil
        session.editDesign("Replace item") { d in
          guard let i = d.items.firstIndex(where: { $0.id == id }) else { return }
          d.items[i].asset = asset
        }
      } else { tool = .select; selection = []; carrying = asset; mode = .design }
    } catch { toast = "Could not copy that item's files: \(error.localizedDescription)" }
  }
}
