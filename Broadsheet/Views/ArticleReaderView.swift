import SwiftUI
import WebKit

/// Broadsheet Article Reader: Clean Photo-Preserving Reader Mode + Native Ad-Blocked Web View.
/// - Renders ordered editorial blocks (prose paragraphs, subheadings, AND genuine newsroom photos with captions)
///   while blocking ad networks, trackers, banners, and boilerplate.
/// - Applies user-chosen Font Family, Text Size, Line Spacing, and Eye-Care Paper Theme live.
/// - Attaches Apple WebKit `WKContentRuleList` (`AdBlockerEngine`) when Web Mode is active.
/// - Unmounts `WKWebView` immediately after extracting Google News redirects (zero hidden ad JS!).
public struct ArticleReaderView: View {
    @Bindable var store: NewsStore
    let article: NewsArticle
    let isEmbeddedPane: Bool

    @State private var isLoadingReader: Bool = false
    @State private var extracted: ExtractedArticle?
    @State private var webResolvedURL: URL?
    @State private var webProgress: Double = 0
    @State private var reloadToken: UUID = UUID()
    @State private var extractionTimeoutTask: Task<Void, Never>?
    @State private var showAppearancePanel: Bool = false
    @State private var compiledAdBlocker: WKContentRuleList?

    @ScaledMetric(relativeTo: .title) private var baseHeadlineSize: CGFloat = 29
    @ScaledMetric(relativeTo: .title3) private var baseSubheadSize: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var baseBodySize: CGFloat = 17.5

    @Environment(\.openURL) private var openURL

    public init(store: NewsStore, article: NewsArticle, isEmbeddedPane: Bool) {
        self.store = store
        self.article = article
        self.isEmbeddedPane = isEmbeddedPane
    }

    private var activeURLString: String {
        store.activeOutletURLString ?? article.urlString
    }

    private var activeURL: URL? {
        URL(string: activeURLString)
    }

    private var activeTitle: String {
        store.activeOutletTitle ?? article.title
    }

    private var activeSource: String {
        store.activeOutletSource ?? article.sourceName
    }

    private var isReaderMode: Bool {
        !store.readerShowsWebView
    }

    private var paper: ReaderPaperTheme {
        store.readerPaperTheme
    }

    private var fontFamily: ReaderFontFamily {
        store.readerFontFamily
    }

    private var shouldMountWebView: Bool {
        guard let url = activeURL else { return false }
        if !isReaderMode { return true }
        let isGoogleRedirect = url.host?.lowercased().contains("news.google.com") == true
        return isGoogleRedirect && extracted == nil && isLoadingReader
    }

