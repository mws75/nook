import DesignCore
import NookTheme
import SwiftUI

/// Actions for several chosen items.
struct GroupInspector: View {
  let items: [PlacedItem], session: ProjectSession, workspace: Workspace, library: LibraryStore
  @State private var openFinish: String?
  private var ids: Set<UUID> { Set(items.map(\.id)) }
  private var allLocked: Bool { items.allSatisfy(\.locked) }
  /// Channels every chosen item has.
  private var shared: [String] {
    guard let f = items.first else { return [] }
    return Channels.ordered(f.asset).filter { c in items.allSatisfy { $0.asset.finishes[c] != nil } }
  }
  private func title(_ c: String) -> String {
    let all = Set(items.map { Channels.title(c, $0.asset) })
    return all.count == 1 ? all.first ?? Words.plain(c) : c == "body" ? "Main" : Words.plain(c)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("\(items.count) items").font(Theme.title(16)).foregroundStyle(Theme.ink)
        Hint(Dictionary(grouping: items, by: \.asset.name).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.prefix(5).map { $0.value.count > 1 ? "\($0.value.count) × \($0.key)" : $0.key }.joined(separator: " · "))
      }.padding(14)
      HStack(spacing: 2) {
        IconButton(allLocked ? "Unlock all" : "Lock all in place", icon: allLocked ? "lock.fill" : "lock.open", active: allLocked) {
          let lock = !allLocked
          session.editDesign(lock ? "Lock items" : "Unlock items") { d in for i in d.items.indices where ids.contains(d.items[i].id) { d.items[i].locked = lock } }
        }
        IconButton("Duplicate all", icon: "plus.square.on.square") { InspectorActions.duplicate(ids, session, workspace) }
        IconButton("Turn left together", icon: "rotate.left") { turn(.pi / 4) }.disabled(allLocked)
        IconButton("Turn right together", icon: "rotate.right") { turn(-.pi / 4) }.disabled(allLocked)
        IconButton("Save all to My Library", icon: "books.vertical") { save() }
        IconButton("Show in view", icon: "viewfinder") { workspace.frameRequest += 1 }
        Spacer()
        IconButton("Delete all", icon: "trash") { InspectorActions.delete(ids, session, workspace) }
      }.padding(.horizontal, 10).padding(.bottom, 10)
      if !shared.isEmpty {
        Block("Change together") {
          ForEach(shared, id: \.self) { c in
            if let f = items.first?.asset.finishes[c] {
              FinishEditor(title: title(c), finish: f, kinds: MaterialKind.allCases, palette: InspectorActions.palette(session), library: library, vault: session.vault, open: $openFinish,
                           preview: { workspace.finishPreview = $0.map { (c, $0) } }, apply: { n in
                session.editDesign("Change \(title(c).lowercased()) finish", coalesce: "group\(c)") { d in for i in d.items.indices where ids.contains(d.items[i].id) { d.items[i].asset.finishes[c] = n } }
              }, units: session.project.units)
            }
          }
        }
      } else { Block { Hint("These items have no parts in common to recolor together.") } }
    }
  }
  private func turn(_ a: Double) { session.editDesign("Rotate items", coalesce: "rotategroup") { ItemEditing.rotate(ids, by: a, in: &$0) } }
  private func save() {
    do { for i in items { try library.save(i.asset, from: session.vault) }; workspace.toast = "\(items.count) items saved to My Library" } catch { workspace.toast = "Could not save them: \(error.localizedDescription)" }
  }
}
