import DesignCore
import InspirationKit
import NookTheme
import SwiftUI

struct Chip: View {
  let color: RGB
  var size: CGFloat = 40
  var body: some View {
    RoundedRectangle(cornerRadius: size * 0.26).fill(Color(color)).frame(width: size, height: size)
      .overlay(RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(Theme.ink.opacity(0.18)))
  }
}

/// A colour that can be dragged to another role, or clicked to edit.
struct SwatchButton: View {
  let model: BoardModel, swatch: Swatch
  var size: CGFloat = 40
  @State private var editing = false
  var body: some View {
    Chip(color: swatch.color, size: size).contentShape(.rect)
      .onTapGesture { editing = true }
      .draggable(swatch.id.uuidString) { Chip(color: swatch.color, size: 44) }
      .help("\(swatch.color.hex). Click to change, drag to move.")
      .accessibilityElement().accessibilityLabel("Color \(swatch.color.hex), \(swatch.role?.title ?? "no role")").accessibilityAddTraits(.isButton).accessibilityAction { editing = true }
      .popover(isPresented: $editing, arrowEdge: .leading) { SwatchEditor(model: model, swatch: swatch) { editing = false } }
      .contextMenu {
        Button("Change Color…") { editing = true }
        Menu("Use For") {
          ForEach(ColorRole.allCases, id: \.self) { r in Button(r.title) { model.editPalette("Move color") { $0.assign(swatch.id, to: r) } }.disabled(swatch.role == r) }
          Button("Nothing Yet") { model.editPalette("Move color") { $0.assign(swatch.id, to: nil) } }.disabled(swatch.role == nil)
        }
        Button("Remove", role: .destructive) { model.editPalette("Remove color") { $0.remove(swatch.id) } }
      }
  }
}

struct SwatchEditor: View {
  let model: BoardModel, swatch: Swatch, close: () -> Void
  @State private var hex = ""
  @State private var bad = false
  /// The stored colour, so the editor follows undo.
  private var current: Swatch { model.board.palette?.swatches.first { $0.id == swatch.id } ?? swatch }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        ColorPicker("Color", selection: Binding(get: { Color(current.color) }, set: { set(RGB($0)) }), supportsOpacity: false).labelsHidden().help("Pick a color")
        TextField("#RRGGBB", text: $hex).textFieldStyle(.roundedBorder).frame(width: 92).monospaced()
          .onSubmit { if let c = RGB(hex: hex.trimmingCharacters(in: .whitespaces)) { set(c); bad = false } else { bad = true } }
        IconButton("Remove color", icon: "trash") { close(); model.editPalette("Remove color") { $0.remove(swatch.id) } }
      }
      if bad { Text("Type a color like #8A9A86.").font(.ui(11)).foregroundStyle(Theme.bad) }
      Picker("Use for", selection: Binding(get: { current.role }, set: { r in model.editPalette("Move color") { $0.assign(swatch.id, to: r) } })) {
        Text("Nothing yet").tag(ColorRole?.none)
        ForEach(ColorRole.allCases, id: \.self) { Text($0.title).tag(ColorRole?.some($0)) }
      }
    }
    .font(.ui(13)).padding(14).frame(width: 240)
    .onAppear { hex = current.color.hex }.onChange(of: current.color) { hex = current.color.hex; bad = false }
  }
  private func set(_ c: RGB) { model.editPalette("Change color", coalesce: "swatch\(swatch.id)") { $0.setColor(swatch.id, c) } }
}

struct RoleRow: View {
  let model: BoardModel, role: ColorRole, swatch: Swatch?
  @State private var over = false
  var body: some View {
    HStack(spacing: 12) {
      if let s = swatch { SwatchButton(model: model, swatch: s) } else {
        Menu { ForEach(PaletteExtractor.suggestedAccents(for: model.board.palette ?? Palette(name: "", swatches: [])), id: \.self) { c in Button(c.hex) { add(c) } } } label: {
          Image(systemName: "plus").frame(width: 40, height: 40)
        } primaryAction: { add(fallback) }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 40, height: 40)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line, style: .init(lineWidth: 1.5, dash: [4, 3])).allowsHitTesting(false))
        .help("Add a color for \(role.title.lowercased())").accessibilityLabel("Add a color for \(role.title.lowercased())")
      }
      VStack(alignment: .leading, spacing: 1) {
        Text(role.title).font(.ui(13, .semibold)).foregroundStyle(Theme.ink)
        Text(role.hint).font(.ui(11)).foregroundStyle(Theme.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(6).background(over ? Theme.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(over ? Theme.accent : .clear, lineWidth: 1.5))
    .contentShape(.rect)
    .dropDestination(for: String.self) { ids, _ in move(ids, to: role, model) } isTargeted: { over = $0 }
  }
  private var fallback: RGB {
    switch role {
    case .walls: RGB("#F1EDE6")
    case .floor: RGB("#B98F63")
    case .largeFurniture: RGB("#A9A396")
    case .accent, .secondAccent: PaletteExtractor.suggestedAccents(for: model.board.palette ?? Palette(name: "", swatches: [])).first ?? RGB("#B5563B")
    }
  }
  private func add(_ c: RGB) { model.editPalette("Add color") { $0.add(c, role: role) } }
}

@MainActor private func move(_ ids: [String], to role: ColorRole?, _ model: BoardModel) -> Bool {
  guard let id = ids.first.flatMap(UUID.init(uuidString:)), model.board.palette?.swatches.contains(where: { $0.id == id }) == true else { return false }
  model.editPalette("Move color") { $0.assign(id, to: role) }
  return true
}

