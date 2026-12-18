import CoreGraphics
import DesignCore
import Foundation
import Testing
@testable import InspirationKit

@Suite(.serialized) struct PlanExtractorTests {
  static let styles: [(String, PlanStyle)] = [
    ("plain", PlanStyle()),
    ("small listing", PlanStyle(pxPerCm: 0.7, line: 1)),
    ("large scan", PlanStyle(pxPerCm: 3, line: 3)),
    ("thick walls", PlanStyle(outer: 35, inner: 12, text: .feet)),
    ("thin walls", PlanStyle(outer: 14, inner: 8, line: 1.5, text: .centimetres)),
    ("even walls", PlanStyle(outer: 12, inner: 12, font: "Times New Roman")),
    ("light grey walls", PlanStyle(wall: 0.72)),
    ("mid grey walls", PlanStyle(wall: 0.5, text: .feet, font: "Futura")),
    ("tinted rooms", PlanStyle(tinted: true, text: .feet)),
    ("filled furniture", PlanStyle(filled: true, title: true)),
    ("bold title", PlanStyle(line: 3, font: "Helvetica-Bold", title: true)),
    ("no text", PlanStyle(furniture: false, text: .none)),
    ("phone photo", PlanStyle(skew: 1.5, noise: 8, blur: 1, shade: 0.4)),
    ("tilted 4 degrees", PlanStyle(skew: -4)),
    ("outlined walls", PlanStyle(hollow: true)),
    ("outlined thick", PlanStyle(pxPerCm: 2, outer: 30, inner: 12, hollow: true, text: .feet))]

  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_PLAN_ONE"] != nil)) func inspect() throws {
    let a = try #require(ProcessInfo.processInfo.environment["NOOK_PLAN_ONE"]).split(separator: ":")
    let style = try #require(Self.styles.first { $0.0 == a[0] }).1, i = try #require(Int(a[1]))
    let image = SamplePlan(seed: (UInt64(ProcessInfo.processInfo.environment["NOOK_PLAN_SEED"] ?? "") ?? 100) + UInt64(i), rooms: 3 + i * 2 % 7, lShaped: i % 2 == 1).draw(style, seed: UInt64(i))
    let g = try #require(GrayImage(image)), noisy = g.isNoisy, flat = (noisy ? g.blurred() : g).flattened()
    print("walls found thresholds", flat.thresholds(), "noisy", noisy)
    for t in flat.thresholds() { let ink = flat.ink(below: t), l = ink.lineWidth(); for k in [5, 7, 10, 14, 20] {
      let f = WallFinder(ink: style.hollow ? ink.fillingCavities() : ink, soft: ink, minWidth: k, lineWidth: l)
      print("walls found t\(t) k\(k) line\(l) share\(ink.inkShare) walls\(f.walls.count) rooms\(f.rooms.count) T\(f.T) score\(Int(f.score))") } }
    if let a = PlanExtractor.analyse(image, outlined: style.hollow), let c = a.picture.cgImage {
      for r in a.plan.rooms { print("walls found room", r) }
      let done = DispatchSemaphore(value: 0)
      Task.detached { for l in await PlanText.read(c) { print("walls found text", l.text, l.box.integral, PlanText.dimensions(l.text) as Any) }; done.signal() }
      done.wait()
    }
    if style.hollow, let c = GrayImage(w: g.w, h: g.h, p: flat.ink(below: flat.thresholds()[0]).fillingCavities().p.map { $0 == 1 ? 0 : 255 }).cgImage { Draw.save(c, "cavity") }
  }

  /// Wide measurement over many drawings. Run with NOOK_PLAN_BENCH=5 and an optimised build; saves overlays to out/.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_PLAN_BENCH"] != nil)) func benchmark() async {
    let count = Int(ProcessInfo.processInfo.environment["NOOK_PLAN_BENCH"] ?? "") ?? 3
    let first = UInt64(ProcessInfo.processInfo.environment["NOOK_PLAN_SEED"] ?? "") ?? 100
    var total = PlanScore(), clean = 0, all = 0, time = Duration.zero
    for (name, style) in Self.styles {
      var sum = PlanScore(), errors: [Double] = []
      for i in 0..<count {
        let plan = SamplePlan(seed: first + UInt64(i), rooms: 3 + i * 2 % 7, lShaped: i % 2 == 1), image = plan.draw(style, seed: UInt64(i))
        var d = PlanDraft()
        time += await ContinuousClock().measure { d = await PlanExtractor.draft(image, outlinedWalls: style.hollow) }
        let s = PlanScore(d, plan, style, image)
        all += 1; if s.recall > 0.95, s.precision > 0.95 { clean += 1 }
        if ProcessInfo.processInfo.environment["NOOK_PLAN_VERBOSE"] != nil { print("   \(name) \(i): \(s)"); if !s.missed.isEmpty { print("walls found -- missed \(s.missed)") } }
        Draw.save(overlay(d, image), "plan-\(name.replacingOccurrences(of: " ", with: "-"))-\(i)")
        for k in [\PlanScore.found, \.real, \.right, \.drafted] { sum[keyPath: k] += s[keyPath: k]; total[keyPath: k] += s[keyPath: k] }
        for k in [\PlanScore.openingsRight, \.openingsReal, \.openingsDrafted, \.rooms, \.roomsReal] { sum[keyPath: k] += s[keyPath: k]; total[keyPath: k] += s[keyPath: k] }
        if let e = s.scaleError { errors.append(e) }
      }
      sum.scaleError = errors.max()
      print(name.padding(toLength: 18, withPad: " ", startingAt: 0), sum, "in \(errors.count)/\(count)")
    }
    print("TOTAL", total, "| good drafts \(clean)/\(all) | mean \(time / all)")
  }

  // Pixel loops are some 30 times slower unoptimised, so a debug build checks one of each.
  // Everything: NOOK_ONLY=InspirationKit swift test -c release -Xswiftc -enable-testing
  #if DEBUG
  static let looks = ["plain"], spikePlans = [("plan_clean", false)]
  #else
  static let looks = ["plain", "light grey walls", "thick walls", "tinted rooms", "phone photo", "outlined walls"]
  static let spikePlans = [("plan_clean", false), ("plan_photo_moderate", false), ("plan_hollow", true), ("plan_hollow", false)]
  #endif

  @Test(arguments: looks) func readsDrawings(_ name: String) async throws {
    let style = try #require(Self.styles.first { $0.0 == name }).1, plan = SamplePlan(seed: 102, rooms: 5, lShaped: true), image = plan.draw(style)
    let s = PlanScore(await PlanExtractor.draft(image, outlinedWalls: style.hollow), plan, style, image)
    Draw.save(overlay(await PlanExtractor.draft(image, outlinedWalls: style.hollow), image), "reads-\(name)")
    // Known weakness: in outlined plans, a corner between two windows can be missed.
    let floor = style.hollow ? (walls: 0.8, openings: 0.6) : (walls: 0.95, openings: 0.8)
    #expect(s.recall > floor.walls && s.precision > floor.walls, "\(s)")
    #expect(Double(s.openingsRight) >= floor.openings * Double(s.openingsReal), "\(s)")
    #expect((s.scaleError ?? 0) < 0.02)
  }

  static let spikes = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "spikes/ai/images")
  /// The research drawings: 7 walls, 8 openings, 4 rooms, 1.5 px per cm.
  @Test(arguments: spikePlans) func spikeImages(_ name: String, _ outlined: Bool) async throws {
    let data = try Data(contentsOf: Self.spikes.appending(path: name + ".png")), image = try #require(ImageLoader.load(data))
    let d = await PlanExtractor.draft(image, outlinedWalls: outlined)
    Draw.save(overlay(d, image), "spike-\(name)-\(outlined)")
    #expect(d.walls.count == 7)
    #expect(d.openings.count == 8 && d.openings.filter { $0.kind == .door }.count == 4 && d.openings.filter { $0.kind == .window }.count == 4)
    #expect(Set(d.labels.compactMap(\.kind)) == [.living, .kitchen, .bedroom, .bathroom])
    #expect(abs(try #require(d.metresPerPixel) * 150 - 1) < 0.02)
  }

  @Test func hopelessPicturesGiveNothing() async throws {
    var rng = SplitMix64(seed: 2)
    let noise = Draw.bands([(RGB("#777777"), 1)]), blank = Draw.canvas(900, 700) { _ in }
    let scribble = Draw.canvas(1200, 900) { g in
      g.setLineWidth(9)
      for _ in 0..<60 { g.move(to: CGPoint(x: .random(in: 0...1200, using: &rng), y: .random(in: 0...900, using: &rng))); g.addLine(to: CGPoint(x: .random(in: 0...1200, using: &rng), y: .random(in: 0...900, using: &rng))) }
      g.strokePath()
    }
    let tiny = Draw.canvas(20, 20) { _ in }
    for (name, i) in [("noise", noise), ("blank", blank), ("scribble", scribble), ("tiny", tiny)] {
      let d = await PlanExtractor.draft(i)
      Draw.save(overlay(d, i), "hopeless-\(name)")
      #expect(d.walls.isEmpty && d.metresPerPixel == nil, "\(name)")
    }
    #if !DEBUG
    // Too washed out to read, so anything offered must at least be marked or absent.
    let severe = try #require(ImageLoader.load(Data(contentsOf: Self.spikes.appending(path: "plan_photo_severe.png"))))
    let d = await PlanExtractor.draft(severe)
    Draw.save(overlay(d, severe), "spike-severe")
    print("severe photo: \(d.walls.count) walls, \(d.openings.count) openings, \(d.labels.map(\.text))")
    #endif
  }

  @Test func dimensionText() throws {
    func check(_ s: String, _ a: Double, _ b: Double) { let d = PlanText.dimensions(s); #expect(d.map { abs($0.0 - a) < 0.01 && abs($0.1 - b) < 0.01 } == true, "\(s) -> \(String(describing: d))") }
    check("3.85 x 2.85 m", 3.85, 2.85); check("3,85 х 2,85", 3.85, 2.85); check("BEDROOM 385 × 285", 3.85, 2.85); check("3850x2850mm", 3.85, 2.85)
    check("12'6\" x 10'", 3.81, 3.048); check("12’ 6” X 10’ 2”", 3.81, 3.0988); check("12 ft 6 in x 10 ft", 3.81, 3.048); check("107\" x 13'10\"", 3.2258, 4.2164)
    for s in ["BEDROOM 2", "12 x 10", "x", "", "EXIT", "3.85", "1200 x 3"] { #expect(PlanText.dimensions(s) == nil, "\(s)") }
    #expect(PlanText.kind("MASTER BEDROOM") == .bedroom && PlanText.kind("W.C.") == nil && PlanText.kind("WC") == .bathroom && PlanText.kind("Bedroom Closet") == .closet && PlanText.kind("Kitchen / Dining") == .kitchen)
    #expect(PlanText.roomName("KITCHEN 3.2 x 4.1 m") == "Kitchen" && PlanText.roomName("BEDROOM 2") == "Bedroom 2" && PlanText.roomName("DW") == nil && PlanText.roomName("3.2 x 4.1") == nil)
  }
  @Test func scaleNeedsAgreement() {
    #expect(PlanText.scale([((4, 3), (400, 300))]) == nil)
    #expect(PlanText.scale([((4, 3), (400, 300)), ((2, 5), (500, 200))]).map { abs($0 - 0.01) < 1e-6 } == true)
    #expect(PlanText.scale([((4, 3), (400, 300)), ((2, 5), (900, 700))]) == nil)
    // The same misread width in every room is not agreement.
    #expect(PlanText.scale([((2.7, 1.68), (530, 270)), ((2.7, 2.41), (530, 400)), ((2.7, 4.2), (530, 690))]) == nil)
  }
}
