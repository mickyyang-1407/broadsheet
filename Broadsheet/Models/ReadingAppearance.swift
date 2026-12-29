import SwiftUI
import UIKit

/// User-selectable editorial typeface families (built into iOS, crisp in both Traditional Chinese & English).
public enum ReaderFontFamily: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Default: New York Times–inspired print broadsheet pairing Georgia (Latin/numerals)
    /// cascaded seamlessly into Songti TC (Classic Newspaper Ming/Song Chinese).
    case nytBroadsheet
    case sans
    case serif
    case rounded

    public var id: String { rawValue }

    public var localizedName: String {
        NSLocalizedString("font.\(rawValue)", comment: "")
    }

    public var previewGlyph: String {
        switch self {
        case .nytBroadsheet: return "時 Aa"
        case .sans: return "黑 Aa"
        case .serif: return "報 Aa"
        case .rounded: return "圓 Aa"
        }
    }

    public func headlineFont(size: CGFloat) -> Font {
        switch self {
        case .nytBroadsheet:
            return Font(Self.makeNYTFont(size: size, bold: true))
        case .sans:
            return .system(size: size, weight: .bold, design: .default)
        case .serif:
            return .system(size: size, weight: .bold, design: .serif)
        case .rounded:
            return .system(size: size, weight: .bold, design: .rounded)
        }
    }

    public func bodyFont(size: CGFloat) -> Font {
        switch self {
        case .nytBroadsheet:
            return Font(Self.makeNYTFont(size: size, bold: false))
        case .sans:
            return .system(size: size, weight: .regular, design: .default)
        case .serif:
            return .system(size: size, weight: .regular, design: .serif)
        case .rounded:
            return .system(size: size, weight: .regular, design: .rounded)
        }
    }

    public func subheadingFont(size: CGFloat) -> Font {
        switch self {
        case .nytBroadsheet:
            return Font(Self.makeNYTFont(size: size, bold: true))
        case .sans:
            return .system(size: size, weight: .semibold, design: .default)
        case .serif:
            return .system(size: size, weight: .semibold, design: .serif)
        case .rounded:
            return .system(size: size, weight: .semibold, design: .rounded)
        }
    }

    /// Builds a genuine Georgia -> Songti TC cascaded UIFont so BOTH English/numerals AND
    /// Traditional Chinese render in authentic New York Times / classic broadsheet print serif!
    private static func makeNYTFont(size: CGFloat, bold: Bool) -> UIFont {
        let latinName = bold ? "Georgia-Bold" : "Georgia"
        let cjkCandidates = bold
            ? ["STSongti-TC-Bold", "Songti TC Bold", "PingFangTC-Semibold"]
            : ["STSongti-TC-Regular", "Songti TC Regular", "PingFangTC-Regular"]

        let cjkFontName = cjkCandidates.first(where: { UIFont(name: $0, size: size) != nil })
        let baseFont = UIFont(name: latinName, size: size) ?? UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)

        guard let cjkFontName else { return baseFont }
        let cjkDesc = UIFontDescriptor(name: cjkFontName, size: size)
        let cascaded = baseFont.fontDescriptor.addingAttributes([
            .cascadeList: [cjkDesc]
        ])
        return UIFont(descriptor: cascaded, size: size)
    }
}

/// Comfortable paper palettes designed for long-form eye comfort.
public enum ReaderPaperTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case warmPaper
    case sepia
    case mist
    case inkDark

    public var id: String { rawValue }

    public var localizedName: String {
        NSLocalizedString("theme.\(rawValue)", comment: "")
    }

    public var backgroundColor: Color {
        switch self {
        case .system: return EditorialTheme.paperBackground
        case .warmPaper: return Color(red: 0.980, green: 0.976, blue: 0.961)
        case .sepia: return Color(red: 0.961, green: 0.937, blue: 0.878)
        case .mist: return Color(red: 0.933, green: 0.941, blue: 0.949)
        case .inkDark: return Color(red: 0.063, green: 0.067, blue: 0.078)
        }
    }

    public var surfaceColor: Color {
        switch self {
        case .system: return EditorialTheme.subtleSurface
        case .warmPaper: return Color(red: 0.945, green: 0.937, blue: 0.918)
        case .sepia: return Color(red: 0.918, green: 0.886, blue: 0.816)
        case .mist: return Color(red: 0.882, green: 0.894, blue: 0.906)
        case .inkDark: return Color(red: 0.133, green: 0.141, blue: 0.161)
        }
    }

    public var primaryInkColor: Color {
        switch self {
        case .system: return EditorialTheme.inkPrimary
        case .warmPaper: return Color(red: 0.07, green: 0.07, blue: 0.07)
        case .sepia: return Color(red: 0.22, green: 0.17, blue: 0.12)
        case .mist: return Color(red: 0.10, green: 0.12, blue: 0.15)
        case .inkDark: return Color(red: 0.94, green: 0.935, blue: 0.92)
        }
    }

    public var secondaryInkColor: Color {
        switch self {
        case .system: return EditorialTheme.inkSecondary
        case .warmPaper: return Color(red: 0.36, green: 0.36, blue: 0.34)
        case .sepia: return Color(red: 0.44, green: 0.37, blue: 0.29)
        case .mist: return Color(red: 0.38, green: 0.41, blue: 0.46)
        case .inkDark: return Color(red: 0.66, green: 0.67, blue: 0.70)
        }
    }

    public var swatchPreviewColor: Color {
        switch self {
        case .system: return Color(red: 0.90, green: 0.90, blue: 0.91)
        case .warmPaper: return Color(red: 0.980, green: 0.976, blue: 0.961)
        case .sepia: return Color(red: 0.945, green: 0.905, blue: 0.815)
        case .mist: return Color(red: 0.88, green: 0.90, blue: 0.92)
        case .inkDark: return Color(red: 0.11, green: 0.12, blue: 0.14)
        }
    }
}

/// Reading line spacing comfort presets.
public enum ReaderLineSpacing: String, CaseIterable, Identifiable, Codable, Sendable {
    case compact
    case comfortable
    case relaxed

    public var id: String { rawValue }

    public var localizedName: String {
        NSLocalizedString("spacing.\(rawValue)", comment: "")
    }

    public var basePoints: CGFloat {
        switch self {
        case .compact: return 5
        case .comfortable: return 8
        case .relaxed: return 12
        }
    }

    public var paragraphGap: CGFloat {
        switch self {
        case .compact: return 13
        case .comfortable: return 18
        case .relaxed: return 23
        }
    }
}
