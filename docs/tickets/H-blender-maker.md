# H. Detailed items with Blender

Plan written 2026-12-17. **Built the same day; see "What was built" at the end.** Adds a third way to make an item from photos, "Detailed", that builds the shape in Blender instead of from Nook's simple parts. Quick and Careful stay as they are and stay the default.

## How it will work

The loop is the one "Make from photos" already uses. Only the builder changes.

1. Claude gets the photos and answers with a Blender Python script (plus the same name, size, category and notes as today).
2. Nook, not Claude, runs Blender in the background on that script. Blender writes a USDZ file.
3. Nook loads the USDZ with the importer it already has, draws it beside the photos from the matched angle with its own renderer, and sends that sheet back.
4. Claude sends a corrected script. Up to three rounds. Every version is kept so the user picks the best.

Decisions that follow from this:

- **Claude keeps having no tools.** It only writes text. Nook starts Blender itself, so nothing Claude writes can run anything except inside Blender.
- **Blender runs boxed in.** `blender -b --factory-startup --python-exit-code 1 --python run.py`, wrapped in `sandbox-exec` with a profile that denies network and allows writing only in one scratch folder. Time limit per run, killed on Stop.
- **Nook draws the comparison pictures**, not Blender, so what Claude checks is what the user will see in the room.
- **The script is saved with the item**, so "Change it with Claude…" can continue from it later.
- **Words only is the same path** with no photos: "describe it" instead of dropping pictures.

## Step 0. Trial before building anything (go / no-go)

Needs Blender installed. No app changes.

- [ ] Find Blender (`/Applications/Blender.app/Contents/MacOS/Blender`), note the version, check it runs with `-b`.
- [ ] Write the helper file `nook.py` (see Step 2) and one hand-driven loop script in the scratch folder.
- [ ] Run the chair and the bear through three rounds with real Claude.
- [ ] Load each USDZ through `ModelImport.load` and check: right way up, size in metres, front faces +z, and **each material arrives as its own colorable channel**. This last one is the main unknown.
- [ ] Check the sandbox profile really blocks network and outside writes.
- [ ] Put the results beside today's Careful results and note the time per round.

Go on only if the shapes are clearly better than Careful and materials stay editable. If materials do not survive import, fix the importer first (Step 3) or stop.

## Step 1. Running Blender (MakerKit/Blender.swift)

- [ ] `Blender.find()`: the usual app path, Homebrew path, then a path the user chose (UserDefaults `nook.blenderPath`), like `ClaudeSession.find()`.
- [ ] `Blender.run(script:in:timeout:)`: writes the script and `nook.py` to a fresh scratch folder, starts Blender under the sandbox profile with a whitelisted environment, returns the USDZ or an error holding the last lines of the Python traceback.
- [ ] Errors in plain English: not installed, too old, script failed, took too long, stopped, nothing made.
- [ ] Stop kills the process and removes the scratch folder.

## Step 2. What Claude is told (MakerKit/Instructions.swift, Resources/nook.py)

- [ ] `nook.py`, loaded before every script, so scripts stay short and mistakes are few:
  - starts from an empty scene, metres, and Nook's axes (Nook: y up, +z front; Blender: z up, −y front) converted once at export;
  - helpers for the common things: `material(name, color, kind)`, `soft_box`, `lathe`, `tube`, `mirror`, `bevel`, `subdivide`, `finish()`;
  - `finish()` applies modifiers, joins by material, puts the origin at the centre of the footprint on the floor, cuts the model down to the triangle limit, checks for loose floating pieces, exports USDZ and prints a short JSON report (size, triangles, materials, warnings).
- [ ] Prompt for Detailed mode: same method as today (inventory first, settle scale, match the camera, biggest error first, plain unseen sides), the helper list, plain `bpy` allowed for anything else, no file or network access, no add-ons, at most about 8 named materials.
- [ ] Limits to start with and tune in Step 0: 40,000 triangles, 60 s per Blender run.

## Step 3. Into the maker (MakerKit/Maker.swift, DesignCore, LibraryUI/Logic/ModelImport.swift)

- [ ] `Care.detailed` (opus, high effort, 3 reviews).
- [ ] The draft holds either a recipe or a script. A script failure goes back to Claude with the traceback, at most two repair tries per round, and does not use up a review.
- [ ] Building becomes: run Blender, import, make the `Asset` with `.model(file:)`, materials named from the script, the script stored beside the model file in the vault.
- [ ] Importer: keep material names as channels with readable titles; whatever Step 0 shows is missing.
- [ ] `reopen` works for these items by reading the stored script.
- [ ] Hand changes to size, type and placing carry through later rounds, as they do now.

## Step 4. In the app (LibraryUI/Sheets/MakerSheet.swift)

