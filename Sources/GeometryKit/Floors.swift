import DesignCore
import simd

extension PlanMesher {
  /// Floor of a room at y = 0, channel "floor". Facing up, UVs are plan metres.
  public static func floor(_ plan: FloorPlan, _ room: Room) -> MeshPart { floor(plan.polygon(room)) }
  public static func floor(_ polygon: [Vec2]) -> MeshPart {
    var m = MeshPart(channel: "floor")
    let t = Triangulator.triangles(polygon)
    guard !t.isEmpty else { return m }
    m.positions = polygon.map { [Float($0.x), 0, Float($0.y)] }
    m.normals = polygon.map { _ in [0, 1, 0] }
    m.uvs = polygon.map { [Float($0.x), Float(-$0.y)] }
    // Plan y is world z, which mirrors the winding.
    m.indices = t.flatMap { [UInt32($0.0), UInt32($0.2), UInt32($0.1)] }
    return m
  }
}
