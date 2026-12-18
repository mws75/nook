import DesignCore
import Foundation
import PlanKit

/// The furnished apartment people can open to look around.
public enum SampleHome {
  public static func make() async -> Project {
    var p = Project(name: "Sample apartment")
    p.plan = PlanTemplates.sampleApartment()
    let all = Composer.directions(palette: DesignStyle.midCentury.palette, style: .midCentury)
    for d in all {
      var design = Design(name: d.title)
      if let idea = await Composer.home(p.plan, direction: d, design: design, keep: .nothing, saved: [], seed: 7, progress: { _ in }) { idea.apply(to: &design, plan: p.plan) }
      p.designs.append(design)
    }
    p.designs.removeFirst()
    p.activeDesign = p.designs[0].id
    return p
  }
}
