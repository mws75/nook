import AppKit
import DesignCore
import NookTheme
import SwiftUI

typealias Thumbnailer = @MainActor (Asset, FileVault, Int) async -> CGImage?
typealias Previewer = @MainActor (Project, FileVault, UUID?, CGSize) async -> CGImage?

extension Font {
  static func ui(_ size: CGFloat = 12, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

struct IconButton: View {
  let icon: String, label: String
  var active = false, size: CGFloat = 28
  let action: () -> Void
  @State private var hover = false
  init(_ label: String, icon: String, active: Bool = false, size: CGFloat = 28, action: @escaping () -> Void) {
    self.icon = icon; self.label = label; self.active = active; self.size = size; self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(active ? Theme.accent : Theme.ink)
        .frame(width: size, height: size)
        .background(active ? Theme.accent.opacity(0.16) : hover ? Theme.line.opacity(0.7) : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
    }
    .buttonStyle(.plain).help(label).accessibilityLabel(label).onHover { hover = $0 }
  }
}

/// Small capsule for choosing one of several.
struct Chip: View {
  let title: String, icon: String?, active: Bool, action: () -> Void
  init(_ title: String, icon: String? = nil, active: Bool, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.active = active; self.action = action }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        if let icon { Image(systemName: icon).font(.system(size: 10, weight: .medium)) }
        Text(title).lineLimit(1).fixedSize()
      }
      .font(.ui(11.5, .medium)).foregroundStyle(active ? Color.white : Theme.ink)
      .padding(.horizontal, 9).padding(.vertical, 5)
      .background(active ? Color(RGB("#1E8E5A")) : Theme.card, in: .capsule).contentShape(.capsule)
    }
    .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }
}

/// Equal-width tabs.
struct Tabs<T: Hashable>: View {
  let items: [(T, String)], selected: T?, pick: (T) -> Void
  var body: some View {
    HStack(spacing: 2) {
      ForEach(items, id: \.0) { v, title in
        Button { pick(v) } label: {
          Text(title).font(.ui(12, .semibold)).foregroundStyle(v == selected ? Theme.ink : Theme.muted).lineLimit(1)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(v == selected ? Theme.panel : .clear, in: .rect(cornerRadius: 7))
            .shadow(color: .black.opacity(v == selected ? 0.12 : 0), radius: 2, y: 1).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(v == selected ? .isSelected : [])
      }
    }
    .padding(3).background(Theme.card, in: .rect(cornerRadius: 10))
  }
}

struct Heading: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View { Text(text).font(.ui(12.5, .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
}
struct Hint: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View { Text(text).font(.ui(11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
}
/// One block of an inspector, with a hairline above.
struct Block<C: View>: View {
  var title: String?
  @ViewBuilder var content: C
  init(_ title: String? = nil, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      if let title { Heading(title) }
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 12)
    .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
  }
}

struct Empty: View {
  let icon: String, title: String, text: String
  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundStyle(Theme.muted)
      Text(title).font(.ui(13.5, .semibold)).foregroundStyle(Theme.ink)
      Text(text).font(.ui(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    .padding(20).frame(maxWidth: 320).accessibilityElement(children: .combine)
  }
}

extension View {
  /// Muted prompt; the built-in one takes the colour of typed text and looks like an answer.
  func placeholder(_ text: String, shown: Bool, font: Font) -> some View {
    overlay { if shown { GeometryReader { g in PlaceholderText(text: text, font: font).frame(width: g.size.width, height: g.size.height) }.allowsHitTesting(false).accessibilityHidden(true) } }
  }
}
private struct PlaceholderText: View {
  let text: String, font: Font
  @Environment(\.multilineTextAlignment) private var side
  var body: some View {
    Text(text).font(font).foregroundStyle(Theme.muted.opacity(0.7)).lineLimit(1)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .trailing ? .trailing : side == .center ? .center : .leading)
  }
}

/// Text box that saves on Return or when you leave it. Reverts if left empty, unless empty is allowed.
struct CommitField: View {
  let label: String, value: String
  var allowEmpty = false, font: Font = .ui(12), commit: (String) -> Void
  @State private var text = ""
  @FocusState private var focused: Bool
  var body: some View {
    TextField(label, text: $text, prompt: Text("")).textFieldStyle(.plain).font(font).foregroundStyle(Theme.ink).focused($focused).placeholder(label, shown: text.isEmpty, font: font)
      .padding(.horizontal, 8).padding(.vertical, 5).background(Theme.card, in: .rect(cornerRadius: 7))
      .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.accent : Theme.line))
      .onSubmit(apply).onAppear { text = value }.onChange(of: value) { if !focused { text = value } }.onChange(of: focused) { if !focused { apply() } }
      .accessibilityLabel(label)
  }
  private func apply() {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty && !allowEmpty { text = value } else if t != value { commit(t); text = t }
  }
}

/// Frame shared by every sheet: title, close, content, buttons.
struct SheetFrame<C: View, B: View>: View {
  let title: String
  var width: CGFloat = 640, height: CGFloat = 520
  let close: () -> Void
  @ViewBuilder var content: C
  @ViewBuilder var buttons: B
  var body: some View {
    VStack(spacing: 0) {
      HStack { Text(title).font(Theme.title(17)).foregroundStyle(Theme.ink).lineLimit(1); Spacer(); IconButton("Close", icon: "xmark", action: close).keyboardShortcut(.cancelAction) }
        .padding(.horizontal, 20).padding(.vertical, 13)
      Rectangle().fill(Theme.line).frame(height: 1)
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      Rectangle().fill(Theme.line).frame(height: 1)
      HStack(spacing: 10) { buttons }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .frame(width: width, height: height).background(Theme.panel)
  }
}

/// Left-to-right wrapping row.
struct Flow: Layout {
  var spacing: CGFloat = 6
  private func rows(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
    var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
    for v in views {
      let s = v.sizeThatFits(.unspecified)
      if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
      points.append(CGPoint(x: x, y: y)); x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing)
    }
    return (points, CGSize(width: widest, height: y + line))
  }
  func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) -> CGSize { rows(p.width ?? .infinity, v).size }
  func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) {
    for (s, o) in zip(v, rows(b.width, v).points) { s.place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: .unspecified) }
  }
}

/// Round colour button.
struct Dot: View {
  let finish: Finish, label: String
  var selected = false, size: CGFloat = 24
  var hover: (Bool) -> Void = { _ in }
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Circle().fill(Color(finish.color)).overlay(Circle().strokeBorder(.black.opacity(0.18)))
        .overlay { if finish.image != nil { Image(systemName: "photo").font(.system(size: size * 0.4)).foregroundStyle(finish.color.oklab.x > 0.65 ? .black : .white) } }
        .padding(2.5).overlay(Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2))
        .frame(width: size, height: size).contentShape(.circle)
    }
    .buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : []).onHover(perform: hover)
  }
}

enum Panels {
  @MainActor static func open(_ types: [UTTypeBox], message: String) -> URL? {
    let p = NSOpenPanel()
    p.allowsMultipleSelection = false; p.canChooseDirectories = false; p.message = message; p.prompt = "Choose"
    if !types.isEmpty { p.allowedContentTypes = types.map(\.type) }
    return p.runModal() == .OK ? p.url : nil
  }
}
