# 04 - 3D tech stack

Date: 2026-12-16. Machine: M1 Pro, 32 GB, macOS 26.1, Xcode 26.3, Swift 6.2.4.
Labels: **[RAN]** = compiled and run here. **[SDK]** = read in the installed macOS 26.2 SDK. **[DOC]** = published source, linked. **[UNVERIFIED]** = not tested, treat as a risk.

## Recommendation

**SwiftUI app + RealityKit, built with SwiftPM, deployment target macOS 26.**

1. **Viewport: `RealityRenderer` drawing into our own `CAMetalLayer`-backed `NSView`.** Put it behind a small `ViewportHost` protocol so `RealityView` can replace it.
2. **Input: our own `NSView` event handlers and our own camera maths.** Do not use RealityKit gestures or `realityViewCameraControls`.
3. **Geometry: our own mesh builder** (`MeshDescriptor`) for walls and furniture.
4. **The document model is the source of truth.** Entities are a disposable projection of it. Nothing is saved from the RealityKit scene.

All three host options were run live in a window on this Mac. The recommended one orbited at 119 fps and drew nothing at all when idle.

### Why

- It is Apple's supported path. SceneKit is officially soft-deprecated, and Apple says general bug fixes and performance work are unlikely [DOC 1].
- Everything the app needs was shown working in a spike, except the items under "Not verified".
- The same renderer draws the window, the PNG export, the thumbnails and the headless tests.
- We decide when to draw, so an idle window costs nothing: 0% CPU, against 27% for `RealityView` sitting still. That matters on a laptop.
- It has no engine runtime, third-party dependency or licence to manage.

### Main weaknesses

- **Interiors look flat.** The spike has no ambient occlusion or bounced light. At eye level it looks like a clean game, not a photo render. Plan baked or faked contact shadows early.
- **Per-object cost is clearly higher than SceneKit's**, so object and triangle counts need a budget.
- **`RealityRenderer` is the less travelled route** than `RealityView`. Hence the swappable host.

## Comparison

| | RealityKit | SceneKit | Raw Metal | Unity / Godot / Bevy |
|---|---|---|---|---|
| Status | Active | Soft-deprecated [DOC 1] | Active | Active |
| Native SwiftUI shell | Yes [RAN] | Yes | Yes | Poor fit: the engine wants to own the window. SwiftGodotKit embeds Godot in SwiftUI, but depends on matched, patched engine builds [DOC 9] |
| Wall with holes | `MeshDescriptor` [RAN] | `SCNGeometry` [RAN, export only] | Write it | Engine mesh API |
| Picking | `scene.raycast`, works with no window [RAN] | Built in | Write it | Built in |
| PBR, shadows, image lighting | Built in [RAN] | Built in | Write it (months) | Built in, strongest lighting |
| Orthographic view | macOS 15+ [RAN] | Built in | Write it | Built in |
| Offscreen PNG | `RealityRenderer` [RAN] | `SCNRenderer` [RAN] | Write it | Possible |
| Object cost | Higher [RAN] | Lower [RAN] | Best possible | Good |
| USDZ export | **No direct API** [RAN] | Yes [RAN] | Write it | Plugins |
| Photos to 3D | Same framework [SDK] | Separate | Separate | Separate |
| Verdict | **Use** | Export helper only | Too slow to build | Reject: second language, second UI system, larger app |

The engine column is judgement plus limited reading. None of those engines was run here.

## Viewport host options

