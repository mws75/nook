# 01 - Interior design apps and the inspiration video

Researched 2026-12-16. Sections 1-4 are sourced facts unless marked **Opinion** or **Inference**. Sections 5-6 are recommendations.

Evidence labels:
- **[vendor]** the maker's own docs or marketing
- **[review]** independent editorial review
- **[user]** individual user reviews, so anecdotal
- **[snippet]** seen only in a search summary; the page was not opened (Capterra, Trustpilot, Dwell, Apartment Therapy and the RoomSketcher help centre blocked automated access)

No app was used hands-on.

## 1. The video

["Redesign your home with GPT-6.3 Astra"](https://www.youtube.com/watch?v=bhfZ-GUJEI4), channel "Joe from OpenAI", published 2026-12-11, 79 seconds.

### What was and was not accessible
- **Accessible:** title, channel and description; the full-size thumbnail; YouTube's 80 seek-preview stills (one per second, 320x180).
- **Not accessible:** the narration. An auto-caption track is listed but downloaded empty. The video was not played. Motion, audio, drag behaviour and anything between the stills are **unknown**.

### What the description says
- The author wanted to rethink apartment/home shopping: different furniture, paint, "my artwork".
- Inputs: "Some reference photos, a basic floor plan, and a few hours of cookin'".
- The demo was re-recorded by having the model "record itself doing the demo".

### The prompt (read from a low-resolution still; minor wording errors possible)
> Take the pictures of the space for this floor plan. And I want you to create a 3D model that I can walk through that feels like The Sims walking around. And I want to be able to have multiple different versions of furniture layouts. Think maximalism, minimalism, different color palettes. The goal is to take this space and allow for fast redesigns to showcase to different potential or prospective buyers. And so to take what exists, replace furniture, update furniture, add artwork, remove it. But the key factor is to be able to move through it in a third person perspective like a Sims and a first person moving around view.

Attached to it: four room photos and one floor plan image.

### What the stills show

| Area | Visible |
|---|---|
| Main view | Whole apartment as a cutaway "dollhouse" on a plain pale background; walls appear full height in early stills and cut low in later ones |
| View switch (top centre) | First person / Third person / Floor plan |
| Third person | An avatar walking through the furnished rooms |
| First person | Eye-level view with an outdoor scene through the windows; minimap at lower left |
| Style strip (bottom) | Original, Minimalist, Maximalist, Mid-century, Live & work |
| Right panel "Redesign" | Tabs: In room, Furniture, Art, Colors; undo/redo; "Save version" button |
| In room tab | Room picker, item list with thumbnails, a control beside each item |
| Colors tab | Palettes Pearl, Linen, Jewel, Ochre, Lagoon, Clay, Grove, Graphite; wall paint swatches plus a custom colour wheel |
| Art tab | "On the walls" list, plus an "Add artwork" grid |
| View tools (right edge) | 2D, a cutaway/walls icon, a sun/light icon, zoom in/out, recentre |
| Reference viewer | Original photos and floor plan, with a button to jump to that room |
| Overflow menu | Best reading: saved versions, compare layouts, photos and plan, download 3D model |

Between styles, furniture *and* palette change while the walls stay the same.

**Inference:** this is one pre-modelled apartment with prepared styles, aimed at property listings. No still shows importing a new plan, calibrating scale, editing walls, or dragging furniture. Those are the parts of our brief the video does not demonstrate, and they are the harder parts.

## 2. App comparison

| App | Getting a plan in | Strengths | Complaints |
|---|---|---|---|
| [Planner 5D](https://support.planner5d.com/en/articles/14434484-how-to-upload-a-floor-plan) | AI recognition of image/PDF/CAD; two-point scale step | Easy, well organised, recents and favourites [[review]](https://www.techradar.com/reviews/planner-5d) | Slowed the reviewer's computer "to a crawl"; paywalled catalogue; billing disputes [snippet] |
| [Homestyler](https://www.homestyler.com/forum/view/2092564746527305729) | Crop, then manual trace or Auto Generate (Beta) | Flexible; AI Decor furnishes a home in seconds [[review]](https://www.techradar.com/reviews/homestyler) | Premium items poorly marked; structure is 2D-only; lag on large scenes (reported by a [competitor](https://arcadium3d.com/articles/arcadium-3d-vs-homestyler) and [MacHow2](https://machow2.com/homestyler-review/)) |
| [RoomSketcher](https://www.roomsketcher.com/features/pro-features/draw-from-a-blueprint/) | Trace over image, or AI Convert | Easy; fast 2D to 3D [snippet] | Limited custom elements and furniture range [snippet] |
| [Sweet Home 3D](https://www.sweethome3d.com/userGuide.html) | Wizard: image, known length, origin; manual trace | Free, light, linked 2D/3D panes | Basic rendering; users want a larger library [snippet] |
| [Coohom](https://www.coohom.com/helpcenter/floor-plan-auto-fix-imported-2d-floor-plans-with-ai) | Recognition plus a dedicated check-and-fix page | Best documented correction flow found | Can feel intimidating to learners [snippet] |
| [HomeByMe](https://home.by.me/en/tutorials/how-to-import-a-floor-plan) | Background image: scale, opacity, orientation, trace | Easy, browser-based [snippet] | Lag; awkward object positioning and sizing [snippet] |
| [Floorplanner](https://www.techradar.com/reviews/floorplanner) | JPEG/PNG/PDF upload, wizard, or blank | "Incredibly easy"; fast; live dimensions | Free tier: 5 projects, small watermarked exports, 10-minute export cooldown |
| [Live Home 3D](https://www.livehome3d.com/useful-articles/how-to-turn-a-blueprint-into-a-digital-floor-plan) | Drag in image, set scale with Dimension tool, trace | Native Mac, offline core, split 2D/3D [[review]](https://machow2.com/live-home-3d-review/) | 3D navigation "can be tricky"; one renderer crashed [[review]](https://www.techradar.com/pro/software-services/belight-software-live-home-3d-review) |
| [Magicplan](https://help.magicplan.app/autoscan-faq) | Phone scan; LiDAR auto-scan on supported devices | Quick capture without a drawing | Lighting-sensitive; unclosed rooms must be rescanned; stairs added by hand |

Live Home 3D is the closest existing product: a native Mac home design app. It ships about 2,400 objects and 2,100 materials, per MacHow2.

## 3. Findings by topic

### 3.1 Core workflow
Sweet Home 3D documents the common order: import blueprint, trace walls, set wall properties, add doors and windows, add furniture, then finish rooms ([guide](https://www.sweethome3d.com/userGuide.html)). Others add shortcuts:
- Floorplanner's wizard: 18 room shapes, colour-coded editable dimensions, then furniture templates.
- Planner 5D's [Smart Wizard](https://support.planner5d.com/en/articles/16127121-how-to-use-smart-wizard): shape, dimensions, room type, style, then **Shuffle** for another layout.

### 3.2 Import, calibration and tracing
- **Two-point calibration is the norm.** Planner 5D: click two points, enter the actual distance, confirm. Homestyler aligns a ruler to a known wall. Sweet Home 3D drags a line's endpoints.
- **Crop first.** Homestyler asks users to exclude title blocks and borders.
- **Keep the source visible.** HomeByMe offers opacity; RoomSketcher has show/hide; Coohom has an opacity slider and hold-key.
- **Automatic recognition needs clean input.** Planner 5D rejects perspective photos, advises against handwritten sketches, blur and shadows, and wants one floor per image.
- **It can be slow.** Planner 5D quotes 10 minutes to 24 hours.
- **It needs correction.** Coohom lets users re-recognise an area, align walls and delete components before accepting. Homestyler says to fix mismatches manually.
- **Missing scale breaks results.** Homestyler advises labelling at least one real dimension ([article](https://www.homestyler.com/article/floorplanner/mastering-ai-floor-plan-conversion)) [vendor].

### 3.3 Wall, door and window conventions
- **Chained drawing:** click to start, each click ends one wall and starts the next; double-click or Escape finishes (Sweet Home 3D).
- **Angle snapping:** 15-degree steps, with a modifier key to disable (Sweet Home 3D; Cmd on macOS).
- **Typed precision:** press Enter while drawing to type length and angle (Sweet Home 3D).
- **Connected walls follow:** dragging a wall resizes its neighbours (Planner 5D, Homestyler, Floorplanner, Live Home 3D).
- **Corner handles:** drag a junction to reshape both walls (Floorplanner).
- **Live dimensions** while editing (Floorplanner).
- **Automatic floors/ceilings** for closed rooms (Live Home 3D).
- **Openings belong to walls:** doors and windows snap, align to the wall, and cut their own holes. Users draw walls straight through.
- **2D is the structural view.** Homestyler blocks structural edits in 3D; Live Home 3D offers all options only in 2D.
- **Reported edge cases** ([Planner 5D App Store reviews](https://apps.apple.com/us/app/planner-5d/id606173978)) [user]: doors that will not fit short walls, 2D/3D door mismatch, shared walls that cannot be edited as one, unreadable dimensions on short walls, missing sliding/bypass doors.

### 3.4 Furniture placement
- Dropped furniture turns its back to the nearest wall; small items dropped on larger ones sit on top (Sweet Home 3D).
- Each object knows its surface: sofa to floor, light to ceiling (Live Home 3D "Glue by").
- Objects can be grouped and moved together (Planner 5D).
- Planner 5D turns a transparent-background image into a 3D object; TechRadar called results "remarkably good" on a handful of tries. Coohom and Homestyler also advertise photo-to-3D [vendor].

### 3.5 Projects versus library
- **Sweet Home 3D:** a project file can contain imported models that are absent from the default catalogue, so it survives being moved. Libraries are separate installable SH3F files. An imported model can go to the catalogue, the home, or both.
- **Planner 5D:** Recents and Favourites sit beside the catalogue.
- **Floorplanner:** a library of favourite objects is a paid feature.
- **Live Home 3D:** a resized piece can be saved to the library ([MacSources](https://macsources.com/live-home-3d-mac-app-review/)) [snippet].
- No reviewed source described saved palettes and furniture being reused together across projects. That is absence of evidence, not proof that no app does it.

### 3.6 What beginners like and dislike
- **Like:** drag and drop, quick 2D/3D switching, instant rooms, snapping, templates, automatic furnishing.
- **Dislike:** paywalled items discovered mid-design, lag on furnished homes, export limits and watermarks, awkward 3D navigation, catalogue gaps.

## 4. AI features and their failings

Two different approaches are sold as "AI design":

**A. Image restyling (RoomGPT, Interior AI, Spacely).** A photo goes in and a new picture comes out.
- Interior AI's debut version tended to rearrange windows, doors and ceiling heights, giving a "nonfunctional image" ([Business of Home](https://businessofhome.com/articles/the-ai-interior-design-gold-rush-is-on.html)).
- It now offers a mode that stays close to the room's shape, and says its Creative mode follows the construction less ([Interior AI](https://interiorai.com/)) [vendor].
- [RoomGPT](https://www.roomgpt.io/) promises a transformation "with just one photo"; [Spacely](https://www.spacely.ai/) claims geometry stays intact [vendor]. Neither claim was tested.
- The same article found Collov's product matching confused sofas with chairs, and "make the walls red" also reddened the art and sofa.

**B. Editable layout generation (Planner 5D, Homestyler AI Decor, Coohom AI Layout).** Real objects are placed in the model.
- Planner 5D's [GPT-6 Astra case study](https://planner5d.com/blog/gpt-6-astra-for-interior-design/) [vendor, so it favours its own editor] found AI plans looked convincing but had poor circulation and odd adjacencies. Spatial reasoning was the weakest part.
- It worked better as repeated refinement than as one prompt, and results were limited by what the catalogue contained.

## 5. Opinions: what this means for our app

1. **Build approach B.** Generate an editable scene made of library assets. Any photorealistic image should be an optional extra, never the design itself.
2. **Trace-first, recognition second.** Calibrate-and-trace always works offline. Automatic wall detection should produce a draft that the user reviews.
3. **Let code enforce geometry.** AI or rules may propose style and arrangement; deterministic checks decide whether it fits.
4. **Copy the video's simplicity:** three view modes, a style strip, a four-tab panel and Save version.
5. **Performance is a feature.** Lag is a repeated complaint, and a native Mac app can win there.
6. **Avoid the resentments:** no accounts, locked items, watermarks or credit surprises. If a cloud AI service is ever used, ask first and show any cost.
7. **Snapshot assets into projects.** Editing or deleting a library item must not silently change old rooms.

## 6. Prioritized features

Numeric targets are proposals, not measured competitor results.

### Must

| # | Feature | Rationale | Acceptance behaviour |
|---|---|---|---|
| M1 | Plan import and two-point calibration | Everything depends on true scale | Import PNG/JPG/PDF, crop and rotate. Click two points, type `12'6"` or `3.8 m`; that line then measures the typed length within 1%. Can be redone later. |
| M2 | Trace walls with snapping | Reliable on any plan | Click-chained walls; Escape ends. Snaps to endpoints and 15-degree steps, modifier disables. Length is shown live and can be typed. Underlay opacity adjusts. |
| M3 | Wall editing | First traces are never perfect | Drag a wall or corner and connected walls follow with no gaps. Shared walls are one object. Thickness and height are editable. |
| M4 | Doors, windows, openings | Needed for realism and layout checks | Snap to the nearest wall, cut the hole, and slide along it. Moving the wall moves them. Width, sill height and swing are editable; 2D and 3D always match. Includes sliding and bypass doors. |
| M5 | Automatic rooms and 3D | The moment the plan becomes a home | Closing a wall loop creates a named room with floor and area. 3D updates without a build step. |
| M6 | Sims-style furniture placement | Core of the brief | Drag from the catalogue with a live ghost; back faces the wall; rotate with a key. Invalid spots are visibly flagged. Move, duplicate, replace and delete all work in 3D. |
| M7 | Real dimensions on every item | Otherwise it cannot answer "will my sofa fit?" | Width, depth and height can be typed. 2D footprint and 3D size match exactly. |
| M8 | Shared library | Explicit user requirement | Save furniture, decor, materials and palettes once and use them in any project. Deleting a library item leaves existing projects intact. |
| M9 | Self-contained projects, autosave, undo | Protects the user's work | Reopening restores the same scene. A project copied to another Mac opens with its assets. Every edit can be undone; a crash loses at most 30 seconds. |
| M10 | Moodboard to palette | Explicit requirement; works locally | Drop in several images and get 5-8 editable swatches. Save as a palette; apply to walls, floors and furniture as one undoable step. |
| M11 | Generate from chosen assets | Explicit requirement | Pick a room, assets and palette; get editable furniture, not a picture. Nothing overlaps, crosses walls or blocks doors. Locked items stay put. Items that do not fit are listed with a reason. |
| M12 | Dollhouse and first-person views | Heart of the video; 3D navigation is a known weakness | Near walls fade or cut away. First person stays at eye height and does not pass through walls. One control recentres the view. |
| M13 | Smooth on M1 | Lag is a top complaint | Target 60 fps with a furnished two-bedroom home of about 150 objects on a base M1. |

### Should

| # | Feature | Rationale | Acceptance behaviour |
|---|---|---|---|
| S1 | Saved versions and compare | The video's central idea: many looks, one apartment | Save version keeps layout and finishes. Switching leaves the walls unchanged. Two versions can be viewed side by side. |
| S2 | Super design mode | Explicit requirement; builds on M10 and M11 | With moodboards and an empty plan, produces at least three distinct editable options for the home. Shows the palette and style it inferred, and lets the user correct them. |
| S3 | Assisted wall detection | Speeds up clean plans | Shows proposed walls over the source with accept, edit and delete. Never replaces existing walls without confirmation. Tracing remains one click away. |
| S4 | Third-person avatar | Called the "key factor" in the video prompt | A character walks the rooms with collision, and the user can switch to first person at the same spot. |
| S5 | Fit and clearance hints | AI layouts fail on circulation | Non-blocking warnings with adjustable limits. Starting values: sofa to coffee table 14-20 in, bed walkway side 24 in minimum ([source](https://www.homestyler.com/article/ideas/walkway-width-guide-sofa-coffee-table-bed-and-door-clearances)). Guidelines, not building code. |
| S6 | Reference photos per room | Lets users check the model against reality | Attach photos to a room and view them beside the 3D scene. |
| S7 | Wall art from own images | Personal, cheap and shown in the video | Drop in an image, set its real size, and it hangs flat on the wall. Reusable from the library. |
| S8 | Room starter | Helps users with no plan | Pick a shape, type dimensions, and get an editable room. |
| S9 | Favourites, recents, search | Keeps a growing library usable | Search by name, type, colour or size; recent items appear automatically. |

### Could

| # | Feature | Rationale | Acceptance behaviour |
|---|---|---|---|
| C1 | Photo to 3D furniture | Attractive, but quality and tooling are uncertain | Starts from the photo and typed dimensions; the user approves the result before saving. A simple sized stand-in is always available. |
| C2 | Import 3D models | Fills catalogue gaps | Import USDZ/OBJ, set front and real size, save to library. |
| C3 | Photorealistic still | Good for sharing | Renders the current camera view; geometry is unchanged. |
| C4 | iPhone room scan import | Avoids tracing | Imports a scan as editable walls, with a prompt to verify one measurement. |
| C5 | Shopping list | Turns a design into action | Exports items with sizes, plus links and prices the user entered. |
| C6 | Multiple floors | Rare in apartments | Add a level with the floor below shown faintly. |

### Leave out for now
Roofs, terrain, landscaping, CAD/BIM output, collaboration and accounts. They serve professionals or whole-house builds, not one person's apartment.

## 7. Gaps to resolve
- The video's narration. The user can summarise anything said that the stills do not show.
- How Pinterest boards will be imported. Not researched here; dragging in saved images is the safe baseline.
- Hands-on checks. Trying Live Home 3D's and Sweet Home 3D's free versions would test the interaction claims above.
