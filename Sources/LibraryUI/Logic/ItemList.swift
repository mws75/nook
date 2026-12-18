import DesignCore
import Foundation

/// Shopping list: identical items are counted together.
struct ItemList {
  struct Row: Identifiable {
    var id: UUID { items[0] }
    var items: [UUID], name: String, size: Vec3, rooms: [String], price: Double?, link: String?, notes: String
    var count: Int { items.count }
    var total: Double? { price.map { $0 * Double(count) } }
  }
  var rows: [Row]
  var count: Int { rows.reduce(0) { $0 + $1.count } }
  var total: Double { rows.reduce(0) { $0 + ($1.total ?? 0) } }
  var unpriced: Int { rows.reduce(0) { $0 + ($1.price == nil ? $1.count : 0) } }

  init(_ design: Design, _ plan: FloorPlan, room: UUID? = nil) {
    struct Key: Hashable { var name: String, size: SIMD3<Int>, price: Double?, link: String?, notes: String }
    var found: [Key: Row] = [:]
    for i in RoomFacts.items(in: room, design, plan) {
      let a = i.asset, mm = (a.size * 1000).rounded(.toNearestOrAwayFromZero)
      let key = Key(name: a.name, size: SIMD3(Int(mm.x), Int(mm.y), Int(mm.z)), price: a.price, link: a.link, notes: a.notes)
      let place = plan.room(at: i.position)?.name ?? "Outside"
      if found[key] != nil {
        found[key]?.items.append(i.id)
        if found[key]?.rooms.contains(place) == false { found[key]?.rooms.append(place) }
      } else { found[key] = Row(items: [i.id], name: a.name, size: a.size, rooms: [place], price: a.price, link: a.link, notes: a.notes) }
    }
    rows = found.values.sorted { ($0.rooms[0], $0.name, $0.id.uuidString) < ($1.rooms[0], $1.name, $1.id.uuidString) }
  }

  /// UTF-8 with a byte-order mark so spreadsheets show inch and accent marks correctly.
  func csv(_ units: UnitSystem) -> String {
    var lines = [["Item", "Quantity", "Room", "Width", "Depth", "Height", "Price each", "Total", "Link", "Notes"]]
    for r in rows {
      lines.append([r.name, "\(r.count)", r.rooms.joined(separator: "; "), Length.format(r.size.x, units), Length.format(r.size.z, units), Length.format(r.size.y, units),
                    r.price.map(Self.money) ?? "", r.total.map(Self.money) ?? "", r.link ?? "", r.notes])
    }
    lines.append(["Total", "\(count)", "", "", "", "", "", Self.money(total), "", unpriced > 0 ? "\(unpriced) without a price" : ""])
    return "\u{FEFF}" + lines.map { $0.map(Self.field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
  }
  static func money(_ v: Double) -> String { String(format: "%.2f", v) }
  static func field(_ s: String) -> String {
    // A leading = + - @ would run as a formula in a spreadsheet.
    let t = s.first.map { "=+-@".contains($0) } == true ? "'" + s : s
    return t.contains(where: { "\",\r\n".contains($0) || $0.isNewline }) ? "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : t
  }
  /// Accepts "1,299.50", "$40" and "40"; the last separator is the decimal point when two digits follow it.
  static func parsePrice(_ text: String) -> Double? {
    var s = text.filter { $0.isNumber || $0 == "." || $0 == "," }
    if let i = s.lastIndex(where: { $0 == "." || $0 == "," }) {
      let tail = s[s.index(after: i)...], head = s[..<i].filter(\.isNumber)
      s = tail.count == 3 ? head + tail : head + "." + tail
    }
    guard let v = Double(s), v.isFinite, v >= 0 else { return nil }
    return v
  }
  static func web(_ link: String?) -> URL? {
    guard let t = link?.trimmingCharacters(in: .whitespaces), !t.isEmpty, let u = URL(string: t.contains("://") ? t : "https://" + t),
          ["http", "https"].contains(u.scheme?.lowercased()), u.host()?.contains(".") == true else { return nil }
    return u
  }
}
