# 05 Import and generation

Researched and spiked 16 December 2026 on the target Mac (M1 Pro, 32 GB, macOS 26.1, Xcode 26.3, Swift 6.2.4).

Labels: **[ran]** = measured in a spike on this Mac. **[doc]** = read on a primary source. **[unverified]** = secondhand, inferred or not tested.

## Recommendations

| Area | Build first (free, on-device) | Optional, with the user's own key |
|---|---|---|
| Floor plan import | Trace-over-image editor with scale calibration, plus automatic CV that pre-fills a draft | Claude vision to name rooms and repair the draft |
| Pinterest | Drag, paste or import images the user saved | None. Do not depend on the API or RSS |
| Palette | OKLab k-means plus a separate accent pass | None needed |
| Style tags | Vision object tags, then the on-device text model; user can override | Claude vision on the images |
| Layout | Seeded simulated annealing, 32 parallel chains, 4 diverse variants | LLM chooses items and relations, never coordinates |
| Photo to furniture | Parametric model with type, size and colours from the photo | Hosted image-to-3D |
| Photoreal render | RealityKit screenshot | Image-editing model. Claude cannot generate images |

The whole core works with no network and no key. Each cloud feature should be off by default and show what will be uploaded.

## 1. Floor plan to walls, doors, windows, rooms

**Recommendation:** make assisted tracing the dependable path. Treat automatic extraction as a draft laid over the image that the user must confirm.

### Spike result [ran]

One synthetic 9 x 7 m plan: 7 walls, 4 doors, 4 windows, 4 rooms, plus distractors (furniture outlines, tile lines, a solid block, a dimension line). Tolerance was 5 cm on wall position and 8 cm on openings.

| Variant | Walls | Openings (position and type) | Rooms | Scale error |
|---|---|---|---|---|
| Clean, solid walls | 7/7 | 8/8 | 4/4 | 0.1% |
| Moderate photo: 1.5 degree skew, blur, shading, noise, JPEG | 7/7 | 8/8 | 4/4 | 0.3% |
| Severe photo: washed-out lines, heavy noise | 0/7 | 0/8 | 0/4 | none |
| Hollow (double-line) walls, hollow mode | 7/7 | 4/8 (windows lost) | 4/4 | 0.8% |
| Hollow walls, solid mode | 0/7 | 0/8 | 0/4 | none |

Extraction took about 0.3-0.4 s and OCR 0.1-0.35 s for a 1650 x 1350 image.

This is one plan, and the parameters were tuned on it. It proves feasibility, not accuracy on real listings. Curved and diagonal walls, perspective distortion, and grey or hatched walls were not tested. Collect 10-20 real plans before promising anything in the UI.

### Algorithm

1. **Load.** For PDF, rasterise at 200-300 dpi with PDFKit. If the page has vector paths, reading line segments directly with `CGPDFScanner` should beat pixels [unverified]. For phone photos, rectify perspective first with `VNDetectDocumentSegmentationRequest` and `CIPerspectiveCorrection` [not spiked].
2. **Deskew.** Maximise the squared row and column projection differences over -4 to 4 degrees: 0.5 degree steps, then 0.1. Rotate with a **clamped border**; a white fill created false walls.
3. **Flatten light.** Take the 95th-percentile brightness per 48 px block, dilate 3 x 3, interpolate, divide. If noisy, apply two 3 x 3 box blurs first.
4. **Binarise.** Otsu threshold. Keep a second, softer mask (threshold moved 45% towards paper white) for faint lines.
5. **Find wall ink.** Thin-line width `t` is the modal horizontal run of 12 px or less. Open with a `k x k` square, `k = max(7, 2t + 2)`. This removes text, arcs and furniture outlines.
6. **Hollow walls.** Fill enclosed white regions that are long and thin: mean thickness `2A/P` under 3% of the image's short side, and half-perimeter over 6 times thickness. Offer a "solid / outlined walls" switch and a live preview.
7. **Make segments.** Keep horizontal and vertical runs of at least 50 px, label components, fit centreline and thickness. Drop thickness outside 0.3-4 times the median `T`.
8. **Find openings.** Merge collinear segments whose gap is under 18T. A gap over 2T is an opening:
   - Window: ink crosses at least 80% of the gap in the soft mask.
   - Door: a quarter-arc template (2 hinges x 2 sides) matches over 75%. The winning template also gives hinge and swing.
   - Otherwise: plain opening.
