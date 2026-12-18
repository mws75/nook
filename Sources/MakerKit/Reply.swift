import DesignCore
import Foundation
import GeometryKit

/// A material as Claude described it. `photo` takes its pattern or picture from one of the user's photos.
struct MaterialDraft: Equatable, Sendable {
  struct Crop: Equatable, Sendable { var photo: Int, corners: [Vec2], width: Double? }
  var id: String, name: String, color: RGB, kind: MaterialKind, photo: Crop?
}
public struct PhotoView: Equatable, Sendable { public var photo: Int, yaw: Double, pitch: Double }

/// Everything known about the item being made. Each answer from Claude changes part of it.
struct Draft: Equatable, Sendable {
  var name = "", category = AssetCategory.decor, support = Support.floor, backToWall = false
  var materials: [MaterialDraft] = [], parts: [Recipe.Part] = [], views: [PhotoView] = []
  var note = "", guessed = "", done = false
  /// What could not be used from the last answer.
  var problems: [String] = []
  /// Detailed items: the Blender script, the shape it made (a file in the maker's vault) and what Blender said about it.
  var script: String?, mesh: String?, report = ""
  var recipe: Recipe { Recipe(parts: mesh == nil ? parts : [], titles: Dictionary(materials.map { ($0.id, $0.name) }, uniquingKeysWith: { $1 }), mesh: mesh, script: mesh == nil ? nil : script) }

