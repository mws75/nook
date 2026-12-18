# A. Floor plan

Owns `Sources/PlanKit`, `Sources/PlanUI`, `Tests/PlanKitTests`. Spec section B. Read research 01 and 05 (section 1).

- [ ] **A1 Room detection.** `RoomDetector.update`: split walls that cross or meet mid-span into shared corners, find minimal closed faces, drop the outer face. Keep id, name and kind for rooms matched by corner overlap or centroid. New rooms get sensible names. Tests: rectangle, two rooms with a shared wall, L-shape, T-junction, a dangling wall, an island loop, renamed room survives a moved corner.
- [ ] **A2 Plan edits.** Pure functions: add wall chain, move corner, move wall (neighbours follow), set exact wall length, split, delete with clean-up, merge nearby corners, add/move/resize opening clamped inside its wall without overlapping another. Every edit leaves a valid plan.
- [ ] **A3 Templates.** Rectangle and L-shaped rooms with typed sizes. A realistic one-bedroom sample apartment of about 60 m2 with doors, windows and named rooms.
- [ ] **A4 Canvas.** Pan with two-finger scroll or Space-drag, pinch or wheel zoom to the pointer, fit to view. Grid, walls with thickness, doors with swing arcs, windows, room names with area, wall lengths. Smooth on large plans.
- [ ] **A5 Import and calibrate.** Open panel, drop and paste for PNG, JPG, HEIC, PDF. Opacity, rotate, move. Two-point calibration with a typed length, then show the overall size as a check. Clear prompt until calibrated. Recalibrating rescales the image and asks before rescaling existing walls.
- [ ] **A6 Draw walls.** Click chain with live length, typed exact length, snapping to corners, wall lines, 15 degree steps and grid. Option disables snapping. Esc or double-click ends. Closing a loop makes a room.
- [ ] **A7 Select and edit.** Select corners, walls, openings, rooms. Drag, delete, and edit exact values in a side panel: length, thickness, height, opening size, sill, hinge and swing, room name and type.
- [ ] **A8 Detected draft.** Run `PlanExtractor.draft`, show walls as ghosts with low confidence marked, click to accept or reject, accept all, cancel. Never replaces existing walls silently. Solid or outlined wall switch.
- [ ] **A9 Reuse.** Save plan to library, start from a saved plan.
- [x] **A10 First-run guidance.** Replaced by A11: an empty plan is a blank page with the Room tool ready.
- [x] **A11 Floor plan designer.** Opened by "Draw a floor plan" on the home screen. Drag out rooms (or click and type `12 x 10`), drag in L, T and U shapes, doors and windows. Move a room with its furniture, turn, flip, duplicate. Rooms that line up share a wall; a room may not cut across another. Drag-to-draw walls, Shift for straight, measuring tool, rulers, outside size, snap switch, grid step, units.
- [x] **A14 Half walls.** A switch on any wall makes that piece 3' 6" high. Half walls draw lighter on the plan, hold counters but not wall cabinets, and leave the room's ceiling height alone.
- [x] **A13 Steps in walls and French doors.** Command-drag a wall, or turn on "Move only this part", to push out the part between the same two rooms; short walls close the step. A French doors opening: a pair of leaves with two by four panes each, drawn as a double swing on the plan.
- [x] **A12 Fixtures.** A Fixtures tool (C) with counters, upper cabinets, kitchen, bathroom and laundry pieces, drawn to scale as plan symbols. They are ordinary items of the design, so 3D shows the same ones.
  - Drag along a wall to fill it with counter. It follows the pointer round square inside corners, works on both sides of walls that end in open space and on free-standing walls, stops at doors, runs under windows and fills in around what is there.
  - Drop a sink, stove, dishwasher, fridge or pantry on a counter and the cabinets make room. A hood does the same in upper cabinets. Taking a piece out leaves a gap; drag counter over it to close it.
  - Backs snap to walls. R turns, Esc puts back, Delete removes, Command-D duplicates. Fixtures follow their wall and their room.
  - Generate works around them in every mode and adds no more kitchen or bath pieces to that room. Saved floor plans take them along.
