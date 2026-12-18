import DesignCore
import NookTheme
import PlanKit
import SwiftUI

/// Steps for setting the scale from one known length. Beside the canvas so it never covers the plan.
struct ScaleCard: View {
  @Bindable var editor: PlanEditor
  @FocusState private var focused: Bool
  private var ready: Bool { editor.calibration.settled }
  private var metric: Bool { editor.units == .metric }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 4) {
        Text("How big is it really?").font(Theme.title(17)).foregroundStyle(Theme.ink)
        note("One known length gives everything its true size.")
      }
      if let m = editor.printedScale, editor.calibration.points.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          Text("Nook read the sizes printed on your plan.").fontWeight(.semibold).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
          note(editor.sizeCheck(m))
          Button("Looks right") { editor.applyScale(m) }.buttonStyle(PrimaryButton())
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.accent.opacity(0.1), in: .rect(cornerRadius: 10))
        note("Not right? Set it yourself:")
      }
      HStack(alignment: .top, spacing: 8) {
        badge(1, done: ready)
        VStack(alignment: .leading, spacing: 4) {
          Text(editor.calibration.door ? "Click both sides of a normal door opening" : "Click both ends of a length you know").fontWeight(.semibold).foregroundStyle(Theme.ink)
          note(editor.calibration.door ? "Doors are usually about \(editor.text(PlanEditor.doorWidth)) wide, so this scale is rough." : "A wall with its size printed works well. Longer is better.")
        }.fixedSize(horizontal: false, vertical: true)
      }
      HStack(alignment: .top, spacing: 8) {
        badge(2, done: editor.typedScale != nil)
        VStack(alignment: .leading, spacing: 8) {
          Text("Type its real length").fontWeight(.semibold).foregroundStyle(Theme.ink)
          HStack(spacing: 8) {
            TextField("Length", text: $editor.calibration.text, prompt: Text(metric ? "3.8 m" : "12' 6\"")).textFieldStyle(.plain).focused($focused).onSubmit(apply)
              .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().padding(.horizontal, 9).padding(.vertical, 7)
              .background(Theme.card, in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.accent : Theme.line))
            Picker("Units", selection: .init(get: { editor.units }, set: { u in editor.session.edit("Change units") { $0.units = u } })) { Text("ft").tag(UnitSystem.imperial); Text("m").tag(UnitSystem.metric) }
              .pickerStyle(.segmented).labelsHidden().frame(width: 76)
          }
          if let s = editor.typedScale { Text(editor.sizeCheck(s) + " Does that sound right?").foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
          else if ready && !editor.calibration.text.isEmpty { Text("Type a length such as \(metric ? "3.8 m or 385 cm" : "12'6\" or 150 in").").foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
          Button("Use this scale", action: apply).buttonStyle(PrimaryButton()).disabled(editor.typedScale == nil)
        }
      }.opacity(ready ? 1 : 0.45).disabled(!ready)
      VStack(alignment: .leading, spacing: 9) {
        if !editor.calibration.points.isEmpty { link("Start again", "arrow.counterclockwise") { editor.calibration = Calibration() } }
        if !editor.calibration.door { link("I don't know any length", "questionmark.circle") { editor.calibration = Calibration(door: true); editor.calibration.text = editor.text(PlanEditor.doorWidth) }.help("Use a door as a rough guide") }
        link(editor.plan.underlay?.calibrated == true ? "Cancel" : "Do this later", "xmark.circle") { editor.tool = .select }
      }
    }
    .onChange(of: ready) { if ready { focused = true } }
  }
  private func apply() { if let s = editor.typedScale { editor.applyScale(s, rough: editor.calibration.door) } }
  private func note(_ t: String) -> some View { Text(t).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
  private func link(_ t: String, _ icon: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { Label(t, systemImage: icon).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(Theme.accent).fontWeight(.medium) }
  private func badge(_ n: Int, done: Bool) -> some View { Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle.fill").foregroundStyle(Theme.accent).font(.system(size: 18)) }
}

/// Review of automatically detected walls.
struct DraftCard: View {
  let editor: PlanEditor
  var body: some View {
    if let r = editor.draft {
      let available = r.draft.walls.count - r.drawn.count, holes = r.openings.filter { i in r.draft.openings.indices.contains(i) && r.walls.contains(r.draft.openings[i].wall) }.count
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title(r, available)).font(Theme.title(17)).foregroundStyle(Theme.ink)
          Text(note(r, available)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        if available > 0 {
          VStack(alignment: .leading, spacing: 8) {
            key(Theme.accent, "Will be added", filled: true)
            key(Theme.accent, "Left out", filled: false)
            if r.draft.walls.contains(where: { $0.confidence < DraftReview.sure }) { key(Theme.warn, "Not sure: check these", filled: false) }
          }
          Button("Add \(r.walls.count) \(r.walls.count == 1 ? "wall" : "walls")\(holes > 0 ? " and \(holes) \(holes == 1 ? "opening" : "openings")" : "")") { editor.acceptDraft() }.buttonStyle(PrimaryButton()).disabled(r.walls.isEmpty)
          Button("Select all") { editor.selectAllDraft() }.buttonStyle(SoftButton())
        }
        VStack(alignment: .leading, spacing: 6) {
          Text("Walls in the picture are").foregroundStyle(Theme.muted)
          Picker("Walls in the picture are", selection: .init(get: { r.outlined }, set: { editor.findWalls(outlined: $0) })) { Text("Solid").tag(false); Text("Outlined").tag(true) }.pickerStyle(.segmented).labelsHidden().disabled(editor.finding)
        }
        HStack(spacing: 8) {
          Button("Draw by hand") { editor.draft = nil; editor.tool = .wall }.buttonStyle(SoftButton())
          Button("Cancel") { editor.draft = nil }.buttonStyle(SoftButton())
        }
      }
    }
  }
  private func key(_ c: Color, _ t: String, filled: Bool) -> some View {
    HStack(spacing: 8) {
      RoundedRectangle(cornerRadius: 3).fill(c.opacity(filled ? 0.65 : 0.15)).overlay { if !filled { RoundedRectangle(cornerRadius: 3).strokeBorder(c, style: .init(lineWidth: 1.5, dash: [4, 3])) } }.frame(width: 26, height: 11)
      Text(t).foregroundStyle(Theme.ink)
    }
  }
  private func title(_ r: DraftReview, _ n: Int) -> String { n > 0 ? "Found \(n) \(r.drawn.isEmpty ? "" : "new ")\(n == 1 ? "wall" : "walls")" : r.drawn.isEmpty ? "No walls found" : "Nothing new found" }
  private func note(_ r: DraftReview, _ n: Int) -> String {
    if n == 0 { return r.drawn.isEmpty ? "Try the other wall style below, or trace the walls by hand." : "The walls in the picture match the ones you already have." }
    return "Click a wall on the plan to leave it out or put it back. Nothing is added until you say so."
  }
}
