import DesignCore
import Foundation

public enum DragResolver {
  /// `items` are the other items in the design, excluding the dragged one and its descendants.
  ///
  /// Pass the previous result's item as `q.item` while a carry continues: its room and rotation decide when an item
  /// jumps through a wall. Do not write to the project when the pointer never moved; picking up and dropping may snap.
  public static func resolve(_ q: DragQuery, plan: FloorPlan, items: [PlacedItem], shape: ShapeProvider) -> DragResult {
    var d = Drag(q: q, geo: PlanGeometry(plan), items: items)
    return d.run(shape)
  }
}

public enum IssueFinder {
  /// Everything worth telling the user, worst first.
  public static func find(plan: FloorPlan, items: [PlacedItem], shape: ShapeProvider) -> [Issue] {
    let c = IssueChecker(geo: PlanGeometry(plan), items: items, shape: shape)
    var out: [Issue] = []
    for i in items.indices { out += c.pairs(i, with: (i + 1)..<items.count) + c.single(i) }
    out += c.walkways()
    return out.enumerated().sorted { ($1.element.severity, $0.offset) < ($0.element.severity, $1.offset) }.map(\.element)
  }
}
