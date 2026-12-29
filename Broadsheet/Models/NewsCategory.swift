import Foundation

public enum NewsCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case top
    case world
    case local
    case business
    case technology
    case science
    case entertainment
    case sports
    case health

    public var id: String { rawValue }

    /// Exact Google News public RSS topic identifier (`nil` for Top Stories root feed).
    public var googleNewsTopicSlug: String? {
        switch self {
        case .top: return nil
        case .world: return "WORLD"
        case .local: return "NATION"
        case .business: return "BUSINESS"
        case .technology: return "TECHNOLOGY"
        case .science: return "SCIENCE"
        case .entertainment: return "ENTERTAINMENT"
        case .sports: return "SPORTS"
        case .health: return "HEALTH"
        }
    }

    public var localizationKey: String {
        "cat.\(rawValue)"
    }

    public var localizedTitle: String {
        NSLocalizedString(localizationKey, comment: "")
    }

    public var symbolName: String {
        switch self {
        case .top: return "newspaper.fill"
        case .world: return "globe.americas.fill"
        case .local: return "mappin.and.ellipse"
        case .business: return "chart.line.uptrend.xyaxis"
        case .technology: return "cpu.fill"
        case .science: return "atom"
        case .entertainment: return "film.fill"
        case .sports: return "sportscourt.fill"
        case .health: return "heart.text.square.fill"
        }
    }

    /// Keyboard shortcut digit (1...9) for external keyboards on Duo & iPad.
    public var shortcutDigit: Character {
        switch self {
        case .top: return "1"
        case .world: return "2"
        case .local: return "3"
        case .business: return "4"
        case .technology: return "5"
        case .science: return "6"
        case .entertainment: return "7"
        case .sports: return "8"
        case .health: return "9"
        }
    }
}