    public var body: some View {
        VStack(spacing: 0) {
            readerToolbar
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Divider().overlay(EditorialTheme.hairlineRule)

            ZStack {
                if shouldMountWebView, let url = activeURL {
                    WebArticleRepresentable(
                        url: url,
                        reloadToken: reloadToken,
                        contentRuleList: store.adBlockerEnabled ? compiledAdBlocker : nil,
                        onProgress: { webProgress = $0 },
                        onExtracted: { result in
                            webResolvedURL = result.resolvedURL
                            if !result.paragraphs.isEmpty {
                                extracted = result
                                store.storeExtractedArticle(result, for: url.absoluteString)
                            }
                            if let img = result.leadImageURLString {
                                store.updateArticleImage(urlString: url.absoluteString, imageURLString: img)
                            }
                            isLoadingReader = false
                        }
                    )
                    .opacity(isReaderMode ? 0.01 : 1)
                    .allowsHitTesting(!isReaderMode)
                }

                if isReaderMode {
                    cleanReaderScrollView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(paper.backgroundColor)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if compiledAdBlocker == nil {
                compiledAdBlocker = await AdBlockerEngine.loadCompiledRuleList()
            }
        }
        .onAppear {
            loadCurrentOutlet()
        }
        .onChange(of: article.id) { _, _ in
            if store.activeOutletURLString == nil {
                store.switchActiveOutlet(urlString: article.urlString, title: article.title, source: article.sourceName)
            }
            loadCurrentOutlet()
        }
        .onChange(of: activeURLString) { _, _ in
            loadCurrentOutlet()
        }
        .onDisappear {
            extractionTimeoutTask?.cancel()
        }
    }

    // MARK: - Top Reader Action Bar (All >= 44pt Touch Targets)

    private var readerToolbar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                modeButton(title: NSLocalizedString("action.reader_mode", comment: ""), icon: "doc.plaintext", active: isReaderMode) {
                    withAnimation(.easeInOut(duration: 0.18)) { store.readerShowsWebView = false }
                }
                modeButton(title: NSLocalizedString("action.web_mode", comment: ""), icon: "safari", active: !isReaderMode) {
                    withAnimation(.easeInOut(duration: 0.18)) { store.readerShowsWebView = true }
                }
            }
            .padding(3)
            .background(paper.surfaceColor, in: Capsule())

            Spacer(minLength: 4)

            // "Aa" Typography, Paper Theme & Ad-Blocker Control Button
            Button {
                showAppearancePanel = true
            } label: {
                HStack(spacing: 3) {
                    Text("Aa")
                        .font(.system(.subheadline, design: .serif).weight(.bold))
                    if store.adBlockerEnabled {
                        Image(systemName: "shield.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(EditorialTheme.crimsonAccent)
                    }
                }
                .foregroundStyle(paper.primaryInkColor)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .background(paper.surfaceColor, in: Capsule())
                .scaleEffect(0.86)
            }
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(NSLocalizedString("appearance.title", comment: ""))
            .accessibilityIdentifier("appearanceButton")
            .popover(isPresented: $showAppearancePanel) {
                ReadingAppearanceSheet(store: store)
                    .frame(minWidth: 340, minHeight: 480)
                    .presentationDetents([.medium, .large])
            }

            Button {
                store.toggleSave(article)
            } label: {
                Image(systemName: store.isSaved(article) ? "bookmark.fill" : "bookmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(store.isSaved(article) ? EditorialTheme.crimsonAccent : paper.primaryInkColor)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("action.save", comment: ""))

            if let shareURL = webResolvedURL ?? activeURL {
                ShareLink(item: shareURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(paper.primaryInkColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    openURL(shareURL)
                } label: {
                    Image(systemName: "safari")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(paper.primaryInkColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("action.open_safari", comment: ""))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(paper.backgroundColor)
        .overlay(alignment: .bottom) {
            if webProgress > 0 && webProgress < 1 && shouldMountWebView {
                GeometryReader { geo in
                    Rectangle()
                        .fill(EditorialTheme.crimsonAccent)
                        .frame(width: geo.size.width * webProgress, height: 2)
                }
                .frame(height: 2)
            }
        }
    }

    private func modeButton(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? paper.backgroundColor : paper.primaryInkColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(active ? paper.primaryInkColor : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 38)
    }

    // MARK: - Clean Photo-Preserving Broadsheet Reader Body

    private var cleanReaderScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // NYT Section Kicker + Reading Time
                HStack(spacing: 8) {
                    Text(article.category.localizedTitle)
                        .font(.caption2.weight(.heavy))
                        .tracking(1.1)
                        .foregroundStyle(EditorialTheme.crimsonAccent)
                        .textCase(.uppercase)
                    Spacer()
                    if let extracted, !extracted.paragraphs.isEmpty, !extracted.isPartialExcerpt {
                        Text(String(format: NSLocalizedString("status.reading_time", comment: ""), extracted.estimatedMinutes))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(paper.secondaryInkColor)
                    }
                }

                // Commanding NYT Display Headline
                Text(activeTitle)
                    .font(fontFamily.headlineFont(size: baseHeadlineSize * store.readerFontScale))
                    .tracking(-0.35)
                    .foregroundStyle(paper.primaryInkColor)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                // Byline & Publication Dateline Row
                VStack(alignment: .leading, spacing: 4) {
                    PublisherBadge(
                        name: activeSource,
                        monogram: String(activeSource.prefix(2)).uppercased(),
                        timestamp: article.relativeTimeString
                    )
                    if let byline = extracted?.byline,
                       !byline.isEmpty,
                       !activeSource.localizedCaseInsensitiveContains(byline),
                       !byline.localizedCaseInsensitiveContains(activeSource) {
                        Text(byline)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(paper.secondaryInkColor)
                    }
                }

                // Lead Editorial Photograph (sharp 4pt NYT print corners)
                let startsWithInlinePhoto: Bool = {
                    if let first = extracted?.blocks.first, case .image = first { return true }
                    return false
                }()
                if !startsWithInlinePhoto, let heroURL = extracted?.leadImageURL ?? article.imageURL {
                    StoryThumbnailView(url: heroURL, sourceName: activeSource, cornerRadius: 4)
                        .frame(maxWidth: .infinity)
                        .frame(height: isEmbeddedPane ? 280 : 220)
                }

                if !article.relatedCoverage.isEmpty {
                    fullCoverageStrip
                }

                Divider().overlay(EditorialTheme.hairlineRule)

                if let extracted, !extracted.blocks.isEmpty {
                    VStack(alignment: .leading, spacing: store.readerLineSpacing.paragraphGap) {
                        ForEach(Array(extracted.blocks.enumerated()), id: \.offset) { _, block in
                            switch block {
                            case .paragraph(let text):
                                Text(text)
                                    .font(fontFamily.bodyFont(size: baseBodySize * store.readerFontScale))
                                    .lineSpacing(store.readerLineSpacing.basePoints * store.readerFontScale)
                                    .foregroundStyle(paper.primaryInkColor)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)

                            case .subheading(let heading):
                                Text(heading)
                                    .font(fontFamily.subheadingFont(size: baseSubheadSize * store.readerFontScale))
                                    .foregroundStyle(paper.primaryInkColor)
                                    .padding(.top, 6)
                                    .fixedSize(horizontal: false, vertical: true)

                            case .image(let urlString, let caption):
                                if let imgURL = URL(string: urlString) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        StoryThumbnailView(url: imgURL, sourceName: activeSource, cornerRadius: 4)
                                            .frame(maxWidth: .infinity)
                                            .frame(minHeight: 180, maxHeight: isEmbeddedPane ? 340 : 260)
                                        if let caption, !caption.isEmpty {
                                            Text(caption)
                                                .font(.caption)
                                                .italic()
                                                .foregroundStyle(paper.secondaryInkColor)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }

                        if extracted.isPartialExcerpt {
                            partialExcerptBanner
                        }
                    }
                } else if isLoadingReader {
                    VStack(alignment: .leading, spacing: 12) {
                        if let summary = article.summary {
                            Text(summary)
                                .font(fontFamily.bodyFont(size: baseBodySize * store.readerFontScale))
                                .lineSpacing(store.readerLineSpacing.basePoints)
                                .foregroundStyle(paper.primaryInkColor)
                        }
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(NSLocalizedString("status.loading_article", comment: ""))
                                .font(.subheadline)
                                .foregroundStyle(paper.secondaryInkColor)
                        }
                        .padding(.top, 8)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if let summary = article.summary {
                            Text(summary)
                                .font(fontFamily.bodyFont(size: baseBodySize * store.readerFontScale))
                                .lineSpacing(store.readerLineSpacing.basePoints)
                                .foregroundStyle(paper.primaryInkColor)
                        }
                        partialExcerptBanner
                    }
                }
            }
            .padding(.horizontal, isEmbeddedPane ? 30 : 18)
            .padding(.vertical, 22)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(paper.backgroundColor)
    }

    private var partialExcerptBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(NSLocalizedString("status.partial_excerpt", comment: ""))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(paper.primaryInkColor)
                Text(NSLocalizedString("status.reader_fallback", comment: ""))
                    .font(.caption)
                    .foregroundStyle(paper.secondaryInkColor)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation { store.readerShowsWebView = true }
            } label: {
                Label(NSLocalizedString("action.web_mode", comment: ""), systemImage: "safari.fill")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(EditorialTheme.crimsonAccent)
        }
        .padding(12)
        .background(paper.surfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var fullCoverageStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.caption2)
                    .foregroundStyle(EditorialTheme.crimsonAccent)
                Text(NSLocalizedString("action.full_coverage", comment: ""))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(paper.secondaryInkColor)
                    .textCase(.uppercase)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    outletSwitchChip(
                        name: article.sourceName,
                        isCurrent: activeURLString == article.urlString
                    ) {
                        store.switchActiveOutlet(urlString: article.urlString, title: article.title, source: article.sourceName)
                    }

                    ForEach(article.relatedCoverage) { rel in
                        outletSwitchChip(
                            name: rel.sourceName,
                            isCurrent: activeURLString == rel.urlString
                        ) {
                            store.switchActiveOutlet(urlString: rel.urlString, title: rel.title, source: rel.sourceName)
                        }
                    }
                }
            }
            .clipped()
        }
        .padding(12)
        .background(paper.surfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func outletSwitchChip(name: String, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(EditorialTheme.publisherColor(for: name))
                    .frame(width: 7, height: 7)
                Text(name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isCurrent ? paper.backgroundColor : paper.primaryInkColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(isCurrent ? paper.primaryInkColor : paper.backgroundColor, in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 38)
    }

    // MARK: - Loading Orchestration

    private func loadCurrentOutlet() {
        let targetURLString = activeURLString
        let targetTitle = activeTitle
        webResolvedURL = nil
        webProgress = 0
        reloadToken = UUID()
        extractionTimeoutTask?.cancel()

        guard let url = URL(string: targetURLString) else {
            extracted = nil
            isLoadingReader = false
            return
        }

        if let cached = store.cachedExtractedArticle(for: targetURLString) {
            extracted = cached
            webResolvedURL = cached.resolvedURL
            isLoadingReader = false
            return
        }

        extracted = nil
        isLoadingReader = true

        extractionTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: 8_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self.activeURLString == targetURLString && self.isLoadingReader {
                    self.isLoadingReader = false
                }
            }
        }

        // Fast-path: direct publisher URLs extract cleanly in pure Swift — ZERO WKWebView needed!
        if !(url.host?.lowercased().contains("news.google.com") ?? false) {
            Task {
                if let result = try? await ArticleExtractor.fetchAndExtract(url: url, fallbackTitle: targetTitle),
                   !result.paragraphs.isEmpty {
                    await MainActor.run {
                        guard self.activeURLString == targetURLString else { return }
                        self.extracted = result
                        self.webResolvedURL = result.resolvedURL
                        self.store.storeExtractedArticle(result, for: targetURLString)
                        if let img = result.leadImageURLString {
                            self.store.updateArticleImage(urlString: targetURLString, imageURLString: img)
                        }
                        self.isLoadingReader = false
                    }
                }
            }
        }
    }
}

