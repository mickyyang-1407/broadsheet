import SwiftUI
import UIKit

/// Window-size layout tier derived purely from live window dimensions (never device-model checks).
public enum DuoLayoutTier: Equatable, Sendable {
    /// Folded outer screen, standard iPhone, or narrow split view (< 600pt)
    case compact
    /// Inner screen portrait or compact tablet (600..<840pt, or wide but short < 480pt)
    case medium
    /// Unfolded inner screen landscape or iPad (>= 840pt and height >= 480pt)
    case expanded
}

/// Active fold/hinge division reported by iOS 27.1+ `reservedRegions(kind: .division)`.
public enum DuoHingeGeometry: Equatable, Sendable {
    case none
    /// Book mode: vertical fold separating left and right pages.
    case vertical(CGRect)
    /// Tabletop mode: horizontal fold separating upper and lower halves.
    case horizontal(CGRect)

    public var rect: CGRect? {
        switch self {
        case .none: return nil
        case .vertical(let r), .horizontal(let r): return r
        }
    }

    public var isHalfOpen: Bool {
        if case .none = self { return false }
        return true
    }
}

/// Complete live metrics for foldable & multi-window adaptive layouts.
public struct DuoMetrics: Equatable, Sendable {
    public let size: CGSize
    public let hinge: DuoHingeGeometry

    public var tier: DuoLayoutTier {
        if size.width >= 840 && size.height >= 480 {
            return .expanded
        } else if size.width >= 600 && size.height >= 480 {
            return .medium
        } else {
            return .compact
        }
    }

    /// True when the screen should display side-by-side Feed + Reader panes.
    public var showsTwoPageSpread: Bool {
        switch hinge {
        case .vertical:
            return size.width >= 580 && size.height >= 420
        case .horizontal:
            return false
        case .none:
            return tier == .expanded
        }
    }

    /// True when the device is half-open in tabletop posture (horizontal hinge across the middle).
    public var isTabletopPosture: Bool {
        if case .horizontal = hinge { return true }
        return false
    }

    /// Computes exact integer-point left & right pane widths strictly satisfying:
    /// `leading + gap + trailing == size.width.rounded()` with ZERO overlap into any vertical hinge division.
    /// When flat, honors the user's dragged `sidebarRatio` clamped cleanly to keep both panes comfortable.
    public func twoPageSplitWidths(sidebarRatio: Double = 0.38) -> (leading: CGFloat, gap: CGFloat, trailing: CGFloat) {
        let total = max(1, size.width.rounded())
        if case .vertical(let rect) = hinge, rect.width > 0 {
            let clampedStart = min(max(0, rect.minX.rounded(.down)), total)
            let clampedEnd = min(max(clampedStart, rect.maxX.rounded(.up)), total)
            let leading = clampedStart
            let gap = clampedEnd - clampedStart
            let trailing = max(0, total - clampedEnd)
            return (leading, gap, trailing)
        }
        // Standard unfolded landscape / iPad: resizable sidebar with comfortable min/max guardrails
        let gap: CGFloat = 1
        let minLeading: CGFloat = min(260, (total * 0.30).rounded())
        let maxLeading: CGFloat = max(minLeading, min(total - 300 - gap, (total * 0.60).rounded()))
        let desired = (total * CGFloat(sidebarRatio)).rounded()
        let leading = min(max(desired, minLeading), maxLeading)
        let trailing = max(0, total - leading - gap)
        return (leading, gap, trailing)
    }

    /// Computes exact integer-point upper & lower heights strictly satisfying:
    /// `top + gap + bottom == size.height.rounded()` with ZERO overlap into any horizontal hinge division.
    public func tabletopSplitHeights() -> (top: CGFloat, gap: CGFloat, bottom: CGFloat) {
        let total = max(1, size.height.rounded())
        if case .horizontal(let rect) = hinge, rect.height > 0 {
            let clampedTop = min(max(0, rect.minY.rounded(.down)), total)
            let clampedBottom = min(max(clampedTop, rect.maxY.rounded(.up)), total)
            let top = clampedTop
            let gap = clampedBottom - clampedTop
            let bottom = max(0, total - clampedBottom)
            return (top, gap, bottom)
        }
        let half = (total * 0.5).rounded()
        return (half, 0, total - half)
    }

