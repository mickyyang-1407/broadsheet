import Foundation
import Observation

private final class WeakStoreRef: @unchecked Sendable {
    weak var value: NewsStore?
    init(_ value: NewsStore?) { self.value = value }
}

public enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case headlines
    case saved

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class NewsStore {
    // MARK: - Navigation & Reading State (preserved seamlessly across fold/unfold/rotation/tabletop)
    public var activeTab: AppTab = .headlines
    public var currentEdition: NewsEdition
    public var selectedCategory: NewsCategory = .top
    public var selectedArticle: NewsArticle?
    /// True when the user explicitly tapped a story (distinguishes active reading from auto-preselected lead).
    public var hasExplicitSelection: Bool = false
    /// Active Reader Mode vs Web Mode toggle preserved across fold/unfold.
    public var readerShowsWebView: Bool = false
    /// Active Full Coverage outlet currently opened in the Reader (preserved across fold/unfold).
    public var activeOutletURLString: String?
    public var activeOutletTitle: String?
    public var activeOutletSource: String?

    public var feedScrollAnchorID: String?
    public var savedScrollAnchorID: String?

    // MARK: - Feed State
    public var articlesByCategory: [NewsCategory: [NewsArticle]] = [:]
    public var isLoadingCurrentSection: Bool = false
    public var isGrabbingAll: Bool = false
    public var grabAllProgress: GrabAllProgress?
    public var lastGrabSummary: String?
    public var lastUpdatedAt: Date?
    public var isShowingCachedData: Bool = false
    public var errorMessage: String?

    // MARK: - Live Global Search
    public var searchQuery: String = ""
    public var isSearching: Bool = false
    public var searchResults: [NewsArticle] = []
    private var searchTask: Task<Void, Never>?

    // MARK: - Saved Bookmarks, Read History, Recent Editions & Optional Custom Feeds
    public var savedArticles: [NewsArticle] = []
    public var readArticleIDs: Set<String> = []
    private var readArticleOrder: [String] = []
    public var recentEditions: [NewsEdition] = []
    public var customFeeds: [CustomFeed] = []

    // MARK: - Preferences (UserDefaults)
    public var autoGrabAllOnLaunch: Bool {
        didSet { defaults.set(autoGrabAllOnLaunch, forKey: Keys.autoGrabAllOnLaunch) }
    }
    public var includeDirectRSS: Bool {
        didSet { defaults.set(includeDirectRSS, forKey: Keys.includeDirectRSS) }
    }
    public var defaultReaderMode: Bool {
        didSet { defaults.set(defaultReaderMode, forKey: Keys.defaultReaderMode) }
    }
    public var readerFontScale: Double {
        didSet { defaults.set(readerFontScale, forKey: Keys.readerFontScale) }
    }
    public var readerFontFamily: ReaderFontFamily {
        didSet { defaults.set(readerFontFamily.rawValue, forKey: Keys.readerFontFamily) }
    }
    public var readerPaperTheme: ReaderPaperTheme {
        didSet { defaults.set(readerPaperTheme.rawValue, forKey: Keys.readerPaperTheme) }
    }
    public var readerLineSpacing: ReaderLineSpacing {
        didSet { defaults.set(readerLineSpacing.rawValue, forKey: Keys.readerLineSpacing) }
    }
    public var adBlockerEnabled: Bool {
        didSet { defaults.set(adBlockerEnabled, forKey: Keys.adBlockerEnabled) }
    }
    /// User-resizable sidebar width ratio on unfolded Duo / iPad (default 0.38, range 0.25...0.60).
    public var sidebarWidthRatio: Double {
        didSet { defaults.set(sidebarWidthRatio, forKey: Keys.sidebarWidthRatio) }
    }

    // MARK: - Extracted Reader Cache (LRU capped in-memory + disk-persisted for Saved articles)
    public var extractedCache: [String: ExtractedArticle] = [:]
    public var offlineBodyURLs: Set<String> = []
    private var extractedOrder: [String] = []
    private let maxInMemoryExtracted = 80

    // MARK: - Private
    private let fetcher: NewsFetcher
    private let defaults: UserDefaults
    private let storageDirectory: URL
    private let savedBodiesDirectory: URL
    private var grabAllTask: Task<Void, Never>?
    private var sectionLoadTask: Task<(articles: [NewsArticle], isFromCache: Bool), Error>?
    private var hasBootstrapped = false

    private enum Keys {
        static let editionJSON = "broadsheet.edition.json"
        static let recentEditionsJSON = "broadsheet.edition.recent.v2"
        static let autoGrabAllOnLaunch = "broadsheet.pref.autoGrabAll"
        static let includeDirectRSS = "broadsheet.pref.includeDirectRSS"
        static let defaultReaderMode = "broadsheet.pref.defaultReaderMode"
        static let readerFontScale = "broadsheet.pref.readerFontScale"
        static let readerFontFamily = "broadsheet.pref.readerFontFamily"
        static let readerPaperTheme = "broadsheet.pref.readerPaperTheme"
        static let readerLineSpacing = "broadsheet.pref.readerLineSpacing"
        static let adBlockerEnabled = "broadsheet.pref.adBlockerEnabled"
        static let sidebarWidthRatio = "broadsheet.pref.sidebarWidthRatio"
        static let readArticleOrder = "broadsheet.history.readIDs"
    }

    public init(fetcher: NewsFetcher = .shared, defaults: UserDefaults = .standard) {
        self.fetcher = fetcher
        self.defaults = defaults

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.storageDirectory = appSupport.appendingPathComponent("Broadsheet", isDirectory: true)
        self.savedBodiesDirectory = storageDirectory.appendingPathComponent("saved_bodies", isDirectory: true)
        try? FileManager.default.createDirectory(at: savedBodiesDirectory, withIntermediateDirectories: true)

        self.autoGrabAllOnLaunch = defaults.object(forKey: Keys.autoGrabAllOnLaunch) as? Bool ?? true
        self.includeDirectRSS = defaults.object(forKey: Keys.includeDirectRSS) as? Bool ?? true
        let initialReaderMode = defaults.object(forKey: Keys.defaultReaderMode) as? Bool ?? true
        self.defaultReaderMode = initialReaderMode
        let savedScale = defaults.double(forKey: Keys.readerFontScale)
        self.readerFontScale = savedScale > 0 ? savedScale : 1.0
        self.readerFontFamily = defaults.string(forKey: Keys.readerFontFamily).flatMap(ReaderFontFamily.init(rawValue:)) ?? .nytBroadsheet
        self.readerPaperTheme = defaults.string(forKey: Keys.readerPaperTheme).flatMap(ReaderPaperTheme.init(rawValue:)) ?? .system
        self.readerLineSpacing = defaults.string(forKey: Keys.readerLineSpacing).flatMap(ReaderLineSpacing.init(rawValue:)) ?? .comfortable
        self.adBlockerEnabled = defaults.object(forKey: Keys.adBlockerEnabled) as? Bool ?? true
        let savedRatio = defaults.double(forKey: Keys.sidebarWidthRatio)
        self.sidebarWidthRatio = (savedRatio >= 0.24 && savedRatio <= 0.62) ? savedRatio : 0.38
        self.readerShowsWebView = !initialReaderMode

        let initialEdition: NewsEdition
        if let data = defaults.data(forKey: Keys.editionJSON),
           let decoded = try? JSONDecoder().decode(NewsEdition.self, from: data) {
            initialEdition = decoded
        } else {
            initialEdition = NewsEdition.autoDetected()
        }
        self.currentEdition = initialEdition

        if let recentData = defaults.data(forKey: Keys.recentEditionsJSON),
           let decodedRecent = try? JSONDecoder().decode([NewsEdition].self, from: recentData),
           !decodedRecent.isEmpty {
            self.recentEditions = decodedRecent
        } else {
            self.recentEditions = [initialEdition]
        }

        self.savedArticles = Self.loadJSON([NewsArticle].self, from: storageDirectory.appendingPathComponent("saved.json")) ?? []
        self.customFeeds = Self.loadJSON([CustomFeed].self, from: storageDirectory.appendingPathComponent("custom_feeds.json")) ?? []
        let storedRead = defaults.stringArray(forKey: Keys.readArticleOrder) ?? []
        self.readArticleOrder = storedRead
        self.readArticleIDs = Set(storedRead)
        var initialOffline = Set<String>()
        for saved in self.savedArticles {
            let bodyURL = Self.savedBodyFileURL(for: saved.urlString, in: savedBodiesDirectory)
            if FileManager.default.fileExists(atPath: bodyURL.path) {
                initialOffline.insert(saved.urlString)
            }
        }
        self.offlineBodyURLs = initialOffline
    }

    // MARK: - Computed Properties

    public var currentArticles: [NewsArticle] {
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return searchResults
        }
        return articlesByCategory[selectedCategory] ?? []
    }

    // MARK: - Selection Helpers (preserves Reader state across fold/unfold)

    public func openArticle(_ article: NewsArticle, explicit: Bool, outletOverride: RelatedCoverage? = nil) {
        let isNewArticle = (selectedArticle?.id != article.id)
        if isNewArticle {
            selectedArticle = article
            readerShowsWebView = !defaultReaderMode
        }
        if let outlet = outletOverride {
            activeOutletURLString = outlet.urlString
            activeOutletTitle = outlet.title
            activeOutletSource = outlet.sourceName
        } else if isNewArticle || explicit {
            activeOutletURLString = article.urlString
            activeOutletTitle = article.title
            activeOutletSource = article.sourceName
        }
        if explicit {
            hasExplicitSelection = true
            markAsRead(article)
        }
    }

    public func isRead(_ article: NewsArticle) -> Bool {
        readArticleIDs.contains(article.id)
    }

    public func markAsRead(_ article: NewsArticle) {
        guard !readArticleIDs.contains(article.id) else { return }
        readArticleIDs.insert(article.id)
        readArticleOrder.append(article.id)
        if readArticleOrder.count > 400 {
            let overflow = readArticleOrder.count - 400
            let dropped = readArticleOrder.prefix(overflow)
            readArticleOrder.removeFirst(overflow)
            for id in dropped { readArticleIDs.remove(id) }
        }
        defaults.set(readArticleOrder, forKey: Keys.readArticleOrder)
    }

    public func nextArticle(after article: NewsArticle) -> NewsArticle? {
        let list = activeTab == .saved ? savedArticles : currentArticles
        guard let idx = list.firstIndex(where: { $0.id == article.id }), idx + 1 < list.count else {
            return nil
        }
        return list[idx + 1]
    }

    public func hasOfflineBody(for article: NewsArticle) -> Bool {
        extractedCache[article.urlString] != nil || offlineBodyURLs.contains(article.urlString)
    }

    public func resetSidebarWidth() {
        sidebarWidthRatio = 0.38
    }

    public func switchActiveOutlet(urlString: String, title: String, source: String) {
        activeOutletURLString = urlString
        activeOutletTitle = title
        activeOutletSource = source
    }

    // MARK: - Lifecycle

    public func bootstrapIfNeeded() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        await loadCurrentSection(forceRefresh: false)
        if autoGrabAllOnLaunch {
            startGrabAll(forceRefresh: false)
        }
    }

    // MARK: - Fetching

    public func loadCurrentSection(forceRefresh: Bool) async {
        sectionLoadTask?.cancel()
        let edition = currentEdition
        let category = selectedCategory
        isLoadingCurrentSection = true
        errorMessage = nil

        let localFetcher = fetcher
        let includeDirect = includeDirectRSS
        let feeds = customFeeds

        let task = Task {
            try await localFetcher.fetchSection(
                edition: edition,
                category: category,
                includeDirectRSS: includeDirect,
                customFeeds: feeds,
                forceRefresh: forceRefresh
            )
        }
        sectionLoadTask = task

        do {
            let result = try await task.value
            guard !Task.isCancelled, currentEdition.id == edition.id, selectedCategory == category else { return }
            articlesByCategory[category] = result.articles
            isShowingCachedData = result.isFromCache
            lastUpdatedAt = Date()
            if selectedArticle == nil, let first = result.articles.first {
                openArticle(first, explicit: false)
            }
            isLoadingCurrentSection = false
        } catch is CancellationError {
            return
        } catch {
            guard currentEdition.id == edition.id, selectedCategory == category else { return }
            if (articlesByCategory[category] ?? []).isEmpty {
                errorMessage = error.localizedDescription
            }
            isLoadingCurrentSection = false
        }
    }

    public func startGrabAll(forceRefresh: Bool = true) {
        grabAllTask?.cancel()
        let edition = currentEdition
        let includeDirect = includeDirectRSS
        let feeds = customFeeds

        isGrabbingAll = true
        grabAllProgress = GrabAllProgress(completedSections: 0, totalSections: NewsCategory.allCases.count, totalStories: 0)
        errorMessage = nil

        let localFetcher = fetcher
        grabAllTask = Task { @MainActor [weak self] in
            let weakRef = WeakStoreRef(self)
            await localFetcher.grabAllSections(
                edition: edition,
                includeDirectRSS: includeDirect,
                customFeeds: feeds,
                forceRefresh: forceRefresh
            ) { category, articles, progress in
                await MainActor.run {
                    guard let store = weakRef.value, store.currentEdition.id == edition.id else { return }
                    if !articles.isEmpty {
                        store.articlesByCategory[category] = articles
                    }
                    store.grabAllProgress = progress
                    if store.selectedArticle == nil, category == store.selectedCategory, let first = articles.first {
                        store.openArticle(first, explicit: false)
                    }
                }
            }

            guard let store = weakRef.value, !Task.isCancelled, store.currentEdition.id == edition.id else { return }
            let loadedSections = store.articlesByCategory.values.filter { !$0.isEmpty }.count
            let totalCount = store.articlesByCategory.values.reduce(0) { $0 + $1.count }
            store.isGrabbingAll = false
            store.lastUpdatedAt = Date()
            store.isShowingCachedData = false
            if totalCount > 0 {
                let format = NSLocalizedString("status.grabbed_summary", comment: "")
                store.lastGrabSummary = String(format: format, loadedSections, totalCount)
            }
        }
    }

    public func selectCategory(_ category: NewsCategory) {
        selectedCategory = category
        feedScrollAnchorID = nil
        if (articlesByCategory[category] ?? []).isEmpty {
            Task { await loadCurrentSection(forceRefresh: false) }
        }
    }

    public func switchEdition(_ edition: NewsEdition) {
        guard edition.id != currentEdition.id else { return }
        grabAllTask?.cancel()
        sectionLoadTask?.cancel()
        currentEdition = edition
        articlesByCategory = [:]
        selectedArticle = nil
        hasExplicitSelection = false
        activeOutletURLString = nil
        activeOutletTitle = nil
        activeOutletSource = nil
        feedScrollAnchorID = nil
        lastGrabSummary = nil
        errorMessage = nil

        if let data = try? JSONEncoder().encode(edition) {
            defaults.set(data, forKey: Keys.editionJSON)
        }

        recentEditions.removeAll { $0.id == edition.id }
        recentEditions.insert(edition, at: 0)
        if recentEditions.count > 6 {
            recentEditions = Array(recentEditions.prefix(6))
        }
        if let recentData = try? JSONEncoder().encode(recentEditions) {
            defaults.set(recentData, forKey: Keys.recentEditionsJSON)
        }

        Task {
            await loadCurrentSection(forceRefresh: false)
            startGrabAll(forceRefresh: false)
        }
    }

    public func detectMyCountryAndSwitch() {
        switchEdition(NewsEdition.autoDetected())
    }

    // MARK: - Search

    public func updateSearch(_ query: String) {
        searchQuery = query
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        let edition = currentEdition
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            do {
                let results = try await fetcher.searchNews(query: trimmed, edition: edition)
                guard !Task.isCancelled else { return }
                searchResults = results
            } catch {
                if !Task.isCancelled {
                    searchResults = []
                }
            }
            isSearching = false
        }
    }

    // MARK: - Reader Cache & Offline Persistence

    public func cachedExtractedArticle(for urlString: String) -> ExtractedArticle? {
        if let mem = extractedCache[urlString] {
            return mem
        }
        let diskURL = savedBodyFileURL(for: urlString)
        if let disk = Self.loadJSON(ExtractedArticle.self, from: diskURL) {
            storeExtractedArticle(disk, for: urlString, persistIfSaved: false)
            return disk
        }
        return nil
    }

    public func storeExtractedArticle(_ extracted: ExtractedArticle, for urlString: String, persistIfSaved: Bool = true) {
        extractedCache[urlString] = extracted
        extractedOrder.removeAll { $0 == urlString }
        extractedOrder.append(urlString)
        while extractedOrder.count > maxInMemoryExtracted {
            let oldest = extractedOrder.removeFirst()
            extractedCache.removeValue(forKey: oldest)
        }
        if persistIfSaved && savedArticles.contains(where: { $0.urlString == urlString }) {
            offlineBodyURLs.insert(urlString)
            Self.saveJSONAsync(extracted, to: savedBodyFileURL(for: urlString))
        }
    }

    public func updateArticleImage(urlString: String, imageURLString: String) {
        guard !imageURLString.isEmpty, !RSSParser.isLikelyGenericLogoURL(imageURLString) else { return }
        for (cat, list) in articlesByCategory {
            if let idx = list.firstIndex(where: { $0.urlString == urlString }), list[idx].imageURLString == nil {
                var copy = list
                copy[idx].imageURLString = imageURLString
                articlesByCategory[cat] = copy
            }
        }
    }

    // MARK: - Bookmarks (True Offline Persistence)

    public func isSaved(_ article: NewsArticle) -> Bool {
        savedArticles.contains(where: { $0.id == article.id || $0.urlString == article.urlString })
    }

    public func toggleSave(_ article: NewsArticle) {
        if let idx = savedArticles.firstIndex(where: { $0.id == article.id || $0.urlString == article.urlString }) {
            let removed = savedArticles.remove(at: idx)
            offlineBodyURLs.remove(removed.urlString)
            let targetURL = savedBodyFileURL(for: removed.urlString)
            Task.detached(priority: .utility) {
                try? FileManager.default.removeItem(at: targetURL)
            }
        } else {
            savedArticles.insert(article, at: 0)
            // Persist extracted body for true offline reading
            if let cached = extractedCache[article.urlString] {
                offlineBodyURLs.insert(article.urlString)
                Self.saveJSONAsync(cached, to: savedBodyFileURL(for: article.urlString))
            } else if let url = article.url, !article.isGoogleNewsRedirect {
                Task {
                    if let body = try? await ArticleExtractor.fetchAndExtract(url: url, fallbackTitle: article.title),
                       !body.paragraphs.isEmpty {
                        await MainActor.run {
                            self.storeExtractedArticle(body, for: article.urlString, persistIfSaved: true)
                        }
                    }
                }
            }
        }
        Self.saveJSONAsync(savedArticles, to: storageDirectory.appendingPathComponent("saved.json"))
    }

    private func savedBodyFileURL(for urlString: String) -> URL {
        Self.savedBodyFileURL(for: urlString, in: savedBodiesDirectory)
    }

    private static func savedBodyFileURL(for urlString: String, in directory: URL) -> URL {
        var hash: UInt64 = 1469598103934665603
        for byte in urlString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return directory.appendingPathComponent("\(String(hash, radix: 16)).json")
    }

    // MARK: - Custom RSS Feeds & OPML (HTTPS + SSRF Guard)

    public func addCustomFeed(name: String, urlString: String, category: NewsCategory) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !Self.isDisallowedPrivateHost(host) else {
            return false
        }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? host
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let feed = CustomFeed(name: resolvedName, urlString: trimmed, category: category)
        customFeeds.append(feed)
        Self.saveJSON(customFeeds, to: storageDirectory.appendingPathComponent("custom_feeds.json"))
        return true
    }

    public static func isDisallowedPrivateHost(_ host: String) -> Bool {
        if host == "localhost" || host == "::1" || host.hasSuffix(".local") || host.hasSuffix(".internal") {
            return true
        }
        let privatePrefixes = ["127.", "10.", "192.168.", "169.254.", "0."]
        if privatePrefixes.contains(where: { host.hasPrefix($0) }) {
            return true
        }
        // RFC1918 172.16.0.0/12
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    public func removeCustomFeed(id: UUID) {
        customFeeds.removeAll { $0.id == id }
        Self.saveJSON(customFeeds, to: storageDirectory.appendingPathComponent("custom_feeds.json"))
    }

    public func exportOPMLString() -> String {
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<opml version=\"2.0\">",
            "  <head><title>Broadsheet Subscriptions (\(xmlEscape(currentEdition.englishName)))</title></head>",
            "  <body>"
        ]
        for feed in currentEdition.directFeeds {
            lines.append("    <outline type=\"rss\" text=\"\(xmlEscape(feed.name))\" xmlUrl=\"\(xmlEscape(feed.urlString))\" category=\"\(feed.category.rawValue)\"/>")
        }
        for feed in customFeeds where feed.isEnabled {
            lines.append("    <outline type=\"rss\" text=\"\(xmlEscape(feed.name))\" xmlUrl=\"\(xmlEscape(feed.urlString))\" category=\"\(feed.category.rawValue)\"/>")
        }
        lines.append("  </body>")
        lines.append("</opml>")
        return lines.joined(separator: "\n")
    }

    public func clearAllCaches() async {
        await fetcher.clearCache()
        extractedCache.removeAll()
        extractedOrder.removeAll()
        EditorialImageCache.shared.clear()
    }

    // MARK: - Keyboard Story Navigation

    public func selectNextStory() {
        let list = activeTab == .saved ? savedArticles : currentArticles
        guard !list.isEmpty else { return }
        guard let current = selectedArticle,
              let idx = list.firstIndex(where: { $0.id == current.id }) else {
            if let first = list.first { openArticle(first, explicit: true) }
            return
        }
        openArticle(list[min(idx + 1, list.count - 1)], explicit: true)
    }

    public func selectPreviousStory() {
        let list = activeTab == .saved ? savedArticles : currentArticles
        guard !list.isEmpty else { return }
        guard let current = selectedArticle,
              let idx = list.firstIndex(where: { $0.id == current.id }) else {
            if let first = list.first { openArticle(first, explicit: true) }
            return
        }
        openArticle(list[max(idx - 1, 0)], explicit: true)
    }

    // MARK: - Helpers

    private func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func saveJSONAsync<T: Encodable & Sendable>(_ value: T, to url: URL) {
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(value) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func saveJSON<T: Encodable>(_ value: T, to url: URL) {
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
