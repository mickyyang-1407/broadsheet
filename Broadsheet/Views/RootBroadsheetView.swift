import SwiftUI

private enum ActiveOverlaySheet: Identifiable {
    case editions
    case settings

    var id: Self { self }
}

/// Top-level Duo-aware adaptive shell for Broadsheet.
/// - Preserves active reading article, Full Coverage outlet, Reader/Web toggle, and scroll anchor across ALL
///   transitions (Fold -> Unfold, Unfold -> Fold, Rotation, Split View, Book Mode, Tabletop Mode).
/// - When Half-Open (Book or Tabletop posture), displays Edition Picker and Settings inside a single pane
///   strictly beside the physical hinge instead of straddling the center fold.
public struct RootBroadsheetView: View {
    @Bindable var store: NewsStore

    @State private var activeOverlay: ActiveOverlaySheet?
    @State private var compactNavigationPath: [NewsArticle] = []
    @State private var isDraggingSidebar = false
    @State private var dragStartLeadingWidth: CGFloat?
    @State private var didHapticSnap = false

    public init(store: NewsStore) {
        self.store = store
    }

    public var body: some View {
        DuoLayoutReader { metrics in
            let isHalfOpen = metrics.hinge.isHalfOpen

            Group {
                if metrics.isTabletopPosture {
                    tabletopLayout(metrics: metrics)
                } else if metrics.showsTwoPageSpread {
                    twoPageBroadsheetLayout(metrics: metrics)
                } else {
                    singleColumnLayout(metrics: metrics)
                }
            }
            .background(EditorialTheme.paperBackground.ignoresSafeArea())
            // Flat screens use standard modal sheet; Half-Open postures show overlay inside a single pane beside the hinge!
            .sheet(
                item: Binding(
                    get: { isHalfOpen ? nil : activeOverlay },
                    set: { activeOverlay = $0 }
                )
            ) { overlay in
                overlayContent(overlay)
                    .presentationDetents([.large])
            }
            .onChange(of: metrics.showsTwoPageSpread) { oldSpread, newSpread in
                if newSpread && !oldSpread {
                    // Outer Screen -> Unfolded Spread: hand off active article seamlessly to the right page
                    if let active = compactNavigationPath.last {
                        store.openArticle(active, explicit: true)
                    }
                    compactNavigationPath.removeAll()
                } else if !newSpread && oldSpread {
                    // Unfolded Spread -> Folded Outer Screen: keep actively read article open on outer screen!
                    if store.hasExplicitSelection, let reading = store.selectedArticle {
                        compactNavigationPath = [reading]
                    }
                }
            }
        }
        .task {
            await store.bootstrapIfNeeded()
        }
        .background {
            keyboardShortcutBridge
        }
    }

    @ViewBuilder
    private func overlayContent(_ overlay: ActiveOverlaySheet) -> some View {
        switch overlay {
        case .editions:
            EditionPickerSheet(store: store, onClose: { activeOverlay = nil })
        case .settings:
            SettingsAndFeedsView(store: store, onClose: { activeOverlay = nil })
        }
    }

    // MARK: - 1. Unfolded Two-Page Broadsheet (Expanded with Draggable Sidebar & Half-Open Book Mode)

