import AppKit
import DesignCore
import InspirationKit
import Observation

enum BoardTab: String, CaseIterable { case board, photos
  var title: String { self == .board ? "Moodboard" : "Room photos" } }

/// Work in progress on the Inspiration screen. Everything the user keeps goes through the session.
@MainActor @Observable final class BoardModel {
  let session: ProjectSession, workspace: Workspace
  var tab = BoardTab.board
  /// Room new photos belong to; nil is "no room yet".
  var photoRoom: UUID?
  var adding = 0
  var looking = false
  var guess: StyleGuess?
  /// Pictures the current colours came from.
  private var readFrom: Set<String>?
  var large: UUID?
  @ObservationIgnored private var styleTask: Task<Void, Never>?

  init(session: ProjectSession, workspace: Workspace) {
    self.session = session; self.workspace = workspace
    photoRoom = workspace.room
  }
  var board: Moodboard { session.project.moodboard }
  /// True when pictures were added or removed after the colours were read.
  var coloursAreOld: Bool { board.palette != nil && !board.images.isEmpty && readFrom.map { $0 != Set(board.images.map(\.file)) } ?? false }

  func start() {
    if readFrom == nil, board.palette != nil { readFrom = Set(board.images.map(\.file)) }
    if guess == nil, !board.images.isEmpty { findStyle() }
  }
  func stop() { styleTask?.cancel(); looking = false }

  func chooseFiles(replacing link: String? = nil) {
    let p = NSOpenPanel()
    p.allowedContentTypes = ImageIntake.fileTypes; p.allowsMultipleSelection = link == nil; p.prompt = "Add"
    p.message = tab == .board ? "Choose pictures for your moodboard" : "Choose photos of your rooms"
    guard p.runModal() == .OK else { return }
    add(ImageDrop(items: p.urls.map { .file($0) }, link: link), from: link)
  }
  func paste() {
    let d = ImageIntake.read(.general)
    if d.isEmpty { workspace.toast = "There is no picture or link to paste. Copy one first." } else { add(d) }
  }

  /// Adds pictures to the board or the room photos, or keeps a lone link as a card.
  /// `waiting` is a link card that these pictures complete.
  func add(_ drop: ImageDrop, from waiting: String? = nil) {
    guard !drop.items.isEmpty else {
      guard let l = drop.link else { return }
      if tab == .photos { workspace.toast = "That was only a link. Drag or paste the photo itself."; return }
      if board.links.contains(l) { workspace.toast = "That link is already on your board."; return }
      session.edit("Add link") { $0.moodboard.links.append(l) }
      workspace.toast = "Link saved. Add its picture to use the colors."
      return
    }
    adding += 1
    let vault = session.vault, room = photoRoom, target = tab
    Task {
      let (ready, unreadable) = await Task.detached(priority: .userInitiated) { () -> ([BoardImage], Int) in
        var out: [BoardImage] = [], bad = 0
        for i in drop.items {
          if let r = ImageIntake.prepare(i), let name = try? vault.add(r.data, ext: r.ext) { out.append(BoardImage(file: name, pixelSize: r.pixelSize, source: drop.link)) } else { bad += 1 }
        }
        return (out, bad)
      }.value
      adding -= 1
      if target == .board { await addToBoard(ready, completing: waiting) } else if !ready.isEmpty {
        session.edit("Add room photos") { $0.photos += ready.map { RoomPhoto(image: $0, room: room) } }
      }
      if unreadable > 0 { workspace.toast = unreadable == 1 ? "One file could not be read as a picture." : "\(unreadable) files could not be read as pictures." }
    }
  }

  private func addToBoard(_ images: [BoardImage], completing link: String?) async {
    var have = Set(board.images.map(\.file))
    let fresh = images.filter { have.insert($0.file).inserted }
    guard !fresh.isEmpty else { if !images.isEmpty { workspace.toast = "That picture is already on your board." }; return }
    // The first pictures bring their colours with them, as one undo step.
    let palette = board.palette == nil ? await read(board.images + fresh) : nil
    session.edit(fresh.count == 1 ? "Add picture" : "Add pictures") { p in
      p.moodboard.images += fresh
      if let link { p.moodboard.links.removeAll { $0 == link } }
      if let palette, p.moodboard.palette == nil { p.moodboard.palette = palette }
    }
    if palette != nil { readFrom = Set(board.images.map(\.file)) }
    findStyle()
  }

