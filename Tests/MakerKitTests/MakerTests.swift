import CoreGraphics
import DesignCore
import Foundation
import GeometryKit
import InspirationKit
import RenderKit
import simd
import Testing
@testable import MakerKit

private func part(_ json: String) throws -> Recipe.Part { try Draft.part(JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any], "p") }
private func asset(_ parts: [Recipe.Part], _ size: Vec3? = nil) -> Asset { let r = Recipe(parts: parts); return Asset(name: "x", category: .decor, source: .recipe(r), size: size ?? RecipeBuilder.size(r)) }

@Suite struct RecipeTests {
  static let shapes = [
    #"{"shape":"box","size":[40,20,30],"at":[0,10,0]}"#, #"{"shape":"box","size":[40,20,30],"round":4}"#, #"{"shape":"box","size":[40,20,30],"taper":0.6}"#, #"{"shape":"box","size":[80,90,6],"bend":120}"#,
    #"{"shape":"soft","size":[60,15,60],"round":5,"puff":2}"#, #"{"shape":"soft","size":[90,60,12],"puff":2,"bend":-90}"#, 
    #"{"shape":"soft","size":[60,60,14],"round":4,"puff":2,"tuft":[12,16],"crown":6,"taper":[1.1,0.8]}"#, #"{"shape":"soft","size":[60,14,60],"tuft":15,"tuftStyle":"grid"}"#, #"{"shape":"soft","size":[60,60,14],"tuft":10,"tuftStyle":"channels","bend":60}"#, #"{"shape":"box","size":[60,60,3],"crown":6}"#, #"{"shape":"extrude","outline":[[-32,-28],[32,-28],[32,18],[22,25],[0,28],[-22,25],[-32,18]],"depth":20,"smooth":true,"round":4}"#,
    #"{"shape":"cylinder","size":[10,60,10],"taper":0.5}"#, #"{"shape":"cylinder","size":[10,60,10],"sides":6}"#, #"{"shape":"cylinder","size":[10,9,10],"taper":0}"#,
    #"{"shape":"ball","size":[10,12,14]}"#, #"{"shape":"lathe","profile":[[5,0],[12,10],[4,30],[6,33]]}"#, #"{"shape":"lathe","profile":[[5,0],[12,10],[4,30],[6,33]],"open":"top","wall":0.5}"#, #"{"shape":"lathe","profile":[[6,33],[4,30],[12,10],[5,0]],"open":"top"}"#,
    #"{"shape":"lathe","profile":[[18,0],[12,22]],"open":"both","wall":0.2,"ribs":40,"ribDepth":0.5}"#, #"{"shape":"tube","path":[[0,0,0],[0,40,0],[20,50,0]],"radius":1.2}"#, #"{"shape":"tube","path":[[-20,0,0],[0,20,0],[20,0,0],[0,-20,0]],"radius":[1,2],"closed":true}"#, #"{"shape":"tube","path":[[0,0,-20],[0,30,0],[0,0,20]],"radius":3,"flat":0.3}"#,
    #"{"shape":"extrude","outline":[[0,0],[30,0],[30,10],[10,10],[10,40],[0,40]],"depth":3}"#, #"{"shape":"extrude","outline":[[0,0],[0,40],[30,40],[30,0]],"depth":3,"plane":"side","smooth":true}"#, #"{"shape":"extrude","outline":[[0,0],[40,0],[40,30],[0,30]],"depth":2,"plane":"top"}"#,
    #"{"shape":"loft","sections":[[0,20,10],[10,26,14,0,2,0.2],[30,8,8,0,4]]}"#, #"{"shape":"loft","sections":[[30,8,8],[0,20,10]]}"#, #"{"shape":"panel","size":[60,40]}"#,
  ]
  @Test(arguments: shapes) func everyShapeFacesOutwards(_ j: String) throws {
    for more in ["", #","mirror":"xz""#, #","turn":[20,30,40],"copies":3,"step":[60,0,0]"#, #","spin":72,"copies":5"#] {
      let p = try part(j.dropLast() + more + "}"); try #require(Recipe.problem(p) == nil)
      let a = asset([p]), built = FurnitureBuilder.build(a)
      var volume: Float = 0
      for m in built {
        #expect(m.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite } && m.indices.allSatisfy { Int($0) < m.positions.count })
        for t in stride(from: 0, to: m.indices.count, by: 3) {
          let (x, y, z) = (m.positions[Int(m.indices[t])], m.positions[Int(m.indices[t + 1])], m.positions[Int(m.indices[t + 2])]); volume += simd_dot(x, simd_cross(y, z)) / 6
        }
      }
      #expect(volume > 0, "\(j) \(more)")
      let all = built.flatMap(\.positions), hi = all.reduce(all[0]) { simd_max($0, $1) }
      #expect(abs(hi.y - Float(a.size.y)) < 0.001 && abs(hi.x - Float(a.size.x / 2)) < 0.001)
    }
  }
  @Test func sizesAndSurfaces() throws {
    var top = try part(#"{"shape":"box","size":[120,3,60],"at":[0,73.5,0],"rest":true}"#); top.id = "top"
    var leg = try part(#"{"shape":"cylinder","size":[4,73,4],"at":[55,36.5,25],"mirror":"xz"}"#); leg.id = "leg"
    let a = asset([top, leg]); #expect(simd_distance(a.size, Vec3(1.2, 0.75, 0.6)) < 0.002)
    let s = FurnitureBuilder.shape(a); #expect(s.boxes.count == 5 && s.surfaces.count == 1); #expect(abs(s.surfaces[0].min.y - 0.75) < 1e-4)
    var big = a; big.size = a.size * 2; #expect(abs(FurnitureBuilder.shape(big).surfaces[0].min.y - 1.5) < 1e-4)
    let saved = try JSONDecoder().decode(Asset.self, from: JSONEncoder().encode(a)); #expect(saved == a)
  }
  @Test func badPartsAreExplained() throws {
    var d = Draft()
    try d.apply(##"Here: {"name":"Stool","support":"floor","category":"seating","materials":[{"id":"wood","color":"#805030","kind":"wood"},{"id":"w2","color":"red","kind":"cheese"}],"parts":[{"id":"a","shape":"box","material":"wood","size":[30,4,30],"at":[0,45,0]},{"id":"b","shape":"blob"},{"id":"c","shape":"lathe","material":"wood"},{"id":"d","shape":"tube","material":"ghost","path":[[0,100,0],[0,120,0]],"radius":2},{"id":"e","shape":"box","size":[1e9,1,1]}]}"##)
    #expect(d.parts.map(\.id) == ["a", "d"] && d.problems.count == 6 && d.name == "Stool" && d.floating().count == 2)
    try d.apply(#"{"remove":["d"],"parts":[{"id":"a","shape":"box","material":"wood","size":[35,4,35],"at":[0,45,0]}],"done":true}"#)
    #expect(d.parts.count == 1 && d.parts[0].size?.x == 35 && d.done && d.name == "Stool" && d.problems.isEmpty)
    #expect(throws: ClaudeError.self) { try d.apply("Sorry, I cannot see it.") }; #expect(d.parts.count == 1)
  }
  @Test func readsAnswersAsTheyArrive() {
    let t = ##"{"look":"a \"nice\" {thing}","materials":[{"id":"m","color":"#112233"}],"parts":[{"id":"one","shape":"ball","size":[1,2,3]},{"id":"two","sha"##
    #expect((Draft.partial(t)?["parts"] as? [[String: Any]])?.count == 1); #expect(Draft.partial(String(t.prefix(60))) == nil)
  }
}

/// Stands in for Claude Code: answers each line it is sent with the next prepared answer.
@MainActor @Suite(.serialized) struct MakerTests {
  private func tool(_ body: String) throws -> URL {
    let u = FileManager.default.temporaryDirectory.appending(path: "fake-claude-\(UUID().uuidString)"); try Data("#!/bin/zsh\n\(body)\n".utf8).write(to: u)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path); return u
  }
  private func answer(_ s: String) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: ["type": "result", "subtype": "success", "is_error": false, "result": s]), as: UTF8.self) }
  private var photo: CGImage { let c = Pictures.canvas(900, 900)!; c.setFillColor(CGColor(red: 0.5, green: 0.2, blue: 0.1, alpha: 1)); c.fill(CGRect(x: 200, y: 100, width: 500, height: 700)); return c.makeImage()! }
  private let draw: Maker.Portrait = { await Snapshots.portrait($0, vault: $1, yaw: $2, pitch: $3, pixels: $4, clear: $5) }
  private func finish(_ m: Maker) async throws { for _ in 0..<600 where m.phase == .working { try await Task.sleep(for: .milliseconds(50)) } }