- [ ] "How carefully" gets a third choice, Detailed, shown only when Blender is found; otherwise one line saying it needs Blender, with "Show Nook where it is…".
- [ ] Honest time note under it, from the Step 0 measurements.
- [ ] Progress text for the new steps ("Building it in Blender…", "Fixing a mistake in the model…").
- [ ] Start with no photos: a "Describe it instead" field, Detailed or Careful.
- [ ] "Change it with Claude…" in the inspector for Blender-made items.

## Step 5. Checks

- [ ] Tests with a fake Blender and fake Claude: good run, script error then repair, timeout, stop midway, Blender missing, over the triangle limit, stored script reopened.
- [ ] One real, env-gated test like today's `NOOK_MAKE`, with `NOOK_CARE=detailed`.
- [ ] Whole suite.
- [ ] Walk it in the driver copy of the app: make, close the window, reopen, change, save and place, recolor a material, quit and reopen the project.
- [ ] Also walk the parts of today's maker not yet tried in the app: Ask for a change, cropping, Quick.

## Step 6. Finish

- [ ] Update `docs/research/06-photo-to-3d.md` with the measured results and `docs/STATUS.md` with the test count.
- [ ] Build to `build/Nook-new.app`, swap into `build/Nook.app` (wait for quit if Nook is open).
- [ ] Report: how to use it, measured times, limits.

## Risks

| Risk | What I will do |
|---|---|
| Materials do not come through as separate colorable channels | Found in Step 0; fix the importer or stop |
| Scripts fail often | Helper file covers the common shapes; traceback goes back for repair; fall back to Careful and say so |
| Too slow to be pleasant | It already runs in the background; say the real time up front |
| A script does something it should not | No tools for Claude, sandbox around Blender, no network, one scratch folder, time limit |
| `sandbox-exec` is marked deprecated by Apple | It still works on macOS 26; checked in Step 0. If it stops working, run with the folder and time limits only and say so in the app |
| Models too heavy for smooth rooms | Triangle limit enforced in `finish()` and checked again on import |
| Blender's licence (GPL) | Nook only starts the user's own copy as a separate program and ships none of it |

## What was built (2026-12-17)

- Trial (Step 0): chair and bear, three checks each, 8 Blender runs, no script errors. Clearly better shapes than Careful. Blender itself takes about 4 s per run; the time goes to Claude writing the script.
- Change from the plan: no USDZ. Imported models cannot be recolored in Nook, so `finish()` in the helper writes a small shape file (`.nookmesh`: shape grouped by material, collision boxes, resting tops). It is stored in the vault and named in `Recipe.mesh`, with the script in `Recipe.script`, so these items are ordinary recipe items: recolorable, resizable, changeable later.
- Code: `MakerKit/Blender.swift` (find, boxed-in run), `MakerKit/NookPy.swift` (the helper), `GeometryKit/RecipeMesh.swift` (reader), `DesignCore` (`Recipe.mesh/script`, `MeshFiles`), `Maker` (`Care.detailed`, `sculpt`), `Instructions.blender`, `MakerSheet` (third choice, Find Blender, describe without photos).
- Measured through the app's own code: chair 307 s, bear about 5 min, a change ("make the scarf navy blue") under 2 min.
- Tests: shape file reading, fake Blender with a failing script that gets repaired, change, reopen, Blender missing; and with the real Blender: all helpers build, and reading the home folder, writing outside the scratch folder, the network and starting programs are all refused. 216 pass.
- Walked in the driver copy: drop photo, Detailed, make, ask for a change, save and place, quit, reopen (item in project and My Library).
- Not walked: "Change it with Claude…" from the inspector on a Detailed item, describing without photos, Find Blender, the 3D view itself (screenshots of it come out blank in the driver).

## Edit by hand in Blender (2026-12-18)

"Change it yourself" in the result: **Open in Blender** writes the chosen version as a `.blend` in the app's data folder under `Blender/` and opens it; **Bring back** reads the file as last saved, as a new version "Edited in Blender". Detailed items open with their parts and modifiers live; Quick and Careful items open as one object for each material. Colors and material names changed in Blender come back. A hand-edited version has no script, so Claude cannot continue from it (earlier versions still can), and pictures cut from photos onto a material do not survive. Reading back runs in the same boxed-in Blender with the file's own scripts switched off. Tested with the real Blender without a window; opening the Blender window itself was not walked.

**Edit in Blender from Manage library (2026-12-18).** Each saved item tile has "Edit in Blender" beside "Place" (when a project is open and Blender is found; not for imported 3D files). It opens the item in Blender and the maker window; "Bring back" then "Save changes" replaces that library item in place. Catalog items saved to the library can be edited this way too; they come back as hand-shaped items. Walked in the driver copy with the real Blender: bear recolored and reshaped in the file, brought back, saved; the library still had two items.
