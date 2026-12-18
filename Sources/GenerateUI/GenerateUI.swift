import DesignCore
import NookTheme
import SwiftUI

/// Full-window generate and super design flow.
public struct GenerateView: View {
  @State private var model: GenerateModel
  public init(session: ProjectSession, workspace: Workspace, library: LibraryStore) {
    _model = State(initialValue: GenerateModel.shared(session, workspace, library))
  }
  /// Stops any work for the project being closed and lets go of it.
  @MainActor public static func forget() { GenerateModel.forget() }
  public var body: some View {
    if model.rooms.isEmpty {
      ContentUnavailableView {
        Label("Draw a room first", systemImage: "square.dashed")
      } description: {
        Text("Nook arranges furniture inside your floor plan. Draw walls that join up into a room, then come back.")
      } actions: {
        Button("Go to floor plan") { model.workspace.mode = .plan }.buttonStyle(PrimaryButton())
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas)
    } else {
      HStack(spacing: 0) {
        OptionsPanel(model: model).background(Theme.panel).sidePanel(model.workspace.showLeft, width: 312, edge: .leading)
        if model.workspace.showLeft { Divider() }
        ResultsView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas)
      }
      .onAppear { model.refresh() }
    }
  }
}
