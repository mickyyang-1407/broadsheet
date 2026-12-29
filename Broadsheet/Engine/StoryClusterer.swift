import Foundation

/// On-device multilingual story deduplication and "Full Coverage" clustering engine.
/// Supports both Latin/European scripts (word tokens) and CJK scripts (character bigrams).
public enum StoryClusterer {
    private static let stopWords: Set<String> = [
        "the", "and", "for", "that", "with", "from", "this", "have", "will", "into",
        "over", "after", "about", "what", "when", "where", "says", "said", "amid",
        "more", "than", "they", "their", "your", "been", "were", "news", "report"
    ]

    /// Merges, deduplicates, and clusters stories covering the same event across outlets.
    public static func mergeAndCluster(_ articles: [NewsArticle]) -> [NewsArticle] {
        guard !articles.isEmpty else { return [] }

        // Sort so stories with images & richer coverage & newer dates come first as cluster leads
        let sorted = articles.sorted { lhs, rhs in
            let lScore = leadQualityScore(lhs)
            let rScore = leadQualityScore(rhs)
            if lScore != rScore { return lScore > rScore }
            return (lhs.publishedAt ?? .distantPast) > (rhs.publishedAt ?? .distantPast)
        }

        var clusters: [(article: NewsArticle, tokens: Set<String>)] = []
        var seenURLs = Set<String>()

        for item in sorted {
            let normalizedURL = item.urlString.lowercased()
            if seenURLs.contains(normalizedURL) { continue }
            seenURLs.insert(normalizedURL)

            let tokens = tokenize(item.title)

            if let matchIdx = clusters.firstIndex(where: { similarity($0.tokens, tokens) >= 0.48 }) {
                var lead = clusters[matchIdx].article
                // Inherit hero photo from matching direct RSS story if the lead lacks one
                if lead.imageURLString == nil, let img = item.imageURLString {
                    lead.imageURLString = img
                }
                // Merge into Full Coverage if from a distinct publisher
                let alreadyHasSource = lead.sourceName.caseInsensitiveCompare(item.sourceName) == .orderedSame
                    || lead.relatedCoverage.contains { $0.sourceName.caseInsensitiveCompare(item.sourceName) == .orderedSame }

                if !alreadyHasSource && lead.relatedCoverage.count < 6 {
                    lead.relatedCoverage.append(
                        RelatedCoverage(
                            title: item.title,
                            sourceName: item.sourceName,
                            urlString: item.urlString,
                            publishedAt: item.publishedAt
                        )
                    )
                }
                // Also pull any extra unique related items from the duplicate
                for rel in item.relatedCoverage where lead.relatedCoverage.count < 6 {
                    let exists = lead.sourceName.caseInsensitiveCompare(rel.sourceName) == .orderedSame
                        || lead.relatedCoverage.contains { $0.sourceName.caseInsensitiveCompare(rel.sourceName) == .orderedSame }
                    if !exists {
                        lead.relatedCoverage.append(rel)
                    }
                }
                clusters[matchIdx].article = lead
            } else {
                clusters.append((item, tokens))
            }
        }

        // Final ranking: prioritize fresh + multi-outlet Full Coverage stories while preserving direct RSS visual leads
        return clusters.map(\.article).sorted { lhs, rhs in
            let lRank = feedRankScore(lhs)
            let rRank = feedRankScore(rhs)
            return lRank > rRank
        }
    }

    private static func leadQualityScore(_ article: NewsArticle) -> Int {
        var score = 0
        if article.imageURLString != nil { score += 4 }
        if article.isDirectRSS { score += 3 }
        score += min(article.relatedCoverage.count, 4)
        return score
    }

    private static func feedRankScore(_ article: NewsArticle) -> Double {
        let ageHours: Double
        if let date = article.publishedAt {
            ageHours = max(0.0, Date().timeIntervalSince(date) / 3600.0)
        } else {
            ageHours = 12.0
        }
        let recency = max(0.0, 48.0 - ageHours)
        let coverageBoost = Double(min(article.relatedCoverage.count, 5)) * 3.4
        let photoBoost = article.imageURLString != nil ? 4.0 : 0.0
        let directBoost = article.isDirectRSS ? 1.5 : 0.0
        return recency + coverageBoost + photoBoost + directBoost
    }

    /// Tokenizes ALL world scripts: Unicode word tokens (Latin, accented European, Cyrillic, Arabic,
    /// Hebrew, Indic, Thai, Vietnamese) + CJK character bigrams (Chinese, Japanese, Korean).
    public static func tokenize(_ text: String) -> Set<String> {
        let normalized = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var tokens = Set<String>()

        // Non-CJK word tokens across all Unicode scripts
        let wordParts = normalized.components(separatedBy: CharacterSet.alphanumerics.inverted)
        for word in wordParts {
            guard word.count >= 3, !stopWords.contains(word) else { continue }
            let containsCJK = word.unicodeScalars.contains { scalar in
                let v = scalar.value
                return (0x4E00...0x9FFF).contains(v) || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v)
            }
            if !containsCJK {
                tokens.insert(word)
            }
        }

        // CJK character bigrams (handles Traditional/Simplified Chinese, Japanese Kanji/Kana, Korean Hangul)
        let cjkScalars: [Unicode.Scalar] = Array(normalized.unicodeScalars.filter { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v) || // CJK Unified Ideographs
                   (0x3040...0x30FF).contains(v) || // Hiragana & Katakana
                   (0xAC00...0xD7AF).contains(v)    // Hangul Syllables
        })
        if cjkScalars.count >= 2 {
            for i in 0..<(cjkScalars.count - 1) {
                let bigram = String(cjkScalars[i]) + String(cjkScalars[i + 1])
                tokens.insert(bigram)
            }
        }

        return tokens
    }

    public static func similarity(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty && !b.isEmpty else { return 0 }
        let intersection = a.intersection(b).count
        let smaller = min(a.count, b.count)
        let union = a.union(b).count
        // Blend Jaccard and Overlap coefficient so headlines of different lengths still match
        let jaccard = Double(intersection) / Double(union)
        let overlap = Double(intersection) / Double(smaller)
        return max(jaccard, overlap * 0.78)
    }
}