| | RealityRenderer + CAMetalLayer | RealityView | ARView |
|---|---|---|---|
| Window opened, mouse drag moved sofa, scroll zoomed and panned | [RAN] | [RAN] | [RAN] |
| Window screenshot inspected | Yes [RAN] | Yes [RAN] | Yes [RAN] |
| Orbiting, room + 300 rounded boxes, 120 Hz screen | 119 fps, 28% CPU [RAN] | 120 fps, 27% CPU [RAN] | 120 fps, 28% CPU [RAN] |
| **Idle** | **0 fps, 0% CPU** [RAN] | **120 fps, 27% CPU** [RAN] | **120 fps, 27% CPU** [RAN] |
| Memory footprint | 445 MB | 454 MB | 507 MB |
| Background colour separate from image lighting | Yes [RAN] | Yes, with a light entity [RAN] | Yes [SDK] |
| Post-processing | Own Metal pass on our texture [UNVERIFIED] | `customPostProcessing`, macOS 26 [SDK] | `renderCallbacks.postProcess`, macOS 12 [SDK] |
| Snapshot | Same code path [RAN] | Needs a second renderer | `snapshot()` works live, but never returned while the display slept [RAN] |

Window: 1100 x 688 points at 2x, 4x MSAA in the Metal and RealityView hosts. Orbit frame rate counts frames submitted over 4 seconds. CPU is this process only (100% = one core) and excludes GPU and window-server work.

**The Metal host needs two frames in flight.** With one, it managed only 53 fps. The code below has the fix.

The cost of drawing on demand: every change, including async texture loads and animations, must call `invalidate()` or the picture goes stale.

ARView is not marked deprecated [DOC 2], but it carries AR baggage. Use it only as a last resort.

## Verified facts

### Rendering and interaction [RAN]

- Procedural walls with window and door holes render with correct lighting and shadows.
- A ray through the window hole misses that wall and a ray beside it hits. Collision uses one box per solid wall cell.
- `entity.scene?.raycast` works under `RealityRenderer` with no window.
- Our own camera ray hits the expected object in perspective and orthographic views.
- Synthetic mouse events sent through the window selected the sofa, dragged it with 10 cm snapping and kept the grab offset.
- Synthetic scroll events work. Trackpad-style events report `hasPreciseScrollingDeltas == true`, so we can pan on two-finger scroll and zoom on a mouse wheel.
- Changing `baseColor.tint` and reassigning `model.materials` recolours an object at runtime. A `CGImage` texture with tiling works.
- `OpacityComponent(opacity: 0.15)` makes a good wall cutaway. **Faded walls still cast full sun shadows**, so room light does not jump when a wall fades.
- A lighting environment can be made from a `CGImage` in code. No HDR file is needed.
- A 3840 x 2160 snapshot took 0.17 s, including renderer setup, 3 frames and PNG encoding (debug build).
- `swift test` can render and pick headlessly: 2 tests passed in 0.17 s. The tests first ran with the screen locked, inside a logged-in session. CI without a GPU or login session is untested.

### Performance [RAN]

Offscreen, 2560 x 1600, 4x MSAA, one shadow-casting sun, M1 Pro, release build. Times are wall clock for one complete frame (CPU + GPU), median of 120 frames. Runs varied: the empty room measured 1.7 to 3.1 ms.

| Scene | RealityKit |
|---|---|
| Room, sofa, ball | about 2 ms |
| + 300 boxes, 12 triangles each | 2.8 to 5.2 ms |
| + 1,000 boxes, 12 triangles each | 6.0 to 8.5 ms |
| + 3,000 boxes, 12 triangles each | 15 to 17 ms |
| + 300 rounded boxes, 13,068 triangles each | 5.5 to 8.7 ms |
| + 1,000 rounded boxes | 15.3 ms |
| + 3,000 rounded boxes | 41 ms |

- Sharing one mesh or using 1,000 unique meshes made no measurable difference.
- SceneKit drew 3,000 of the 12-triangle boxes in about 1.1 ms. That is **not a like-for-like figure**: its scene had no walls, the framing differed and I did not confirm its shadows. Read it only as "SceneKit has much lower per-object overhead".

### Import, export and platform [RAN unless marked]

