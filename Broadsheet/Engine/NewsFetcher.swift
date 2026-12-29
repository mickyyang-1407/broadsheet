import Foundation

/// Cached section payload stored cleanly inside the system Caches directory.
public struct CachedFeedEnvelope: Codable, Sendable {
    public let editionID: String
    public let category: NewsCategory
    public let fetchedAt: Date
    public let articles: [NewsArticle]
}

/// Progress snapshot emitted during "One-Tap Grab All".
public struct GrabAllProgress: Sendable {
    public let completedSections: Int
    public let totalSections: Int
    public let totalStories: Int
}

/// Zero-config hybrid worldwide news fetcher.
/// Combines Google News public RSS editions + Direct flagship open RSS feeds + Optional custom feeds,
/// with polite rate-limit pacing, HTTP 429 exponential backoff, and automatic disk caching.
public actor NewsFetcher {
    public static let shared = NewsFetcher()

    private let session: URLSession
    private let cacheDirectory: URL
    private let cacheTTL: TimeInterval = 15 * 60 // 15 minutes fresh window
    private var ogImageCache: [String: String] = [:]
    private let maxOGCacheEntries = 200

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Broadsheet/1.0",
            "Accept": "application/rss+xml, application/xml, text/xml, */*;q=0.8"
        ]
        self.session = URLSession(configuration: config)

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.cacheDirectory = base.appendingPathComponent("BroadsheetCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Section Fetch

    public func fetchSection(
        edition: NewsEdition,
        category: NewsCategory,
        includeDirectRSS: Bool,
        customFeeds: [CustomFeed] = [],
        forceRefresh: Bool = false
    ) async throws -> (articles: [NewsArticle], isFromCache: Bool) {
        if !forceRefresh, let cached = loadCache(editionID: edition.id, category: category) {
            let age = Date().timeIntervalSince(cached.fetchedAt)
            if age < cacheTTL && !cached.articles.isEmpty {
                return (cached.articles, true)
            }
        }

        var collected: [NewsArticle] = []
        var fetchError: Error?

        // 1. Primary: Google News public RSS for this country & section
        if let gURL = edition.googleNewsURL(for: category) {
            do {
                let data = try await fetchDataWithBackoff(url: gURL)
                let parsed = RSSParser.parse(
                    data: data,
                    defaultSourceName: "Google News",
                    category: category,
                    editionID: edition.id,
                    isDirectRSS: false
                )
                collected.append(contentsOf: parsed)
            } catch {
                fetchError = error
            }
        }

        // 2. Secondary: Direct flagship open RSS feeds (high-res images, direct URLs, rate-limit resilience)
        if includeDirectRSS {
            let matchingDirect = edition.directFeeds.filter {
                $0.category == category || (category == .top && $0.category == .top)
            }
            let feedsToFetch: [DirectFeedSource]
            if matchingDirect.isEmpty && (category == .world || category == .technology) {
                feedsToFetch = NewsEdition.globalWireFeeds.filter { $0.category == category }
            } else {
                feedsToFetch = matchingDirect
            }

            await withTaskGroup(of: [NewsArticle].self) { group in
                for feed in feedsToFetch {
                    guard let url = feed.url else { continue }
                    group.addTask {
                        guard let data = try? await self.fetchDataWithBackoff(url: url, maxAttempts: 1) else { return [] }
                        return RSSParser.parse(
                            data: data,
                            defaultSourceName: feed.name,
                            category: category,
                            editionID: edition.id,
                            isDirectRSS: true
                        )
                    }
                }
                for await batch in group {
                    collected.append(contentsOf: batch)
                }
            }
        }

        // 3. Optional user custom RSS/Atom feeds
        let enabledCustom = customFeeds.filter { $0.isEnabled && $0.category == category }
        if !enabledCustom.isEmpty {
            await withTaskGroup(of: [NewsArticle].self) { group in
                for feed in enabledCustom {
                    guard let url = feed.url else { continue }
                    group.addTask {
                        guard let data = try? await self.fetchDataWithBackoff(url: url, maxAttempts: 1) else { return [] }
                        return RSSParser.parse(
                            data: data,
                            defaultSourceName: feed.name.isEmpty ? (url.host ?? "RSS") : feed.name,
                            category: category,
                            editionID: edition.id,
                            isDirectRSS: true
                        )
                    }
                }
                for await batch in group {
                    collected.append(contentsOf: batch)
                }
            }
        }

        // Enrich direct RSS items missing thumbnails with og:image BEFORE clustering,
        // and strip any duplicate generic publisher logos repeated across multiple stories!
        if !collected.isEmpty {
            collected = await enrichTopDirectImages(collected, limit: 6)
            collected = stripRepeatedGenericImages(collected)
        }

        // Merge, deduplicate, and build Full Coverage clusters
        let merged = StoryClusterer.mergeAndCluster(collected)

        if !merged.isEmpty {
            saveCache(editionID: edition.id, category: category, articles: merged)
            return (merged, false)
        }

        // Offline / rate-limit fallback to stale disk cache if available
        if let stale = loadCache(editionID: edition.id, category: category), !stale.articles.isEmpty {
            return (stale.articles, true)
        }

        if let fetchError {
            throw fetchError
        }
        return ([], false)
    }

    /// One-Tap "Grab All": fetches every category for the active country edition with polite pacing
    /// so zero configuration is needed and Google News never gets flooded.
    public func grabAllSections(
        edition: NewsEdition,
        includeDirectRSS: Bool,
        customFeeds: [CustomFeed],
        forceRefresh: Bool,
        onSectionLoaded: @Sendable (NewsCategory, [NewsArticle], GrabAllProgress) async -> Void
    ) async {
        let allCategories = NewsCategory.allCases
        var completed = 0
        var totalStories = 0

        // Fetch in gentle batches of 2 with 250ms spacing; honor cancellation immediately so
        // rapid country switches never trigger stale background 429 bursts.
        var index = 0
        while index < allCategories.count {
            guard !Task.isCancelled else { return }
            let batch = Array(allCategories[index..<min(index + 2, allCategories.count)])
            index += 2

            await withTaskGroup(of: (NewsCategory, [NewsArticle]).self) { group in
                for cat in batch {
                    group.addTask {
                        guard !Task.isCancelled else { return (cat, []) }
                        let result = try? await self.fetchSection(
                            edition: edition,
                            category: cat,
                            includeDirectRSS: includeDirectRSS,
                            customFeeds: customFeeds,
                            forceRefresh: forceRefresh
                        )
                        return (cat, result?.articles ?? [])
                    }
                }
                for await (cat, articles) in group {
                    guard !Task.isCancelled else { return }
                    completed += 1
                    totalStories += articles.count
                    let progress = GrabAllProgress(
                        completedSections: completed,
                        totalSections: allCategories.count,
                        totalStories: totalStories
                    )
                    await onSectionLoaded(cat, articles, progress)
                }
            }

            if index < allCategories.count {
                do {
                    try await Task.sleep(nanoseconds: 250_000_000)
                } catch {
                    return
                }
            }
        }
    }

    /// Live global news search scoped to the user's selected country/language edition.
    public func searchNews(query: String, edition: NewsEdition) async throws -> [NewsArticle] {
        guard let url = edition.googleNewsSearchURL(query: query) else { return [] }
        let data = try await fetchDataWithBackoff(url: url)
        let parsed = RSSParser.parse(
            data: data,
            defaultSourceName: "Google News",
            category: .top,
            editionID: edition.id,
            isDirectRSS: false
        )
        return StoryClusterer.mergeAndCluster(parsed)
    }

    // MARK: - Networking & Backoff

    private func fetchDataWithBackoff(url: URL, maxAttempts: Int = 3) async throws -> Data {
        var lastError: Error = URLError(.badServerResponse)
        for attempt in 0..<maxAttempts {
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse {
                    if http.statusCode == 429 || (500...599).contains(http.statusCode) {
                        lastError = URLError(.resourceUnavailable)
                        let delayNs = UInt64(400_000_000 * (attempt + 1) * (attempt + 1))
                        try? await Task.sleep(nanoseconds: delayNs)
                        continue
                    }
                    guard (200...299).contains(http.statusCode) else {
                        throw URLError(.badServerResponse)
                    }
                }
                return data
            } catch {
                lastError = error
                if attempt < maxAttempts - 1 {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
        }
        throw lastError
    }

    private func enrichTopDirectImages(_ articles: [NewsArticle], limit: Int) async -> [NewsArticle] {
        var updated = articles
        var indicesToEnrich: [Int] = []
        for (idx, item) in updated.enumerated() {
            if item.isDirectRSS && item.imageURLString == nil {
                if let cached = ogImageCache[item.urlString] {
                    updated[idx].imageURLString = cached
                } else if indicesToEnrich.count < limit {
                    indicesToEnrich.append(idx)
                }
            }
        }
        guard !indicesToEnrich.isEmpty else { return updated }

        await withTaskGroup(of: (Int, String?).self) { group in
            for idx in indicesToEnrich {
                guard let url = updated[idx].url else { continue }
                group.addTask {
                    let img = await ArticleExtractor.fetchOpenGraphImage(url: url)
                    return (idx, img)
                }
            }
            for await (idx, img) in group {
                if let img {
                    if ogImageCache.count >= maxOGCacheEntries {
                        ogImageCache.removeAll(keepingCapacity: true)
                    }
                    ogImageCache[updated[idx].urlString] = img
                    updated[idx].imageURLString = img
                }
            }
        }
        return updated
    }

    /// Strips identical image URLs repeated across 2+ distinct articles (typically a newsroom's
    /// default OG share logo rather than genuine article photography).
    private func stripRepeatedGenericImages(_ articles: [NewsArticle]) -> [NewsArticle] {
        var counts: [String: Int] = [:]
        for item in articles {
            if let img = item.imageURLString {
                counts[img, default: 0] += 1
            }
        }
        let repeated = Set(counts.filter { $0.value >= 2 }.keys)
        guard !repeated.isEmpty else { return articles }
        return articles.map { item in
            var copy = item
            if let img = copy.imageURLString, repeated.contains(img) {
                copy.imageURLString = nil
            }
            return copy
        }
    }

    // MARK: - Disk Cache

    private func cacheFileURL(editionID: String, category: NewsCategory) -> URL {
        let safeEdition = editionID.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appendingPathComponent("v4_\(safeEdition)_\(category.rawValue).json")
    }

    private func loadCache(editionID: String, category: NewsCategory) -> CachedFeedEnvelope? {
        let url = cacheFileURL(editionID: editionID, category: category)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedFeedEnvelope.self, from: data)
    }

    private func saveCache(editionID: String, category: NewsCategory, articles: [NewsArticle]) {
        let envelope = CachedFeedEnvelope(
            editionID: editionID,
            category: category,
            fetchedAt: Date(),
            articles: articles
        )
        let url = cacheFileURL(editionID: editionID, category: category)
        if let data = try? JSONEncoder().encode(envelope) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public func clearCache() {
        ogImageCache.removeAll()
        if let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}
