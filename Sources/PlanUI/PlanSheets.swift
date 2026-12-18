import DesignCore
import NookTheme
import PlanKit
import simd
import SwiftUI

/// Small drawing of a plan for previews.
struct PlanThumbnail: View {
  let plan: FloorPlan
  var body: some View {
    Canvas { g, size in
      let segs = plan.segments
      guard let b = plan.bounds, !segs.isEmpty else { return }
      let d = simd_max(b.max - b.min, [0.1, 0.1]), k = min((size.width - 16) / d.x, (size.height - 16) / d.y), o = Vec2(size.width, size.height) / 2 - (b.min + b.max) / 2 * k
      func pt(_ p: Vec2) -> CGPoint { CGPoint(x: p.x * k + o.x, y: p.y * k + o.y) }
      for r in plan.rooms.reversed() { var p = Path(); p.addLines(plan.polygon(r).map(pt)); p.closeSubpath(); g.fill(p, with: .color(r.kind.tint)) }
      for s in segs { var p = Path(); p.move(to: pt(s.a)); p.addLine(to: pt(s.b)); g.stroke(p, with: .color(Theme.ink), style: .init(lineWidth: max(1.5, s.thickness * k), lineCap: .square)) }
      for op in plan.openings { if let s = plan.wall(op.wall).flatMap({ plan.segment($0) }) {
        var p = Path(); p.move(to: pt(s.point(at: op.offset - op.width / 2))); p.addLine(to: pt(s.point(at: op.offset + op.width / 2)))
        g.stroke(p, with: .color(op.kind == .window ? Theme.accent : Theme.panel), lineWidth: max(1.5, s.thickness * k)) } }
    }
  }
}

struct SavedPlansSheet: View {
  let editor: PlanEditor
  @Environment(\.dismiss) private var dismiss
  @State private var replacing: SavedPlan?
  private var plans: [SavedPlan] { editor.library.library.plans }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("My plans").font(Theme.title(18)).foregroundStyle(Theme.ink); Spacer()
        if !editor.plan.walls.isEmpty { Button { editor.sheet = .save } label: { Label("Save this plan", systemImage: "plus") }.buttonStyle(SoftButton()) }
      }
      if plans.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: "books.vertical").font(.system(size: 34)).foregroundStyle(Theme.muted)
          Text("No saved plans yet").font(Theme.title(15)).foregroundStyle(Theme.ink)
          Text("Save a floor plan here to start other projects from it.").foregroundStyle(Theme.muted)
        }.frame(maxWidth: .infinity, minHeight: 220)
      } else {
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            ForEach(plans) { s in
              Button { if editor.plan.walls.isEmpty { use(s) } else { replacing = s } } label: {
                VStack(alignment: .leading, spacing: 6) {
                  PlanThumbnail(plan: s.plan).frame(height: 120).background(Theme.canvas, in: .rect(cornerRadius: 8))
                  Text(s.name).font(Theme.title(13)).foregroundStyle(Theme.ink).lineLimit(1)
                  Text("\(s.plan.rooms.count) \(s.plan.rooms.count == 1 ? "room" : "rooms")").font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.muted)
                }.padding(8).background(Theme.card, in: .rect(cornerRadius: 10)).contentShape(.rect)
              }.buttonStyle(.plain).help("Start from this plan")
            }
          }
        }.frame(height: 300)
      }
      HStack { Spacer(); Button("Close") { dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction) }
    }.font(.system(size: 12.5, design: .rounded)).padding(22).frame(width: 600).background(Theme.panel)
      .confirmationDialog("Replace the walls in this project?", isPresented: .init(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), presenting: replacing) { s in
        Button("Replace with “\(s.name)”") { use(s) }
        Button("Cancel", role: .cancel) {}
      } message: { _ in Text("Counters, showers and appliances are replaced too. Furniture stays where it is and may need moving. You can undo this.") }
  }
  private func use(_ s: SavedPlan) { editor.usePlan(s); dismiss() }
}

struct SavePlanSheet: View {
  let editor: PlanEditor
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Save plan to my library").font(Theme.title(18)).foregroundStyle(Theme.ink)
      PlanThumbnail(plan: editor.plan).frame(height: 150).frame(maxWidth: .infinity).background(Theme.canvas, in: .rect(cornerRadius: 10))
      TextField("Plan name", text: $name).textFieldStyle(.roundedBorder).onSubmit(save)
      Text("Saves walls, doors, windows, rooms and fixtures. Furniture stays in this project.").foregroundStyle(Theme.muted)
      HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction); Button("Save", action: save).buttonStyle(PrimaryButton()).disabled(trimmed.isEmpty) }
    }.font(.system(size: 12.5, design: .rounded)).padding(22).frame(width: 400).background(Theme.panel).onAppear { name = editor.session.project.name }
  }
  private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
  private func save() { guard !trimmed.isEmpty else { return }; editor.savePlan(trimmed); dismiss() }
}
