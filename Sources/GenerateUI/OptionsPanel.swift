import DesignCore
import NookTheme
import PlanKit
import SwiftUI

struct OptionsPanel: View {
  @Bindable var model: GenerateModel
  @State private var picking = false

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Picker("Design", selection: $model.mode) { ForEach(GenerateModel.Mode.allCases, id: \.self) { Text($0.title).tag($0) } }
            .pickerStyle(.segmented).labelsHidden().help("Arrange one room, or design the whole home at once")
          if model.mode == .room { roomSection; pieces } else { homeSection }
          looks
          if model.mode == .room { preferences }
          existing
        }
        .padding(16)
      }
      Divider()
      VStack(spacing: 8) {
        if model.running {
          Button("Cancel") { model.cancel() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
        } else {
          Button { model.generate() } label: { Label(model.mode == .room ? "Generate layouts" : "Design my home", systemImage: "wand.and.stars").frame(maxWidth: .infinity) }
            .buttonStyle(PrimaryButton()).disabled(!model.canGenerate).keyboardShortcut(.return, modifiers: .command).help("Command-Return")
          if model.mode == .room && !model.automatic && model.picks.isEmpty { Text("Choose some pieces first.").font(.caption).foregroundStyle(Theme.muted) }
        }
      }
      .padding(14)
    }
    .sheet(isPresented: $picking) { PiecePicker(model: model) }
  }

  // MARK: Sections

  private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 9) { Text(title).font(Theme.title(13)).foregroundStyle(Theme.ink); content() }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private func note(_ s: String) -> some View { Text(s).font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }

  private var roomSection: some View {
    section("Room") {
      Menu {
        ForEach(model.rooms) { r in Button { model.room = r.id; model.workspace.room = r.id } label: { Label(r.name, systemImage: r.kind.icon) } }
      } label: {
        if let r = model.roomNow { Label("\(r.name)", systemImage: r.kind.icon) } else { Text("Choose a room") }
      }
      .menuStyle(.button).frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("Room to generate")
      if let r = model.roomNow { note("Treated as: \(r.kind.title.lowercased()), about \(Length.formatArea(PlanMetrics.area(model.plan, r), model.project.units)). Change its type in Floor plan.") }
    }
  }
  private var homeSection: some View {
    section("Super design") {
      let n = model.project.moodboard.images.count
      note(n > 0 ? "Uses the \(n) picture\(n == 1 ? "" : "s") on your moodboard to choose colors, a style and furniture for all \(model.rooms.count) rooms. You get three designs to compare."
                 : "Chooses furniture, colors and finishes for all \(model.rooms.count) rooms, and gives you three designs to compare. Add pictures to your moodboard to steer it.")
      if n == 0 { Button { model.workspace.mode = .inspire } label: { Label("Add inspiration", systemImage: "photo.on.rectangle.angled") }.buttonStyle(SoftButton()) }
    }
  }
  private var pieces: some View {
    section("Pieces") {
      Picker("Pieces", selection: $model.automatic) { Text("Choose for me").tag(true); Text("I'll choose").tag(false) }.pickerStyle(.segmented).labelsHidden()
      if model.automatic {
        note("Nook picks what this kind of room needs, sized to fit.")
        savedToggle
      } else {
        ForEach(model.picks) { p in
          HStack(spacing: 8) {
            Text(p.asset.name).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(1).help(p.asset.name)
            Spacer(minLength: 4)
            StepperDots(count: p.count, name: p.asset.name, less: { model.remove(p.asset) }, more: { model.add(p.asset, from: model.session.vault) })
          }
        }
        HStack {
          Button { picking = true } label: { Label("Add pieces", systemImage: "plus") }.buttonStyle(SoftButton())
          if model.picks.isEmpty { Button("Start from a suggestion") { model.startFromSuggestion() }.buttonStyle(SoftButton()).help("Fill the list with what Nook would choose, then change it") }
          else { Button("Clear") { model.picks = [] }.buttonStyle(SoftButton()) }
        }
        if !model.picks.isEmpty { note("The pieces at the top matter most. If the room is too small, the last ones are left out first.") }
      }
    }
  }
  @ViewBuilder private var savedToggle: some View {
    if !model.library.library.assets.isEmpty { Toggle("Prefer pieces from My Library", isOn: $model.useSaved).toggleStyle(.checkbox).font(.system(size: 12)) }
  }
  private var looks: some View {
    section("Look") {
      Picker("Style", selection: $model.style) {
        Text(model.mode == .home && !model.project.moodboard.images.isEmpty ? "From my pictures" : "Any style").tag(DesignStyle?.none)
        Divider()
        ForEach(DesignStyle.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
      }
      Picker("Colors", selection: $model.colours) {
        if model.project.moodboard.palette != nil || model.mode == .home && !model.project.moodboard.images.isEmpty { Text("From my moodboard").tag(GenerateModel.Colours.board) }
        if model.project.design.palette != nil { Text("Colors in this design").tag(GenerateModel.Colours.current) }
        Text("To suit the style").tag(GenerateModel.Colours.style)
        if model.mode == .room { Text("Leave colors alone").tag(GenerateModel.Colours.none) }
        if !model.library.library.palettes.isEmpty { Divider(); ForEach(model.library.library.palettes) { Text($0.name).tag(GenerateModel.Colours.library($0.id)) } }
      }
      if let p = model.palette {
        HStack(spacing: 5) {
          ForEach(p.swatches.filter { $0.role != nil }) { s in
            RoundedRectangle(cornerRadius: 6).fill(Color(s.color)).frame(height: 26).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).help(s.role?.title ?? "").accessibilityLabel("\(s.role?.title ?? "Colour") \(s.color.hex)")
          }
        }
      }
      else if model.colours == .board { note("Nook picks the colors out of your pictures.") }
      if model.mode == .home { savedToggle }
    }
    .font(.system(size: 12))
  }
  private var preferences: some View {
    section("Feel") {
      slider($model.preferences.openness, "Cozy", "Open", "How much floor to leave clear in the middle")
      slider($model.preferences.symmetry, "Relaxed", "Symmetrical", "How neatly things line up and center")
      slider($model.preferences.faceWindow, "Away from window", "Towards window", "Which way sofas and desks like to face")
    }
  }
  private func slider(_ v: Binding<Double>, _ a: String, _ b: String, _ help: String) -> some View {
    VStack(spacing: 1) {
      Slider(value: v, in: 0...1).controlSize(.small).tint(Theme.accent).accessibilityLabel("\(a) to \(b)")
      HStack { Text(a); Spacer(); Text(b) }.font(.system(size: 11)).foregroundStyle(Theme.muted)
    }
    .help(help)
  }
  private var existing: some View {
    section("What's already there") {
      Picker("What's already there", selection: $model.keep) { ForEach(Keep.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden()
      note(model.mode == .home ? "\(model.keep.detail) Your current design is kept as its own version." : model.keep.detail)
    }
  }
}

/// Minus, count, plus.
struct StepperDots: View {
  let count: Int, name: String, less: () -> Void, more: () -> Void
  var body: some View {
    HStack(spacing: 6) {
      Button(action: less) { Image(systemName: count > 1 ? "minus.circle" : "trash").frame(width: 16) }.help(count > 1 ? "One fewer" : "Remove").accessibilityLabel("Remove one \(name)")
      Text("\(count)").monospacedDigit().font(.system(size: 12, weight: .medium)).frame(minWidth: 14)
      Button(action: more) { Image(systemName: "plus.circle") }.help("One more").accessibilityLabel("Add one \(name)").disabled(count >= 12)
    }
    .buttonStyle(.plain).foregroundStyle(Theme.ink)
  }
}
