import AppKit
import DesignCore
import InspirationKit
import PlanKit
import simd
import UniformTypeIdentifiers

/// The line drawn over a known length, in image pixels so it stays on the picture.
struct Calibration: Equatable {
  var points: [Vec2] = []
  var text = ""
  /// Using a door as a rough guide.
  var door = false
  var settled = false
  var pixels: Double? { points.count == 2 && simd_distance(points[0], points[1]) > 3 ? simd_distance(points[0], points[1]) : nil }
  mutating func move(_ i: Int, to p: Vec2) {
    if points.indices.contains(i) { points[i] = p } else if i == points.count { points.append(p) }
  }
  mutating func released(slip: Double) {
    if points.count == 2 && simd_distance(points[0], points[1]) <= slip { points.removeLast() }
    settled = points.count == 2
  }
}
/// A new scale waiting for the user to say what happens to walls already drawn.
struct PendingScale { var metresPerPixel: Double, fixed: Vec2, factor: Double, rough: Bool }

struct DraftReview {
  var draft: PlanDraft
  var walls: Set<Int> = [], openings: Set<Int> = []
  /// Walls already in the plan. Shown faintly and never added twice.
  var drawn: Set<Int> = []
  var outlined = false
  static let sure = 0.5
}

extension PlanEditor {
  // MARK: Import

  static let imageTypes: [UTType] = [.png, .jpeg, .heic, .webP, .tiff, .pdf]
  static let doorWidth = 0.81

