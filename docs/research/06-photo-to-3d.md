# Photos to 3D furniture

How "Make from photos" works and why it was built this way (December 2026).

## What it does
The user drops one to six photos of one item. Nook starts the Claude Code installed on the Mac, sends the photos, and gets back a recipe: a list of simple parts (boxes, soft cushions, cylinders, lathe shapes, tubes, extrusions, lofts, panels, foliage) with sizes in centimetres and materials. Nook builds the recipe, renders it beside the photos from the same angle, and sends that sheet back so Claude can correct it. Quick does one check, Careful up to three. Each version is kept so the user can pick the best, not just the last.

## Choices
- No existing 3D skill fits: the good photo-to-model ones need Blender. The method is borrowed from blender-kiln (MIT, github.com/elithril/blender-kiln): inventory before geometry, settle scale, match the photo's camera, compare side by side, fix the biggest error first, few rounds, keep unseen sides plain.
- Claude Code runs headless with no tools, no MCP servers and an empty working folder; photos go in as image blocks. It uses the user's own sign-in. Sharing the app with other people would need an API key instead.
- Image-to-3D engines (Pixal3D locally, Meshy or Tripo hosted) were left out: big downloads or a second company seeing home photos. Models made elsewhere still come in through "From a 3D model".

## Measured
Club chair 144 s, two-photo lamp 197 s, teddy bear 158 s, leaded lamp in the app about 4 min (Careful). Results are recognizable and right-sized, not replicas. Carved, tufted and openwork detail is weakest.

## Code
DesignCore/Recipe.swift, GeometryKit/RecipeBuilder.swift, MakerKit (Claude, Reply, Instructions, Pictures, Maker), LibraryUI/Sheets/MakerSheet.swift. A real run for testing: `NOOK_MAKE=name=a.jpg,b.jpg NOOK_MAKE_OUT=dir swift test --filter MakerTests/real`.

## Detailed (Blender)
Added the same day: with Blender installed, a third choice has Claude write a Blender script that Nook runs boxed in. See docs/tickets/H-blender-maker.md.
