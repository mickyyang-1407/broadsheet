import SwiftUI

public struct SettingsAndFeedsView: View {
    @Bindable var store: NewsStore
    let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    @State private var newFeedURL = ""
    @State private var newFeedName = ""
    @State private var newFeedCategory: NewsCategory = .top
    @State private var showInvalidURLError = false
    @State private var didClearCache = false

    public init(store: NewsStore, onClose: (() -> Void)? = nil) {
        self.store = store
        self.onClose = onClose
    }

    private var appVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func closeSettings() {
        if let onClose { onClose() } else { dismiss() }
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section(NSLocalizedString("settings.edition_section", comment: "")) {
                    HStack {
                        Text(NSLocalizedString("action.edition", comment: ""))
                        Spacer()
                        Text(store.currentEdition.shortDisplayName)
                            .foregroundStyle(.secondary)
                    }

                    Toggle(NSLocalizedString("settings.auto_grab_launch", comment: ""), isOn: $store.autoGrabAllOnLaunch)
                    Toggle(NSLocalizedString("settings.include_direct_rss", comment: ""), isOn: $store.includeDirectRSS)
                }

                Section(NSLocalizedString("settings.reading_section", comment: "")) {
                    Toggle(NSLocalizedString("settings.default_reader_mode", comment: ""), isOn: $store.defaultReaderMode)
                    Toggle(NSLocalizedString("appearance.ad_blocker", comment: ""), isOn: $store.adBlockerEnabled)

                    Picker(NSLocalizedString("appearance.font_family", comment: ""), selection: $store.readerFontFamily) {
                        ForEach(ReaderFontFamily.allCases) { family in
                            Text(family.localizedName).tag(family)
                        }
                    }

                    Picker(NSLocalizedString("appearance.paper_theme", comment: ""), selection: $store.readerPaperTheme) {
                        ForEach(ReaderPaperTheme.allCases) { theme in
                            Text(theme.localizedName).tag(theme)
                        }
                    }

                    Picker(NSLocalizedString("appearance.line_spacing", comment: ""), selection: $store.readerLineSpacing) {
                        ForEach(ReaderLineSpacing.allCases) { spacing in
                            Text(spacing.localizedName).tag(spacing)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(NSLocalizedString("settings.reader_font_size", comment: ""))
                            Spacer()
                            Text("\(Int((store.readerFontScale * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $store.readerFontScale, in: 0.85...1.5, step: 0.05)
                            .tint(EditorialTheme.crimsonAccent)
                    }

                    if abs(store.sidebarWidthRatio - 0.38) > 0.01 {
                        Button {
                            store.resetSidebarWidth()
                        } label: {
                            Label(NSLocalizedString("settings.reset_sidebar", comment: ""), systemImage: "sidebar.left")
                        }
                    }
                }

                // Optional Power-User Custom RSS/Atom Feeds
                Section {
                    TextField(NSLocalizedString("feeds.url_placeholder", comment: ""), text: $newFeedURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(NSLocalizedString("feeds.name_placeholder", comment: ""), text: $newFeedName)

                    Picker(NSLocalizedString("feeds.section_picker", comment: ""), selection: $newFeedCategory) {
                        ForEach(NewsCategory.allCases) { cat in
                            Text(cat.localizedTitle).tag(cat)
                        }
                    }

                    Button {
                        if store.addCustomFeed(name: newFeedName, urlString: newFeedURL, category: newFeedCategory) {
                            newFeedURL = ""
                            newFeedName = ""
                            showInvalidURLError = false
                        } else {
                            showInvalidURLError = true
                        }
                    } label: {
                        Label(NSLocalizedString("action.add_feed", comment: ""), systemImage: "plus.circle.fill")
                    }
                    .disabled(newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if showInvalidURLError {
                        Text(NSLocalizedString("feeds.invalid_url", comment: ""))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if !store.customFeeds.isEmpty {
                        ForEach(store.customFeeds) { feed in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feed.name).font(.subheadline.weight(.medium))
                                    Text(feed.urlString)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(feed.category.localizedTitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { indices in
                            let idsToRemove = indices.compactMap { idx in
                                idx < store.customFeeds.count ? store.customFeeds[idx].id : nil
                            }
                            for id in idsToRemove {
                                store.removeCustomFeed(id: id)
                            }
                        }
                    }
                } header: {
                    Text(NSLocalizedString("feeds.title", comment: ""))
                } footer: {
                    Text(NSLocalizedString("feeds.subtitle", comment: ""))
                }

                Section(NSLocalizedString("settings.storage_section", comment: "")) {
                    ShareLink(
                        item: store.exportOPMLString(),
                        subject: Text("Broadsheet OPML")
                    ) {
                        Label(NSLocalizedString("action.export_opml", comment: ""), systemImage: "square.and.arrow.up")
                    }

                    Button(role: .destructive) {
                        Task {
                            await store.clearAllCaches()
                            didClearCache = true
                        }
                    } label: {
                        Label(
                            didClearCache ? "✓ \(NSLocalizedString("action.clear_cache", comment: ""))" : NSLocalizedString("action.clear_cache", comment: ""),
                            systemImage: "trash"
                        )
                    }
                }

                Section(NSLocalizedString("settings.privacy_section", comment: "")) {
                    NavigationLink {
                        ScrollView {
                            Text(NSLocalizedString("privacy.body", comment: ""))
                                .font(.body)
                                .lineSpacing(5)
                                .padding(20)
                                .frame(maxWidth: 640, alignment: .leading)
                        }
                        .navigationTitle(NSLocalizedString("settings.privacy_policy", comment: ""))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label(NSLocalizedString("settings.privacy_policy", comment: ""), systemImage: "hand.raised.fill")
                    }

                    HStack {
                        Text(NSLocalizedString("settings.open_source_license", comment: ""))
                        Spacer()
                        Text("MIT")
                            .foregroundStyle(.secondary)
                    }

                    if let repoURL = URL(string: "https://github.com/mickyyang-1407/broadsheet") {
                        Link(destination: repoURL) {
                            HStack {
                                Label(NSLocalizedString("settings.source_code", comment: ""), systemImage: "chevron.left.forwardslash.chevron.right")
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    HStack {
                        Text(NSLocalizedString("settings.version", comment: ""))
                        Spacer()
                        Text(appVersionLabel)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(NSLocalizedString("settings.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("action.done", comment: "")) {
                        closeSettings()
                    }
                }
            }
        }
    }
}