// MARK: - Privacy-First Ad-Blocked WKWebView

private struct WebArticleRepresentable: UIViewRepresentable {
    let url: URL
    let reloadToken: UUID
    let contentRuleList: WKContentRuleList?
    let onProgress: (Double) -> Void
    let onExtracted: (ExtractedArticle) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onProgress: onProgress, onExtracted: onExtracted)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.websiteDataStore = .nonPersistent()
        if let ruleList = contentRuleList {
            config.userContentController.add(ruleList)
        }
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.observe(webView)
        context.coordinator.lastLoadedToken = reloadToken
        context.coordinator.hadRuleList = (contentRuleList != nil)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        context.coordinator.onExtracted = onExtracted

        let wantsRuleList = (contentRuleList != nil)
        if wantsRuleList != context.coordinator.hadRuleList {
            context.coordinator.hadRuleList = wantsRuleList
            webView.configuration.userContentController.removeAllContentRuleLists()
            if let ruleList = contentRuleList {
                webView.configuration.userContentController.add(ruleList)
            }
            webView.reload()
        }

        if context.coordinator.lastLoadedToken != reloadToken {
            context.coordinator.lastLoadedToken = reloadToken
            context.coordinator.didExtractForCurrentLoad = false
            webView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var onProgress: (Double) -> Void
        var onExtracted: (ExtractedArticle) -> Void
        var lastLoadedToken: UUID?
        var didExtractForCurrentLoad = false
        var hadRuleList = false
        private var progressObservation: NSKeyValueObservation?
        private var urlObservation: NSKeyValueObservation?

        init(onProgress: @escaping (Double) -> Void, onExtracted: @escaping (ExtractedArticle) -> Void) {
            self.onProgress = onProgress
            self.onExtracted = onExtracted
        }

        func observe(_ webView: WKWebView) {
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async {
                    self?.onProgress(view.estimatedProgress)
                }
            }
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                guard let self, !self.didExtractForCurrentLoad else { return }
                let host = view.url?.host?.lowercased() ?? ""
                if !host.isEmpty && !host.contains("news.google.com") && !host.contains("consent.google.com") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self, weak view] in
                        guard let self, let view, !self.didExtractForCurrentLoad else { return }
                        self.scheduleTwoPassExtraction(from: view)
                    }
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let scheme = navigationAction.request.url?.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http" || scheme == "about") else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !didExtractForCurrentLoad else { return }
            let currentHost = webView.url?.host?.lowercased() ?? ""
            if currentHost.contains("news.google.com") || currentHost.contains("consent.google.com") {
                return
            }
            scheduleTwoPassExtraction(from: webView)
        }

        private func scheduleTwoPassExtraction(from webView: WKWebView) {
            guard !didExtractForCurrentLoad else { return }
            didExtractForCurrentLoad = true
            let tokenAtStart = lastLoadedToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak webView] in
                guard let self, let webView, self.lastLoadedToken == tokenAtStart else { return }
                self.extractReaderPayload(from: webView) { [weak self, weak webView] count in
                    if count < 2 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                            guard let self, let webView, self.lastLoadedToken == tokenAtStart else { return }
                            self.extractReaderPayload(from: webView, completion: nil)
                        }
                    }
                }
            }
        }

        private func extractReaderPayload(from webView: WKWebView, completion: ((Int) -> Void)?) {
            webView.evaluateJavaScript(ArticleExtractor.webViewReadabilityJS) { [weak self] raw, _ in
                guard let jsonStr = raw as? String,
                      let data = jsonStr.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion?(0)
                    return
                }
                let resolvedURL = (obj["resolvedURL"] as? String) ?? webView.url?.absoluteString ?? ""
                let title = (obj["title"] as? String) ?? ""
                let byline = obj["byline"] as? String
                let image = obj["image"] as? String
                let paragraphs = (obj["paragraphs"] as? [String]) ?? []

                var blocks: [ReaderBlock] = []
                if let rawBlocks = obj["blocks"] as? [[String: Any]] {
                    for b in rawBlocks {
                        guard let type = b["type"] as? String else { continue }
                        switch type {
                        case "paragraph":
                            if let txt = b["text"] as? String { blocks.append(.paragraph(txt)) }
                        case "subheading":
                            if let txt = b["text"] as? String { blocks.append(.subheading(txt)) }
                        case "image":
                            if let url = b["url"] as? String {
                                let cap = b["caption"] as? String
                                blocks.append(.image(urlString: url, caption: cap))
                            }
                        default:
                            break
                        }
                    }
                }

                let article = ExtractedArticle(
                    resolvedURLString: resolvedURL,
                    title: title,
                    byline: byline,
                    leadImageURLString: image,
                    paragraphs: paragraphs,
                    blocks: blocks.isEmpty ? nil : blocks
                )
                DispatchQueue.main.async {
                    if paragraphs.count >= 2 || completion == nil {
                        self?.onExtracted(article)
                    }
                    completion?(paragraphs.count)
                }
            }
        }
    }
}
