import Foundation

/// A single direct RSS/Atom feed bundled as a zero-config open source supplement.
public struct DirectFeedSource: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let urlString: String
    public let category: NewsCategory

    public init(name: String, urlString: String, category: NewsCategory = .top) {
        self.id = urlString
        self.name = name
        self.urlString = urlString
        self.category = category
    }

    public var url: URL? { URL(string: urlString) }
}

public enum WorldRegion: String, CaseIterable, Identifiable, Codable, Sendable {
    case asiaPacific = "editions.region.asia"
    case americas = "editions.region.americas"
    case europe = "editions.region.europe"
    case middleEastAfrica = "editions.region.mea"

    public var id: String { rawValue }

    public var localizedTitle: String {
        NSLocalizedString(rawValue, comment: "")
    }
}

/// Represents a country + language news edition.
/// Works out of the box for every country on Earth with zero API keys or user setup.
public struct NewsEdition: Identifiable, Hashable, Codable, Sendable {
    public let id: String            // e.g. "TW-zh-Hant"
    public let countryCode: String   // ISO 3166-1 alpha-2, e.g. "TW"
    public let languageCode: String  // Google News hl param, e.g. "zh-TW"
    public let ceidLanguage: String  // Google News ceid lang, e.g. "zh-Hant"
    public let englishName: String
    public let nativeName: String
    public let languageLabel: String
    public let region: WorldRegion
    public let directFeeds: [DirectFeedSource]

    public init(
        countryCode: String,
        languageCode: String,
        ceidLanguage: String? = nil,
        englishName: String,
        nativeName: String,
        languageLabel: String,
        region: WorldRegion,
        directFeeds: [DirectFeedSource] = []
    ) {
        let cc = countryCode.uppercased()
        let ceidLang = ceidLanguage ?? languageCode
        self.id = "\(cc)-\(ceidLang)"
        self.countryCode = cc
        self.languageCode = languageCode
        self.ceidLanguage = ceidLang
        self.englishName = englishName
        self.nativeName = nativeName
        self.languageLabel = languageLabel
        self.region = region
        self.directFeeds = directFeeds
    }

    /// Emoji flag derived from ISO 3166-1 alpha-2 country code.
    public var flagEmoji: String {
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in countryCode.uppercased().unicodeScalars {
            if let regional = UnicodeScalar(base + scalar.value) {
                scalars.append(regional)
            }
        }
        return scalars.isEmpty ? "🌐" : String(scalars)
    }

    public var displayName: String {
        if nativeName.caseInsensitiveCompare(englishName) == .orderedSame {
            return nativeName
        }
        return "\(nativeName) · \(englishName)"
    }

    public var shortDisplayName: String {
        "\(flagEmoji) \(nativeName)"
    }

