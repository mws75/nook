import AppKit
import CatalogKit
import DesignCore
import GeometryKit
import MakerKit
import NookTheme
import simd
import SwiftUI

/// Everything about one placed item.
struct ItemInspector: View {
  let item: PlacedItem, session: ProjectSession, workspace: Workspace, library: LibraryStore
  @State private var openFinish: String?
  @AppStorage("nook.lockProportions") private var proportional = false

  private var units: UnitSystem { session.project.units }
  private var asset: Asset { item.asset }
  private func edit(_ name: String, key: String? = nil, _ body: @escaping (inout Asset) -> Void) {
    session.editDesign(name, coalesce: key.map { "\($0):\(item.id)" }) { d in if let i = d.items.firstIndex(where: { $0.id == item.id }) { body(&d.items[i].asset) } }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      actions
      if item.locked { Hint("Locked. It stays put when you drag things or generate a layout. Unlock it to move or resize it.").padding(.horizontal, 14).padding(.bottom, 12) }
      size.disabled(item.locked).opacity(item.locked ? 0.5 : 1)
      if !styles.isEmpty { style }
      finishes
      if asset.recipe != nil { remake }
      placement.disabled(item.locked).opacity(item.locked ? 0.5 : 1)
      shopping
    }
  }

  private var header: some View {
    VStack(spacing: 8) {
      AssetThumb(asset: asset, vault: session.vault, make: workspace.thumbnail, pixels: 400).frame(height: 120)
        .frame(maxWidth: .infinity).background(Theme.card, in: .rect(cornerRadius: 10))
      CommitField(label: "Name", value: asset.name, font: .ui(14, .semibold)) { n in edit("Rename item") { $0.name = n } }
    }
    .padding(14)
  }
  private var actions: some View {
    HStack(spacing: 2) {
      IconButton(item.locked ? "Unlock" : "Lock in place", icon: item.locked ? "lock.fill" : "lock.open", active: item.locked) {
        session.editDesign(item.locked ? "Unlock item" : "Lock item") { d in if let i = d.items.firstIndex(where: { $0.id == item.id }) { d.items[i].locked.toggle() } }
      }
      IconButton("Duplicate", icon: "plus.square.on.square") { InspectorActions.duplicate([item.id], session, workspace) }
      IconButton("Replace with something else", icon: "arrow.2.squarepath", active: workspace.replacing == item.id) {
        workspace.replacing = workspace.replacing == item.id ? nil : item.id
        if workspace.replacing != nil { CatalogState.shared.query.tab = .type; CatalogState.shared.query.category = asset.category; CatalogState.shared.query.text = "" }
      }.disabled(item.locked)
      IconButton("Save to My Library", icon: "books.vertical") {
        do { let a = try library.save(asset, from: session.vault); workspace.toast = "\(a.name) saved to My Library" } catch { workspace.toast = "Could not save it: \(error.localizedDescription)" }
      }
      IconButton("Show in view", icon: "viewfinder") { workspace.selection = [item.id]; workspace.frameRequest += 1 }
      Spacer()
      IconButton("Delete", icon: "trash") { InspectorActions.delete([item.id], session, workspace) }
    }
    .padding(.horizontal, 10).padding(.bottom, 10)
  }

  private var size: some View {
    Block("Size") {
      ForEach([(0, "Width"), (2, "Depth"), (1, "Height")], id: \.0) { axis, name in
        let r = ItemEditing.range(asset, axis: axis, locked: proportional)
        VStack(spacing: 2) {
          LengthField(name, value: asset.size[axis], units: units, range: widen(r)) { set(axis, $0, key: nil) }
          if r.upperBound - r.lowerBound > 0.005 {
            Slider(value: Binding(get: { min(max(asset.size[axis], r.lowerBound), r.upperBound) }, set: { set(axis, snap($0), key: "size\(axis)") }), in: r)
              .controlSize(.mini).tint(Theme.accent).accessibilityLabel(name).accessibilityValue(Length.format(asset.size[axis], units))
            HStack { Text(Length.format(r.lowerBound, units)); Spacer(); Text(Length.format(r.upperBound, units)) }.font(.ui(10)).foregroundStyle(Theme.muted).monospacedDigit()
          }
        }
      }
      Toggle("Keep proportions", isOn: $proportional).toggleStyle(.checkbox).font(.ui(12)).foregroundStyle(Theme.ink)
      if let t = asset.type, let standard = BuiltInCatalog.asset(type: t), standard.size != asset.size {
        Button("Back to standard size") { session.editDesign("Reset size") { ItemEditing.resize(item.id, to: simd_clamp(standard.size, asset.minSize, asset.maxSize), in: &$0) } }
          .buttonStyle(.plain).font(.ui(11.5, .medium)).foregroundStyle(Theme.accent)
      }
    }
  }
  /// Typing the limit as shown must be accepted even though display rounds to half an inch.
  private func widen(_ r: ClosedRange<Double>) -> ClosedRange<Double> { max(0.001, r.lowerBound - 0.0065)...r.upperBound + 0.0065 }
  private func snap(_ v: Double) -> Double { let s = units == .imperial ? Length.inch / 2 : 0.01; return (v / s).rounded() * s }
  private func set(_ axis: Int, _ value: Double, key: String?) {
    let v = min(max(value, asset.minSize[axis]), asset.maxSize[axis])
    var s = asset.size; s[axis] = v
    if proportional { guard let p = ItemEditing.proportional(asset, axis: axis, value: v) else { return }; s = p }
    session.editDesign("Resize \(asset.name.lowercased())", coalesce: key.map { "\($0):\(item.id)" }) { ItemEditing.resize(item.id, to: s, in: &$0) }
  }

  /// A TV's mounting also decides what it rests on, so wall and standing TVs are separate catalog items.
  private var styles: [StyleOption] { (asset.type.map(FurnitureBuilder.options) ?? []).filter { $0.id != "mount" } }
  private var options: [String: String] { if case .parametric(_, let o) = asset.source { o } else { [:] } }
  private var style: some View {
    Block("Style") {
      ForEach(styles) { o in
        HStack {
          Text(o.title).font(.ui(12)).foregroundStyle(Theme.muted)
          Spacer()
          let now = FurnitureBuilder.choice(o.id, for: asset.type ?? "", in: options) ?? o.standard, title = o.choices.first { $0.id == now }?.title ?? ""
          Menu {
            ForEach(o.choices) { c in
              Button { edit("Change style") { if case .parametric(let t, var all) = $0.source { all[o.id] = c.id; $0.source = .parametric(type: t, options: all) } } } label: {
                if c.id == now { Label(c.title, systemImage: "checkmark") } else { Text(c.title) }
              }
            }
          } label: { Text(title).font(.ui(12, .medium)) }.menuStyle(.button).fixedSize().accessibilityLabel(o.title).accessibilityValue(title)
        }
      }
    }
  }

  private var finishes: some View {
    Block("Colors and materials") {
      if asset.finishes.isEmpty { Hint("This model keeps the colors it came with.") }
      ForEach(Channels.ordered(asset), id: \.self) { c in
        if let f = asset.finishes[c] {
          FinishEditor(title: Channels.title(c, asset), finish: f, kinds: MaterialKind.allCases, palette: InspectorActions.palette(session), library: library, vault: session.vault, open: $openFinish,
                       preview: { workspace.finishPreview = $0.map { (c, $0) } }, apply: { n in edit("Change \(Channels.title(c, asset).lowercased()) finish", key: "finish\(c)") { $0.finishes[c] = n } }, units: units)
        }
      }
      if let t = asset.type, let standard = BuiltInCatalog.asset(type: t), standard.finishes != asset.finishes {
        Button("Back to original colors") { edit("Reset colors") { $0.finishes = standard.finishes } }.buttonStyle(.plain).font(.ui(11.5, .medium)).foregroundStyle(Theme.accent)
      }
    }
  }

  /// Things made from photos can go back to Claude.
  private var remake: some View {
    Block("Made from photos") {
      Button { if Maker.shared.phase == .empty { Maker.shared.reopen(asset, files: session.vault) }; workspace.makerRequest += 1 } label: { Label("Change it with Claude…", systemImage: "sparkles") }.buttonStyle(SoftButton())
      if Maker.shared.phase != .empty { Hint("Finish or save the item you are making first.") }
    }
  }
  private var degrees: Double { let d = (Geo.normalized(angle: item.rotation) * 180 / .pi).rounded(); return d == 360 ? 0 : d }
  private var placement: some View {
    Block("Position") {
      HStack(spacing: 4) {
        Text("Rotation").font(.ui(12)).foregroundStyle(Theme.muted)
        Spacer()
        IconButton("Turn left 45 degrees", icon: "rotate.left") { turn(.pi / 4) }
        CommitField(label: "Rotation in degrees", value: "\(Int(degrees))°") { t in
          if let v = Double(t.filter { $0.isNumber || $0 == "." || $0 == "-" }), v.isFinite, abs(v) < 100_000 { turn((v * .pi / 180) - item.rotation) }
        }.multilineTextAlignment(.center).frame(width: 62)
        IconButton("Turn right 45 degrees", icon: "rotate.right") { turn(-.pi / 4) }
      }
      if item.asset.support == .wall || item.asset.support == .ceiling || item.asset.support == .surface && item.parent == nil {
        let ceiling = session.project.plan.walls.map(\.height).max() ?? 2.6
        LengthField("Height off floor", value: item.elevation, units: units, range: 0...max(0.01, ceiling - asset.size.y, item.elevation)) { y in session.editDesign("Raise or lower") { ItemEditing.setElevation(item.id, to: y, in: &$0) } }
      }
      if let p = item.parent.flatMap(session.project.design.item) { Hint("Standing on \(p.asset.name). It moves along with it.") }
      if let r = session.project.plan.room(at: item.position) { Hint("In \(r.name)") }
    }
  }
  private func turn(_ a: Double) { session.editDesign("Rotate", coalesce: "rotate:\(item.id)") { ItemEditing.rotate([item.id], by: a, in: &$0) } }

  private var shopping: some View {
    Block("Shopping") {
      HStack { Text("Price").font(.ui(12)).foregroundStyle(Theme.muted)
        CommitField(label: "Price", value: asset.price.map(ItemList.money) ?? "", allowEmpty: true) { t in
          if t.isEmpty { edit("Change price") { $0.price = nil } } else if let p = ItemList.parsePrice(t) { edit("Change price") { $0.price = p } } else { workspace.toast = "Type the price as a number, such as 249.99" }
        }.multilineTextAlignment(.trailing) }
      HStack { Text("Link").font(.ui(12)).foregroundStyle(Theme.muted)
        CommitField(label: "Web link", value: asset.link ?? "", allowEmpty: true) { t in edit("Change link") { $0.link = t.isEmpty ? nil : t } }
        if let u = ItemList.web(asset.link) { IconButton("Open link", icon: "arrow.up.right.square", size: 24) { NSWorkspace.shared.open(u) } } }
      CommitField(label: "Notes", value: asset.notes, allowEmpty: true) { t in edit("Change notes") { $0.notes = t } }
    }
  }
}

@MainActor enum InspectorActions {
  static func palette(_ s: ProjectSession) -> Palette? { s.project.design.palette ?? s.project.moodboard.palette }
  static func duplicate(_ ids: Set<UUID>, _ s: ProjectSession, _ w: Workspace) {
    var made: Set<UUID> = []
    s.editDesign(ids.count == 1 ? "Duplicate item" : "Duplicate items") { made = ItemEditing.duplicate(ids, plan: s.project.plan, in: &$0) }
    if !made.isEmpty { w.selection = made }
  }
  static func delete(_ ids: Set<UUID>, _ s: ProjectSession, _ w: Workspace) {
    w.selection.subtract(ids); w.finishPreview = nil
    if let r = w.replacing, ids.contains(r) { w.replacing = nil }
    s.editDesign(ids.count == 1 ? "Delete item" : "Delete items") { ItemEditing.delete(ids, in: &$0) }
  }
}