- `Entity.write(to:)` **always writes Apple's `.reality` format, whatever extension you give it.** Files named .usdz, .usdc and .usda all came out the same size as the `.reality` file and failed to load.
- Working USDZ export: build an `SCNScene` and call `write(to: url.usdz)`. RealityKit loads the result at the right size, but `usdchecker` reports 2 compliance errors.
- **Preferred export: write USDA text ourselves**, then package it. RealityKit loads the USDA at the right size, and the USDZ packaged with the system `usdzip` passes `usdchecker`.
- OBJ loads directly in RealityKit but comes in **100 times too small** (treated as centimetres). OBJ via ModelIO, then SceneKit, then USDZ keeps metres.
- ModelIO cannot export USDZ, and cannot import GLB or FBX. GLB needs a converter or our own loader.
- `PhotogrammetrySession.isSupported` is `true` on this Mac. No reconstruction was run.
- `import RoomPlan` fails on native macOS ("no such module"). It type-checks for Mac Catalyst only.

### Packaging [RAN]

SwiftPM alone produced an ad hoc signed `.app` that launched as a normal windowed app. No Xcode project is needed. Xcode can open `Package.swift` for debugging.

| | SwiftPM + script | Hand-written .xcodeproj |
|---|---|---|
| Merge-friendly for several agents | Yes | No, `project.pbxproj` conflicts |
| Command-line build and test | `swift build`, `swift test` | `xcodebuild` |
| Asset catalogs, compiled `.metal` files | Extra script steps [UNVERIFIED] | Built in |
| App Store or sandbox | Manual entitlements [UNVERIFIED] | Built in |

**Use SwiftPM.** Add an Xcode project only if App Store distribution becomes a goal.

## Not verified

1. **How it feels by hand.** Drag and scroll were driven by synthetic events, and no person has used it yet. Frame pacing and GPU load were not profiled.
2. **Long sessions, sleep and wake, and moving between displays** with the Metal host.
3. **Real trackpad pinch and rotate.** The handlers exist but such events cannot be synthesised with public API. One forum report says SwiftUI's `MagnifyGesture` targeted at entities does not fire on macOS [DOC 3], which is another reason to use `NSView.magnify(with:)`.
4. **Window resize** smoothness with the Metal host.
5. **Base M1.** Only an M1 Pro was tested. A base M1 has about half the GPU cores, so assume up to twice the GPU time.
6. **Photogrammetry quality and run time** on furniture.
7. **RoomPlan JSON or USDZ import.** No sample file was available. The type layout below is from the SDK.
8. **Post-process outlines** and `CustomMaterial` shaders. A SwiftPM command-line build may not compile `.metal` files; `makeLibrary(source:)` at runtime is the likely workaround.
9. Unity, Godot and Bevy claims, including Unity licence terms.

## Gotchas

1. **Do not use `generateBox(cornerRadius:)` for furniture.** One box is 13,068 triangles, and `generateSphere` is 8,064. Write a low-poly rounded box of a few hundred triangles.
2. **Avoid `MeshInstancesComponent` for now.** With `withMutableTransforms` nothing appeared. With `replaceMutableTransforms` the 12-triangle mesh drew, but the 13,068-triangle mesh did not, and the room's shadows changed. Its timings looked excellent precisely because nothing was drawn. Cause not found.
3. **Extruding a SwiftUI `Path` ignores holes added with `addRect` or `addEllipse`.** Use `path.subtracting(hole)` or `path.normalized(eoFill: true)`. Both gave the correct area.
4. **A scaled-hull outline vanishes where furniture meets the floor.** Keep the bottom of the hull about 4 mm above the floor. This was fixed and checked visually. Furniture on legs will still need per-part hulls or a post-process outline.
5. **Wall corners show notches** when straight walls simply overlap. Mitre the joints in the wall builder.
6. **Image lighting shines through walls and ceilings.** Lower it indoors (`intensityExponent`) and add lamps. `SpotLight` with a shadow works. Point lights have no shadow component in this SDK.
7. Orthographic `unproject` returned bad values for one developer in early 2025 [DOC 4]. Our own ray maths avoids it.
8. `RealityView` attachments from visionOS are limited on macOS. Overlay SwiftUI labels in a `ZStack` using our own projection.
9. Set `fieldOfViewOrientation = .vertical`, or our camera maths will not match the picture.
10. `swift run` and `swift test` call `git describe`. One such call stalled for several minutes here, then recovered, cause unknown. If a build seems stuck, check for that child process.
11. USDA header fields must be on separate lines.