  private func pictures(_ images: [BoardImage]) async -> [CGImage] {
    var out: [CGImage] = []
    for i in images { if let c = await PictureCache.shared.load(i.file, session.vault, 700) { out.append(c) } }
    return out
  }
  private func read(_ images: [BoardImage]) async -> Palette? {
    let pics = await pictures(images), name = "\(session.project.name) colors"
    let p = await Task.detached(priority: .userInitiated) { PaletteExtractor.extract(pics, name: name) }.value
    return p.swatches.isEmpty ? nil : p
  }

  func readColours() {
    let images = board.images
    Task {
      guard var p = await read(images) else { workspace.toast = "No colors could be read from these pictures."; return }
      if let old = board.palette { p.name = old.name }
      session.edit("Find colors") { $0.moodboard.palette = p }
      readFrom = Set(images.map(\.file))
      findStyle()
    }
  }

  /// Fills in the style only when the user has not chosen one.
  func findStyle() {
    styleTask?.cancel()
    let images = board.images
    guard !images.isEmpty else { guess = nil; looking = false; return }
    looking = true
    styleTask = Task {
      let pics = await pictures(images)
      let palette = if let p = board.palette { p } else { await read(images) ?? Palette(name: "", swatches: []) }
      let g = await StyleTagger.guess(pics, palette: palette)
      guard !Task.isCancelled else { return }
      looking = false; guess = g
      if let g, board.style == nil { session.editWithoutUndo { $0.moodboard.style = g.style } }
    }
  }

  func editPalette(_ name: String, coalesce: String? = nil, _ body: @escaping (inout Palette) -> Void) {
    session.edit(name, coalesce: coalesce) { p in
      var v = p.moodboard.palette ?? Palette(name: "\(p.name) colors", swatches: [])
      body(&v)
      p.moodboard.palette = v
    }
  }

  func apply(to room: Room?) {
    guard let palette = board.palette, !palette.swatches.isEmpty else { return }
    let style = board.style
    session.edit(room == nil ? "Apply palette to home" : "Apply palette to room") { p in
      let plan = p.plan
      PaletteApplier.apply(palette, to: &p.design, plan: plan, room: room?.id)
      if room == nil, let style { p.design.style = style }
    }
    workspace.toast = "Colors applied to \(room?.name ?? "the whole home"). Open Design to see them."
  }

  func remove(_ image: BoardImage) {
    if large == image.id { large = nil }
    session.edit("Remove picture") { p in p.moodboard.images.removeAll { $0.id == image.id }; p.photos.removeAll { $0.image.id == image.id } }
  }
  func setNote(_ id: UUID, _ text: String) {
    session.edit("Edit note", coalesce: "note\(id)") { p in
      if let i = p.moodboard.images.firstIndex(where: { $0.id == id }) { p.moodboard.images[i].note = text }
      if let i = p.photos.firstIndex(where: { $0.image.id == id }) { p.photos[i].image.note = text }
    }
  }
  /// Empty clears it. False when the text is not a web link.
  func setSource(_ id: UUID, _ text: String) -> Bool {
    let t = text.trimmingCharacters(in: .whitespaces), link = ImageIntake.webLink(t) ?? ImageIntake.webLink("https://" + t)
    guard t.isEmpty || link != nil && t.contains(".") else { return false }
    session.edit("Edit link", coalesce: "link\(id)") { p in
      if let i = p.moodboard.images.firstIndex(where: { $0.id == id }) { p.moodboard.images[i].source = t.isEmpty ? nil : link }
      if let i = p.photos.firstIndex(where: { $0.image.id == id }) { p.photos[i].image.source = t.isEmpty ? nil : link }
    }
    return true
  }
  static func open(_ link: String) { if let s = ImageIntake.webLink(link), let u = URL(string: s) { NSWorkspace.shared.open(u) } }
}

extension BoardModel {
  func copyToBoard(_ image: BoardImage) {
    guard !board.images.contains(where: { $0.file == image.file }) else { workspace.toast = "That picture is already on your board."; return }
    var copy = image; copy.id = UUID()
    session.edit("Add to moodboard") { $0.moodboard.images.append(copy) }
    if board.palette == nil { readColours() } else { findStyle() }
    workspace.toast = "Added to your moodboard."
  }
}
