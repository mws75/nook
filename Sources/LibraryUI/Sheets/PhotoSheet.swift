import CatalogKit
import DesignCore
import InspirationKit
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

/// Photo, type, size, colours: a new piece of furniture.
struct PhotoSheet: View {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  var file: URL?, type: Asset?
  let close: () -> Void
  @State private var photo: CGImage?
  @State private var crop = PhotoItem.full
  @State private var colours: [RGB] = []
  @State private var base: Asset?
  @State private var name = ""
  @State private var size = Vec3(1, 1, 1)
  @State private var finishes: [String: Finish] = [:]
  @State private var openFinish: String?
  @State private var search = ""
  @State private var working = false
  @State private var error: String?
  @State private var sizeTyped = false
  private var units: UnitSystem { session.project.units }
  private var pictured: Bool { base.map(PhotoItem.isPictured) ?? false }

  var body: some View {
    SheetFrame(title: base.map { photo == nil ? "From a photo" : "From a photo: \($0.name.lowercased())" } ?? "From a photo", width: 860, height: 590, close: close) {
      if let photo { HStack(spacing: 0) { left(photo); Rectangle().fill(Theme.line).frame(width: 1); Group { if base == nil { types } else { details } }.frame(width: 380) } }
      else { chooser }
    } buttons: {
      if photo != nil { Button("Choose another photo…", action: choose).buttonStyle(SoftButton()) }
      if base != nil { Button("Change type") { base = nil }.buttonStyle(SoftButton()) }
      Spacer()
      if base != nil {
        Button("Place now") { finish(save: false, place: true) }.buttonStyle(SoftButton()).disabled(working).help("Use it in this project only")
        Button("Save to library") { finish(save: true, place: false) }.buttonStyle(SoftButton()).disabled(working)
        Button("Save and place") { finish(save: true, place: true) }.buttonStyle(PrimaryButton()).disabled(working)
      }
    }
    .task {
      guard let file, photo == nil else { return }
      if let d = try? Data(contentsOf: file) { load(d) } else { error = "That picture could not be opened." }
      if let type { pick(type) }
    }
    .dropDestination(for: URL.self) { u, _ in guard let f = u.first, f.isFileURL, let d = try? Data(contentsOf: f) else { return false }; load(d); return true }
  }

