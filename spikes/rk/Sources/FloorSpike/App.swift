import SwiftUI
import RealityKit
import AppKit
import QuartzCore
import SpikeCore

func arg(_ k: String, _ d: String) -> String { let a = CommandLine.arguments; if let i = a.firstIndex(of: k), i+1 < a.count { return a[i+1] }; return d }
let mode = arg("--mode", "realityview"), outDir = URL(fileURLWithPath: arg("--out", NSTemporaryDirectory())), extra = Int(arg("--extra", "0"))!, autotest = arg("--autotest", "1") == "1"
func log(_ s: String) { FileHandle.standardOutput.write(("[\(mode)] " + s + "\n").data(using: .utf8)!) }

@MainActor final class Controller {
  var cam = OrbitCamera(); let camEntity = Entity(); var scene: SpikeScene!; var env: EnvironmentResource!
  var dragged: Entity?; var grab = SIMD3<Float>.zero; var frames = 0; var onChange: () -> Void = {}; var evCount: [String: Int] = [:]
  var subs: [Any] = []
  func load() async throws {
    guard scene == nil else { return }
    env = try await EnvironmentResource(equirectangular: studioEquirect()); scene = try await SpikeScene()
    scene.walls[2].components.set(OpacityComponent(opacity: 0.15)); scene.walls[3].components.set(OpacityComponent(opacity: 0.15))
    for i in 0..<extra { let e = ModelEntity(mesh: .generateBox(size: 0.12, cornerRadius: 0.02), materials: [SpikeScene.pbr(NSColor(hue: CGFloat(i % 50)/50, saturation: 0.5, brightness: 0.8, alpha: 1))])
      e.position = [Float(i % 25) * 0.19 - 2.3, 0.1 + 0.2 * Float(i / 400), Float((i/25) % 16) * 0.24 - 1.8]; scene.root.addChild(e) }
    cam.apply(to: camEntity)
  }
  func down(_ p: CGPoint, _ s: CGSize) {
    let r = cam.ray(at: p, in: s); let hit = scene.root.scene?.raycast(origin: r.origin, direction: r.direction, length: 100, query: .all).first { $0.entity.components[OpacityComponent.self] == nil }
    log("mouseDown \(p) hit=\(hit?.entity.name ?? "nil")")
    if hit?.entity === scene.sofa, let f = cam.floorPoint(at: p, in: s, y: hit!.position.y) { dragged = scene.sofa; grab = scene.sofa.position - f; grabY = hit!.position.y; scene.outline.isEnabled = true }; onChange()
  }
  var grabY: Float = 0
  func drag(_ p: CGPoint, _ d: CGSize, _ s: CGSize) {
    if let e = dragged, let f = cam.floorPoint(at: p, in: s, y: grabY) { var q = f + grab; q.x = (q.x / 0.1).rounded() * 0.1; q.z = (q.z / 0.1).rounded() * 0.1; q.y = 0.21; e.position = q }
    else { orbit(d) }; onChange()
  }
  func up() { dragged = nil; onChange() }
  func orbit(_ d: CGSize) { cam.yaw -= Float(d.width) * 0.008; cam.pitch = min(1.55, max(0.05, cam.pitch + Float(d.height) * 0.008)); cam.apply(to: camEntity); onChange() }
  func zoom(_ f: Float) { cam.distance = min(30, max(1, cam.distance * f)); cam.apply(to: camEntity); onChange() }
  func pan(_ dx: Float, _ dy: Float) { let k = cam.distance * 0.0015; let r = simd_quatf(angle: cam.yaw, axis: [0,1,0]); cam.target -= r.act([dx*k, 0, dy*k]); cam.apply(to: camEntity); onChange() }
}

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
struct InputLayer: NSViewRepresentable { let c: Controller
  func makeNSView(context: Context) -> InputView { let v = InputView(); v.c = c; return v }
  func updateNSView(_ v: InputView, context: Context) {} }

struct RVHost: View { let c: Controller
  var body: some View { ZStack {
    RealityView { content in
      do { try await c.load() } catch { log("load error \(error)") }
      content.camera = .virtual
      content.renderingEffects.antialiasing = .multisample4X
      content.add(c.scene.root); content.add(c.camEntity)
      let l = Entity(); l.components.set(ImageBasedLightComponent(source: .single(c.env))); content.add(l)
      c.scene.root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: l))
      c.subs.append(content.subscribe(to: SceneEvents.Update.self) { _ in c.frames += 1 })
    }.realityViewCameraControls(.none)
    InputLayer(c: c)
  }.background(Color(red: 0.86, green: 0.88, blue: 0.9)) } }

struct ARHost: NSViewRepresentable { let c: Controller
  func makeNSView(context: Context) -> NSView {
    let a = ARView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)); c.ar = a
    a.environment.background = .color(NSColor(srgbRed: 0.86, green: 0.88, blue: 0.9, alpha: 1))
    let i = InputView(frame: a.bounds); i.c = c; i.autoresizingMask = [.width, .height]; a.addSubview(i)
    Task { try await c.load(); a.environment.lighting.resource = c.env; let an = AnchorEntity(world: .zero); an.addChild(c.scene.root); an.addChild(c.camEntity); a.scene.addAnchor(an)
      c.subs.append(a.scene.subscribe(to: SceneEvents.Update.self) { _ in c.frames += 1 }) }
    return a }
  func updateNSView(_ v: NSView, context: Context) {} }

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
struct MetalHost: NSViewRepresentable { let c: Controller
  func makeNSView(context: Context) -> MetalHostView { let v = MetalHostView(); v.c = c; v.wantsLayer = true; c.metal = v; v.start(); return v }
  func updateNSView(_ v: MetalHostView, context: Context) {} }

