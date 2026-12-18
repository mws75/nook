#if NOOK_DRIVER
import AppKit

/// Lets a test script operate the running app in builds made with NOOK_DRIVER=1 (never in normal builds): set NOOK_DRIVE to a file and append commands to it.
/// Events go straight to Nook's own window, so the real pointer never moves. Points are from the window's top left.
@MainActor final class Driver {
  static var running: Driver?
  private let file: URL
  private var done = 0, number = 0
  static func startIfAsked() {
    guard let p = ProcessInfo.processInfo.environment["NOOK_DRIVE"] else { return }
    let d = Driver(URL(filePath: p)); running = d
    Task { await d.loop() }
  }
  /// Keeps macOS from napping the app while nobody can see it.
  private let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Test run")
  private init(_ f: URL) { file = f }
  private func loop() async {
    while !Task.isCancelled {
      let lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
      while done < lines.count { let l = lines[done]; await run(l); done += 1; print("did \(done) \(l)"); fflush(stdout) }
      try? await Task.sleep(for: .milliseconds(80))
    }
  }
  private var window: NSWindow? { NSApp.windows.filter { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }.first }
  private var target: NSWindow? { window?.attachedSheet ?? window }
  private func run(_ line: String) async {
    print("window \(target.map { "\($0.className) \($0.frame) key \($0.isKeyWindow)" } ?? "none") of \(NSApp.windows.count)")
    let w = line.split(separator: " ", maxSplits: 1).map(String.init), n = w.count > 1 ? w[1].split(separator: " ").compactMap { Double($0) } : []
    switch w[0] {
    case "click" where n.count == 2: await press(n[0], n[1], 1)
    case "double" where n.count == 2: await press(n[0], n[1], 1); await press(n[0], n[1], 2)
    // Presses whatever accessible control is there, as VoiceOver would. SwiftUI buttons ignore synthetic clicks while the app is in the background.
    case "press" where n.count == 2:
      guard let t = target else { return }
      var e = t.accessibilityHitTest(t.convertPoint(toScreen: point(n[0], n[1], t))) as AnyObject?
      while let x = e as? NSAccessibilityProtocol {
        let label = "\(x.accessibilityRole()?.rawValue ?? "?") \(x.accessibilityLabel() ?? x.accessibilityTitle() ?? "")"
        if x.accessibilityPerformPress() { print("pressed \(label)"); break }
        print("passed \(label)"); e = x.accessibilityParent() as AnyObject?
      }
    case "move" where n.count == 2: mouse(.mouseMoved, n[0], n[1])
    case "drag" where n.count == 4:
      mouse(.leftMouseDown, n[0], n[1]); await pause(60)
      for i in 1...20 { let t = Double(i) / 20; mouse(.leftMouseDragged, n[0] + (n[2] - n[0]) * t, n[1] + (n[3] - n[1]) * t); await pause(16) }
      await pause(120); mouse(.leftMouseUp, n[2], n[3])
    case "scroll" where n.count == 4:
      guard let t = target, let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(n[3]), wheel2: Int32(n[2]), wheel3: 0) else { return }
      let p = t.convertPoint(toScreen: point(n[0], n[1], t)); c.location = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
      if let e = NSEvent(cgEvent: c) { t.contentView?.hitTest(point(n[0], n[1], t))?.scrollWheel(with: e) }
    case "type" where w.count > 1: for c in w[1] { key(String(c), 0, []); await pause(15) }
    case "key" where w.count > 1:
      let parts = w[1].split(separator: "+").map(String.init), k = parts.last ?? ""
      var f: NSEvent.ModifierFlags = []
      if parts.contains("cmd") { f.insert(.command) }; if parts.contains("shift") { f.insert(.shift) }; if parts.contains("opt") { f.insert(.option) }
      let special: [String: (String, UInt16)] = ["return": ("\r", 36), "esc": ("\u{1b}", 53), "delete": ("\u{7f}", 51), "tab": ("\t", 48)]
      key(special[k]?.0 ?? k, special[k]?.1 ?? 0, f)
    case "size" where n.count == 2: window?.setContentSize(NSSize(width: n[0], height: n[1]))
    // drop x y file|file: the same calls AppKit makes when files are dragged in from Finder.
    case "drop" where w.count > 1:
      let parts = w[1].split(separator: " ", maxSplits: 2).map(String.init)
      guard parts.count == 3, let t = target, let x = Double(parts[0]), let y = Double(parts[1]) else { return }
      let b = NSPasteboard(name: .init("nook-driver-\(UUID())"))
      b.writeObjects(parts[2].split(separator: "|").map { NSURL(fileURLWithPath: String($0)) })
      let info = FakeDrag(t, point(x, y, t), b)
      func find(_ v: NSView) -> NSView? {
        guard !v.isHidden, v.convert(v.bounds, to: nil).contains(info.draggingLocation) else { return nil }
        for s in v.subviews.reversed() { if let f = find(s) { return f } }
        return b.availableType(from: v.registeredDraggedTypes) == nil ? nil : v
      }
      guard let v = t.contentView?.superview.flatMap(find) else { print("nothing takes a drop there"); break }
      // NSView's own versions expect AppKit's private drag object.
      func own(_ m: Selector) -> Bool { v.method(for: m) != NSView.instanceMethod(for: m) }
      let op = v.draggingEntered(info); if own(#selector(NSView.draggingUpdated(_:))) { _ = v.draggingUpdated(info) }; await pause(100)
      if !op.isEmpty, !own(#selector(NSView.prepareForDragOperation(_:))) || v.prepareForDragOperation(info) { print("dropped \(v.performDragOperation(info))"); if own(#selector(NSView.concludeDragOperation(_:))) { v.concludeDragOperation(info) } } else { print("refused \(op)"); v.draggingExited(info) }
      if own(#selector(NSView.draggingEnded(_:))) { v.draggingEnded(info) }
    // The app drawing its own window to a file. The live 3D layer stays blank.
    case "shot" where w.count > 1:
      for (k, x) in ([window, window?.attachedSheet].compactMap { $0 } + NSApp.windows.filter { $0 is NSPanel && $0.isVisible }).enumerated() {
        guard let v = x.contentView?.superview ?? x.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
        v.cacheDisplay(in: v.bounds, to: r)
        // Some screens only draw through their layers.
        if let l = v.layer, let c = NSGraphicsContext(bitmapImageRep: r), w[1].hasSuffix("-layers") { c.cgContext.scaleBy(x: 1, y: 1); l.render(in: c.cgContext); c.flushGraphics() }
        try? r.representation(using: .jpeg, properties: [.compressionFactor: 0.85])?.write(to: URL(filePath: k == 0 ? "\(w[1]).jpg" : "\(w[1])-\(k).jpg"))
      }
    // pressname label: presses the first control whose label starts with it.
    case "pressname" where w.count > 1:
      // SwiftUI's elements answer these messages without declaring the protocol.
      NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
      func ask(_ o: NSObject, _ m: String) -> Any? { o.responds(to: Selector(m)) ? o.perform(Selector(m))?.takeUnretainedValue() : nil }
      var seen: [String] = []
      func find(_ o: NSObject, _ depth: Int) -> NSObject? {
        guard depth < 80 else { return nil }
        for m in ["accessibilityLabel", "accessibilityTitle"] { if let l = ask(o, m) as? String, !l.isEmpty { seen.append(l); if l.hasPrefix(w[1]), "\(ask(o, "accessibilityRole") ?? "")" != "AXStaticText" { return o } } }
        for c in ask(o, "accessibilityChildren") as? [NSObject] ?? [] { if let f = find(c, depth + 1) { return f } }
        return nil
      }
      var hit: NSObject?
      for x in [target].compactMap({ $0 }) + NSApp.windows.filter({ $0 is NSPanel && $0.isVisible }) where hit == nil { hit = find(x, 0) }
      if let hit { typealias Press = @convention(c) (NSObject, Selector) -> Bool; let m = Selector(("accessibilityPerformPress")); print("press \(w[1]): \(unsafeBitCast(hit.method(for: m), to: Press.self)(hit, m))") }
      else { print("no \(w[1]) among \(seen.prefix(60))") }
    case "wait": await pause(Int(n.first ?? 500))
    default: print("unknown \(line)")
    }
    await pause(120)
  }
  private func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
  private func point(_ x: Double, _ y: Double, _ w: NSWindow) -> NSPoint { NSPoint(x: x, y: w.frame.height - y) }
  /// For AppKit controls the release is queued first, because they track the mouse in their own loop.
  private func press(_ x: Double, _ y: Double, _ count: Int) async {
    mouse(.mouseMoved, x, y); await pause(30)
    guard let w = target else { return }
    let hit = w.contentView?.superview?.hitTest(point(x, y, w))
    if hit is NSControl {
      if let up = event(.leftMouseUp, x, y, count) { NSApp.postEvent(up, atStart: false) }
      mouse(.leftMouseDown, x, y, count); await pause(50)
    } else { mouse(.leftMouseDown, x, y, count); await pause(60); mouse(.leftMouseUp, x, y, count) }
    print("hit \(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
  }
  private func event(_ t: NSEvent.EventType, _ x: Double, _ y: Double, _ count: Int) -> NSEvent? {
    guard let w = target else { return nil }
    number += 1
    return NSEvent.mouseEvent(with: t, location: point(x, y, w), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: number, clickCount: count, pressure: t == .leftMouseUp ? 0 : 1)
  }
  /// Straight to the window: the app need not be in front.
  private func mouse(_ t: NSEvent.EventType, _ x: Double, _ y: Double, _ count: Int = 1) {
    guard let w = target, let e = event(t, x, y, count) else { return }
    if !w.isKeyWindow { w.becomeKey() }
    w.sendEvent(e)
  }
  private func key(_ s: String, _ code: UInt16, _ f: NSEvent.ModifierFlags) {
    guard let w = target else { return }
    for t in [NSEvent.EventType.keyDown, .keyUp] {
      guard let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) else { continue }
      if t == .keyDown, f.contains(.command), w.performKeyEquivalent(with: e) || NSApp.mainMenu?.performKeyEquivalent(with: e) == true { return }
      w.sendEvent(e)
    }
  }
}
@MainActor private final class FakeDrag: NSObject, @preconcurrency NSDraggingInfo {
  let draggingDestinationWindow: NSWindow?, draggingLocation: NSPoint, draggingPasteboard: NSPasteboard
  @MainActor init(_ w: NSWindow, _ p: NSPoint, _ b: NSPasteboard) { draggingDestinationWindow = w; draggingLocation = p; draggingPasteboard = b }
  var draggingSourceOperationMask: NSDragOperation { .copy }
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 1 }
  func slideDraggedImage(to p: NSPoint) {}
  var draggingFormation: NSDraggingFormation = .default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }
  func resetSpringLoading() {}
}
#endif
