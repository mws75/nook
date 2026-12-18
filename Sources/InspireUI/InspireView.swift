import DesignCore
import InspirationKit
import NookTheme
import SwiftUI

/// Full-window moodboard, palette, style and room photos.
public struct InspireView: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  @State private var model: BoardModel
  @State private var targeted = false
  @State private var help = false

  public init(session: ProjectSession, workspace: Workspace, library: LibraryStore) {
    self.session = session; self.workspace = workspace; self.library = library
    _model = State(initialValue: BoardModel(session: session, workspace: workspace))
  }

  public var body: some View {
    HStack(spacing: 0) {
      DropArea(targeted: $targeted, receive: { model.add($0) }) {
        VStack(spacing: 0) {
          header
          if model.tab == .board { BoardGrid(model: model) } else { RoomPhotos(model: model) }
        }
        .background(Theme.canvas)
      }
      .overlay { if targeted { dropHint } }
      if workspace.showRight { Divider() }
      PalettePanel(model: model, library: library).sidePanel(workspace.showRight, width: 320, edge: .trailing)
    }
    .background(Theme.canvas)
    .overlay { if model.large != nil { PhotoViewer(model: model) } }
    .onAppear { model.start() }.onDisappear { model.stop() }
  }

  private var header: some View {
    HStack(spacing: 8) {
      ForEach(BoardTab.allCases, id: \.self) { t in
        Button { model.tab = t } label: { Text(t.title) }.buttonStyle(SoftButton(active: model.tab == t)).accessibilityAddTraits(model.tab == t ? .isSelected : [])
      }
      if model.adding > 0 { ProgressView().controlSize(.small).padding(.leading, 4); Text("Adding pictures").font(.ui(12)).foregroundStyle(Theme.muted) }
      Spacer(minLength: 8)
      if model.tab == .board {
        Button { help = true } label: { Label("Using Pinterest", systemImage: "questionmark.circle") }.buttonStyle(SoftButton())
          .popover(isPresented: $help, arrowEdge: .bottom) { PinterestHelp() }
      }
      Button { model.paste() } label: { Label("Paste", systemImage: "doc.on.clipboard") }.buttonStyle(SoftButton()).help("Paste a copied picture or link (⌘V)")
      Button { model.chooseFiles() } label: { Label(model.tab == .board ? "Add pictures" : "Add photos", systemImage: "plus") }.buttonStyle(PrimaryButton())
    }
    .lineLimit(1).padding(.horizontal, 20).padding(.vertical, 12)
  }

  private var dropHint: some View {
    RoundedRectangle(cornerRadius: 18).fill(Theme.accent.opacity(0.12))
      .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.accent, style: .init(lineWidth: 3, dash: [10, 7])))
      .overlay { Label(model.tab == .board ? "Drop to add to your moodboard" : "Drop to add to your room photos", systemImage: "arrow.down.circle.fill").font(Theme.title(18)).foregroundStyle(Theme.ink).padding(18).panel() }
      .padding(12).allowsHitTesting(false)
  }
}

struct PinterestHelp: View {
  private let steps = [("cursorarrow.motionlines", "Drag it in", "Open a Pin in your browser, then drag its picture onto this board."),
                       ("doc.on.clipboard", "Or copy and paste", "Right-click the picture, choose Copy Image, then press ⌘V here."),
                       ("arrow.down.to.line", "Or save it first", "Save several pictures to a folder, then add them all at once.")]
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Using Pinterest pictures").font(Theme.title(15))
      ForEach(steps, id: \.1) { s in
        HStack(alignment: .top, spacing: 10) {
          Image(systemName: s.0).foregroundStyle(Theme.accent).frame(width: 22)
          VStack(alignment: .leading, spacing: 2) { Text(s.1).font(.ui(13, .semibold)); Text(s.2).font(.ui(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
      }
      Text("Nook cannot open a whole board from its link. Pictures you add stay on this Mac.").font(.ui(11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(Theme.ink).padding(18).frame(width: 320)
  }
}
