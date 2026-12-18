# Architecture

Native macOS 26 app. SwiftUI and AppKit for the interface, RealityKit for 3D, SwiftPM for builds. No third-party packages.
Evidence for these choices: [`research/04-3d-tech-stack.md`](research/04-3d-tech-stack.md).

## Modules

Lower layers never import upper ones. `Package.swift` holds the real graph.

| Layer | Module | Owns |
|---|---|---|
| Core | `DesignCore` | Model, units, colour, undo, files, library, shared UI state, types passed between modules |
| Logic | `PlanKit` | Room detection, wall and opening edits, plan templates |
| Logic | `GeometryKit` | Meshes and collision shapes for walls, floors and furniture. Plain arrays, no RealityKit |
| Logic | `CatalogKit` | Built-in assets and search |
| Logic | `LayoutKit` | Snapping, collisions, issues, layout solver, room programs |
| Logic | `InspirationKit` | Palette, style, plan extraction, image loading, cutout |
| 3D | `RenderKit` | Scene from model, materials, lights, camera, viewport, snapshots |
| UI | `PlanUI`, `StudioUI`, `LibraryUI`, `InspireUI`, `GenerateUI` | One feature each |
| Shell | `NookApp` | Window, menus, modes, versions |

UI modules never import each other. They communicate through `ProjectSession` (saved) and `Workspace` (not saved).

## Rules

1. **The model is the truth.** 3D entities are rebuilt from `Project`. Nothing is read back from the scene.
2. **All edits go through `ProjectSession`.** One user action is one undo step. Use `beginInteraction` / `endInteraction` for drags, `coalesce` for sliders.
3. **A 3D drag keeps its position in the renderer** and writes to the session once, on drop. Writing every frame would redraw every panel.
4. **Placed items are copies.** `PlacedItem` holds its own `Asset` value.
5. **Images and models are blobs** in a `FileVault`. Project and library have separate vaults, so copy `asset.files` when moving between them.
6. **Units are metres** as `Double`. Convert only for display, with `Length`.
7. **Angles:** radians about world +Y, 0 faces plan +y. Use `Geo`. Plan (x, y) is world (x, 0, z = y).
8. **Wall side A** has normal (d.y, -d.x), with d from start to end.
9. **Determinism:** use `SplitMix64`, never the system generator, where results must repeat. Sort dictionary keys before iterating.
10. **Draw on demand.** An idle window renders nothing.

## Files

`Name.nook` is a package that Finder shows as one file: `project.json` plus `files/` (names are content hashes).
Projects live in `~/Library/Application Support/Nook/Projects`, the library beside them in `Library`. `NOOK_HOME` overrides the location for tests.

## Build and test

| Task | Command |
|---|---|
| Build the app | `scripts/build-app.sh` then open `build/Nook.app` |
| All tests | `swift test` |
| One module while others are mid-edit | `NOOK_ONLY=LayoutKit swift test --scratch-path .build-layout` |

`NOOK_ONLY` trims the package to the named targets and their dependencies.

## Performance budget (M1 Pro measured, base M1 estimated)

8 ms per frame while orbiting, nothing drawn at idle, at most 600 visible mesh parts, 500 to 5,000 triangles per generated item.
Avoid RealityKit's `generateBox(cornerRadius:)`: it makes 13,068 triangles.
