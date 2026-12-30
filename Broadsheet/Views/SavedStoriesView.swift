import SwiftUI

/// Saved Stories shelf styled in the exact same NYT Broadsheet editorial system:
/// double-rule masthead, user-selected typeface, sharp 4pt press thumbnails, hairline rules,
/// offline-ready badges, and context menus.
public struct SavedStoriesView: View {
    @Bindable var store: NewsStore
    let metrics: DuoMetrics
    let onSelectArticle: (NewsArticle) -> Void

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .headline) private var rowTitleSize: CGFloat = 18

    public var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(NSLocalizedString("tab.saved", comment: ""))
                    .font(store.readerFontFamily.headlineFont(size: 22))
                    .tracking(-0.3)
                    .foregroundStyle(EditorialTheme.inkPrimary)
                Spacer()
                if !store.savedArticles.isEmpty {
                    Text("\(store.savedArticles.count)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(EditorialTheme.inkSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(EditorialTheme.subtleSurface, in: Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            VStack(spacing: 2) {
                Rectangle()
                    .fill(EditorialTheme.inkPrimary.opacity(0.85))
                    .frame(height: 1.5)
                Rectangle()
                    .fill(EditorialTheme.inkPrimary.opacity(0.32))
                    .frame(height: 0.5)
            }

            if store.savedArticles.isEmpty {
                ContentUnavailableView(
                    NSLocalizedString("status.empty_saved_title", comment: ""),
                    systemImage: "bookmark",
                    description: Text(NSLocalizedString("status.empty_saved_desc", comment: ""))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(store.savedArticles) { article in
                            let isSelected = metrics.showsTwoPageSpread && store.selectedArticle?.id == article.id
                            let hasOffline = store.hasOfflineBody(for: article)

                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    onSelectArticle(article)
                                } label: {
                                    HStack(alignment: .top, spacing: 14) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(article.title)
                                                .font(store.readerFontFamily.headlineFont(size: rowTitleSize))
                                                .lineSpacing(2)
                                                .foregroundStyle(EditorialTheme.inkPrimary)
                                                .multilineTextAlignment(.leading)
                                                .lineLimit(4)
                                                .fixedSize(horizontal: false, vertical: true)

                                            PublisherBadge(
                                                name: article.sourceName,
                                                monogram: article.sourceMonogram,
                                                timestamp: article.relativeTimeString
                                            )
                                        }

                                        Spacer(minLength: 0)

                                        if let imgURL = article.imageURL {
                                            StoryThumbnailView(url: imgURL, sourceName: article.sourceName, cornerRadius: 4)
                                                .frame(width: 78, height: 78)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                HStack(spacing: 8) {
                                    if hasOffline {
                                        Label(NSLocalizedString("reader.offline_ready", comment: ""), systemImage: "checkmark.circle.fill")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(EditorialTheme.inkSecondary)
                                    }

                                    Spacer()

                                    Button {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            store.toggleSave(article)
                                        }
                                    } label: {
                                        Image(systemName: "bookmark.fill")
                                            .font(.subheadline)
                                            .foregroundStyle(EditorialTheme.crimsonAccent)
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(NSLocalizedString("action.saved", comment: ""))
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
                            .overlay(alignment: .bottom) {
                                Divider()
                                    .overlay(EditorialTheme.hairlineRule)
                                    .padding(.horizontal, 16)
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    store.toggleSave(article)
                                } label: {
                                    Label(NSLocalizedString("action.saved", comment: ""), systemImage: "bookmark.slash")
                                }
                                if let url = article.url {
                                    ShareLink(item: url) {
                                        Label(NSLocalizedString("action.share", comment: ""), systemImage: "square.and.arrow.up")
                                    }
                                    Button {
                                        openURL(url)
                                    } label: {
                                        Label(NSLocalizedString("action.open_safari", comment: ""), systemImage: "safari")
                                    }
                                }
                            }
                            .id(article.id)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: metrics.showsTwoPageSpread ? .infinity : 760)
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition(id: $store.savedScrollAnchorID, anchor: .top)
            }
        }
        .background(EditorialTheme.paperBackground)
    }
}
