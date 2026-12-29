import Foundation

/// Pure-Swift RSS 2.0 and Atom parser with first-class Google News Full Coverage extraction.
public final class RSSParser: NSObject, XMLParserDelegate {
    private struct RawItem {
        var title = ""
        var link = ""
        var guid = ""
        var description = ""
        var contentEncoded = ""
        var pubDate = ""
        var sourceName = ""
        var sourceURL = ""
        var imageURL: String?
    }

    private var items: [RawItem] = []
    private var currentItem: RawItem?
    private var elementStack: [String] = []
    private var currentText = ""
    private var feedTitle = ""
    private var isInItem = false
    private var isAtom = false

    private static let dateParserLock = NSLock()
    private static let cachedRFCFormatters: [DateFormatter] = {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd HH:mm:ss"
        ]
        return formats.map { fmt in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = fmt
            return f
        }
    }()
    private static let cachedISOFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let cachedISOStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func parse(
        data: Data,
        defaultSourceName: String,
        category: NewsCategory,
        editionID: String,
        isDirectRSS: Bool
    ) -> [NewsArticle] {
        let parserDelegate = RSSParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parserDelegate
        xmlParser.shouldResolveExternalEntities = false
        // Retain successfully parsed items even if a publisher feed has a trailing malformed entity
        _ = xmlParser.parse()
        guard !parserDelegate.items.isEmpty else { return [] }

        let fallbackSource = parserDelegate.feedTitle.isEmpty ? defaultSourceName : parserDelegate.feedTitle
        return parserDelegate.items.compactMap { raw in
            buildArticle(
                from: raw,
                fallbackSourceName: fallbackSource,
                category: category,
                editionID: editionID,
                isDirectRSS: isDirectRSS
            )
        }
    }

    // MARK: - XMLParserDelegate

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        elementStack.append(lower)
        currentText = ""

        if lower == "feed" {
            isAtom = true
        } else if lower == "item" || lower == "entry" {
            isInItem = true
            currentItem = RawItem()
        } else if isInItem {
            switch lower {
            case "link":
                if isAtom, let href = attributeDict["href"], !href.isEmpty {
                    let rel = attributeDict["rel"] ?? "alternate"
                    if rel == "alternate" || currentItem?.link.isEmpty == true {
                        currentItem?.link = href
                    }
                }
            case "source":
                if let url = attributeDict["url"] {
                    currentItem?.sourceURL = url
                }
            case "enclosure":
                if let type = attributeDict["type"], type.lowercased().hasPrefix("image/"),
                   let url = attributeDict["url"], !url.isEmpty {
                    if currentItem?.imageURL == nil {
                        currentItem?.imageURL = url
                    }
                }
            case "media:content", "media:thumbnail":
                if let url = attributeDict["url"], !url.isEmpty {
                    let medium = attributeDict["medium"]?.lowercased()
                    if medium == nil || medium == "image" || lower == "media:thumbnail" {
                        // Prefer larger media:content over small thumbnails when available
                        if lower == "media:content" || currentItem?.imageURL == nil {
                            currentItem?.imageURL = url
                        }
                    }
                }
            default:
                break
            }
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            currentText += str
        } else if let shiftJIS = String(data: CDATABlock, encoding: .shiftJIS) {
            currentText += shiftJIS
        } else if let latin1 = String(data: CDATABlock, encoding: .isoLatin1) {
            currentText += latin1
        }
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        let parentElement = elementStack.count >= 2 ? elementStack[elementStack.count - 2] : ""
        if !elementStack.isEmpty { elementStack.removeLast() }
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !isInItem {
            if lower == "title" && (parentElement == "channel" || parentElement == "feed") && feedTitle.isEmpty && !trimmed.isEmpty {
                feedTitle = trimmed
            }
            return
        }

        let isDirectItemChild = (parentElement == "item" || parentElement == "entry")
        switch lower {
        case "title":
            if isDirectItemChild && !trimmed.isEmpty {
                currentItem?.title = trimmed
            }
        case "link":
            if isDirectItemChild && !trimmed.isEmpty && (currentItem?.link.isEmpty == true) {
                currentItem?.link = trimmed
            }
        case "guid", "id":
            if isDirectItemChild {
                currentItem?.guid = trimmed
            }
        case "description", "summary":
            if isDirectItemChild {
                currentItem?.description = trimmed
            }
        case "content:encoded", "content":
            if isDirectItemChild {
                currentItem?.contentEncoded = trimmed
            }
        case "pubdate", "published", "updated", "dc:date":
            if isDirectItemChild && (currentItem?.pubDate.isEmpty == true) {
                currentItem?.pubDate = trimmed
            }
        case "source":
            if isDirectItemChild && !trimmed.isEmpty {
                currentItem?.sourceName = trimmed
            }
        case "item", "entry":
            if let item = currentItem, !item.title.isEmpty, !item.link.isEmpty {
                items.append(item)
            }
            currentItem = nil
            isInItem = false
        default:
            break
        }
    }

    // MARK: - Transformation

    private static func buildArticle(
        from raw: RawItem,
        fallbackSourceName: String,
        category: NewsCategory,
        editionID: String,
        isDirectRSS: Bool
    ) -> NewsArticle? {
        let rawTitle = decodeHTMLEntities(raw.title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTitle.isEmpty else { return nil }

        // Extract Google News Full Coverage (<ol><li>...) if present in <description>
        var related = extractGoogleNewsCluster(from: raw.description, primaryURL: raw.link)

        // Determine publisher name & clean trailing " - Publisher" from Google News titles
        var sourceName = raw.sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanTitle = rawTitle

        if sourceName.isEmpty {
            let split = splitTitleAndPublisher(rawTitle)
            cleanTitle = split.title
            sourceName = split.publisher ?? fallbackSourceName
        } else {
            let suffix = " - \(sourceName)"
            if cleanTitle.hasSuffix(suffix) {
                cleanTitle = String(cleanTitle.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Remove duplicate entry in related that matches primary title/source
        var seenRelatedSources = Set<String>([sourceName.lowercased()])
        related = related.filter { rel in
            guard rel.urlString != raw.link else { return false }
            let srcKey = rel.sourceName.lowercased()
            if seenRelatedSources.contains(srcKey) { return false }
            seenRelatedSources.insert(srcKey)
            return true
        }

        // Clean plain-text summary (ignore Google News <ol> HTML clusters as summary)
        let summarySource = raw.description.contains("<ol>") ? "" : raw.description
        let plainSummary = stripHTMLTags(summarySource)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let finalSummary: String? = (plainSummary.count > 20 && plainSummary != cleanTitle) ? String(plainSummary.prefix(280)) : nil

        // Image extraction from media tags or embedded HTML <img>
        let imageURL = raw.imageURL
            ?? extractFirstImageURL(from: raw.contentEncoded)
            ?? extractFirstImageURL(from: raw.description)

        let domain = extractDomain(sourceURL: raw.sourceURL, articleURL: raw.link)
        let pubDate = parseDate(raw.pubDate)
        let stableID = raw.guid.isEmpty ? raw.link : raw.guid

        return NewsArticle(
            id: stableID,
            title: cleanTitle,
            summary: finalSummary,
            urlString: raw.link,
            sourceName: sourceName,
            sourceDomain: domain,
            publishedAt: pubDate,
            imageURLString: normalizeImageURL(imageURL),
            category: category,
            editionID: editionID,
            relatedCoverage: related,
            isDirectRSS: isDirectRSS
        )
    }

    private static func splitTitleAndPublisher(_ title: String) -> (title: String, publisher: String?) {
        guard let range = title.range(of: " - ", options: .backwards) else {
            return (title, nil)
        }
        let candidateTitle = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let candidatePub = String(title[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if candidateTitle.count >= 8 && candidatePub.count >= 2 && candidatePub.count <= 48 {
            return (candidateTitle, candidatePub)
        }
        return (title, nil)
    }

    /// Parses Google News RSS `<ol><li><a href="...">Headline</a> ... <font ...>Source</font></li></ol>` clusters.
    public static func extractGoogleNewsCluster(from html: String, primaryURL: String) -> [RelatedCoverage] {
        guard html.contains("<li") && html.contains("<a ") else { return [] }
        guard let liRegex = try? NSRegularExpression(pattern: #"<li[^>]*>(.*?)</li>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let aRegex = try? NSRegularExpression(pattern: #"<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let fontRegex = try? NSRegularExpression(pattern: #"<font[^>]*>(.*?)</font>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }

        let nsHTML = html as NSString
        let liMatches = liRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var results: [RelatedCoverage] = []
        var seenSources = Set<String>()

        for liMatch in liMatches {
            guard liMatch.numberOfRanges >= 2 else { continue }
            let liBody = nsHTML.substring(with: liMatch.range(at: 1))
            let nsLi = liBody as NSString
            let fullRange = NSRange(location: 0, length: nsLi.length)

            guard let aMatch = aRegex.firstMatch(in: liBody, range: fullRange),
                  aMatch.numberOfRanges >= 3 else { continue }

            let href = decodeHTMLEntities(nsLi.substring(with: aMatch.range(at: 1)))
            let rawHeadline = stripHTMLTags(nsLi.substring(with: aMatch.range(at: 2))).trimmingCharacters(in: .whitespacesAndNewlines)

            var source = ""
            if let fontMatch = fontRegex.firstMatch(in: liBody, range: fullRange),
               fontMatch.numberOfRanges >= 2 {
                source = stripHTMLTags(nsLi.substring(with: fontMatch.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard !href.isEmpty, !rawHeadline.isEmpty, href != primaryURL else { continue }
            // Skip "View Full Coverage on Google News" generic footer links
            if href.contains("news.google.com/stories/") && source.isEmpty { continue }

            let split = source.isEmpty ? splitTitleAndPublisher(rawHeadline) : (title: rawHeadline, publisher: source)
            let cleanTitle = split.title
            let resolvedSource = split.publisher ?? (URL(string: href)?.host ?? "News")

            let key = resolvedSource.lowercased()
            if seenSources.contains(key) { continue }
            seenSources.insert(key)

            results.append(RelatedCoverage(
                title: cleanTitle,
                sourceName: resolvedSource,
                urlString: href
            ))
            if results.count >= 6 { break }
        }
        return results
    }

    public static func extractFirstImageURL(from html: String) -> String? {
        guard html.contains("<img") else { return nil }
        let pattern = #"<img[^>]+src=["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        let url = decodeHTMLEntities(ns.substring(with: match.range(at: 1)))
        // Ignore tiny 1x1 tracking pixels or Google News generic logos
        if url.contains("1x1") || url.contains("pixel") || url.contains("googleusercontent.com/news") {
            return nil
        }
        return url
    }

    private static func normalizeImageURL(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let normalized: String
        if raw.hasPrefix("//") {
            normalized = "https:" + raw
        } else if raw.hasPrefix("http://") {
            normalized = "https://" + String(raw.dropFirst("http://".count))
        } else if raw.hasPrefix("https://") {
            normalized = raw
        } else {
            return nil
        }
        return isLikelyGenericLogoURL(normalized) ? nil : normalized
    }

    public static func isLikelyGenericLogoURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let badHints = [
            "logo", "default_og", "default-og", "og-default", "og_default",
            "share_default", "share-default", "placeholder", "no-image", "no_image",
            "favicon", "apple-touch-icon", "googleusercontent.com/news", "1x1", "spacer.gif"
        ]
        return badHints.contains(where: { lower.contains($0) })
    }

    private static func extractDomain(sourceURL: String, articleURL: String) -> String? {
        let candidate = sourceURL.isEmpty ? articleURL : sourceURL
        guard let host = URL(string: candidate)?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public static func stripHTMLTags(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        let stripped = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeHTMLEntities(stripped)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " "),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’")
        ]
        for (entity, replacement) in entities {
            if result.contains(entity) {
                result = result.replacingOccurrences(of: entity, with: replacement)
            }
        }
        // Numeric HTML entities like &#8217; or &#x27;
        if result.contains("&#") {
            let pattern = #"&#(x?[0-9A-Fa-f]+);"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = result as NSString
                let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed()
                for match in matches {
                    let codeStr = ns.substring(with: match.range(at: 1))
                    let value: UInt32?
                    if codeStr.hasPrefix("x") || codeStr.hasPrefix("X") {
                        value = UInt32(codeStr.dropFirst(), radix: 16)
                    } else {
                        value = UInt32(codeStr, radix: 10)
                    }
                    if let value, let scalar = UnicodeScalar(value) {
                        result = (result as NSString).replacingCharacters(in: match.range, with: String(scalar))
                    }
                }
            }
        }
        return result
    }

    public static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        dateParserLock.lock()
        defer { dateParserLock.unlock() }
        for formatter in cachedRFCFormatters {
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        if let d = cachedISOFractional.date(from: trimmed) { return d }
        return cachedISOStandard.date(from: trimmed)
    }
}