## Performance budget

Targets on a base M1. These are estimates from the M1 Pro numbers above, to be confirmed on real hardware.

| Item | Budget |
|---|---|
| Frame while dragging or orbiting | 8 ms or less on M1 Pro, so base M1 holds 60 fps |
| Idle | 0 frames drawn |
| Visible mesh parts | 300 typical, 600 maximum |
| Triangles in view | 1 million typical, 2 million maximum |
| Triangles per furniture item | 500 to 5,000 generated; 25,000 maximum imported |
| Parts per furniture item | Merge to one mesh part per material, 1 to 4 |
| Shadow-casting lights | 1 sun + at most 2 lamps |
| Textures | 1K default, 2K for floors |
| Rebuild one wall after an edit | under 4 ms |
| 4K export | under 1 s |

## Photos to 3D

- **Object Capture** needs many sharp photos of one real object from all sides, ideally with 70% overlap. It struggles with thin, shiny, transparent or single-colour objects [DOC 6]. That rules out many chairs, glass tables and plain sofas.
- **It cannot turn a Pinterest image or a single product photo into a model.** For those, choose a parametric furniture template, then set its size, colours and fabric from the picture.
- Treat Object Capture as a later "scan my own furniture" import. macOS offers detail levels from preview to raw [SDK]. Photos without depth need manual scaling [DOC 6].

## RoomPlan

- Scanning needs a LiDAR iPhone or iPad. Native macOS has no RoomPlan; Catalyst can decode and export only [DOC 5].
- `CapturedRoom` is `Codable`. It holds `walls`, `doors`, `windows`, `openings`, `floors` and `objects`, each with `dimensions`, a 4x4 `transform` and, for surfaces, `polygonCorners` and `parentIdentifier` [SDK].
- Plan: write our own `Decodable` mirror of that JSON. Do not start until we have a real exported file, because the encoded key names are not documented.
- A RoomPlan USDZ can be loaded as a plain model, but it is not editable walls.

## Suggested modules

One SwiftPM package. Lower layers never import upper ones.

| Module | Contents | Imports |
|---|---|---|
| `DesignCore` | Project, rooms, walls, openings, items, palettes, units, undo, JSON | Foundation, simd |
| `GeometryKit` | Walls with mitred corners and holes, floors, low-poly furniture parts; returns plain arrays | DesignCore |
| `LayoutKit` | Snapping, collisions, auto-arrange for generate mode | DesignCore |
| `AssetKit` | Library, thumbnails, import and export (USDA/USDZ, OBJ) | DesignCore, GeometryKit, ModelIO, SceneKit (OBJ import only) |
| `RenderKit` | Model-to-entity sync, materials, lighting, `OrbitCamera`, `ViewportHost`, snapshots | RealityKit, GeometryKit |
| `InspirationKit` | Palette extraction, floor plan tracing | Vision, CoreImage |
| `FloorPlanApp` | SwiftUI windows and panels | all |

Most logic sits in modules that test without a GPU.

## Working code

Copied from the spike that ran. The spike folder is temporary and may be deleted on reboot, so this is the durable copy. It is spike quality: tidy before shipping.

### Wall with holes