extension Controller { // associated test hooks
  var ar: ARView? { get { Hooks.ar } set { Hooks.ar = newValue } }
  var metal: MetalHostView? { get { Hooks.metal } set { Hooks.metal = newValue } }
}
@MainActor enum Hooks { static var ar: ARView?; static var metal: MetalHostView? }

func cpuSeconds() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }

@MainActor func runTest(_ c: Controller) async {
  func sleep(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
  await sleep(3)
  guard let w = NSApp.windows.first(where: { $0.isVisible }), let root = w.contentView else { log("no window"); exit(2) }
  func find(_ v: NSView) -> InputView? { if let i = v as? InputView { return i }; for s in v.subviews { if let f = find(s) { return f } }; return nil }
  guard let iv = find(root) else { log("no input view"); exit(3) }
  log("window #\(w.windowNumber) view=\(iv.bounds.size) scale=\(w.backingScaleFactor) screenHz=\(w.screen?.maximumFramesPerSecond ?? 0) frontmostApp=\(NSApp.isActive)")
  func project(_ q: SIMD3<Float>) -> CGPoint { let l = c.cam.rotation.inverse.act(q - c.cam.position); let t = tan(c.cam.fovY * .pi/360); let s = iv.bounds.size
    return CGPoint(x: CGFloat((l.x / -l.z / t / Float(s.width/s.height) + 1) / 2) * s.width, y: CGFloat((1 - l.y / -l.z / t) / 2) * s.height) }
  func mouse(_ t: NSEvent.EventType, _ p: CGPoint) { let e = NSEvent.mouseEvent(with: t, location: iv.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; w.sendEvent(e) }
  let before = c.scene.sofa.position; let a = project([-0.6, 0.42, -0.5]), b = project([0.3, 0.42, 0.3])
  mouse(.leftMouseDown, a); for i in 1...20 { let f = CGFloat(i)/20; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x-a.x)*f, y: a.y + (b.y-a.y)*f)); await sleep(0.016) }
  log("sofa \(before) -> \(c.scene.sofa.position)"); mouse(.leftMouseUp, b)
  let d0 = c.cam.distance, t0 = c.cam.target
  if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0), let e = NSEvent(cgEvent: cg) { iv.scrollWheel(with: e) }
  if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 40, wheel2: 20, wheel3: 0), let e = NSEvent(cgEvent: cg) { log("pixel scroll precise=\(e.hasPreciseScrollingDeltas)"); iv.scrollWheel(with: e) }
  log("scroll: distance \(d0)->\(c.cam.distance) target \(t0)->\(c.cam.target) events=\(c.evCount)")
  await sleep(1)
  if let m = c.metal { for i in 0..<4 { m.dirty = 2; if i == 3 { m.grabNext = outDir.appending(path: "win-metal-drawable.png") }; m.tick(); await sleep(0.3) }; log("manual ticks done frames=\(c.frames)") }
  if let ar = c.ar { await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in ar.snapshot(saveToHDR: false) { img in
      if let img, let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t) { try? r.representation(using: .png, properties: [:])?.write(to: outDir.appending(path: "win-arview-snapshot.png")); log("ARView.snapshot \(img.size)") } else { log("ARView.snapshot nil") }; k.resume() } } }
  log("CAPTURE \(w.windowNumber)"); await sleep(2.5)
  var f0 = c.frames, c0 = cpuSeconds(); await sleep(4); log("occluded=\(!w.occlusionState.contains(.visible)) displayAsleep=\(CGDisplayIsAsleep(CGMainDisplayID()) != 0)"); log("IDLE fps=\(Double(c.frames - f0)/4) cpu=\(Int((cpuSeconds()-c0)/4*100))%")
  c.metal?.always = true; f0 = c.frames; c0 = cpuSeconds(); let st = CACurrentMediaTime()
  while CACurrentMediaTime() - st < 4 { c.orbit(CGSize(width: 1, height: 0)); await sleep(0.008) }
  log("ORBIT fps=\(Double(c.frames - f0)/4) cpu=\(Int((cpuSeconds()-c0)/4*100))% extra=\(extra)")
  var ru = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &ru) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
  log("footprint \(ru.ri_phys_footprint / 1_048_576) MB"); exit(0)
}

@main struct FloorSpikeApp: App {
  @State var c = Controller()
  init() { NSApplication.shared.setActivationPolicy(.regular) }
  var body: some SwiftUI.Scene { Window("Floor Spike", id: "main") {
    Group { switch mode { case "arview": ARHost(c: c); case "metal": MetalHost(c: c); default: RVHost(c: c) } }
      .frame(minWidth: 900, minHeight: 600).task { if autotest { await runTest(c) } }
  }.defaultSize(width: 1100, height: 720) }
}
