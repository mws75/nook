# Product spec

Working name: **Nook** (easy to change). A native macOS app for designing a real apartment with the ease of The Sims and real measurements.

Research behind this spec: [`research/`](research/). Architecture and tickets are separate documents.

## Who it is for

One person, not a designer, planning their own apartment on an Apple Silicon Mac. They have a floor plan, some measurements, photos and saved Pinterest images. They want to try ideas, see them in 3D and know whether things fit.

## Principles

1. **Real measurements.** Every wall and item has a true size. Feet and inches by default, metric available.
2. **Playful and forgiving.** Direct dragging, instant feedback, and every change can be undone.
3. **Offline and free at the core.** No account. Cloud AI is optional, off by default, uses the user's own key, and shows what will be sent.
4. **Editable results.** Generate mode places real furniture that can be moved, never just a picture.
5. **Geometry is enforced in code.** AI may suggest style and items. It never decides coordinates.
6. **Fast.** Target 60 fps on M1 with about 150 items.

## Core concepts

| Concept | Meaning |
|---|---|
| Project | One home: floor plan, placed items, moodboard, photos and saved versions. Self-contained file |
| Library | Shared across projects: furniture, decor, palettes, finishes, floor plans, styled rooms |
| Asset | A parametric furniture type with size, style and up to four material channels, or an imported model |
| Version | A saved look for the same floor plan (layout and finishes) |

Adding a library asset to a project **copies** it. Editing or deleting the library item never changes an existing project.

## Main flows

1. **Plan my apartment.** New project, import a plan image or PDF, set the scale from one known length, trace walls, add doors and windows, see it in 3D.
2. **No plan to hand.** Open the floor plan designer on a blank page and drag out rooms, walls, doors, windows, counters and fixtures to scale. Or start from the sample apartment.
3. **Decorate.** Open the catalog, pick up an item, place it, resize it, recolour it.
4. **Use my inspiration.** Drop images on the moodboard, get a palette and style, apply them to the home.
5. **Generate.** Pick a room, choose assets or let the app choose, pick a palette, get several layouts, apply one, then adjust it.
6. **Super design.** From a plan and moodboard alone, get several complete designs for the whole home.
7. **Reuse.** Save assets, palettes, plans and styled rooms, then use them in another project.

## Features for the first complete version

### A. Projects and files
- A1 Home screen with recent projects, new project, sample apartment.
- A2 Project saved as one file that holds its own images and assets. Autosave. Opens on another Mac.
- A3 Undo and redo for every edit, including generated designs as a single step.
- A4 Saved versions: create, rename, switch, delete. Switching never changes the walls.

### B. Floor plan editor (2D)
- B1 Import PNG, JPG, HEIC or PDF. Adjust opacity.
- B2 Calibrate with two points and a typed length such as `12'6"`, `3.8 m` or `385 cm`. Show the resulting overall size as a check.
- B3 Draw walls by clicking a chain. Snap to corners, wall lines, angles and grid. Show live length; typing sets it exactly.
- B4 Move corners and walls; connected walls follow. Edit thickness and height.
- B5 Doors, windows and openings snap to walls, slide, and have editable size and swing.
- B6 Closed loops become rooms automatically, with name, type and area.
- B7 Automatic wall detection offers a draft to accept, edit or reject. It never replaces existing walls without asking.

### C. 3D design view
- C1 Dollhouse, top-down and first-person walk views. First person does not pass through walls.
- C2 Walls up, cutaway or down. Cutaway picks walls automatically without flicker.
- C3 Click to select, drag to move. Catalog items stick to the pointer until placed.
- C4 Snapping to walls, corners, furniture edges, centres and alignment. Hold Option to disable.
- C5 Rotate, duplicate, swap in place, delete, lock, and raise or lower wall items.
- C6 Live distances to nearby walls and items while moving.
- C7 Lamps sit on tables and move with them. Art hangs on walls. Rugs go underneath.
- C8 Walls are solid. Furniture overlap is allowed but flagged with the amount.
- C9 Non-blocking warnings for tight walkways and blocked doors.
- C10 Paint walls and floors, one surface or a whole room.
- C11 Eyedropper to copy an item or only its finish.
- C12 Time of day lighting.

### D. Catalog and library
- D1 Browse by room or type, search, favourites and recents. Every card shows its size.
- D2 Parametric furniture with editable width, depth, height, style and colours.
- D3 Save any customised item to My Library.
- D4 Create an asset from a photo: pick the type, type the size, colours come from the photo. For art and rugs, the photo becomes the surface.
- D5 Import USDZ or OBJ models, then set their real size.

### E. Moodboard, palettes and photos
- E1 Drop, paste or import images. Keep a source link and note for each.
- E2 Extract a palette and assign roles: walls, floor, large furniture, accents. Swap roles by dragging.
- E3 Save palettes to the library and apply them to a room or the whole home in one step.
- E4 Detect style and let the user correct it.
- E5 Attach room photos and view them beside the 3D scene.

### F. Generate
- F1 Choose room, assets (or automatic), palette, style and preferences such as "more open".
- F2 Show at least three different layouts in seconds. Same seed gives the same result.
- F3 No overlap, no item through a wall, no blocked door. Items that do not fit are listed with the reason.
- F4 Locked items stay where they are.
- F5 Super design for the whole home, starting from images and an empty plan.

### G. Output
- G1 Save a high-resolution picture of the current view.
- G2 Item list with sizes, plus optional price and link, exported as CSV.

## Later, not in the first version

Photorealistic AI renders, cloud photo-to-3D, Object Capture scanning, a walking character, iPhone room scans, multiple floors, and Claude-assisted plan repair.

## Not planned

Roofs, landscaping, construction drawings, collaboration and accounts.

## Known limits to state in the app

- Clearance advice is for comfort. It is not building code.
- Wall detection worked on clean synthetic plans in testing. It has not been tested on real ones, so tracing is the dependable route.
- Pinterest boards cannot be linked directly. New apps may be refused access to personal boards, and the API rules forbid storing its data. Saved images can be dragged or pasted in.
- One photo cannot reveal an item's real size, so the app asks for it.

## Done means

1. A new user can go from a plan image to a furnished 3D room without help.
2. Saving, quitting and reopening restores the same scene.
3. Generate returns valid layouts for living room, bedroom, dining and office spaces, including an L-shaped room.
4. The 150-item benchmark scene meets the frame target on this Mac, with measured results recorded.
5. Automated tests cover geometry, files, snapping, palette and layout. The running app has been checked by eye.