```swift
import RealityKit
import simd

public struct Hole { public var x, y, w, h: Float
  public init(x: Float, y: Float, w: Float, h: Float) { self.x=x; self.y=y; self.w=w; self.h=h } }

/// Pure geometry: straight wall along +X from 0...length, y 0...height, z centred on 0.
/// Tiles the face into a grid cut at hole edges, so no triangulator is needed. UVs are in metres.
public struct WallGeometry: Sendable {
  public var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], indices: [UInt32] = []
  /// solid cells, reused as collision boxes (min,max)
  public var solids: [(SIMD3<Float>, SIMD3<Float>)] = []
  public init(length L: Float, height H: Float, thickness T: Float, holes: [Hole]) {
    let xs = Array(Set([0, L] + holes.flatMap { [$0.x, $0.x + $0.w] })).filter { $0 >= 0 && $0 <= L }.sorted()
    let ys = Array(Set([0, H] + holes.flatMap { [$0.y, $0.y + $0.h] })).filter { $0 >= 0 && $0 <= H }.sorted()
    let nx = xs.count - 1, ny = ys.count - 1, z = T / 2
    func solid(_ i: Int, _ j: Int) -> Bool {
      guard i >= 0, j >= 0, i < nx, j < ny else { return false }
      let cx = (xs[i] + xs[i+1]) / 2, cy = (ys[j] + ys[j+1]) / 2
      return !holes.contains { cx > $0.x && cx < $0.x + $0.w && cy > $0.y && cy < $0.y + $0.h }
    }
    for i in 0..<nx { for j in 0..<ny where solid(i, j) {
      let (a, b, c, d) = (xs[i], xs[i+1], ys[j], ys[j+1])
      solids.append(([a, c, -z], [b, d, z]))
      quad([a,c,z],[b,c,z],[b,d,z],[a,d,z],[0,0,1], \.xy)
      quad([b,c,-z],[a,c,-z],[a,d,-z],[b,d,-z],[0,0,-1], \.xy)
      if !solid(i-1, j) { quad([a,c,-z],[a,c,z],[a,d,z],[a,d,-z],[-1,0,0], \.zy) }
      if !solid(i+1, j) { quad([b,c,z],[b,c,-z],[b,d,-z],[b,d,z],[1,0,0], \.zy) }
      if !solid(i, j-1) { quad([a,c,-z],[b,c,-z],[b,c,z],[a,c,z],[0,-1,0], \.xz) }
      if !solid(i, j+1) { quad([a,d,z],[b,d,z],[b,d,-z],[a,d,-z],[0,1,0], \.xz) }
    } }
  }
  mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: (SIMD3<Float>) -> SIMD2<Float>) {
    let o = UInt32(positions.count)
    for p in [a,b,c,d] { positions.append(p); normals.append(n); uvs.append(uv(p)) }
    indices += [o, o+1, o+2, o, o+2, o+3]
  }
  @MainActor public func mesh() throws -> MeshResource {
    var d = MeshDescriptor(name: "wall")
    d.positions = .init(positions); d.normals = .init(normals); d.textureCoordinates = .init(uvs)
    d.primitives = .triangles(indices)
    return try .generate(from: [d])
  }
  @MainActor public func collision() -> CollisionComponent {
    CollisionComponent(shapes: solids.map { .generateBox(size: $0.1 - $0.0).offsetBy(translation: ($0.0 + $0.1) / 2) })
  }
}
extension SIMD3<Float> {
  var xy: SIMD2<Float> { [x, y] }; var zy: SIMD2<Float> { [z, y] }; var xz: SIMD2<Float> { [x, z] }
}
```

### Offscreen renderer and PNG