  @Test func makesChecksAndChanges() async throws {
    let first = try answer(##"{"name":"Box","category":"storage","support":"floor","views":[{"photo":1,"yaw":20,"pitch":10}],"materials":[{"id":"m","name":"Paint","color":"#804020","kind":"paint"},{"id":"pic","name":"Label","color":"#FFFFFF","kind":"paper","photo":{"photo":1,"corners":[[0.3,0.3],[0.6,0.3],[0.6,0.6],[0.3,0.6]]}}],"parts":[{"id":"a","shape":"box","material":"m","size":[50,70,40],"at":[0,35,0]},{"id":"l","shape":"panel","material":"pic","size":[20,20],"at":[0,40,20.2]}]}"##)
    let second = try answer(##"{"parts":[{"id":"a","shape":"box","material":"m","size":[50,80,40],"at":[0,40,0]}],"note":"Taller."}"##), third = try answer(##"{"done":true}"##), fourth = try answer(##"{"materials":[{"id":"m","color":"#204080"}],"note":"Now blue."}"##)
    let m = Maker(); m.add(photo); m.measured.y = 1.6; m.care = .careful
    m.tool = try tool([first, second, third, fourth].map { "read -r line; print -r -- '\($0)'" }.joined(separator: "\n"))
    m.make(draw); #expect(m.phase == .working); try await finish(m)
    #expect(m.phase == .ready && m.versions.count == 2 && m.note == "Taller.")
    let a = try #require(m.current?.asset); #expect(abs(a.size.y - 1.6) < 1e-6 && abs(a.size.x - 1.0) < 0.001); #expect(m.current?.picture != nil)
    let image = try #require(a.finishes["pic"]?.image); #expect(m.vault.data(image) != nil && a.files == [image])
    m.change("make it blue", draw); try await finish(m)
    #expect(m.versions.count == 3 && m.current?.asset.finishes["m"]?.color == RGB("#204080") && m.current?.asset.finishes["pic"]?.image == image); m.reset(); #expect(m.phase == .empty)
  }
  @Test func saysWhatWentWrong() async throws {
    let m = Maker(); m.add(photo)
    m.tool = try tool(#"read -r line; print -r -- '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}'"#)
    m.make(draw); try await finish(m); #expect(m.phase == .failed(ClaudeError.signedOut.localizedDescription))
    m.tool = try tool("exit 1"); m.make(draw); try await finish(m); if case .failed = m.phase {} else { Issue.record("should fail") }
    m.tool = try tool("sleep 60"); m.make(draw); try await Task.sleep(for: .milliseconds(400)); m.stop(); #expect(m.phase == .empty)
  }
  /// A one-triangle-pair shape file as Blender's helper writes it.
  private func meshFile(_ w: Float = 0.5) -> Data {
    let p: [Float] = [-w, 0, -0.2, w, 0, -0.2, w, 0.8, 0.2, -w, 0.8, 0.2], n: [Float] = [0, 0.4, 1, 0, 0.4, 1, 0, 0.4, 1, 0, 0.4, 1], i: [UInt32] = [0, 1, 2, 0, 2, 3]
    let head = Data("{\"size\":[\(w * 2),0.8,0.4],\"groups\":[{\"material\":\"Seat leather\",\"kind\":\"leather\",\"color\":\"#7A4A28\",\"vertices\":4,\"triangles\":2}],\"boxes\":[[\(-w),0,-0.2,\(w),0.8,0.2]],\"tops\":[[\(-w),0,-0.2,\(w),0.8,0.2]]}".utf8)
    var d = Data("NKM1".utf8); withUnsafeBytes(of: UInt32(head.count)) { d.append(contentsOf: $0) }; d.append(head)
    p.withUnsafeBytes { d.append(contentsOf: $0) }; n.withUnsafeBytes { d.append(contentsOf: $0) }; i.withUnsafeBytes { d.append(contentsOf: $0) }
    return d
  }
  @Test func readsShapesFromBlender() throws {
    let d = meshFile(), info = try #require(RecipeBuilder.meshInfo(d)); #expect(info.triangles == 2 && info.materials.first?.kind == "leather")
    #expect(RecipeBuilder.meshInfo(d.prefix(d.count - 5)) == nil && RecipeBuilder.meshInfo(Data("NKM1 nonsense".utf8)) == nil)
    let v = FileVault(directory: FileManager.default.temporaryDirectory.appending(path: "nook-mesh-test-\(UUID().uuidString)")), f = try v.add(d, ext: "nookmesh")
    let r = Recipe(titles: ["Seat leather": "Seat leather"], mesh: f, script: "x"), a = Asset(name: "x", category: .seating, source: .recipe(r), size: [2, 0.8, 0.4])
    #expect(a.files == [f]); #expect(abs(RecipeBuilder.size(r).x - 1) < 1e-5)
    let parts = FurnitureBuilder.build(a); #expect(parts.count == 1 && parts[0].channel == "Seat leather" && parts[0].indices.count == 6 && parts[0].uvs.count == 4)
    #expect(abs((parts[0].positions.map(\.x).max() ?? 0) - 1) < 1e-4); #expect(FurnitureBuilder.shape(a).surfaces.count == 1)
    let back = try JSONDecoder().decode(Asset.self, from: JSONEncoder().encode(a)); #expect(back.recipe == r)
  }
  @Test func sculptsRepairsAndChanges() async throws {
    let mesh = FileManager.default.temporaryDirectory.appending(path: "fake-mesh-\(UUID().uuidString)"), wide = FileManager.default.temporaryDirectory.appending(path: "fake-wide-\(UUID().uuidString)")
    try meshFile().write(to: mesh); try meshFile(0.7).write(to: wide)
    func say(_ json: String, _ code: String?) throws -> String { try answer("```json\n\(json)\n```\n" + (code.map { "```python\n\($0)\n```" } ?? "")) }
    let answers = [try say(#"{"name":"Club chair","category":"seating","support":"floor","views":[{"photo":1,"yaw":20,"pitch":10}],"note":"Built."}"#, "from nook import *\nBROKEN\nfinish()"),
                   try say(#"{"note":"Fixed."}"#, "from nook import *\nfinish()"), try say(#"{"done":true,"note":"Done."}"#, nil), try say(#"{"note":"Wider."}"#, "from nook import *\nWIDE = 1\nfinish()"),
                   try say(#"{"note":"A hair narrower."}"#, "from nook import *\nWIDE = 0.999\nfinish()"), try say(#"{"note":"Really narrower."}"#, "from nook import *\nfinish()")]
    let m = Maker(); m.add(photo); m.care = .detailed
    m.tool = try tool(answers.map { "read -r line; print -r -- '\($0)'" }.joined(separator: "\n"))
    m.blender = try tool("f=\"${@[-1]}\"; if grep -q BROKEN \"$f\"; then print 'Traceback (most recent call last):\nNameError: name BROKEN is not defined'; exit 1; fi\nif grep -q WIDE \"$f\"; then cp \(wide.path) \"$NOOK_OUT/model.nookmesh\"; else cp \(mesh.path) \"$NOOK_OUT/model.nookmesh\"; fi; print '{}' > \"$NOOK_OUT/report.json\"; print NOOK_DONE")
    m.make(draw); try await finish(m)
    #expect(m.phase == .ready && m.versions.count == 1 && m.note == "Done.")
    let a = try #require(m.current?.asset); #expect(a.name == "Club chair" && a.finishes["Seat leather"]?.kind == .leather && a.recipe?.script?.contains("BROKEN") == false && abs(a.size.x - 1) < 1e-4)
    let file = try #require(a.recipe?.mesh); #expect(m.vault.data(file) != nil); #expect(m.current?.picture != nil)
    m.change("wider", draw); try await finish(m)
    #expect(m.versions.count == 2 && abs((m.current?.asset.size.x ?? 0) - 1.4) < 1e-4 && m.note == "Wider.")
    // A change that cannot be seen is sent back once.
    m.change("narrower", draw); try await finish(m)
    #expect(m.versions.count == 3 && abs((m.current?.asset.size.x ?? 0) - 1) < 1e-4 && m.note == "Really narrower.")
    let again = Maker(); again.reopen(try #require(m.current?.asset), files: m.vault); let kept = try #require(again.current?.asset.recipe?.mesh); #expect(again.phase == .ready && again.vault.data(kept) != nil)
    let none = Maker(); none.add(photo); none.care = .detailed; none.tool = m.tool; none.blender = URL(filePath: "/nowhere/blender")
    none.tool = try tool("read -r line; print -r -- '\(answers[1])'"); none.make(draw); try await finish(none); if case .failed = none.phase {} else { Issue.record("should fail without Blender") }
  }
  /// The user's own Blender, when there is one: the helper file works there, and the box around it holds.
  @Test(.enabled(if: Blender.find() != nil), .timeLimit(.minutes(3))) func realBlenderBuildsBoxedIn() async throws {
    let b = try #require(Blender.find())
    let built = try await Blender.run("from nook import *\nm = material('Oak', '#A07040', 'wood')\nrest(box('top', (1.2, 0.6, 0.04), (0, 0, 0.72), m))\nmirror(cylinder('leg', 0.025, 0.7, (0.5, 0.22, 0.35), m), 'XY')\ntube('rail', [(-0.5, 0.22, 0.2), (0, 0.25, 0.22), (0.5, 0.22, 0.2)], 0.01, m)\nlathe('vase', [(0.03, 0), (0.06, 0.05), (0.02, 0.15)], material('Glaze', '#204080', 'ceramic'), at=(0, 0, 0.74), wall=0.004)\nsoft('pad', (0.3, 0.3, 0.05), (0.3, 0, 0.765), material('Pad', '#808080', 'velvet'), puff=0.01)\nextrude('fin', [(0, 0), (0.1, 0), (0, 0.1)], 0.02, m, at=(-0.4, 0, 0.74))\ncopies(ball('knob', (0.03, 0.03, 0.03), (-0.2, -0.2, 0.755), m), 3, step=(0.1, 0, 0))\nfinish()", tool: b)
    let info = try #require(RecipeBuilder.meshInfo(built.mesh)); #expect(info.materials.map(\.name).sorted() == ["Glaze", "Oak", "Pad"] && info.triangles > 500 && abs(info.size.x - 1.2) < 0.02 && built.report.contains("\"warnings\": []"))
    // An editable file comes out, and what is saved in it comes back.
    let kept = try await Blender.run("from nook import *\nbox('block', (0.4, 0.3, 0.2), (0, 0, 0.1), material('Red paint', '#C03020', 'paint'))\nfinish()", tool: b, save: true)
    let back = try await Blender.run("import bpy\nbpy.data.objects['block'].scale = (2, 1, 1)\nbpy.data.materials['Red paint'].node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0, 0, 1, 1)\nimport nook\nnook.finish()", tool: b, blend: try #require(kept.blend))
    let edited = try #require(RecipeBuilder.meshInfo(back.mesh)); #expect(abs(edited.size.x - 0.8) < 0.01 && edited.materials.first?.color == "#0000FF" && edited.materials.first?.name == "Red paint")
    // The whole round trip for an item made of simple parts.
    let dir = FileManager.default.temporaryDirectory.appending(path: "nook-home-\(UUID().uuidString)")
    let m = Maker(); m.add(photo); m.care = .quick; m.blendFolder = dir
    m.tool = try tool(["read -r line; print -r -- '\(try answer(##"{"name":"Box","materials":[{"id":"m","name":"Paint","color":"#804020","kind":"wood"}],"parts":[{"id":"a","shape":"box","material":"m","size":[50,70,40],"at":[0,35,0]}]}"##))'", "read -r line; print -r -- '\(try answer(##"{"done":true}"##))'"].joined(separator: "\n"))
    m.make(draw); try await finish(m); #expect(m.phase == .ready && !m.editedByHand)
    let file = try await m.blendFile(); #expect(file.path.hasPrefix(dir.path) && m.handFile == file)
    m.bringBack(draw); try await finish(m)
    let hand = try #require(m.current?.asset); #expect(m.versions.count == 2 && m.editedByHand && hand.finishes["Paint"]?.kind == .wood && abs(hand.size.x - 0.5) < 0.005 && abs(hand.size.y - 0.7) < 0.005)
    m.change("taller", draw); #expect(m.phase == .ready) // Claude cannot continue from a hand edit
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    for bad in ["import os\nos.listdir('\(home)/Documents')", "open('\(home)/nook-should-not-exist.txt', 'w').write('x')", "import socket\nsocket.create_connection(('1.1.1.1', 443), timeout=3)", "import subprocess\nsubprocess.run(['/usr/bin/curl', '-m', '3', 'https://example.com'], check=True)", "x = 1"] {
      do { _ = try await Blender.run(bad, tool: b); Issue.record("should have been refused: \(bad)") } catch let e as BlenderError { if case .script = e {} else { Issue.record("\(e)") } }
    }
    #expect(!FileManager.default.fileExists(atPath: "\(home)/nook-should-not-exist.txt"))
  }
  @Test func everyKindAsksForSensibleMeasurements() {
    for k in ObjectKind.allCases {
      let f = k.fields; #expect(!f.isEmpty && Set(f.map(\.key)).count == f.count && Set(f.map(\.label)).count == f.count, "\(k)")
      #expect(f.compactMap(\.axis).count == Set(f.compactMap(\.axis)).count && f.contains { $0.axis != nil }, "\(k)")
    }
    let m = Maker(); m.measured = [1, 2, 3]; m.kind = .rug; #expect(m.measured == [1, 0, 3]); m.kind = .shelf; m.extra["number of shelves"] = 4; m.kind = .desk; #expect(m.extra.isEmpty)
  }
  @Test func childGetsNoSecretsAndNoTools() throws {
    let e = ClaudeSession.environment(URL(filePath: "/x/bin/claude")); #expect(e["ANTHROPIC_API_KEY"] == nil && e["CLAUDECODE"] == nil && e["HOME"] != nil && e["PATH"]!.hasPrefix("/x/bin:"))
  }
  /// Prints how different the shape files in a folder look from one to the next, oldest first: NOOK_DIFF=folder
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_DIFF"] != nil)) func differences() async throws {
    let dir = URL(filePath: ProcessInfo.processInfo.environment["NOOK_DIFF"]!), v = FileVault(directory: dir)
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]).filter { $0.pathExtension == "nookmesh" }
      .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    var last: [CGImage] = []
    for f in files {
      let r = Recipe(mesh: f.lastPathComponent), a = Asset(name: "x", category: .decor, source: .recipe(r), size: RecipeBuilder.size(r)); var now: [CGImage] = []
      for (y, p) in [(35.0, 18.0), (-120.0, 10.0), (0.0, 70.0)] { if let i = await draw(a, v, y, p, 520, false) { now.append(i) } }
      print("DIFF \(f.lastPathComponent.prefix(8)) \(zip(last, now).map { String(format: "%.4f", Pictures.difference($0, $1)) })"); last = now
    }
  }
  /// Reopens a saved item and asks the real Claude for a change: NOOK_ASSET=asset.json NOOK_FILES=vault-folder NOOK_WISH="..." NOOK_MAKE_OUT=dir
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_WISH"] != nil), .timeLimit(.minutes(20))) func realChange() async throws {
    let env = ProcessInfo.processInfo.environment, out = URL(filePath: env["NOOK_MAKE_OUT"]!)
    let a = try JSONDecoder().decode(Asset.self, from: Data(contentsOf: URL(filePath: env["NOOK_ASSET"]!)))
    let m = Maker(); m.reopen(a, files: FileVault(directory: URL(filePath: env["NOOK_FILES"]!)))
    let began = Date(); m.change(env["NOOK_WISH"]!, draw); var said = ""
    while m.phase == .working { if m.step != said { said = m.step; print("STEP \(Int(Date().timeIntervalSince(began))) \(said)") }; try await Task.sleep(for: .milliseconds(200)) }
    print("END \(m.phase) \(Int(Date().timeIntervalSince(began))) s, \(m.versions.count) versions. \(m.note)")
    var rows: [[(String, CGImage)]] = []
    for (y, p) in [(35.0, 18.0), (-120.0, 10.0)] { var row: [(String, CGImage)] = []; for (k, v) in m.versions.enumerated() { if let i = await draw(v.asset, m.vault, y, p, 700, false) { row.append((k == 0 ? "before" : "after", i)) } }; rows.append(row) }
    if let i = Pictures.sheet(rows), let d = Pictures.jpeg(i, pixels: 2400) { try d.write(to: out.appending(path: "change.jpg")) }
    if let s = m.current?.asset.recipe?.script { try Data(s.utf8).write(to: out.appending(path: "change.py")) }
  }
  /// Real photos and the real Claude. Uses the user's plan, so it only runs when asked: NOOK_MAKE=name=a.jpg,b.jpg
  /// Builds an item from a Blender script written by hand: NOOK_SCRIPT=file.py NOOK_NAME="..." NOOK_MAKE_OUT=dir (asset.json, files/, sheet.jpg)
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_SCRIPT"] != nil), .timeLimit(.minutes(5))) func fromScript() async throws {
    let env = ProcessInfo.processInfo.environment, out = URL(filePath: env["NOOK_MAKE_OUT"]!)
    let script = try String(contentsOf: URL(filePath: env["NOOK_SCRIPT"]!), encoding: .utf8), tool = try #require(Blender.find())
    let built = try await Blender.run(script, tool: tool), info = try #require(RecipeBuilder.meshInfo(built.mesh))
    let vault = FileVault(directory: out.appending(path: "files")), mesh = try vault.add(built.mesh, ext: "nookmesh")
    let r = Recipe(parts: [], titles: Dictionary(info.materials.map { ($0.name, $0.name) }, uniquingKeysWith: { $1 }), mesh: mesh, script: script), size = RecipeBuilder.size(r)
    var finishes: [String: Finish] = [:]
    for m in info.materials { finishes[m.name] = Finish(RGB(hex: m.color) ?? RGB("#B9B2A8"), MaterialKind(rawValue: m.kind) ?? .paint) }
    let a = Asset(name: env["NOOK_NAME"] ?? "My item", category: .storage, source: .recipe(r), size: size, minSize: size * 0.4, maxSize: size * 2.5, support: .floor, mountHeight: 0, backToWall: true, tags: ["from photos"], finishes: finishes)
    print("BUILT size \(size * 100) tris \(info.triangles) \(built.report)")
    var row: [(String, CGImage)] = []
    for (t, y, p) in [("3/4", 35.0, 15.0), ("side", 90, 0), ("front", 0, 5), ("back", 150, 20)] { if let i = await draw(a, vault, y, p, 900, false) { row.append((t, i)) } }
    if let i = Pictures.sheet([row]), let d = Pictures.jpeg(i, pixels: 3000) { try d.write(to: out.appending(path: "sheet.jpg")) }
    try JSONEncoder().encode(a).write(to: out.appending(path: "asset.json"))
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOOK_MAKE"] != nil), .timeLimit(.minutes(30))) func real() async throws {
    let env = ProcessInfo.processInfo.environment, s = env["NOOK_MAKE"]!.split(separator: "="), out = URL(filePath: env["NOOK_MAKE_OUT"]!)
    let m = Maker(); m.care = env["NOOK_CARE"] == "quick" ? .quick : env["NOOK_CARE"] == "detailed" ? .detailed : .careful
    for f in s[1].split(separator: ",") { m.add(try #require(ImageLoader.load(Data(contentsOf: URL(filePath: String(f))), maxPixels: 2400))) }
    let began = Date(); m.make(draw); var said = ""
    while m.phase == .working { if m.step != said { said = m.step; print("STEP \(Int(Date().timeIntervalSince(began))) \(said)") }; try await Task.sleep(for: .milliseconds(200)) }
    print("END \(m.phase) \(Int(Date().timeIntervalSince(began))) s, \(m.versions.count) versions. \(m.note) | \(m.guessed)")
    for (k, v) in m.versions.enumerated() {
      print("VERSION \(k) parts \(v.draft.parts.count) tris \(RecipeBuilder.triangles(v.draft.recipe)) size \(v.asset.size * 100) problems \(v.draft.problems) floating \(v.draft.floating()) views \(v.draft.views)")
      var row: [(String, CGImage)] = m.photos.prefix(1).map { ("photo", $0) }
      let view = v.draft.views.first
      for (t, y, p) in [("matched", view?.yaw ?? 0, view?.pitch ?? 0), ("3/4", 35.0, 20.0), ("other", -50, 15), ("back", 180, 15)] { if let i = await draw(v.asset, m.vault, y, p, 900, false) { row.append((t, i)) } }
      if let i = Pictures.sheet([row]), let d = Pictures.jpeg(i, pixels: 3000) { try d.write(to: out.appending(path: "\(s[0])-\(k).jpg")) }
      try JSONEncoder().encode(v.asset).write(to: out.appending(path: "\(s[0])-\(k).json"))
    }
  }
}
