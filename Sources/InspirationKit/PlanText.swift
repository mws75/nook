import CoreGraphics
import DesignCore
import Foundation
import Vision

/// Printed words and sizes on a plan.
enum PlanText {
  struct Line: Sendable { var text: String, box: CGRect }

  /// Boxes are in pixels from the top left.
  static func read(_ image: CGImage) async -> [Line] {
    var request = RecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    guard let found = try? await request.perform(on: image) else { return [] }
    let size = CGSize(width: image.width, height: image.height)
    return found.compactMap { o in
      guard let best = o.topCandidates(1).first, best.confidence > 0.25 else { return nil }
      return Line(text: best.string, box: o.boundingBox.toImageCoordinates(size, origin: .upperLeft))
    }
  }

  static func kind(_ text: String) -> RoomKind? {
    let words = text.lowercased().split { !$0.isLetter }.map(String.init), joined = words.joined(separator: " ")
    let rules: [(RoomKind, [String], [String])] = [
      // (kind, parts of words, whole words)
      (.bathroom, ["bath", "ensuite", "en suite", "toilet", "shower", "washroom", "restroom", "powder"], ["wc", "bth"]),
      (.closet, ["closet", "wardrobe", "storage", "pantry", "laundry", "utility", "cupboard", "walk in"], ["wic", "clo", "cl", "store", "linen"]),
      (.bedroom, ["bedroom", "master", "guest room", "nursery"], ["bed", "br", "bdrm", "mbr", "primary"]),
      (.kitchen, ["kitchen"], ["kit", "kitch"]),
      (.dining, ["dining"], ["din"]),
      (.office, ["office", "study", "library", "workspace"], ["den"]),
      (.living, ["living", "lounge", "family room", "sitting", "great room", "reception", "studio"], ["lr", "salon"]),
      (.hallway, ["hallway", "corridor", "entry", "entrance", "foyer", "landing", "vestibule"], ["hall"])]
    return rules.first { r in r.1.contains { joined.contains($0) } || r.2.contains { words.contains($0) } }?.0
  }

  /// A room name, tidied, or nil for sizes, codes and stray marks.
  static func roomName(_ text: String) -> String? {
    var s = normalised(text)
    if let r = s.range(of: #"[0-9(]"#, options: .regularExpression), s.distance(from: s.startIndex, to: r.lowerBound) >= 2 {
      // "Bedroom 2" keeps its number; "Kitchen 3.2 x 4.1" loses its size.
      let tail = s[r.lowerBound...]
      if tail.count > 1 { s = String(s[..<r.lowerBound]) }
    }
    s = s.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    let letters = s.filter(\.isLetter).count
    guard letters >= 2, s.count <= 30, Double(letters) > 0.6 * Double(s.count), kind(s) != nil || letters >= 4 else { return nil }
    return s == s.uppercased() && letters > 3 ? s.capitalized : s
  }

  /// `A x B` in metres: metres, centimetres, millimetres, or feet and inches.
  static func dimensions(_ text: String) -> (Double, Double)? {
    let parts = normalised(text).split(separator: "x", omittingEmptySubsequences: false).map(String.init)
    for i in parts.indices.dropLast() {
      let unit = tailUnit(parts[i + 1]), (l, r) = (trailing(parts[i]), leading(parts[i + 1]))
      if let a = length(restoringFoot(l, beside: r), unit), let b = length(restoringFoot(r, beside: l), unit), (0.5...40).contains(a), (0.5...40).contains(b) { return (a, b) }
    }
    return nil
  }

  /// Text recognition returns look-alike letters and several kinds of quote mark.
  private static func normalised(_ s: String) -> String {
    var t = s
    for (a, b) in [("×", "x"), ("х", "x"), ("Х", "x"), ("✕", "x"), ("*", "x"), ("’", "'"), ("‘", "'"), ("′", "'"), ("`", "'"), ("´", "'"), ("”", "\""), ("“", "\""), ("″", "\""), ("''", "\"")] {
      t = t.replacingOccurrences(of: a, with: b)
    }
    // "X" is a separator only beside a number.
    return t.replacingOccurrences(of: #"(?<=[0-9'"mt. ])\s*[xX]\s*(?=[0-9])"#, with: "x", options: .regularExpression)
      .replacingOccurrences(of: #"(?<=[0-9]),(?=[0-9])"#, with: ".", options: .regularExpression)
  }
  private static let number = #"[0-9]+(?:\.[0-9]+)?\s*(?:(?:'|ft\.?)\s*-?\s*(?:[0-9]+(?:\.[0-9]+)?(?:\s+[0-9]/[0-9])?\s*(?:"|in\.?)?)?|"|mm|cm|m)?"#
  private static func trailing(_ s: String) -> String { s.range(of: number + #"\s*$"#, options: .regularExpression).map { String(s[$0]) } ?? "" }
  private static func leading(_ s: String) -> String { s.range(of: #"^\s*"# + number, options: .regularExpression).map { String(s[$0]) } ?? "" }
  private static func tailUnit(_ s: String) -> String? { ["mm", "cm", "m"].first { leading(s).lowercased().trimmingCharacters(in: .whitespaces).hasSuffix($0) } }

  /// Text recognition often drops the foot mark: 10'7" comes back as 107". Only believed when the other side has one.
  private static func restoringFoot(_ s: String, beside other: String) -> String {
    let d = s.filter(\.isNumber)
    guard other.contains("'"), !s.contains("'"), s.contains("\""), (3...4).contains(d.count), !s.contains(".") else { return s }
    let inches = d.count == 4 || ["10", "11"].contains(d.suffix(2)) ? 2 : 1
    return "\(d.dropLast(inches))'\(d.suffix(inches))\""
  }

  private static func length(_ text: String, _ unit: String?) -> Double? {
    var s = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !s.isEmpty else { return nil }
    if s.contains(where: { "'\"fmi".contains($0) }) {
      s = s.replacingOccurrences(of: "'-", with: "'").replacingOccurrences(of: "ft.", with: "ft").replacingOccurrences(of: "in.", with: "in")
      return Length.parse(s, bare: .metres)
    }
    guard let v = Double(s) else { return nil }
    switch unit {
    case "mm": return v / 1000
    case "cm": return v / 100
    case "m": return v
    default: break
    }
    if s.contains(".") { return v < 20 ? v : nil }
    // Bare whole numbers: 3850 is millimetres and 385 centimetres. Smaller ones could be feet or metres.
    return v >= 1000 ? v / 1000 : v >= 100 ? v / 100 : nil
  }

  /// Metres per pixel, only when at least three printed lengths from two rooms agree within 2%.
  /// One of those rooms must agree on both sides, so one misread size repeated across rooms is not enough.
  static func scale(_ sizes: [(printed: (Double, Double), pixels: (Double, Double))]) -> Double? {
    let votes = sizes.enumerated().flatMap { i, s -> [(Int, Double)] in
      let straight = (s.printed.0 / s.pixels.0, s.printed.1 / s.pixels.1), swapped = (s.printed.1 / s.pixels.0, s.printed.0 / s.pixels.1)
      let best = abs(log(straight.0 / straight.1)) <= abs(log(swapped.0 / swapped.1)) ? straight : swapped
      return [(i, best.0), (i, best.1)]
    }
    let groups = votes.map { v in votes.filter { abs($0.1 / v.1 - 1) < 0.02 } }
    guard let best = groups.max(by: { $0.count < $1.count }), best.count >= 3, Set(best.map(\.0)).count >= 2, Set(best.map(\.0)).count < best.count, best.count * 2 >= votes.count else { return nil }
    return best.map(\.1).sorted()[best.count / 2]
  }
}
