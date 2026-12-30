import XCTest
@testable import Broadsheet

final class BroadsheetTests: XCTestCase {

    // MARK: - Worldwide Auto-Detection & Zero-Config Editions

    func testAutoDetectKnownCountries() {
        let tw = NewsEdition.autoDetected(locale: Locale(identifier: "zh_TW"), preferredLanguages: ["zh-Hant-TW"])
        XCTAssertEqual(tw.countryCode, "TW")
        XCTAssertEqual(tw.ceidLanguage, "zh-Hant")
        XCTAssertEqual(tw.googleNewsURL(for: .top)?.absoluteString, "https://news.google.com/rss?hl=zh-TW&gl=TW&ceid=TW:zh-Hant")

        let jp = NewsEdition.autoDetected(locale: Locale(identifier: "ja_JP"), preferredLanguages: ["ja-JP"])
        XCTAssertEqual(jp.countryCode, "JP")
        XCTAssertEqual(jp.googleNewsURL(for: .technology)?.absoluteString, "https://news.google.com/rss/headlines/section/topic/TECHNOLOGY?hl=ja&gl=JP&ceid=JP:ja")

        let caFr = NewsEdition.autoDetected(locale: Locale(identifier: "fr_CA"), preferredLanguages: ["fr-CA"])
        XCTAssertEqual(caFr.countryCode, "CA")
        XCTAssertEqual(caFr.languageCode, "fr-CA")
    }

    func testDynamicFallbackForAnyCountryOnEarth() {
        let iceland = NewsEdition.autoDetected(locale: Locale(identifier: "is_IS"), preferredLanguages: ["is-IS"])
        XCTAssertEqual(iceland.countryCode, "IS")
        XCTAssertNotNil(iceland.googleNewsURL(for: .top))
        XCTAssertFalse(iceland.directFeeds.isEmpty)

        let results = NewsEdition.searchAllWorldEditions(matching: "Iceland")
        XCTAssertTrue(results.contains(where: { $0.countryCode == "IS" }))
    }

    // MARK: - Google News RSS + Full Coverage Parsing

