import CoreGraphics
import DesignCore
import Foundation
import FoundationModels
import Vision

/// Guesses a decorating style from what is in the pictures and how they are coloured. Always a suggestion: the user can change it.
public enum StyleTagger {
  /// Nil only when there are no pictures and no colours.
  public static func guess(_ images: [CGImage], palette: Palette) async -> StyleGuess? {
    guard !images.isEmpty || !palette.swatches.isEmpty else { return nil }
    let tags = await objects(in: images), ranked = StyleRules.rank(palette, tags: tags)
    guard let first = ranked.first, let last = ranked.last else { return nil }
    let shown = tags.prefix(8).map(\.name), colours = StyleRules.describe(palette)
    let things = StyleRules.telling(tags, for: first.style)
    let reason = "The board has \(colours)" + (things.isEmpty ? "." : ", and shows \(things.formatted(.list(type: .and))).")
    let lead = first.score - (ranked.dropFirst().first?.score ?? last.score)
    let rule = StyleGuess(style: first.style, confidence: min(0.75, 0.4 + max(0, lead) * 0.35), reason: reason, tags: shown)
    guard !Task.isCancelled else { return rule }
    // The language model only chooses between styles the rules already find plausible.
    return await OnDeviceModel.choose(Array(ranked.prefix(4)).map(\.style), colours: colours, tags: shown, rule: rule) ?? rule
  }

  struct Tag: Sendable { var name: String, weight: Double }

  /// Things Vision recognises, strongest first, averaged over the board.
  private static func objects(in images: [CGImage]) async -> [Tag] {
    var sum: [String: Double] = [:]
    for image in images.prefix(24) {
      if Task.isCancelled { break }
      guard let found = try? await ClassifyImageRequest().perform(on: image) else { continue }
      for o in found where o.confidence > 0.25 && !vague.contains(o.identifier) { sum[o.identifier, default: 0] += Double(o.confidence) / Double(min(24, images.count)) }
    }
    return sum.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { Tag(name: $0.key.replacingOccurrences(of: "_", with: " "), weight: $0.value) }
  }
  private static let vague: Set<String> = ["structure", "material", "interior_room", "interior_shop", "people", "adult", "conveyance", "machine", "document", "screenshot", "art", "illustrations",
                                           "furniture", "wood_processed", "textile", "raw_glass", "outdoor", "land", "sky", "container", "housewares", "tableware", "liquid", "blue_sky", "daytime", "sticky_note", "paper", "graphic_design", "logo", "text", "pattern", "chart", "diagram"]
}

/// Plain scoring, so a style is found even without Apple Intelligence.
enum StyleRules {
  struct Look { var light = 0.0, colour = 0.0, warmth = 0.0, contrast = 0.0, wood = 0.0, dark = 0.0, hues = 0.0, blue = 0.0 }

  static func look(_ p: Palette) -> Look {
    let s = p.swatches.map { (lab: $0.color.oklab, weight: max(0.03, $0.weight)) }, total = max(1e-6, s.reduce(0) { $0 + $1.weight })
    func share(_ test: (Lab) -> Bool) -> Double { s.filter { test($0.lab) }.reduce(0) { $0 + $1.weight } / total }
    let vivid = s.filter { $0.lab.chroma > 0.08 && !$0.lab.isWoody }
    return Look(light: s.reduce(0) { $0 + $1.lab.x * $1.weight } / total, colour: s.reduce(0) { $0 + $1.lab.chroma * $1.weight } / total,
                warmth: s.reduce(0) { $0 + $1.lab.z * $1.weight } / total, contrast: (s.map(\.lab.x).max() ?? 0) - (s.map(\.lab.x).min() ?? 0),
                wood: share { $0.isWoody && $0.chroma > 0.03 && (0.35...0.85).contains($0.x) }, dark: share { $0.x < 0.4 },
                hues: Double(Set(vivid.map { Int($0.lab.hue / 60) }).count), blue: share { (200...270).contains($0.hue) && $0.chroma > 0.025 })
  }