  private var chooser: some View {
    VStack(spacing: 14) {
      Empty(icon: "photo.badge.plus", title: "Drop a photo here", text: "A shop picture or your own photo of one thing works best. You choose what it is and type its size. A photo cannot show real size by itself.")
      HStack(spacing: 10) {
        Button("Choose a photo…", action: choose).buttonStyle(PrimaryButton())
        Button("Paste") { paste() }.buttonStyle(SoftButton()).help("Use the picture you copied")
      }
      if let error { Text(error).font(.ui(12.5)).foregroundStyle(Theme.bad) }
    }
  }
  private func left(_ photo: CGImage) -> some View {
    VStack(spacing: 10) {
      CropView(image: photo, crop: $crop).frame(maxWidth: .infinity, maxHeight: .infinity)
      Hint(pictured ? "Drag the corners so only the \(base?.category == .rugs ? "rug" : "picture") is inside." : "Drag the corners around the item for better colors.")
    }
    .padding(16)
    .task(id: crop) {
      // Waits for the corners to settle before reading colours again.
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      let found = await PhotoItem.colours(PhotoItem.crop(photo, to: crop), wholePicture: pictured)
      guard !Task.isCancelled else { return }
      colours = found
      if let base { finishes = PhotoItem.finishes(base, colours: found); matchShape() }
    }
  }
  private var types: some View {
    let all = search.trimmingCharacters(in: .whitespaces).isEmpty ? BuiltInCatalog.assets : BuiltInCatalog.search(search, in: BuiltInCatalog.assets)
    return VStack(alignment: .leading, spacing: 10) {
      Text("What is it?").font(Theme.title(15)).foregroundStyle(Theme.ink)
      TextField("Search, such as sofa or lamp", text: $search).textFieldStyle(.roundedBorder).font(.ui(12.5))
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          ForEach(AssetCategory.allCases, id: \.self) { c in
            let group = all.filter { $0.category == c }
            if !group.isEmpty {
              Text(c.title).font(.ui(11, .semibold)).foregroundStyle(Theme.muted).padding(.top, 8)
              ForEach(group) { a in
                Button { pick(a) } label: {
                  HStack(spacing: 10) {
                    AssetThumb(asset: a, vault: library.vault, make: workspace.thumbnail, pixels: 256).frame(width: 46, height: 38)
                    Text(a.name).font(.ui(12.5, .medium)).foregroundStyle(Theme.ink); Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Theme.muted)
                  }.padding(.horizontal, 8).padding(.vertical, 4).background(Theme.card, in: .rect(cornerRadius: 8)).contentShape(.rect)
                }.buttonStyle(.plain)
              }
            }
          }
          if all.isEmpty { Hint("Nothing matches. Try a simpler word.") }
        }
      }
    }.padding(16)
  }
  @ViewBuilder private var details: some View {
    if let base {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Group {
            if pictured, let photo {
              Image(decorative: PhotoItem.crop(photo, to: crop), scale: 1).resizable().aspectRatio(size.x / max(base.category == .rugs ? size.z : size.y, 0.01), contentMode: .fit)
                .padding(base.category == .rugs ? 0 : 5).background(Color(base.finishes["body"]?.color ?? RGB("#6B4A34"))).shadow(color: .black.opacity(0.25), radius: 4, y: 2).padding(12)
            } else { AssetThumb(asset: draft(base, picture: nil), vault: session.vault, make: workspace.thumbnail, pixels: 400) }
          }.frame(maxWidth: .infinity).frame(height: 150).background(Theme.card, in: .rect(cornerRadius: 10))
          TextField("Name", text: $name).textFieldStyle(.roundedBorder).font(.ui(13))
          Heading("Real size")
          ForEach(pictured ? [(0, "Width"), (base.category == .rugs ? 2 : 1, base.category == .rugs ? "Length" : "Height")] : [(0, "Width"), (2, "Depth"), (1, "Height")], id: \.0) { a, t in
            LengthField(t, value: size[a], units: units, range: 0.01...12, live: true) { v in sizeTyped = true; size[a] = v; if pictured { matchOther(a) } }
          }
          if sizeTyped, unusual(base) { Label("That is an unusual size for a \(base.name.lowercased()). Nook will use it as typed.", systemImage: "info.circle").font(.ui(11.5)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
          if !pictured {
            Heading("Colors from the photo")
            if colours.isEmpty { Hint("Reading the photo…") }
            ForEach(Channels.ordered(base), id: \.self) { c in
              if let f = finishes[c] {
                FinishEditor(title: Channels.title(c, base), finish: f, kinds: MaterialKind.allCases, palette: Palette(name: "Photo", swatches: colours.map { Swatch(color: $0) }), library: library, vault: session.vault, open: $openFinish, apply: { finishes[c] = $0 }, units: units)
              }
            }
          }
          if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad) }
        }.padding(16)
      }
    }
  }
  private func unusual(_ b: Asset) -> Bool { (0..<3).contains { size[$0] < b.minSize[$0] * 0.95 || size[$0] > b.maxSize[$0] * 1.05 } }
  private func draft(_ b: Asset, picture: String?) -> Asset {
    PhotoItem.make(b, name: name.trimmingCharacters(in: .whitespaces).isEmpty ? b.name : name.trimmingCharacters(in: .whitespaces), size: size, finishes: finishes, picture: picture)
  }
  private func pick(_ a: Asset) {
    base = a; name = "My \(a.name.lowercased())"; size = a.size; sizeTyped = false; openFinish = nil
    finishes = PhotoItem.finishes(a, colours: colours); matchShape()
  }
  /// Art and rugs take the photo's shape so it is not stretched. The width is kept.
  private func matchShape() { if pictured, !sizeTyped { matchOther(0) } }
  private func matchOther(_ changed: Int) {
    guard let photo, let base else { return }
    let ratio = crop.height * Double(photo.height) / max(crop.width * Double(photo.width), 1), other = base.category == .rugs ? 2 : 1
    if changed == 0 { size[other] = size.x * ratio } else { size.x = size[other] / max(ratio, 1e-6) }
  }
  private func choose() { if let u = Panels.open(UTTypeBox.pictures, message: "Choose a photo of the item"), let d = try? Data(contentsOf: u) { load(d) } }
  private func paste() {
    let p = NSPasteboard.general
    if let u = (p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, let d = try? Data(contentsOf: u) { load(d) }
    else if let d = p.data(forType: .png) ?? p.data(forType: .tiff) { load(d) } else { error = "There is no picture to paste. Copy one first." }
  }
  private func load(_ d: Data) {
    Task {
      guard let i = await Task.detached(priority: .userInitiated, operation: { ImageLoader.load(d, maxPixels: 2000) }).value else { error = "That picture could not be opened. Try a JPG or PNG."; return }
      error = nil; colours = []; crop = PhotoItem.full; photo = i
    }
  }
  private func finish(save: Bool, place: Bool) {
    guard let base, let photo else { return }
    working = true
    let region = crop, needsPicture = pictured
    Task {
      defer { working = false }
      do {
        let vault = save ? library.vault : session.vault
        var file: String?
        if needsPicture {
          guard let d = await Task.detached(priority: .userInitiated, operation: { PhotoItem.jpeg(PhotoItem.crop(photo, to: region)) }).value else { error = "The photo could not be prepared."; return }
          file = try vault.add(d, ext: "jpg")
        } else if save { try session.vault.copy(finishes.values.compactMap(\.image), to: vault) }
        let a = draft(base, picture: file)
        if save { library.edit { $0.assets.append(a) } }
        if place { CatalogActions.pick(a, from: vault, session, workspace, library) } else { workspace.toast = "\(a.name) saved to My Library" }
        close()
      } catch { self.error = "Could not save it: \(error.localizedDescription)" }
    }
  }
}

