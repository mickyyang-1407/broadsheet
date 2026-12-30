import SwiftUI
import UIKit
import ImageIO

/// Editorial Broadsheet visual system: warm newsprint paper in Light Mode, deep ink obsidian in Dark Mode,
/// high-contrast serif headlines paired with crisp sans-serif metadata, and cached photography.
public enum EditorialTheme {
    public static let paperBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.063, green: 0.067, blue: 0.078, alpha: 1) // #101114
            : UIColor(red: 0.980, green: 0.976, blue: 0.961, alpha: 1) // #FAF9F5 warm newsprint
    })

    public static let cardSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.110, green: 0.116, blue: 0.133, alpha: 1) // #1C1D22
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1) // #FFFFFF
    })

    public static let subtleSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.153, blue: 0.175, alpha: 1)
            : UIColor(red: 0.945, green: 0.937, blue: 0.918, alpha: 1)
    })

    public static let inkPrimary = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.955, green: 0.950, blue: 0.935, alpha: 1)
            : UIColor(red: 0.082, green: 0.082, blue: 0.078, alpha: 1)
    })

    /// High-contrast inverse text color for labels rendered on top of `inkPrimary` backgrounds.
    public static let inverseInk = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.063, green: 0.067, blue: 0.078, alpha: 1)
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1)
    })

    public static let inkSecondary = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.67, green: 0.68, blue: 0.71, alpha: 1)
            : UIColor(red: 0.36, green: 0.36, blue: 0.34, alpha: 1)
    })

    public static let hairlineRule = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.12)
            : UIColor(red: 0.10, green: 0.09, blue: 0.08, alpha: 0.12)
    })

    public static let crimsonAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.90, green: 0.30, blue: 0.24, alpha: 1)
            : UIColor(red: 0.76, green: 0.15, blue: 0.11, alpha: 1)
    })

    /// Deep high-contrast crimson used during active Grab All progress (always > 6:1 contrast with white text).
    public static let crimsonBusy = Color(red: 0.56, green: 0.11, blue: 0.09)

    /// Deterministic muted editorial tint per news publisher so source badges are instantly scannable.
    public static func publisherColor(for name: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.72, green: 0.16, blue: 0.14), // Crimson
            Color(red: 0.11, green: 0.34, blue: 0.62), // Press Navy
            Color(red: 0.09, green: 0.46, blue: 0.36), // Pine Green
            Color(red: 0.56, green: 0.33, blue: 0.10), // Ochre
            Color(red: 0.38, green: 0.22, blue: 0.56), // Editorial Plum
            Color(red: 0.15, green: 0.42, blue: 0.52), // Slate Teal
            Color(red: 0.62, green: 0.20, blue: 0.35), // Burgundy
            Color(red: 0.26, green: 0.31, blue: 0.38)  // Graphite
        ]
        var hash: UInt64 = 5381
        for byte in name.lowercased().utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

/// Shared memory + disk image cache preventing thumbnail flicker during scrolling and fold/unfold transitions.
public final class EditorialImageCache: @unchecked Sendable {
    public static let shared = EditorialImageCache()

    private let memoryCache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 120 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 8
        return URLSession(configuration: config)
    }()

    public func cachedImage(for url: URL) -> UIImage? {
        memoryCache.object(forKey: url as NSURL)
    }

    public func loadImage(from url: URL) async -> UIImage? {
        if let existing = memoryCache.object(forKey: url as NSURL) {
            return existing
        }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let img = Self.downsampledImage(from: data, maxPixelDimension: 1200) else {
            return nil
        }
        let decodedCost = img.cgImage.map { $0.bytesPerRow * $0.height } ?? data.count
        memoryCache.setObject(img, forKey: url as NSURL, cost: decodedCost)
        return img
    }

    private static func downsampledImage(from data: Data, maxPixelDimension: Int) -> UIImage? {
        let cfData = data as CFData
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(cfData, sourceOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }

    public func clear() {
        memoryCache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }
}

/// Crisp publisher badge combining a colored monogram square, publication name, and non-truncating timestamp.
public struct PublisherBadge: View {
    public let name: String
    public let monogram: String
    public let timestamp: String?
    public let primaryColor: Color
    public let secondaryColor: Color

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        name: String,
        monogram: String,
        timestamp: String? = nil,
        primaryColor: Color = EditorialTheme.inkPrimary,
        secondaryColor: Color = EditorialTheme.inkSecondary
    ) {
        self.name = name
        self.monogram = monogram
        self.timestamp = timestamp
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
    }

    public var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    monogramBox
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(primaryColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let timestamp, !timestamp.isEmpty {
                    Text(timestamp)
                        .font(.caption2)
                        .foregroundStyle(secondaryColor)
                }
            }
        } else {
            HStack(spacing: 6) {
                monogramBox

                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(primaryColor)
                    .lineLimit(1)
                    .layoutPriority(1)

                if let timestamp, !timestamp.isEmpty {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(secondaryColor)
                    Text(timestamp)
                        .font(.caption)
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private var monogramBox: some View {
        Text(monogram)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(EditorialTheme.publisherColor(for: name), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Smooth NSCache + URLCache remote image for story thumbnails and lead photography.
public struct StoryThumbnailView: View {
    public let url: URL?
    public let sourceName: String
    public let cornerRadius: CGFloat

    @State private var loadedImage: UIImage?

    public init(url: URL?, sourceName: String, cornerRadius: CGFloat = 10) {
        self.url = url
        self.sourceName = sourceName
        self.cornerRadius = cornerRadius
        if let url, let cached = EditorialImageCache.shared.cachedImage(for: url) {
            _loadedImage = State(initialValue: cached)
        }
    }

    public var body: some View {
        Color.clear
            .overlay {
                if let image = loadedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    EditorialTheme.subtleSurface
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: url) {
                guard let url else {
                    loadedImage = nil
                    return
                }
                if let cached = EditorialImageCache.shared.cachedImage(for: url) {
                    loadedImage = cached
                    return
                }
                loadedImage = nil
                let fetched = await EditorialImageCache.shared.loadImage(from: url)
                guard !Task.isCancelled else { return }
                loadedImage = fetched
            }
    }
}
