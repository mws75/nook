import CoreGraphics
import DesignCore
import Foundation
import simd
import Testing
@testable import RenderKit

private let view = CGSize(width: 1000, height: 700)

@Suite struct CameraTests {
  @Test func projectingAndPickingAgree() {
    for ortho in [false, true] {
      var c = StudioCamera(); c.ortho = ortho; c.yaw = 0.7; c.pitch = ortho ? .pi / 2 : 0.8; c.target = [2, 0.5, 1]
      let q = SIMD3<Float>(3.1, 0, 0.4)
      let p = c.project(q, view)!, back = c.ray(p, view).plane(y: 0)!
      #expect(simd_distance(q, back) < 0.002)
    }
  }
  @Test func zoomKeepsThePointUnderThePointer() {
    var c = StudioCamera(); c.target = [2, 0.5, 2]
    let p = CGPoint(x: 300, y: 450), before = c.ray(p, view).plane(y: 0.5)!
    c.zoom(0.6, at: p, view)
    #expect(simd_distance(c.ray(p, view).plane(y: 0.5)!, before) < 0.01)
    for _ in 0..<60 { c.zoom(0.5, at: p, view) }
    #expect(c.distance == StudioCamera.distanceLimits.lowerBound)
  }
  @Test func framingShowsEveryPoint() {
    var c = StudioCamera()
    let points: [SIMD3<Float>] = [[0, 0, 0], [9, 0, 0], [9, 2.2, 5], [0, 2.2, 5]]
    for yaw in stride(from: Float(0), to: 6.2, by: 0.5) {
      c.yaw = yaw; c.frame(points, view)
      for q in points { let p = c.project(q, view)!; #expect(CGRect(origin: .zero, size: view).contains(p)) }
    }
  }
}

@Suite struct WallTests {
  @Test func cutawayIsCalmWhileOrbiting() {
    let plan = twoRooms().project.plan, segs = plan.segments
    var rule = CutawayRule(), c = StudioCamera(); c.target = [2.5, 0.5, 2]; c.distance = 9; c.pitch = 0.8
    var flips: [UUID: Int] = [:], was: Set<UUID>?
    for k in 0...720 {
      c.yaw = Float(k) / 720 * 2 * .pi
      rule.update(plan: plan, segments: segs, camera: c, mode: .cutaway, view: .dollhouse)
      if let w = was { for id in w.symmetricDifference(rule.lowered) { flips[id, default: 0] += 1 } }
      was = rule.lowered
    }
    let outer = plan.walls.prefix(6).map(\.id)
    for id in outer { #expect(flips[id, default: 0] <= 2) }
  }
  @Test func cutawayShowsTheFarWall() {
    let (p, back, _) = twoRooms(); var rule = CutawayRule(), c = StudioCamera(); c.target = [2.5, 0.5, 2]; c.yaw = 0
    rule.update(plan: p.plan, segments: p.plan.segments, camera: c, mode: .cutaway, view: .dollhouse)
    #expect(!rule.lowered.contains(back) && rule.lowered.contains(p.plan.walls[4].id))
    rule.update(plan: p.plan, segments: p.plan.segments, camera: c, mode: .up, view: .dollhouse); #expect(rule.lowered.isEmpty)
    rule.update(plan: p.plan, segments: p.plan.segments, camera: c, mode: .down, view: .dollhouse); #expect(rule.lowered.count == 7)
  }
  @Test func walkingStopsAtWallsAndPassesDoors() {
    let w = WalkCollider(twoRooms().project.plan)
    let blocked = w.move([4, 0.6], by: [3, 0]), through = w.move([4, 2], by: [3, 0])
    #expect(blocked.x < 4.76 && blocked.x > 4.6)
    #expect(abs(through.x - 7) < 0.01)
    #expect(w.move([2, 2], by: [0, -20]).y > 0.2)
    // Slides along a wall instead of sticking.
    #expect(w.move([2, 0.4], by: [1, -1]).x > 2.9)
  }
}

@MainActor @Suite struct SceneTests {
  private func scene(_ p: Project) -> SceneModel { let s = SceneModel(vault: FileVault(directory: FileManager.default.temporaryDirectory)); s.apply(p); return s }
  @Test func picksWallsWindowsItemsAndFloors() {
    var (p, back, _) = twoRooms()
    let box = PlacedItem(asset: thing("box", [1, 1, 1]), position: [1, 1.5]); p.design.items = [box]
    let s = scene(p)
    func pick(_ x: Float, _ y: Float, _ z: Float, toward d: SIMD3<Float>) -> PickTarget? { s.pick(Ray(origin: [x, y, z], direction: simd_normalize(d)))?.target }
    #expect(pick(4, 1.5, 2, toward: [0, 0, -1]) == .wall(back, p.plan.segments[0].side(of: [4, 2])))
    // Through the window, past the glazing bars, the wall is not hit.
    if case .wall(let id, _)? = pick(2.2, 1.35, 2, toward: [0, 0, -1]) { #expect(id != back) }
    #expect(s.pick(Ray(origin: [1, 5, 1.5], direction: [0, -1, 0]))?.item == box.id)
    #expect(pick(7, 5, 2, toward: [0, -1, 0]) == .floor(p.plan.rooms[1].id))
    #expect(s.pick(Ray(origin: [1, 5, 1.5], direction: [0, -1, 0]), ignoring: [box.id])?.item == nil)
  }
  @Test func onlyWhatChangedIsRebuilt() {
    var p = twoRooms().project
    p.design.items = (0..<10).map { PlacedItem(asset: thing("t\($0)", [0.5, 0.5, 0.5]), position: [0.5 + Double($0) * 0.4, 1]) }
    let s = scene(p), walls = s.rebuilt.walls, items = s.rebuilt.items
    p.design.items[3].position.x += 1; s.apply(p)
    #expect(s.rebuilt.items == items && s.rebuilt.walls == walls)
    #expect(abs(s.nodes[p.design.items[3].id]!.root.position.x - Float(p.design.items[3].position.x)) < 1e-5)
    p.design.items[4].asset.finishes["body"] = Finish(RGB("#FF0000"), .leather); s.apply(p)
    #expect(s.rebuilt.items == items + 1 && s.rebuilt.walls == walls)
    p.design.wallFinishes[Design.wallKey(p.plan.walls[0].id, .a)] = Finish(RGB("#335577"), .paint); s.apply(p)
    #expect(s.rebuilt.walls == walls)
    p.design.items.removeLast(); s.apply(p); #expect(s.nodes.count == 9)
    p.plan.walls[0].height = 3; s.apply(p); #expect(s.rebuilt.walls == walls + 7)
  }
  @Test func thumbnailsAreTransparentAndCached() async throws {
    let a = thing("stool", [0.5, 0.5, 0.5]), v = FileVault(directory: FileManager.default.temporaryDirectory)
    let i = try #require(await Snapshots.thumbnail(a, vault: v, pixels: 96))
    let px = pixels(i); #expect(i.width == 96 && px[3] == 0 && px[(48 * 96 + 48) * 4 + 3] == 255)
    let again = await Snapshots.thumbnail(a, vault: v, pixels: 96); #expect(again === i)
  }
  @Test func designPicturesShowTheDesign() async throws {
    var p = twoRooms().project
    let v = FileVault(directory: FileManager.default.temporaryDirectory), size = CGSize(width: 320, height: 200)
    let empty = try #require(await Snapshots.design(p, vault: v, room: nil, size: size))
    p.design.items = [PlacedItem(asset: Asset(name: "red", category: .decor, source: .parametric(type: "test_red", options: [:]), size: [2, 1, 2], finishes: ["body": Finish(RGB("#FF1010"), .paint)]), position: [2.5, 2])]
    let full = try #require(await Snapshots.design(p, vault: v, room: p.plan.rooms[0].id, size: size))
    func reds(_ i: CGImage) -> Int { let b = pixels(i); return stride(from: 0, to: b.count, by: 4).filter { Int(b[$0]) > Int(b[$0 + 1]) + 90 }.count }
    #expect(empty.width == 320 && empty.height == 200 && reds(empty) == 0 && reds(full) > 500)
  }
  private func pixels(_ i: CGImage) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
    CGContext(data: &b, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    return b
  }
}