/// Colours with no job yet.
struct OtherColours: View {
  let model: BoardModel, swatches: [Swatch]
  @State private var over = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Other colors").font(.ui(12, .semibold)).foregroundStyle(Theme.muted)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 8)], alignment: .leading, spacing: 8) {
        ForEach(swatches) { SwatchButton(model: model, swatch: $0, size: 34) }
        Button { model.editPalette("Add color") { $0.add(RGB("#9AA7A0")) } } label: {
          Image(systemName: "plus").foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(Theme.card, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.line)).contentShape(.rect)
        }
        .buttonStyle(.plain).help("Add another color").accessibilityLabel("Add another color")
      }
    }
    .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(over ? Theme.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 12)).contentShape(.rect)
    .dropDestination(for: String.self) { ids, _ in move(ids, to: nil, model) } isTargeted: { over = $0 }
  }
}

/// A small drawn room in the palette's colours, so the roles make sense before applying them.
struct PaletteSketch: View {
  let palette: Palette
  var body: some View {
    Canvas { g, size in
      guard let p = PalettePreview(palette) else { return }
      let w = size.width, h = size.height
      func fill(_ c: RGB, _ x: Double, _ y: Double, _ ww: Double, _ hh: Double, _ r: Double = 0) {
        g.fill(Path(roundedRect: CGRect(x: x * w, y: y * h, width: ww * w, height: hh * h), cornerRadius: r), with: .color(Color(c)))
      }
      func shade(_ x: Double, _ y: Double, _ ww: Double, _ hh: Double, _ o: Double, _ r: Double = 0) {
        g.fill(Path(roundedRect: CGRect(x: x * w, y: y * h, width: ww * w, height: hh * h), cornerRadius: r), with: .color(.black.opacity(o)))
      }
      fill(p.walls, 0, 0, 1, 0.7); fill(p.floor, 0, 0.7, 1, 0.3); shade(0, 0.69, 1, 0.015, 0.12)
      g.fill(Path(ellipseIn: CGRect(x: 0.16 * w, y: 0.76 * h, width: 0.6 * w, height: 0.2 * h)), with: .color(Color(p.rug)))
      // Pictures, sofa and cushions.
      fill(p.accent, 0.3, 0.1, 0.11, 0.24, 2); fill(p.second, 0.43, 0.14, 0.09, 0.2, 2)
      fill(p.large, 0.22, 0.44, 0.42, 0.26, 8); fill(p.large, 0.19, 0.53, 0.48, 0.28, 8); shade(0.24, 0.655, 0.38, 0.012, 0.16); shade(0.428, 0.56, 0.004, 0.1, 0.16)
      fill(p.accent, 0.25, 0.5, 0.075, 0.15, 4); fill(p.second, 0.54, 0.5, 0.075, 0.15, 4)
      fill(p.wood, 0.22, 0.81, 0.015, 0.05); fill(p.wood, 0.625, 0.81, 0.015, 0.05)
      // Side table with a vase, and an armchair.
      fill(p.wood, 0.705, 0.6, 0.1, 0.03, 2); fill(p.wood, 0.715, 0.63, 0.01, 0.2); fill(p.wood, 0.785, 0.63, 0.01, 0.2); fill(p.accent, 0.737, 0.47, 0.035, 0.13, 4)
      fill(p.second, 0.85, 0.47, 0.11, 0.26, 7); fill(p.second, 0.835, 0.6, 0.14, 0.2, 6); shade(0.855, 0.63, 0.1, 0.012, 0.14)
      fill(p.wood, 0.85, 0.8, 0.012, 0.07); fill(p.wood, 0.95, 0.8, 0.012, 0.07)
      // Bookcase.
      fill(p.wood, 0.03, 0.2, 0.12, 0.62, 2); for (i, c) in [p.second, p.large, p.accent].enumerated() { shade(0.04, 0.24 + Double(i) * 0.19, 0.1, 0.15, 0.22); fill(c, 0.05, 0.3 + Double(i) * 0.19, 0.05, 0.09, 1) }
    }
    .clipShape(.rect(cornerRadius: Theme.radius)).overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
    .accessibilityElement().accessibilityLabel("Small room drawn in these colors")
  }
}

struct StyleCard: View {
  let model: BoardModel
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Style").font(Theme.title(15)).foregroundStyle(Theme.ink)
        Spacer()
        Picker("Style", selection: Binding(get: { model.board.style }, set: { s in model.session.edit("Change style") { $0.moodboard.style = s } })) {
          Text("Not sure").tag(DesignStyle?.none)
          ForEach(DesignStyle.allCases, id: \.self) { Text($0.title).tag(DesignStyle?.some($0)) }
        }
        .labelsHidden().fixedSize()
      }
      if model.looking {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking at your pictures").font(.ui(12)).foregroundStyle(Theme.muted) }
      } else if let g = model.guess {
        if let s = model.board.style, s != g.style {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Your pictures look more \(g.style.title).").font(.ui(12)).foregroundStyle(Theme.muted)
            Button("Use it") { model.session.edit("Change style") { $0.moodboard.style = g.style } }.buttonStyle(.plain).font(.ui(12, .semibold)).foregroundStyle(Theme.accent)
          }
        }
        Text(g.reason).font(.ui(12)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        Text(g.confidence > 0.65 ? "A good match. Change it if it feels wrong." : "A best guess. Change it if it feels wrong.").font(.ui(11)).foregroundStyle(Theme.muted)
      } else { Text("Used when you generate a room.").font(.ui(12)).foregroundStyle(Theme.muted) }
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: Theme.radius))
  }
}