/// Photo with a crop box dragged by its corners.
struct CropView: View {
  let image: CGImage
  @Binding var crop: CGRect
  @State private var start: CGRect?
  var body: some View {
    GeometryReader { g in
      let s = min(g.size.width / Double(image.width), g.size.height / Double(image.height)), w = Double(image.width) * s, h = Double(image.height) * s
      let box = CGRect(x: crop.minX * w, y: crop.minY * h, width: crop.width * w, height: crop.height * h)
      ZStack(alignment: .topLeading) {
        Image(decorative: image, scale: 1).resizable().frame(width: w, height: h).clipShape(.rect(cornerRadius: 6))
        Path { p in p.addRect(CGRect(x: 0, y: 0, width: w, height: h)); p.addRect(box) }.fill(.black.opacity(0.45), style: FillStyle(eoFill: true)).allowsHitTesting(false)
        Rectangle().strokeBorder(.white, lineWidth: 1.5).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY).allowsHitTesting(false)
        ForEach(0..<4, id: \.self) { k in
          let right = k % 2 == 1, bottom = k > 1
          Circle().fill(.white).overlay(Circle().strokeBorder(Theme.accent, lineWidth: 3)).frame(width: 16, height: 16).padding(8).contentShape(.circle)
            .offset(x: (right ? box.maxX : box.minX) - 16, y: (bottom ? box.maxY : box.minY) - 16)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("crop")).onChanged { d in
              let b = start ?? crop; start = b
              let x = min(1, max(0, (right ? b.maxX : b.minX) + d.translation.width / w)), y = min(1, max(0, (bottom ? b.maxY : b.minY) + d.translation.height / h))
              let x0 = right ? b.minX : min(x, b.maxX - 0.05), x1 = right ? max(x, b.minX + 0.05) : b.maxX
              let y0 = bottom ? b.minY : min(y, b.maxY - 0.05), y1 = bottom ? max(y, b.minY + 0.05) : b.maxY
              crop = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            }.onEnded { _ in start = nil })
            .accessibilityLabel("Crop corner")
        }
      }
      .frame(width: w, height: h).coordinateSpace(.named("crop")).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}
