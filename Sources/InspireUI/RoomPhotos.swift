import AppKit
import DesignCore
import NookTheme
import SwiftUI

/// Photos of the real rooms, grouped by room.
struct RoomPhotos: View {
  let model: BoardModel
  private var rooms: [Room] { model.session.project.plan.rooms }
  private var photos: [RoomPhoto] { model.session.project.photos }
  private func belongs(_ p: RoomPhoto, _ id: UUID?) -> Bool { p.room == id || id == nil && !rooms.contains { $0.id == p.room } }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          Text("Add new photos to").font(.ui(12)).foregroundStyle(Theme.muted)
          ForEach(rooms) { r in Button(r.name) { model.photoRoom = r.id }.buttonStyle(SoftButton(active: model.photoRoom == r.id)) }
          Button("No room yet") { model.photoRoom = nil }.buttonStyle(SoftButton(active: !rooms.contains { $0.id == model.photoRoom }))
        }
        .padding(.horizontal, 20).padding(.vertical, 2)
      }
      .padding(.bottom, 10)
      if photos.isEmpty { empty } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(rooms) { r in section(r.name, r.id) }
            section("No room yet", nil)
          }
          .padding(.horizontal, 20).padding(.bottom, 24)
        }
      }
    }
    .onAppear { if let r = model.photoRoom, !rooms.contains(where: { $0.id == r }) { model.photoRoom = nil } }
  }
  @ViewBuilder private func section(_ title: String, _ id: UUID?) -> some View {
    let mine = photos.filter { belongs($0, id) }
    if !mine.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        Text("\(title)  \(mine.count)").font(Theme.title(15)).foregroundStyle(Theme.ink)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
          ForEach(mine) { p in PictureCard(model: model, image: p.image, height: 165, photo: p) }
        }
      }
    }
  }
  private var empty: some View {
    VStack(spacing: 12) {
      Image(systemName: "camera").font(.system(size: 38, weight: .light)).foregroundStyle(Theme.accent)
      Text("Keep photos of your real rooms here").font(Theme.title(20)).foregroundStyle(Theme.ink)
      Text("Choose a room above, then add or drop its photos. You can float a photo in its own window and keep it beside your 3D design.")
        .font(.ui(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 400)
      Button { model.chooseFiles() } label: { Label("Choose photos", systemImage: "photo.on.rectangle") }.buttonStyle(PrimaryButton())
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
  }
}

struct RoomMenu: View {
  let model: BoardModel, photo: RoomPhoto
  var body: some View {
    Menu("Move to Room") {
      ForEach(model.session.project.plan.rooms) { r in Button(r.name) { move(r.id) }.disabled(photo.room == r.id) }
      Button("No Room Yet") { move(nil) }.disabled(photo.room == nil)
    }
    Button("Add to Moodboard") { model.copyToBoard(photo.image) }
  }
  private func move(_ room: UUID?) { model.session.edit("Move photo") { p in if let i = p.photos.firstIndex(where: { $0.id == photo.id }) { p.photos[i].room = room } } }
}

/// One picture filling the window, with arrow keys to move through the rest.
struct PhotoViewer: View {
  let model: BoardModel
  @FocusState private var focused: Bool
  private var all: [BoardImage] { model.tab == .board ? model.board.images : model.session.project.photos.map(\.image) }
  private var index: Int? { all.firstIndex { $0.id == model.large } }
  var body: some View {
    ZStack {
      Color.black.opacity(0.86).contentShape(.rect).onTapGesture { model.large = nil }
      if let i = index {
        let image = all[i]
        VStack(spacing: 12) {
          Picture(file: image.file, vault: model.session.vault, pixels: 2600, fit: true).id(image.id)
          if !image.note.isEmpty { Text(image.note).font(.ui(14)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(3).frame(maxWidth: 640) }
        }
        .padding(.horizontal, 70).padding(.vertical, 56).allowsHitTesting(false)
        if all.count > 1 {
          HStack { IconButton("Previous picture", icon: "chevron.left", overImage: true) { step(-1) }; Spacer(); IconButton("Next picture", icon: "chevron.right", overImage: true) { step(1) } }.padding(20)
        }
        HStack(spacing: 8) {
          Text("\(i + 1) of \(all.count)").font(.ui(12)).foregroundStyle(.white.opacity(0.8))
          Spacer()
          if let s = image.source { IconButton("Open the page it came from", icon: "link", overImage: true) { BoardModel.open(s) } }
          IconButton("Float in its own window, to keep beside your design", icon: "macwindow.on.rectangle", overImage: true) { float(image) }
          IconButton("Close", icon: "xmark", overImage: true) { model.large = nil }
        }
        .padding(14).frame(maxHeight: .infinity, alignment: .top)
      }
    }
    .focusable().focusEffectDisabled().focused($focused)
    .onAppear { focused = true }
    .onKeyPress(.leftArrow) { step(-1); return .handled }.onKeyPress(.rightArrow) { step(1); return .handled }
    .onKeyPress(.escape) { model.large = nil; return .handled }
    .onChange(of: index) { if index == nil { model.large = nil } }
  }
  private func step(_ d: Int) { if let i = index { model.large = all[(i + d + all.count) % all.count].id } }
  private func float(_ image: BoardImage) {
    let room = model.session.project.photos.first { $0.image.id == image.id }?.room.flatMap { model.session.project.plan.room($0)?.name }
    FloatingPhoto.show(image, model.session.vault, title: room ?? (image.note.isEmpty ? "Picture" : image.note))
    model.large = nil
  }
}

/// Small window that stays above the app, so a photo can sit beside the 3D view.
@MainActor enum FloatingPhoto {
  private static var open: [UUID: NSPanel] = [:]
  static func show(_ image: BoardImage, _ vault: FileVault, title: String) {
    if let p = open[image.id] { p.makeKeyAndOrderFront(nil); return }
    let k = 360 / max(1, max(image.pixelSize.x, image.pixelSize.y)), size = NSSize(width: max(180, image.pixelSize.x * k), height: max(140, image.pixelSize.y * k))
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
    p.title = title; p.isFloatingPanel = true; p.hidesOnDeactivate = true; p.isReleasedWhenClosed = false
    p.contentView = NSHostingView(rootView: Picture(file: image.file, vault: vault, pixels: 1600, fit: true).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black))
    p.contentMinSize = NSSize(width: 160, height: 120)
    if let f = NSApp.mainWindow?.frame { p.setFrameOrigin(NSPoint(x: f.maxX - size.width - 310, y: f.minY + 40 + Double(open.count % 5) * 26)) } else { p.center() }
    open[image.id] = p
    Task { for await _ in NotificationCenter.default.notifications(named: NSWindow.willCloseNotification, object: p).map({ _ in () }) { open[image.id] = nil; break } }
    p.orderFront(nil)
  }
}