9. **Build a graph.** Snap ends within 2T to the perpendicular centreline. Drop segments with no junction; this removed the solid block.
10. **Find rooms.** Rasterise walls with openings closed, flood fill, discard regions touching the border.
11. **Read text.** `VNRecognizeTextRequest`, `.accurate`, language correction off. OCR returned Cyrillic look-alikes for `x`, dropped decimal points and misread digits on the degraded plans, so normalise characters and never trust a single number. Support `3.85 x 2.85 m`, `385`, `12'6"` and `12 ft 6 in`.
12. **Set scale.** Match each `A x B` label to its room's inner width and height (choose the better orientation). Take the median px per metre and drop outliers. Auto-accept only with at least 3 values agreeing within 2%; otherwise ask.

`VNDetectContoursRequest` was not used. It returns outlines, which still need pairing into walls, so run-based extraction is more direct for this job.

### Tracing fallback (build this first)

1. Place the image under the grid with an opacity slider, rotate and crop.
2. **Calibrate:** drag a line along a known dimension and type its length. Show the resulting overall size ("Your apartment is 9.0 x 7.0 m") as a sanity check. Offer a second, perpendicular line to expose distortion. If nothing is labelled, offer a typical door width of 0.8 m as a rough guess and mark it approximate.
3. Draw walls as a click chain. Snap priority: existing node, wall axis, detected image edge, 45/90 degrees, grid. Typing a number sets the exact length. Closing the loop makes a room.
4. Drop doors and windows on walls; they slide and take a typed width.
5. Show the automatic draft as ghost segments: click to accept, or "Accept all". Colour low-confidence items differently.

Editing a wall length later must not silently rescale the plan.

### ML and vision LLMs

- **CubiCasa5K:** dataset and repository are CC BY-NC 4.0 [doc]. Do not ship it in an app that might be sold. WAFFLE reports low performance from existing models on varied real plans, particularly doors and windows.
- **FloorplanVLM (2026):** a fine-tuned 3B model reports 92.5% external-wall IoU. It trained on 32 H200 GPUs, and the paper does not say weights are released [doc].
- **Claude vision:** useful for room names, missed windows and reading messy dimensions. Anthropic's docs say coordinates are approximate and must be verified [doc]. Send image **and** CV draft, ask for corrections by segment ID, and apply them as suggestions. Not tested, because no paid calls were allowed.

Claude request details [doc]:

- Endpoint `POST /v1/messages`, header `anthropic-version: 2026-10-21`, default model `claude-opus-5-5`.
- JSON comes from `output_config.format` with `type: "json_schema"`. Numeric `minimum`/`maximum` are unsupported, so validate in Swift. Compare enums case-insensitively.
- Check `stop_reason` for `refusal` and `max_tokens` before parsing.
- Resize first to at most 2576 px on the long edge and 4784 visual tokens (`ceil(w/28) * ceil(h/28)`). Ask for absolute pixels, not normalised values.
- There is no official Swift SDK in the language list consulted, so use `URLSession`. Keep the key in the Keychain.
- Estimated cost: about $0.02 of image input at $4/M tokens, plus output at $20/M. Roughly $0.05-0.15 per plan [estimate].

## 2. Pinterest

**Recommendation:** do not integrate Pinterest in v1. Make it effortless to bring in images the user already has.

Build:

- Drop zone accepting file URLs, image data and file promises (`NSFilePromiseReceiver`), so dragging from Safari or Chrome works. Test each browser; not spiked.
- Paste image, multi-select file import, and a watched "Inspiration" folder the user chooses.
- A source URL and note on each image, with "Open in browser".
- If a drop contains only a Pinterest page URL, save it as a link card and ask for the image. Do not fetch the page.

Why not the API [doc]:

- Apps registered on or after **14 September 2026** may get HTTP 403 `PINNER_DATA_ACCESS_DENIED` for boards and Pins without Pinterest's authorisation for non-business users. A new personal app falls in that group.
- Access needs an approved developer app and OAuth. Trial allows 1,000 requests a day per app. Standard needs a video demo, even for a single user.
- The Developer Guidelines forbid storing information accessed through the API, forbid filters on Pins, and ban using Pinterest materials to develop AI. Saved projects and extracted palettes fit badly with those rules.

Why not RSS:

- Board feeds still respond: one fetch of Pinterest's own public `official-news.rss` returned HTTP 200, 25 items and 236 px thumbnails [ran].
- However, `robots.txt` has `User-agent: * / Disallow: /`, the guidelines prohibit automated extraction without permission, and no official page supporting board feeds was found. A successful response is not permission. Leave it out, and do not scrape.

Images users save may be copyrighted. Keep them local and out of any shared or exported asset pack.

## 3. Moodboard to palette and style

### Palette [ran]

Known colours were recovered within 0.004 OKLab distance and 1 percentage point of area. Same seed gave the same result, and a second seed gave the same set. Speed: 3 ms synthetic, 7-37 ms per 1280 px photo, 17 ms for eight photos.

1. Downsample to 160 px, sRGB to OKLab. Give **each image equal weight**.
2. Histogram into 0.02-wide OKLab bins. Sort the keys: Swift dictionary order is randomised and would break determinism.
3. Weighted k-means++, `k = 12`, at most 30 iterations, seeded SplitMix64.
4. Merge centres closer than 0.06. Drop those under 1.5% area, unless chroma is over 0.10 and area over 0.5%.
5. **Accent pass, separately.** Use only pixels with chroma over 0.08 and lightness 0.30-0.92. Bin by hue (24 bins), weight by chroma, multiply by the fraction of images containing that hue.

Step 5 is necessary. Plain k-means over eight photos averaged the accents away and returned near-black `#37261C`; the separate pass returned `#B37E47` and kept a blue, `#4C89C8`.

### Role assignment

`L` is lightness, `C` chroma, `A` area fraction. Assign greedily in this order:

| Role | Maximise |
|---|---|
| Walls | `1.2 L - 4 C + 0.6 sqrt(A)` |
| Accent | top result of the accent pass |
| Large furniture | `sqrt(A) - C - 0.6 abs(L - 0.6)` |
| Floor / wood | `0.5 if hue is 30-100 degrees` `- abs(L - 0.55) + 0.3 sqrt(A)` |
| Second accent | next accent at least 40 degrees of hue away, else `4 C + 0.2 sqrt(A)` |

If no accent passes the chroma floor, say "This board is neutral" and offer suggested accents; do not label a dark brown as one. Use about 60/30/10 for walls and floor / large furniture / accents. Every swatch must be draggable between roles. Weights are tuned by eye on eight photos.

### Style tags

- **Vision classification [ran]:** 1,303 labels, 8-22 ms per image once warm. It found `sofa`, `armchair`, `table`, `cabinet`, `curtain`, `living_room`, `wood_processed` and `decorative_plant`. It has **no** labels for Scandinavian, industrial, rustic, vintage, modern, minimal or bohemian, and none for rug, mirror, nightstand or dresser.
- **Feature prints [ran]:** useful for "more like this" and de-duplication (distances 0.49-0.89 across eight rooms). They could match style only against a labelled reference set we have the right to ship.
- **Foundation Models [ran]:** available on this Mac. Given tags and hex colours as text, it returned a typed `@Generable` style in 3.0 s. It listed "wood" and "white walls" as furniture, so constrain output to enums.
- **Foundation Models with images:** not on macOS 26. Apple lists `Attachment` as **macOS 27.0 and later** [doc], and the installed SDK has no such type [ran]. Put it behind a `StyleTagger` protocol and add it after an OS and Xcode upgrade.
- **Claude vision:** best current option for style on macOS 26, with an enum schema [quality unverified].

Always show the style as an editable choice. Fallback when Apple Intelligence is off: score styles from palette and tags with a small rule table.

## 4. Automatic layout

