import SwiftUI

/// New York Times–inspired Editorial Broadsheet feed:
/// - Classic double-rule newspaper masthead + dateline
/// - Continuous newsprint surface with crisp horizontal hairlines (no boxy floating SaaS cards)
/// - Commanding headline-first Front Page Lead + left-ruled Full Coverage links
/// - Rule-separated story rows with sharp 4pt press photography and left crimson active indicator
public struct HeadlinesFeedView: View {
    @Bindable var store: NewsStore
    let metrics: DuoMetrics
    let paneWidth: CGFloat
    let isTabletopCompact: Bool
    let onSelectArticle: (NewsArticle) -> Void
    let onSelectRelated: ((NewsArticle, RelatedCoverage) -> Void)?
    let onOpenEditionPicker: () -> Void
    let onOpenSettings: () -> Void

    @State private var isSearchExpanded = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isNarrowSidebar: Bool {
        paneWidth < 330
    }

    private var isUltraNarrowSidebar: Bool {
        paneWidth < 290
    }

    private static let todayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f
    }()

    public init(
        store: NewsStore,
        metrics: DuoMetrics,
        paneWidth: CGFloat? = nil,
        isTabletopCompact: Bool = false,
        onSelectArticle: @escaping (NewsArticle) -> Void,
        onSelectRelated: ((NewsArticle, RelatedCoverage) -> Void)? = nil,
        onOpenEditionPicker: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.store = store
        self.metrics = metrics
        self.paneWidth = paneWidth ?? metrics.size.width
        self.isTabletopCompact = isTabletopCompact
        self.onSelectArticle = onSelectArticle
        self.onSelectRelated = onSelectRelated
        self.onOpenEditionPicker = onOpenEditionPicker
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        VStack(spacing: 0) {
            mastheadBar
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

            if isSearchExpanded || !store.searchQuery.isEmpty {
                searchFieldRow
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                categoryChipsBar
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }

            // Iconic NYT Front-Page Double Rule separating masthead/sections from the broadsheet paper
            nytDoubleRule

            feedContent
        }
        .clipped()
        .background(EditorialTheme.paperBackground)
    }

    private var nytDoubleRule: some View {
        VStack(spacing: 2) {
            Rectangle()
                .fill(EditorialTheme.inkPrimary.opacity(0.85))
                .frame(height: 1.5)
            Rectangle()
                .fill(EditorialTheme.inkPrimary.opacity(0.32))
                .frame(height: 0.5)
        }
    }

    // MARK: - Classic NYT Broadsheet Masthead (Progressively Adapts When Sidebar Dragged Narrow)

    private var mastheadBar: some View {
        let iconVisualSize: CGFloat = isNarrowSidebar ? 34 : 38
        let iconHitSize: CGFloat = 44

        return VStack(spacing: isTabletopCompact ? 4 : 6) {
            if !isTabletopCompact {
                HStack(alignment: .center, spacing: isNarrowSidebar ? 4 : 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NSLocalizedString("app.name", comment: ""))
                            .font(store.readerFontFamily.headlineFont(size: isUltraNarrowSidebar ? 19 : (isNarrowSidebar ? 21 : 24)))
                            .tracking(-0.3)
                            .foregroundStyle(EditorialTheme.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: true, vertical: false)

                        if dynamicTypeSize.isAccessibilitySize || isNarrowSidebar {
                            Text(compactDateline)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(store.isGrabbingAll ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary)
                                .lineLimit(1)
                        } else {
                            HStack(spacing: 5) {
                                Text(Self.todayFormatter.string(from: Date()))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(EditorialTheme.inkSecondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)

                                if let summary = statusSubline {
                                    Text("·")
                                        .font(.caption2)
                                        .foregroundStyle(EditorialTheme.inkSecondary)
                                    Text(summary)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(store.isGrabbingAll ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isSearchExpanded.toggle()
                            if !isSearchExpanded {
                                store.updateSearch("")
                            }
                        }
                    } label: {
                        Image(systemName: isSearchExpanded ? "xmark" : "magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditorialTheme.inkPrimary)
                            .frame(width: iconVisualSize, height: iconVisualSize)
                            .background(EditorialTheme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: iconHitSize, height: iconHitSize)
                    .contentShape(Rectangle())
                    .accessibilityLabel(NSLocalizedString("action.search_placeholder", comment: ""))
                    .accessibilityIdentifier("toggleSearchButton")

                    Button(action: onOpenSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditorialTheme.inkPrimary)
                            .frame(width: iconVisualSize, height: iconVisualSize)
                            .background(EditorialTheme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: iconHitSize, height: iconHitSize)
                    .contentShape(Rectangle())
                    .accessibilityLabel(NSLocalizedString("settings.title", comment: ""))
                    .accessibilityIdentifier("settingsButton")
                }
            }

            // Edition Switcher + One-Tap Grab All Controls (Zero ellipsis even at 260pt minimum width!)
            HStack(spacing: 6) {
                Button(action: onOpenEditionPicker) {
                    HStack(spacing: 5) {
                        Text(store.currentEdition.flagEmoji)
                            .font(.subheadline)
                        Text(isUltraNarrowSidebar ? store.currentEdition.countryCode : store.currentEdition.nativeName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if !isTabletopCompact && !isNarrowSidebar {
                            Text("· \(store.currentEdition.languageLabel)")
                                .font(.caption2)
                                .foregroundStyle(EditorialTheme.inkSecondary)
                                .lineLimit(1)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(EditorialTheme.inkSecondary)
                    }
                    .foregroundStyle(EditorialTheme.inkPrimary)
                    .padding(.horizontal, isNarrowSidebar ? 9 : 11)
                    .padding(.vertical, 7)
                    .background(EditorialTheme.subtleSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("editionPickerButton")

                Spacer(minLength: 4)

                if isTabletopCompact {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isSearchExpanded.toggle()
                            if !isSearchExpanded {
                                store.updateSearch("")
                            }
                        }
                    } label: {
                        Image(systemName: isSearchExpanded ? "xmark" : "magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditorialTheme.inkPrimary)
                            .frame(width: 34, height: 34)
                            .background(EditorialTheme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel(NSLocalizedString("action.search_placeholder", comment: ""))
                    .accessibilityIdentifier("toggleSearchButton")

                    Button(action: onOpenSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditorialTheme.inkPrimary)
                            .frame(width: 34, height: 34)
                            .background(EditorialTheme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel(NSLocalizedString("settings.title", comment: ""))
                    .accessibilityIdentifier("settingsButton")
                }

                Button {
                    if !store.isGrabbingAll {
                        store.startGrabAll(forceRefresh: true)
                    }
                } label: {
                    HStack(spacing: 4) {
                        if store.isGrabbingAll {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                            if let p = store.grabAllProgress {
                                Text("\(p.completedSections)/\(p.totalSections)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.caption2.weight(.bold))
                            Text(NSLocalizedString(isNarrowSidebar ? "action.grab_short" : "action.grab_all", comment: ""))
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, isNarrowSidebar ? 10 : 12)
                    .padding(.vertical, 7)
                    .background(
                        store.isGrabbingAll ? EditorialTheme.crimsonBusy : EditorialTheme.crimsonAccent,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("grabAllButton")
            }
        }
        .padding(.horizontal, isNarrowSidebar ? 10 : 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var compactDateline: String {
        let shortDate = Self.shortDateFormatter.string(from: Date())
        if store.isGrabbingAll, let p = store.grabAllProgress {
            return "\(shortDate) · \(p.completedSections)/\(p.totalSections)"
        }
        let totalCount = store.articlesByCategory.values.reduce(0) { $0 + $1.count }
        if totalCount > 0 {
            return "\(shortDate) · \(totalCount)"
        }
        return shortDate
    }

    private var statusSubline: String? {
        if store.isGrabbingAll, let p = store.grabAllProgress {
            return "\(p.completedSections)/\(p.totalSections) · \(p.totalStories)"
        }
        if let summary = store.lastGrabSummary {
            return summary
        }
        if store.isShowingCachedData {
            return NSLocalizedString("status.offline_cached", comment: "")
        }
        return nil
    }

    // MARK: - Live Global Search Field

    private var searchFieldRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(EditorialTheme.inkSecondary)

            TextField(
                NSLocalizedString("action.search_placeholder", comment: ""),
                text: Binding(
                    get: { store.searchQuery },
                    set: { store.updateSearch($0) }
                )
            )
            .font(.subheadline)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .accessibilityIdentifier("globalSearchField")

            if store.isSearching {
                ProgressView().controlSize(.mini)
            } else if !store.searchQuery.isEmpty {
                Button {
                    store.updateSearch("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(EditorialTheme.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(EditorialTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    // MARK: - NYT Section Rail (Clean Underline Tabs)

    private var categoryChipsBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(NewsCategory.allCases) { cat in
                        let isSelected = store.selectedCategory == cat
                        let count = store.articlesByCategory[cat]?.count ?? 0
                        Button {
                            store.selectCategory(cat)
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo(cat, anchor: .center)
                            }
                        } label: {
                            VStack(spacing: 4) {
                                HStack(spacing: 4) {
                                    Text(cat.localizedTitle)
                                        .font(.subheadline.weight(isSelected ? .bold : .medium))
                                    if count > 0 && !isSelected {
                                        Text("\(count)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(EditorialTheme.inkSecondary)
                                    }
                                }
                                .foregroundStyle(isSelected ? EditorialTheme.inkPrimary : EditorialTheme.inkSecondary)

                                Rectangle()
                                    .fill(isSelected ? EditorialTheme.inkPrimary : Color.clear)
                                    .frame(height: 2)
                            }
                            .padding(.top, 6)
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .id(cat)
                        .accessibilityIdentifier("categoryChip_\(cat.rawValue)")
                    }
                }
                .padding(.horizontal, 14)
            }
            .clipped()
        }
    }

    // MARK: - NYT Broadsheet Paper Stream

    @ViewBuilder
    private var feedContent: some View {
        let articles = store.currentArticles

        if store.isLoadingCurrentSection && articles.isEmpty {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(EditorialTheme.crimsonAccent)
                Text(String(format: NSLocalizedString("status.loading_edition", comment: ""), store.currentEdition.shortDisplayName))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(EditorialTheme.inkSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.errorMessage, articles.isEmpty {
            ContentUnavailableView {
                Label(NSLocalizedString("status.error_title", comment: ""), systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button(NSLocalizedString("action.retry", comment: "")) {
                    Task { await store.loadCurrentSection(forceRefresh: true) }
                }
                .buttonStyle(.borderedProminent)
                .tint(EditorialTheme.crimsonAccent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if articles.isEmpty {
            ContentUnavailableView(
                NSLocalizedString("status.no_results_title", comment: ""),
                systemImage: "newspaper",
                description: Text(NSLocalizedString("status.no_results_desc", comment: ""))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let useTwoColumnGrid = (metrics.tier == .medium && !metrics.showsTwoPageSpread && !isTabletopCompact && !dynamicTypeSize.isAccessibilitySize)
            ScrollView {
                if useTwoColumnGrid {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let lead = articles.first {
                            heroView(for: lead)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(EditorialTheme.inkPrimary.opacity(0.22)).frame(height: 1)
                                        .padding(.horizontal, 16)
                                }
                                .id(lead.id)
                        }
                        let remaining = Array(articles.dropFirst())
                        let rowCount = (remaining.count + 1) / 2
                        ForEach(0..<rowCount, id: \.self) { rowIdx in
                            let leftItem = remaining[rowIdx * 2]
                            let rightItem = (rowIdx * 2 + 1 < remaining.count) ? remaining[rowIdx * 2 + 1] : nil
                            HStack(alignment: .top, spacing: 0) {
                                NYTStoryRow(
                                    article: leftItem,
                                    fontFamily: store.readerFontFamily,
                                    isSelected: false,
                                    isRead: store.isRead(leftItem),
                                    isSaved: store.isSaved(leftItem),
                                    compactMedia: true,
                                    onTap: { onSelectArticle(leftItem) },
                                    onToggleSave: { store.toggleSave(leftItem) }
                                )
                                Rectangle()
                                    .fill(EditorialTheme.hairlineRule)
                                    .frame(width: 0.75)
                                    .padding(.vertical, 14)
                                if let rightItem {
                                    NYTStoryRow(
                                        article: rightItem,
                                        fontFamily: store.readerFontFamily,
                                        isSelected: false,
                                        isRead: store.isRead(rightItem),
                                        isSaved: store.isSaved(rightItem),
                                        compactMedia: true,
                                        onTap: { onSelectArticle(rightItem) },
                                        onToggleSave: { store.toggleSave(rightItem) }
                                    )
                                } else {
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                            .overlay(alignment: .bottom) {
                                Divider().overlay(EditorialTheme.hairlineRule).padding(.horizontal, 16)
                            }
                            .id(leftItem.id)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: 780)
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let lead = articles.first {
                            heroView(for: lead)
                                .overlay(alignment: .bottom) {
                                    Rectangle()
                                        .fill(EditorialTheme.inkPrimary.opacity(0.24))
                                        .frame(height: 1)
                                        .padding(.horizontal, 16)
                                }
                                .id(lead.id)
                        }
                        ForEach(articles.dropFirst()) { article in
                            NYTStoryRow(
                                article: article,
                                fontFamily: store.readerFontFamily,
                                isSelected: (metrics.showsTwoPageSpread || isTabletopCompact) && store.selectedArticle?.id == article.id,
                                isRead: store.isRead(article),
                                isSaved: store.isSaved(article),
                                compactMedia: isTabletopCompact || isUltraNarrowSidebar,
                                onTap: { onSelectArticle(article) },
                                onToggleSave: { store.toggleSave(article) }
                            )
                            .overlay(alignment: .bottom) {
                                Divider().overlay(EditorialTheme.hairlineRule).padding(.horizontal, isNarrowSidebar ? 12 : 16)
                            }
                            .id(article.id)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: metrics.showsTwoPageSpread ? .infinity : 760)
                    .frame(maxWidth: .infinity)
                }
            }
            .scrollPosition(id: $store.feedScrollAnchorID, anchor: .top)
            .refreshable {
                await store.loadCurrentSection(forceRefresh: true)
            }
            .onChange(of: store.selectedCategory) { _, _ in
                store.feedScrollAnchorID = store.currentArticles.first?.id
            }
            .onChange(of: store.currentEdition.id) { _, _ in
                store.feedScrollAnchorID = store.currentArticles.first?.id
            }
        }
    }

    private func heroView(for lead: NewsArticle) -> some View {
        NYTFrontPageLead(
            article: lead,
            fontFamily: store.readerFontFamily,
            isSelected: (metrics.showsTwoPageSpread || isTabletopCompact) && store.selectedArticle?.id == lead.id,
            isRead: store.isRead(lead),
            isSaved: store.isSaved(lead),
            compactHeight: isTabletopCompact,
            onTap: { onSelectArticle(lead) },
            onToggleSave: { store.toggleSave(lead) },
            onTapRelated: { rel in
                if let onSelectRelated {
                    onSelectRelated(lead, rel)
                } else {
                    store.openArticle(lead, explicit: true, outletOverride: rel)
                }
            }
        )
    }
}

// MARK: - NYT Front-Page Lead Story (Headline-First Broadsheet Hierarchy)

private struct NYTFrontPageLead: View {
    let article: NewsArticle
    let fontFamily: ReaderFontFamily
    let isSelected: Bool
    let isRead: Bool
    let isSaved: Bool
    let compactHeight: Bool
    let onTap: () -> Void
    let onToggleSave: () -> Void
    let onTapRelated: (RelatedCoverage) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .title) private var leadHeadlineSize: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 10) {
                    // Kicker line
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            kickerLabel
                            if article.totalOutletsCount > 1 {
                                coverageBadge
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            kickerLabel
                            Spacer(minLength: 4)
                            if article.totalOutletsCount > 1 {
                                coverageBadge
                            }
                        }
                    }

                    // Commanding NYT Display Serif Headline ABOVE the photograph!
                    Text(article.title)
                        .font(fontFamily.headlineFont(size: leadHeadlineSize))
                        .tracking(-0.3)
                        .lineSpacing(3)
                        .foregroundStyle(isRead && !isSelected ? EditorialTheme.inkPrimary.opacity(0.62) : EditorialTheme.inkPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    // Refined summary deck (NYT style)
                    if let summary = article.summary {
                        Text(summary)
                            .font(fontFamily.bodyFont(size: 15))
                            .lineSpacing(3)
                            .foregroundStyle(EditorialTheme.inkSecondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }

                    // Sharp-cornered (4pt print radius) lead press photograph
                    if let photoURL = article.imageURL, !compactHeight {
                        StoryThumbnailView(
                            url: photoURL,
                            sourceName: article.sourceName,
                            cornerRadius: 4
                        )
                        .frame(height: 196)
                        .frame(maxWidth: .infinity)
                    }

                    PublisherBadge(
                        name: article.sourceName,
                        monogram: article.sourceMonogram,
                        timestamp: article.relativeTimeString
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Left-ruled NYT "Related / Full Coverage" stack
            if !article.relatedCoverage.isEmpty && !compactHeight {
                VStack(alignment: .leading, spacing: 8) {
                    Text(NSLocalizedString("action.full_coverage", comment: ""))
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(EditorialTheme.inkSecondary)
                        .textCase(.uppercase)

                    ForEach(article.relatedCoverage.prefix(3)) { rel in
                        Button {
                            onTapRelated(rel)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Rectangle()
                                    .fill(EditorialTheme.inkPrimary.opacity(0.28))
                                    .frame(width: 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rel.title)
                                        .font(fontFamily.subheadingFont(size: 14))
                                        .foregroundStyle(EditorialTheme.inkPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(rel.sourceName)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(EditorialTheme.inkSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }

            HStack {
                Spacer()
                Button(action: onToggleSave) {
                    Label(
                        NSLocalizedString(isSaved ? "action.saved" : "action.save", comment: ""),
                        systemImage: isSaved ? "bookmark.fill" : "bookmark"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSaved ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .frame(minHeight: 38)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(isSelected ? EditorialTheme.subtleSurface.opacity(0.65) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(EditorialTheme.crimsonAccent)
                    .frame(width: 3)
            }
        }
        .contextMenu {
            Button(action: onToggleSave) {
                Label(
                    NSLocalizedString(isSaved ? "action.saved" : "action.save", comment: ""),
                    systemImage: isSaved ? "bookmark.slash" : "bookmark"
                )
            }
            if let url = article.url {
                ShareLink(item: url) {
                    Label(NSLocalizedString("action.share", comment: ""), systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = url.absoluteString
                } label: {
                    Label(NSLocalizedString("action.copy_link", comment: ""), systemImage: "doc.on.doc")
                }
                Button {
                    openURL(url)
                } label: {
                    Label(NSLocalizedString("action.open_safari", comment: ""), systemImage: "safari")
                }
            }
        }
        .accessibilityIdentifier("heroStoryCard")
    }

    private var kickerLabel: some View {
        Text(article.category.localizedTitle)
            .font(.caption2.weight(.heavy))
            .tracking(1.0)
            .foregroundStyle(EditorialTheme.crimsonAccent)
            .textCase(.uppercase)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var coverageBadge: some View {
        Label(
            String(format: NSLocalizedString("status.live_coverage_count", comment: ""), article.totalOutletsCount),
            systemImage: "square.stack.3d.up.fill"
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(EditorialTheme.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - NYT Rule-Separated Secondary Story Row

private struct NYTStoryRow: View {
    let article: NewsArticle
    let fontFamily: ReaderFontFamily
    let isSelected: Bool
    let isRead: Bool
    let isSaved: Bool
    let compactMedia: Bool
    let onTap: () -> Void
    let onToggleSave: () -> Void

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .headline) private var rowTitleSize: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(article.title)
                            .font(fontFamily.headlineFont(size: rowTitleSize))
                            .lineSpacing(2)
                            .foregroundStyle(isRead && !isSelected ? EditorialTheme.inkPrimary.opacity(0.62) : EditorialTheme.inkPrimary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)

                        if let summary = article.summary, article.relatedCoverage.isEmpty {
                            Text(summary)
                                .font(fontFamily.bodyFont(size: 13.5))
                                .foregroundStyle(EditorialTheme.inkSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        PublisherBadge(
                            name: article.sourceName,
                            monogram: article.sourceMonogram,
                            timestamp: article.relativeTimeString
                        )
                        .padding(.top, 2)
                    }

                    Spacer(minLength: 0)

                    if article.imageURL != nil && !compactMedia {
                        StoryThumbnailView(
                            url: article.imageURL,
                            sourceName: article.sourceName,
                            cornerRadius: 4
                        )
                        .frame(width: 86, height: 86)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if !article.relatedCoverage.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.caption2)
                            .foregroundStyle(EditorialTheme.crimsonAccent)
                        Text(String(format: NSLocalizedString("action.more_sources", comment: ""), article.relatedCoverage.count))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(EditorialTheme.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Button(action: onToggleSave) {
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline)
                        .foregroundStyle(isSaved ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString(isSaved ? "action.saved" : "action.save", comment: ""))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(isSelected ? EditorialTheme.subtleSurface.opacity(0.65) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(EditorialTheme.crimsonAccent)
                    .frame(width: 3)
            }
        }
        .contextMenu {
            Button(action: onToggleSave) {
                Label(
                    NSLocalizedString(isSaved ? "action.saved" : "action.save", comment: ""),
                    systemImage: isSaved ? "bookmark.slash" : "bookmark"
                )
            }
            if let url = article.url {
                ShareLink(item: url) {
                    Label(NSLocalizedString("action.share", comment: ""), systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = url.absoluteString
                } label: {
                    Label(NSLocalizedString("action.copy_link", comment: ""), systemImage: "doc.on.doc")
                }
                Button {
                    openURL(url)
                } label: {
                    Label(NSLocalizedString("action.open_safari", comment: ""), systemImage: "safari")
                }
            }
        }
    }
}
