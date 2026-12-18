import AppKit
import DesignCore
import SwiftUI

/// The app's look: calm paper surfaces, ink text, one bright "build mode" green. Use these rather than ad hoc colours.
public enum Theme {
  public static func dynamic(_ light: StaticString, _ dark: StaticString) -> Color {
    let l = RGB(light), d = RGB(dark)
    return Color(nsColor: NSColor(name: nil) { a in
      let c = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l
      return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    })
  }
  public static let canvas = dynamic("#E9EDEF", "#1B2024")
  public static let panel = dynamic("#FBFCFC", "#252B30")
  public static let card = dynamic("#F1F4F5", "#2F363C")
  public static let line = dynamic("#D6DDE0", "#3D464D")
  public static let ink = dynamic("#1F2A33", "#EEF2F4")
  public static let muted = dynamic("#5C6B75", "#A3B0B8")
  public static let accent = dynamic("#1E8E5A", "#3FC486")
  public static let warn = dynamic("#B26A00", "#F2B04A")
  public static let bad = dynamic("#C23B32", "#FF7B70")
  public static let radius: CGFloat = 12
  public static func title(_ size: CGFloat = 20) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
}
public extension Color {
  init(_ c: RGB) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b) }
}
public extension RGB {
  /// Converts a picked SwiftUI colour to sRGB.
  init(_ color: Color) {
    let n = NSColor(color).usingColorSpace(.sRGB) ?? .gray
    self.init(n.redComponent, n.greenComponent, n.blueComponent)
  }
}

public struct PrimaryButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  public init() {}
  public func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
      .padding(.horizontal, 14).padding(.vertical, 8)
      .background(Color(RGB("#1E8E5A")).opacity(enabled ? (c.isPressed ? 0.8 : 1) : 0.4), in: .capsule).contentShape(.capsule)
  }
}
public struct SoftButton: ButtonStyle {
  var active: Bool
  @Environment(\.isEnabled) private var enabled
  public init(active: Bool = false) { self.active = active }
  public func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(active ? Theme.accent : Theme.ink)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(active ? Theme.accent.opacity(0.16) : Theme.card, in: .capsule)
      .overlay(Capsule().strokeBorder(active ? Theme.accent : Theme.line)).opacity(enabled ? (c.isPressed ? 0.7 : 1) : 0.45).contentShape(.capsule)
  }
}
public extension View {
  /// Floating panel over the canvas.
  func panel() -> some View {
    background(Theme.panel, in: .rect(cornerRadius: Theme.radius)).overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
      .shadow(color: .black.opacity(0.1), radius: 10, y: 3)
  }
}

/// Text field for a length in metres. Accepts 12'6", 3.8 m, 85 cm; a bare number means inches or cm, or feet or meters when `rooms` is set.
/// If only the other reading is within range, that one is used. `live` applies valid text while typing, for sheets with a button to press.
public struct LengthField: View {
  let label: String, units: UnitSystem, range: ClosedRange<Double>, commit: (Double) -> Void
  let value: Double, rooms: Bool, live: Bool
  @State private var text = ""
  @State private var invalid = false
  @FocusState private var focused: Bool
  public init(_ label: String, value: Double, units: UnitSystem, range: ClosedRange<Double> = 0...100, rooms: Bool = false, live: Bool = false, commit: @escaping (Double) -> Void) {
    self.rooms = rooms; self.live = live
    self.label = label; self.value = value; self.units = units; self.range = range; self.commit = commit
  }
  public var body: some View {
    HStack(spacing: 6) {
      Text(label).foregroundStyle(Theme.muted)
      TextField(label, text: $text).labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.trailing).focused($focused)
        .padding(.horizontal, 8).padding(.vertical, 5).background(Theme.card, in: .rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(invalid ? Theme.bad : focused ? Theme.accent : Theme.line))
        .onSubmit(apply)
        .help("Between \(Length.format(range.lowerBound, units)) and \(Length.format(range.upperBound, units))")
    }
    .font(.system(size: 12, design: .rounded)).monospacedDigit()
    .onAppear { show() }.onChange(of: value) { if !focused { show() } }.onChange(of: units) { show() }
    .onChange(of: text) { if live, focused, text != Length.format(value, units), let v = parsed { commit(v) } }
    .onChange(of: focused) { if !focused { apply() } }
  }
  private var parsed: Double? {
    let small: BareUnit = units == .imperial ? .inches : .centimetres, large: BareUnit = units == .imperial ? .feet : .metres
    return (rooms ? [large, small] : [small, large]).lazy.compactMap { Length.parse(text, bare: $0) }.first(where: range.contains)
  }
  private func show() { text = Length.format(value, units); invalid = false }
  private func apply() {
    if text == Length.format(value, units) { invalid = false; return }
    guard let v = parsed else { invalid = true; return }
    invalid = false; commit(v); text = Length.format(v, units)
  }
}

public extension View {
  /// A side panel that can be tucked away. It stays alive while hidden, so what it was doing (and any window it opened) carries on.
  func sidePanel(_ shown: Bool, width: CGFloat, edge: HorizontalEdge) -> some View {
    frame(width: width).frame(width: shown ? width : 0, alignment: edge == .leading ? .trailing : .leading).clipped()
      .allowsHitTesting(shown).accessibilityHidden(!shown)
  }
}