```swift
@MainActor public func savePNG(_ t: MTLTexture, _ url: URL) throws {
  let bpr = t.width * 4; var b = [UInt8](repeating: 0, count: bpr * t.height)
  t.getBytes(&b, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
  let c = CGContext(data: &b, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: bpr, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
  let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(d, c.makeImage()!, nil); guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
}

@MainActor public final class Offscreen {
  public let renderer: RealityRenderer, texture: MTLTexture, output: RealityRenderer.CameraOutput
  public let device = MTLCreateSystemDefaultDevice()!
  public init(width: Int, height: Int, environment: EnvironmentResource?) throws {
    renderer = try RealityRenderer()
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead, .shaderWrite]; d.storageMode = .shared
    texture = device.makeTexture(descriptor: d)!
    output = try .init(.singleProjection(colorTexture: texture))
    if let environment { renderer.lighting.resource = environment }
    renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0.86, green: 0.88, blue: 0.9, alpha: 1))
    renderer.cameraSettings.antialiasing = .multisample4X
  }
  public func frame(_ dt: Double = 1/60) async throws {
    try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
      do { try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, onComplete: { _ in k.resume() }) } catch { k.resume(throwing: error) }
    }
  }
}
```

Usage: append the scene root and a camera entity to `renderer.entities`, set `renderer.activeCamera`, call `frame()` about 3 times, then `savePNG`.

### Camera and picking maths

```swift
/// Camera maths owned by us: same ray for every renderer, unit-testable with no window.
public struct OrbitCamera: Sendable {
  public var target: SIMD3<Float> = [0, 0.8, 0], distance: Float = 7.5, yaw: Float = 0.6, pitch: Float = 0.75
  public var fovY: Float = 45, orthoHeight: Float = 6, isOrtho = false
  public init() {}
  public var rotation: simd_quatf { simd_quatf(angle: yaw, axis: [0,1,0]) * simd_quatf(angle: -pitch, axis: [1,0,0]) }
  public var position: SIMD3<Float> { target + rotation.act([0, 0, distance]) }
  /// point: top-left origin, in points
  public func ray(at p: CGPoint, in size: CGSize) -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
    let nx = Float(p.x / size.width) * 2 - 1, ny = 1 - Float(p.y / size.height) * 2, asp = Float(size.width / size.height)
    if isOrtho { let h = orthoHeight / 2; return (position + rotation.act([nx*h*asp, ny*h, 0]), rotation.act([0,0,-1])) }
    let t = tan(fovY * .pi / 360); return (position, normalize(rotation.act([nx*t*asp, ny*t, -1])))
  }
  public func floorPoint(at p: CGPoint, in size: CGSize, y: Float = 0) -> SIMD3<Float>? {
    let r = ray(at: p, in: size); guard abs(r.direction.y) > 1e-5 else { return nil }
    let t = (y - r.origin.y) / r.direction.y; return t > 0 ? r.origin + r.direction * t : nil
  }
  @MainActor public func apply(to e: Entity) {
    e.transform = Transform(rotation: rotation, translation: position)
    if isOrtho { var o = OrthographicCameraComponent(); o.near = 0.01; o.far = 100; o.scale = orthoHeight / 2; o.scaleDirection = .vertical
      e.components.remove(PerspectiveCameraComponent.self); e.components.set(o)
    } else { var c = PerspectiveCameraComponent(near: 0.05, far: 100, fieldOfViewInDegrees: fovY); c.fieldOfViewOrientation = .vertical
      e.components.remove(OrthographicCameraComponent.self); e.components.set(c) }
  }
}
```

### Input view

```swift
/// All input goes through one NSView; works on top of any renderer.
class InputView: NSView {
  var c: Controller!
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  func p(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  func n(_ s: String) { c.evCount[s, default: 0] += 1 }
  override func mouseDown(with e: NSEvent) { n("down"); c.down(p(e), bounds.size) }
  override func mouseDragged(with e: NSEvent) { n("drag"); c.drag(p(e), CGSize(width: e.deltaX, height: e.deltaY), bounds.size) }
  override func mouseUp(with e: NSEvent) { n("up"); c.up() }
  override func rightMouseDragged(with e: NSEvent) { n("rdrag"); c.orbit(CGSize(width: e.deltaX, height: e.deltaY)) }
  override func scrollWheel(with e: NSEvent) { n("scroll")
    if e.hasPreciseScrollingDeltas && !e.modifierFlags.contains(.command) { c.pan(Float(e.scrollingDeltaX), Float(e.scrollingDeltaY)) } else { c.zoom(exp(-Float(e.scrollingDeltaY) * 0.02)) } }
  override func magnify(with e: NSEvent) { n("magnify"); c.zoom(1 / (1 + Float(e.magnification))) }
  override func rotate(with e: NSEvent) { n("rotate"); c.orbit(CGSize(width: CGFloat(e.rotation) * 2, height: 0)) }
}
```

### On-demand Metal viewport

`readback`, `grabNext` and `always` are test hooks. Add an `invalidate()` that sets `dirty = 2` and unpauses `link`.

```swift
/// CAMetalLayer + RealityRenderer: draws only when something changed.
final class MetalHostView: InputView {
  var o: RealityRenderer?; let ml = CAMetalLayer(); var dirty = 3; var link: CADisplayLink?; var last = CACurrentMediaTime(); var inFlight = 0; let maxInFlight = 2; var always = false; var grabNext: URL?
  override func makeBackingLayer() -> CALayer { ml }
  func start() {
    ml.device = MTLCreateSystemDefaultDevice(); ml.pixelFormat = .bgra8Unorm_srgb; ml.framebufferOnly = false; ml.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    Task { try await c.load(); let r = try RealityRenderer(); r.lighting.resource = c.env; r.entities.append(c.scene.root); r.entities.append(c.camEntity); r.activeCamera = c.camEntity
      r.cameraSettings.antialiasing = .multisample4X; r.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0.86, green: 0.88, blue: 0.9, alpha: 1)); o = r; dirty = 3
      c.onChange = { [weak self] in self?.dirty = 2; self?.link?.isPaused = false }
      link = displayLink(target: self, selector: #selector(tick)); link!.add(to: .main, forMode: .common) }
  }
  override func layout() { super.layout(); let s = window?.backingScaleFactor ?? 2; ml.contentsScale = s; ml.drawableSize = CGSize(width: bounds.width*s, height: bounds.height*s); dirty = 2; link?.isPaused = false }
  func readback(_ t: MTLTexture, _ u: URL) {
    let dev = t.device, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: t.pixelFormat, width: t.width, height: t.height, mipmapped: false); d.storageMode = .shared
    let c = dev.makeTexture(descriptor: d)!, cb = dev.makeCommandQueue()!.makeCommandBuffer()!, b = cb.makeBlitCommandEncoder()!
    b.copy(from: t, to: c); b.endEncoding(); cb.commit(); cb.waitUntilCompleted(); do { try savePNG(c, u); log("drawable readback \(t.width)x\(t.height) -> \(u.lastPathComponent)") } catch { log("readback \(error)") }
  }
  @objc func tick() {
    guard let o, inFlight < maxInFlight else { return }
    guard dirty > 0 || always else { link?.isPaused = true; return }
    dirty -= 1; guard let d = ml.nextDrawable() else { return }
    let now = CACurrentMediaTime(); inFlight += 1
    do { let out = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: d.texture))
      nonisolated(unsafe) let dd = d; let g = grabNext; grabNext = nil
      try o.updateAndRender(deltaTime: min(0.1, now - last), cameraOutput: out, onComplete: { _ in if g == nil { dd.present() }; DispatchQueue.main.async { MainActor.assumeIsolated { if let g { self.readback(dd.texture, g); dd.present() }; self.inFlight -= 1 } } }); c.frames += 1 } catch { log("render error \(error)"); inFlight -= 1 }
    last = now
  }
}
```

### USDA export that loads and passes `usdchecker`

`g` is a `WallGeometry`; `f3` formats a vector as `(x,y,z)`. Packaged with `/usr/bin/usdzip out.usdz -a in.usda`.

```swift
let usda = """
#usda 1.0
(
  defaultPrim = "Room"
  metersPerUnit = 1
  upAxis = "Y"
)
def Xform "Room" {
  def Mesh "Wall" ( prepend apiSchemas = ["MaterialBindingAPI"] ) {
    int[] faceVertexCounts = [\(Array(repeating: "3", count: g.indices.count/3).joined(separator: ","))]
    int[] faceVertexIndices = [\(g.indices.map(String.init).joined(separator: ","))]
    point3f[] points = [\(g.positions.map(f3).joined(separator: ","))]
    normal3f[] normals = [\(g.normals.map(f3).joined(separator: ","))] ( interpolation = "vertex" )
    uniform token subdivisionScheme = "none"
    rel material:binding = </Room/Paint>
  }
  def Material "Paint" { token outputs:surface.connect = </Room/Paint/S.outputs:surface>
    def Shader "S" { uniform token info:id = "UsdPreviewSurface"
      color3f inputs:diffuseColor = (0.8, 0.3, 0.2)
      float inputs:roughness = 0.9
      token outputs:surface
    }
  }
}
"""
```

### App bundle script

```zsh
#!/bin/zsh
# SwiftPM build -> signed .app, no Xcode project
set -e; cd "${0:a:h}"; swift build -c release --product FloorSpike 2>&1 | grep -E "error|warning: var|Build|Compiling" || true
B=$(swift build -c release --show-bin-path); A=out/FloorSpike.app; rm -rf $A; mkdir -p $A/Contents/{MacOS,Resources}
cp $B/FloorSpike $A/Contents/MacOS/; for b in $B/*.bundle(N); do cp -R $b $A/Contents/Resources/; done
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>FloorSpike</string><key>CFBundleIdentifier</key><string>local.spike.floor</string><key>CFBundleName</key><string>FloorSpike</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
codesign --force --sign - $A; codesign --verify --strict $A && echo "bundle ok: $A"
```

## Spike files

Root: a scratch folder (a copy is in `spikes/rk`)

| Target | Shows |
|---|---|
| `Sources/SpikeCore` | Shared scene, wall builder, camera, offscreen renderer |
| `Sources/offscreen` | Holes, picking, cutaway, recolour, orthographic, 4K, `.reality` trap |
| `Sources/FloorSpike`, `bundle.sh`, `runwin.sh` | The app: `./runwin.sh metal`, `realityview` or `arview` |
| `Sources/bench` | Timings and import/export |
| `Sources/quality` | Outline fix, faded-wall shadows, eye-level lighting |
| `Tests/SpikeTests` | Headless tests |
| `out/` | PNGs, logs and `FloorSpike.app` |

## Sources

1. [Bringing your SceneKit projects to RealityKit](https://developer.apple.com/documentation/realitykit/bringing-your-scenekit-projects-to-realitykit) and [WWDC25 session 288](https://developer.apple.com/videos/play/wwdc2025/288/)
2. [ARView](https://developer.apple.com/documentation/realitykit/arview)
3. [Forum: MagnifyGesture in RealityView does not work on macOS](https://developer.apple.com/forums/thread/778679) (one report, no Apple reply)
4. [Forum: RealityKit crash with orthographic camera](https://developer.apple.com/forums/thread/768467)
5. [RoomPlan](https://developer.apple.com/documentation/roomplan)
6. [Capturing photographs for Object Capture](https://developer.apple.com/documentation/realitykit/capturing-photographs-for-realitykit-object-capture)
7. [Creating 3D objects from photographs](https://developer.apple.com/documentation/realitykit/creating-3d-objects-from-photographs)
8. [RealityRenderer](https://developer.apple.com/documentation/realitykit/realityrenderer)
9. [SwiftGodotKit](https://github.com/migueldeicaza/SwiftGodotKit) (search summary only)
10. Installed SDK interfaces: `RealityFoundation`, `RealityKit`, `_RealityKit_SwiftUI` (macOS 26.2), `RoomPlan` (iOS)