  /// Takes in an answer made of a json block and a python block. False when there is neither a script nor "done".
  mutating func read(_ text: String) -> Bool {
    func block(_ tag: String) -> String? {
      guard let a = text.range(of: "```\(tag)"), let b = text.range(of: "```", range: a.upperBound..<text.endIndex) else { return nil }
      return String(text[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let code = block("python"), before = code == nil ? text : String(text[..<text.range(of: "```python")!.lowerBound])
    let words = block("json") ?? before
    if let a = words.firstIndex(of: "{"), let b = words.lastIndex(of: "}"), a < b, let o = try? JSONSerialization.jsonObject(with: Data(words[a...b].utf8)) as? [String: Any] { merge(o) } else { done = false }
    if let code, !code.isEmpty { script = code; return true }
    return done && mesh != nil
  }

  /// Takes in one answer. Bad parts are left out and reported; the rest still counts.
  mutating func apply(_ text: String) throws {
    guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b, let o = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any] else {
      problems = ["The answer was not one valid JSON object."]; throw ClaudeError.other("its answer could not be read.")
    }
    merge(o)
  }
  mutating func merge(_ o: [String: Any]) {
    problems = []
    func word(_ k: String) -> String? { (o[k] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
    if let n = word("name") { name = String(n.prefix(60)) }
    if let c = word("category") { if let v = AssetCategory(rawValue: c) { category = v } else { problems.append("category \"\(c)\" is unknown") } }
    if let c = word("support") { if let v = Support(rawValue: c) { support = v } else { problems.append("support \"\(c)\" is unknown") } }
    if let v = o["backToWall"] as? Bool { backToWall = v }
    note = String((word("note") ?? "").prefix(300)); if let g = word("guessed") { guessed = String(g.prefix(300)) }
    done = o["done"] as? Bool ?? false
    let seen = (o["views"] as? [[String: Any]] ?? []).compactMap { v -> PhotoView? in
      guard let n = v["photo"] as? Int, let y = number(v["yaw"]), let p = number(v["pitch"]) else { return nil }
      return PhotoView(photo: n, yaw: y, pitch: p)
    }
    if !seen.isEmpty { views = seen }
    for m in o["materials"] as? [[String: Any]] ?? [] {
      guard let id = m["id"] as? String, !id.isEmpty else { problems.append("a material has no id"); continue }
      var d = materials.first { $0.id == id } ?? MaterialDraft(id: id, name: id, color: RGB("#B9B2A8"), kind: .paint, photo: nil)
      if let n = m["name"] as? String { d.name = String(n.prefix(40)) }
      if let c = m["color"] as? String { if let v = RGB(hex: c) { d.color = v } else { problems.append("material \(id): color must look like #A1B2C3") } }
      if let k = m["kind"] as? String { if let v = MaterialKind(rawValue: k) { d.kind = v } else { problems.append("material \(id): kind \"\(k)\" is unknown") } }
      if m["photo"] is NSNull { d.photo = nil }
      if let p = m["photo"] as? [String: Any] {
        let q = (p["corners"] as? [[Any]] ?? []).compactMap { c in c.count == 2 ? number(c[0]).flatMap { x in number(c[1]).map { Vec2(min(1, max(0, x)), min(1, max(0, $0))) } } : nil }
        if let n = p["photo"] as? Int, q.count == 4 { d.photo = MaterialDraft.Crop(photo: n, corners: q, width: number(p["width"]).map { min(500, max(0.5, $0)) }) } else { problems.append("material \(id): photo needs a photo number and 4 corners") }
      }
      if let i = materials.firstIndex(where: { $0.id == id }) { materials[i] = d } else if materials.count < 12 { materials.append(d) } else { problems.append("use at most 12 materials") }
    }
    let gone = Set(o["remove"] as? [String] ?? []); parts.removeAll { gone.contains($0.id) }
    for p in o["parts"] as? [[String: Any]] ?? [] {
      let id = p["id"] as? String ?? "part \(parts.count + 1)"
      do {
        let made = try Self.part(p, id)
        if let w = Recipe.problem(made) { problems.append("part \(id): \(w)"); continue }
        if let i = parts.firstIndex(where: { $0.id == id }) { parts[i] = made } else if parts.count < Recipe.maxParts { parts.append(made) } else { problems.append("use at most \(Recipe.maxParts) parts") }
      } catch { problems.append("part \(id): \(Self.explain(error))") }
    }
    for id in Set(parts.map(\.material)).subtracting(materials.map(\.id)).sorted() { problems.append("material \"\(id)\" is used but not described") }
    let total = parts.reduce(0) { $0 + Recipe.pieces($1) }
    if total > Recipe.maxPieces { problems.append("there are \(total) pieces after copies; use at most \(Recipe.maxPieces)") }
    let used = Set(parts.map(\.material)); materials.removeAll { !used.contains($0.id) && !parts.isEmpty }
  }
  /// Fills in what may be left out and accepts a single number where a list is meant.
  static func part(_ raw: [String: Any], _ id: String) throws -> Recipe.Part {
    var p = raw; p["id"] = id
    if p["at"] == nil { p["at"] = [0, 0, 0] }; if p["material"] == nil { p["material"] = "body" }
    if let r = number(p["radius"]) { p["radius"] = [r] }; for k in ["taper", "tuft"] { if let t = number(p[k]) { p[k] = [t, t] } }
    if let s = p["size"] as? [Any], s.count == 2 { p["size"] = s + [0] }
    for (k, v) in p where v is NSNull { p[k] = nil }
    return try JSONDecoder().decode(Recipe.Part.self, from: JSONSerialization.data(withJSONObject: p))
  }
  private static func explain(_ e: any Error) -> String {
    switch e as? DecodingError {
    case .dataCorrupted(let c), .typeMismatch(_, let c), .valueNotFound(_, let c): "\(c.codingPath.map(\.stringValue).joined(separator: ".")) has the wrong form"
    case .keyNotFound(let k, _): "\(k.stringValue) is missing"
    default: "could not be read"
    }
  }

  /// Parts finished so far in an answer that is still arriving, for the live picture.
  static func partial(_ text: String) -> [String: Any]? {
    var out: [String: Any] = [:]
    for key in ["materials", "parts"] {
      guard let k = text.range(of: "\"\(key)\""), let open = text[k.upperBound...].firstIndex(of: "[") else { continue }
      var list: [[String: Any]] = [], depth = 0, start: String.Index?, quoted = false, skip = false
      scan: for i in text[text.index(after: open)...].indices {
        let c = text[i]
        if skip { skip = false; continue }
        if quoted { if c == "\\" { skip = true } else if c == "\"" { quoted = false }; continue }
        switch c {
        case "\"": quoted = true
        case "{": if depth == 0 { start = i }; depth += 1
        case "}": depth -= 1; if depth == 0, let s = start, let o = try? JSONSerialization.jsonObject(with: Data(text[s...i].utf8)) as? [String: Any] { list.append(o) }
        case "]" where depth == 0: break scan
        default: break
        }
      }
      if !list.isEmpty { out[key] = list }
    }
    return out["parts"] == nil ? nil : out
  }

  /// Parts that touch nothing else, with the gap in centimetres. Boxes are used, so only clear gaps are found.
  func floating() -> [String] {
    let b = parts.compactMap { p in RecipeBuilder.extent(p).map { (p.id, $0.lo, $0.hi, Recipe.pieces(p)) } }
    guard b.count > 1 else { return [] }
    return b.compactMap { a in
      let near = b.filter { $0.0 != a.0 }.map { o -> Double in let g = pointwiseMax(pointwiseMax(a.1 - o.2, o.1 - a.2), .zero); return (g * g).sum().squareRoot() }.min() ?? 0
      return near > 0.3 ? "\(a.0) is \(String(format: "%.1f", near)) cm from the nearest part" : nil
    }
  }
}
func number(_ v: Any?) -> Double? { (v as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue } }
