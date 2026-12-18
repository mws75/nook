import AppKit
import InspirationKit
import SwiftUI

/// Wraps content in a view that accepts files, pictures, links and promised files from other apps, and the Paste command.
/// AppKit because browsers hand pictures over as file promises.
struct DropArea<Content: View>: NSViewRepresentable {
  @Binding var targeted: Bool
  let receive: @MainActor (ImageDrop) -> Void
  @ViewBuilder let content: Content

  func makeNSView(context: Context) -> DropView { DropView(content: AnyView(content)) }
  func updateNSView(_ v: DropView, context: Context) {
    v.host.rootView = AnyView(content)
    v.receive = receive
    v.targeted = { if targeted != $0 { targeted = $0 } }
  }
}

final class DropView: NSView, NSMenuItemValidation {
  let host: NSHostingView<AnyView>
  var receive: @MainActor (ImageDrop) -> Void = { _ in }
  var targeted: (Bool) -> Void = { _ in }
  private let queue: OperationQueue = { let q = OperationQueue(); q.qualityOfService = .userInitiated; return q }()

  init(content: AnyView) {
    host = NSHostingView(rootView: content)
    super.init(frame: .zero)
    host.sizingOptions = []
    host.frame = bounds; host.autoresizingMask = [.width, .height]
    addSubview(host)
    registerForDraggedTypes(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } + ImageIntake.dropTypes)
  }
  required init?(coder: NSCoder) { nil }

  override var acceptsFirstResponder: Bool { true }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    // So Paste works without clicking first.
    DispatchQueue.main.async { [weak self] in if let self, let w = self.window, !(w.firstResponder is NSTextView) { w.makeFirstResponder(self) } }
  }
  @objc func paste(_ sender: Any?) {
    let d = ImageIntake.read(.general)
    if !d.isEmpty { receive(d) }
  }
  func validateMenuItem(_ item: NSMenuItem) -> Bool { item.action != #selector(paste(_:)) || !ImageIntake.read(.general).isEmpty }

  override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
    let p = info.draggingPasteboard, ok = p.canReadObject(forClasses: [NSFilePromiseReceiver.self, NSURL.self]) || !ImageIntake.read(p).isEmpty
    targeted(ok)
    return ok ? .copy : []
  }
  override func draggingExited(_ info: NSDraggingInfo?) { targeted(false) }
  override func draggingEnded(_ info: NSDraggingInfo) { targeted(false) }
  override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
    targeted(false)
    return accept(info.draggingPasteboard)
  }

  func accept(_ p: NSPasteboard) -> Bool {
    let direct = ImageIntake.read(p)
    let promises = direct.items.isEmpty ? (p.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? [] : []
    guard !promises.isEmpty else {
      if direct.isEmpty { return false }
      receive(direct)
      return true
    }
    let folder = FileManager.default.temporaryDirectory.appending(path: "nook-drop-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let link = direct.link, receive = receive
    let files = PromisedFiles(expecting: promises.count) { urls in
      // Read into memory, so the temporary copies can go.
      let items = urls.compactMap { try? Data(contentsOf: $0) }.map { ImageDrop.Item.data($0) }
      try? FileManager.default.removeItem(at: folder)
      Task { @MainActor in receive(ImageDrop(items: items, link: link)) }
    }
    // Must be asked for before this method returns.
    for promise in promises { promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in files.add(error == nil ? url : nil) } }
    // Some apps never deliver.
    DispatchQueue.global().asyncAfter(deadline: .now() + 30) { files.finish() }
    return true
  }
}

/// Gathers promised files until all have arrived or time runs out.
private final class PromisedFiles: @unchecked Sendable {
  private let lock = NSLock()
  private var left: Int, urls: [URL] = [], done: (@Sendable ([URL]) -> Void)?
  init(expecting n: Int, done: @escaping @Sendable ([URL]) -> Void) { left = n; self.done = done }
  func add(_ u: URL?) {
    let last = lock.withLock { if let u { urls.append(u) }; left -= 1; return left <= 0 }
    if last { finish() }
  }
  func finish() {
    let (call, all) = lock.withLock { let c = done; done = nil; return (c, urls) }
    call?(all)
  }
}
