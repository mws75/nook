import AppKit
import CoreGraphics
import DesignCore
import Foundation
import GeometryKit
import InspirationKit
import Observation

/// Makes one asset from photos: asks Claude for parts, builds them, shows Claude the result beside the photos, and repeats.
/// Lives outside any window, so it keeps going while the user does something else.
@MainActor @Observable public final class Maker {
  public static let shared = Maker()
  public enum Phase: Equatable { case empty, working, ready, failed(String) }
  public enum Care: String, CaseIterable, Sendable {
    case quick, careful, detailed
    var model: String { self == .quick ? "sonnet" : "opus" }
    var effort: String { self == .quick ? "medium" : "high" }
    var reviews: Int { self == .quick ? 1 : 3 }
  }
  public struct Version: Identifiable { public let id = UUID(); public var asset: Asset, title: String, picture: CGImage?; var draft: Draft }
  public typealias Portrait = @MainActor (Asset, FileVault, Double, Double, Int, Bool) async -> CGImage?

  // What the user gives.
  public var photos: [CGImage] = []
  public var name = ""
  public var notes = ""
  /// Width, height, depth in metres; zero when not measured.
  public var measured = Vec3.zero
  /// What sort of thing it is, when the person said, and its other measurements by `ObjectKind.Field.key`: metres, or a count.
  public var kind = ObjectKind.other { didSet { if kind != oldValue { extra = [:]; let shown = Set(kind.fields.compactMap(\.axis)); for a in 0..<3 where !shown.contains(a) { measured[a] = 0 } } } }
  public var extra: [String: Double] = [:]
  public var care = Care.careful
  // What comes out.
  public private(set) var phase = Phase.empty
  public private(set) var step = ""
  public private(set) var live: CGImage?
  public private(set) var versions: [Version] = []
  public var chosen: UUID?
  public private(set) var note = ""
  public private(set) var guessed = ""
  public private(set) var started: Date?
  /// Set when work ended while nobody was looking.
  public var unseen = false
  public var current: Version? { versions.first { $0.id == chosen } ?? versions.last }
  /// The Blender file of the version the person opened to edit by hand, and which version that was.
  public private(set) var handFile: URL?
  @ObservationIgnored private var handBase: UUID?
  /// Shaped by hand in Blender, so Claude's script no longer describes it and Claude cannot continue from it.
  /// The saved library item being edited, which saving then replaces.
  public private(set) var origin: UUID?
  /// False for things Claude did not make, or no longer describes: those can only be edited by hand.
  public var canAsk: Bool { current.map { $0.asset.recipe != nil } ?? false && !editedByHand }
  public var editedByHand: Bool { current.map { $0.draft.mesh != nil && $0.draft.script == nil } ?? false }
  public let vault: FileVault

  @ObservationIgnored private var session: ClaudeSession?
  @ObservationIgnored private var job: Task<Void, Never>?
  @ObservationIgnored private var draft = Draft()
  @ObservationIgnored private var outlines: [Int: Pictures.Outline] = [:]
  /// How far the chosen version was stretched by hand, kept through later changes.
  @ObservationIgnored private var stretch: Vec3?
  @ObservationIgnored private var portrait: Portrait?
  @ObservationIgnored private var drawing = false
  @ObservationIgnored private var lastLive = Date.distantPast
  /// True while the item is being built in Blender rather than from simple parts.
  @ObservationIgnored private var sculpting = false
  /// For tests.
  @ObservationIgnored var tool: URL?
  @ObservationIgnored var blender: URL?
  @ObservationIgnored var blendFolder: URL?

  public init(folder: URL = FileManager.default.temporaryDirectory.appending(path: "nook-maker-files-\(UUID().uuidString)")) { vault = FileVault(directory: folder) }

