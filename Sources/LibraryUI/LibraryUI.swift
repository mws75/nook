import DesignCore
import NookTheme
import SwiftUI

/// Right-hand panel: selected item, or room and design settings when nothing is selected.
public struct InspectorPanel: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  public init(session: ProjectSession, workspace: Workspace, library: LibraryStore) { self.session = session; self.workspace = workspace; self.library = library }
  public var body: some View {
    let chosen = session.project.design.items.filter { workspace.selection.contains($0.id) }
    ScrollView {
      if chosen.count > 1 { GroupInspector(items: chosen, session: session, workspace: workspace, library: library) }
      else if let i = chosen.first { ItemInspector(item: i, session: session, workspace: workspace, library: library).id(i.id) }
      else { RoomInspector(session: session, workspace: workspace, library: library) }
    }
    .scrollIndicators(.automatic).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Theme.panel)
    .onChange(of: workspace.selection) { workspace.finishPreview = nil }
  }
}
