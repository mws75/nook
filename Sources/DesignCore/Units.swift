import Foundation

public enum UnitSystem: String, Codable, Sendable, CaseIterable { case imperial, metric }

/// What a number typed without a unit means.
public enum BareUnit: Sendable { case feet, inches, metres, centimetres }

public enum Length {
  public static let inch = 0.0254, foot = 0.3048

  /// `12' 6"` (nearest half inch) or `3.81 m` / `85 cm`.
  public static func format(_ m: Double, _ units: UnitSystem) -> String {
    let sign = m < 0 ? "-" : "", v = abs(m)
    switch units {
    case .metric:
      return v < 1 ? "\(sign)\(trim(v * 100, 1)) cm" : "\(sign)\(trim(v, 2)) m"
    case .imperial:
      let half = (v / inch * 2).rounded()
      let feet = Int(half / 24), inches = (half - Double(feet) * 24) / 2
      let i = trim(inches, 1)
      if feet == 0 { return "\(sign)\(i)\"" }
      return inches == 0 ? "\(sign)\(feet)'" : "\(sign)\(feet)' \(i)\""
    }
  }
  public static func formatArea(_ m2: Double, _ units: UnitSystem) -> String {
    units == .metric ? "\(trim(m2, 1)) m²" : "\(Int((m2 / (foot * foot)).rounded())) sq ft"
  }
  static func trim(_ v: Double, _ places: Int) -> String {
    var s = String(format: "%.\(places)f", v)
    if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
    return s
  }

  /// Accepts `12'6"`, `12 ft 6 in`, `6' 2 1/2"`, `84"`, `3.8 m`, `385 cm`, `3850mm`, and bare numbers. Returns metres, or nil.
  public static func parse(_ text: String, bare: BareUnit) -> Double? {
    var s = text.lowercased().replacingOccurrences(of: ",", with: ".")
    for (a, b) in [("’", "'"), ("′", "'"), ("”", "\""), ("“", "\""), ("″", "\""), ("''", "\""),
                   ("feet", "'"), ("foot", "'"), ("ft", "'"), ("inches", "\""), ("inch", "\""), ("in", "\""),
                   ("centimetres", "cm"), ("centimeters", "cm"), ("metres", "m"), ("meters", "m")] {
      s = s.replacingOccurrences(of: a, with: b)
    }
    s = s.trimmingCharacters(in: .whitespaces)
    guard !s.isEmpty else { return nil }
    for (suffix, scale) in [("mm", 0.001), ("cm", 0.01), ("m", 1.0)] where s.hasSuffix(suffix) {
      return number(String(s.dropLast(suffix.count))).map { $0 * scale }
    }
    if let q = s.firstIndex(of: "'") {
      guard let f = number(String(s[..<q])) else { return nil }
      var rest = s[s.index(after: q)...].trimmingCharacters(in: .whitespaces)
      if rest.hasSuffix("\"") { rest.removeLast() }
      if rest.isEmpty { return f * foot }
      return number(rest).map { f * foot + $0 * inch }
    }
    if s.hasSuffix("\"") { return number(String(s.dropLast())).map { $0 * inch } }
    let scale = switch bare { case .feet: foot; case .inches: inch; case .metres: 1.0; case .centimetres: 0.01 }
    return number(s).map { $0 * scale }
  }
  /// `6`, `6.5`, `1/2`, `6 1/2`. Non-negative and finite only.
  static func number(_ s: String) -> Double? {
    let parts = s.split(whereSeparator: { $0 == " " || $0 == "-" })
    guard (1...2).contains(parts.count), !s.hasPrefix("-") else { return nil }
    var total = 0.0
    for (i, p) in parts.enumerated() {
      let f = p.split(separator: "/", omittingEmptySubsequences: false)
      if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b != 0 { total += a / b }
      else if f.count == 1, i == 0, let v = Double(p) { total += v }
      else { return nil }
    }
    return total.isFinite && total >= 0 ? total : nil
  }
}
