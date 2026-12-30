import SwiftUI

/// Sleek Apple Books–grade "Aa" typography, paper theme, line spacing, and ad-blocker control panel.
public struct ReadingAppearanceSheet: View {
    @Bindable var store: NewsStore
    let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    public init(store: NewsStore, onClose: (() -> Void)? = nil) {
        self.store = store
        self.onClose = onClose
    }

    private func closePanel() {
        if let onClose { onClose() } else { dismiss() }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 1. Font Family 2x2 Visual Picker
                    VStack(alignment: .leading, spacing: 10) {
                        Text(NSLocalizedString("appearance.font_family", comment: ""))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EditorialTheme.inkSecondary)
                            .textCase(.uppercase)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 10),
                                GridItem(.flexible(), spacing: 10)
                            ],
                            spacing: 10
                        ) {
                            ForEach(ReaderFontFamily.allCases) { family in
                                let selected = store.readerFontFamily == family
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        store.readerFontFamily = family
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Text(family.previewGlyph)
                                            .font(family.headlineFont(size: 22))
                                            .foregroundStyle(selected ? EditorialTheme.inverseInk : EditorialTheme.inkPrimary)
                                        Text(family.localizedName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(selected ? EditorialTheme.inverseInk.opacity(0.92) : EditorialTheme.inkSecondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 68)
                                    .background(
                                        selected ? EditorialTheme.inkPrimary : EditorialTheme.subtleSurface,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(selected ? EditorialTheme.crimsonAccent : EditorialTheme.hairlineRule, lineWidth: selected ? 1.5 : 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("fontOption_\(family.rawValue)")
                            }
                        }
                    }

                    // 2. Text Size Control
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(NSLocalizedString("settings.reader_font_size", comment: ""))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EditorialTheme.inkSecondary)
                                .textCase(.uppercase)
                            Spacer()
                            Text("\(Int((store.readerFontScale * 100).rounded()))%")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(EditorialTheme.inkPrimary)
                        }

                        HStack(spacing: 12) {
                            Button {
                                store.readerFontScale = max(0.85, (store.readerFontScale - 0.10).rounded(toPlaces: 2))
                            } label: {
                                Text("A-")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EditorialTheme.inkPrimary)
                                    .frame(width: 52, height: 44)
                                    .background(EditorialTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Slider(value: $store.readerFontScale, in: 0.85...1.50, step: 0.05)
                                .tint(EditorialTheme.crimsonAccent)

                            Button {
                                store.readerFontScale = min(1.50, (store.readerFontScale + 0.10).rounded(toPlaces: 2))
                            } label: {
                                Text("A+")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(EditorialTheme.inkPrimary)
                                    .frame(width: 52, height: 44)
                                    .background(EditorialTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 3. Line Spacing Comfort
                    VStack(alignment: .leading, spacing: 10) {
                        Text(NSLocalizedString("appearance.line_spacing", comment: ""))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EditorialTheme.inkSecondary)
                            .textCase(.uppercase)

                        HStack(spacing: 8) {
                            ForEach(ReaderLineSpacing.allCases) { spacing in
                                let selected = store.readerLineSpacing == spacing
                                Button {
                                    store.readerLineSpacing = spacing
                                } label: {
                                    Text(spacing.localizedName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? EditorialTheme.inverseInk : EditorialTheme.inkPrimary)
                                        .frame(maxWidth: .infinity, minHeight: 42)
                                        .background(
                                            selected ? EditorialTheme.inkPrimary : EditorialTheme.subtleSurface,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 4. Eye-Care Paper Swatches
                    VStack(alignment: .leading, spacing: 10) {
                        Text(NSLocalizedString("appearance.paper_theme", comment: ""))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EditorialTheme.inkSecondary)
                            .textCase(.uppercase)

                        HStack(spacing: 10) {
                            ForEach(ReaderPaperTheme.allCases) { theme in
                                let selected = store.readerPaperTheme == theme
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        store.readerPaperTheme = theme
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(theme.swatchPreviewColor)
                                            .frame(width: 38, height: 38)
                                            .overlay(
                                                Circle().strokeBorder(
                                                    selected ? EditorialTheme.crimsonAccent : EditorialTheme.hairlineRule,
                                                    lineWidth: selected ? 2.5 : 1
                                                )
                                            )
                                            .overlay {
                                                if selected {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(theme == .inkDark ? .white : EditorialTheme.crimsonAccent)
                                                }
                                            }
                                        Text(theme.localizedName)
                                            .font(.caption2.weight(selected ? .bold : .medium))
                                            .foregroundStyle(EditorialTheme.inkPrimary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 60)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("paperTheme_\(theme.rawValue)")
                            }
                        }
                    }

                    Divider().overlay(EditorialTheme.hairlineRule)

                    // 5. Ad Blocker & Clean Photos Toggle
                    Toggle(isOn: $store.adBlockerEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(NSLocalizedString("appearance.ad_blocker", comment: ""), systemImage: "shield.checkered")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EditorialTheme.inkPrimary)
                            Text(NSLocalizedString("appearance.ad_blocker_desc", comment: ""))
                                .font(.caption)
                                .foregroundStyle(EditorialTheme.inkSecondary)
                        }
                    }
                    .tint(EditorialTheme.crimsonAccent)
                }
                .padding(18)
            }
            .background(EditorialTheme.paperBackground)
            .navigationTitle(NSLocalizedString("appearance.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("action.done", comment: "")) {
                        closePanel()
                    }
                }
            }
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