  func chooseImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = Self.imageTypes; panel.prompt = "Use this plan"; panel.message = "Choose a picture or PDF of your floor plan"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    importImage(url)
  }
  func importImage(_ url: URL) {
    Task {
      let data = await Task.detached { url.startAccessingSecurityScopedResource() ? { defer { url.stopAccessingSecurityScopedResource() }; return try? Data(contentsOf: url) }() : try? Data(contentsOf: url) }.value
      if let data { await importImage(data) } else { workspace.toast = "That file could not be read." }
    }
  }
  /// Places an image under the plan and goes straight to setting its scale.
  func importImage(_ data: Data) async {
    let vault = session.vault
    let loaded: (image: CGImage, file: String)? = await Task.detached {
      guard let i = ImageLoader.load(data), let png = ImageLoader.png(i), let f = try? vault.add(png, ext: "png") else { return nil }
      return (i, f)
    }.value
    guard let loaded else { workspace.toast = "That does not look like a picture or PDF Nook can read. Try PNG, JPG, HEIC or PDF."; return }
    image = loaded.image; imageFile = loaded.file; draft = nil; tool = .select
    // Until the scale is set, guess that the long edge is about 12 m.
    let px = Vec2(Double(loaded.image.width), Double(loaded.image.height)), mpp = 12 / max(px.x, px.y)
    let middle = plan.bounds.map { ($0.min + $0.max) / 2 } ?? .zero
    edit("Add plan image") { $0.underlay = Underlay(file: loaded.file, pixelSize: px, origin: middle - px * mpp / 2, metresPerPixel: mpp) }
    fit(); tool = .calibrate; calibration = Calibration()
    lookQuietly()
  }
  func paste(_ board: NSPasteboard = .general) -> Bool {
    if let u = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first { importImage(u); return true }
    for t in [NSPasteboard.PasteboardType.pdf, .png, .tiff, .init("public.jpeg"), .init("public.heic")] {
      if let d = board.data(forType: t) { Task { await importImage(d) }; return true }
    }
    return false
  }
  func drop(_ providers: [NSItemProvider]) -> Bool {
    if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
      _ = p.loadObject(ofClass: URL.self) { u, _ in Task { @MainActor in if let u { self.importImage(u) } } }
      return true
    }
    for p in providers {
      guard let t = [UTType.pdf, .image].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { continue }
      p.loadDataRepresentation(forTypeIdentifier: t.identifier) { d, _ in
        Task { @MainActor in if let d { await self.importImage(d) } else { self.workspace.toast = "That picture could not be read." } }
      }
      return true
    }
    return false
  }
  /// Loads the saved image after opening a project, undo or redo.
  func loadImage() async {
    guard let f = plan.underlay?.file else { image = nil; imageFile = nil; quiet = nil; draft = nil; if tool == .calibrate || tool == .moveImage { tool = .select }; return }
    guard f != imageFile else { return }
    imageFile = f
    let vault = session.vault
    let i = await Task.detached { vault.data(f).flatMap { ImageLoader.load($0) } }.value
    if imageFile == f { image = i; if i == nil { workspace.toast = "The plan image is missing from this project." } else if plan.underlay?.calibrated == false { lookQuietly() } }
  }
  func removeImage() {
    edit("Remove plan image") { $0.underlay = nil }
    image = nil; imageFile = nil; quiet = nil; draft = nil; tool = .select
  }

  func imageCorners(_ u: Underlay) -> [Vec2] { [.zero, [u.pixelSize.x, 0], u.pixelSize, [0, u.pixelSize.y]].map(u.planPoint(pixel:)) }

  func editUnderlay(_ name: String, coalesce: String? = nil, _ body: (inout Underlay) -> Void) {
    edit(name, coalesce: coalesce) { p in if var u = p.underlay { body(&u); p.underlay = u } }
  }
  /// Turns the image about its middle.
  func rotateImage(to angle: Double, coalesce: String? = nil) { editUnderlay("Rotate image", coalesce: coalesce) { Self.turn(&$0, to: angle) } }
  private static func turn(_ u: inout Underlay, to angle: Double) {
    let c = u.planPoint(pixel: u.pixelSize / 2)
    u.rotation = angle
    u.origin += c - u.planPoint(pixel: u.pixelSize / 2)
  }

  // MARK: Scale

  func calibrateDown(_ p: Vec2) {
    guard let u = plan.underlay else { return }
    let q = u.pixel(planPoint: p), reach = 14 / scale / u.metresPerPixel
    if calibration.points.count < 2 {
      calibration.points.append(q)
      beginCalibrationDrag(calibration.points.count == 1 ? 1 : calibration.points.count - 1)
    } else {
      // A click anywhere moves the nearer end, so a slip is easy to fix.
      let i = simd_distance(calibration.points[0], q) <= simd_distance(calibration.points[1], q) ? 0 : 1
      if simd_distance(calibration.points[i], q) > reach { calibration.points[i] = q }
      beginCalibrationDrag(i)
    }
  }
  /// Metres per pixel from the typed length, when it makes sense.
  var typedScale: Double? {
    guard let px = calibration.pixels, let v = Length.parse(calibration.text, bare: units == .imperial ? .feet : .metres), v >= 0.2, v <= 200 else { return nil }
    return v / px
  }
  /// Size of the home in pixels: what detection found, else walls already drawn, else nothing.
  var homePixels: Vec2? {
    if let d = quiet?.draft, quiet?.file == plan.underlay?.file, d.walls.count >= 4 {
      let t = (d.walls.map(\.thickness).max() ?? 0), p = d.walls.flatMap { [$0.a, $0.b] }
      return p.reduce(p[0]) { simd_max($0, $1) } - p.reduce(p[0]) { simd_min($0, $1) } + Vec2(t, t)
    }
    if let u = plan.underlay, let s = PlanMetrics.overall(plan) { return s / u.metresPerPixel }
    return nil
  }
  /// A sentence that lets the user sanity-check a scale.
  func sizeCheck(_ mpp: Double) -> String {
    guard let u = plan.underlay else { return "" }
    if let h = homePixels { return "Your home would be about \(text(h.x * mpp)) × \(text(h.y * mpp)) overall." }
    return "The whole picture would be \(text(u.pixelSize.x * mpp)) × \(text(u.pixelSize.y * mpp))."
  }
  /// Scale read from sizes printed on the plan.
  var printedScale: Double? { quiet?.file == plan.underlay?.file ? quiet?.draft.metresPerPixel : nil }

  func applyScale(_ mpp: Double, rough: Bool = false) {
    guard let u = plan.underlay, mpp > 0, mpp.isFinite else { return }
    let fixed = u.planPoint(pixel: calibration.points.first ?? u.pixelSize / 2), p = PendingScale(metresPerPixel: mpp, fixed: fixed, factor: mpp / u.metresPerPixel, rough: rough)
    if !plan.walls.isEmpty && abs(p.factor - 1) > 0.002 { pendingScale = p } else { finishScale(p, walls: false) }
  }
  func finishScale(_ s: PendingScale, walls: Bool) {
    let straight = plan.walls.isEmpty && quiet?.file == plan.underlay?.file ? plan.underlay.flatMap { straightened($0, quiet?.draft) } : nil
    session.edit("Set scale") { p in
      guard let u = p.plan.underlay else { return }
      if walls {
        PlanEdits.scale(&p.plan, by: s.factor, about: s.fixed)
        for d in p.designs.indices { for i in p.designs[d].items.indices { p.designs[d].items[i].position = s.fixed + (p.designs[d].items[i].position - s.fixed) * s.factor } }
      }
      p.plan.underlay?.metresPerPixel = s.metresPerPixel
      p.plan.underlay?.origin = s.fixed + (u.origin - s.fixed) * s.factor
      p.plan.underlay?.calibrated = true
      if let straight, var v = p.plan.underlay { Self.turn(&v, to: straight); p.plan.underlay = v }
    }
    pendingScale = nil; calibration = Calibration(); fit()
    tool = plan.walls.isEmpty ? .wall : .select
    if plan.walls.isEmpty { findWalls() }
    workspace.toast = s.rough ? "Rough scale set from a door. Check it against a real measurement when you can." : "Scale set. \(sizeCheck(s.metresPerPixel))"
  }

  // MARK: Detected walls

  private func lookQuietly() {
    guard let image, let file = imageFile else { return }
    detection?.cancel()
    detection = Task {
      let d = await Task.detached(priority: .utility) { await PlanExtractor.draft(image) }.value
      if !Task.isCancelled, imageFile == file { quiet = (file, d) }
    }
  }
  func findWalls(outlined: Bool = false) {
    guard let u = plan.underlay, let image, let file = imageFile else { return }
    guard u.calibrated else { tool = .calibrate; workspace.toast = "Set the scale first, so the walls come out the right size."; return }
    tool = .select; selection = nil; finding = true
    Task {
      let ready = !outlined && quiet?.file == file ? quiet?.draft : nil
      let d: PlanDraft
      if let ready { d = ready } else { d = await Task.detached { await PlanExtractor.draft(image, outlinedWalls: outlined) }.value }
      finding = false
      guard plan.underlay?.file == file, !Task.isCancelled else { return }
      review(d, outlined: outlined)
    }
  }
  /// Rotation that makes the detected walls run straight across and down, for photos taken at a slight angle.
  func straightened(_ u: Underlay, _ d: PlanDraft?) -> Double? {
    var sum = 0.0, total = 0.0
    for w in d?.walls ?? [] where w.confidence >= DraftReview.sure {
      let v = w.b - w.a, l = simd_length(v), a = atan2(v.y, v.x), off = a - (a / (.pi / 2)).rounded() * .pi / 2
      if abs(off) < 0.18 { sum += off * l; total += l }
    }
    guard total > 0 else { return nil }
    let target = (u.rotation / (.pi / 2)).rounded() * .pi / 2 + sum / total
    return abs(target - u.rotation) > 0.0015 ? target : nil
  }
  func review(_ d: PlanDraft, outlined: Bool) {
    if plan.walls.isEmpty, let u = plan.underlay, let a = straightened(u, d) { rotateImage(to: a) }
    guard let u = plan.underlay else { return }
    var r = DraftReview(draft: d, outlined: outlined)
    r.drawn = DraftMerge.alreadyDrawn(d, u, in: plan)
    r.walls = Set(d.walls.indices.filter { d.walls[$0].confidence >= DraftReview.sure }).subtracting(r.drawn)
    r.openings = Set(d.openings.indices.filter { d.openings[$0].confidence >= DraftReview.sure })
    draft = r
  }
  func draftLine(_ o: PlanDraft.OpeningDraft) -> (a: Vec2, b: Vec2)? {
    guard let d = draft?.draft, let u = plan.underlay, d.walls.indices.contains(o.wall) else { return nil }
    let w = d.walls[o.wall], l = simd_distance(w.a, w.b)
    guard l > 0 else { return nil }
    let e = (w.b - w.a) / l, m = w.a + e * o.offset
    return (u.planPoint(pixel: m - e * o.width / 2), u.planPoint(pixel: m + e * o.width / 2))
  }
  func toggleDraft(_ at: CGPoint) {
    guard var r = draft, let u = plan.underlay else { return }
    let p = toPlan(at), reach = 10 / scale
    if let i = r.draft.openings.indices.first(where: { i in
      r.walls.contains(r.draft.openings[i].wall) && draftLine(r.draft.openings[i]).map { simd_distance(Geo.closest(on: $0.a, $0.b, to: p).point, p) < reach } ?? false }) {
      r.openings.formSymmetricDifference([i])
    } else {
      let d = r.draft.walls.indices.filter { !r.drawn.contains($0) }.map { i in
        let l = DraftMerge.line(r.draft.walls[i], u); return (i, simd_distance(Geo.closest(on: l.a, l.b, to: p).point, p), r.draft.walls[i].thickness * u.metresPerPixel / 2) }
      if let n = d.filter({ $0.1 < reach + $0.2 }).min(by: { $0.1 < $1.1 }) { r.walls.formSymmetricDifference([n.0]) }
    }
    draft = r
  }
  func selectAllDraft() {
    guard var r = draft else { return }
    r.walls = Set(r.draft.walls.indices).subtracting(r.drawn); r.openings = Set(r.draft.openings.indices); draft = r
  }
  func acceptDraft() {
    guard let r = draft, let u = plan.underlay else { return }
    edit("Add detected walls") {
      DraftMerge.add(r.draft, walls: r.walls, openings: r.openings, underlay: u, height: newHeight, to: &$0)
      // Printed words would show through the room names.
      $0.underlay?.opacity = min(u.opacity, 0.25)
    }
    draft = nil; tool = .select
    workspace.toast = "Added \(r.walls.count) walls. Check them against the picture, then drag anything that is off."
  }

  // MARK: Reuse

  func savePlan(_ name: String) {
    do {
      if let f = plan.underlay?.file { try session.vault.copy([f], to: library.vault) }
      let saved = SavedPlan(name: name, project: session.project)
      try session.vault.copy((saved.fixtures ?? []).reduce(into: Set<String>()) { $0.formUnion($1.asset.files) }, to: library.vault)
      library.edit { $0.plans.append(saved) }
      workspace.toast = library.saveError.map { "Could not save: \($0)" } ?? "Saved “\(name)” to your library"
    } catch { workspace.toast = "Could not save the plan: \(error.localizedDescription)" }
  }
  func usePlan(_ s: SavedPlan) {
    do {
      if let f = s.plan.underlay?.file { try library.vault.copy([f], to: session.vault) }
      try library.vault.copy((s.fixtures ?? []).reduce(into: Set<String>()) { $0.formUnion($1.asset.files) }, to: session.vault)
      session.edit("Use saved plan") { p in p.plan = s.plan; RoomDetector.update(&p.plan); p.design.useFixtures(s.fixtures ?? []) }
      tidySelection()
      tool = .select; fit()
    } catch { workspace.toast = "Could not open that plan: \(error.localizedDescription)" }
  }
}