**Recommendation:** seeded simulated annealing in plain Swift. It is fast enough to run live while a slider moves.

### Spike result [ran]

Living room 4.85 x 4.35 m, 7 items, 3 doors, 1 window, 10 cores:

| Chains x steps | Time for 4 variants |
|---|---|
| 16 x 10,000 | 43 ms |
| 32 x 10,000 | 80 ms |
| 32 x 20,000 | 162 ms |

- The same seed reproduced identical positions.
- The best variant was free of wall, overlap, door and window conflicts, with everything reachable, for 50 of 50 base seeds. All used **the same room**; test odd shapes and small rooms.
- The first cost function passed those checks yet looked wrong: TVs mid-room, armchairs touching, lamps stranded. The sharper wall weights, gap, sightline and symmetry terms below fixed those in the rendered variants. Review pictures as well as costs.

### State and moves

Work in the room's main-axis frame, in metres. Each item has `(x, y, quarter turn)`. Quarter turns keep every footprint axis-aligned and look tidy; offer small free rotations as a later polish. Locked items never move.

| Probability | Move |
|---|---|
| 50% | Gaussian shift, sigma 0.8 m falling to 0.03 m |
| 10% | New quarter turn |
| 20% | Snap back edge to a random wall |
| 5% | Swap two items |
| 15% | Relational placement: coffee table, TV or armchair relative to the sofa |

Temperature falls geometrically from 3.0 to 0.02. Accept if cheaper, otherwise with probability `exp(-delta/T)`. Keep the best state seen.

### Cost terms

`band(d, m, M)` is 0 inside the range, `1 - (d/m)^2` below and `1 - (M/d)^2` above. It is one minus the paper's `t` function.

| Term | Definition | Weight |
|---|---|---|
| Outside room | footprint area outside, m2 | 40 |
| Overlap | pairwise footprint overlap, m2 | 40 |
| Doors | overlap with swing and landing, m2 | 25 |
| Windows | items over 0.9 m tall in a 0.4 m strip at the window | 10 |
| Clearance | blocked fraction of front zone: sofa 0.76 m, shelf and TV 0.6, armchair 0.5 | 4 |
| Back to wall | `min(1, gap/0.5)`; times 4 for TV and shelving; lamps allow 0.15 m | 3 |
| Pairs | sofa to coffee table gap `band(0.40, 0.46)`, facing, centring; lamp within 0.3 m of a seat | 4 |
| Focal point | sofa and TV face each other, centred, `band(2.0, 3.5)`; armchairs partly | 4 |
| Conversation | seats `band(1.2, 2.4)` centre to centre, facing | 2.5 |
| Balance | 2 x distance of area-weighted centroid from room centre, normalised | 1.5 |
| Circulation | unreachable items + 2 x unreachable doors | 6 |
| Gap | `1 - gap/0.3` for neighbours closer than 0.3 m, except lamps | 2 |
| Sightline | seat or tall item between sofa and TV | 4 |
| Symmetry | armchairs mirrored or side by side | 1.5 |

Remaining terms to add:

- Bedroom: headboard to wall 4; nightstands each side within 0-0.3 m 4; 0.9 m beside the bed 4; bed not in line with the door 1.
- Dining: 0.9 m all round, centred under a pendant. Desk: near a window, side-on.
- Use the project's own rules in `03-ikea-and-layout-rules.md` for distances where they differ.
- Expose weights as friendly sliders ("More open", "More cosy", "Face the window").

**Circulation, fast:** 10 cm grid, one `UInt64` per row (use two words beyond 6.4 m). Inflate items by a body radius, then flood from the main door with shifts and ORs. The spike used 0.2 m, so it guarantees only about a 0.4 m squeeze. Add a softer second pass at 0.38 m for a comfortable 0.75 m route.

**Other room shapes:** rasterise "outside" into the same grid. Treat open-plan zones as separate rooms with a soft boundary.

### Variants and determinism

