import DesignCore
import NookTheme
import SceneKit
import SwiftUI
import UniformTypeIdentifiers

/// Import a USDZ or OBJ model and set its real size.
struct ModelSheet: View {
  let session: ProjectSession?, workspace: Workspace?, library: LibraryStore
  var file: URL?
  let close: () -> Void
  @State private var model: ImportedModel?
  @State private var loading = false
  @State private var error: String?
  @State private var name = ""
  @State private var size = Vec3(1, 1, 1)
  @State private var category = AssetCategory.decor
  @State private var support = Support.floor
  @State private var keep = true
  @State private var turned = false
  @State private var turns = 0
  private var units: UnitSystem { session?.project.units ?? .imperial }

  var body: some View {
    SheetFrame(title: "Import a 3D model", width: 760, height: 530, close: close) {
      if let model { editor(model) } else { chooser }
    } buttons: {
      if model != nil { Button("Choose another…", action: choose).buttonStyle(SoftButton()).disabled(loading) }
      Spacer()
      if loading { ProgressView().controlSize(.small) }
      if model != nil {
        Button("Save to My Library") { finish(save: true, place: false) }.buttonStyle(SoftButton()).disabled(loading)
        if session != nil { Button("Save and place") { finish(save: true, place: true) }.buttonStyle(PrimaryButton()).disabled(loading) }
      }
    }
    .task { if let file, model == nil { load(file) } }
    .dropDestination(for: URL.self) { urls, _ in guard let u = urls.first else { return false }; load(u); return true }
  }
  private var chooser: some View {
    VStack(spacing: 14) {
      Empty(icon: "cube.transparent", title: "Drop a model here", text: "Nook opens USDZ and OBJ files. Many furniture shops and free model sites offer them.")
      Button("Choose a file…", action: choose).buttonStyle(PrimaryButton()).disabled(loading)
      if let error { Text(error).font(.ui(12.5)).foregroundStyle(Theme.bad).multilineTextAlignment(.center).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true) }
    }
  }
  private func editor(_ m: ImportedModel) -> some View {
    HStack(spacing: 0) {
      VStack(spacing: 8) {
        ModelView(scene: m.scene, revision: turns).clipShape(.rect(cornerRadius: 12)).accessibilityLabel("Preview of \(name)")
        HStack(spacing: 6) {
          Button { turn(m, tip: true) } label: { Label("Tip over", systemImage: "rotate.3d") }.help("Use this if the model is lying on its back")
          Button { turn(m, tip: false) } label: { Label("Turn around", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") }.help("The front should face you")
        }.buttonStyle(SoftButton())
        Hint("Drag to look around. The front should face you when it first opens.")
      }.padding(16).frame(maxWidth: .infinity)
      ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          TextField("Name", text: $name).textFieldStyle(.roundedBorder).font(.ui(13))
          Heading("Real size")
          Hint(m.guessed ? "This file does not say what units it uses, so check these against a real measurement." : "From the file. Change it if it is not right.")
          ForEach([(0, "Width"), (2, "Depth"), (1, "Height")], id: \.0) { a, t in
            LengthField(t, value: size[a], units: units, range: 0.005...20, live: true) { v in if keep { size *= v / max(size[a], 1e-6) } else { size[a] = v } }
          }
          Toggle("Keep proportions", isOn: $keep).toggleStyle(.checkbox).font(.ui(12))
          Picker("Type", selection: $category) { ForEach(AssetCategory.allCases, id: \.self) { Text($0.title).tag($0) } }.font(.ui(12))
          Picker("Goes on", selection: $support) { ForEach(Support.allCases, id: \.self) { Text($0.title).tag($0) } }.font(.ui(12))
          if m.triangles > 150_000 { Label("This model is very detailed (\(m.triangles.formatted()) triangles). It may slow the 3D view.", systemImage: "exclamationmark.triangle").font(.ui(11.5)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
          if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
        }.padding(16)
      }.frame(width: 290)
    }
  }
  private func choose() {
    // Every file can be picked so an unsupported one gets an explanation instead of being greyed out.
    if let u = Panels.open([], message: "Choose a USDZ or OBJ model") { load(u) }
  }
  private func load(_ u: URL) {
    loading = true; error = nil
    Task {
      let r: Result<ImportedModel, any Error> = await Task.detached(priority: .userInitiated) { do { return .success(try await ModelImport.load(u)) } catch { return .failure(error) } }.value
      loading = false
      switch r {
      case .success(let m): model = m; size = m.size; name = Words.plain(u.deletingPathExtension().lastPathComponent); turned = false; turns = 0
      case .failure(let e): error = e.localizedDescription; model = nil
      }
    }
  }
  private func turn(_ m: ImportedModel, tip: Bool) {
    let s = ModelImport.turn(m, tip: tip)
    size = s * (size.max() / max(s.max(), 1e-9)); turned = true; turns += 1
  }
  private func finish(save: Bool, place: Bool) {
    guard let m = model else { return }
    loading = true; error = nil
    let n = name.trimmingCharacters(in: .whitespaces), wasTurned = turned
    Task {
      defer { loading = false }
      do {
        let data = try await Task.detached(priority: .userInitiated) { try ModelImport.usdz(m, turned: wasTurned) }.value
        let file = try library.vault.add(data, ext: "usdz")
        let a = ModelImport.asset(file: file, name: n.isEmpty ? "My model" : n, size: size, category: category, support: support)
        library.edit { $0.assets.append(a) }
        if place, let session, let workspace { CatalogActions.pick(a, from: library.vault, session, workspace, library) } else { workspace?.toast = "\(a.name) saved to My Library" }
        close()
      } catch { self.error = error.localizedDescription }
    }
  }
}

private struct ModelView: NSViewRepresentable {
  let scene: SCNScene, revision: Int
  func makeNSView(context: Context) -> SCNView {
    let v = SCNView()
    v.allowsCameraControl = true; v.autoenablesDefaultLighting = true; v.antialiasingMode = .multisampling4X
    v.backgroundColor = NSColor(Theme.canvas)
    return v
  }
  func updateNSView(_ v: SCNView, context: Context) {
    guard v.scene !== scene || context.coordinator.revision != revision else { return }
    context.coordinator.revision = revision
    v.scene = scene
    let camera = v.scene?.rootNode.childNode(withName: "nook-camera", recursively: false) ?? ModelView.camera()
    if camera.parent == nil { scene.rootNode.addChildNode(camera) }
    if let n = scene.rootNode.childNode(withName: "nook", recursively: false), let b = ModelImport.bounds(n) { ModelView.frame(camera, b) }
    v.pointOfView = camera
  }
  static func dismantleNSView(_ v: SCNView, coordinator: Coordinator) { v.scene = nil }
  static func camera() -> SCNNode { let n = SCNNode(); n.name = "nook-camera"; n.camera = SCNCamera(); n.camera?.fieldOfView = 35; n.camera?.automaticallyAdjustsZRange = true; return n }
  static func frame(_ c: SCNNode, _ b: (min: SIMD3<Float>, max: SIMD3<Float>)) {
    let mid = (b.min + b.max) / 2, r = max(simd_length(b.max - b.min) / 2, 0.001)
    c.simdPosition = mid + simd_normalize(SIMD3<Float>(0.45, 0.4, 1)) * r * 3.6
    c.simdLook(at: mid)
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  final class Coordinator { var revision = -1 }
}
