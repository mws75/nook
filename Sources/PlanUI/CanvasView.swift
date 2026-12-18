import AppKit
import DesignCore
import NookTheme
import PlanKit
import simd
import SwiftUI

struct PlanCanvas: NSViewRepresentable {
  let editor: PlanEditor
  func makeNSView(context: Context) -> PlanCanvasView { PlanCanvasView(editor: editor) }
  func updateNSView(_ v: PlanCanvasView, context: Context) {}
}

/// Pointer, trackpad and keyboard input. The traced image is its own layer so panning never redraws its pixels on the CPU.
final class PlanCanvasView: NSView {
  let editor: PlanEditor
  private let picture = CALayer()
  private let ink: PlanInkView
  private var spaceDown = false, panFrom: NSPoint?

  init(editor: PlanEditor) {
    self.editor = editor; ink = PlanInkView(editor: editor)
    super.init(frame: .zero)
    wantsLayer = true; layer?.masksToBounds = true
    picture.anchorPoint = .zero; picture.minificationFilter = .trilinear; picture.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "transform": NSNull(), "opacity": NSNull()]
    layer?.addSublayer(picture)
    ink.frame = bounds; ink.autoresizingMask = [.width, .height]
    addSubview(ink)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self))
    setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Floor plan canvas")
    editor.focusCanvas = { [weak self] in guard let self else { return }; window?.makeFirstResponder(self) }
    editor.onCanvas = { [weak self] p in self.flatMap { let q = $0.convert(p, from: nil); return $0.bounds.contains(q) ? q : nil } }
    watch()
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
  override func viewDidChangeEffectiveAppearance() { paintBackground() }
  override func layout() { super.layout(); editor.resized(bounds.size) }
  override func accessibilityValue() -> Any? {
    let p = editor.plan
    return p.walls.isEmpty ? "Empty plan" : "\(p.walls.count) walls. Rooms: \(p.rooms.map(\.name).joined(separator: ", "))"
  }

  /// Redraws when anything shown changes, and only then.
  private func watch() {
    withObservationTracking { placePicture(); _ = editor.tool } onChange: { [weak self] in
      Task { @MainActor in self?.watch() }
    }
    window?.invalidateCursorRects(for: self)
  }
  private func placePicture() {
    paintBackground()
    let image = editor.image, scale = editor.scale, offset = editor.offset
    guard let u = editor.plan.underlay, let image else { picture.isHidden = true; return }
    picture.isHidden = false
    if picture.contents as! CGImage? !== image { picture.contents = image }
    picture.bounds = CGRect(x: 0, y: 0, width: u.pixelSize.x, height: u.pixelSize.y)
    let k = u.metresPerPixel * scale, c = cos(u.rotation) * k, s = sin(u.rotation) * k
    picture.setAffineTransform(CGAffineTransform(a: c, b: -s, c: s, d: c, tx: 0, ty: 0))
    picture.position = CGPoint(x: u.origin.x * scale + offset.x, y: u.origin.y * scale + offset.y)
    picture.opacity = Float(u.opacity)
  }
  private func paintBackground() { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor(Theme.canvas).cgColor } }

  // MARK: Pointer
  private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  private func keys(_ e: NSEvent) -> PointerKeys { .init(option: e.modifierFlags.contains(.option), shift: e.modifierFlags.contains(.shift), command: e.modifierFlags.contains(.command)) }
  override func mouseMoved(with e: NSEvent) { editor.pointerMoved(at(e), keys(e)); cursor.set() }
  override func mouseExited(with e: NSEvent) { editor.pointerLeft() }
  override func cursorUpdate(with e: NSEvent) { cursor.set() }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    if spaceDown { panFrom = at(e); NSCursor.closedHand.set(); return }
    editor.pointerDown(at(e), clicks: e.clickCount, keys(e))
  }
  override func mouseDragged(with e: NSEvent) {
    if let f = panFrom { let p = at(e); editor.pan([p.x - f.x, p.y - f.y]); panFrom = p; return }
    editor.pointerDragged(at(e), keys(e))
  }
  override func mouseUp(with e: NSEvent) { if panFrom != nil { panFrom = nil; cursor.set() } else { editor.pointerUp(at(e)) } }
  override func otherMouseDown(with e: NSEvent) { panFrom = at(e) }
  override func otherMouseDragged(with e: NSEvent) { mouseDragged(with: e) }
  override func otherMouseUp(with e: NSEvent) { panFrom = nil }
  override func rightMouseDown(with e: NSEvent) {
    if editor.cancelCarry() || editor.box != nil { editor.box = nil; editor.typed = ""; return }
    if editor.tool == .wall { editor.endChain(); return }
    editor.tool = .select; editor.pointerDown(at(e)); editor.pointerUp(at(e))
    guard editor.selection != nil else { return }
    let m = NSMenu()
    if case .wall(let id)? = editor.selection, let s = editor.plan.wall(id).flatMap({ editor.plan.segment($0) }) {
      let t = simd_dot(editor.toPlan(at(e)) - s.a, s.direction)
      m.addItem(Action("Add a corner here") { [editor] in editor.edit("Add corner") { p in PlanEdits.split(&p, id, at: t) } })
    }
    if case .room(let id)? = editor.selection {
      m.addItem(Action("Turn") { [editor] in editor.turnRoom(id) })
      m.addItem(Action("Flip") { [editor] in editor.flipRoom(id) })
      m.addItem(Action("Duplicate") { [editor] in editor.duplicate(id) })
      m.addItem(.separator())
    }
    if case .fixture(let id)? = editor.selection {
      m.addItem(Action("Turn") { [editor] in editor.turnFixture(id) })
      m.addItem(Action("Duplicate") { [editor] in editor.liftFixture(id, at: .zero, copy: true) })
      m.addItem(.separator())
    }
    m.addItem(Action("Delete") { [editor] in editor.deleteSelection() })
    NSMenu.popUpContextMenu(m, with: e, for: self)
  }
  override func scrollWheel(with e: NSEvent) {
    if e.hasPreciseScrollingDeltas && !e.modifierFlags.contains(.command) { editor.pan([e.scrollingDeltaX, e.scrollingDeltaY]) }
    else { editor.zoom(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.005 : 0.08)), at: at(e)) }
  }
  override func magnify(with e: NSEvent) { editor.zoom(1 + e.magnification, at: at(e)) }
  override func smartMagnify(with e: NSEvent) { editor.fit() }

  private var cursor: NSCursor {
    if spaceDown { return .openHand }
    if editor.carrying { return .closedHand }
    switch editor.tool {
    case .wall, .calibrate, .room, .measure: return .crosshair
    case .moveImage: return .openHand
    case .fixtures: return editor.hover == nil ? .crosshair : .openHand
    case .opening: return editor.hover == nil ? .crosshair : .openHand
    case .select:
      if editor.draft != nil { return .pointingHand }
      switch editor.hover {
      case .corner, .opening, .room, .fixture: return .openHand
      case .wall(let id):
        guard let d = editor.plan.wall(id).flatMap({ editor.plan.segment($0) })?.direction else { return .arrow }
        return abs(d.x) > 0.9 ? .rowResize : abs(d.y) > 0.9 ? .columnResize : .openHand
      default: return .arrow
      }
    }
  }

  // MARK: Keyboard
  override func keyDown(with e: NSEvent) {
    if e.charactersIgnoringModifiers == " " && editor.typed.isEmpty { if !spaceDown { spaceDown = true; cursor.set() }; return }
    if !editor.key(e.characters ?? "", code: e.keyCode, keys(e)) { super.keyDown(with: e) }
  }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if window?.firstResponder === self, e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, e.charactersIgnoringModifiers == "d" {
      if case .room(let id)? = editor.selection { editor.duplicate(id); return true }
      if case .fixture(let id)? = editor.selection { editor.liftFixture(id, at: .zero, copy: true); return true }
    }
    return super.performKeyEquivalent(with: e)
  }
  override func keyUp(with e: NSEvent) { if e.charactersIgnoringModifiers == " " { spaceDown = false; panFrom = nil; cursor.set() } else { super.keyUp(with: e) } }
  override func resignFirstResponder() -> Bool { spaceDown = false; return true }
  @objc func paste(_ sender: Any?) { if !editor.paste() { editor.workspace.toast = "Copy a picture of your floor plan first, then paste it here." } }
  @objc func delete(_ sender: Any?) { editor.deleteSelection() }
}

private final class Action: NSMenuItem {
  private let run: () -> Void
  init(_ title: String, _ run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(fire), keyEquivalent: ""); target = self }
  required init(coder: NSCoder) { fatalError("not used from a nib") }
  @objc private func fire() { run() }
}
