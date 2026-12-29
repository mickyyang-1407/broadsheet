import SwiftUI

/// One-Tap Worldwide Country & Language Picker covering 56+ curated editions and all 195+ ISO countries.
public struct EditionPickerSheet: View {
    @Bindable var store: NewsStore
    let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    public init(store: NewsStore, onClose: (() -> Void)? = nil) {
        self.store = store
        self.onClose = onClose
    }

    private func closePicker() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var detectedEdition: NewsEdition {
        NewsEdition.autoDetected()
    }

    private var filteredEditions: [NewsEdition] {
        NewsEdition.searchAllWorldEditions(matching: searchText)
    }

    public var body: some View {
        NavigationStack {
            List {
                // Zero-Config Auto-Detected Edition Card
                Section {
                    Button {
                        store.switchEdition(detectedEdition)
                        closePicker()
                    } label: {
                        HStack(spacing: 12) {
                            Text(detectedEdition.flagEmoji)
                                .font(.title)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(NSLocalizedString("action.detect_my_country", comment: ""))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EditorialTheme.crimsonAccent)
                                Text("\(detectedEdition.displayName) · \(detectedEdition.languageLabel)")
                                    .font(.caption)
                                    .foregroundStyle(EditorialTheme.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: "location.fill")
                                .foregroundStyle(EditorialTheme.crimsonAccent)
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("autoDetectCountryRow")
                } header: {
                    Text(NSLocalizedString("editions.detected", comment: ""))
                } footer: {
                    Text(NSLocalizedString("editions.custom_country_hint", comment: ""))
                }

                // Recent Switches
                if searchText.isEmpty && store.recentEditions.count > 1 {
                    Section(NSLocalizedString("editions.recent", comment: "")) {
                        ForEach(store.recentEditions) { edition in
                            editionRow(edition)
                        }
                    }
                }

                // Search results OR Grouped World Regions
                if !searchText.isEmpty {
                    Section(NSLocalizedString("editions.all_regions", comment: "")) {
                        ForEach(filteredEditions) { edition in
                            editionRow(edition)
                        }
                    }
                } else {
                    ForEach(WorldRegion.allCases) { region in
                        let items = NewsEdition.curatedEditions.filter { $0.region == region }
                        if !items.isEmpty {
                            Section(region.localizedTitle) {
                                ForEach(items) { edition in
                                    editionRow(edition)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("editions.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: NSLocalizedString("action.search_editions", comment: ""))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("action.done", comment: "")) {
                        closePicker()
                    }
                }
            }
        }
    }

    private func editionRow(_ edition: NewsEdition) -> some View {
        let isCurrent = edition.id == store.currentEdition.id
        return Button {
            store.switchEdition(edition)
            closePicker()
        } label: {
            HStack(spacing: 12) {
                Text(edition.flagEmoji)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(edition.displayName)
                        .font(.body.weight(isCurrent ? .bold : .regular))
                        .foregroundStyle(EditorialTheme.inkPrimary)
                    Text("\(edition.languageLabel) · \(edition.countryCode)")
                        .font(.caption)
                        .foregroundStyle(EditorialTheme.inkSecondary)
                }
                Spacer()
                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(EditorialTheme.crimsonAccent)
                }
            }
        }
        .accessibilityIdentifier("editionRow_\(edition.id)")
    }
}
