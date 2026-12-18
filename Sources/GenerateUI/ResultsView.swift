import DesignCore
import NookTheme
import SwiftUI

struct ResultsView: View {
  let model: GenerateModel
  @State private var flat = false
  @State private var showLeftOut = false

  var body: some View {
    if model.running { working }
    else if let idea = model.idea { results(idea) }
    else { welcome }
  }

  private var working: some View {
    VStack(spacing: 16) {
      Image(systemName: "wand.and.stars").font(.system(size: 38)).foregroundStyle(Theme.accent).symbolEffect(.pulse)
      Text(model.status).font(Theme.title(18)).foregroundStyle(Theme.ink)
      if model.mode == .home { ProgressView(value: model.progress).frame(width: 260).tint(Theme.accent) } else { ProgressView().controlSize(.small) }
      Text("Checking that doors open, walkways stay clear and nothing overlaps.").font(.system(size: 12)).foregroundStyle(Theme.muted)
      Button("Cancel") { model.cancel() }.buttonStyle(SoftButton())
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var welcome: some View {
    VStack(spacing: 16) {
      if let m = model.message { Label(m, systemImage: "info.circle").font(.system(size: 13)).foregroundStyle(Theme.warn).padding(.horizontal, 16).padding(.vertical, 10).panel().padding(.top, 20) }
      PlanPicture(plan: model.plan, design: model.project.design, room: model.mode == .room ? model.room : nil).padding(.horizontal, 60).padding(.top, 30)
      VStack(spacing: 6) {
        Text(model.mode == .room ? "Ideas for your \(model.roomNow?.name.lowercased() ?? "room")" : "Three designs for your whole home").font(Theme.title(20)).foregroundStyle(Theme.ink)
        Text("Nothing in your project changes until you choose one.").foregroundStyle(Theme.muted).font(.system(size: 13))
      }
      .padding(.bottom, 36)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func results(_ idea: Idea) -> some View {
    VStack(spacing: 12) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(model.ideasMode == .home ? "Your home, \(model.ideas.count) ways" : "\(model.roomName(model.ideasRoom)), \(model.ideas.count) \(model.ideas.count == 1 ? "idea" : "ideas")").font(Theme.title(18)).foregroundStyle(Theme.ink)
          Text(model.ideas.count < 3 && model.ideasMode == .room ? "There are few ways to arrange these pieces here. Fewer or smaller pieces give more choice." : idea.detail).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
        }
        Spacer()
        Picker("View", selection: $flat) { Text("3D").tag(false); Text("Plan").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 120).help("See the idea in 3D or from above")
        Button { model.generate(shuffle: true) } label: { Label("Shuffle", systemImage: "shuffle") }.buttonStyle(SoftButton()).disabled(!model.canGenerate).help("Try again with a different starting point")
      }
      IdeaPicture(model: model, idea: idea, large: true, flat: flat).id(idea.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.card).clipShape(.rect(cornerRadius: Theme.radius)).overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
      HStack(spacing: 10) { ForEach(model.ideas) { card($0, chosen: $0.id == idea.id) } }.frame(height: 138)
      HStack(spacing: 12) {
        if idea.leftOut.isEmpty { Label("Everything fits", systemImage: "checkmark.circle").foregroundStyle(Theme.accent) }
        else {
          Button { showLeftOut = true } label: { Label("\(idea.leftOut.reduce(0) { $0 + $1.count }) left out", systemImage: "info.circle") }.buttonStyle(SoftButton()).help("See what did not fit, and why").popover(isPresented: $showLeftOut) { leftOut(idea) }
        }
        Text("\(idea.count) pieces").foregroundStyle(Theme.muted)
        Spacer()
        Button { model.apply(idea) } label: { Label(model.ideasMode == .home ? "Use this design" : "Use this layout", systemImage: "checkmark") }.buttonStyle(PrimaryButton())
          .help(model.ideasMode == .home ? "Saved as a new version. Your current design is kept." : "One undo puts the room back")
      }
      .font(.system(size: 12.5, weight: .medium, design: .rounded))
    }
    .padding(16)
  }

  private func card(_ i: Idea, chosen: Bool) -> some View {
    Button { model.selected = i.id } label: {
      VStack(spacing: 0) {
        IdeaPicture(model: model, idea: i, large: false, flat: flat).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.card)
        HStack(spacing: 5) {
          Text(i.title).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.ink).lineLimit(1)
          Spacer(minLength: 2)
          if model.ideasMode == .home, let p = i.palette { HStack(spacing: 2) { ForEach(p.swatches.filter { $0.role != nil }.prefix(5)) { Circle().fill(Color($0.color)).frame(width: 9, height: 9).overlay(Circle().strokeBorder(Theme.line)) } } }
        }
        .padding(.horizontal, 9).padding(.vertical, 6).background(Theme.panel)
      }
      .clipShape(.rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(chosen ? Theme.accent : Theme.line, lineWidth: chosen ? 2.5 : 1)).contentShape(.rect)
    }
    .buttonStyle(.plain).help(i.detail).accessibilityLabel("\(i.title). \(i.detail)").accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private func leftOut(_ i: Idea) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text("What did not fit").font(Theme.title(14)).foregroundStyle(Theme.ink)
        ForEach(i.leftOut) { x in
          VStack(alignment: .leading, spacing: 1) {
            Text((x.count > 1 ? "\(x.count) × " : "") + x.name + (x.room.map { ", \($0.lowercased())" } ?? "")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink)
            Text(x.reason).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(16).frame(width: 300, alignment: .leading)
    }
    .frame(maxHeight: 340)
  }
}

/// The 3D picture, or the plan drawing when that is wanted, not ready or not available.
struct IdeaPicture: View {
  let model: GenerateModel, idea: Idea, large: Bool, flat: Bool
  private var room: UUID? { model.ideasMode == .room ? model.ideasRoom : nil }
  var body: some View {
    ZStack {
      if !flat, let p = model.picture(idea, large: large) ?? (large ? model.picture(idea, large: false) : nil) {
        // One room has neighbors at its edges, so it fills the frame. In an overlay, so the picture never sets the size of the screen.
        p.edgeColor.overlay { Image(decorative: p, scale: 2).resizable().aspectRatio(contentMode: room == nil ? .fit : .fill) }.clipped()
      } else {
        PlanPicture(plan: model.plan, design: model.design(idea), room: room, labels: large).padding(large ? 18 : 6)
        if !flat && !model.noPicture(idea, large: large) { ProgressView().controlSize(.small).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing) }
      }
    }
    .task(id: "\(idea.id)\(flat)") { if !flat { await model.draw(idea, large: large) } }
  }
}

private extension CGImage {
  /// The colour of the top left pixel.
  var edgeColor: Color {
    var px = [UInt8](repeating: 0, count: 4)
    guard let one = cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)), let space = CGColorSpace(name: CGColorSpace.sRGB),
          let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .clear }
    c.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return Color(.sRGB, red: Double(px[0]) / 255, green: Double(px[1]) / 255, blue: Double(px[2]) / 255, opacity: Double(px[3]) / 255)
  }
}
