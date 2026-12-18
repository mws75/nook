# E. Inspiration

Owns `Sources/InspirationKit`, `Sources/InspireUI`, `Tests/InspirationKitTests`. Spec section E and B7. Read research 05. Prototypes: `spikes/ai/palette`, `spikes/ai/walls`, `spikes/ai/fm`.

- [ ] **E1 Image loading.** PNG, JPEG, HEIC, WebP and PDF, with orientation and size limits. Bad data returns nil, never crashes.
- [ ] **E2 Palette.** OKLab k-means plus the accent pass, roles as in research 05, section 3. Deterministic. Says when a board is neutral.
- [ ] **E3 Apply palette.** Walls, floors and furniture by role, about 60/30/10, keeping wood and metal believable and contrast sensible. Whole home or one room. Locked items unchanged.
- [ ] **E4 Style.** Vision tags plus the on-device language model when available, rule table otherwise. Always returns something for a usable board.
- [ ] **E5 Plan extraction.** Port the wall spike: skew, uneven light, solid and outlined walls, doors, windows, text, scale. Tests on drawn plans including `spikes/ai/images`. Fails safely on a hopeless image.
- [ ] **E6 Cutout.** Foreground object on a transparent background.
- [ ] **E7 Moodboard.** Masonry board. Drop from Finder and browsers (files, image data, file promises, URLs), paste, and file import. Page links with no image become link cards and ask for the saved image. Note, source link, remove, enlarge. Explains simply how to use Pinterest images.
- [ ] **E8 Palette panel.** Swatches by role, drag between roles, edit colour, add and remove, save to and load from the library, apply to a room or the home. Style guess with its reason, editable.
- [ ] **E9 Room photos.** Attach photos to rooms and view them large.
