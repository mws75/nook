import AppKit
import DesignCore
import InspirationKit
import NookTheme
import SwiftUI

extension Font {
  static func ui(_ size: CGFloat = 12, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

extension ColorRole {
  var title: String { switch self { case .walls: "Walls"; case .floor: "Floor and wood"; case .largeFurniture: "Large furniture"; case .accent: "Accent"; case .secondAccent: "Second accent" } }
  var hint: String {
    switch self {
    case .walls: "The biggest surface. Light colors feel calmer."
    case .floor: "Floors, table tops and shelves."
    case .largeFurniture: "Sofas and beds."
    case .accent: "Cushions, vases and one chair."
    case .secondAccent: "A few small pieces and the rug."
    }
  }
}
extension DesignStyle {
  var title: String { switch self { case .midCentury: "Mid-century"; default: rawValue.capitalized } }
}

struct IconButton: View {
  let label: String, icon: String
  var overImage = false
  let action: () -> Void
  @State private var hover = false
  init(_ label: String, icon: String, overImage: Bool = false, action: @escaping () -> Void) { self.label = label; self.icon = icon; self.overImage = overImage; self.action = action }
  var body: some View {
    Button(action: action) { IconFace(icon: icon, overImage: overImage, hover: hover) }
      .buttonStyle(.plain).help(label).accessibilityLabel(label).onHover { hover = $0 }
  }
}
struct IconFace: View {
  let icon: String, overImage: Bool, hover: Bool
  var body: some View {
    Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(overImage ? .white : Theme.ink).frame(width: 28, height: 28)
      .background(overImage ? Color.black.opacity(hover ? 0.75 : 0.5) : hover ? Theme.line.opacity(0.7) : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
  }
}

/// Decoded pictures, made off the main thread and kept while there is memory.
@MainActor final class PictureCache {
  static let shared = PictureCache()
  private let store = NSCache<NSString, CGImage>()
  init() { store.totalCostLimit = 400_000_000 }
  private func key(_ f: String, _ v: FileVault, _ px: Int) -> NSString { "\(v.url(f).path)@\(px)" as NSString }
  func ready(_ f: String, _ v: FileVault, _ px: Int) -> CGImage? { store.object(forKey: key(f, v, px)) }
  func load(_ f: String, _ v: FileVault, _ px: Int) async -> CGImage? {
    if let i = ready(f, v, px) { return i }
    let image = await Task.detached(priority: .userInitiated) { v.data(f).flatMap { ImageLoader.load($0, maxPixels: px) } }.value
    if let image { store.setObject(image, forKey: key(f, v, px), cost: image.bytesPerRow * image.height) }
    return image
  }
}

struct Picture: View {
  let file: String, vault: FileVault, pixels: Int
  var fit = false
  @State private var image: CGImage?
  @State private var failed = false
  var body: some View {
    ZStack {
      if let i = image ?? PictureCache.shared.ready(file, vault, pixels) {
        Image(decorative: i, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: fit ? .fit : .fill)
      } else if failed {
        VStack(spacing: 6) { Image(systemName: "photo.badge.exclamationmark"); Text("Picture missing").font(.ui(11)) }.foregroundStyle(Theme.muted)
      } else { Theme.card }
    }
    .task(id: file) {
      image = await PictureCache.shared.load(file, vault, pixels)
      if !Task.isCancelled { failed = image == nil }
    }
  }
}
