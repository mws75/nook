import DesignCore
import NookTheme
import SwiftUI

/// Pictures in columns, each in its own proportions, always filling the shortest column next.
struct BoardGrid: View {
  let model: BoardModel
  private enum Tile: Identifiable { case picture(BoardImage), link(String)
    var id: String { switch self { case .picture(let i): i.id.uuidString; case .link(let l): l } } }

  var body: some View {
    let board = model.board
    if board.images.isEmpty && board.links.isEmpty { EmptyBoard(model: model) } else {
      GeometryReader { g in
        let gap = 14.0, room = max(200, g.size.width - 40), n = max(2, Int(room / 235)), w = (room - gap * Double(n - 1)) / Double(n)
        ScrollView {
          HStack(alignment: .top, spacing: gap) {
            ForEach(Array(columns(board, n, w).enumerated()), id: \.offset) { _, tiles in
              LazyVStack(spacing: gap) {
                ForEach(tiles) { t in
                  switch t {
                  case .picture(let i): PictureCard(model: model, image: i, height: height(i, w))
                  case .link(let l): LinkCard(model: model, link: l)
                  }
                }
              }
              .frame(width: w)
            }
          }
          .padding(.horizontal, 20).padding(.bottom, 24).padding(.top, 4)
        }
      }
    }
  }
  private func height(_ i: BoardImage, _ w: Double) -> Double { w * min(2.2, max(0.4, i.pixelSize.y / max(1, i.pixelSize.x))) }
  private func columns(_ b: Moodboard, _ n: Int, _ w: Double) -> [[Tile]] {
    var out = [[Tile]](repeating: [], count: n), tall = [Double](repeating: 0, count: n)
    for t in b.links.map(Tile.link) + b.images.map(Tile.picture) {
      let i = tall.indices.min { tall[$0] < tall[$1] } ?? 0
      out[i].append(t)
      if case .picture(let p) = t { tall[i] += height(p, w) + (p.note.isEmpty ? 14 : 48) } else { tall[i] += 164 }
    }
    return out
  }
}

struct PictureCard: View {
  let model: BoardModel, image: BoardImage, height: Double
  /// Set for room photos: lets the photo move between rooms.
  var photo: RoomPhoto?
  @State private var hover = false
  @State private var editing = false
  var body: some View {
    VStack(spacing: 0) {
      Button { model.large = image.id } label: {
        Color.clear.frame(maxWidth: .infinity).frame(height: height)
          .overlay { Picture(file: image.file, vault: model.session.vault, pixels: 700) }.clipped().contentShape(.rect)
      }
      .buttonStyle(.plain).accessibilityLabel(image.note.isEmpty ? "Picture" : image.note).accessibilityHint("Shows it large")
      if !image.note.isEmpty { Text(image.note).font(.ui(12)).foregroundStyle(Theme.ink).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8) }
    }
    .background(Theme.panel).clipShape(.rect(cornerRadius: Theme.radius)).overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
    .overlay(alignment: .topTrailing) {
      HStack(spacing: 4) {
        if let s = image.source { IconButton("Open the page it came from", icon: "link", overImage: true) { BoardModel.open(s) } }
        IconButton("Note and link", icon: "square.and.pencil", overImage: true) { editing = true }
        IconButton("Remove", icon: "trash", overImage: true) { model.remove(image) }
      }
      .padding(8).opacity(hover || editing ? 1 : 0)
    }
    .popover(isPresented: $editing, arrowEdge: .bottom) { DetailsEditor(model: model, image: image) }
    .shadow(color: .black.opacity(hover ? 0.18 : 0.06), radius: hover ? 9 : 3, y: 2).animation(.easeOut(duration: 0.12), value: hover)
    .onHover { hover = $0 }
    .contextMenu {
      Button("View Large") { model.large = image.id }
      Button("Note and Link…") { editing = true }
      if let s = image.source { Button("Open Source Page") { BoardModel.open(s) } }
      if let photo { RoomMenu(model: model, photo: photo) }
      Divider()
      Button("Remove", role: .destructive) { model.remove(image) }
    }
  }
}

struct DetailsEditor: View {
  let model: BoardModel, image: BoardImage
  @State private var note = ""
  @State private var link = ""
  @State private var badLink = false
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Note").font(.ui(12, .semibold)).foregroundStyle(Theme.muted)
      TextField("What do you like about it?", text: $note, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder).onChange(of: note) { model.setNote(image.id, note) }
      Text("Source link").font(.ui(12, .semibold)).foregroundStyle(Theme.muted)
      TextField("https://", text: $link).textFieldStyle(.roundedBorder).onSubmit { badLink = !model.setSource(image.id, link) }
        .onChange(of: link) { if model.setSource(image.id, link) { badLink = false } }
      if badLink { Text("That does not look like a web address.").font(.ui(11)).foregroundStyle(Theme.bad) }
    }
    .font(.ui(13)).padding(16).frame(width: 280)
    .onAppear { note = image.note; link = image.source ?? "" }
  }
}

/// A saved page with no picture yet.
struct LinkCard: View {
  let model: BoardModel, link: String
  private var host: String { URL(string: link)?.host()?.replacingOccurrences(of: "www.", with: "") ?? link }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "link").foregroundStyle(Theme.accent)
        Text(host).font(.ui(13, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        Spacer(minLength: 0)
        IconButton("Remove link", icon: "xmark") { model.session.edit("Remove link") { $0.moodboard.links.removeAll { $0 == link } } }
      }
      Text("Only the link is saved. Add the picture to use its colors.").font(.ui(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        Button("Open") { BoardModel.open(link) }.buttonStyle(SoftButton())
        Button("Add picture") { model.chooseFiles(replacing: link) }.buttonStyle(SoftButton())
      }
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.panel, in: .rect(cornerRadius: Theme.radius))
    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line, style: .init(lineWidth: 1, dash: [5, 4]))).help(link)
  }
}

struct EmptyBoard: View {
  let model: BoardModel
  private let tiles: [(RGB, Double, Double)] = [(RGB("#D9CFC1"), 92, 120), (RGB("#8A9A86"), 92, 84), (RGB("#B5563B"), 92, 104)]
  var body: some View {
    VStack(spacing: 16) {
      HStack(alignment: .bottom, spacing: 10) {
        ForEach(tiles, id: \.0) { t in RoundedRectangle(cornerRadius: 10).fill(Color(t.0)).frame(width: t.1, height: t.2) }
      }
      .accessibilityHidden(true)
      Text("Start with pictures you love").font(Theme.title(22)).foregroundStyle(Theme.ink)
      Text("Drag pictures here from Finder, Safari or Pinterest. Nook picks out the colors and style, and you can use them in your home.")
        .font(.ui(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 400)
      HStack(spacing: 10) {
        Button { model.chooseFiles() } label: { Label("Choose pictures", systemImage: "photo.on.rectangle") }.buttonStyle(PrimaryButton())
        Button { model.paste() } label: { Label("Paste a picture", systemImage: "doc.on.clipboard") }.buttonStyle(SoftButton())
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
  }
}
