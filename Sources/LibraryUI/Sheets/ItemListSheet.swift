import AppKit
import DesignCore
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

/// Shopping list with editable prices and links.
struct ItemListSheet: View {
  let session: ProjectSession, workspace: Workspace
  @State var room: UUID?
  let close: () -> Void
  private var plan: FloorPlan { session.project.plan }
  private var units: UnitSystem { session.project.units }
  private var roomName: String { room.flatMap(plan.room)?.name ?? "Whole home" }
  init(session: ProjectSession, workspace: Workspace, room: UUID?, close: @escaping () -> Void) { self.session = session; self.workspace = workspace; _room = State(initialValue: room); self.close = close }

  var body: some View {
    let list = ItemList(session.project.design, plan, room: room)
    SheetFrame(title: "Item list", width: 860, height: 560, close: close) {
      if list.rows.isEmpty { Empty(icon: "list.bullet.rectangle", title: "Nothing placed here yet", text: "Items you add to \(roomName.lowercased()) are listed here with their sizes and prices.") }
      else {
        VStack(spacing: 0) {
          row(Text("Item"), Text("Size, W × D × H"), Text("Room"), Text("Price each"), Text("Link"), Text("Total")).font(.ui(11, .semibold)).foregroundStyle(Theme.muted).padding(.vertical, 8)
          Rectangle().fill(Theme.line).frame(height: 1)
          ScrollView { LazyVStack(spacing: 0) { ForEach(list.rows) { r in line(r); Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) } } }
        }
      }
    } buttons: {
      Menu { Button("Whole home") { room = nil }; Divider(); ForEach(plan.rooms) { r in Button(r.name) { room = r.id } } } label: { Text(roomName).font(.ui(12, .medium)) }.menuStyle(.button).fixedSize().accessibilityLabel("Room shown")
      Spacer()
      VStack(alignment: .trailing, spacing: 1) {
        Text("\(Words.count(list.count, "item")), total \(list.total, format: .number.precision(.fractionLength(2)))").font(.ui(13, .semibold)).foregroundStyle(Theme.ink).monospacedDigit()
        if list.unpriced > 0 { Text("\(list.unpriced) without a price").font(.ui(11)).foregroundStyle(Theme.muted) }
      }
      Button("Export CSV…") { export(list) }.buttonStyle(PrimaryButton()).disabled(list.rows.isEmpty).help("A spreadsheet file for Numbers or Excel")
    }
  }
  private func row(_ a: some View, _ b: some View, _ c: some View, _ d: some View, _ e: some View, _ f: some View) -> some View {
    HStack(spacing: 12) {
      a.frame(maxWidth: .infinity, alignment: .leading); b.frame(width: 170, alignment: .leading); c.frame(width: 110, alignment: .leading)
      d.frame(width: 84, alignment: .trailing); e.frame(width: 150, alignment: .leading); f.frame(width: 80, alignment: .trailing)
    }.padding(.horizontal, 20)
  }
  private func line(_ r: ItemList.Row) -> some View {
    row(
      HStack(spacing: 6) { Text(r.name).lineLimit(2); if r.count > 1 { Text("× \(r.count)").foregroundStyle(Theme.muted) } },
      Text(Words.size(r.size, units)).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8),
      Text(r.rooms.joined(separator: ", ")).foregroundStyle(Theme.muted).lineLimit(2),
      CommitField(label: "Price", value: r.price.map(ItemList.money) ?? "", allowEmpty: true) { t in
        if let p = ItemList.parsePrice(t) { edit(r, "Change price") { $0.price = p } } else if t.isEmpty { edit(r, "Change price") { $0.price = nil } }
      }.multilineTextAlignment(.trailing),
      HStack(spacing: 4) { CommitField(label: "Web link", value: r.link ?? "", allowEmpty: true) { t in edit(r, "Change link") { $0.link = t.isEmpty ? nil : t } }
        if let u = ItemList.web(r.link) { IconButton("Open link", icon: "arrow.up.right.square", size: 22) { NSWorkspace.shared.open(u) } } },
      Text(r.total.map(ItemList.money) ?? "").monospacedDigit()
    ).font(.ui(12)).foregroundStyle(Theme.ink).padding(.vertical, 7)
  }
  private func edit(_ r: ItemList.Row, _ name: String, _ body: @escaping (inout Asset) -> Void) {
    let ids = Set(r.items)
    session.editDesign(name) { d in for i in d.items.indices where ids.contains(d.items[i].id) { body(&d.items[i].asset) } }
  }
  private func export(_ list: ItemList) {
    let p = NSSavePanel(); p.allowedContentTypes = [.commaSeparatedText]; p.nameFieldStringValue = "\(session.project.name) items.csv"
    guard p.runModal() == .OK, let u = p.url else { return }
    do { try Data(list.csv(units).utf8).write(to: u, options: .atomic); workspace.toast = "Item list saved"; close() } catch { workspace.toast = "Could not save the list: \(error.localizedDescription)" }
  }
}