    public static func classifyHinge(_ rect: CGRect, in container: CGSize) -> DuoHingeGeometry {
        guard rect.width > 0 && rect.height > 0 && container.width > 0 && container.height > 0 else {
            return .none
        }
        // Vertical hinge runs mostly top-to-bottom across the middle
        if rect.height > rect.width && rect.minX > 40 && rect.maxX < container.width - 40 {
            return .vertical(rect)
        }
        // Horizontal hinge runs mostly left-to-right across the middle
        if rect.width > rect.height && rect.minY > 40 && rect.maxY < container.height - 40 {
            return .horizontal(rect)
        }
        return .none
    }
}

#if DEBUG
/// Allows automated unit and UI tests to simulate iPhone Duo half-open vertical/horizontal hinges.
public enum DuoHingeSimulator {
    @MainActor public static var simulatedHingeRect: CGRect? = nil
}
#endif

// MARK: - Live iOS 27.1+ Hinge Division & Posture Probe

private final class HingeObserverUIView: UIView {
    var onHingeChange: ((CGRect) -> Void)?
    private var lastReported: CGRect = .zero
    private var didAttachHingeInteraction = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachHingeInteractionIfAvailable()
        reportHinge()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reportHinge()
    }

    private func attachHingeInteractionIfAvailable() {
        guard !didAttachHingeInteraction else { return }
        didAttachHingeInteraction = true
        if #available(iOS 27.1, *) {
            // Re-query reservedRegions whenever hinge posture transitions even if outer bounds did not resize
            let interaction = UIHingeInteraction { [weak self] _, _ in
                self?.reportHinge()
            }
            addInteraction(interaction)
        }
    }

    func reportHinge() {
        var divisionRect: CGRect = .zero

        #if DEBUG
        if let simulated = DuoHingeSimulator.simulatedHingeRect {
            divisionRect = simulated
        }
        #endif

        if divisionRect == .zero {
            if #available(iOS 27.1, *) {
                let regions = reservedRegions(kind: .division)
                if let first = regions.first {
                    divisionRect = first.frame
                }
            }
        }

        let rounded = CGRect(
            x: divisionRect.origin.x.rounded(),
            y: divisionRect.origin.y.rounded(),
            width: divisionRect.size.width.rounded(),
            height: divisionRect.size.height.rounded()
        )
        if rounded != lastReported {
            lastReported = rounded
            DispatchQueue.main.async { [weak self] in
                self?.onHingeChange?(rounded)
            }
        }
    }
}

private struct HingeProbeRepresentable: UIViewRepresentable {
    let onHingeChange: (CGRect) -> Void

    func makeUIView(context: Context) -> HingeObserverUIView {
        let view = HingeObserverUIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.onHingeChange = onHingeChange
        return view
    }

    func updateUIView(_ uiView: HingeObserverUIView, context: Context) {
        uiView.onHingeChange = onHingeChange
        uiView.reportHinge()
    }
}

/// Root container that measures live window bounds and iOS 27.1+ hinge divisions without locking device models.
public struct DuoLayoutReader<Content: View>: View {
    @State private var rawHingeRect: CGRect = .zero
    private let content: (DuoMetrics) -> Content

    public init(@ViewBuilder content: @escaping (DuoMetrics) -> Content) {
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = CGSize(
                width: proxy.size.width.rounded(),
                height: proxy.size.height.rounded()
            )
            let hinge = DuoMetrics.classifyHinge(rawHingeRect, in: size)
            let metrics = DuoMetrics(size: size, hinge: hinge)

            content(metrics)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(
                    HingeProbeRepresentable { rect in
                        if rect != rawHingeRect {
                            rawHingeRect = rect
                        }
                    }
                    .allowsHitTesting(false)
                )
        }
    }
}
