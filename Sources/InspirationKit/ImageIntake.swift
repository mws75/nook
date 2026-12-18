import AppKit
import DesignCore
import Foundation
import UniformTypeIdentifiers

/// What a drop, paste or file import contains.
public struct ImageDrop: Sendable {
  public enum Item: Sendable { case file(URL), data(Data) }
  public var items: [Item] = []
  /// Web page the picture came from, or a link dropped on its own.
  public var link: String?
  public init(items: [Item] = [], link: String? = nil) { self.items = items; self.link = link }
  public var isEmpty: Bool { items.isEmpty && link == nil }
}

/// A picture ready to store in a project.
public struct ReadyImage: Sendable {
  public var data: Data, ext: String, pixelSize: Vec2
}

public enum ImageIntake {
  public static let fileTypes: [UTType] = [.png, .jpeg, .heic, .heif, .webP, .tiff, .gif, .bmp, .pdf]
  private static let imageTypes = [UTType.png, .jpeg, .heic, .webP, .gif, .tiff].map { NSPasteboard.PasteboardType($0.identifier) }
  private static let sourcePage = NSPasteboard.PasteboardType("org.chromium.source-url")
  /// Types to accept in a drop, besides file promises.
  public static let dropTypes = [.fileURL, .URL, .html, .string, sourcePage] + imageTypes

  /// Reads files, picture data and links. File promises are handled by the drop view, since they arrive later.
  public static func read(_ p: NSPasteboard) -> ImageDrop {
    var out = ImageDrop()
    let urls = (p.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
    let text = (p.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    out.link = [p.string(forType: sourcePage), urls.first { !$0.isFileURL }?.absoluteString, text].compactMap { $0.flatMap(webLink) }.first
    out.items = urls.filter(\.isFileURL).map { .file($0) }
    if out.items.isEmpty {
      // One picture per pasteboard item, in the best format offered.
      out.items = (p.pasteboardItems ?? []).compactMap { item in imageTypes.lazy.compactMap { item.data(forType: $0) }.first.map { .data($0) } }
    }
    if out.items.isEmpty, let html = p.string(forType: .html), let d = embeddedImage(html) { out.items = [.data(d)] }
    if out.items.isEmpty, let d = embeddedImage(text) { out.items = [.data(d)] }
    return out
  }

  /// A safe http link, or nil.
  public static func webLink(_ s: String) -> String? {
    guard s.count < 4000, !s.contains(where: \.isWhitespace), let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host() != nil else { return nil }
    return s
  }

  /// Small pictures are sometimes written straight into the page as text.
  private static func embeddedImage(_ html: String) -> Data? {
    guard let r = html.range(of: #"data:image/[a-z+]+;base64,[A-Za-z0-9+/=]+"#, options: .regularExpression), let comma = html[r].firstIndex(of: ",") else { return nil }
    return Data(base64Encoded: String(html[r][html.index(after: comma)...]))
  }

  /// Nil when the item is not a picture. Large or unusual files are stored as JPEG, or PNG when they have transparency.
  public static func prepare(_ item: ImageDrop.Item) -> ReadyImage? {
    let data: Data
    switch item {
    case .data(let d): data = d
    case .file(let u):
      let opened = u.startAccessingSecurityScopedResource()
      defer { if opened { u.stopAccessingSecurityScopedResource() } }
      guard let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }
      data = d
    }
    guard let ext = ImageLoader.fileExtension(data), let image = ImageLoader.load(data, maxPixels: 2600) else { return nil }
    let size = Vec2(Double(image.width), Double(image.height))
    if ["png", "jpeg", "jpg", "heic", "webp"].contains(ext), data.count < 4_000_000 { return ReadyImage(data: data, ext: ext == "jpeg" ? "jpg" : ext, pixelSize: size) }
    let clear = ext != "pdf" && ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    guard let d = clear ? ImageLoader.png(image) : ImageLoader.jpeg(image) else { return nil }
    return ReadyImage(data: d, ext: clear ? "png" : "jpg", pixelSize: size)
  }
}
