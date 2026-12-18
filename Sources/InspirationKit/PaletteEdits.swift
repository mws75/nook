import DesignCore
import Foundation

/// Changes to a palette that keep at most one colour per role.
public extension Palette {
  /// Gives a swatch a role. The colour that had it takes the swatch's old role.
  mutating func assign(_ id: UUID, to role: ColorRole?) {
    guard let i = swatches.firstIndex(where: { $0.id == id }), swatches[i].role != role else { return }
    let old = swatches[i].role
    if let role { for j in swatches.indices where swatches[j].role == role { swatches[j].role = old } }
    swatches[i].role = role
  }
  mutating func setColor(_ id: UUID, _ c: RGB) { if let i = swatches.firstIndex(where: { $0.id == id }) { swatches[i].color = c } }
  mutating func remove(_ id: UUID) { swatches.removeAll { $0.id == id } }
  /// Adds a colour, in the given role only when nothing else has it.
  @discardableResult mutating func add(_ c: RGB, role: ColorRole? = nil) -> UUID {
    let s = Swatch(color: c, role: role.flatMap { self[$0] == nil ? $0 : nil })
    swatches.append(s)
    return s.id
  }
  /// The same colours under new ids, for moving between the library and a project.
  func copy(named name: String? = nil) -> Palette {
    Palette(name: name ?? self.name, swatches: swatches.map { Swatch(color: $0.color, role: $0.role, weight: $0.weight) })
  }
}

/// Colours as they will appear in a room, after adjusting for believable wood and contrast.
public struct PalettePreview: Sendable {
  public var walls, floor, wood, large, accent, second, rug: RGB
  public init?(_ p: Palette) {
    guard !p.swatches.isEmpty else { return nil }
    let s = Scheme(p)
    walls = s.walls; floor = s.floorBase; wood = s.wood; large = s.large; accent = s.accent; second = s.second; rug = s.rug
  }
}
