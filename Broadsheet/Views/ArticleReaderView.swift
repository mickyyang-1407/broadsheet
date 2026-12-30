import SwiftUI
import WebKit

private struct ZoomedPhotoItem: Identifiable {
    let id = UUID()
    let url: URL
    let caption: String?
}

/// Broadsheet Article Reader: Clean Photo-Preserving Reader Mode + Native Ad-Blocked Web View.
/// - Renders ordered editorial blocks (prose paragraphs, subheadings, AND genuine newsroom photos with captions)
///   while blocking ad networks, trackers, banners, and boilerplate.
/// - Applies user-chosen Font Family, Text Size, Line Spacing, and Eye-Care Paper Theme live.
/// - Attaches Apple WebKit `WKContentRuleList` (`AdBlockerEngine`) when Web Mode is active.
/// - Unmounts `WKWebView` immediately after extracting redirected or JS-rendered pages (zero hidden ad JS!).
public struct ArticleReaderView: View {
    @Bindable var store: NewsStore
    let article: NewsArticle
    let isEmbeddedPane: Bool
    let isHalfOpenHinge: Bool
    let onSelectNextArticle: ((NewsArticle) -> Void)?

    @State private var isLoadingReader: Bool = false
    @State private var needsWebFallback: Bool = false
    @State private var webLoadError: String?
    @State private var extracted: ExtractedArticle?
    @State private var webResolvedURL: URL?
    @State private var webProgress: Double = 0
    @State private var reloadToken: UUID = UUID()
    @State private var extractionTimeoutTask: Task<Void, Never>?
    @State private var showAppearancePanel: Bool = false
    @State private var zoomedPhoto: ZoomedPhotoItem?
    @State private var compiledAdBlocker: WKContentRuleList?

    @ScaledMetric(relativeTo: .title) private var baseHeadlineSize: CGFloat = 29
    @ScaledMetric(relativeTo: .title3) private var baseSubheadSize: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var baseBodySize: CGFloat = 17.5

    @Environment(\.openURL) private var openURL

