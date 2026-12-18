# C. 3D renderer and studio

Owns `Sources/RenderKit`, `Sources/StudioUI`, `Tests/RenderKitTests`. Spec section C and G1. Read research 02 (sections 4 to 6) and 04 in full. Working prototype: `spikes/rk`.

- [ ] **C1 Viewport.** `RealityRenderer` into a `CAMetalLayer` view, drawn on demand, two frames in flight, correct on resize, display change and occlusion.
- [ ] **C2 Scene sync.** Diff `Project` into entities: rebuild only what changed. Walls, openings, floors, items, baseboards if cheap. Cache meshes by asset type, options and size.
- [ ] **C3 Materials and light.** Each `MaterialKind` distinct, with procedural textures for wood, fabric, carpet, tile and stone at real scale. Image finishes from the vault. Warm, appealing light: sun by time of day through windows, image-based ambient, soft contact shadows under furniture, lamps on in the evening within the light budget.
- [ ] **C4 Cameras.** Dollhouse orbit, orthographic top, and walk at 1.6 m eye height with wall collision. Zoom to pointer, framing, eased transitions, limits. Reduce Motion respected.
- [ ] **C5 Wall modes.** Up, down, and automatic cutaway with hysteresis. Doors, windows and wall-mounted items follow their wall.
- [ ] **C6 Input.** The control scheme in research 02, section 4, for trackpad and mouse. Single-letter keys ignored while typing.
- [ ] **C7 Place and move.** Click selects, drag moves. `Workspace.carrying` follows the pointer until click; Esc cancels; Shift-click keeps placing. Uses `DragResolver`. Children move with parents. One undo step per action. Grab offset kept.
- [ ] **C8 Feedback.** Footprint in green, amber or red with a pattern, snap guides, distance labels, selection outline, overlap amount in text.
- [ ] **C9 Actions.** Rotate by key, ring and typed angle; duplicate; delete; lock; nudge; raise and lower; eyedropper; paint; measure. Floating toolbar near the selection and a tool strip with tooltips.
- [ ] **C10 Issues.** Unobtrusive list from `IssueFinder`, click to select. Debounced, off the main thread.
- [ ] **C11 Snapshots.** Thumbnails (cached, transparent) and design pictures at any size.
- [ ] **C12 Verify.** Headless tests for picking, sync and snapshots. Render pictures and look at them. Benchmark a 150-item home and record the numbers.
