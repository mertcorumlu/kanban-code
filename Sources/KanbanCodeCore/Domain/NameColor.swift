import Foundation

/// The color of a project or tag name: always the same for the same name, on
/// every Mac, since it comes from a seeded hash of the text and nothing else.
/// (`String.hashValue` changes with every launch.)
///
/// 360 hues × 5 strengths × 5 shades = 9000 colors. The shades are close to
/// one lightness in OKLCH, so every color is readable, yellow and blue alike.
public struct NameColor: Sendable, Equatable {
    /// Another seed deals all the colors anew.
    public static let seed: UInt64 = 20_261_228

    public let hue: Int // 0..<360
    public let strength: Int // 0..<5
    public let shade: Int // 0..<5

    public init(_ name: String, seed: UInt64 = NameColor.seed) {
        // FNV-1a, then the splitmix64 finalizer: names one letter apart land
        // on unrelated colors.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 ^ seed
        for byte in name.lowercased().utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        hash = (hash ^ (hash >> 30)) &* 0xbf58_476d_1ce4_e5b9
        hash = (hash ^ (hash >> 27)) &* 0x94d0_49bb_1331_11eb
        hash ^= hash >> 31
        hue = Int(hash % 360)
        strength = Int(hash / 360 % 5)
        shade = Int(hash / 1800 % 5)
    }

    /// sRGB components, light on a dark background and dark on a light one.
    public func rgb(dark: Bool) -> (red: Double, green: Double, blue: Double) {
        let lightness = (dark ? 0.74 : 0.38) + Double(shade) * 0.025
        let chroma = 0.09 + Double(strength) * 0.02
        let angle = Double(hue) * .pi / 180
        let a = chroma * cos(angle), b = chroma * sin(angle)
        // OKLab to linear sRGB, Björn Ottosson's matrices.
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ x: Double) -> Double {
            let x = min(max(x, 0), 1)
            return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        return (gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}

/// Tags as the user types them, cleaned up.
public enum CardTags {
    static let maxLength = 30

    /// "#bug, UI ,bug" → ["bug", "UI"]
    public static func parse(_ text: String) -> [String] {
        normalized(text.components(separatedBy: CharacterSet(charactersIn: ",\n")))
    }

    public static func normalized(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { tag in
            let clean = String(tag.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "#" }
                .prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
            return !clean.isEmpty && seen.insert(clean.lowercased()).inserted ? clean : nil
        }
    }
}

extension AppState {
    /// Every tag in use, for the menus.
    public var allTags: [String] {
        CardTags.normalized(links.values.filter { !$0.isTombstone }.flatMap { $0.tags ?? [] }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    /// Projects a task can be given to: the configured ones, then the folders
    /// that tasks and open sessions are in.
    public var assignableProjects: [Project] {
        var seen = Set(configuredProjects.map(\.path))
        let folders = links.values.filter { $0.boardColumn != nil }.compactMap(\.projectPath) + liveSessions.map(\.cwd)
        let found = folders.compactMap { folder -> Project? in
            // A worktree belongs to the repo it is in.
            let path = folder.range(of: "/.claude/worktrees/").map { String(folder[..<$0.lowerBound]) } ?? folder
            guard !path.isEmpty, seen.insert(path).inserted else { return nil }
            return Project(path: path)
        }
        return configuredProjects + found.sorted {
            ($0.name.lowercased(), $0.path) < ($1.name.lowercased(), $1.path)
        }
    }
}
