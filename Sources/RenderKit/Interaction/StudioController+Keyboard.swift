import Foundation
import DesignCore

public enum StudioKey: Hashable, Sendable {
  case character(Character), left, right, up, down, escape, returnKey, tab, delete, space
}

extension StudioController {
  /// Returns false for keys the studio has no use for. The view only sends keys while no text field is being edited.
  @discardableResult public func keyDown(_ k: StudioKey, _ m: InputModifiers, isRepeat: Bool = false) -> Bool {
    if m.contains(.command) { return command(k, m) }
    let shift = m.contains(.shift)
    switch k {
    case .escape: escape()
    case .returnKey: if carry?.sticky == true { place(another: shift) } else { return false }
    case .tab: if shift && workspace.selection.isEmpty || shownView == .walk && shift { workspace.view = shownView == .walk ? .dollhouse : .walk; sync() } else { selectNext(back: shift) }
    case .delete: delete()
    case .space: spaceDown = true; updateCursor()
    case .left, .right, .up, .down:
      let x = k == .left ? -1.0 : k == .right ? 1 : 0, y = k == .up ? -1.0 : k == .down ? 1 : 0
      if workspace.selection.isEmpty || shownView == .walk { hold(k == .left ? "a" : k == .right ? "d" : k == .up ? "w" : "s", shift) }
      else { nudge(right: x, down: y, by: shift ? 0.1 : m.contains(.option) ? 0.001 : 0.01) }
    case .character(let raw):
      let c = Character(raw.lowercased())
      switch c {
      case "w", "a", "s", "d", "q", "e", "z", "x": hold(c, shift)
      case ",", "<": rotate(clockwise: false, step: shift ? 15 : 45)
      case ".", ">": rotate(clockwise: true, step: shift ? 15 : 45)
      case "f": frameSelection()
      case "t": workspace.view = shownView == .top ? .dollhouse : .top; sync()
      case "[", "]":
        let all: [WallMode] = [.down, .cutaway, .up], i = all.firstIndex(of: workspace.walls) ?? 1
        workspace.walls = all[min(2, max(0, i + (c == "]" ? 1 : -1)))]; sync()
      case "h", "v": use(.select)
      case "i": use(.eyedropper)
      case "y": use(.measure)
      case "k": use(.delete)
      case "g": workspace.showGrid.toggle(); sync()
      case "l": let stops = [8.0, 12, 14, 17, 19.5, 22], now = design.timeOfDay; setTime(stops.first { $0 > now + 0.1 } ?? stops[0])
      case "m": pickUpSelection()
      case "c": nextSwatch(back: shift)
      default: return false
      }
    }
    return true
  }
  private func command(_ k: StudioKey, _ m: InputModifiers) -> Bool {
    guard case .character(let raw) = k else { return false }
    let center = CGPoint(x: size.width / 2, y: size.height / 2)
    switch raw.lowercased() {
    case "d": duplicate()
    case "l": toggleLock()
    case "a": selectAll()
    case "=", "+": zoom(0.8, at: center)
    case "-": zoom(1.25, at: center)
    default: return false
    }
    return true
  }
  private func hold(_ c: Character, _ shift: Bool) { held.insert(c); fast = shift; redraw() }
  public func keyUp(_ k: StudioKey) {
    switch k {
    case .space: spaceDown = false; updateCursor()
    case .left: held.remove("a"); case .right: held.remove("d"); case .up: held.remove("w"); case .down: held.remove("s")
    case .character(let c): if let l = c.lowercased().first { held.remove(l) }
    default: break
    }
  }
  /// The window lost focus, so key-up events will not arrive.
  public func releaseKeys() { held = []; spaceDown = false; updateCursor() }

  public func use(_ t: StudioTool) { cancel(); workspace.tool = workspace.tool == t ? .select : t; hover = nil; sync() }
  public func setTime(_ h: Double) { session.editWithoutUndo { $0.design.timeOfDay = min(24, max(0, h)) }; sync() }
  /// One step back: a carry, then a gesture, then the measurement, the tool, the selection, and last the walk view.
  func escape() {
    if carry != nil || adjusted != nil || workspace.carrying != nil { cancel() }
    else if !measure.isEmpty { measure = []; redraw() }
    else if workspace.tool != .select { workspace.tool = .select; sync() }
    else if !workspace.selection.isEmpty { workspace.selection = []; sync() }
    else if shownView == .walk { workspace.view = .dollhouse; sync() }
  }
}
