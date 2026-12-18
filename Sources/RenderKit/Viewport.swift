import AppKit
import DesignCore
import Metal
import QuartzCore
import RealityKit

/// The 3D view: draws into its own Metal layer only when something changed, and passes input to the controller.
public final class ViewportView: NSView {
  public let controller: StudioController
  private let metal = CAMetalLayer()
  private var renderer: RealityRenderer?, eye = Entity()
  private var link: CADisplayLink?
  private var dirty = 0, inFlight = 0, last = 0.0
  /// Asks for a picture of the next frame, for checks.
  private var capture: ((CGImage?) -> Void)?
  private var finished: (() -> Void)?
  private var rightStart: CGPoint?, rightMoved = false
  private var look: (environment: ObjectIdentifier?, ambient: Float, page: CGColor)?
  /// Frames drawn since launch, and milliseconds spent in the last one on the main thread.
  public private(set) var frames = 0
  public private(set) var cpu = 0.0, gpu = 0.0
  public var contextMenu: (() -> NSMenu?)?

  public init(controller: StudioController) {
    self.controller = controller
    super.init(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
    wantsLayer = true; layerContentsRedrawPolicy = .never
    metal.device = MTLCreateSystemDefaultDevice(); metal.pixelFormat = .bgra8Unorm_srgb; metal.framebufferOnly = false
    metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.maximumDrawableCount = 3; metal.isOpaque = true
    controller.redraw = { [weak self] in self?.invalidate() }
    controller.takeFocus = { [weak self] in if let self { self.window?.makeFirstResponder(self) } }
    setAccessibilityRole(.group); setAccessibilityLabel("3D view of your home")
    if let r = try? RealityRenderer() {
      r.entities.append(controller.scene.root); r.entities.append(eye); r.activeCamera = eye
      renderer = r
    }
    Task { [weak self] in await controller.start(); self?.invalidate() }
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError("made in code") }
  /// Releases the scene; the view draws nothing afterwards.
  public func close() { link?.invalidate(); link = nil; renderer?.entities.removeAll(); renderer = nil; controller.redraw = {}; controller.stop() }

  public override func makeBackingLayer() -> CALayer { metal }
  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { true }
  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  public override var mouseDownCanMoveWindow: Bool { false }

  // MARK: drawing

  public func invalidate() {
    // Two frames: the second picks up textures and shadows that arrive with the first.
    dirty = 2
    if link?.isPaused == true { last = CACurrentMediaTime(); link?.isPaused = false }
  }
  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    link?.invalidate(); link = nil
    for n in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didResignKeyNotification] { NotificationCenter.default.removeObserver(self, name: n, object: nil) }
    guard let window, renderer != nil else { return }
    let l = displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l
    NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
    NotificationCenter.default.addObserver(self, selector: #selector(lostKey), name: NSWindow.didResignKeyNotification, object: window)
    updateSize()
  }
  @objc private func windowChanged() { if window?.occlusionState.contains(.visible) == true { invalidate() } }
  @objc private func lostKey() { controller.releaseKeys() }
  public override func layout() { super.layout(); updateSize() }
  public override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); updateSize() }
  public override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); invalidate() }
  private func updateSize() {
    let s = window?.backingScaleFactor ?? 2, px = CGSize(width: max(1, bounds.width * s), height: max(1, bounds.height * s))
    metal.contentsScale = s
    if metal.drawableSize != px { metal.drawableSize = px }
    controller.resize(bounds.size)
    // While the window is being resized, draw together with the new size instead of stretching the old picture.
    metal.presentsWithTransaction = inLiveResize
    invalidate()
    if inLiveResize { tick() }
  }
  public override func viewDidEndLiveResize() { super.viewDidEndLiveResize(); metal.presentsWithTransaction = false; invalidate() }

  @objc private func tick() {
    // Two frames in flight keep a 120 Hz screen fed without adding lag.
    guard let renderer, inFlight < 2 else { return }
    guard dirty > 0, capture != nil || finished != nil || window?.occlusionState.contains(.visible) == true else { link?.isPaused = true; return }
    let start = CACurrentMediaTime(), dt = min(0.05, max(0.001, start - last))
    last = start; dirty -= 1
    if controller.step(dt) { dirty = 2 }
    controller.camera.apply(to: eye)
    setLook(renderer)
    guard let drawable = metal.nextDrawable(), let out = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture)) else { dirty = 2; return }
    inFlight += 1; frames += 1
    let wanted = capture.map { Shared($0) }, after = finished.map { Shared($0) }, sync = metal.presentsWithTransaction, box = Shared(drawable)
    capture = nil; finished = nil
    do {
      try renderer.updateAndRender(deltaTime: dt, cameraOutput: out, onComplete: { [weak self] _ in
        if !sync, wanted == nil { box.value.present() }
        let done = CACurrentMediaTime()
        DispatchQueue.main.async { MainActor.assumeIsolated {
          if let wanted { wanted.value(Self.read(box.value.texture)) }
          if sync || wanted != nil { box.value.present() }
          self?.inFlight -= 1; self?.gpu = (done - start) * 1000
          after?.value()
        } }
      })
    } catch { inFlight -= 1; wanted?.value(nil); after?.value() }
    cpu = (CACurrentMediaTime() - start) * 1000
  }
  private func setLook(_ r: RealityRenderer) {
    let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let s = controller.scene, page = s.page(dark ? RGB("#1B2024") : RGB("#E9EDEF")), id = s.lights.environment.map(ObjectIdentifier.init)
    if let l = look, l.environment == id, l.ambient == s.ambient, l.page == page { return }
    look = (id, s.ambient, page)
    r.setLook(environment: s.lights.environment, ambient: s.ambient, background: page)
  }
  /// The next frame as a picture. Draws even when the window is covered.
  public func snapshot() async -> CGImage? {
    await withCheckedContinuation { k in capture = { k.resume(returning: $0) }; invalidate(); link?.isPaused = false; tick() }
  }
  /// Draws one frame at once, even when covered, and returns when the GPU is done. For measuring.
  public func drawNow() async { await withCheckedContinuation { k in finished = { k.resume() }; invalidate(); tick() } }
  private static func read(_ t: MTLTexture) -> CGImage? {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: t.pixelFormat, width: t.width, height: t.height, mipmapped: false); d.storageMode = .shared
    guard let c = t.device.makeTexture(descriptor: d), let b = t.device.makeCommandQueue()?.makeCommandBuffer(), let e = b.makeBlitCommandEncoder() else { return nil }
    e.copy(from: t, to: c); e.endEncoding(); b.commit(); b.waitUntilCompleted()
    return c.image()
  }

  // MARK: pointer

  private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  public override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for a in trackingAreas { removeTrackingArea(a) }
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
  }
  public override func mouseMoved(with e: NSEvent) {
    controller.pointerMoved(point(e), e.mods, time: e.timestamp); showCursor()
  }
  public override func mouseEntered(with e: NSEvent) { controller.pointerMoved(point(e), e.mods, time: e.timestamp); showCursor() }
  public override func mouseExited(with e: NSEvent) { controller.pointerExited(); NSCursor.arrow.set() }
  public override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    if e.modifierFlags.contains(.control) { openMenu(e); return }
    controller.pointerDown(point(e), e.mods, clicks: e.clickCount, time: e.timestamp); showCursor()
  }
  public override func mouseDragged(with e: NSEvent) { controller.pointerDragged(point(e), e.mods, time: e.timestamp); showCursor() }
  public override func mouseUp(with e: NSEvent) { controller.pointerUp(point(e), e.mods, time: e.timestamp); showCursor() }
  public override func rightMouseDown(with e: NSEvent) { window?.makeFirstResponder(self); rightStart = point(e); rightMoved = false }
  public override func rightMouseDragged(with e: NSEvent) {
    let p = point(e)
    if let s = rightStart, !rightMoved, hypot(p.x - s.x, p.y - s.y) <= 4 { return }
    rightMoved = true
    controller.orbit(dx: e.deltaX, dy: e.deltaY)
  }
  public override func rightMouseUp(with e: NSEvent) { if !rightMoved { openMenu(e) }; rightStart = nil }
  public override func otherMouseDragged(with e: NSEvent) { controller.pan(dx: e.deltaX, dy: e.deltaY) }
  private func openMenu(_ e: NSEvent) {
    if controller.isMoving { controller.cancel(); return }
    controller.selectForMenu(at: point(e))
    if let m = contextMenu?() { NSMenu.popUpContextMenu(m, with: e, for: self) }
  }
  public override func scrollWheel(with e: NSEvent) {
    // Momentum is for lists; a room should stop when the fingers do.
    if !e.momentumPhase.isEmpty { return }
    controller.scroll(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, at: point(e), e.mods)
  }
  public override func magnify(with e: NSEvent) { controller.zoom(1 / max(0.2, 1 + e.magnification), at: point(e)) }
  public override func rotate(with e: NSEvent) { controller.turn(degrees: Double(e.rotation)) }
  public override func smartMagnify(with e: NSEvent) { controller.smartZoom(at: point(e)) }
  private func showCursor() {
    switch controller.cursor { case .arrow: NSCursor.arrow.set(); case .open: NSCursor.openHand.set(); case .closed: NSCursor.closedHand.set(); case .cross: NSCursor.crosshair.set() }
  }

  // MARK: keys

  private func key(_ e: NSEvent) -> StudioKey? {
    switch e.keyCode {
    case 123: .left; case 124: .right; case 125: .down; case 126: .up
    case 53: .escape; case 36, 76: .returnKey; case 48: .tab; case 51, 117: .delete; case 49: .space
    case 43: .character(","); case 47: .character(".")
    default: e.charactersIgnoringModifiers?.first.map { .character($0) }
    }
  }
  public override func keyDown(with e: NSEvent) { if let k = key(e), controller.keyDown(k, e.mods, isRepeat: e.isARepeat) { return }; super.keyDown(with: e) }
  public override func keyUp(with e: NSEvent) { if let k = key(e) { controller.keyUp(k) } }
  public override func performKeyEquivalent(with e: NSEvent) -> Bool {
    guard window?.firstResponder === self, e.modifierFlags.contains(.command), !e.modifierFlags.contains(.control), let k = key(e), controller.keyDown(k, e.mods) else { return super.performKeyEquivalent(with: e) }
    return true
  }
  public override func selectAll(_ sender: Any?) { controller.selectAll() }
}
extension NSEvent {
  var mods: InputModifiers {
    var m: InputModifiers = []
    if modifierFlags.contains(.shift) { m.insert(.shift) }
    if modifierFlags.contains(.option) { m.insert(.option) }
    if modifierFlags.contains(.command) { m.insert(.command) }
    if modifierFlags.contains(.control) { m.insert(.control) }
    return m
  }
}
