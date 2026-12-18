# IKEA planning tools and interior layout rules

Researched 2026-12-16. Companion data: [`furniture-reference.json`](furniture-reference.json).

**Evidence labels.** [P] page read (through a text extractor, so layout details can be missed). [S] seen only in a search-result summary, page not opened. [E] our own estimate or proposal. No IKEA tool was operated hands-on for this report.

## 1. IKEA tools: facts

### Kreativ (room designer, web and app)

- Three ways in: a photo of your room, a 3D room, or 50+ ready-made showrooms. The 3D room comes from a LiDAR scan in the app, or from typing dimensions into the web room builder. [P: [IKEA CH help](https://www.ikea.com/ch/en/customer-service/knowledge/articles/1a780f75-e136-4945-9863-50687a959cd4.html)]
- A full LiDAR scan produces an *empty* 3D room; a photo captures one angle. IKEA says existing furniture can be digitally erased. Scans are processed remotely and IKEA emails you when the room is ready. [P: same page, [IKEA IE help](https://www.ikea.com/ie/en/customer-service/knowledge/articles/b2399d09-872g-4c18-852d-d24371e735b2.html)]
- Item actions: rotate, swap, duplicate, delete, favourite, see matching products, add to cart. Designs save to an IKEA Family profile. [P: CH help]
- Uploads are JPEG, PNG, WebP or HEIC up to 30 MB, of a room only: **floor plans and drawings are not accepted**. [P: CH help]
- Stated limits: some products are missing; **no textiles (curtains, pillows, blankets) and no ceiling-mounted items**; no full kitchens; product dimensions viewable only on the website. [P: CH help]
- IKEA documents a "not enough resources" error. Its fixes are closing programs and tabs, enabling hardware acceleration, or trying another computer. [P: CH help]
- At the 2022 launch, a test scan took about 2 minutes plus about 5 to prepare and upload. Items per design were capped, and wall paint was still planned. [P: [TechCrunch](https://techcrunch.com/2022/06/22/ikea-rolls-out-an-ai-powered-interactive-design-experience-for-shoppers/)] Current status of the cap and paint was not confirmed.
- Conflict: TechCrunch reported the full 12,000+ item catalogue in 2022; current IKEA help says not every product is available. Prefer IKEA help.

### Kitchen, PAX, BESTÅ and other planners

- IKEA separates *room planners* (bedroom, kitchen, living room, bathroom and more) from *product planners* (PAX, BILLY, BESTÅ, KALLAX, modular sofas, desks). Room planners cover windows, outlets and pipes. The kitchen planner does not support mobile. [P: [IKEA planners](https://ikea.com/us/en/planners/)]
- PAX sequence: frame size and colour, hinged or sliding doors, interior organisers, knobs, lighting, then shopping list or bag. [S: [IKEA PAX guide](https://www.ikea.com/at/en/rooms/bedroom/how-to/how-to-design-your-perfect-pax-wardrobe-pub5ace6460/)]
- Designs save to a login and/or a design code. Each edit creates a new code, and IKEA cannot restore a plan whose code was not saved. Codes last about one year. [S: [IKEA NL](https://www.ikea.com/nl/en/customer-service/knowledge/articles/be23fdfb-2297-4b9c-g16c-fd185b44dcf9.html), [IKEA SE](https://www.ikea.com/se/en/customer-service/knowledge/articles/8fc7f425-42cc-46e4-geef-g0eg5g334f73.html)]
- No BESTÅ-specific workflow, and nothing on automatic error checks in PAX, was found.

### Catalogue and product pages

- The US sofa listing has one "Sort and Filter" control and an item count. Cards showed photo, badge (Best seller, New), name and type, price, star rating with review count, firmness, colour variants and a compare control. **Width/depth/height did not appear on the cards.** [P: [IKEA sofas](https://www.ikea.com/us/en/cat/sofas-fu003/)] The list of individual filters could not be read.
- Product pages have a Measurements section (overall W/D/H plus seat width, depth, height), a dimension drawing in the gallery, materials, package sizes and weights, reviews, and "Get the look" / same-series suggestions. [P: [example sofa](https://www.ikea.com/cz/en/p/kivik-3-seat-sofa-tresund-anthracite-s09482829)]
- Baymard (all e-commerce, not IKEA): 38% of sites do not offer filters for every attribute shown in listings; 20% do not keep applied filters visible; 14% block multiple values in a filter. [S: [list attributes](https://baymard.com/research-articles/have-filters-for-list-item-info), [filter UI](https://baymard.com/blog/ecommerce-filter-ui)]

## 2. What users say: opinions

The sample is small, and two of the positive reviews have commercial ties. No Reddit threads surfaced, and the App Store page showed no reviews about planning. Treat this as a list of hypotheses.

| Sentiment | Point | Source |
|---|---|---|
| Praise | Caught a clashing rug before buying; finished room matched the plan | [Yahoo](https://ca.style.yahoo.com/used-ikea-kreativ-redesign-living-193000317.html) [P], reviewer received a product from IKEA |
| Praise | Cart fills itself from the design; stand-in items represent things you own | [Dream Green DIY](https://www.dreamgreendiy.com/2024/05/09/tour-my-updated-home-office-with-ikea-kreativ/) [P], sponsored |
| Praise | Free, easy, shows prices, warns when items overlap or do not fit | [MacHow2](https://machow2.com/ikea-home-planner-review/) [P], older Home Planner |
| Praise | Clear erase labels and colours; snackbar confirms additions | [Pratt critique](https://ixd.prattsi.org/2024/02/design-critique-ikea-kreativ-ios-app/) [P] |
| Complaint | No hint how to move or rotate; no undo after Hide All; easy to walk inside a model; scans hard to find; no sign of what is already in the cart | Pratt critique [P] |
| Complaint | Scanning can take several attempts | Yahoo [P] |
| Complaint | Only IKEA furniture; basic toolset; few room types | MacHow2 [P]; echoed by competitor blogs, which are biased |
| Complaint | Very slow, crashed while saving | [Mumsnet, 2014](https://www.mumsnet.com/talk/property/2096865-IKEA-kitchen-planner-frustration) [S], dated |

## 3. Layout rules for the algorithm

These are design conventions, not building code. Values are converted from inches and rounded. "Min" is the tight-room fallback, "Ideal" the target band. **Hard/soft and weight (1-10) are our proposals [E].** Hard means reject the layout; soft means score it.

| id | Measure | Min cm | Ideal cm | Max cm | Type | Wt | Source |
|---|---|---|---|---|---|---|---|
| walk_main | Main path (door to door, door to seating) | 61 | 76-91 | - | hard at min | 10 | L1, L2 |
| sofa_coffee | Sofa front to coffee table | 36 | 36-46 | 51 | soft | 8 | L1, L2 |
| sofa_wall | Sofa back to wall | 0 [E] | 8-13 | - | soft | 2 | L1 |
| sofa_side | Sofa arm to side table | 0 [E] | 5-10 | 15 [E] | soft | 3 | L1 |
| side_height | Side table height vs arm height | - | within 5 | - | soft | 2 | L1 |
| coffee_len | Coffee table length / sofa length | 0.5 [E] | 0.66 | 0.8 [E] | soft | 4 | L3 |
| tv_dist | Eye to screen / screen diagonal | 1.2 | 1.5-2.5 | 2.5 | soft | 7 | L1, L4 |
| tv_height | Screen centre above floor | 100 [E] | 107-122 | 130 [E] | soft | 5 | L1 |
| tv_angle | Seat offset from screen axis, degrees | - | 0-30 [E] | 45 [E] | soft | 5 | [E] |
| dine_wall | Table edge to wall or furniture | 91 | 107-122 | - | hard at 76 [E] | 9 | D1 |
| dine_pass | Table edge to wall when people walk behind | 112 [E] | 165 | - | soft | 6 | D2 |
| dine_seat | Table edge per person | 61 | 76 | - | hard | 8 | D1, D2 |
| bed_side_twin | Beside twin/full bed, open side | 46 | 46-61 | - | hard at min | 8 | B1 |
| bed_side_queen | Beside queen bed, both sides | 46 [E] | 61-76 | - | soft | 8 | B1 |
| bed_side_king | Beside king bed, both sides | 61 [E] | 76-91 | - | soft | 8 | B1 |
| bed_foot_twin | Foot of twin/full to wall | 46 [E] | 61-76 | - | soft | 7 | B1 |
| bed_foot_queen | Foot of queen to wall | 61 [E] | 76-91 | - | soft | 7 | B1 |
| bed_foot_king | Foot of king to wall | 61 [E] | 91-107 | - | soft | 7 | B1 |
| nightstand_gap | Bed to nightstand | 0 [E] | 5-15 | 15 | soft | 4 | B1 |
| nightstand_h | Nightstand top vs mattress top | - | within 5 | - | soft | 3 | B1 |
| dresser_front | Clear in front of drawers | 61 | 76-91 | - | hard at min | 8 | B2 |
| closet_hinged | In front of hinged wardrobe doors | door width | 91 | - | hard at min | 9 | B1 |
| closet_sliding | In front of sliding wardrobe doors | 61 | 76 | - | hard at min | 8 | B1 |
| door_swing | Furniture inside door swing sector | none | radius + 5 [E] | - | hard | 10 | [E] |
| door_width | Assumed interior door width | 76 | 81 | 91 | default | - | O4 |
| window_block | Item height in front of window | - | below sill | - | soft | 4 | [E] |
| rug_living | Rug covers front legs of all seating, depth behind them | 8 | 15+ [E] | - | soft | 6 | R2 |
| rug_wall | Bare floor between rug and wall | 20 | 30-46 | - | soft | 4 | R1, L1 |
| rug_dining | Rug beyond table, every side | 61 | 61-76 [E] | - | soft | 8 | R1 |
| rug_bed | Rug beyond bed sides | 30 (twin/full) | 46 (queen/king) | - | soft | 5 | R1 |
| art_center | Art centre above floor | 140 [E] | 145 | 152 | soft | 6 | A1 |
| art_gap | Sofa top to bottom of art | 10 | 15-20 | 30 | soft | 6 | A2 |
| art_width | Art or group width / furniture width | 0.5 [E] | 0.66 | 0.75 | soft | 5 | A2 |
| pendant_table | Table top to pendant bottom | 76 | 76-91 | 107 | soft | 6 | L1, G1 |
| pendant_floor | Floor to fixture bottom in walked area | 213 | 213+ | - | hard | 8 | L1, G2 |
| desk_back | Behind desk edge, for chair | 76 [E] | 91-122 | - | hard at min | 8 | O1 |
| desk_window | Screen normal to window normal, degrees | 70 | 90 | 110 | soft | 6 | O2, O3 |
| monitor_dist | Eye to monitor | 50 | 50-100 | 100 | soft | 3 | O3 |
| kitchen_aisle | Work aisle, one cook / several | 107 / 122 | 107-122 | - | hard at 91 [E] | 9 | K1 |
| bath_front | In front of toilet, sink, tub | 53 | 76 | - | hard at min | 9 | W1 |
| toilet_side | Toilet centreline to wall or fixture | 38 | 46 | - | hard at min | 9 | W1 |

Conflicting or weak sources:

- **Coffee table gap:** most say 36-46 cm, but [CBC](https://amp.cbc.ca/life/thegoods/design-by-numbers-simple-standards-to-instantly-improve-your-living-room-layout-1.4484853) prefers 51 cm. [S]
- **TV distance:** 1.2x the diagonal equals a 40 degree view (THX); about 1.6x equals 30 degrees. The 30 degree figure is widely credited to SMPTE, but Wikipedia finds no direct SMPTE recommendation. Default proposal: 1.6x [E].
- **Art versus sofa:** the 145 cm centre and the 15-20 cm gap can conflict above a sofa. Proposal: the gap wins above furniture, the centre height wins on bare walls [E].
- **Door swing:** only low-quality sources gave numbers, so use the geometric swing sector itself.
- **Dining passage:** the 165 cm figure is total space from table edge to wall, including the walkway.
- **Bathroom minimums** are US code figures from secondary sources. The app should not claim code compliance.

### Lighting

- Use at least three light sources across three layers: ambient, task, accent. The layers are standard advice [S: [Lumens](https://the-edit.lumens.com/the-guides/the-fundamentals-of-light-layering)]; the count of three is our default [E].
- Living-room ambient: about 10-20 lumens per sq ft (roughly 110-215 lm per sq m). Task areas: about 50 lumens per sq ft (roughly 540 lm per sq m). Sources vary. [S: [Home Depot](https://www.homedepot.com/c/ah/how-to-estimate-lumens-for-your-space/9ba683603be9fa5395fab9017fcad5ae), Lumens]
- Chandelier diameter in inches is about room length plus width in feet. In metric, (length + width in m) x 8.3 gives cm. [S: [Surya](https://surya.com/Lighting-Guide/Sizing-and-Placement)]

### Colour: 60-30-10

- 60% dominant: walls, large furniture, flooring. 30% secondary: curtains, side chairs, bedding, accent wall. 10% accent: cushions, throws, art. Neutrals count. Sources stress it is a guideline. [S: [Behr](https://www.behr.com/colorfullybehr/tried-and-true-color-combinations/), [Angi](https://angi.com/articles/quick-design-tip-60-30-10-color-rule.htm), [Bob Vila](https://bobvila.com/articles/60-30-10-rule)]
- Algorithm proposal [E]: give each material slot a role, weight by visible surface area, and score the distance from 60/30/10 with a tolerance of about 10 points. Let users lock any slot.

### Source key

- L1 [Homes & Gardens, living room](https://www.homesandgardens.com/interior-design/living-rooms/a-guide-to-living-room-clearances-measurements-and-spacing) [P]. L2 [Lowe's](https://www.lowes.com/n/how-to/arrange-furniture), [Apartment Therapy](https://www.apartmenttherapy.com/living-room-layouts-the-ideal-measurements-for-everything-in-the-room-206734) [S]. L3 [Designing Idea](https://designingidea.com/furniture-dimensions/) [P]. L4 [Wikipedia, viewing distance](https://en.wikipedia.org/wiki/Optimum_HDTV_viewing_distance) [P]
- D1 [Room & Board](https://www.roomandboard.com/ideas-advice/design-your-space/dining-kitchen/how-to-measure-your-dining-space), [West Elm](https://www.westelm.com/pages/ideas-and-advice/what-size-dining-table/) and similar guides [S; the summary did not tie each number to one page]. D2 [BHG via Yahoo](https://www.yahoo.com/lifestyle/kitchen-planning-guidelines-020640989.html) [P]
- B1 [Homes & Gardens, bedroom](https://www.homesandgardens.com/interior-design/bedrooms/an-expert-guide-to-bedroom-clearances-measurements-and-spacing) [P]. B2 [Hunker](https://www.hunker.com/13412472/how-much-walking-space-should-be-around-bedroom-furniture), [Designing Idea](https://designingidea.com/bedroom-layout/) [S]
- R1 [Houzz rug rules](https://www.houzz.com/magazine/11-area-rug-rules-and-how-to-break-them-stsetivw-vs~222609) [P]. R2 [Yahoo, designers on rugs](https://news.yahoo.com/choose-rug-living-area-based-133000835.html) [S]
- A1 [Apartment Therapy, 57 inch rule](https://www.apartmenttherapy.com/how-to-hang-artwork-properly-57-inches-above-the-floor-6174) [S]. A2 [Fine Art America](https://blog.fineartamerica.com/how-high-to-hang-art-above-a-sofa/), [Hunker](https://www.hunker.com/12003406/height-to-hang-a-picture-over-a-sofa/) [S]
- G1 [Homes & Gardens, table lights](https://www.homesandgardens.com/uk/dining-rooms/how-far-above-a-table-should-a-light-hang) [S]. G2 Surya [S]
- O1 [Office Furniture 2go](https://www.officefurniture2go.com/answers/desk-space-planning/minimum-clearance-behind-desk-chair.html) [S]. O2 [WELL standard](https://standard.wellcertified.com/node/21435) [P]: within 4.5 m of a window, screens within 20 degrees of perpendicular. O3 [OSHA monitors](https://www.osha.gov/etools/computer-workstations/components/monitors) [P]. O4 [Homestyler](https://www.homestyler.com/article/trends/standard-bedroom-door-size-width-height-and-measuring-guide-26-1) [S]
- K1 [NKBA kitchen guidelines PDF](https://kb.nkba.org/uploads/2022/05/Kitchen-Planning-Guidelines.pdf) [S, download refused]; same numbers in D2 [P]
- W1 [Bob Vila](https://www.bobvila.com/articles/15445-the-basics-of-bathroom-design.md), [Hunker on NKBA](https://www.hunker.com/13725105/what-are-the-nkba-guidelines-for-bathrooms/) [S]

## 4. Furniture dataset notes

- 101 types. `w` runs along the wall, `d` front to back, `h` up. For rugs, `h` is pile thickness.
- `typical_status` and `range_status` are `sourced`, `partial` (some axes sourced, or a midpoint of a sourced range) or `estimate`. Typical sizes: 30 sourced, 31 partial, 40 estimate. Ranges: 18 sourced, 23 partial, 60 estimate.
- Some `sources` were seen only in search summaries: benches, kitchen cabinets, microwave, lamps, TVs, rugs, toilet and tub. The data is US-centred.
- All `parts`, `mount_bottom_cm` and thicknesses are our estimates. `front_clearance_cm` is a planning default drawn from section 3 where a rule exists, otherwise estimated.
- `shape` is a suggested mesh primitive. Counts suit the typical size; recompute cushions, doors and shelves when an item is resized.

## 5. UX ideas to borrow, and gaps to fill [E]

**Borrow**

1. Three starting points: my room, a template room, an empty room.
2. A selection toolbar with rotate, swap, duplicate, delete, favourite. *Swap* keeps position and is the fastest way to compare.
3. A quiet catalogue: one filter panel, result count, swatches on the card.
4. A dimension drawing with overall and seat sizes on every item page.
5. "Matches this" suggestions from the same style or palette.
6. Step-by-step configurators for wardrobes and shelving: size, fronts, interior, handles.
7. A running item list with quantities, sizes and optional price and link, exportable for shopping.
8. Stand-ins for furniture the user already owns, marked "owned" and left off the shopping list.

**Do better**

1. Accept floor plans, which Kreativ refuses.
2. Include curtains, cushions, pendants and wall colour from the start.
3. Put W x D x H on every card, and add a "fits this gap" filter.
4. Let users resize any item within its min/max range.
5. Unlimited undo, including visibility changes; autosave with version history; local files with no codes or expiry.
6. Show rotate handles and a first-use hint. Stop the camera entering furniture, and offer a "reset view" key.
7. Show live clearances while dragging: green at ideal, amber at min, red below, with the reason in plain words ("62 cm here; 76 cm is comfortable").
8. Explain generated layouts by listing the rules met and missed, and let users lock items before regenerating.
9. Stay responsive on an M1: instance repeated meshes and work offline.
