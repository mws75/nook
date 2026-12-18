import CatalogKit
import DesignCore
import NookTheme
import SwiftUI

/// Choose pieces from the catalog or My Library.
struct PiecePicker: View {
  let model: GenerateModel
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var mine = false
  @State private var everything = false

  private var found: [Asset] {
    let all = mine ? model.library.library.assets : BuiltInCatalog.assets, kind = model.roomNow?.kind
    let words = text.trimmingCharacters(in: .whitespaces)
    if !words.isEmpty { return BuiltInCatalog.search(words, in: all) }
    return mine || everything || kind == nil ? all : all.filter { $0.rooms.isEmpty || $0.rooms.contains(kind ?? .other) }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Text("Choose pieces").font(Theme.title(17)).foregroundStyle(Theme.ink)
        Picker("Source", selection: $mine) { Text("Catalog").tag(false); Text("My Library").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
        TextField("Search, such as oak desk", text: $text).textFieldStyle(.roundedBorder)
        if !mine { Toggle("All rooms", isOn: $everything).toggleStyle(.checkbox).help("Also show pieces made for other rooms") }
      }
      .padding(16)
      Divider()
      if found.isEmpty {
        ContentUnavailableView(mine && text.isEmpty ? "Nothing saved yet" : "No matches", systemImage: mine && text.isEmpty ? "tray" : "magnifyingglass",
                               description: Text(mine && text.isEmpty ? "Save a piece to My Library from the design screen and it will appear here." : "Try a simpler word, such as sofa or lamp.")).frame(maxHeight: .infinity)
      } else {
        ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) { ForEach(found) { cell($0) } }.padding(16) }
      }
      Divider()
      HStack {
        let n = model.picks.reduce(0) { $0 + $1.count }
        Text(n == 1 ? "1 piece chosen" : "\(n) pieces chosen").font(.system(size: 12)).foregroundStyle(Theme.muted)
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
      }
      .padding(14)
    }
    .frame(width: 760, height: 560).background(Theme.panel)
  }
  private func cell(_ a: Asset) -> some View {
    let n = model.count(a), units = model.project.units, vault = mine ? model.library.vault : model.session.vault
    return VStack(alignment: .leading, spacing: 4) {
      Button { model.add(a, from: vault) } label: { AssetPicture(asset: a, vault: vault, workspace: model.workspace).frame(height: 92).frame(maxWidth: .infinity).contentShape(.rect) }.buttonStyle(.plain).help("Add \(a.name)").accessibilityLabel("Add \(a.name)")
      Text(a.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
      HStack(spacing: 2) {
        Text("\(Length.format(a.size.x, units)) × \(Length.format(a.size.z, units))").font(.system(size: 10.5)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 2)
        if n > 0 { StepperDots(count: n, name: a.name, less: { model.remove(a) }, more: { model.add(a, from: vault) }) }
      }
      .frame(height: 18)
    }
    .padding(9).background(Theme.card, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(n > 0 ? Theme.accent : Theme.line, lineWidth: n > 0 ? 2 : 1))
  }
}
private struct AssetPicture: View {
  let asset: Asset, vault: FileVault, workspace: Workspace
  @State private var image: CGImage?
  var body: some View {
    ZStack {
      if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit) }
      else { RoundedRectangle(cornerRadius: 8).fill(Color(asset.finishes["body"]?.color ?? RGB("#C9C4BA")).opacity(0.5)).padding(12) }
    }
    .task(id: asset) { image = await workspace.thumbnail?(asset, vault, 240) }
  }
}