1. Run 32 chains with seed `base + i * 0x9E37` through `concurrentPerform` or a task group. Share no random state.
2. Sort by `(cost, chain index)`.
3. Take the best. Repeatedly add the layout minimising `cost - 3 * distance to nearest chosen`, requiring distance of at least 0.25 and cost within 4 of the best. Distance is area-weighted movement plus 0.5 per changed rotation.
4. Reject any hard-constraint violation. If too few remain, remove the least important item and tell the user.
5. Save seed, weights version and item list, so "Regenerate" is reproducible. Bit-identical results are only expected from the same build and architecture.

### Super design mode

Images to palette and style, then a program per room type and area (must-have, then nice-to-have items), then catalogue choice by style, size and colour role, then the layout solver, then rugs, curtains, lamps and art by rule. Keep total furniture footprint around 35-45% of floor area [rule of thumb, unverified].

An LLM may replace the program and catalogue-choice steps: return item IDs and relations such as `faces(sofa, tv)`. Holodeck's authors report that direct LLM coordinates often cause collisions and out-of-bounds items, and used relations plus a solver instead.

### Background

- **Merrell et al. 2011:** same family of terms with Metropolis-Hastings and parallel tempering. Weights: clearance 2, circulation 1, pair distance and angle 2, conversation 2 and 2, balance 1.5, alignment 2.5 and 2.5, symmetry 1, emphasis 4. It ran 10,000 steps per chain on a GPU. Our weights differ because our terms are normalised differently.
- **Make It Home (Yu et al. 2011):** simulated annealing up to 25,000 iterations, with learned pair relations.

## 5. Photo to furniture asset

**Recommendation:** parametric matching. It is instant, editable, light to render and suits the Sims feel.

1. Isolate the object with `VNGenerateForegroundInstanceMaskRequest` [not spiked]; let the user tap the right one.
2. Suggest a type from Vision labels. The user confirms from a picker; this also covers missing labels such as rug.
3. Choose a template (sofa: arm style, leg style, seat count, chaise). The user enters width, depth and height, with typical sizes pre-filled. **Do not infer metric size from one photo.**
4. Run the palette on masked pixels only: largest colour to body, second to legs or frame.
5. For rugs, art and textiles, correct perspective and use the photo as the texture.
6. Save with dimensions, colours, photo and source link.

| Option | Verdict |
|---|---|
| **Object Capture** | Free, on-device, and `PhotogrammetrySession.isSupported` is true here [ran]. Needs many photos with about 70% overlap. Avoid thin, reflective, transparent or plain smooth objects [doc]. Good "scan something I own" extra; no reconstruction was run |
| **TRELLIS.2** | MIT weights [doc]. A community Mac port reports about 5 min on an M4 Pro, 24 GB recommended, about 15 GB download, and also needs gated third-party models [unverified on M1 Pro]. Python stack and 400K-vertex meshes: do not bundle |
| **TripoSR** | MIT [doc], older and lower quality |
| **Hunyuan3D 2.1** | Licence excludes the EU, UK and South Korea [doc]. Avoid |
| **Stable Fast 3D / SPAR3D** | Gated, Stability community licence [doc] |
| **SAM 3D Objects** | Gated, custom SAM licence [doc] |
| **Hosted TRELLIS.2 on fal** | $0.25-0.35 per model, GLB output, marked for commercial use [doc]. Best optional cloud route |

Also support importing USDZ, plus GLB or OBJ after conversion. Imported meshes need a size prompt, floor alignment, decimation to about 20-50K triangles and a simple collision box. RealityKit does not load GLB natively, so budget for a converter [unverified for the latest SDK].

## 6. Photoreal render

**Recommendation:** later and optional. First make the RealityKit view good: image-based lighting, soft shadows, sensible materials.

- **Claude cannot generate or edit images** [doc]. It can only write the prompt or critique a screenshot.
- **Gemini image models** [doc]: about $0.034 for a 1K image (Nano Banana 3), $0.134 for Gemini 3 Pro Image. Image output is not in the free API tier.
- **OpenAI** [doc]: `gpt-image-2.6-*` at $30/M image output tokens. Some accounts need organisation verification.
- **Local:** Apple's `ml-stable-diffusion` is MIT and supports ControlNet for SD, not SDXL. Its published SDXL figure is about 46 s at 1024 px on an M1 Max. Expect multi-gigabyte downloads and weaker results. Not recommended for v1.

