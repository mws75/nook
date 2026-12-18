# D. Layout engine and generate

Owns `Sources/LayoutKit`, `Sources/GenerateUI`, `Tests/LayoutKitTests`. Spec section F. Read research 02 (section 5), 03 (rules table) and 05 (section 4). Prototype: `spikes/ai/layout`.

- [ ] **D1 Drag resolver.** Exactly research 02, sections 5.2 to 5.6: support choice, snap candidates with scores and hysteresis, wall sliding, rotation to the wall, distances, issues. All floor, wall, surface, ceiling and rug types. Under 2 ms with 150 items.
- [ ] **D2 Issues.** Overlap, through wall, outside, blocked door, tight walkway and clearance. Chairs may tuck under tables. Rugs never collide.
- [ ] **D3 Solver.** Seeded annealing, parallel chains, four different variants. Any simple room polygon. Terms for living, bedroom, dining, office, kitchen and bathroom. Fixed items respected. Hard rules: no overlap over 5 mm, nothing through walls, doors clear, everything reachable. Items that cannot fit are returned with a plain-language reason.
- [ ] **D4 Finishing.** After floor items: rug under the seating or bed, lamps on tables, art centred over the sofa or bed, curtains at windows, pendant over the dining table, TV on its stand.
- [ ] **D5 Room programs.** What each room type and area needs, varied by style. Footprint about 35 to 45% of the floor.
- [ ] **D6 Tests.** 50 seeds each for rectangular, narrow, small and L-shaped rooms, and each room type: zero hard violations, same seed same result, a useful minimum of items placed, time recorded. Render simple top-down images and look at them.
- [ ] **D7 Generate screen.** Pick a room, assets (automatic, or chosen from catalog and library), palette, style and sliders. Show at least three variants with previews, a list of what did not fit, shuffle, and apply as one undo step. Choose replace all or keep locked. Progress and cancel.
- [ ] **D8 Super design.** From moodboard and plan only: palette, style, program, layout and finishes for every room. Three named directions to compare. Apply as a new version. Works offline.
