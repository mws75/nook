import DesignCore
import InspirationKit
import NookTheme
import SwiftUI

struct PalettePanel: View {
  let model: BoardModel, library: LibraryStore
  @State private var name = ""
  @FocusState private var naming: Bool
  private var palette: Palette? { model.board.palette }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if let p = palette, !p.swatches.isEmpty {
            titleRow
            PaletteSketch(palette: p).frame(height: 128)
            if model.coloursAreOld { refresh }
            roles(p)
            if PaletteExtractor.isNeutral(p) { suggestions(p) }
          } else { start }
          if !model.board.images.isEmpty || model.board.style != nil { StyleCard(model: model) }
        }
        .padding(16)
      }
      if let p = palette, !p.swatches.isEmpty { Divider(); applyBar }
    }
    .background(Theme.panel)
    .onAppear { name = palette?.name ?? "" }.onChange(of: palette?.name) { if !naming { name = palette?.name ?? "" } }
  }

  private var titleRow: some View {
    HStack(spacing: 6) {
      TextField("Palette name", text: $name).textFieldStyle(.plain).font(Theme.title(16)).foregroundStyle(Theme.ink).focused($naming)
        .onSubmit { naming = false }.onChange(of: naming) { if !naming { rename() } }.help("Click to rename")
      Menu {
        Button("Save to My Library") { save() }
        if !model.board.images.isEmpty { Button("Find Colors Again") { model.readColours() } }
        Divider()
        PaletteChoices(library: library, pick: use)
        Divider()
        Button("Clear Palette", role: .destructive) { model.session.edit("Clear palette") { $0.moodboard.palette = nil } }
      } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15)) }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Save, load or clear the palette").accessibilityLabel("Palette options")
    }
  }
  private var refresh: some View {
    HStack(spacing: 8) {
      Text("Your pictures have changed.").font(.ui(12)).foregroundStyle(Theme.muted)
      Spacer(minLength: 0)
      Button("Update colors") { model.readColours() }.buttonStyle(SoftButton())
    }
  }

  private func roles(_ p: Palette) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(ColorRole.allCases, id: \.self) { r in RoleRow(model: model, role: r, swatch: p.swatches.first { $0.role == r }) }
      // A palette from elsewhere may give two colours one role; the spare stays visible here.
      let used = Set(ColorRole.allCases.compactMap { r in p.swatches.first { $0.role == r }?.id })
      OtherColours(model: model, swatches: p.swatches.filter { !used.contains($0.id) })
      Text("Drag a color to another row to swap them. Click one to change it.").font(.ui(11)).foregroundStyle(Theme.muted).padding(.top, 4)
    }
  }
  private func suggestions(_ p: Palette) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("This board is neutral").font(.ui(13, .semibold)).foregroundStyle(Theme.ink)
      Text("That works well as it is. For a little color, try one of these as an accent:").font(.ui(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        ForEach(PaletteExtractor.suggestedAccents(for: p), id: \.self) { c in
          Button { model.editPalette("Add accent") { $0.add(c, role: .accent) } } label: { Chip(color: c, size: 34) }
            .buttonStyle(.plain).help("Use \(c.hex) as the accent").accessibilityLabel("Use \(c.hex) as the accent")
        }
      }
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: Theme.radius))
  }

  private var start: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Colors").font(Theme.title(16)).foregroundStyle(Theme.ink)
      Text(model.board.images.isEmpty ? "Colors from your pictures appear here. You can also start from a ready-made palette." : "No colors yet.").font(.ui(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
      if !model.board.images.isEmpty { Button { model.readColours() } label: { Label("Find colors in my pictures", systemImage: "eyedropper") }.buttonStyle(PrimaryButton()) }
      ForEach(ReadyMade.palettes) { p in
        Button { use(p) } label: {
          VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) { ForEach(p.swatches) { Rectangle().fill(Color($0.color)) } }.frame(height: 30).clipShape(.rect(cornerRadius: 7))
            Text(p.name).font(.ui(12, .medium)).foregroundStyle(Theme.ink)
          }
          .padding(8).background(Theme.card, in: .rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Use the \(p.name) palette")
      }
      if !library.library.palettes.isEmpty { Menu("From My Library") { PaletteChoices(library: library, readyMade: false, pick: use) }.menuStyle(.button).fixedSize() }
      Button { model.editPalette("Add color") { $0.add(RGB("#F1EDE6"), role: .walls) } } label: { Label("Build my own", systemImage: "plus") }.buttonStyle(SoftButton())
    }
  }

  private var applyBar: some View {
    let rooms = model.session.project.plan.rooms
    return VStack(spacing: 8) {
      HStack(spacing: 8) {
        Button { model.apply(to: nil) } label: { Text("Apply to whole home").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButton())
        Menu("One room") { ForEach(rooms) { r in Button(r.name) { model.apply(to: r) } } }.menuStyle(.button).fixedSize().disabled(rooms.isEmpty).help("Apply to one room only")
      }
      Text(rooms.isEmpty ? "Draw your floor plan first, then bring these colors home." : "Colors walls, floors and furniture. Locked items stay as they are.").font(.ui(11)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
    }
    .disabled(rooms.isEmpty && model.session.project.design.items.isEmpty).padding(14)
  }

  private func rename() {
    let n = name.trimmingCharacters(in: .whitespaces)
    if n.isEmpty { name = palette?.name ?? "" } else if n != palette?.name { model.editPalette("Rename palette") { $0.name = n } }
  }
  private func use(_ p: Palette) { model.session.edit("Use palette") { $0.moodboard.palette = p.copy() } }
  private func save() {
    guard let p = palette else { return }
    let same = library.library.palettes.contains { $0.name == p.name && $0.swatches.map(\.color) == p.swatches.map(\.color) && $0.swatches.map(\.role) == p.swatches.map(\.role) }
    if same { model.workspace.toast = "“\(p.name)” is already in your library."; return }
    library.edit { $0.palettes.append(p.copy()) }
    model.workspace.toast = library.saveError ?? "“\(p.name)” saved to your library."
  }
}

/// Menu entries for saved and ready-made palettes.
struct PaletteChoices: View {
  let library: LibraryStore
  var readyMade = true
  let pick: (Palette) -> Void
  var body: some View {
    ForEach(library.library.palettes) { p in Button(p.name) { pick(p) } }
    if readyMade {
      if !library.library.palettes.isEmpty { Divider() }
      ForEach(ReadyMade.palettes) { p in Button(p.name) { pick(p) } }
    }
  }
}

enum ReadyMade {
  static let palettes: [Palette] = [
    make("Sage and oak", RGB("#F3EFE6"), RGB("#C49A6C"), RGB("#8A9A86"), RGB("#C46A4A"), RGB("#D9A441")),
    make("Sea glass", RGB("#F4F6F4"), RGB("#CDB18C"), RGB("#6F93A8"), RGB("#E08E6D"), RGB("#2F5D73")),
    make("Warm clay", RGB("#F0E4D7"), RGB("#9A6A45"), RGB("#B9826A"), RGB("#7A3E2E"), RGB("#5F6F52")),
    make("Ink and linen", RGB("#ECEAE5"), RGB("#8B6B4E"), RGB("#4A5560"), RGB("#C99A3F"), RGB("#A34E42"))]
  private static func make(_ name: String, _ c: RGB...) -> Palette {
    Palette(name: name, swatches: zip(c, [ColorRole.walls, .floor, .largeFurniture, .accent, .secondAccent]).map { Swatch(color: $0, role: $1) })
  }
}