Flow: hide the UI, send the screenshot plus an object list with materials, and ask to keep camera, walls and furniture positions. These models can still move or invent furniture, so label the result "AI impression" and show a before/after slider. Not tested.

## Network and keys

| Feature | Network | Key |
|---|---|---|
| Tracing, CV import, OCR, palette, Vision tags, layout, parametric assets, Object Capture | No | No |
| Foundation Models text | No, after Apple Intelligence downloads its model | No |
| Claude plan repair, style or design brief | Yes | Anthropic; API credits required, no free tier |
| Image-to-3D | Yes | fal or similar |
| Photoreal image | Yes | Google or OpenAI |

Cloud rules: one `AIProvider` protocol, keys in the Keychain, consent sheet with thumbnail and estimated cost, cancel button, cached results. Never send a whole project file. Floor plans may show a home address, so offer a crop step.

## Build order

1. Tracing and calibration.
2. Palette, roles and image drop.
3. Layout solver with saved pictures for visual regression.
4. Parametric assets from photos.
5. Automatic plan draft, tested on real plans.
6. Style tagger, then super design mode.
7. Cloud extras.

## Spikes

Temporary source, in a scratch folder: `walls/main.swift`, `palette/main.swift`, `layout/main.swift`, `fm/main.swift`. They may be cleared on reboot; copy anything wanted. They are dense prototypes, so port the algorithms rather than the code. Test photos came from Wikimedia Commons. No paid calls were made and no user data was sent.

**Not verified:** real floor plans, browser drag and drop, PDF vector parsing, foreground masking, a real Object Capture run, any local 3D or diffusion model, and all cloud output quality. Prices change; recheck before showing them in the app.

## Sources

- Pinterest: [access tiers](https://developers.pinterest.com/docs/key-concepts/access-tiers/), [rate limits](https://developers.pinterest.com/docs/reference/ratelimits/), [developer guidelines](https://policy.pinterest.com/en/developer-guidelines), [robots.txt](https://www.pinterest.com/robots.txt)
- Apple: [image prompting](https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting), [Attachment availability](https://developer.apple.com/documentation/foundationmodels/attachment), [PhotogrammetrySession](https://developer.apple.com/documentation/realitykit/photogrammetrysession), [capture guidance](https://developer.apple.com/documentation/realitykit/capturing-photographs-for-realitykit-object-capture), [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion)
- Claude: [vision](https://platform.claude.com/docs/en/build-with-claude/vision), [coordinates](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates), [structured outputs](https://platform.claude.com/docs/en/build-with-claude/structured-outputs), [pricing](https://platform.claude.com/docs/en/about-claude/pricing)
- Layout: [Merrell et al. 2011](https://paulmerrell.org/furnitureLayout2.pdf), [Make It Home](https://web.cs.ucla.edu/~dt/papers/siggraph11/siggraph11.pdf), [Holodeck](https://arxiv.org/pdf/2312.09067)
- Floor plans: [CubiCasa5K licence](https://github.com/CubiCasa/CubiCasa5k/blob/master/LICENSE), [FloorplanVLM](https://arxiv.org/html/2602.06507), [WAFFLE](https://arxiv.org/pdf/2412.00955)
- 3D: [TRELLIS.2](https://huggingface.co/microsoft/TRELLIS.2-4B), [Mac port](https://github.com/shivampkumar/trellis-mac), [fal pricing](https://fal.ai/models/fal-ai/trellis-2), [Hunyuan3D 2.1](https://huggingface.co/tencent/Hunyuan3D-2.1), [TripoSR](https://huggingface.co/stabilityai/TripoSR), [Stable Fast 3D](https://huggingface.co/stabilityai/stable-fast-3d), [SAM 3D Objects](https://huggingface.co/facebook/sam-3d-objects)
- Image models: [Gemini pricing](https://aistudio.google.com/docs/pricing), [OpenAI pricing](https://developers.openai.com/api/docs/pricing), [OpenAI image guide](https://developers.openai.com/api/docs/guides/image-generation)
