import Foundation

/// A competing outlet's angle inside a Google News "Full Coverage" cluster.
public struct RelatedCoverage: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let sourceName: String
    public let urlString: String
    public let publishedAt: Date?

    public init(
        id: String? = nil,
        title: String,
        sourceName: String,
        urlString: String,
        publishedAt: Date? = nil
    ) {
        self.id = id ?? urlString
        self.title = title
        self.sourceName = sourceName
        self.urlString = urlString
        self.publishedAt = publishedAt
    }

    public var url: URL? { URL(string: urlString) }
}

/// A single news story, optionally enriched with Full Coverage outlets and hero media.
public struct NewsArticle: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let summary: String?
    public let urlString: String
    public let sourceName: String
    public let sourceDomain: String?
    public let publishedAt: Date?
    public var imageURLString: String?
    public let category: NewsCategory
    public let editionID: String
    public var relatedCoverage: [RelatedCoverage]
    public let isDirectRSS: Bool

    public init(
        id: String? = nil,
        title: String,
        summary: String? = nil,
        urlString: String,
        sourceName: String,
        sourceDomain: String? = nil,
        publishedAt: Date? = nil,
        imageURLString: String? = nil,
        category: NewsCategory,
        editionID: String,
        relatedCoverage: [RelatedCoverage] = [],
        isDirectRSS: Bool = false
    ) {
        self.id = id ?? urlString
        self.title = title
        self.summary = summary
        self.urlString = urlString
        self.sourceName = sourceName
        self.sourceDomain = sourceDomain
        self.publishedAt = publishedAt
        self.imageURLString = imageURLString
        self.category = category
        self.editionID = editionID
        self.relatedCoverage = relatedCoverage
        self.isDirectRSS = isDirectRSS
    }

    public var url: URL? { URL(string: urlString) }
    public var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }

    public var isGoogleNewsRedirect: Bool {
        url?.host?.lowercased().contains("news.google.com") == true
    }

    private static let relativeFormatterLock = NSLock()
    private static let sharedRelativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    /// Relative timestamp string suitable for editorial metadata (e.g., "14m ago", "2 小時前").
    public var relativeTimeString: String {
        guard let publishedAt else { return "" }
        Self.relativeFormatterLock.lock()
        defer { Self.relativeFormatterLock.unlock() }
        return Self.sharedRelativeFormatter.localizedString(for: publishedAt, relativeTo: Date())
    }

    /// Total number of outlets covering this story (primary + related coverage).
    public var totalOutletsCount: Int {
        1 + relatedCoverage.count
    }

    /// Deterministic 1-2 character monogram for publisher masthead badges.
    public var sourceMonogram: String {
        let cleaned = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "N" }
        let words = cleaned.split(separator: " ")
        if words.count >= 2,
           let a = words[0].first, a.isASCII,
           let b = words[1].first, b.isASCII {
            return String([a, b]).uppercased()
        }
        return String(cleaned.prefix(2)).uppercased()
    }
}

/// Optional user-added RSS/Atom subscription (zero-config works without any of these).
public struct CustomFeed: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var urlString: String
    public var category: NewsCategory
    public var isEnabled: Bool

    public init(id: UUID = UUID(), name: String, urlString: String, category: NewsCategory = .top, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.category = category
        self.isEnabled = isEnabled
    }

    public var url: URL? { URL(string: urlString) }
}

/// Ordered editorial content block inside Clean Reader Mode (keeps real news photos, strips ads).
public enum ReaderBlock: Hashable, Codable, Sendable {
    case paragraph(String)
    case subheading(String)
    case image(urlString: String, caption: String?)

    public var imageURL: URL? {
        if case .image(let urlString, _) = self {
            return URL(string: urlString)
        }
        return nil
    }
}

/// Clean extracted article content for Broadsheet's built-in Reader Mode.
public struct ExtractedArticle: Hashable, Codable, Sendable {
    public let resolvedURLString: String
    public let title: String
    public let byline: String?
    public let leadImageURLString: String?
    public let paragraphs: [String]
    public let blocks: [ReaderBlock]
    public let estimatedMinutes: Int

    public init(
        resolvedURLString: String,
        title: String,
        byline: String? = nil,
        leadImageURLString: String? = nil,
        paragraphs: [String],
        blocks: [ReaderBlock]? = nil,
        estimatedMinutes: Int? = nil
    ) {
        self.resolvedURLString = resolvedURLString
        self.title = title
        self.byline = byline
        self.leadImageURLString = leadImageURLString
        self.paragraphs = paragraphs
        self.blocks = blocks ?? paragraphs.map { .paragraph($0) }
        if let estimatedMinutes {
            self.estimatedMinutes = max(1, estimatedMinutes)
        } else {
            let charCount = paragraphs.reduce(0) { $0 + $1.count }
            // Balanced estimate across CJK (~380 chars/min) and Latin (~1100 chars/min)
            let isCJK = paragraphs.first?.unicodeScalars.contains(where: { $0.value >= 0x4E00 && $0.value <= 0x9FFF }) == true
            let rate = isCJK ? 380.0 : 1050.0
            self.estimatedMinutes = max(1, Int(ceil(Double(charCount) / rate)))
        }
    }

    public var leadImageURL: URL? { leadImageURLString.flatMap(URL.init(string:)) }
    public var resolvedURL: URL? { URL(string: resolvedURLString) }

    /// True when the publisher returned only a short snippet (e.g., liveblog/paywall) rather than a full article.
    public var isPartialExcerpt: Bool {
        let totalChars = paragraphs.reduce(0) { $0 + $1.count }
        return paragraphs.count <= 1 || totalChars < 180
    }
}
