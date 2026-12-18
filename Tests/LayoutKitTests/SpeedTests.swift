import DesignCore
import Foundation
@testable import LayoutKit
import Testing

@Suite struct SpeedTests {
  /// One chain on one core, which other work on the machine disturbs least.
  @Test func singleChain() {
    let plan = SolverTests.rooms.first { $0.0 == "big-living" }!.1, r = SolverTests.request(plan), space = RoomSpace(plan, plan.rooms[0].id)!
    let pieces = r.assets.enumerated().filter { $0.element.support == .floor }.map { Piece($0.element, index: $0.offset, shape: Fix.shape($0.element)) }
    let q = Problem(space: space, pieces: pieces, structures: Grouping.structures(pieces, space), prefs: .init())
    var best = Duration.seconds(99)
    for _ in 0..<3 { best = min(best, ContinuousClock().measure { _ = Chain(q, structure: q.structures[0], seed: 5).run(steps: 20_000, index: 0) }) }
    print("VAR chain of \(pieces.count) pieces: \(best / 20_000) per step")
  }
}