    func testParseGoogleNewsRSSWithFullCoverage() throws {
        let sampleXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>焦點新聞 - Google 新聞</title>
            <item>
              <title>全球晶片供應鏈出現新變化 - 中央社 CNA</title>
              <link>https://news.google.com/rss/articles/CBMiTest1</link>
              <guid isPermaLink="false">guid-1</guid>
              <pubDate>Tue, 29 Dec 2026 03:44:43 GMT</pubDate>
              <description>&lt;ol&gt;&lt;li&gt;&lt;a href="https://news.google.com/rss/articles/CBMiTest1"&gt;全球晶片供應鏈出現新變化&lt;/a&gt;&amp;nbsp;&lt;font color="#6f6f6f"&gt;中央社 CNA&lt;/font&gt;&lt;/li&gt;&lt;li&gt;&lt;a href="https://news.google.com/rss/articles/CBMiTest2"&gt;半導體產能重組 台灣廠商受矚目&lt;/a&gt;&amp;nbsp;&lt;font color="#6f6f6f"&gt;經濟日報&lt;/font&gt;&lt;/li&gt;&lt;li&gt;&lt;a href="https://news.google.com/rss/articles/CBMiTest3"&gt;晶片大廠公布明年資本支出&lt;/a&gt;&amp;nbsp;&lt;font color="#6f6f6f"&gt;科技新報&lt;/font&gt;&lt;/li&gt;&lt;/ol&gt;</description>
              <source url="https://www.cna.com.tw">中央社 CNA</source>
            </item>
          </channel>
        </rss>
        """
        let data = try XCTUnwrap(sampleXML.data(using: .utf8))
        let articles = RSSParser.parse(
            data: data,
            defaultSourceName: "Google News",
            category: .top,
            editionID: "TW-zh-Hant",
            isDirectRSS: false
        )

        XCTAssertEqual(articles.count, 1)
        let first = try XCTUnwrap(articles.first)
        XCTAssertEqual(first.title, "全球晶片供應鏈出現新變化")
        XCTAssertEqual(first.sourceName, "中央社 CNA")
        XCTAssertEqual(first.sourceDomain, "cna.com.tw")
        XCTAssertEqual(first.relatedCoverage.count, 2)
        XCTAssertEqual(first.relatedCoverage[0].sourceName, "經濟日報")
        XCTAssertEqual(first.relatedCoverage[1].sourceName, "科技新報")
        XCTAssertNotNil(first.publishedAt)
    }

    func testParseAtomFeedWithImage() throws {
        let sampleAtom = """
        <?xml version="1.0" encoding="utf-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>The Verge</title>
          <entry>
            <id>tag:verge,2026:123</id>
            <title>Foldable phones reach mainstream adoption</title>
            <link rel="alternate" href="https://www.theverge.com/2026/12/29/foldables"/>
            <updated>2026-12-29T04:00:00Z</updated>
            <content type="html">&lt;img src="https://cdn.example.com/hero.jpg"/&gt;&lt;p&gt;Dual-screen reading has changed mobile news.&lt;/p&gt;</content>
          </entry>
        </feed>
        """
        let data = try XCTUnwrap(sampleAtom.data(using: .utf8))
        let articles = RSSParser.parse(
            data: data,
            defaultSourceName: "The Verge",
            category: .technology,
            editionID: "US-en",
            isDirectRSS: true
        )

        XCTAssertEqual(articles.count, 1)
        XCTAssertEqual(articles[0].imageURLString, "https://cdn.example.com/hero.jpg")
        XCTAssertEqual(articles[0].sourceName, "The Verge")
    }

    // MARK: - Multilingual Story Clustering

    func testMultilingualClusteringMergesSameStoryAndInheritsPhoto() {
        let a1 = NewsArticle(
            title: "台積電宣布2奈米先進製程良率大幅提升",
            urlString: "https://news.google.com/rss/articles/a1",
            sourceName: "經濟日報",
            publishedAt: Date(),
            imageURLString: nil,
            category: .technology,
            editionID: "TW-zh-Hant"
        )
        let a2 = NewsArticle(
            title: "台積電宣布2奈米先進製程良率突破新高",
            urlString: "https://www.cna.com.tw/news/a2",
            sourceName: "中央社 CNA",
            publishedAt: Date(),
            imageURLString: "https://img.cna.com.tw/hero.jpg",
            category: .technology,
            editionID: "TW-zh-Hant",
            isDirectRSS: true
        )
        let unrelated = NewsArticle(
            title: "台北國際書展明年二月盛大登場",
            urlString: "https://www.cna.com.tw/news/a3",
            sourceName: "中央社 CNA",
            publishedAt: Date(),
            category: .entertainment,
            editionID: "TW-zh-Hant",
            isDirectRSS: true
        )

        let clustered = StoryClusterer.mergeAndCluster([a1, a2, unrelated])
        XCTAssertEqual(clustered.count, 2)

        let chipStory = clustered.first(where: { $0.title.contains("台積電") })
        XCTAssertNotNil(chipStory)
        XCTAssertEqual(chipStory?.imageURLString, "https://img.cna.com.tw/hero.jpg")
        XCTAssertEqual(chipStory?.relatedCoverage.count, 1)
    }

    // MARK: - Reader Mode Extraction

    func testArticleExtractorExtractsCleanParagraphs() throws {
        let html = """
        <html>
          <head>
            <meta property="og:title" content="Open Source News for Foldables"/>
            <meta property="og:image" content="https://example.org/cover.jpg"/>
            <meta name="author" content="Jane Doe"/>
          </head>
          <body>
            <nav><p>Home World Tech</p></nav>
            <article>
              <p>Broadsheet brings a calm, newspaper-inspired reading experience to foldable smartphones and tablets around the globe.</p>
              <p>With zero setup required, readers in any country can tap once to pull headlines from public RSS sources.</p>
            </article>
            <footer><p>All rights reserved 2026.</p></footer>
          </body>
        </html>
        """
        let extracted = ArticleExtractor.extract(
            fromHTML: html,
            resolvedURL: try XCTUnwrap(URL(string: "https://example.org/article")),
            fallbackTitle: "Fallback"
        )
        XCTAssertEqual(extracted.title, "Open Source News for Foldables")
        XCTAssertEqual(extracted.leadImageURLString, "https://example.org/cover.jpg")
        XCTAssertEqual(extracted.byline, "Jane Doe")
        XCTAssertEqual(extracted.paragraphs.count, 2)
    }

    // MARK: - iPhone Duo Adaptive Layout & Hinge Avoidance Math

    func testDuoLayoutTiersAndShortLandscapeGuard() {
        // Outer screen / standard iPhone (<600)
        let outer = DuoMetrics(size: CGSize(width: 466, height: 678), hinge: .none)
        XCTAssertEqual(outer.tier, .compact)
        XCTAssertFalse(outer.showsTwoPageSpread)

        // Inner screen portrait (600..<840)
        let innerPortrait = DuoMetrics(size: CGSize(width: 669, height: 951), hinge: .none)
        XCTAssertEqual(innerPortrait.tier, .medium)
        XCTAssertFalse(innerPortrait.showsTwoPageSpread)

        // Inner screen landscape (>=840 & H>=480)
        let innerLandscape = DuoMetrics(size: CGSize(width: 951, height: 669), hinge: .none)
        XCTAssertEqual(innerLandscape.tier, .expanded)
        XCTAssertTrue(innerLandscape.showsTwoPageSpread)

        // Phone landscape (wide but short <480) MUST NOT split into cramped two-pane
        let phoneLandscape = DuoMetrics(size: CGSize(width: 852, height: 393), hinge: .none)
        XCTAssertEqual(phoneLandscape.tier, .compact)
        XCTAssertFalse(phoneLandscape.showsTwoPageSpread)
    }

    func testHalfOpenVerticalAndHorizontalHingeZeroOverlap() {
        // Simulated vertical Book hinge (40pt wide in center of 951x669)
        let bookSize = CGSize(width: 951, height: 669)
        let verticalHingeRect = CGRect(x: 455, y: 0, width: 40, height: 669)
        let bookHinge = DuoMetrics.classifyHinge(verticalHingeRect, in: bookSize)
        let bookMetrics = DuoMetrics(size: bookSize, hinge: bookHinge)

        XCTAssertTrue(bookMetrics.showsTwoPageSpread)
        let split = bookMetrics.twoPageSplitWidths()
        // Leading pane ends strictly at or before hinge minX; trailing starts strictly at or after hinge maxX
        XCTAssertLessThanOrEqual(split.leading, verticalHingeRect.minX)
        XCTAssertGreaterThanOrEqual(split.leading + split.gap, verticalHingeRect.maxX)

        // Simulated horizontal Tabletop hinge (40pt tall in center of 669x951)
        let tabletopSize = CGSize(width: 669, height: 951)
        let horizontalHingeRect = CGRect(x: 0, y: 455, width: 669, height: 40)
        let tabletopHinge = DuoMetrics.classifyHinge(horizontalHingeRect, in: tabletopSize)
        let tabletopMetrics = DuoMetrics(size: tabletopSize, hinge: tabletopHinge)

        XCTAssertTrue(tabletopMetrics.isTabletopPosture)
        let tSplit = tabletopMetrics.tabletopSplitHeights()
        XCTAssertLessThanOrEqual(tSplit.top, horizontalHingeRect.minY)
        XCTAssertGreaterThanOrEqual(tSplit.top + tSplit.gap, horizontalHingeRect.maxY)
    }

    // MARK: - Store Custom Feeds & OPML Export

    @MainActor
    func testCustomFeedValidationAndOPML() {
        let suite = UserDefaults(suiteName: "org.broadsheetnews.tests.\(UUID().uuidString)")!
        let store = NewsStore(defaults: suite)

        XCTAssertFalse(store.addCustomFeed(name: "Bad", urlString: "not-a-url", category: .top))
        XCTAssertFalse(store.addCustomFeed(name: "Plain HTTP", urlString: "http://example.com/rss.xml", category: .top))
        XCTAssertFalse(store.addCustomFeed(name: "Local SSRF", urlString: "https://127.0.0.1/rss.xml", category: .top))
        XCTAssertFalse(store.addCustomFeed(name: "Private LAN", urlString: "https://192.168.1.1/rss.xml", category: .top))
        XCTAssertTrue(store.addCustomFeed(name: "Swift Blog", urlString: "https://www.swift.org/atom.xml", category: .technology))

        let opml = store.exportOPMLString()
        XCTAssertTrue(opml.contains("<opml version=\"2.0\">"))
        XCTAssertTrue(opml.contains("https://www.swift.org/atom.xml"))
    }

    // MARK: - Non-ASCII Clustering, Boilerplate Stripping & Narrow Hinge Safety

    func testNonASCIIScriptsClusterProperly() {
        let fr1 = NewsArticle(title: "Élections européennes : réforme énergétique adoptée à Paris", urlString: "https://a.fr/1", sourceName: "Le Monde", category: .world, editionID: "FR-fr")
        let fr2 = NewsArticle(title: "Elections europeennes: reforme energetique adoptee a Paris", urlString: "https://b.fr/2", sourceName: "France 24", category: .world, editionID: "FR-fr")
        let merged = StoryClusterer.mergeAndCluster([fr1, fr2])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].relatedCoverage.count, 1)
    }

    func testBoilerplateAndGenericLogosFiltered() throws {
        XCTAssertTrue(RSSParser.isLikelyGenericLogoURL("https://cdn.example.com/cna_default_og_logo.png"))
        XCTAssertFalse(RSSParser.isLikelyGenericLogoURL("https://cdn.example.com/photos/2026/12/29/taipei101.jpg"))

        let html = """
        <html><body>
          <article>
            <p>第一段正文內容超過二十個字，完整介紹台灣半導體與全球科技產業的最新動態發展。</p>
            <p>選擇與事實站在一起，您的每一份贊助，都是守護新聞自由的力量。</p>
            <p>本網站之文字、圖片及影音，非經授權，不得轉載、公開播送或公開傳輸及利用。</p>
          </article>
        </body></html>
        """
        let extracted = ArticleExtractor.extract(
            fromHTML: html,
            resolvedURL: try XCTUnwrap(URL(string: "https://example.tw/news/1")),
            fallbackTitle: "Test"
        )
        XCTAssertEqual(extracted.paragraphs.count, 1)
        XCTAssertTrue(extracted.paragraphs[0].contains("半導體"))
    }

    func testNarrowBookHingeNeverOverflowsWindowWidth() {
        let narrowBook = CGSize(width: 600, height: 669)
        let hinge = CGRect(x: 280, y: 0, width: 40, height: 669)
        let metrics = DuoMetrics(size: narrowBook, hinge: DuoMetrics.classifyHinge(hinge, in: narrowBook))
        let split = metrics.twoPageSplitWidths()
        XCTAssertEqual(split.leading + split.gap + split.trailing, 600)
        XCTAssertLessThanOrEqual(split.leading, hinge.minX)
        XCTAssertGreaterThanOrEqual(split.leading + split.gap, hinge.maxX)
    }

    // MARK: - Ad Blocker & Photo-Preserving Reader Blocks

    func testAdBlockerBlocksAdNetworksAndKeepsRealEditorialPhotos() throws {
        // Verify WebKit content blocker JSON is valid & blocks global + Taiwan news ad networks
        let json = AdBlockerEngine.contentBlockingJSON()
        let data = try XCTUnwrap(json.data(using: .utf8))
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertGreaterThan(rules.count, 30)
        XCTAssertTrue(json.contains("doubleclick"))
        XCTAssertTrue(json.contains("onead"))
        XCTAssertTrue(json.contains("taboola"))

        // Verify URL filter blocks ads/banners/logos and keeps genuine news photos
        XCTAssertTrue(AdBlockerEngine.isAdOrJunkImageURL("https://tpc.googlesyndication.com/simgad/12345.jpg"))
        XCTAssertTrue(AdBlockerEngine.isAdOrJunkImageURL("https://cdn.example.com/banners/promo_728x90.png"))
        XCTAssertTrue(AdBlockerEngine.isAdOrJunkImageURL("https://cdn.example.com/assets/site-logo.png"))
        XCTAssertFalse(AdBlockerEngine.isAdOrJunkImageURL("https://img.example.tw/photos/2026/12/29/taipei_scene.jpg"))

        // Verify ArticleExtractor preserves real news photos & captions inside article while stripping ad blocks
        let html = """
        <html><body>
          <article>
            <p>第一段正文內容超過二十個字，報導台灣最新科技研發進展與全球合作成果。</p>
            <div class="ad-banner"><img src="https://doubleclick.net/ad_728x90.jpg" width="728" height="90"/></div>
            <figure>
              <img src="https://img.example.tw/photos/2026/12/29/lab_photo.jpg" width="800" height="533"/>
              <figcaption>研究團隊展示最新實驗室原型機。</figcaption>
            </figure>
            <h2>下一步量產規劃</h2>
            <p>第二段正文內容同樣超過二十個字，說明量產時程、產能配置與國際市場預期。</p>
          </article>
        </body></html>
        """
        let extracted = ArticleExtractor.extract(
            fromHTML: html,
            resolvedURL: try XCTUnwrap(URL(string: "https://example.tw/tech/1")),
            fallbackTitle: "Tech"
        )
        XCTAssertEqual(extracted.paragraphs.count, 2)
        let imageBlocks = extracted.blocks.filter { if case .image = $0 { return true }; return false }
        let subheadBlocks = extracted.blocks.filter { if case .subheading = $0 { return true }; return false }
        XCTAssertEqual(imageBlocks.count, 1)
        XCTAssertEqual(subheadBlocks.count, 1)
        if case .image(let url, let caption) = imageBlocks[0] {
            XCTAssertEqual(url, "https://img.example.tw/photos/2026/12/29/lab_photo.jpg")
            XCTAssertEqual(caption, "研究團隊展示最新實驗室原型機。")
        }
    }

    // MARK: - Build 2 Read History, Up Next & Sidebar Width Reset

    @MainActor
    func testReadHistoryUpNextAndSidebarReset() {
        let suite = UserDefaults(suiteName: "org.broadsheetnews.tests.\(UUID().uuidString)")!
        let store = NewsStore(defaults: suite)

        let a1 = NewsArticle(title: "Story 1", urlString: "https://example.org/1", sourceName: "BBC", category: .top, editionID: "US-en")
        let a2 = NewsArticle(title: "Story 2", urlString: "https://example.org/2", sourceName: "NPR", category: .top, editionID: "US-en")
        store.articlesByCategory[.top] = [a1, a2]

        // Auto-preselect (explicit: false) should NOT mark as read
        store.openArticle(a1, explicit: false)
        XCTAssertFalse(store.isRead(a1))

        // Explicit open marks as read & returns next story
        store.openArticle(a1, explicit: true)
        XCTAssertTrue(store.isRead(a1))
        XCTAssertFalse(store.isRead(a2))
        XCTAssertEqual(store.nextArticle(after: a1)?.id, a2.id)
        XCTAssertNil(store.nextArticle(after: a2))

        // Sidebar width reset returns to default 0.38
        store.sidebarWidthRatio = 0.52
        store.resetSidebarWidth()
        XCTAssertEqual(store.sidebarWidthRatio, 0.38, accuracy: 0.001)

        // Related outlet override + tapping primary lead again resets activeOutlet back to primary article (P0 #3)
        let rel = RelatedCoverage(title: "Other Angle", sourceName: "Guardian", urlString: "https://example.org/other")
        store.openArticle(a1, explicit: true, outletOverride: rel)
        XCTAssertEqual(store.activeOutletURLString, "https://example.org/other")
        store.openArticle(a1, explicit: true)
        XCTAssertEqual(store.activeOutletURLString, "https://example.org/1")
    }
}
