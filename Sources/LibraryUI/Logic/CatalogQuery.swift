import CatalogKit
import DesignCore
import Foundation

enum CatalogTab: String, CaseIterable, Sendable { case room, type, mine }
enum MineFilter: String, CaseIterable, Sendable { case saved, favourites, recents, rooms }

/// What the catalog is showing.
struct CatalogQuery: Hashable {
  var tab = CatalogTab.room
  var room = RoomKind.living
  var category = AssetCategory.seating
  var mine = MineFilter.saved
  var text = ""
  /// Largest width, height and depth allowed; nil when the filter is off.
  var fit: Vec3?

  var searching: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

  func results(builtIn: [Asset] = BuiltInCatalog.assets, library: Library) -> [Asset] {
    var found: [Asset]
    if searching {
      found = BuiltInCatalog.search(text, in: library.assets + builtIn)
    } else {
      switch tab {
      case .room: found = (library.assets + builtIn).filter { $0.rooms.isEmpty || $0.rooms.contains(room) }.enumerated().sorted { rank($0) < rank($1) }.map(\.element)
      case .type: found = (library.assets + builtIn).filter { $0.category == category }
      case .mine:
        let all = Dictionary((library.assets + builtIn).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        switch mine {
        case .saved: found = library.assets.reversed()
        case .favourites: found = (library.assets + builtIn).filter { library.favourites.contains($0.id) }
        case .recents: found = library.recents.compactMap { all[$0] }
        case .rooms: found = []
        }
      }
    }
    if let fit { found = found.filter { Self.fits($0, fit) } }
    return found
  }
  /// Items made for this room come before ones that suit any room.
  private func rank(_ e: EnumeratedSequence<[Asset]>.Element) -> (Int, Int) { (e.element.rooms.isEmpty ? 1 : 0, e.offset) }

  /// Things that stand free may be turned a quarter.
  static func fits(_ a: Asset, _ space: Vec3) -> Bool {
    let s = a.size, e = 0.001
    guard s.y <= space.y + e else { return false }
    return s.x <= space.x + e && s.z <= space.z + e || !a.backToWall && a.support != .wall && s.z <= space.x + e && s.x <= space.z + e
  }
}

@MainActor enum CatalogActions {
  static func pick(_ a: Asset, from vault: FileVault, _ session: ProjectSession, _ workspace: Workspace, _ library: LibraryStore) {
    if let id = workspace.replacing, let old = session.project.design.item(id) {
      // Not pickUp: it would leave a deeper sofa inside the wall and lamps floating.
      do { try vault.copy(a.files, to: session.vault) } catch { workspace.toast = "Could not copy that item's files: \(error.localizedDescription)"; return }
      workspace.replacing = nil
      session.editDesign("Replace item") { ItemEditing.replace(id, with: a, in: &$0) }
      workspace.selection = [id]
      workspace.toast = "Swapped \(old.asset.name) for \(a.name)"
    } else {
      workspace.replacing = nil
      workspace.pickUp(a, from: vault, into: session)
    }
    library.edit { l in l.recents = Array(([a.id] + l.recents.filter { $0 != a.id }).prefix(30)) }
  }
  static func toggleFavourite(_ id: UUID, _ library: LibraryStore) {
    library.edit { if $0.favourites.remove(id) == nil { $0.favourites.insert(id) } }
  }
}