  static func rank(_ p: Palette, tags: [StyleTagger.Tag]) -> [(style: DesignStyle, score: Double)] {
    let k = look(p)
    /// 1 at the target, falling to 0 at `width` away.
    func near(_ v: Double, _ target: Double, _ width: Double) -> Double { max(0, 1 - abs(v - target) / width) }
    func score(_ s: DesignStyle) -> Double {
      let base = switch s {
      case .modern: 0.45 + 0.4 * near(k.contrast, 0.7, 0.4) + 0.3 * near(k.colour, 0.025, 0.05) - 0.3 * k.wood
      case .minimalist: 0.3 + 0.8 * near(k.light, 0.92, 0.2) + 0.3 * near(k.colour, 0, 0.03) - 0.2 * k.hues
      case .scandinavian: 0.35 + 0.6 * near(k.light, 0.82, 0.2) + 0.6 * min(1, k.wood * 3) + 0.2 * near(k.warmth, 0.02, 0.04) - k.dark
      case .midCentury: 0.25 + 0.8 * near(k.wood, 0.35, 0.35) + 0.35 * min(1, k.colour / 0.07) + 0.3 * near(k.light, 0.62, 0.25) + (k.warmth > 0.04 ? 0.2 : 0)
      case .industrial: 0.1 + 1.3 * min(1, k.dark * 2.2) + 0.3 * near(k.colour, 0.02, 0.05) + 0.3 * near(k.light, 0.45, 0.25)
      case .bohemian: 0.1 + 0.35 * min(3, k.hues) + 0.5 * min(1, max(0, k.warmth) / 0.07) + 0.3 * near(k.light, 0.62, 0.3)
      case .traditional: 0.2 + 0.5 * near(k.light, 0.58, 0.25) + 0.4 * min(1, max(0, k.warmth) / 0.05) + 0.5 * near(k.wood, 0.25, 0.3) - 0.1 * k.hues
      case .farmhouse: 0.15 + 0.5 * near(k.light, 0.78, 0.2) + 0.6 * min(1, k.wood * 2.5) + 0.3 * near(k.warmth, 0.04, 0.04)
      case .japandi: 0.2 + 0.6 * near(k.light, 0.7, 0.2) + 0.5 * min(1, k.wood * 3) + 0.4 * near(k.colour, 0.035, 0.035) + 0.2 * min(1, k.dark * 4) - 0.2 * k.hues
      case .coastal: 0.05 + 1.2 * min(1, k.blue * 3) + 0.5 * near(k.light, 0.8, 0.25)
      case .maximalist: 0.05 + 0.4 * min(3, k.hues) + 0.8 * min(1, max(0, k.colour - 0.05) / 0.07)
      case .eclectic: 0.15 + 0.35 * min(3, k.hues) + 0.3 * near(k.colour, 0.06, 0.05)
      }
      let seen = tags.reduce(0.0) { sum, t in sum + (clues[t.name]?.contains(s) == true ? min(0.5, t.weight) : 0) }
      return base + min(0.9, 0.6 * seen)
    }
    return DesignStyle.allCases.enumerated().map { ($0.offset, $0.element, score($0.element)) }
      .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }.map { ($0.1, $0.2) }
  }

  /// Objects that point to a style.
  private static let clues: [String: Set<DesignStyle>] = [
    "brick": [.industrial], "bricks": [.industrial], "metal": [.industrial, .modern], "pipe": [.industrial], "concrete": [.industrial, .minimalist], "chandelier": [.traditional, .maximalist],
    "fireplace": [.traditional, .farmhouse], "decorative plant": [.bohemian, .scandinavian], "houseplant": [.bohemian, .scandinavian], "plant": [.bohemian], "cactus": [.bohemian], "wicker": [.bohemian, .coastal],
    "basket": [.bohemian, .farmhouse], "hammock": [.bohemian, .coastal], "beach": [.coastal], "ocean": [.coastal], "shore": [.coastal], "shell": [.coastal], "boat": [.coastal],
    "barn": [.farmhouse], "flower arrangement": [.traditional, .farmhouse], "candle": [.traditional, .japandi], "curtain": [.traditional], "armchair": [.midCentury, .traditional], "bookshelf": [.eclectic, .traditional],
    "painting": [.maximalist, .eclectic], "bamboo": [.japandi], "bonsai": [.japandi], "origami": [.japandi], "pillow": [.bohemian, .scandinavian], "guitar": [.eclectic], "sideboard": [.midCentury]]

  static func telling(_ tags: [StyleTagger.Tag], for s: DesignStyle) -> [String] { tags.filter { clues[$0.name]?.contains(s) == true }.prefix(3).map(\.name) }

  /// Plain words for a palette, such as "light, warm, muted colours with wood tones".
  static func describe(_ p: Palette) -> String {
    let k = look(p)
    var words = [k.light > 0.75 ? "light" : k.light < 0.5 ? "dark" : "mid-toned"]
    if k.warmth > 0.02 { words.append("warm") } else if k.warmth < -0.01 { words.append("cool") }
    words.append(k.colour > 0.08 ? "rich" : k.colour < 0.03 ? "quiet" : "muted")
    let extra = [k.wood > 0.12 ? "wood tones" : nil, k.blue > 0.12 ? "blues" : nil, k.hues > 2 ? "many accent colors" : nil, k.dark > 0.2 && k.light >= 0.5 ? "strong darks" : nil].compactMap { $0 }
    return words.joined(separator: ", ") + " colors" + (extra.isEmpty ? "" : " with " + extra.formatted(.list(type: .and)))
  }
}

/// Apple's on-device language model, when this Mac has it switched on. Nothing leaves the Mac.
private enum OnDeviceModel {
  @Generable struct Answer {
    @Guide(description: "The number of the best matching style in the list") var number: Int
    @Guide(description: "One sentence of at most 18 words naming the colors and objects that fit") var reason: String
  }

  static func choose(_ styles: [DesignStyle], colours: String, tags: [String], rule: StyleGuess) async -> StyleGuess? {
    guard case .available = SystemLanguageModel.default.availability else { return nil }
    let list = styles.enumerated().map { "\($0.offset + 1). \($0.element.rawValue)" }.joined(separator: "\n")
    let prompt = "Moodboard colors: \(colours).\nThings in the pictures: \(tags.isEmpty ? "not known" : tags.joined(separator: ", ")).\nStyles, most likely first:\n\(list)"
    return await withTaskGroup(of: StyleGuess?.self) { group in
      group.addTask {
        let session = LanguageModelSession(instructions: "You name the interior design style of a moodboard. Choose one style from the numbered list. Mention only colors and things you were given.")
        guard let a = try? await session.respond(to: prompt, generating: Answer.self, options: .init(sampling: .greedy)).content, styles.indices.contains(a.number - 1) else { return nil }
        let text = a.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return StyleGuess(style: styles[a.number - 1], confidence: a.number == 1 ? min(0.9, rule.confidence + 0.15) : 0.5,
                          reason: text.isEmpty || text.count > 170 ? rule.reason : text, tags: rule.tags)
      }
      // A slow first load must not leave the screen waiting.
      group.addTask { try? await Task.sleep(for: .seconds(12)); return nil }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }
}
