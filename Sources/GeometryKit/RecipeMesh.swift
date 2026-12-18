import DesignCore
import Foundation
import simd

/// Shapes made in Blender arrive as one file: "NKM1", the length of a JSON head, the head, then for each group its positions, normals and triangle indices.
/// Already in item space: metres, +y up, +z front, standing on y = 0 around x = 0, z = 0.
extension RecipeBuilder {
  public struct MeshInfo: Sendable {
    public struct Material: Sendable { public var name: String, kind: String, color: String }
    public var materials: [Material], triangles: Int, size: Vec3
  }
  private struct Head: Decodable {
    struct Group: Decodable { var material: String, kind: String?, color: String?, vertices: Int, triangles: Int }
    var size: [Double], groups: [Group], boxes: [[Float]]?, tops: [[Float]]?
  }
  private static func head(_ d: Data) -> (Head, Int)? {
    guard d.count > 12, d.prefix(4) == Data("NKM1".utf8) else { return nil }
    let n = Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
    guard n > 0, 8 + n <= d.count, let h = try? JSONDecoder().decode(Head.self, from: d.subdata(in: 8..<8 + n)), h.size.count == 3, !h.groups.isEmpty else { return nil }
    return (h, 8 + n)
  }
  public static func meshInfo(_ d: Data) -> MeshInfo? {
    guard let (h, _) = head(d), mesh(d) != nil else { return nil }
    return MeshInfo(materials: h.groups.map { .init(name: $0.material, kind: $0.kind ?? "paint", color: $0.color ?? "#B9B2A8") }, triangles: h.groups.reduce(0) { $0 + $1.triangles }, size: Vec3(h.size[0], h.size[1], h.size[2]))
  }
  static func mesh(_ d: Data) -> Made? {
    guard let (h, start) = head(d) else { return nil }
    var at = start, m = Model()
    for g in h.groups {
      let v = g.vertices, t = g.triangles
      guard v > 0, t > 0, v <= 600_000, t <= 600_000, at + v * 24 + t * 12 <= d.count else { return nil }
      var s = Solid(), good = true
      d.withUnsafeBytes { raw in
        func f(_ o: Int) -> Float { raw.loadUnaligned(fromByteOffset: o, as: Float.self) }
        s.p = (0..<v).map { k in V3(f(at + k * 12), f(at + k * 12 + 4), f(at + k * 12 + 8)) }
        let no = at + v * 12
        s.n = (0..<v).map { k in V3(f(no + k * 12), f(no + k * 12 + 4), f(no + k * 12 + 8)) }
        let io = no + v * 12
        s.i = (0..<t * 3).map { k in raw.loadUnaligned(fromByteOffset: io + k * 4, as: UInt32.self) }
      }
      for k in 0..<v {
        let p = s.p[k]; var n = s.n[k]
        if !(p.x.isFinite && p.y.isFinite && p.z.isFinite) || abs(p).max() > 20 { good = false; break }
        if !(n.x.isFinite && n.y.isFinite && n.z.isFinite) || simd_length(n) < 1e-4 { n = [0, 1, 0] }
        n = simd_normalize(n); s.n[k] = n
        // Textures run in metres across whichever way the surface mostly faces.
        let a = abs(n); let uv: V2 = a.y >= a.x && a.y >= a.z ? [p.x, p.z] : a.x >= a.z ? [p.z, p.y] : [p.x, p.y]
        s.uv.append(uv)
      }
      guard good, !s.i.contains(where: { $0 >= UInt32(v) }) else { return nil }
      m.add(g.material, s); at += v * 24 + t * 12
    }
    func box(_ b: [Float]) -> (V3, V3)? { b.count == 6 && b.allSatisfy(\.isFinite) ? (V3(b[0], b[1], b[2]), V3(b[3], b[4], b[5])) : nil }
    func volume(_ b: (V3, V3)) -> Float { let e = b.1 - b.0; return e.x * e.y * e.z }
    var boxes = (h.boxes ?? []).compactMap(box).filter { ($0.1 - $0.0).max() > 0.015 }.sorted { volume($0) > volume($1) }
    let tops = (h.tops ?? []).compactMap(box).map { (V3($0.0.x, $0.1.y, $0.0.z), $0.1) }
    if boxes.isEmpty { boxes = [m.bounds] }
    return Made(m, Array(boxes.prefix(24)), Array(tops.prefix(12)))
  }
}
