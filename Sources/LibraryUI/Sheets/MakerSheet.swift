import AppKit
import DesignCore
import InspirationKit
import MakerKit
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

/// Photos in, 3D furniture out: Claude describes the parts, Nook builds them, and they go back and forth until it matches.
struct MakerSheet: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  var files: [URL] = []
  /// Opens the older tool that fits a photo to a catalog item, which needs no Claude.
  let simple: () -> Void, close: () -> Void
  @Bindable private var maker = Maker.shared
  @State private var cropping: Int?
  @State private var crop = PhotoItem.full
  @State private var error: String?
  @State private var wish = ""
  @State private var keep = true
  @State private var found = true
  @State private var blender = true
  private var described: Bool { maker.care == .detailed && !(maker.name + maker.notes).trimmingCharacters(in: .whitespaces).isEmpty }
  private var units: UnitSystem { session.project.units }

  var body: some View {
    SheetFrame(title: title, width: 900, height: 640, close: close) {
      HStack(spacing: 0) {
        Group { if let k = cropping, maker.photos.indices.contains(k) { cropper(k) } else if maker.phase == .empty { photos } else { stage } }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(16)
        Rectangle().fill(Theme.line).frame(width: 1)
        Group { switch maker.phase { case .empty: questions; case .working: working; case .ready: result; case .failed(let t): failed(t) } }.frame(width: 330)
      }
    } buttons: { buttons }
    .task { if let k = ProcessInfo.processInfo.environment["NOOK_KIND"].flatMap(ObjectKind.init) { maker.kind = k }; found = ClaudeSession.find() != nil; blender = Blender.find() != nil; if !blender, maker.care == .detailed, maker.phase == .empty { maker.care = .careful }; for f in files { load(f) }; maker.unseen = false }
    .onDisappear { maker.unseen = false }
    .dropDestination(for: URL.self) { u, _ in guard maker.phase == .empty else { return false }; u.filter(\.isFileURL).forEach(load); return true }
  }
  private var title: String { switch maker.phase { case .empty: "Make from photos"; case .working: "Making your item"; case .ready: maker.current?.asset.name ?? "Your item"; case .failed: "Make from photos" } }

  // MARK: Photos

  private var photos: some View {
    VStack(spacing: 12) {
      if maker.photos.isEmpty {
        Spacer()
        Empty(icon: "camera.viewfinder", title: "Drop photos of one thing here", text: "One clear photo is enough. Two to four from different sides come out better: front, side and back. Get the whole item in the picture. No photo? Choose Detailed and describe it on the right.")
        HStack(spacing: 10) { Button("Choose photos…", action: choose).buttonStyle(PrimaryButton()); Button("Paste", action: paste).buttonStyle(SoftButton()).help("Use a picture you copied") }
        Spacer()
        Button("Or match a photo to something in the catalog, without Claude", action: simple).buttonStyle(.plain).font(.ui(11.5, .medium)).foregroundStyle(Theme.accent)
      } else {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: maker.photos.count == 1 ? 1 : 2), spacing: 10) {
          ForEach(Array(maker.photos.enumerated()), id: \.offset) { k, p in
            Image(decorative: p, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 10)).frame(maxWidth: .infinity, maxHeight: maker.photos.count == 1 ? 420 : maker.photos.count < 5 ? 205 : 135)
              .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                  IconButton("Crop photo \(k + 1)", icon: "crop", size: 26) { crop = PhotoItem.full; cropping = k }
                  IconButton("Remove photo \(k + 1)", icon: "xmark", size: 26) { maker.photos.remove(at: k) }
                }.background(Theme.panel.opacity(0.92), in: .rect(cornerRadius: 8)).padding(6)
              }
          }
        }
        Spacer(minLength: 0)
        HStack(spacing: 10) {
          if maker.photos.count < Maker.maxPhotos { Button("Add more photos…", action: choose).buttonStyle(SoftButton()); Button("Paste", action: paste).buttonStyle(SoftButton()) }
          Spacer(); Hint("All photos must show the same item. Crop out other furniture.")
        }
      }
      if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad) }
    }
  }
  private func cropper(_ k: Int) -> some View {
    VStack(spacing: 10) {
      CropView(image: maker.photos[k], crop: $crop).frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack { Hint("Drag the corners around the item, with a little space around it."); Spacer(); Button("Cancel") { cropping = nil }.buttonStyle(SoftButton()); Button("Crop") { maker.photos[k] = PhotoItem.crop(maker.photos[k], to: crop); cropping = nil }.buttonStyle(PrimaryButton()) }
    }
  }
  private var questions: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Heading("Object name")
        TextField("Such as: Reading chair (optional)", text: $maker.name).textFieldStyle(.roundedBorder).font(.ui(13)).accessibilityLabel("Object name")
        Heading("Object description")
        TextField("What it is like, and anything the photos do not show (optional)", text: $maker.notes, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder).font(.ui(12.5)).accessibilityLabel("Object description")
        Heading("Object category")
        Picker("Object category", selection: $maker.kind) { ForEach(ObjectKind.allCases) { Text($0 == .other ? "Not sure, or something else" : $0.title).tag($0) } }.labelsHidden().font(.ui(12.5))
        Heading("Measurements")
        Hint("A photo cannot show real size. Fill in what you know and leave the rest empty; Claude works those out.")
        ForEach(maker.kind.fields) { f in
          if f.count {
            Stepper(value: Binding(get: { Int(maker.extra[f.key] ?? 0) }, set: { maker.extra[f.key] = Double($0) }), in: 0...30) {
              HStack { Text(f.label).foregroundStyle(Theme.muted); Spacer(); Text((maker.extra[f.key] ?? 0) > 0 ? "\(Int(maker.extra[f.key] ?? 0))" : "Not set").monospacedDigit() }.font(.system(size: 12, design: .rounded))
            }.accessibilityLabel(f.label)
          } else if let a = f.axis {
            LengthField(f.label, value: maker.measured[a], units: units, range: 0...12, live: true) { maker.measured[a] = $0 }
          } else {
            LengthField(f.label, value: maker.extra[f.key] ?? 0, units: units, range: 0...12, live: true) { maker.extra[f.key] = $0 }
          }
        }.id(maker.kind)
        Heading("How carefully")
        Picker("How carefully", selection: $maker.care) { Text("Quick").tag(Maker.Care.quick); Text("Careful").tag(Maker.Care.careful); if blender { Text("Detailed").tag(Maker.Care.detailed) } }.pickerStyle(.segmented).labelsHidden()
        Hint(maker.care == .quick ? "About a minute. Good for simple shapes." : maker.care == .careful ? "Two to five minutes. Claude compares its work with your photos up to three times." : "Four to eight minutes. Claude sculpts it in Blender for rounder, truer shapes, and checks it against your photos up to three times. Also works from a description alone.")
        if !blender {
          HStack(spacing: 8) { Hint("Detailed, for rounder and truer shapes, needs the free app Blender."); Button("Find Blender…", action: locateBlender).buttonStyle(SoftButton()) }
        }
        if !found {
          VStack(alignment: .leading, spacing: 8) {
            Label(ClaudeError.notInstalled.localizedDescription, systemImage: "exclamationmark.triangle").font(.ui(11.5)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
            Button("Show Nook where it is…", action: locate).buttonStyle(SoftButton())
          }
        }
        Hint("The photos are sent to Claude through the Claude Code on this Mac, using your own account and its usage limits.")
      }.padding(16)
    }
  }

  // MARK: Making and result

  private var stage: some View {
    VStack(spacing: 10) {
      if maker.phase == .ready, let v = maker.current { Turntable(asset: v.asset, vault: maker.vault, make: workspace.portrait, first: v.picture) }
      else { ZStack { RoundedRectangle(cornerRadius: 12).fill(Theme.card); if let i = maker.live { Image(decorative: i, scale: 1).resizable().scaledToFit().padding(10) } else if case .working = maker.phase { ProgressView() } else { Image(systemName: "cube.transparent").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.muted) } } }
      HStack(spacing: 8) {
        ForEach(Array(maker.photos.enumerated()), id: \.offset) { _, p in Image(decorative: p, scale: 1).resizable().scaledToFill().frame(width: 66, height: 66).clipShape(.rect(cornerRadius: 8)) }
        Spacer()
        if maker.phase == .ready, maker.versions.count > 1 {
          ForEach(maker.versions) { v in
            Button { maker.chosen = v.id } label: {
              VStack(spacing: 2) { if let i = v.picture { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(width: 50, height: 46) } else { Image(systemName: "cube").frame(width: 50, height: 46) }; Text(v.title).font(.ui(9.5)).foregroundStyle(Theme.muted).lineLimit(1).frame(width: 56) }
                .padding(3).background(Theme.card, in: .rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(v.id == maker.current?.id ? Theme.accent : .clear, lineWidth: 2)).contentShape(.rect)
            }.buttonStyle(.plain).help(v.title).accessibilityLabel("Version: \(v.title)").accessibilityAddTraits(v.id == maker.current?.id ? .isSelected : [])
          }
        }
      }
    }
  }
  private var working: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) { ProgressView().controlSize(.small); Text(maker.step).font(.ui(13.5, .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
      if let s = maker.started { TimelineView(.periodic(from: s, by: 1)) { c in let n = max(0, Int(c.date.timeIntervalSince(s))); Text("\(n / 60):\(String(format: "%02d", n % 60))").font(.ui(12)).monospacedDigit().foregroundStyle(Theme.muted) } }
      if !maker.note.isEmpty { Text(maker.note).font(.ui(12.5)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
      Hint("You can close this window and keep decorating. Nook carries on and tells you when it is ready.")
      Spacer()
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
  }
  @ViewBuilder private var result: some View {
    if let a = maker.current?.asset {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          if !maker.note.isEmpty { Text(maker.note).font(.ui(12.5)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
          if !maker.guessed.isEmpty { Hint("Guessed: \(maker.guessed)") }
          Heading("Ask for a change")
          if !maker.canAsk, !maker.editedByHand { Hint("Claude can only change items it made from photos or a description. This one can be edited by hand in Blender.") }
          else if maker.editedByHand { Hint("This version was edited by hand in Blender, so Claude cannot continue from it. Pick an earlier version below the picture to ask Claude for changes; your hand edits stay in this one.") }
          else {
            TextField("Such as: make the legs thinner and darker", text: $wish, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder).font(.ui(12.5)).onSubmit(ask)
            Button("Change it", action: ask).buttonStyle(SoftButton()).disabled(wish.trimmingCharacters(in: .whitespaces).isEmpty)
          }
          if blender {
            Heading("Change it yourself")
            HStack(spacing: 8) {
              Button { maker.openInBlender() } label: { Label("Open in Blender", systemImage: "cube.transparent") }.buttonStyle(SoftButton())
              if maker.handFile != nil { Button { if let p = workspace.portrait { maker.bringBack(p) } } label: { Label("Bring back", systemImage: "arrow.down.to.line") }.buttonStyle(SoftButton()).help("Use the file as you last saved it in Blender") }
            }
            Hint(maker.handFile == nil ? "Opens this version in Blender. Edit it there, save with Command-S, then come back here and press Bring back." : "Save in Blender with Command-S, then press Bring back. In Blender the front faces -Y, up is Z, and sizes are in meters. Colors and material names you change there come back too.")
          }
          Heading("Name and size")
          CommitField(label: "Name", value: a.name) { n in maker.name = n; maker.adjust { $0.name = n } }
          ForEach([(0, "Width"), (2, "Depth"), (1, "Height")], id: \.0) { k, t in
            LengthField(t, value: a.size[k], units: units, range: 0.005...12, live: true) { v in
              maker.adjust { x in if keep { x.size *= v / max(x.size[k], 1e-6) } else { x.size[k] = v }; x.minSize = x.size * 0.4; x.maxSize = x.size * 2.5 }
            }
          }
          Toggle("Keep proportions", isOn: $keep).toggleStyle(.checkbox).font(.ui(12))
          Picker("Type", selection: Binding(get: { a.category }, set: { c in maker.adjust { $0.category = c } })) { ForEach(AssetCategory.allCases, id: \.self) { Text($0.title).tag($0) } }.font(.ui(12))
          Picker("Goes on", selection: Binding(get: { a.support }, set: { s in maker.adjust { $0.support = s; $0.mountHeight = s == .wall ? max(0.1, 1.5 - $0.size.y / 2) : s == .ceiling ? max(0.2, 2.6 - $0.size.y) : 0 } })) { ForEach(Support.allCases, id: \.self) { Text($0.title).tag($0) } }.font(.ui(12))
          Hint("After placing it, change any color or material in the panel on the right.")
          if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad) }
        }.padding(16)
      }
    }
  }
  private func failed(_ t: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("It did not work", systemImage: "exclamationmark.triangle").font(.ui(13.5, .semibold)).foregroundStyle(Theme.ink)
      Text(t).font(.ui(12.5)).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      if ClaudeSession.find() == nil { Button("Show Nook where it is…", action: locate).buttonStyle(SoftButton()) }
      else if maker.care == .detailed, Blender.find() == nil { Button("Find Blender…", action: locateBlender).buttonStyle(SoftButton()) }
      Hint("Your photos are still here."); Spacer()
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
  }
  @ViewBuilder private var buttons: some View {
    switch maker.phase {
    case .empty:
      if !maker.photos.isEmpty { Button("Start over") { maker.reset() }.buttonStyle(SoftButton()) }
      Spacer(); Button("Make it", action: make).buttonStyle(PrimaryButton()).disabled(maker.photos.isEmpty && !described || !found || cropping != nil || workspace.portrait == nil)
    case .working: Button("Stop") { maker.stop() }.buttonStyle(SoftButton()); Spacer(); Button("Keep working in the background", action: close).buttonStyle(PrimaryButton())
    case .failed: Button("Start over") { maker.reset() }.buttonStyle(SoftButton()); Spacer(); Button("Try again", action: make).buttonStyle(PrimaryButton())
    case .ready:
      Button("Make something else") { maker.reset() }.buttonStyle(SoftButton()).help("Throws this one away unless you saved it")
      Spacer()
      Button(maker.origin == nil ? "Save to My Library" : "Save changes") { finish(place: false) }.buttonStyle(SoftButton())
      Button("Save and place") { finish(place: true) }.buttonStyle(PrimaryButton())
    }
  }

  // MARK: Actions

  private func make() { if let p = workspace.portrait { maker.make(p) } }
  private func ask() { if let p = workspace.portrait, !wish.trimmingCharacters(in: .whitespaces).isEmpty { maker.change(wish, p); wish = "" } }
  private func finish(place: Bool) {
    guard let a = maker.current?.asset else { return }
    do {
      let saved = try maker.origin.map { try library.replace($0, with: a, from: maker.vault) } ?? library.save(a, from: maker.vault)
      if place { CatalogActions.pick(saved, from: library.vault, session, workspace, library) } else { workspace.toast = "\(saved.name) saved to My Library" }
      maker.reset(); close()
    } catch { self.error = "Could not save it: \(error.localizedDescription)" }
  }
  private func choose() {
    let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.message = "Choose photos of one item"; p.prompt = "Add"; p.allowedContentTypes = UTTypeBox.pictures.map(\.type)
    if p.runModal() == .OK { p.urls.forEach(load) }
  }
  private func paste() {
    let d = ImageIntake.read(.general); guard !d.items.isEmpty else { error = "There is no picture to paste. Copy one first."; return }
    for i in d.items { switch i { case .file(let u): load(u); case .data(let x): load(x) } }
  }
  private func load(_ u: URL) { if let d = try? Data(contentsOf: u) { load(d) } else { error = "That picture could not be opened." } }
  private func load(_ d: Data) {
    Task {
      guard let i = await Task.detached(priority: .userInitiated, operation: { ImageLoader.load(d, maxPixels: 2400) }).value else { error = "That picture could not be opened. Try a JPG, PNG or HEIC."; return }
      guard maker.photos.count < Maker.maxPhotos else { error = "\(Maker.maxPhotos) photos is the most Nook sends."; return }
      error = nil; maker.add(i)
    }
  }
  private func locateBlender() {
    let p = NSOpenPanel(); p.message = "Choose the Blender app"; p.prompt = "Use this"; p.directoryURL = URL(filePath: "/Applications"); p.allowedContentTypes = [.application]
    if p.runModal() == .OK, let u = p.url { Blender.chosenPath = u.path; blender = Blender.find() != nil; if !blender { error = "That does not look like Blender." } }
  }
  private func locate() {
    let p = NSOpenPanel(); p.message = "Choose the claude program"; p.prompt = "Use this"; p.showsHiddenFiles = true
    if p.runModal() == .OK, let u = p.url { ClaudeSession.chosenPath = u.path; found = ClaudeSession.find() != nil }
  }
}

/// A picture of the asset that turns as you drag.
struct Turntable: View {
  let asset: Asset, vault: FileVault, make: (@MainActor (Asset, FileVault, Double, Double, Int, Bool) async -> CGImage?)?
  var first: CGImage?
  @State private var yaw = 32.0
  @State private var pitch = 18.0
  @State private var from: (Double, Double)?
  @State private var picture: CGImage?
  private struct Wanted: Equatable { var asset: Asset, yaw: Double, pitch: Double }
  @State private var drawing = false
  @State private var drawn: Wanted?
  private var wanted: Wanted { Wanted(asset: asset, yaw: yaw, pitch: pitch) }
  var body: some View {
    ZStack(alignment: .bottom) {
      RoundedRectangle(cornerRadius: 12).fill(Theme.card)
      if let i = picture ?? first { Image(decorative: i, scale: 1).resizable().scaledToFit().padding(10) }
      HStack {
        IconButton("Turn left", icon: "chevron.left") { yaw -= 30 }; Spacer(); Hint("Drag to turn it"); Spacer(); IconButton("Turn right", icon: "chevron.right") { yaw += 30 }
      }.padding(8)
    }
    .contentShape(.rect)
    .gesture(DragGesture(minimumDistance: 2).onChanged { d in let s = from ?? (yaw, pitch); from = s; yaw = s.0 - d.translation.width * 0.5; pitch = min(85, max(-30, s.1 + d.translation.height * 0.4)) }.onEnded { _ in from = nil })
    .task(id: wanted) { await draw() }
    .accessibilityElement(children: .contain).accessibilityLabel("Preview of \(asset.name)")
  }
  /// One picture at a time, always ending on the newest angle.
  private func draw() async {
    guard !drawing else { return }
    drawing = true; defer { drawing = false }
    while drawn != wanted { let w = wanted; let i = await Task { await make?(w.asset, vault, w.yaw, w.pitch, 900, true) }.value; if let i { picture = i }; drawn = w }
  }
}