  public static let maxPhotos = 6
  /// Below this difference between two renders (see `Pictures.difference`) a person sees no change.
  static let visible = 0.008
  public func add(_ i: CGImage) { if photos.count < Self.maxPhotos { photos.append(i) } }
  public func reset() {
    stop(); session = nil
    photos = []; name = ""; notes = ""; measured = .zero; kind = .other; extra = [:]; phase = .empty; step = ""; live = nil; versions = []; chosen = nil; note = ""; guessed = ""; draft = Draft(); outlines = [:]; unseen = false; started = nil; handFile = nil; handBase = nil; origin = nil
  }
  public func stop() {
    job?.cancel(); job = nil; session?.stop(); session = nil
    if phase == .working { phase = versions.isEmpty ? .empty : .ready }
  }

  /// Starts from the photos.
  public func make(_ portrait: @escaping Portrait) {
    sculpting = care == .detailed
    guard !photos.isEmpty || sculpting && !(name + notes).trimmingCharacters(in: .whitespaces).isEmpty, phase != .working else { return }
    self.portrait = portrait; versions = []; chosen = nil; stretch = nil; draft = Draft(); live = nil; note = ""; guessed = ""; session = nil
    run { [self] in
      step = photos.isEmpty ? "Thinking about it…" : photos.count == 1 ? "Studying the photo…" : "Studying the photos…"
      for (k, p) in photos.enumerated() { outlines[k + 1] = await PhotoCutout.subject(p).flatMap(Pictures.outline) }
      var b: [ClaudeSession.Block] = []
      for (k, p) in photos.enumerated() { if let d = Pictures.jpeg(p, pixels: photos.count > 3 ? 1300 : 1900) { b += [.text("Photo \(k + 1):"), .jpeg(d)] } }
      b.append(.text(sculpting ? Instructions.firstBlender(count: photos.count, name: name, size: .init(text: sizeWords), notes: told) : Instructions.first(count: photos.count, name: name, size: .init(text: sizeWords), notes: told)))
      try await ask(b)
      try await keep("First try")
      for n in 1...care.reviews {
        step = photos.isEmpty ? "Looking it over…" : "Comparing it with \(photos.count == 1 ? "the photo" : "the photos")…"
        let before = draft
        try await ask(await review(last: n == care.reviews))
        if before.recipe != draft.recipe || before.materials != draft.materials { try await keep("Check \(n)") }
        if draft.done { break }
      }
      // The last corrections were never looked at, so loose or unusable parts get one more chance.
      let loose = sculpting ? [] : draft.floating()
      if !sculpting, !loose.isEmpty || !draft.problems.isEmpty {
        step = "Tidying up…"; let before = draft
        try await ask([.text("One last check by Nook. \(loose.isEmpty ? "" : "Possibly floating: \(loose.joined(separator: "; ")). ")\(draft.problems.isEmpty ? "" : "Not used because of mistakes: \(draft.problems.joined(separator: "; ")). ")Fix only what is really wrong and send those parts as JSON, or {\"done\": true}.")])
        if before.parts != draft.parts || before.materials != draft.materials { try await keep("Tidied") }
      }
    }
  }
  /// Asks for a change in plain words.
  public func change(_ wish: String, _ portrait: @escaping Portrait) {
    let w = wish.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !w.isEmpty, phase != .working, let base = current, canAsk else { return }
    self.portrait = portrait; chosen = base.id; stretch = base.asset.size / pointwiseMax(RecipeBuilder.size(base.draft.recipe), Vec3(repeating: 1e-6))
    let moved = base.draft.recipe != draft.recipe || base.draft.materials != draft.materials; draft = base.draft; sculpting = draft.script != nil
    run { [self] in
      step = "Making that change…"
      var b: [ClaudeSession.Block] = []
      if session == nil || moved {
        session = nil
        for (k, p) in photos.enumerated() { if let d = Pictures.jpeg(p, pixels: 1300) { b += [.text("Photo \(k + 1):"), .jpeg(d)] } }
        b.append(.text(sculpting ? "This is the script that made the item as it is now:\n```python\n\(draft.script ?? "")\n```" : "This is the item as it is now:\n\(described())"))
      }
      if let s = await sheet(), let d = Pictures.jpeg(s, pixels: 2200) { b += [.text("How it looks now:"), .jpeg(d)] }
      b.append(.text(sculpting ? Instructions.changeBlender(w) : Instructions.change(w)))
      try await ask(b)
      // A change nobody can see is no change: show Claude before and after, once, and ask again.
      let after = asset(draft); var pairs: [[(String, CGImage)]] = [], most = 0.0
      for (yaw, pitch) in [(35.0, 18.0), (-120.0, 10.0)] {
        guard let x = await portrait(base.asset, vault, yaw, pitch, 520, false), let y = await portrait(after, vault, yaw, pitch, 520, false) else { continue }
        most = max(most, Pictures.difference(x, y)); pairs.append([("BEFORE", x), ("AFTER", y)])
      }
      if !pairs.isEmpty, most < Self.visible {
        step = "Making the change easier to see…"
        var again: [ClaudeSession.Block] = []
        if let s = Pictures.sheet(pairs), let d = Pictures.jpeg(s, pixels: 1600) { again.append(.jpeg(d)) }
        again.append(.text(Instructions.unseen(w, sculpting: sculpting)))
        try await ask(again)
      }
      try await keep(String(w.prefix(28)))
    }
  }
  /// Writes the chosen version as a Blender file the person can edit, and returns where it is. Items made in Blender keep their parts and modifiers.
  public func blendFile() async throws -> URL {
    guard let v = current, let tool = blender ?? Blender.find() else { throw BlenderError.notInstalled }
    let built: Blender.Built
    if let s = v.draft.script { built = try await Blender.run(s, tool: tool, save: true) }
    else if v.draft.mesh != nil, let b = handFile, handBase == v.id, FileManager.default.fileExists(atPath: b.path) { return b } // already edited by hand: the same file again
    else {
      // Simple parts: hand Blender the built shape, one object for each material.
      var natural = v.asset; if natural.recipe != nil { natural.size = RecipeBuilder.size(v.draft.recipe) }
      let groups: [[String: Any]] = FurnitureBuilder.build(natural).map { p in
        let f = v.asset.finishes[p.channel]
        return ["name": v.draft.recipe.titles[p.channel] ?? (p.channel.prefix(1).uppercased() + p.channel.dropFirst()), "color": (f?.color ?? RGB("#B9B2A8")).hex, "kind": (f?.kind ?? .paint).rawValue,
                "p": p.positions.map { [Double($0.x), Double(-$0.z), Double($0.y)] }, "i": stride(from: 0, to: p.indices.count - 2, by: 3).map { [Int(p.indices[$0]), Int(p.indices[$0 + 1]), Int(p.indices[$0 + 2])] }]
      }
      built = try await Blender.run(NookPy.fromParts, tool: tool, files: ["parts.json": try JSONSerialization.data(withJSONObject: ["groups": groups])], save: true)
    }
    guard let b = built.blend else { throw BlenderError.other("it did not save a file.") }
    return try place(b, v)
  }
  private func place(_ blend: Data, _ v: Version) throws -> URL {
    let dir = blendFolder ?? AppFolders.root.appending(path: "Blender"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let safe = String(v.asset.name.map { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" ? $0 : "_" }.prefix(50)).trimmingCharacters(in: .whitespaces)
    let u = dir.appending(path: "\(safe.isEmpty ? "Item" : safe) \(v.id.uuidString.prefix(4)).blend")
    try blend.write(to: u); handFile = u; handBase = v.id
    return u
  }
  /// Opens the chosen version in Blender for editing by hand.
  public func openInBlender() {
    guard phase == .ready else { return }
    run { [self] in
      step = "Opening it in Blender…"
      let u = try await blendFile()
      guard let tool = blender ?? Blender.find() else { throw BlenderError.notInstalled }
      if let app = Blender.app(tool) { _ = try? await NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
      else { let p = Process(); p.executableURL = tool; p.arguments = [u.path]; try? p.run() }
    }
  }
  /// Takes in the file as last saved in Blender, as a new version.
  public func bringBack(_ portrait: @escaping Portrait) {
    guard phase == .ready, let u = handFile, let base = versions.first(where: { $0.id == handBase }) else { return }
    self.portrait = portrait; stretch = base.asset.recipe == nil ? Vec3(repeating: 1) : base.asset.size / pointwiseMax(RecipeBuilder.size(base.draft.recipe), Vec3(repeating: 1e-6)); chosen = base.id
    run { [self] in
      step = "Bringing it back from Blender…"
      guard let tool = blender ?? Blender.find() else { throw BlenderError.notInstalled }
      let data = try Data(contentsOf: u)
      let built: Blender.Built
      do { built = try await Blender.run(NookPy.fromBlend, tool: tool, blend: data) }
      catch BlenderError.script(let log) { throw BlenderError.other("the file could not be read back. \(log.split(separator: "\n").last.map(String.init) ?? "")") }
      guard let info = RecipeBuilder.meshInfo(built.mesh) else { throw BlenderError.other("the file has no shape Nook can use.") }
      var d = base.draft
      d.parts = []; d.script = nil; d.mesh = try vault.add(built.mesh, ext: "nookmesh"); d.report = built.report
      d.materials = info.materials.map { m in MaterialDraft(id: m.name, name: m.name, color: RGB(hex: m.color) ?? RGB("#B9B2A8"), kind: MaterialKind(rawValue: m.kind) ?? .paint, photo: nil) }
      draft = d; sculpting = false; session = nil; note = "Brought back from Blender as you saved it."
      try await keep("Edited in Blender"); handBase = versions.last?.id
    }
  }
  /// Opens something made earlier so it can be changed. Its photos are no longer kept.
  /// With `replacing`, saving puts the result in the place of this library item. Catalog items can be opened too, for editing by hand.
  public func reopen(_ a: Asset, files: FileVault, replacing: Bool = false) {
    if case .model = a.source { return }
    let r = a.recipe ?? Recipe()
    reset(); try? files.copy(a.files, to: vault); if replacing { origin = a.id }
    draft.name = a.name; draft.category = a.category; draft.support = a.support; draft.backToWall = a.backToWall; draft.parts = r.parts; draft.script = r.script; draft.mesh = r.mesh; sculpting = r.script != nil
    draft.materials = a.finishes.keys.sorted().map { MaterialDraft(id: $0, name: r.titles[$0] ?? $0, color: a.finishes[$0]!.color, kind: a.finishes[$0]!.kind, photo: nil) }
    name = a.name; versions = [Version(asset: a, title: "As it was", picture: nil, draft: draft)]; chosen = versions[0].id; phase = .ready
  }

  /// Changes by hand: name, size, kind.
  public func adjust(_ f: (inout Asset) -> Void) {
    guard let id = current?.id, let i = versions.firstIndex(where: { $0.id == id }) else { return }
    f(&versions[i].asset)
  }
  /// Draws the chosen version from any side.
  public func look(_ yaw: Double, _ pitch: Double, _ pixels: Int, _ portrait: Portrait) async -> CGImage? {
    guard let a = current?.asset else { return nil }
    return await portrait(a, vault, yaw, pitch, pixels, true)
  }

  private func run(_ work: @escaping @MainActor () async throws -> Void) {
    phase = .working; started = Date(); unseen = false
    job = Task { [weak self] in
      do { try await work(); guard !Task.isCancelled else { return }; self?.end(nil) } catch { if !Task.isCancelled { self?.end(error) } }
    }
  }
  private func end(_ e: (any Error)?) {
    step = ""; unseen = true; job = nil
    if let e { session = nil; let t = e.localizedDescription; if versions.isEmpty { phase = .failed(t) } else { phase = .ready; note = "\(t) The last good version is kept." } } else { phase = .ready }
  }

  private var sizeWords: String {
    var all = [(measured.x, "wide"), (measured.z, "deep"), (measured.y, "high")].filter { $0.0 > 0 }.map { "\(String(format: "%.1f", $0.0 * 100)) cm \($0.1) overall" }
    for f in kind.fields where f.axis == nil { if let v = extra[f.key], v > 0 { all.append(f.count ? "\(f.key) \(Int(v))" : "\(f.key) \(String(format: "%.1f", v * 100)) cm") } }
    return all.joined(separator: ", ")
  }
  /// The person's description, starting with what sort of thing they said it is.
  private var told: String {
    [kind.words.isEmpty ? "" : "It is \(kind.words).", notes.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: " ")
  }
  private func ask(_ blocks: [ClaudeSession.Block]) async throws {
    if session == nil {
      guard let t = tool ?? ClaudeSession.find() else { throw ClaudeError.notInstalled }
      session = try ClaudeSession(tool: t, model: sculpting ? "opus" : care.model, effort: sculpting ? "high" : care.effort, system: sculpting ? Instructions.blender : Instructions.system)
    }
    let base = draft, waiting = step
    session?.onRetry = { [weak self] in self?.step = "Claude is busy. Trying again…" }
    session?.onText = { [weak self] t in self?.preview(t, base) }
    let said = try await session!.send(blocks)
    if sculpting { try await sculpt(said); return }
    do { try draft.apply(said) } catch {
      step = waiting
      try draft.apply(try await session!.send([.text("That was not one valid JSON object. Send the same content again as exactly one JSON object and nothing else.")]))
    }
    if !draft.note.isEmpty { note = draft.note }; if !draft.guessed.isEmpty { guessed = draft.guessed }
    guard !draft.parts.isEmpty else { throw ClaudeError.other("it did not describe any parts. Try a clearer photo of just the item.") }
  }
  /// Builds Claude's script in Blender. A script that fails goes back with Blender's own words, twice at most.
  private func sculpt(_ first: String) async throws {
    var said = first, tries = 0, d = draft
    while true {
      guard d.read(said) else {
        guard tries < 2 else { throw ClaudeError.other("its answer could not be read.") }
        tries += 1; said = try await session!.send([.text(Instructions.unread)]); continue
      }
      if d.script == draft.script, d.mesh != nil { draft = d; break } // nothing new to build
      guard let b = blender ?? Blender.find() else { throw BlenderError.notInstalled }
      step = "Building it in Blender…"
      do {
        let built = try await Blender.run(d.script ?? "", tool: b)
        guard let info = RecipeBuilder.meshInfo(built.mesh) else { throw BlenderError.script("The model file was damaged. Send the script again.") }
        d.mesh = try vault.add(built.mesh, ext: "nookmesh"); d.report = built.report
        d.materials = info.materials.map { m in MaterialDraft(id: m.name, name: m.name, color: RGB(hex: m.color) ?? RGB("#B9B2A8"), kind: MaterialKind(rawValue: m.kind) ?? .paint, photo: nil) }
        draft = d; break
      } catch let e as BlenderError {
        guard case .script(let log) = e, tries < 2 else { throw e }
        tries += 1; step = "Fixing a mistake in the model…"
        said = try await session!.send([.text(Instructions.broken(log))])
      }
    }
    if !draft.note.isEmpty { note = draft.note }; if !draft.guessed.isEmpty { guessed = draft.guessed }
  }
  /// Draws what has been described so far while the answer is still arriving.
  private func preview(_ text: String, _ base: Draft) {
    if sculpting { if text.contains("```python") { step = "Writing the model…" }; return }
    guard !drawing, Date().timeIntervalSince(lastLive) > 0.6 else { return }
    lastLive = Date()
    guard let o = Draft.partial(text) else { return }
    var d = base; d.merge(o)
    if let p = (o["parts"] as? [[String: Any]])?.last?["id"] as? String { step = "Shaping the \(p.replacingOccurrences(of: "_", with: " "))…" }
    guard !d.parts.isEmpty else { return }
    drawing = true
    Task { let a = asset(d); if let i = await portrait?(a, vault, 32, 18, 700, true), phase == .working { live = i }; drawing = false }
  }
  private func keep(_ title: String) async throws {
    try Task.checkCancellation()
    let a = asset(draft), p = await portrait?(a, vault, 32, 18, 700, true)
    try Task.checkCancellation()
    live = p; let v = Version(asset: a, title: title, picture: p, draft: draft); versions.append(v); chosen = v.id
  }

  /// The finished piece: real size from the parts, put right by whatever the user measured.
  func asset(_ d: Draft) -> Asset {
    let r = d.recipe, natural = RecipeBuilder.size(r); var size = natural
    if let stretch { size = natural * stretch }
    let known = stretch != nil ? [] : (0..<3).filter { measured[$0] > 0 && natural[$0] > 1e-6 }
    if !known.isEmpty { let k = known.map { measured[$0] / natural[$0] }.reduce(0, +) / Double(known.count); size = natural * k; for a in known { size[a] = measured[a] } }
    var finishes: [String: Finish] = [:]
    for m in d.materials {
      var f = Finish(m.color, m.kind)
      if let c = m.photo, photos.indices.contains(c.photo - 1), let i = Pictures.flatten(photos[c.photo - 1], c.corners), let j = Pictures.jpeg(i, pixels: 1400), let n = try? vault.add(j, ext: "jpg") { f.image = n; f.imageWidth = c.width.map { $0 / 100 } }
      finishes[m.id] = f
    }
    let old = versions.first?.asset
    for (k, f) in old?.finishes ?? [:] where finishes[k] != nil && finishes[k]?.image == nil && f.image != nil { finishes[k]?.image = f.image; finishes[k]?.imageWidth = f.imageWidth }
    // A whole sentence typed under "What is it?" is a description, not a name.
    let wordy = name.count > 36 || name.split(separator: " ").count > 5
    let title = name.isEmpty || wordy && !d.name.isEmpty ? (d.name.isEmpty ? "My item" : d.name) : name
    let mount: Double = d.support == .wall ? max(0.1, 1.5 - size.y / 2) : d.support == .ceiling ? max(0.2, 2.6 - size.y) : 0
    let kept = stretch == nil || current?.draft.support != d.support || current?.draft.category != d.category ? nil : current?.asset // type and place chosen by hand
    return Asset(name: title, category: kept?.category ?? kind.category ?? d.category, source: .recipe(r), size: size, minSize: size * 0.4, maxSize: size * 2.5, support: kept?.support ?? d.support, mountHeight: kept?.mountHeight ?? mount,
                 backToWall: d.backToWall || d.support == .wall, tags: ["from photos"], finishes: finishes)
  }

  private func sheet() async -> CGImage? {
    guard let portrait else { return nil }
    let a = asset(draft); var clay = a
    clay.finishes = a.finishes.mapValues { _ in Finish(RGB("#A9A39A"), .paint) }
    func shot(_ x: Asset, _ y: Double, _ p: Double) async -> CGImage? { await portrait(x, vault, y, p, 640, false) }
    var pairs: [(String, CGImage)] = []
    for v in draft.views.prefix(4) where photos.indices.contains(v.photo - 1) {
      pairs.append(("PHOTO \(v.photo)", photos[v.photo - 1])); if let i = await shot(a, v.yaw, v.pitch) { pairs.append(("RENDER from yaw \(Int(v.yaw)) pitch \(Int(v.pitch))", i)) }
    }
    var views: [(String, CGImage)] = []
    for (t, x, y, p) in [("front", a, 0.0, 5.0), ("+x side", a, 90, 5), ("back", a, 180, 5), ("above", a, 0, 85), ("clay", clay, 35, 20), ("clay, other side", clay, -145, 20)] { if let i = await shot(x, y, p) { views.append((t, i)) } }
    var rows: [[(String, CGImage)]] = stride(from: 0, to: pairs.count, by: 4).map { Array(pairs[$0..<min(pairs.count, $0 + 4)]) }
    rows += stride(from: 0, to: views.count, by: 4).map { Array(views[$0..<min(views.count, $0 + 4)]) }
    return Pictures.sheet(rows)
  }
  private func review(last: Bool) async -> [ClaudeSession.Block] {
    let s = RecipeBuilder.size(draft.recipe) * 100
    if sculpting { return await reviewSculpt(last: last) }
    var t = ["Measured: \(String(format: "%.1f wide, %.1f high, %.1f deep", s.x, s.y, s.z)) cm as described\(sizeWords.isEmpty ? "" : "; the person measured \(sizeWords)"), \(RecipeBuilder.triangles(draft.recipe)) triangles."]
    if RecipeBuilder.triangles(draft.recipe) > 60_000 { t.append("That is too detailed; use fewer copies, ribs or leaves.") }
    for v in draft.views.prefix(4) { if let o = outlines[v.photo], let i = await portrait?(asset(draft), vault, v.yaw, v.pitch, 400, true), let r = Pictures.outline(i) { t.append("Photo \(v.photo), \(Pictures.compare(o, r)). Ignore this if the cut-out may include other objects; act on differences above 8%.") } }
    let f = draft.floating(); if !f.isEmpty { t.append("Possibly floating: \(f.prefix(12).joined(separator: "; ")).") }
    if !draft.problems.isEmpty { t.append("Not used because of mistakes: \(draft.problems.prefix(15).joined(separator: "; ")).") }
    var b: [ClaudeSession.Block] = []
    if let i = await sheet(), let d = Pictures.jpeg(i, pixels: 2300) { b.append(.jpeg(d)) }
    return b + [.text(Instructions.review(t.joined(separator: "\n"), last: last))]
  }
  private func reviewSculpt(last: Bool) async -> [ClaudeSession.Block] {
    let s = RecipeBuilder.size(draft.recipe) * 100
    var t = ["Blender's report: \(draft.report)", "Outside size: \(String(format: "%.1f wide, %.1f high, %.1f deep", s.x, s.y, s.z)) cm\(sizeWords.isEmpty ? "" : "; the person measured \(sizeWords)")."]
    for v in draft.views.prefix(4) { if let o = outlines[v.photo], let i = await portrait?(asset(draft), vault, v.yaw, v.pitch, 400, true), let r = Pictures.outline(i) { t.append("Photo \(v.photo), \(Pictures.compare(o, r)). Ignore this if the cut-out may include other objects; act on differences above 8%.") } }
    var b: [ClaudeSession.Block] = []
    if let i = await sheet(), let d = Pictures.jpeg(i, pixels: 2300) { b.append(.jpeg(d)) }
    return b + [.text(Instructions.reviewBlender(t.joined(separator: "\n"), last: last))]
  }
  private func described() -> String {
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let parts = (try? e.encode(draft.parts)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    let m = draft.materials.map { "{\"id\":\"\($0.id)\",\"name\":\"\($0.name)\",\"color\":\"\($0.color.hex)\",\"kind\":\"\($0.kind.rawValue)\"}" }.joined(separator: ",")
    return "{\"name\":\"\(draft.name)\",\"category\":\"\(draft.category.rawValue)\",\"support\":\"\(draft.support.rawValue)\",\"materials\":[\(m)],\"parts\":\(parts)}"
  }
}
