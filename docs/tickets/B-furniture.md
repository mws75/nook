# B. Furniture, walls and catalog

Owns `Sources/GeometryKit`, `Sources/CatalogKit`, `Tests/GeometryKitTests`, `Tests/CatalogKitTests`. Spec section D. Read research 03, 04 and `furniture-reference.json`.

- [x] **B10 Better dolls.** `Dolls.swift`: big painted faces, seven hairstyles, four outfits, ten dolls. Dolls may use nine parts and 24,000 triangles; everything else keeps the old limits.
- [x] **B9 More decor.** 31 new types and 18 styles: computers, consoles, audio, dolls, toys, games, vases, candles, frames, sculpture, baskets, coffee maker, toaster. `Gadgets.swift` and `Keepsakes.swift`. Toys keep their own colors when a palette is applied.
- [ ] **B1 Mesh toolkit.** Low-poly rounded and soft boxes, cylinders, cones, tapered legs, discs, lathe profiles, extrusions. Correct outward normals, winding and metre UVs. Merge by channel.
- [ ] **B2 Walls.** `PlanMesher.walls`: mitred corners at any angle, clean T-junctions, openings cut, separate faces for side A, side B and edges. Door leaf and frame, window frame and glass. `solids` for picking. Walls-down height.
- [ ] **B3 Floors.** Triangulate any simple polygon, including L and U shapes, facing up.
- [ ] **B4 Furniture.** A builder for every type in the reference data, recognisable and attractive at Sims camera distance. 500 to 5,000 triangles. Parts respond to size sensibly: legs stay leg-sized when a sofa is widened, seat count follows width. Style options where they matter (arms, legs, doors, handles).
- [ ] **B5 Shapes.** Collision boxes with several boxes where useful, so chairs tuck under tables. Support surfaces for tabletops, shelves, nightstands, dressers, desks, counters.
- [ ] **B6 Catalog.** Assets with stable ids, sizes and limits from the data, support, mount height, back-to-wall, clearance, rooms, tags and appealing default finishes. At most four channels, most important named consistently.
- [ ] **B7 Search.** By name, synonym (couch finds sofa), room, category and colour name. Ranked.
- [ ] **B8 Tests.** For every asset at min, typical and max size: non-empty, inside its size, finite values, unit normals, outward winding, triangle budget, at most four channels matching `finishes`, boxes inside bounds. Walls: opening areas, mitres, watertight corners.

Resource note: SwiftPM's `Bundle.module` does not look in `Contents/Resources` of a hand-made app. Look there first, then fall back.
