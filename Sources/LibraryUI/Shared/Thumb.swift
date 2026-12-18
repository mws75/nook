import DesignCore
import NookTheme
import SwiftUI
import UniformTypeIdentifiers

struct UTTypeBox { var type: UTType
  static let pictures = [UTType.png, .jpeg, .heic, .webP, .tiff].map(UTTypeBox.init)
  static let plans = pictures + [UTTypeBox(type: .pdf)]
  static let projects = UTType(filenameExtension: ProjectFile.ext, conformingTo: .package).map { [UTTypeBox(type: $0)] } ?? []
}

/// Pictures already drawn, so cards reappear at once while scrolling.
@MainActor enum ThumbCache {
  final class Key: NSObject {
    let asset: Asset, vault: FileVault, pixels: Int
    init(_ a: Asset, _ v: FileVault, _ p: Int) { var b = a; b.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)); b.name = ""; b.price = nil; b.link = nil; b.notes = ""; asset = b; vault = v; pixels = p }
    override var hash: Int { var h = Hasher(); h.combine(asset); h.combine(vault); h.combine(pixels); return h.finalize() }
    override func isEqual(_ o: Any?) -> Bool { (o as? Key).map { $0.asset == asset && $0.vault == vault && $0.pixels == pixels } ?? false }
  }
  static let images: NSCache<Key, CGImage> = { let c = NSCache<Key, CGImage>(); c.countLimit = 400; return c }()
}

/// Picture of an asset, or its category symbol until one is ready.
struct AssetThumb: View {
  let asset: Asset, vault: FileVault, make: Thumbnailer?
  var pixels = 256
  @State private var image: CGImage?
  private struct ID: Hashable { var asset: Asset, vault: FileVault }
  var body: some View {
    ZStack {
      if let i = image ?? ThumbCache.images.object(forKey: .init(asset, vault, pixels)) { Image(decorative: i, scale: 2).resizable().scaledToFit() }
      else { Image(systemName: asset.category.icon).font(.system(size: 26, weight: .light)).foregroundStyle(Theme.muted.opacity(0.7)) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .task(id: ID(asset: asset, vault: vault)) {
      let key = ThumbCache.Key(asset, vault, pixels)
      if let hit = ThumbCache.images.object(forKey: key) { image = hit; return }
      // Cards flung past are gone before this ends, so nothing is drawn for them. It also settles size sliders.
      try? await Task.sleep(for: .milliseconds(80))
      guard !Task.isCancelled, let i = await make?(asset, vault, pixels) else { return }
      ThumbCache.images.setObject(i, forKey: key)
      if !Task.isCancelled { image = i }
    }
    .accessibilityHidden(true)
  }
}