    private func twoPageBroadsheetLayout(metrics: DuoMetrics) -> some View {
        let split = metrics.twoPageSplitWidths(sidebarRatio: store.sidebarWidthRatio)
        let isResizable = !metrics.hinge.isHalfOpen

        return ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                // LEFT PAGE (strictly to the left of any vertical hinge; resizable when flat!)
                ZStack {
                    VStack(spacing: 0) {
                        if store.activeTab == .headlines {
                            HeadlinesFeedView(
                                store: store,
                                metrics: metrics,
                                paneWidth: split.leading,
                                onSelectArticle: { article in
                                    store.openArticle(article, explicit: true)
                                },
                                onOpenEditionPicker: { activeOverlay = .editions },
                                onOpenSettings: { activeOverlay = .settings }
                            )
                        } else {
                            SavedStoriesView(
                                store: store,
                                metrics: metrics,
                                onSelectArticle: { article in
                                    store.openArticle(article, explicit: true)
                                }
                            )
                        }

                        Divider().overlay(EditorialTheme.hairlineRule)
                        compactTabFooter
                    }

                    // Hinge-safe inline overlay when half-open in Book Mode
                    if metrics.hinge.isHalfOpen, let overlay = activeOverlay {
                        overlayContent(overlay)
                            .background(EditorialTheme.paperBackground)
                            .transition(.opacity)
                    }
                }
                .frame(width: split.leading, height: metrics.size.height)
                .clipped()

                // CENTER HINGE GAP / EDITORIAL RULE
                ZStack {
                    EditorialTheme.paperBackground
                    if split.gap <= 2 {
                        Rectangle()
                            .fill(isDraggingSidebar ? EditorialTheme.crimsonAccent : EditorialTheme.hairlineRule)
                            .frame(width: isDraggingSidebar ? 2 : 1)
                    }
                }
                .frame(width: split.gap, height: metrics.size.height)
                .accessibilityHidden(true)

                // RIGHT PAGE: Live Broadsheet Reader (strictly to the right of any vertical hinge!)
                Group {
                    if let selected = store.selectedArticle {
                        ArticleReaderView(
                            store: store,
                            article: selected,
                            isEmbeddedPane: true,
                            isHalfOpenHinge: metrics.hinge.isHalfOpen
                        )
                    } else {
                        ContentUnavailableView(
                            NSLocalizedString("status.select_story_title", comment: ""),
                            systemImage: "book.pages",
                            description: Text(NSLocalizedString("status.select_story_desc", comment: ""))
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(EditorialTheme.paperBackground)
                    }
                }
                .frame(width: split.trailing, height: metrics.size.height)
                .clipped()
            }

            // Tactile Draggable Sidebar Handle (28pt invisible touch strip + subtle centered pill grabber)
            if isResizable {
                sidebarDragHandle(currentLeading: split.leading, totalWidth: metrics.size.width)
                    .offset(x: split.leading - 14)
            }
        }
    }

    private func sidebarDragHandle(currentLeading: CGFloat, totalWidth: CGFloat) -> some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(isDraggingSidebar ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary.opacity(0.45))
                .frame(width: isDraggingSidebar ? 5 : 4, height: isDraggingSidebar ? 48 : 34)
                .shadow(color: .black.opacity(isDraggingSidebar ? 0.18 : 0.06), radius: 2, y: 1)
        }
        .frame(width: 28)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel(NSLocalizedString("action.resize_sidebar", comment: ""))
        .accessibilityIdentifier("sidebarResizeHandle")
        .onTapGesture(count: 2) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                store.sidebarWidthRatio = 0.38
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartLeadingWidth == nil {
                        dragStartLeadingWidth = currentLeading
                        isDraggingSidebar = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    let start = dragStartLeadingWidth ?? currentLeading
                    let proposedWidth = start + value.translation.width
                    let minW = min(260, totalWidth * 0.30)
                    let maxW = max(minW, min(totalWidth - 301, totalWidth * 0.60))
                    let clamped = min(max(proposedWidth, minW), maxW)
                    var newRatio = Double(clamped / max(1, totalWidth))

                    // Gentle magnetic detent at balanced default 38%
                    if abs(newRatio - 0.38) < 0.012 {
                        newRatio = 0.38
                        if !didHapticSnap {
                            didHapticSnap = true
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        }
                    } else {
                        didHapticSnap = false
                    }
                    store.sidebarWidthRatio = newRatio
                }
                .onEnded { _ in
                    dragStartLeadingWidth = nil
                    didHapticSnap = false
                    withAnimation(.easeOut(duration: 0.16)) {
                        isDraggingSidebar = false
                    }
                }
        )
    }

    // MARK: - 2. Half-Open Tabletop Mode (Horizontal Hinge)

    private func tabletopLayout(metrics: DuoMetrics) -> some View {
        let split = metrics.tabletopSplitHeights()

        return VStack(spacing: 0) {
            // UPPER HALF: Distraction-free Broadsheet Reader
            Group {
                if let selected = store.selectedArticle ?? store.currentArticles.first {
                    ArticleReaderView(
                        store: store,
                        article: selected,
                        isEmbeddedPane: true,
                        isHalfOpenHinge: true
                    )
                } else {
                    ContentUnavailableView(
                        NSLocalizedString("status.select_story_title", comment: ""),
                        systemImage: "newspaper"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: metrics.size.width, height: split.top)
            .clipped()

            // HORIZONTAL HINGE CLEARANCE GAP (strictly zero text or buttons!)
            EditorialTheme.paperBackground
                .frame(width: metrics.size.width, height: split.gap)
                .accessibilityHidden(true)

            // LOWER HALF: Compact Headlines & Saved Deck + Hinge-safe overlay
            ZStack {
                VStack(spacing: 0) {
                    if store.activeTab == .headlines {
                        HeadlinesFeedView(
                            store: store,
                            metrics: metrics,
                            isTabletopCompact: true,
                            onSelectArticle: { article in
                                store.openArticle(article, explicit: true)
                            },
                            onOpenEditionPicker: { activeOverlay = .editions },
                            onOpenSettings: { activeOverlay = .settings }
                        )
                    } else {
                        SavedStoriesView(
                            store: store,
                            metrics: metrics,
                            onSelectArticle: { article in
                                store.openArticle(article, explicit: true)
                            }
                        )
                    }
                    Divider().overlay(EditorialTheme.hairlineRule)
                    compactTabFooter
                }

                if let overlay = activeOverlay {
                    overlayContent(overlay)
                        .background(EditorialTheme.paperBackground)
                        .transition(.opacity)
                }
            }
            .frame(width: metrics.size.width, height: split.bottom)
            .clipped()
        }
    }

    // MARK: - 3. Single-Column / Medium 2-Col Magazine (Compact Outer Screen & Inner Portrait)

    private func singleColumnLayout(metrics: DuoMetrics) -> some View {
        NavigationStack(path: $compactNavigationPath) {
            VStack(spacing: 0) {
                Group {
                    if store.activeTab == .headlines {
                        HeadlinesFeedView(
                            store: store,
                            metrics: metrics,
                            onSelectArticle: { article in
                                store.openArticle(article, explicit: true)
                                compactNavigationPath = [article]
                            },
                            onSelectRelated: { article, rel in
                                store.openArticle(article, explicit: true, outletOverride: rel)
                                compactNavigationPath = [article]
                            },
                            onOpenEditionPicker: { activeOverlay = .editions },
                            onOpenSettings: { activeOverlay = .settings }
                        )
                    } else {
                        SavedStoriesView(
                            store: store,
                            metrics: metrics,
                            onSelectArticle: { article in
                                store.openArticle(article, explicit: true)
                                compactNavigationPath = [article]
                            }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().overlay(EditorialTheme.hairlineRule)
                compactTabFooter
            }
            .navigationDestination(for: NewsArticle.self) { article in
                ArticleReaderView(
                    store: store,
                    article: article,
                    isEmbeddedPane: false,
                    isHalfOpenHinge: false,
                    onSelectNextArticle: { next in
                        store.openArticle(next, explicit: true)
                        compactNavigationPath = [next]
                    }
                )
            }
            .onChange(of: store.selectedArticle?.id) { _, _ in
                // Keep NavigationStack destination synced when hardware keyboard (Cmd+Up/Down) switches stories
                if !compactNavigationPath.isEmpty, let active = store.selectedArticle, compactNavigationPath.last?.id != active.id {
                    compactNavigationPath = [active]
                }
            }
            .onChange(of: compactNavigationPath) { oldPath, newPath in
                // If user popped back manually to the headlines list on outer screen, clear explicit flag
                if !oldPath.isEmpty && newPath.isEmpty {
                    store.hasExplicitSelection = false
                }
            }
        }
    }

    // MARK: - Bottom Bar

    private var compactTabFooter: some View {
        HStack(spacing: 0) {
            tabFooterButton(
                tab: .headlines,
                title: NSLocalizedString("tab.headlines", comment: ""),
                icon: "newspaper.fill",
                badgeCount: 0
            )
            tabFooterButton(
                tab: .saved,
                title: NSLocalizedString("tab.saved", comment: ""),
                icon: "bookmark.fill",
                badgeCount: store.savedArticles.count
            )
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(EditorialTheme.paperBackground)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func tabFooterButton(tab: AppTab, title: String, icon: String, badgeCount: Int) -> some View {
        let isActive = store.activeTab == tab
        return Button {
            store.activeTab = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.caption.weight(isActive ? .bold : .medium))
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(EditorialTheme.crimsonAccent.opacity(0.15), in: Capsule())
                        .foregroundStyle(EditorialTheme.crimsonAccent)
                }
            }
            .foregroundStyle(isActive ? EditorialTheme.crimsonAccent : EditorialTheme.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tab_\(tab.rawValue)")
    }

    // MARK: - Hardware Keyboard Shortcuts

    private var keyboardShortcutBridge: some View {
        Group {
            Button("") { store.startGrabAll(forceRefresh: true) }
                .keyboardShortcut("r", modifiers: .command)
            Button("") { store.selectNextStory() }
                .keyboardShortcut(.downArrow, modifiers: .command)
            Button("") { store.selectPreviousStory() }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("") {
                if let selected = store.selectedArticle {
                    store.toggleSave(selected)
                }
            }
            .keyboardShortcut("b", modifiers: .command)
            ForEach(NewsCategory.allCases) { cat in
                Button("") { store.selectCategory(cat) }
                    .keyboardShortcut(KeyEquivalent(cat.shortcutDigit), modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }
}
