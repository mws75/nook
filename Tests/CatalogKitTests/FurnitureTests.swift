import DesignCore
import Foundation
import simd
import Testing
@testable import CatalogKit
@testable import GeometryKit

/// Each asset at its typical, smallest and largest size, then every style choice one at a time.
private func samples(_ a: Asset) -> [(String, Asset)] {
  var out = [("typical", a), ("min", a), ("max", a), ("wide", a), ("tall", a)]
  out[1].1.size = a.minSize; out[2].1.size = a.maxSize; out[3].1.size = [a.maxSize.x, a.minSize.y, a.minSize.z]; out[4].1.size = [a.minSize.x, a.maxSize.y, a.minSize.z]
  guard case .parametric(let t, let o) = a.source else { return out }
  for option in FurnitureBuilder.options(for: t) { for c in option.choices where c.id != o[option.id] {
    var b = a; b.source = .parametric(type: t, options: o.merging([option.id: c.id]) { $1 }); out.append(("\(option.id)=\(c.id)", b))
  } }
  return out
}
private func corner(_ m: MeshPart, _ k: Int) -> SIMD3<Float> { m.positions[Int(m.indices[k])] }

@Suite struct Furniture {
  @Test(arguments: BuiltInCatalog.assets) func mesh(_ asset: Asset) {
    // Dolls have painted faces, so they get more parts and more detail.
    let doll = asset.type?.hasSuffix("doll") == true
    var used: Set<String> = []; let basics = Set(BuiltInCatalog.assets.prefix(Reference.all.count).map(\.id))
    defer { #expect(used == Set(asset.finishes.keys), "\(asset.name) has unused finishes in every style: \(asset.finishes.keys)") }
    for (label, a) in samples(asset) {
      let parts = FurnitureBuilder.build(a), name = "\(a.name) \(label)"
      #expect(!parts.isEmpty && parts.count <= (doll ? 9 : 4), "\(name)")
      #expect(Set(parts.map(\.channel)).count == parts.count && parts.contains { $0.channel == Channel.body }, "\(name)")
      #expect(Set(parts.map(\.channel)).isSubset(of: a.finishes.keys), "\(name): \(parts.map(\.channel)) \(a.finishes.keys)")
      for p in parts { used.insert(p.channel) }
      if label == "typical", basics.contains(asset.id) { #expect(Set(a.finishes.keys).subtracting(parts.map(\.channel)).subtracting([Channel.mirror, Channel.accent, Channel.hardware, Channel.legs]).isEmpty, "\(name) has unused finishes: \(a.finishes.keys)") }
      let count = parts.reduce(0) { $0 + $1.indices.count / 3 }
      #expect(count >= 12 && count <= (doll ? 24000 : 5000), "\(name): \(count) triangles")
      var lo = SIMD3<Float>(repeating: .infinity), hi = -lo, inward = 0, bad = 0, sample = ""
      for m in parts {
        #expect(m.positions.count == m.normals.count && m.positions.count == m.uvs.count && m.indices.count % 3 == 0, "\(name)")
        for k in m.positions.indices {
          let p = m.positions[k], n = m.normals[k], u = m.uvs[k]
          if !(p.x + p.y + p.z + n.x + n.y + n.z + u.x + u.y).isFinite || abs(simd_length(n) - 1) > 0.01 { bad += 1 }
          lo = simd_min(lo, p); hi = simd_max(hi, p)
        }
        for t in stride(from: 0, to: m.indices.count, by: 3) {
          let x = simd_cross(corner(m, t + 1) - corner(m, t), corner(m, t + 2) - corner(m, t)), l = simd_length(x)
          if l < 1e-9 { continue }
          for k in 0..<3 where simd_dot(x / l, m.normals[Int(m.indices[t + k])]) <= 0 { inward += 1; sample = "\(m.channel) area \(l / 2) at \(corner(m, t)) \(corner(m, t + 1)) \(corner(m, t + 2)) normal \(m.normals[Int(m.indices[t + k])])" }
        }
      }
      #expect(bad == 0 && inward <= (doll ? count * 3 / 100 : 0), // a few creases inside locks of hair and at the corners of painted eyes
              "\(name): \(bad) bad vertices, \(inward) corners disagree with the winding \(sample)")
      let want = SIMD3<Float>(a.size)
      #expect(simd_distance(lo, [-want.x / 2, 0, -want.z / 2]) < 2e-3 && simd_distance(hi, [want.x / 2, want.y, want.z / 2]) < 2e-3, "\(name): \(lo) \(hi) for \(want)")
    }
  }
  /// The final stretch to size must only be a nudge, or round things turn oval and legs change thickness.
  @Test(arguments: BuiltInCatalog.assets) func builtToSize(_ asset: Asset) {
    let round = Set(Reference.all.filter { $0.footprint == "round" }.map(\.id))
    for (label, a) in samples(asset) {
      guard case .parametric(let t, let o) = a.source else { continue }
      let size = SIMD3<Float>(a.size), b = FurnitureBuilder.model(Spec(type: t, options: o, size: size)).bounds, e = b.hi - b.lo
      // A round item given unequal width and depth is meant to become oval.
      let oval = round.contains(t) && size.x != size.z
      for k in 0..<3 where !oval || k == 1 { #expect(abs(e[k] - size[k]) < max(0.015, size[k] * 0.06), "\(a.name) \(label): \(["width", "height", "depth"][k]) built \(e[k]), wanted \(size[k])") }
    }
  }
  /// Closed solids must enclose positive volume. This catches parts that are consistently inside out, which the normal check cannot.
  @Test(arguments: BuiltInCatalog.assets) func facesOutwards(_ a: Asset) {
    for m in FurnitureBuilder.build(a) where ![Channel.glow, Channel.leaves, Channel.picture, Channel.mat, Channel.soil, Channel.makeup, Channel.eyes, Channel.eyeWhite, Channel.lashes].contains(m.channel) {
      var v: Float = 0
      for t in stride(from: 0, to: m.indices.count, by: 3) { v += simd_dot(corner(m, t), simd_cross(corner(m, t + 1), corner(m, t + 2))) / 6 }
      #expect(v > 0, "\(a.name) \(m.channel): \(v)")
    }
  }
  @Test(arguments: BuiltInCatalog.assets) func shape(_ asset: Asset) {
    for (label, a) in samples(asset) {
      let s = FurnitureBuilder.shape(a), lo = Vec3(-a.size.x / 2, 0, -a.size.z / 2) - 1e-4, hi = Vec3(a.size.x / 2, a.size.y, a.size.z / 2) + 1e-4
      #expect(!s.boxes.isEmpty, "\(a.name)")
      for b in s.boxes { #expect(all(b.min .>= lo) && all(b.max .<= hi) && (b.max - b.min).min() > 0, "\(a.name) \(label) \(b)") }
      for b in s.surfaces { #expect(b.min.y == b.max.y && all(b.min .>= lo) && all(b.max .<= hi) && b.max.x > b.min.x && b.max.z > b.min.z, "\(a.name) \(label) \(b)") }
      for k in [0, 1, 2] { #expect(abs(s.boxes.map { $0.max[k] }.max()! - hi[k]) < 0.12 * a.size[k] + 0.01, "\(a.name) \(label) boxes fall short on axis \(k)") }
    }
  }
  /// A surface is only useful if something solid is really there.
  @Test(arguments: BuiltInCatalog.assets) func surfacesTouchTheMesh(_ asset: Asset) {
    for (label, a) in samples(asset) {
      let parts = FurnitureBuilder.build(a)
      for b in FurnitureBuilder.shape(a).surfaces {
        // Two spots, neither on a centre line, where seat cushions meet in a groove.
        for spot in [Vec3(0.38, 0, 0.42), [0.6, 0, 0.55]] {
        let p = b.min + (b.max - b.min) * spot; var best = Double.infinity
        for m in parts { for t in stride(from: 0, to: m.indices.count, by: 3) {
          let q = (0..<3).map { Vec3(corner(m, t + $0)) }, d = (q[1].x - q[0].x) * (q[2].z - q[0].z) - (q[2].x - q[0].x) * (q[1].z - q[0].z)
          guard abs(d) > 1e-12 else { continue }
          let u = ((p.x - q[0].x) * (q[2].z - q[0].z) - (q[2].x - q[0].x) * (p.z - q[0].z)) / d, v = ((q[1].x - q[0].x) * (p.z - q[0].z) - (p.x - q[0].x) * (q[1].z - q[0].z)) / d
          if u >= -1e-6, v >= -1e-6, u + v <= 1 + 1e-6 { best = min(best, abs(q[0].y + (q[1].y - q[0].y) * u + (q[2].y - q[0].y) * v - p.y)) }
        } }
        #expect(best < 0.035, "\(a.name) \(label): surface at \(p) off by \(best)")
        }
      }
    }
  }
  @Test func chairsTuckUnderTables() {
    let chair = FurnitureBuilder.shape(BuiltInCatalog.asset(type: "dining_chair")!).boxes
    for t in ["dining_table_4", "dining_table_6", "dining_table_8", "desk", "desk_compact", "desk_standing"] {
      let a = BuiltInCatalog.asset(type: t)!, table = FurnitureBuilder.shape(a).boxes
      // Facing the table from the front, seat pushed 25 cm under, a little left of the middle.
      let moved = chair.map { b in LocalBox(min: [-b.max.x - 0.08, b.min.y, a.size.z / 2 - 0.25 + 0.28 - b.max.z], max: [-b.min.x - 0.08, b.max.y, a.size.z / 2 + 0.03 - b.min.z]) }
      let hit = moved.contains { m in table.contains { all(m.min .< $0.max) && all($0.min .< m.max) } }
      #expect(!hit, "\(t)")
    }
  }
  @Test func partsKeepTheirProportions() {
    func sofa(_ w: Double) -> Asset { var a = BuiltInCatalog.asset(type: "sofa_4seat")!; a.size.x = w; return a }
    func legWidth(_ a: Asset) -> Float { let p = FurnitureBuilder.build(a).first { $0.channel == Channel.legs }!.positions, left = p.map(\.x).min()!; return p.map(\.x).filter { $0 < left + 0.15 }.max()! - left }
    #expect(abs(legWidth(sofa(2.3)) - legWidth(sofa(2.95))) < 0.002)
    var a = BuiltInCatalog.asset(type: "sofa_3seat")!
    let few = FurnitureBuilder.build({ a.size.x = 1.4; return a }()).first!.indices.count, many = FurnitureBuilder.build({ a.size.x = 2.4; return a }()).first!.indices.count
    #expect(many > few)
    #expect(FurnitureBuilder.doorCount(Spec(type: "wardrobe", options: [:], size: [1, 2, 0.6])) == 2 && FurnitureBuilder.doorCount(Spec(type: "wardrobe", options: [:], size: [2.4, 2, 0.6])) == 4)
  }
  @Test func oddInputsAreSafe() {
    var a = BuiltInCatalog.assets[0]
    for size in [Vec3(0, 0, 0), Vec3(-1, .nan, .infinity), Vec3(0.01, 0.01, 0.01), Vec3(40, 40, 40)] {
      for b in BuiltInCatalog.assets {
        a = b; a.size = size
        for m in FurnitureBuilder.build(a) { #expect(m.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(a.name) \(size)") }
        _ = FurnitureBuilder.shape(a)
      }
    }
    a.source = .parametric(type: "from_the_future", options: ["x": "y"]); #expect(!FurnitureBuilder.build(a).isEmpty)
    a.source = .model(file: "x"); #expect(FurnitureBuilder.build(a).isEmpty && FurnitureBuilder.shape(a) == .bounding(a))
  }
}
