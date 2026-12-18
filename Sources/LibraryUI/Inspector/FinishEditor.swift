import DesignCore
import NookTheme
import SwiftUI

/// One surface: its colour and material, opening to swatches.
struct FinishEditor: View {
  let title: String, finish: Finish, kinds: [MaterialKind]
  let palette: Palette?, library: LibraryStore
  /// Vault holding `finish.image`; used to save it and to copy saved pictures in.
  let vault: FileVault
  @Binding var open: String?
  var preview: (Finish?) -> Void = { _ in }
  let apply: (Finish) -> Void
  @State private var error: String?

  private var isOpen: Bool { open == title }
  private var saved: [Finish] { library.library.finishes }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Button { withAnimation(.snappy(duration: 0.18)) { open = isOpen ? nil : title }; preview(nil) } label: {
        HStack(spacing: 9) {
          RoundedRectangle(cornerRadius: 6).fill(Color(finish.color)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.18))).frame(width: 26, height: 26)
          VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.ui(12.5, .medium)).foregroundStyle(Theme.ink)
            Text(FinishEditor.describe(finish)).font(.ui(11)).foregroundStyle(Theme.muted)
          }
          Spacer()
          Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(isOpen ? 90 : 0))
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain).accessibilityLabel("\(title), \(FinishEditor.describe(finish))").accessibilityHint(isOpen ? "Closes the choices" : "Shows colors and materials")
      if isOpen { choices }
    }
    .onDisappear { if isOpen { preview(nil) } }
  }

  static func describe(_ f: Finish) -> String {
    if f.image != nil { return "Photo on \(f.kind.title.lowercased())" }
    // The material's own names when one is close, otherwise the closest everyday colour name.
    func nearest(_ kinds: [MaterialKind]) -> (name: String, gap: Double)? {
      kinds.flatMap(FinishPresets.all).map { ($0.name, PhotoItem.hueGap($0.finish.color, f.color)) }.min { $0.1 < $1.1 }
    }
    let name = nearest([f.kind]).flatMap { $0.gap < 0.06 ? $0.name : nil } ?? nearest([.paint, .fabric, .plastic])?.name ?? f.color.hex
    return "\(name) \(f.kind.title.lowercased())"
  }

  private var choices: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Menu {
          ForEach(kinds, id: \.self) { k in Button { var f = finish; f.kind = k; set(f) } label: { if k == finish.kind { Label(k.title, systemImage: "checkmark") } else { Text(k.title) } } }
        } label: { Text(finish.kind.title).font(.ui(12, .medium)) }
          .menuStyle(.button).controlSize(.small).fixedSize().help("What it is made of")
        Spacer()
        ColorPicker("Any color", selection: Binding(get: { Color(finish.color) }, set: { var f = finish; f.color = RGB($0); f.image = nil; f.imageWidth = nil; apply(f) }), supportsOpacity: false)
          .font(.ui(12)).foregroundStyle(Theme.muted).help("Pick any color")
      }
      if let p = palette, !p.swatches.isEmpty {
        row("From your palette", p.swatches.map { s in (s.role?.title ?? s.color.hex, coloured(s.color)) })
      }
      row("\(finish.kind.title) colors", FinishPresets.all(finish.kind).map { ($0.name, $0.finish) })
      if !saved.isEmpty { row("My finishes", saved.map { (Self.describe($0), $0) }, library: true) }
      if finish.image != nil { photo }
      Button { save() } label: { Label(isSaved ? "In My finishes" : "Save to My finishes", systemImage: isSaved ? "checkmark" : "plus.circle").font(.ui(11.5, .medium)) }
        .buttonStyle(.plain).foregroundStyle(isSaved ? Theme.muted : Theme.accent).disabled(isSaved)
      if let error { Text(error).font(.ui(11)).foregroundStyle(Theme.bad) }
    }
    .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 10))
  }
  private var isSaved: Bool { saved.contains(finish) }
  private func coloured(_ c: RGB) -> Finish { var f = finish; f.color = c; f.image = nil; f.imageWidth = nil; return f }

  private func row(_ name: String, _ all: [(String, Finish)], library fromLibrary: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(name).font(.ui(11)).foregroundStyle(Theme.muted)
      Flow(spacing: 4) {
        ForEach(Array(all.enumerated()), id: \.offset) { _, f in
          Dot(finish: f.1, label: f.0, selected: f.1 == finish, hover: { on in
            // A saved photo finish is not in this project's files yet, so it cannot be shown before choosing it.
            if f.1.image == nil || !fromLibrary { preview(on ? f.1 : nil) }
          }) { set(f.1, from: fromLibrary ? library.vault : nil) }
        }
      }
    }
  }
  private var photo: some View {
    HStack(spacing: 8) {
      Toggle("Repeat", isOn: Binding(get: { finish.imageWidth != nil }, set: { var f = finish; f.imageWidth = $0 ? 0.5 : nil; set(f) })).toggleStyle(.checkbox).font(.ui(12))
        .help("Off stretches the photo across the surface once")
      if let w = finish.imageWidth { LengthField("every", value: w, units: units, range: 0.02...5) { v in var f = finish; f.imageWidth = v; set(f) } }
    }
  }
  var units: UnitSystem = .imperial
  private func set(_ f: Finish, from other: FileVault? = nil) {
    preview(nil)
    do { if let other, let i = f.image { try other.copy([i], to: vault) }; error = nil; apply(f) } catch { self.error = "That finish's picture is missing." }
  }
  private func save() {
    do { if let i = finish.image { try vault.copy([i], to: library.vault) }; library.edit { $0.finishes.append(finish) }; error = nil } catch { self.error = "Could not save the picture." }
  }
}
