import SwiftUI

public struct SavedStoriesView: View {
    @Bindable var store: NewsStore
    let metrics: DuoMetrics
    let onSelectArticle: (NewsArticle) -> Void

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(NSLocalizedString("tab.saved", comment: ""))
                    .font(.system(.title2, design: .serif).weight(.bold))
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

            Divider().overlay(EditorialTheme.hairlineRule)

            if store.savedArticles.isEmpty {
                ContentUnavailableView(
                    NSLocalizedString("status.empty_saved_title", comment: ""),
                    systemImage: "bookmark",
                    description: Text(NSLocalizedString("status.empty_saved_desc", comment: ""))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.savedArticles) { article in
                            let isSelected = metrics.showsTwoPageSpread && store.selectedArticle?.id == article.id
                            HStack(alignment: .top, spacing: 12) {
                                Button {
                                    onSelectArticle(article)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        PublisherBadge(
                                            name: article.sourceName,
                                            monogram: article.sourceMonogram,
                                            timestamp: article.relativeTimeString
                                        )
                                        Text(article.title)
                                            .font(.system(.headline, design: .serif).weight(.semibold))
                                            .foregroundStyle(EditorialTheme.inkPrimary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.toggleSave(article)
                                } label: {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundStyle(EditorialTheme.crimsonAccent)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(14)
                            .background(EditorialTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isSelected ? EditorialTheme.crimsonAccent : EditorialTheme.hairlineRule, lineWidth: isSelected ? 2 : 0.75)
                            )
                            .id(article.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(14)
                    .frame(maxWidth: metrics.showsTwoPageSpread ? .infinity : 720)
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition(id: $store.savedScrollAnchorID, anchor: .top)
            }
        }
        .background(EditorialTheme.paperBackground)
    }
}