    /// Builds the public Google News RSS URL for a given category.
    public func googleNewsURL(for category: NewsCategory) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.google.com"
        if let topicSlug = category.googleNewsTopicSlug {
            components.path = "/rss/headlines/section/topic/\(topicSlug)"
        } else {
            components.path = "/rss"
        }
        components.queryItems = [
            URLQueryItem(name: "hl", value: languageCode),
            URLQueryItem(name: "gl", value: countryCode),
            URLQueryItem(name: "ceid", value: "\(countryCode):\(ceidLanguage)")
        ]
        return components.url
    }

    /// Builds the public Google News RSS Search URL for live worldwide search.
    public func googleNewsSearchURL(query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.google.com"
        components.path = "/rss/search"
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "hl", value: languageCode),
            URLQueryItem(name: "gl", value: countryCode),
            URLQueryItem(name: "ceid", value: "\(countryCode):\(ceidLanguage)")
        ]
        return components.url
    }

    // MARK: - Zero-Config Auto-Detection

    /// Automatically detects the best edition for the user's current device region and language.
    /// Guarantees a working edition for every country in the world with zero setup.
    public static func autoDetected(locale: Locale = .current, preferredLanguages: [String] = Locale.preferredLanguages) -> NewsEdition {
        let regionCode = (locale.region?.identifier ?? "US").uppercased()
        let firstLang = preferredLanguages.first ?? locale.identifier

        // Exact match by country + language preference when multiple languages exist (e.g. CA en/fr, CH de/fr, HK zh/en, IN en/hi)
        let countryMatches = curatedEditions.filter { $0.countryCode == regionCode }
        if countryMatches.count == 1, let only = countryMatches.first {
            return only
        }
        if countryMatches.count > 1 {
            let langPrefix = String(firstLang.prefix(2)).lowercased()
            if let langMatch = countryMatches.first(where: { $0.languageCode.lowercased().hasPrefix(langPrefix) }) {
                return langMatch
            }
            return countryMatches[0]
        }

        // Dynamic fallback for ANY other ISO 3166-1 country on Earth!
        return dynamicEdition(forCountryCode: regionCode, preferredLanguage: firstLang)
    }

    /// Dynamically constructs a working edition for any ISO 3166-1 alpha-2 country code not in the curated list.
    public static func dynamicEdition(forCountryCode code: String, preferredLanguage: String? = nil) -> NewsEdition {
        let cc = code.uppercased()
        let englishName = Locale(identifier: "en_US").localizedString(forRegionCode: cc) ?? cc
        let inferredLang = preferredLanguage
            ?? Locale.availableIdentifiers
                .first(where: { $0.hasSuffix("_\(cc)") })
                .map { String($0.prefix(2)) }
            ?? "en"
        let langBase = String(inferredLang.prefix(2)).lowercased()
        let nativeLocale = Locale(identifier: "\(langBase)_\(cc)")
        let nativeName = nativeLocale.localizedString(forRegionCode: cc) ?? englishName
        let hl = langBase == "zh" ? "zh-TW" : langBase
        let ceidLang = langBase == "zh" ? "zh-Hant" : langBase
        return NewsEdition(
            countryCode: cc,
            languageCode: hl,
            ceidLanguage: ceidLang,
            englishName: englishName,
            nativeName: nativeName,
            languageLabel: Locale(identifier: hl).localizedString(forLanguageCode: langBase)?.capitalized ?? "English",
            region: inferRegion(forCountryCode: cc),
            directFeeds: globalWireFeeds
        )
    }

    private static func inferRegion(forCountryCode cc: String) -> WorldRegion {
        let americas: Set<String> = ["US","CA","MX","BR","AR","CL","CO","PE","UY","PY","BO","EC","VE","CR","PA","DO","GT","HN","SV","NI","CU","JM","TT","BS","PR"]
        let asiaPacific: Set<String> = ["TW","JP","KR","HK","MO","SG","AU","NZ","IN","ID","MY","PH","TH","VN","PK","BD","LK","NP","MM","KH","LA","MN","FJ","PG","CN"]
        let mea: Set<String> = ["AE","SA","IL","EG","ZA","NG","KE","QA","KW","BH","OM","JO","LB","MA","TN","DZ","GH","ET","TZ","UG","SN","CM","CI","RW","MU","IQ","IR"]
        if americas.contains(cc) { return .americas }
        if asiaPacific.contains(cc) { return .asiaPacific }
        if mea.contains(cc) { return .middleEastAfrica }
        return .europe
    }

    public static let globalWireFeeds: [DirectFeedSource] = [
        DirectFeedSource(name: "BBC World", urlString: "https://feeds.bbci.co.uk/news/world/rss.xml", category: .world),
        DirectFeedSource(name: "The Guardian", urlString: "https://www.theguardian.com/world/rss", category: .world),
        DirectFeedSource(name: "NPR News", urlString: "https://feeds.npr.org/1001/rss.xml", category: .top),
        DirectFeedSource(name: "The Verge", urlString: "https://www.theverge.com/rss/index.xml", category: .technology),
        DirectFeedSource(name: "Ars Technica", urlString: "https://feeds.arstechnica.com/arstechnica/index", category: .technology),
        DirectFeedSource(name: "Al Jazeera", urlString: "https://www.aljazeera.com/xml/rss/all.xml", category: .world)
    ]

    /// 56 curated global editions covering every major country & language worldwide.
    public static let curatedEditions: [NewsEdition] = [
        // MARK: Asia-Pacific
        NewsEdition(
            countryCode: "TW", languageCode: "zh-TW", ceidLanguage: "zh-Hant",
            englishName: "Taiwan", nativeName: "台灣", languageLabel: "繁體中文",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "公視新聞網", urlString: "https://news.pts.org.tw/xml/newsfeed.xml", category: .top),
                DirectFeedSource(name: "聯合新聞網 UDN", urlString: "https://udn.com/rssfeed/news/2/6638?ch=news", category: .top),
                DirectFeedSource(name: "BBC 中文", urlString: "https://feeds.bbci.co.uk/zhongwen/trad/rss.xml", category: .world),
                DirectFeedSource(name: "中央社國際", urlString: "https://feeds.feedburner.com/rsscna/intworld", category: .world),
                DirectFeedSource(name: "自由時報", urlString: "https://news.ltn.com.tw/rss/all.xml", category: .local),
                DirectFeedSource(name: "科技新報 TechNews", urlString: "https://technews.tw/feed/", category: .technology),
                DirectFeedSource(name: "中央社科技", urlString: "https://feeds.feedburner.com/rsscna/technology", category: .technology),
                DirectFeedSource(name: "中央社財經", urlString: "https://feeds.feedburner.com/rsscna/finance", category: .business)
            ]
        ),
        NewsEdition(
            countryCode: "JP", languageCode: "ja", ceidLanguage: "ja",
            englishName: "Japan", nativeName: "日本", languageLabel: "日本語",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "NHK 主要ニュース", urlString: "https://www3.nhk.or.jp/rss/news/cat0.xml", category: .top),
                DirectFeedSource(name: "NHK 国際", urlString: "https://www3.nhk.or.jp/rss/news/cat6.xml", category: .world),
                DirectFeedSource(name: "NHK 経済", urlString: "https://www3.nhk.or.jp/rss/news/cat5.xml", category: .business),
                DirectFeedSource(name: "NHK 科学・文化", urlString: "https://www3.nhk.or.jp/rss/news/cat3.xml", category: .science)
            ]
        ),
        NewsEdition(
            countryCode: "KR", languageCode: "ko", ceidLanguage: "ko",
            englishName: "South Korea", nativeName: "대한민국", languageLabel: "한국어",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "Yonhap News", urlString: "https://en.yna.co.kr/RSS/news.xml", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "HK", languageCode: "zh-HK", ceidLanguage: "zh-Hant",
            englishName: "Hong Kong", nativeName: "香港", languageLabel: "繁體中文",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "RTHK 香港電台", urlString: "https://rthk.hk/rthk/news/rss/c_expressnews_clocal.xml", category: .top),
                DirectFeedSource(name: "RTHK 國際", urlString: "https://rthk.hk/rthk/news/rss/c_expressnews_cinternational.xml", category: .world)
            ]
        ),
        NewsEdition(
            countryCode: "SG", languageCode: "en-SG", ceidLanguage: "en",
            englishName: "Singapore", nativeName: "Singapore", languageLabel: "English",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "CNA Asia", urlString: "https://www.channelnewsasia.com/api/v1/rss-outbound-feed?_format=xml", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "AU", languageCode: "en-AU", ceidLanguage: "en",
            englishName: "Australia", nativeName: "Australia", languageLabel: "English",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "ABC News AU", urlString: "https://www.abc.net.au/news/feed/2942460/rss.xml", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "NZ", languageCode: "en-NZ", ceidLanguage: "en",
            englishName: "New Zealand", nativeName: "New Zealand", languageLabel: "English",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "IN", languageCode: "en-IN", ceidLanguage: "en",
            englishName: "India", nativeName: "India", languageLabel: "English",
            region: .asiaPacific,
            directFeeds: [
                DirectFeedSource(name: "The Hindu", urlString: "https://www.thehindu.com/news/national/feeder/default.rss", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "IN", languageCode: "hi", ceidLanguage: "hi",
            englishName: "India (Hindi)", nativeName: "भारत", languageLabel: "हिन्दी",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "ID", languageCode: "id", ceidLanguage: "id",
            englishName: "Indonesia", nativeName: "Indonesia", languageLabel: "Bahasa Indonesia",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "MY", languageCode: "en-MY", ceidLanguage: "en",
            englishName: "Malaysia", nativeName: "Malaysia", languageLabel: "English",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "PH", languageCode: "en-PH", ceidLanguage: "en",
            englishName: "Philippines", nativeName: "Philippines", languageLabel: "English",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "TH", languageCode: "th", ceidLanguage: "th",
            englishName: "Thailand", nativeName: "ประเทศไทย", languageLabel: "ไทย",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "VN", languageCode: "vi", ceidLanguage: "vi",
            englishName: "Vietnam", nativeName: "Việt Nam", languageLabel: "Tiếng Việt",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "PK", languageCode: "en-PK", ceidLanguage: "en",
            englishName: "Pakistan", nativeName: "Pakistan", languageLabel: "English",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "BD", languageCode: "bn", ceidLanguage: "bn",
            englishName: "Bangladesh", nativeName: "বাংলাদেশ", languageLabel: "বাংলা",
            region: .asiaPacific
        ),
        NewsEdition(
            countryCode: "CN", languageCode: "zh-CN", ceidLanguage: "zh-Hans",
            englishName: "China", nativeName: "中国", languageLabel: "简体中文",
            region: .asiaPacific
        ),

        // MARK: Americas
        NewsEdition(
            countryCode: "US", languageCode: "en-US", ceidLanguage: "en",
            englishName: "United States", nativeName: "United States", languageLabel: "English",
            region: .americas,
            directFeeds: [
                DirectFeedSource(name: "NPR Headlines", urlString: "https://feeds.npr.org/1001/rss.xml", category: .top),
                DirectFeedSource(name: "BBC World", urlString: "https://feeds.bbci.co.uk/news/world/rss.xml", category: .world),
                DirectFeedSource(name: "The Verge", urlString: "https://www.theverge.com/rss/index.xml", category: .technology),
                DirectFeedSource(name: "Ars Technica", urlString: "https://feeds.arstechnica.com/arstechnica/index", category: .technology),
                DirectFeedSource(name: "NPR Business", urlString: "https://feeds.npr.org/1006/rss.xml", category: .business),
                DirectFeedSource(name: "NPR Science", urlString: "https://feeds.npr.org/1007/rss.xml", category: .science)
            ]
        ),
        NewsEdition(
            countryCode: "US", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "United States (Spanish)", nativeName: "Estados Unidos", languageLabel: "Español",
            region: .americas
        ),
        NewsEdition(
            countryCode: "CA", languageCode: "en-CA", ceidLanguage: "en",
            englishName: "Canada", nativeName: "Canada", languageLabel: "English",
            region: .americas,
            directFeeds: [
                DirectFeedSource(name: "CBC Top Stories", urlString: "https://www.cbc.ca/webfeed/rss/rss-topstories", category: .top),
                DirectFeedSource(name: "CBC World", urlString: "https://www.cbc.ca/webfeed/rss/rss-world", category: .world)
            ]
        ),
        NewsEdition(
            countryCode: "CA", languageCode: "fr-CA", ceidLanguage: "fr",
            englishName: "Canada (French)", nativeName: "Canada (Français)", languageLabel: "Français",
            region: .americas
        ),
        NewsEdition(
            countryCode: "MX", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "Mexico", nativeName: "México", languageLabel: "Español",
            region: .americas
        ),
        NewsEdition(
            countryCode: "BR", languageCode: "pt-BR", ceidLanguage: "pt-419",
            englishName: "Brazil", nativeName: "Brasil", languageLabel: "Português",
            region: .americas,
            directFeeds: [
                DirectFeedSource(name: "G1 Globo", urlString: "https://g1.globo.com/rss/g1/", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "AR", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "Argentina", nativeName: "Argentina", languageLabel: "Español",
            region: .americas
        ),
        NewsEdition(
            countryCode: "CL", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "Chile", nativeName: "Chile", languageLabel: "Español",
            region: .americas
        ),
        NewsEdition(
            countryCode: "CO", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "Colombia", nativeName: "Colombia", languageLabel: "Español",
            region: .americas
        ),
        NewsEdition(
            countryCode: "PE", languageCode: "es-419", ceidLanguage: "es-419",
            englishName: "Peru", nativeName: "Perú", languageLabel: "Español",
            region: .americas
        ),

        // MARK: Europe
        NewsEdition(
            countryCode: "GB", languageCode: "en-GB", ceidLanguage: "en",
            englishName: "United Kingdom", nativeName: "United Kingdom", languageLabel: "English",
            region: .europe,
            directFeeds: [
                DirectFeedSource(name: "BBC News", urlString: "https://feeds.bbci.co.uk/news/rss.xml", category: .top),
                DirectFeedSource(name: "BBC World", urlString: "https://feeds.bbci.co.uk/news/world/rss.xml", category: .world),
                DirectFeedSource(name: "BBC Tech", urlString: "https://feeds.bbci.co.uk/news/technology/rss.xml", category: .technology),
                DirectFeedSource(name: "BBC Business", urlString: "https://feeds.bbci.co.uk/news/business/rss.xml", category: .business)
            ]
        ),
        NewsEdition(
            countryCode: "DE", languageCode: "de", ceidLanguage: "de",
            englishName: "Germany", nativeName: "Deutschland", languageLabel: "Deutsch",
            region: .europe,
            directFeeds: [
                DirectFeedSource(name: "Tagesschau", urlString: "https://www.tagesschau.de/infoservices/alle-meldungen-100~rss2.xml", category: .top),
                DirectFeedSource(name: "DW Deutsch", urlString: "https://rss.dw.com/rdf/rss-de-all", category: .world)
            ]
        ),
        NewsEdition(
            countryCode: "FR", languageCode: "fr", ceidLanguage: "fr",
            englishName: "France", nativeName: "France", languageLabel: "Français",
            region: .europe,
            directFeeds: [
                DirectFeedSource(name: "France 24", urlString: "https://www.france24.com/fr/rss", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "ES", languageCode: "es", ceidLanguage: "es",
            englishName: "Spain", nativeName: "España", languageLabel: "Español",
            region: .europe,
            directFeeds: [
                DirectFeedSource(name: "El País", urlString: "https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/portada", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "IT", languageCode: "it", ceidLanguage: "it",
            englishName: "Italy", nativeName: "Italia", languageLabel: "Italiano",
            region: .europe,
            directFeeds: [
                DirectFeedSource(name: "ANSA", urlString: "https://www.ansa.it/sito/ansait_rss.xml", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "NL", languageCode: "nl", ceidLanguage: "nl",
            englishName: "Netherlands", nativeName: "Nederland", languageLabel: "Nederlands",
            region: .europe
        ),
        NewsEdition(
            countryCode: "CH", languageCode: "de", ceidLanguage: "de",
            englishName: "Switzerland (DE)", nativeName: "Schweiz", languageLabel: "Deutsch",
            region: .europe
        ),
        NewsEdition(
            countryCode: "CH", languageCode: "fr", ceidLanguage: "fr",
            englishName: "Switzerland (FR)", nativeName: "Suisse", languageLabel: "Français",
            region: .europe
        ),
        NewsEdition(
            countryCode: "AT", languageCode: "de", ceidLanguage: "de",
            englishName: "Austria", nativeName: "Österreich", languageLabel: "Deutsch",
            region: .europe
        ),
        NewsEdition(
            countryCode: "BE", languageCode: "nl", ceidLanguage: "nl",
            englishName: "Belgium", nativeName: "België", languageLabel: "Nederlands",
            region: .europe
        ),
        NewsEdition(
            countryCode: "IE", languageCode: "en-IE", ceidLanguage: "en",
            englishName: "Ireland", nativeName: "Ireland", languageLabel: "English",
            region: .europe
        ),
        NewsEdition(
            countryCode: "SE", languageCode: "sv", ceidLanguage: "sv",
            englishName: "Sweden", nativeName: "Sverige", languageLabel: "Svenska",
            region: .europe
        ),
        NewsEdition(
            countryCode: "NO", languageCode: "no", ceidLanguage: "no",
            englishName: "Norway", nativeName: "Norge", languageLabel: "Norsk",
            region: .europe
        ),
        NewsEdition(
            countryCode: "DK", languageCode: "da", ceidLanguage: "da",
            englishName: "Denmark", nativeName: "Danmark", languageLabel: "Dansk",
            region: .europe
        ),
        NewsEdition(
            countryCode: "FI", languageCode: "fi", ceidLanguage: "fi",
            englishName: "Finland", nativeName: "Suomi", languageLabel: "Suomi",
            region: .europe
        ),
        NewsEdition(
            countryCode: "PL", languageCode: "pl", ceidLanguage: "pl",
            englishName: "Poland", nativeName: "Polska", languageLabel: "Polski",
            region: .europe
        ),
        NewsEdition(
            countryCode: "PT", languageCode: "pt-PT", ceidLanguage: "pt-150",
            englishName: "Portugal", nativeName: "Portugal", languageLabel: "Português",
            region: .europe
        ),
        NewsEdition(
            countryCode: "CZ", languageCode: "cs", ceidLanguage: "cs",
            englishName: "Czechia", nativeName: "Česko", languageLabel: "Čeština",
            region: .europe
        ),
        NewsEdition(
            countryCode: "GR", languageCode: "el", ceidLanguage: "el",
            englishName: "Greece", nativeName: "Ελλάδα", languageLabel: "Ελληνικά",
            region: .europe
        ),
        NewsEdition(
            countryCode: "UA", languageCode: "uk", ceidLanguage: "uk",
            englishName: "Ukraine", nativeName: "Україна", languageLabel: "Українська",
            region: .europe
        ),
        NewsEdition(
            countryCode: "RO", languageCode: "ro", ceidLanguage: "ro",
            englishName: "Romania", nativeName: "România", languageLabel: "Română",
            region: .europe
        ),
        NewsEdition(
            countryCode: "HU", languageCode: "hu", ceidLanguage: "hu",
            englishName: "Hungary", nativeName: "Magyarország", languageLabel: "Magyar",
            region: .europe
        ),
        NewsEdition(
            countryCode: "TR", languageCode: "tr", ceidLanguage: "tr",
            englishName: "Türkiye", nativeName: "Türkiye", languageLabel: "Türkçe",
            region: .europe
        ),

        // MARK: Middle East & Africa
        NewsEdition(
            countryCode: "AE", languageCode: "ar", ceidLanguage: "ar",
            englishName: "United Arab Emirates", nativeName: "الإمارات", languageLabel: "العربية",
            region: .middleEastAfrica,
            directFeeds: [
                DirectFeedSource(name: "Al Jazeera", urlString: "https://www.aljazeera.com/xml/rss/all.xml", category: .top)
            ]
        ),
        NewsEdition(
            countryCode: "SA", languageCode: "ar", ceidLanguage: "ar",
            englishName: "Saudi Arabia", nativeName: "السعودية", languageLabel: "العربية",
            region: .middleEastAfrica
        ),
        NewsEdition(
            countryCode: "IL", languageCode: "he", ceidLanguage: "he",
            englishName: "Israel", nativeName: "ישראל", languageLabel: "עברית",
            region: .middleEastAfrica
        ),
        NewsEdition(
            countryCode: "EG", languageCode: "ar", ceidLanguage: "ar",
            englishName: "Egypt", nativeName: "مصر", languageLabel: "العربية",
            region: .middleEastAfrica
        ),
        NewsEdition(
            countryCode: "ZA", languageCode: "en-ZA", ceidLanguage: "en",
            englishName: "South Africa", nativeName: "South Africa", languageLabel: "English",
            region: .middleEastAfrica
        ),
        NewsEdition(
            countryCode: "NG", languageCode: "en-NG", ceidLanguage: "en",
            englishName: "Nigeria", nativeName: "Nigeria", languageLabel: "English",
            region: .middleEastAfrica
        ),
        NewsEdition(
            countryCode: "KE", languageCode: "en-KE", ceidLanguage: "en",
            englishName: "Kenya", nativeName: "Kenya", languageLabel: "English",
            region: .middleEastAfrica
        )
    ]

    /// All ISO 3166-1 countries supported via dynamic zero-config lookup (for search in Edition Picker).
    public static func searchAllWorldEditions(matching query: String) -> [NewsEdition] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return curatedEditions }
        let lower = q.lowercased()

        let curatedMatches = curatedEditions.filter { edition in
            edition.englishName.lowercased().contains(lower) ||
            edition.nativeName.lowercased().contains(lower) ||
            edition.countryCode.lowercased() == lower ||
            edition.languageLabel.lowercased().contains(lower)
        }

        let matchedCodes = Set(curatedMatches.map(\.countryCode))
        var dynamicMatches: [NewsEdition] = []
        let enLocale = Locale(identifier: "en_US")
        let currentLocale = Locale.current

        for region in Locale.Region.isoRegions {
            let code = region.identifier
            guard code.count == 2, !matchedCodes.contains(code) else { continue }
            let enName = enLocale.localizedString(forRegionCode: code) ?? ""
            let localName = currentLocale.localizedString(forRegionCode: code) ?? ""
            if enName.lowercased().contains(lower) || localName.lowercased().contains(lower) || code.lowercased() == lower {
                dynamicMatches.append(dynamicEdition(forCountryCode: code))
                if dynamicMatches.count >= 12 { break }
            }
        }

        return curatedMatches + dynamicMatches
    }
}
