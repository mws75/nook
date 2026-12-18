# Sims build mode and decorating games: interaction research
Researched 2026-12-16. Goal: the feel of Sims build/buy mode, with real measurements, for a native Mac app.

**How to read this.** Section 1 is facts. Sections 2 to 6 are my recommendations; numbers there are proposed starting values to tune, not published standards, unless linked.
Evidence tags in section 1:
- **[P]** I read the linked page.
- **[S]** I saw only a search-result summary of the linked page.
- **[R]** My recollection of the game. No source found; check in-game before relying on it.

No game was run for this research. Most Sims sources are fan guides and forum posts, because EA's own build-mode page has almost no content.

## 1. Facts
### 1.1 Sims 4 tools and keys
Main source: [SimsCommunity hotkey guide, 2022](<https://simscommunity.info/2022/01/24/the-sims-4-build-buy-hotkey-guide/>) [P]. Mac equivalents: [TutorialTactic](<https://tutorialtactic.com/blog/sims-4-shortcuts/>) [P].

- Tools: H hand, E eyedropper, K sledgehammer (click or drag), R design/recolour, B walls.
- Placing: , and . rotate; hold Alt (Option) for off-grid and free rotation; hold Shift to place copies; F5 cycles full, half, quarter tile; G shows the grid.
- View: T top-down; L previews time of day; Home/End walls up/down (Fn+Left/Right on Mac); Page Up/Down change floor (Fn+Up/Down on Mac).
- Editing: Ctrl+Z / Ctrl+Y (Cmd on Mac); Delete sells, Backspace stores in inventory; 9 and 0 raise and lower with a cheat on.
- Shift with a wall covering or flooring tool fills the whole room. [P](<https://simscommunity.info/2022/01/24/the-sims-4-build-buy-hotkey-guide/>)
- Undo only covers the current build session. The design tool costs nothing. [P](<https://www.thesimswiki.com/wiki/Build_mode_(The_Sims_4)>)
- Sources conflict: TutorialTactic gives F5 as full/half only, while SimsCommunity and another guide [S] include quarter. TutorialTactic also lists some keys twice with different meanings, so treat it as secondary.

### 1.2 Camera
- Default camera: WASD or arrows move, right-drag rotates, middle-drag pans, wheel or Z/X zooms. [P](<https://tutorialtactic.com/blog/sims-4-shortcuts/>)
- An optional "Sims 3" camera swaps this: right-drag pans and Ctrl+right-drag rotates. Toggle is Ctrl+Shift+Tab. [P](<https://tutorialtactic.com/blog/sims-4-shortcuts/>)
- Players report that free object rotation with Alt needs the Sims 3 camera. [S](<https://forums.ea.com/discussions/the-sims-4-general-discussion-en/move-objects-off-grid-/2080966>) A mode-dependent feature like this is a trap to avoid.
- First-person view is Shift+Tab. [P](<https://tutorialtactic.com/blog/sims-4-shortcuts/>)

### 1.3 Wall views
- Three modes: up, cutaway, down. In cutaway, walls near the camera are hidden and far walls stay. [S](<https://forums.ea.com/discussions/the-sims-4-gameplay-en/inner-walls-wont-cut-away-anymore/8694620>)
- Home and End step through the modes in stages. [S](<https://forums.ea.com/discussions/the-sims-4-gameplay-en/inner-walls-wont-cut-away-anymore/8694620>)
- I found no official description of how cutaway picks walls.
- Reported problems: half walls stay up in cutaway and down modes; walls touching roof walls leave half-tile fragments; walls under stairs drop. Players have asked for cutaway per room. [S](<https://forums.ea.com/discussions/the-sims-4-gameplay-en/inner-walls-wont-cut-away-anymore/8694620>) [S](<https://forums.ea.com/discussions/the-sims-4-feedback-en/add-walls-cutaway-view-by-room/12291321>)

### 1.4 Grid, rotation, scale
- Normal rotation snaps to 45 and 90 degrees. Alt gives free 360 degrees. [P](<https://simscommunity.info/2022/01/24/the-sims-4-build-buy-hotkey-guide/>)
- Alt movement still stops at other objects and walls. Paintings move freely on the wall with Alt; windows move only vertically. [P](<https://simscommunity.info/2014/09/04/sims-4-tutorial-avoid-grids-placing-objects/>)
- Tile size has no official figure that I found. Fans commonly say 1 tile is 1 m, others 2 to 3 ft; wall heights are estimated at 3, 4 and 5 m. [S](<https://modthesims.info/t/613930>)
- If a tile is about 1 m, the quarter-tile step is about 25 cm. That is too coarse for a real apartment (my inference).

### 1.5 Slots and collision
- Surfaces expose fixed slots. Players report shelves with too few, and that Alt does not free surface clutter from its grid. [S](<https://forums.ea.com/idea/the-sims-4-bug-reports-en/ebn-buy-mode-slot-issues/12353391>) [P, reader comments](<https://simscommunity.info/2014/09/04/sims-4-tutorial-avoid-grids-placing-objects/>)
- Workaround culture: cheats and a "red shelf" mod exist to put clutter where people want it. [S](<https://simscommunity.info/2019/12/06/the-sims-4-the-red-shelf-mod-a-tutorial/>)
- Overlap is refused with "Can't intersect other objects". Many reports describe it firing on visibly empty space. [S](<https://forums.ea.com/idea/the-sims-4-bug-reports-en/cant-intersect-other-objects/12546570>)
- `bb.moveobjects` turns the check off. [S](<https://forums.ea.com/idea/the-sims-4-bug-reports-en/cant-intersect-other-objects/12546570>)
- Invalid items tint red, and parents carry their slotted children when moved. [R]

### 1.6 Catalog
- Four catalogs: objects by room, objects by function, build, household inventory. [P](<https://www.thesimswiki.com/wiki/Build_mode_(The_Sims_4)>)
- Rooms: kitchen, bathroom, bedroom, living, dining, study, kids, outdoors. Functions include comfort, surfaces, plumbing, decorations, lighting, electronics, appliances, storage. [P](<https://www.thesimswiki.com/wiki/Build_mode_(The_Sims_4)>) (2019 page revision)
- The popular Better BuildBuy mod adds filters for style (such as Boho) and swatch colour. [S](<https://simscommunity.info/2023/06/23/sims-4-better-build-mod-walkthrough/>) Players also ask for separate swatches for frame and fabric. [S](<https://forums.ea.com/discussions/the-sims-4-feedback-en/split-swatches-for-the-build-buy-catalog/12590463>)

### 1.7 Rooms, styled rooms, saving
- A selected room can be moved, rotated or have its wall height changed; furnishings and coverings travel with it. One EA bug report describes contents being left behind. [S](<https://www.carls-sims-4-guide.com/tutorials/building/houses.php>) [S](<https://answers.ea.com/t5/Bug-Reports/OPEN-Room-contents-left-behind-when-Room-is-moved-from-Manage/m-p/6930387>)
- Rooms can be "pinched and stretched", with the rest of the house snapping into position. [P](<https://simscommunity.info/2014/07/11/gamestm-interview-with-john-berges-about-the-sims-4s-build-mode/>)
- Styled rooms are pre-furnished, sold in the build catalog, and were meant as an entry point for people less interested in building. [P](<https://www.thesimswiki.com/wiki/Build_mode_(The_Sims_4)>) [S](<https://gameranx.com/updates/id/23044/article/the-sims-4-how-maxis-is-overhauling-build-mode-and-new-create-a-sim-screens/>)
- You can save a whole home or a single room to the gallery. [S](<https://primagames.com/eguides/the-sims-4-eguide/architecture-and-design/build-mode>)
- Maxis's stated principles: "Flexible, Fast, Fun, Forgiving". [S](<https://simscommunity.info/2014/06/05/building-anticipation-for-the-sims-4/>)

### 1.8 Sims 3 Create-a-Style
All [P](<https://www.thesimswiki.com/wiki/Create_A_Style>) unless noted.
- Up to four patterns per object, up to four colours per pattern.
- Colour by preset, wheel with lightness slider, or RGB/hex entry.
- Pattern categories include fabrics, woods, metals, paint, tiles.
- Drag a finish from one object to another to coordinate a room.
- Patterns and styled objects can be saved and shared. The Sims 4 has one channel (preset swatches) instead.
- It was widely described as slow to load. [R]

### 1.9 Other games
- **Unpacking.** Over 14,000 foley files. A naive plan of 500 items x 15 surfaces x 10 variants was cut back by sharing generic material sounds. The softer material dominates a contact, so a bed needs only one "light object" sound. Pickup sounds are short and sharp because the pickup animation is one frame. Shaking an item drives rattle loudness. [P](<https://www.gamedeveloper.com/marketing/auditory-tales-from-the-making-of-zen-puzzler-unpacking>) Reverb is matched to the room. [P](<https://kotaku.com/hit-puzzle-game-unpacking-features-14-000-audio-fil-1848000220>) No scores or fail states. [S](<https://www.gonintendo.com/comments/9269>)
- **Tiny Glade.** Developers call user experience the most critical aspect, avoid management pressure, and took some features through five or six iterations. [P](<https://80.lv/articles/exclusive-tiny-glade-developers-discuss-bevy-proceduralism-publishers-cozy-games>) Building is gridless and the world responds, such as a path through a wall becoming an arch. PC Gamer still found it restrictive (60). [S](<https://www.pcgamer.com/uk/games/city-builder/tiny-glade-review/>)
- **Animal Crossing.** Multi-select grows a highlight square while R is held and moves everything on release; a separate view handles walls; removed items go to storage. [P](<https://www.gamerguides.com/animal-crossing-new-horizons/guide/your-island/your-home/how-to-decorate-your-house>) Happy Home Paradise adds brightness and hue controls for room light, and partition walls that cannot hold wall items. [S](<https://www.nintendolife.com/guides/animal-crossing-new-horizons-partition-walls-how-to-add-partitions-counters-and-pillars-in-the-happy-home-paradise-dlc>)
- **Design Home.** The game chooses where furniture goes and you choose the piece. A reviewer says this drains creativity. [S](<https://digitaltrends.com/home/design-home-casual-game>)
- **House Flipper 2.** Separate controls for rotate left/right and item orientation; sandbox has undo, redo and a fly toggle. [P](<https://www.gamepressure.com/house-flipper-2/controls/z6111ba>) Snapping details not found.
- **inZOI** (useful recent comparison). Grid snap by default, 45-degree steps, Alt for temporary free placement, move/rotate/scale gizmo. [S](<https://www.pcgamesn.com/inzoi/move-objects>)

### 1.10 Mac input and real-room clearances
- SketchUp: pinch zooms; two-finger swipe is user-assignable to orbit, pan or zoom, with Shift and Ctrl giving the other two. [P](<https://help.sketchup.com/en/trackpad-controls>)
- Apple lists pinch, two-finger rotate and two-finger double-tap (smart zoom) as standard gestures, and advises against redefining system-wide ones. [S](<https://support.apple.com/102482>) [S](<https://developer.apple.com/design/human-interface-guidelines/pointing-devices>)
- Sofa to coffee table: 14 in minimum, 18 recommended. Bed side: 24 minimum, 36 recommended. Bed foot: 36 minimum, 48 recommended. [P](<https://www.homestyler.com/article/ideas/walkway-width-guide-sofa-coffee-table-bed-and-door-clearances>)
- Walkways: 30 to 36 in. Dining chair pull-out varies by source from about 24 to 36 in. [S](<https://www.homesandgardens.com/interior-design/living-rooms/a-guide-to-living-room-clearances-measurements-and-spacing>) These are conventions, not code requirements.

## 2. What does not suit real measurements
| Game idea | Problem | Do instead |
|---|---|---|
| 1 m tiles, quarter-tile snapping | Real gaps are decided in centimetres | Snap to walls and furniture first; use a fine grid only as a fallback |
| Rooms built from whole tiles | Real walls are 3.42 m long and not always square | Walls carry exact lengths and angles; typed entry everywhere |
| Dragging walls or moving rooms casually | It silently breaks a measured plan | Lock the shell by default; explicit "Edit floor plan" mode |
| Scaling objects freely with [ and ] | A 2.1 m sofa must stay 2.1 m | Edit dimensions numerically; tag real products as fixed-size |
| Refusing any overlap | Real rooms are tight and measurements carry error | Show the overlap in cm, allow the drop, keep a warning |
| Fixed slots on tables | Fights the user, causes "red shelf" hacks | Continuous surfaces, with slots only as optional magnets |
| Sell prices, unlocks, scores, timers | Pressure or fiction | Running total with owned / to buy / maybe status |
| Game chooses positions (Design Home) | Takes away the fun part | Generate proposes, then every item is editable |
| Undo lost when leaving build mode | Loses work | Undo for the whole session, plus autosave and versions |

Ideas to keep: sticky carry, eyedropper, whole-room paint, cutaway, by-room and by-function catalogs, styled rooms, drag-a-finish, personal library.

## 3. Design recommendations
**Wall view (default cutaway).** Modes: up, cutaway, down. Compute per wall segment, per frame, as follows.
1. Focus room = room containing the camera target; keep the last one if the target leaves all rooms.
2. For each wall bordering the focus room, let `n` be the unit normal pointing out of that room and `v` the unit horizontal vector from wall midpoint to camera. Lower the wall when `dot(n, v) > 0.15`; raise it when `dot(n, v) < 0.05`. Between the two, keep the current state, which stops flicker.
3. For other walls, lower any that cross a sight line from the camera to the focus room's centre or inset corners (15 cm inset).
4. Lowered height is 10 cm in cutaway and down modes. Animate over 160 ms. Never change collision or snapping.
5. Windows, doors and art on a lowered wall show as 20% ghosts in cutaway and hide in down mode. Art stays selectable from the outliner.
6. While a wall item is carried, raise the wall under the pointer.
7. Above 75 degrees pitch, lower all walls. In walk view, raise all.

- **Selection.** Click selects; press-and-drag moves. Catalog items and duplicates stick to the pointer until clicked down. This differs from The Sims, where a click picks things up, because accidental nudges matter in a measured plan.
- **Catalog.** One browser with By Room and By Type tabs, plus My Library. Search matches name, tag, colour, material and style. Filters: style, colour, owned, price and **"fits this gap"** (max width, depth, height). Show W x D x H on every card. Swatches preview live on the placed item.
- **Finishes.** Named material channels per asset (frame, fabric, legs), at most four. Support palette swatches, wheel, hex, real-world pattern scale, and eyedropper pickup. Option-click with the paint tool applies a finish to all matching items.
- **Eyedropper.** Click copies the item with its finishes and starts carrying a copy. Option-click picks up only the finish.
- **Sledgehammer.** Keep K as a delete tool with hover highlight, but Delete on a selection is the main path. Deleting a table drops its items into the project tray, never destroys them.
- **Saved units.** Save asset, group, styled room, palette and floor plan separately. A styled room stores wall-relative anchors. Applying it to a different room re-solves positions, lists what did not fit, and is one undo step.
- **Budget.** Quiet total in the corner; expands to a shopping list. Red only if the user sets a limit.

## 4. (a) Recommended Mac control scheme
Principles: nothing needs a three-button mouse, an Fn key or a numpad. Every action also has a menu item or on-screen button. Camera gestures keep working while an item is carried.

### Camera and view
| Input | Trackpad | Mouse | Keyboard |
|---|---|---|---|
| Pan | Two-finger drag | Middle-drag, or Space+drag | W A S D; arrows if nothing selected |
| Orbit | Option + two-finger drag | Right-drag (over 4 pt) | Shift+W / Shift+S to tilt |
| Turn (yaw only) | Two-finger rotate | Right-drag horizontally | Q / E |
| Zoom to pointer | Pinch | Wheel (Magic Mouse: Cmd+scroll) | Z / X, also Cmd+= / Cmd+- |
| Frame item or room | Two-finger double-tap | Double-click empty floor | F (selection, else whole plan) |
| Top-down / 3D | Toolbar | Toolbar | T |
| Walk view at 1.6 m eye height | Toolbar, two-finger drag to look | Toolbar, right-drag to look | Shift+Tab; Esc leaves |
| Walls: more / less | Toolbar | Toolbar | ] / [ |
| Context menu | Two-finger click | Right-click (under 4 pt) | Control+click |

### Objects
| Input | Trackpad and mouse | Keyboard |
|---|---|---|
| Select | Click | Tab / Shift+Tab cycles in the room |
| Add to selection / box select | Shift+click / drag from empty floor | Cmd+A selects room contents |
| Move | Drag the item | Arrows 1 cm, Shift+arrows 10 cm, Option+arrows 1 mm |
| Carry without holding the button | Click a catalog card; click to drop | M on a selection, Return to drop |
| Rotate 45 degrees | On-screen ring | , and . |
| Rotate 15 degrees | Drag the ring | Shift+, and Shift+. |
| Rotate freely | Option + drag the ring | Type an angle in the inspector |
| Turn snapping off temporarily | Hold Option while moving | Hold Option |
| Lock to one axis | Hold Shift during a press-and-drag (not while carrying) | none |
| Keep placing copies | While carrying, Shift+click to drop | Shift+Return |
| Duplicate | Context menu | Cmd+D starts carrying the copy |
| Next / previous swatch | Click the swatch strip | C / Shift+C |
| Raise / lower (wall and hung items) | Drag the vertical handle | Up / Down arrows (Left / Right slide along the wall) |
| Exact distance to wall | Click a dimension label, type | Return edits the focused label |
| Cancel carry (item returns) | Right-click | Esc |
| Delete | Context menu | Delete (Backspace) key |

### Tools and app
| Input | Action |
|---|---|
| H or V / K / Y | Select / sledgehammer / measuring tape |
| I, or the eyedropper button | Eyedropper (E is taken by the camera) |
| R / B | Design (recolour) / walls (Edit floor plan mode only) |
| G / L | Show grid / cycle time of day (also in toolbar) |
| Cmd+G, Cmd+Shift+G, Cmd+L | Group, ungroup, lock (also in context menu) |
| Shift+click with paint or floor tool | Fill the whole room |
| Cmd+F or / | Search catalog |
| Cmd+Z / Cmd+Shift+Z | Undo / redo (also accept Cmd+Y) |
| Space (tap, catalog focused) | Quick Look the asset |
| Cmd+S, Cmd+Shift+S / ? | Save, duplicate project / shortcut overlay |

Implementation notes:
- `NSEvent.hasPreciseScrollingDeltas` is true for trackpads and Magic Mouse. Treat precise scroll as pan and coarse wheel ticks as zoom. Offer a "Scroll does: Automatic / Pan / Zoom / Orbit" setting, because some mice report precise deltas.
- Magic Mouse has no pinch: Cmd+scroll zooms on every device.
- Option has two jobs while carrying: it disables snapping, and Option+scroll orbits. Keep snapping off until Option is released; do not move the item during the orbit.
- Shift+, with an object selected means rotate, so match on key code as well as character for non-US layouts.
- Pitch limits 10 to 89 degrees; distance 0.5 to 40 m. Ignore momentum scrolling once a new gesture begins.
- Ignore single-letter shortcuts while a text field has focus.

## 5. (b) Placement and snapping rules
Store lengths in metres as Double. Show cm or ft-in by preference. Tolerances in points are converted to world distance at the item's depth, then clamped to the stated world range. At far zoom this prevents a sofa jumping half a metre.

### 5.1 Data per asset
- Support type: `floor`, `surface`, `wall`, `ceiling`, `rug`.
- One or more oriented boxes (a table is a top plus legs, so chairs can tuck under).
- Front direction; `backToWall` flag; optional support areas with usable height; clearance zones.

### 5.2 Per-frame algorithm
1. Cast the pointer ray, offset by the original grab point so the item does not jump.
2. Pick the support (5.3). Derive the raw position.
3. Collect snap candidates (5.4). If Option is held, skip them all.
4. Apply the best rotation candidate, then at most one candidate on each of two independent axes.
5. Resolve walls (5.6), then test overlaps and clearances.
6. Smooth only the drawn mesh (section 6). Measurements always use the resolved position.

### 5.3 Support selection
| Type | Rule |
|---|---|
| Floor | Intersect the ray with the floor plane; base at floor height |
| Surface | Highest upward-facing support hit by the ray. At least 60% of the base and its centre must be supported. Otherwise use the floor |
| Wall | Nearest raised wall face. Back sits 2 mm off the face. Stay 2 cm inside wall ends and avoid door and window openings |
| Ceiling | Project to the ceiling above the floor hit |
| Rug | Floor, 5 mm thick, never collides with furniture |

- Switch support only after the new one wins for 80 ms, to avoid flicker at table edges.
- An item on a surface becomes its child and moves, rotates and duplicates with it. Maximum nesting depth 4.
- If headroom in a shelf is less than item height, flag it red and show the shortfall.

### 5.4 Snap candidates, highest priority first
| # | Candidate | Capture | World clamp |
|---|---|---|---|
| 1 | Back or side flush to wall (gap 0, or the asset's set gap) | 12 pt | 3 to 15 cm |
| 2 | Corner: two walls at once | 14 pt | 3 to 18 cm |
| 3 | Edge to edge with adjacent furniture (gap 0) | 10 pt | 2 to 10 cm |
| 4 | Centred on a wall, window, or the furniture it faces or sits on | 8 pt | 2 to 8 cm |
| 5 | Edges or centres aligned with items within 3 m | 8 pt | 2 to 8 cm |
| 6 | Equal spacing between neighbours | 8 pt | 2 to 8 cm |
| 7 | Suggested gap (sofa to coffee table 45 cm) | 6 pt | 2 to 5 cm |
| 8 | Grid, only if enabled | nearest | none |

- Score = distance / capture radius + 0.1 x (priority - 1). Lowest wins; ties go to the snap already active.
- Release radius is 1.5 x the capture radius.
- If pointer speed exceeds 1200 pt/s, suspend 4 to 7 so fast moves feel free.
- Grid steps: metric 10, 5, 1 cm (default 5); imperial 6, 3, 1 in (default 3). Grid origin is a room corner, aligned to its longest wall. Off by default.
- Wall art: snap centre height to 145 cm (about 57 in), to a bottom edge 20 cm above furniture below, and to the centres or tops of nearby art; 5 cm default gap between frames.

### 5.5 Rotation
- Keys step 45 degrees **relative to the nearest wall direction**, not the world axes, so angled rooms work.
- Dragging the ring snaps every 15 degrees with a 4-degree capture; Option is continuous, shown to 0.1 degree.
- `backToWall` items turn to face the room when their centre is within 40 cm of a wall and the pointer is over that wall zone. Once the user rotates manually, disable this for the rest of the carry.
- Rotate around the footprint centre; a group rotates around its shared centre.

### 5.6 Collision and feedback
- Test footprints with the separating-axis test, then vertical extents. Contact up to **5 mm** deep counts as touching.
- **Walls:** solid. Slide along the face; up to 3 iterations for corners. If the pointer is over 50 cm beyond the wall, jump to the room on the other side. If no position fits (item wider than the alcove), show it red at the nearest position with the shortfall in cm.
- **Furniture:** overlap is allowed but flagged. Red over 5 mm, with a label such as "Overlaps sofa by 4 cm". It can still be dropped and is then listed under Issues.
- **Generate mode** treats any furniture overlap over 5 mm, or any blocked door, as a hard failure.
- Chairs may tuck under tables up to 70% of seat depth without a warning if heights clear.

| State | Footprint | Extra |
|---|---|---|
| Good | Green outline, 12% fill | Distances to nearest wall or item on 4 sides |
| Tight clearance | Amber hatch on the zone | "Walkway 68 cm, aim for 76 or more" |
| Overlap or door blocked | Red outline and hatch | Amount in cm, colliding item outlined |

Always pair colour with a pattern or icon for colour-blind users.

Default clearance warnings (editable): walkway under 76 cm; bed side under 61 cm; bed foot under 91 cm; sofa to coffee table under 36 or over 51 cm; dining chair pull-out under 61 cm; any overlap with a door swing. These convert the figures in 1.10.

### 5.7 Commit and undo
- One carry is one undo step, including children and snap changes. Arrow nudges within 600 ms merge.
- Esc restores position, rotation and parent exactly. Dropping outside the plan returns a moved item, or discards a new one.
- Stored values round to 1 mm and 0.1 degree. Re-dropping an unmoved item must not change them.

### 5.8 Acceptance tests
1. A 200.0 cm sofa fits a 200.0 cm alcove with no red; a 202.0 cm sofa is flagged.
2. Hovering at a snap boundary for 5 seconds causes no oscillation; Option held through a drag gives zero snapping.
3. Moving a table with a lamp, then undoing once, restores both.
4. In a room turned 17 degrees, pressing . four times turns the item exactly 180 degrees.
5. Orbiting a full circle changes each wall's cutaway state at most twice in a rectangular room.

## 6. (c) Feel details, ranked by value for effort
1. **No lag.** The carried item tracks the pointer on the next frame. Target 60 fps on M1, 120 on ProMotion. Nothing below matters without this.
2. **Grab offset preserved**, so items never jump on pickup.
3. **Magnetic snap with hysteresis**: draw the snap over 60 to 80 ms, and release cleanly.
4. **Reliable undo** that replays a 120 ms move back, so you see what changed.
5. **Live distances** while carrying. This is the real-measurement equivalent of game juice.
6. **Lift and settle.** Lift 4 cm over 90 ms with a softer, wider shadow; on drop fall for 110 ms and squash 2% for 80 ms. Visual only.
7. **Material drop sounds.** Start with about 6 item materials x 5 surfaces, using softer-material-wins to merge pairs, 4 variants each, pitch varied by 3%. Pickup sound under 80 ms.
8. **Smooth cutaway** (160 ms) with no flicker.
9. **Zoom to pointer and eased framing** (250 ms, interruptible by any input).
10. **Live swatch hover** on the real object, reverting on exit.
11. **Trackpad haptics** through `NSHapticFeedbackManager` alignment feedback on wall, centre and alignment snaps; at most one per 100 ms.
12. **Contents ride along** when furniture moves.
13. **Room-fill paint ripple** from the click point, 200 ms.
14. **Generated rooms assemble** item by item over about 1.5 seconds, skippable by any click.
15. **Time-of-day scrub** with moving shadows; a lamp placed at night switches on.

Guardrails: separate volume for effects, honour Reduce Motion by replacing movement with short fades, and never let an animation block the next input.

## 7. Gaps to close
- Verify every [R] item, invalid-placement visuals and slot cycling by playing the Sims 4 base game (free to download).
- EA's help page timed out, and several EA forum, Carl's Guide and Prima pages refused automated fetches, so those rest on search summaries.
- The tolerances in section 5 need a prototype and hands-on tuning with both a trackpad and a wheel mouse.