    public init(
        store: NewsStore,
        article: NewsArticle,
        isEmbeddedPane: Bool,
        isHalfOpenHinge: Bool = false,
        onSelectNextArticle: ((NewsArticle) -> Void)? = nil
    ) {
        self.store = store
        self.article = article
        self.isEmbeddedPane = isEmbeddedPane
        self.isHalfOpenHinge = isHalfOpenHinge
        self.onSelectNextArticle = onSelectNextArticle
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
        return (isGoogleRedirect || needsWebFallback) && extracted == nil && isLoadingReader
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                readerToolbar
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                Divider().overlay(paper.primaryInkColor.opacity(0.14))

                ZStack {
                    if shouldMountWebView, let url = activeURL {
                        WebArticleRepresentable(
                            url: url,
                            reloadToken: reloadToken,
                            contentRuleList: store.adBlockerEnabled ? compiledAdBlocker : nil,
                            onProgress: { webProgress = $0 },
                            onExtracted: { extractedForURL, result in
                                guard self.activeURLString == extractedForURL else { return }
                                webResolvedURL = result.resolvedURL
                                if !result.paragraphs.isEmpty {
                                    extracted = result
                                    store.storeExtractedArticle(result, for: extractedForURL)
                                }
                                if let img = result.leadImageURLString {
                                    store.updateArticleImage(urlString: extractedForURL, imageURLString: img)
                                }
                                webLoadError = nil
                                isLoadingReader = false
                                needsWebFallback = false
                            },
                            onLoadFailed: { failedURL, errorMessage in
                                guard self.activeURLString == failedURL else { return }
                                if isReaderMode {
                                    isLoadingReader = false
                                    needsWebFallback = false
                                } else {
                                    webLoadError = errorMessage
                                }
                            },
                            onConsentWallDetected: { consentURL in
                                guard self.activeURLString == consentURL else { return }
                                if isReaderMode {
                                    isLoadingReader = false
                                    needsWebFallback = false
                                }
                            }
                        )
                        .opacity(isReaderMode ? 0.01 : 1)
                        .allowsHitTesting(!isReaderMode)
                    }

                    if !isReaderMode, let webLoadError {
                        ContentUnavailableView {
                            Label(NSLocalizedString("status.error_title", comment: ""), systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(webLoadError)
                        } actions: {
                            HStack(spacing: 12) {
                                Button(NSLocalizedString("action.retry", comment: "")) {
                                    self.webLoadError = nil
                                    self.reloadToken = UUID()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(EditorialTheme.crimsonAccent)

                                if let url = webResolvedURL ?? activeURL {
                                    Button(NSLocalizedString("action.open_safari", comment: "")) {
                                        openURL(url)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(paper.backgroundColor)
                    }

                    if isReaderMode {
                        cleanReaderScrollView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(paper.backgroundColor)

            // Hinge-safe inline overlays when half-open (Book / Tabletop) so modals never straddle the physical fold!
            if isHalfOpenHinge && showAppearancePanel {
                ReadingAppearanceSheet(store: store, onClose: { showAppearancePanel = false })
                    .background(EditorialTheme.paperBackground)
                    .transition(.opacity)
            }

            if isHalfOpenHinge, let item = zoomedPhoto {
                FullScreenNewsPhotoView(url: item.url, caption: item.caption, onClose: { zoomedPhoto = nil })
                    .transition(.opacity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if compiledAdBlocker == nil {
                compiledAdBlocker = await AdBlockerEngine.loadCompiledRuleList()
            }
        }
        .task(id: "\(article.id)|\(activeURLString)") {
            if store.activeOutletURLString == nil {
                store.switchActiveOutlet(urlString: article.urlString, title: article.title, source: article.sourceName)
            }
            loadCurrentOutlet()
        }
        .onDisappear {
            extractionTimeoutTask?.cancel()
        }
        .fullScreenCover(
            item: Binding(
                get: { isHalfOpenHinge ? nil : zoomedPhoto },
                set: { zoomedPhoto = $0 }
            )
        ) { item in
            FullScreenNewsPhotoView(url: item.url, caption: item.caption)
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
            .popover(
                isPresented: Binding(
                    get: { isHalfOpenHinge ? false : showAppearancePanel },
                    set: { showAppearancePanel = $0 }
                )
            ) {
                ReadingAppearanceSheet(store: store)
                    .frame(minWidth: 320, minHeight: 460)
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
                Menu {
                    ShareLink(item: shareURL) {
                        Label(NSLocalizedString("action.share", comment: ""), systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = shareURL.absoluteString
                    } label: {
                        Label(NSLocalizedString("action.copy_link", comment: ""), systemImage: "doc.on.doc")
                    }
                    Button {
                        openURL(shareURL)
                    } label: {
                        Label(NSLocalizedString("action.open_safari", comment: ""), systemImage: "safari")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(paper.primaryInkColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(NSLocalizedString("action.share", comment: ""))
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
        .frame(minHeight: 44)
    }

    // MARK: - Clean Photo-Preserving Broadsheet Reader Body

    private var cleanReaderScrollView: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear
                        .frame(height: 0)
                        .id("readerTop")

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

                    // Byline & Publication Dateline Row (explicitly inherits active paper theme contrast!)
                    VStack(alignment: .leading, spacing: 4) {
                        PublisherBadge(
                            name: activeSource,
                            monogram: String(activeSource.prefix(2)).uppercased(),
                            timestamp: article.relativeTimeString,
                            primaryColor: paper.primaryInkColor,
                            secondaryColor: paper.secondaryInkColor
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

                    // Lead Editorial Photograph (tap to zoom full-screen)
                    let startsWithInlinePhoto: Bool = {
                        if let first = extracted?.blocks.first, case .image = first { return true }
                        return false
                    }()
                    if !startsWithInlinePhoto, let heroURL = extracted?.leadImageURL ?? article.imageURL {
                        Button {
                            zoomedPhoto = ZoomedPhotoItem(url: heroURL, caption: nil)
                        } label: {
                            StoryThumbnailView(url: heroURL, sourceName: activeSource, cornerRadius: 4)
                                .frame(maxWidth: .infinity)
                                .frame(height: isEmbeddedPane ? 280 : 220)
                        }
                        .buttonStyle(.plain)
                    }

                    if !article.relatedCoverage.isEmpty {
                        fullCoverageStrip
                    }

                    Divider().overlay(paper.primaryInkColor.opacity(0.14))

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
                                            Button {
                                                zoomedPhoto = ZoomedPhotoItem(url: imgURL, caption: caption)
                                            } label: {
                                                StoryThumbnailView(url: imgURL, sourceName: activeSource, cornerRadius: 4)
                                                    .frame(maxWidth: .infinity)
                                                    .frame(minHeight: 180, maxHeight: isEmbeddedPane ? 340 : 260)
                                            }
                                            .buttonStyle(.plain)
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
                        VStack(alignment: .leading, spacing: 14) {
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
                            .padding(.top, 4)
                            readerSkeletonPlaceholder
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

                    if let nextStory = store.nextArticle(after: article) {
                        upNextFooterCard(nextStory)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, isEmbeddedPane ? 30 : 18)
                .padding(.vertical, 22)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(paper.backgroundColor)
            .onChange(of: article.id) { _, _ in
                scrollProxy.scrollTo("readerTop", anchor: .top)
            }
            .onChange(of: activeURLString) { _, _ in
                scrollProxy.scrollTo("readerTop", anchor: .top)
            }
        }
    }

    private var readerSkeletonPlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([1.0, 0.94, 0.88, 0.97, 0.65], id: \.self) { ratio in
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(paper.surfaceColor)
                        .frame(width: geo.size.width * ratio, height: 12)
                }
                .frame(height: 12)
            }
        }
        .padding(.top, 4)
        .accessibilityHidden(true)
    }

    private func upNextFooterCard(_ nextStory: NewsArticle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 2) {
                Rectangle().fill(paper.primaryInkColor.opacity(0.65)).frame(height: 1.5)
                Rectangle().fill(paper.primaryInkColor.opacity(0.25)).frame(height: 0.5)
            }

            Button {
                if let onSelectNextArticle {
                    onSelectNextArticle(nextStory)
                } else {
                    store.openArticle(nextStory, explicit: true)
                }
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(NSLocalizedString("reader.up_next", comment: ""))
                            .font(.caption2.weight(.heavy))
                            .tracking(1.0)
                            .foregroundStyle(EditorialTheme.crimsonAccent)
                            .textCase(.uppercase)
                        Text(nextStory.title)
                            .font(fontFamily.headlineFont(size: 17))
                            .foregroundStyle(paper.primaryInkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(nextStory.sourceName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(paper.secondaryInkColor)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.title3)
                        .foregroundStyle(EditorialTheme.crimsonAccent)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("upNextStoryButton")
        }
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
        .frame(minHeight: 44)
    }

    // MARK: - Loading Orchestration

    private func startExtractionTimeout(for targetURLString: String, seconds: Double = 8.5) {
        extractionTimeoutTask?.cancel()
        extractionTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self.activeURLString == targetURLString && self.isLoadingReader {
                    self.isLoadingReader = false
                    self.needsWebFallback = false
                }
            }
        }
    }

    private func loadCurrentOutlet() {
        let targetURLString = activeURLString
        let targetTitle = activeTitle
        webResolvedURL = nil
        webLoadError = nil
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
        needsWebFallback = false
        isLoadingReader = true
        startExtractionTimeout(for: targetURLString, seconds: 8.5)

        // Fast-path: direct publisher URLs extract cleanly in pure Swift first;
        // if the site is JS-rendered (0 paragraphs), fall back cleanly to headless ad-blocked WKWebView with a fresh timeout.
        if !(url.host?.lowercased().contains("news.google.com") ?? false) {
            Task {
                let result = try? await ArticleExtractor.fetchAndExtract(url: url, fallbackTitle: targetTitle)
                await MainActor.run {
                    guard self.activeURLString == targetURLString else { return }
                    if let result, !result.paragraphs.isEmpty {
                        self.extracted = result
                        self.webResolvedURL = result.resolvedURL
                        self.store.storeExtractedArticle(result, for: targetURLString)
                        if let img = result.leadImageURLString {
                            self.store.updateArticleImage(urlString: targetURLString, imageURLString: img)
                        }
                        self.isLoadingReader = false
                    } else if self.isLoadingReader {
                        self.needsWebFallback = true
                        self.startExtractionTimeout(for: targetURLString, seconds: 8.5)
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
    let onExtracted: (String, ExtractedArticle) -> Void
    let onLoadFailed: (String, String) -> Void
    let onConsentWallDetected: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onProgress: onProgress,
            onExtracted: onExtracted,
            onLoadFailed: onLoadFailed,
            onConsentWallDetected: onConsentWallDetected
        )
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
        context.coordinator.currentRequestURLString = url.absoluteString
        context.coordinator.hadRuleList = (contentRuleList != nil)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        context.coordinator.onExtracted = onExtracted
        context.coordinator.onLoadFailed = onLoadFailed
        context.coordinator.onConsentWallDetected = onConsentWallDetected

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
            context.coordinator.currentRequestURLString = url.absoluteString
            context.coordinator.didExtractForCurrentLoad = false
            webView.stopLoading()
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown(webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var onProgress: (Double) -> Void
        var onExtracted: (String, ExtractedArticle) -> Void
        var onLoadFailed: (String, String) -> Void
        var onConsentWallDetected: (String) -> Void
        var lastLoadedToken: UUID?
        var currentRequestURLString: String = ""
        var didExtractForCurrentLoad = false
        var hadRuleList = false
        var isDismantled = false
        private var progressObservation: NSKeyValueObservation?
        private var urlObservation: NSKeyValueObservation?

        init(
            onProgress: @escaping (Double) -> Void,
            onExtracted: @escaping (String, ExtractedArticle) -> Void,
            onLoadFailed: @escaping (String, String) -> Void,
            onConsentWallDetected: @escaping (String) -> Void
        ) {
            self.onProgress = onProgress
            self.onExtracted = onExtracted
            self.onLoadFailed = onLoadFailed
            self.onConsentWallDetected = onConsentWallDetected
        }

        func teardown(_ webView: WKWebView) {
            isDismantled = true
            progressObservation?.invalidate()
            progressObservation = nil
            urlObservation?.invalidate()
            urlObservation = nil
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeAllContentRuleLists()
        }

        func observe(_ webView: WKWebView) {
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async {
                    guard let self, !self.isDismantled else { return }
                    self.onProgress(view.estimatedProgress)
                }
            }
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                guard let self, !self.isDismantled, !self.didExtractForCurrentLoad else { return }
                let host = view.url?.host?.lowercased() ?? ""
                if host.contains("consent.google.com") {
                    let reqURL = self.currentRequestURLString
                    DispatchQueue.main.async { [weak self] in
                        guard let self, !self.isDismantled else { return }
                        self.onConsentWallDetected(reqURL)
                    }
                    return
                }
                if !host.isEmpty && !host.contains("news.google.com") {
                    let tokenAtStart = self.lastLoadedToken
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self, weak view] in
                        guard let self, let view, !self.isDismantled, self.lastLoadedToken == tokenAtStart, !self.didExtractForCurrentLoad else { return }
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
            // Handle target="_blank" links cleanly inside the same web view instead of silently failing
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !isDismantled, !didExtractForCurrentLoad else { return }
            let currentHost = webView.url?.host?.lowercased() ?? ""
            if currentHost.contains("consent.google.com") {
                onConsentWallDetected(currentRequestURLString)
                return
            }
            if currentHost.contains("news.google.com") {
                return
            }
            scheduleTwoPassExtraction(from: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(error)
        }

        private func handleNavigationFailure(_ error: Error) {
            guard !isDismantled else { return }
            let nsErr = error as NSError
            // Ignore benign cancellation errors triggered during rapid redirects or story switches
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
            if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102 { return }
            let failedURL = currentRequestURLString
            let message = error.localizedDescription
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isDismantled else { return }
                self.onLoadFailed(failedURL, message)
            }
        }

        private func scheduleTwoPassExtraction(from webView: WKWebView) {
            guard !isDismantled, !didExtractForCurrentLoad else { return }
            didExtractForCurrentLoad = true
            let tokenAtStart = lastLoadedToken
            let requestURLAtStart = currentRequestURLString
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak webView] in
                guard let self, let webView, !self.isDismantled, self.lastLoadedToken == tokenAtStart else { return }
                self.extractReaderPayload(from: webView, expectedToken: tokenAtStart, expectedRequestURL: requestURLAtStart) { [weak self, weak webView] count in
                    if count < 2 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                            guard let self, let webView, !self.isDismantled, self.lastLoadedToken == tokenAtStart else { return }
                            self.extractReaderPayload(from: webView, expectedToken: tokenAtStart, expectedRequestURL: requestURLAtStart, completion: nil)
                        }
                    }
                }
            }
        }

        private func extractReaderPayload(
            from webView: WKWebView,
            expectedToken: UUID?,
            expectedRequestURL: String,
            completion: ((Int) -> Void)?
        ) {
            webView.evaluateJavaScript(ArticleExtractor.webViewReadabilityJS) { [weak self] raw, _ in
                guard let self, !self.isDismantled, self.lastLoadedToken == expectedToken else { return }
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
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isDismantled, self.lastLoadedToken == expectedToken else { return }
                    if paragraphs.count >= 2 || completion == nil {
                        self.onExtracted(expectedRequestURL, article)
                    }
                    completion?(paragraphs.count)
                }
            }
        }
    }
}

// MARK: - Full-Screen News Photograph Lightbox (Pinch-to-Zoom + Clamped Pan + Error Recovery)

private struct FullScreenNewsPhotoView: View {
    let url: URL
    let caption: String?
    var onClose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var loadedImage: UIImage?
    @State private var didFailLoad: Bool = false
    @State private var loadAttempt: Int = 0
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    private func closeLightbox() {
        if let onClose { onClose() } else { dismiss() }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if let image = loadedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoomScale)
                        .offset(panOffset)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    zoomScale = min(max(lastZoomScale * value.magnification, 1.0), 4.0)
                                    if zoomScale <= 1.01 {
                                        panOffset = .zero
                                        lastPanOffset = .zero
                                    }
                                }
                                .onEnded { _ in
                                    lastZoomScale = zoomScale
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { value in
                                    guard zoomScale > 1.05 else { return }
                                    let maxX = geo.size.width * (zoomScale - 1) * 0.5
                                    let maxY = geo.size.height * (zoomScale - 1) * 0.5
                                    let nextX = min(max(lastPanOffset.width + value.translation.width, -maxX), maxX)
                                    let nextY = min(max(lastPanOffset.height + value.translation.height, -maxY), maxY)
                                    panOffset = CGSize(width: nextX, height: nextY)
                                }
                                .onEnded { _ in
                                    lastPanOffset = panOffset
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                if zoomScale > 1.2 {
                                    zoomScale = 1.0
                                    lastZoomScale = 1.0
                                    panOffset = .zero
                                    lastPanOffset = .zero
                                } else {
                                    zoomScale = 2.2
                                    lastZoomScale = 2.2
                                }
                            }
                        }
                } else if didFailLoad {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.75))
                        Button(NSLocalizedString("action.retry", comment: "")) {
                            didFailLoad = false
                            loadAttempt += 1
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(EditorialTheme.crimsonAccent)
                    }
                } else {
                    ProgressView()
                        .tint(.white)
                }

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            closeLightbox()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel(NSLocalizedString("action.close", comment: ""))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    Spacer()

                    if let caption, !caption.isEmpty {
                        Text(caption)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.92))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                }
            }
        }
        .task(id: "\(url.absoluteString)|\(loadAttempt)") {
            didFailLoad = false
            if let cached = EditorialImageCache.shared.cachedImage(for: url) {
                loadedImage = cached
                return
            }
            loadedImage = nil
            if let fetched = await EditorialImageCache.shared.loadImage(from: url) {
                loadedImage = fetched
            } else if !Task.isCancelled {
                didFailLoad = true
            }
        }
    }
}
