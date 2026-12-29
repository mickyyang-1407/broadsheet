import XCTest
import SwiftUI
import UIKit
@testable import Broadsheet

@MainActor
final class DuoPostureTests: XCTestCase {

    override func tearDown() {
        DuoHingeSimulator.simulatedHingeRect = nil
        super.tearDown()
    }

    private func makeFixtureStore() -> NewsStore {
        let suite = UserDefaults(suiteName: "org.broadsheetnews.posture.\(UUID().uuidString)")!
        let store = NewsStore(defaults: suite)
        store.autoGrabAllOnLaunch = false

        let lead = NewsArticle(
            id: "story-lead",
            title: "全球半導體供應鏈重組 台灣關鍵製程需求再創新高",
            summary: "多家研究機構指出，高階 AI 伺服器與行動裝置晶片需求推升先進製程產能利用率，帶動上下游供應商同步擴產。",
            urlString: "https://example.org/news/lead",
            sourceName: "公視新聞網",
            sourceDomain: "pts.org.tw",
            publishedAt: Date().addingTimeInterval(-1800),
            imageURLString: nil,
            category: .top,
            editionID: "TW-zh-Hant",
            relatedCoverage: [
                RelatedCoverage(title: "AI 伺服器出貨強勁 先進封裝產能滿載", sourceName: "聯合新聞網 UDN", urlString: "https://example.org/news/rel1"),
                RelatedCoverage(title: "台廠受惠次世代晶片訂單 明年營收看增", sourceName: "經濟日報", urlString: "https://example.org/news/rel2"),
                RelatedCoverage(title: "科技巨頭擴大客製化晶片布局", sourceName: "科技新報", urlString: "https://example.org/news/rel3")
            ],
            isDirectRSS: true
        )

        var stories: [NewsArticle] = [lead]
        for idx in 1...12 {
            stories.append(
                NewsArticle(
                    id: "story-\(idx)",
                    title: "焦點新聞第 \(idx) 則：跨國政策與產業動態深度追蹤報導",
                    summary: "這是一則用於測試折疊機多欄排版、捲動位置保持與半開轉軸避讓的固定測試報導內容。",
                    urlString: "https://example.org/news/\(idx)",
                    sourceName: idx % 2 == 0 ? "BBC 中文" : "自由時報",
                    sourceDomain: "example.org",
                    publishedAt: Date().addingTimeInterval(Double(-idx * 1200)),
                    category: .top,
                    editionID: "TW-zh-Hant",
                    relatedCoverage: idx % 3 == 0 ? [
                        RelatedCoverage(title: "相關追蹤報導 \(idx)", sourceName: "中央社", urlString: "https://example.org/rel/\(idx)")
                    ] : [],
                    isDirectRSS: true
                )
            )
        }

        store.articlesByCategory[.top] = stories
        store.openArticle(lead, explicit: true)
        store.storeExtractedArticle(
            ExtractedArticle(
                resolvedURLString: lead.urlString,
                title: lead.title,
                byline: "記者 林明軒",
                leadImageURLString: nil,
                paragraphs: [
                    "全球半導體供應鏈在 2026 年底迎來新一波結構轉型，AI 運算晶片與摺疊行動裝置需求同步升溫，使先進製程與先進封裝成為各國科技政策焦點。",
                    "根據多家產業分析機構彙整的最新數據，台灣晶圓代工與封測生態系在高階製程良率上維持領先，帶動周邊材料與設備廠訂單能見度延伸至明年下半年。",
                    "專家也提醒，隨著地緣經濟變化與能源轉型壓力增加，企業必須同步強化全球多點布局與綠電供應韌性，才能在下一波景氣循環中保持優勢。"
                ]
            ),
            for: lead.urlString,
            persistIfSaved: false
        )
        return store
    }

    private func pumpRunLoop(_ seconds: TimeInterval = 0.25) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func renderPosture(
        store: NewsStore,
        size: CGSize,
        hingeRect: CGRect?,
        snapshotName: String? = nil
    ) -> (window: UIWindow, host: UIHostingController<RootBroadsheetView>) {
        DuoHingeSimulator.simulatedHingeRect = hingeRect
        let host = UIHostingController(rootView: RootBroadsheetView(store: store))
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        pumpRunLoop(0.35)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        pumpRunLoop(0.20)

        if let snapshotName,
           let outDir = ProcessInfo.processInfo.environment["BROADSHEET_SNAPSHOT_DIR"] {
            let dirURL = URL(fileURLWithPath: outDir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let renderer = UIGraphicsImageRenderer(size: size)
            let img = renderer.image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            if let data = img.pngData() {
                try? data.write(to: dirURL.appendingPathComponent("\(snapshotName).png"))
            }
        }
        return (window, host)
    }

    /// Recursively collects frames (in window coordinates) of interactive / readable accessibility elements,
    /// skipping full-screen containers and toolbar wrappers.
    private func collectInteractiveLeafFrames(in root: UIView, window: UIWindow) -> [(label: String, frame: CGRect)] {
        var found: [(String, CGRect)] = []
        func walk(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0.05 else { return }
            let frameInWindow = view.convert(view.bounds, to: window)
            let className = NSStringFromClass(type(of: view))
            let isBarWrapper = className.contains("Bar") || className.contains("Navigation")
            let coversMostOfWindow = frameInWindow.width > window.bounds.width * 0.85 && frameInWindow.height > window.bounds.height * 0.85

            if view.isAccessibilityElement && !isBarWrapper && !coversMostOfWindow && frameInWindow.width > 1 && frameInWindow.height > 1 {
                // Only check elements visibly within window bounds
                let clipped = frameInWindow.intersection(window.bounds)
                if !clipped.isEmpty {
                    found.append((view.accessibilityLabel ?? className, clipped))
                }
            }
            if let elements = view.accessibilityElements {
                for raw in elements {
                    if let el = raw as? UIAccessibilityElement {
                        let f = el.accessibilityFrameInContainerSpace
                        let converted = view.convert(f, to: window)
                        let clipped = converted.intersection(window.bounds)
                        if !clipped.isEmpty && !(clipped.width > window.bounds.width * 0.85 && clipped.height > window.bounds.height * 0.85) {
                            found.append((el.accessibilityLabel ?? "AXElement", clipped))
                        }
                    }
                }
            }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(root)
        return found
    }

    // MARK: - 1. Half-Open Vertical Book Mode: Zero Text/Buttons on 40pt Hinge

    func testNothingLiesOnVerticalHingeInBookMode() {
        let store = makeFixtureStore()
        let size = CGSize(width: 951, height: 669)
        let hinge = CGRect(x: 455, y: 0, width: 40, height: 669)
        let (window, host) = renderPosture(store: store, size: size, hingeRect: hinge, snapshotName: "posture_book_halfopen")

        let leaves = collectInteractiveLeafFrames(in: host.view, window: window)
        // Inset hinge slightly by 1pt for rounding tolerance
        let strictHinge = hinge.insetBy(dx: 1, dy: 0)
        for item in leaves {
            let overlap = item.frame.intersection(strictHinge)
            XCTAssertTrue(
                overlap.isNull || overlap.width < 1,
                "Element '\(item.label)' (\(item.frame)) overlaps vertical Book hinge (\(strictHinge))"
            )
        }
    }

    // MARK: - 2. Half-Open Horizontal Tabletop Mode: Zero Text/Buttons on 40pt Hinge

    func testNothingLiesOnHorizontalHingeInTabletopMode() {
        let store = makeFixtureStore()
        let size = CGSize(width: 669, height: 951)
        let hinge = CGRect(x: 0, y: 455, width: 669, height: 40)
        let (window, host) = renderPosture(store: store, size: size, hingeRect: hinge, snapshotName: "posture_tabletop_halfopen")

        let leaves = collectInteractiveLeafFrames(in: host.view, window: window)
        let strictHinge = hinge.insetBy(dx: 0, dy: 1)
        for item in leaves {
            let overlap = item.frame.intersection(strictHinge)
            XCTAssertTrue(
                overlap.isNull || overlap.height < 1,
                "Element '\(item.label)' (\(item.frame)) overlaps horizontal Tabletop hinge (\(strictHinge))"
            )
        }
    }

    // MARK: - 3. Render All Standard Duo Postures (Outer, Inner Portrait, Inner Landscape, Split Narrow)

    func testRenderAllDuoFormFactors() {
        let store = makeFixtureStore()
        _ = renderPosture(store: store, size: CGSize(width: 466, height: 678), hingeRect: nil, snapshotName: "posture_outer_466x678")
        _ = renderPosture(store: store, size: CGSize(width: 669, height: 951), hingeRect: nil, snapshotName: "posture_inner_portrait_669x951")
        _ = renderPosture(store: store, size: CGSize(width: 951, height: 669), hingeRect: nil, snapshotName: "posture_inner_landscape_951x669")
        _ = renderPosture(store: store, size: CGSize(width: 475, height: 669), hingeRect: nil, snapshotName: "posture_split_narrow_475x669")
    }

    // MARK: - 4. 10x Fold / Unfold / Split-Window State Continuity

    func testTenFoldsAndSplitWindowKeepActiveStoryAndOutlet() {
        let store = makeFixtureStore()
        let secondStory = store.articlesByCategory[.top]![3]
        store.openArticle(secondStory, explicit: true)
        store.switchActiveOutlet(urlString: "https://example.org/rel/3", title: "相關追蹤報導 3", source: "中央社")
        store.readerShowsWebView = false
        store.feedScrollAnchorID = "story-3"

        let host = UIHostingController(rootView: RootBroadsheetView(store: store))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 466, height: 678))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let sequence: [(CGSize, CGRect?)] = [
            (CGSize(width: 951, height: 669), nil),                                   // Unfold landscape
            (CGSize(width: 951, height: 669), CGRect(x: 455, y: 0, width: 40, height: 669)), // Half-open book
            (CGSize(width: 475, height: 669), nil),                                   // Split narrow window
            (CGSize(width: 669, height: 951), nil),                                   // Inner portrait
            (CGSize(width: 466, height: 678), nil),                                   // Fold to outer
        ]

        for cycle in 1...10 {
            for (sz, hinge) in sequence {
                DuoHingeSimulator.simulatedHingeRect = hinge
                window.frame = CGRect(origin: .zero, size: sz)
                host.view.frame = window.bounds
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                pumpRunLoop(0.04)

                XCTAssertEqual(store.selectedArticle?.id, secondStory.id, "Lost selected article on cycle \(cycle) size \(sz)")
                XCTAssertEqual(store.activeOutletURLString, "https://example.org/rel/3", "Lost Full Coverage outlet on cycle \(cycle)")
                XCTAssertEqual(store.activeOutletSource, "中央社", "Lost outlet source on cycle \(cycle)")
                XCTAssertFalse(store.readerShowsWebView, "Lost Reader Mode preference on cycle \(cycle)")
            }
        }
    }

    // MARK: - 5. True Offline Saved Article Persistence

    func testSavedArticleReloadsBodyOfflineFromDisk() {
        let store = makeFixtureStore()
        let lead = store.articlesByCategory[.top]![0]
        // Save while body is cached -> persists body JSON to Application Support
        store.toggleSave(lead)
        XCTAssertTrue(store.isSaved(lead))

        // Wipe in-memory cache completely to simulate cold offline relaunch
        store.extractedCache.removeAll()

        let reloaded = store.cachedExtractedArticle(for: lead.urlString)
        XCTAssertNotNil(reloaded, "Saved article body must reload from disk when offline")
        XCTAssertEqual(reloaded?.paragraphs.count, 3)

        // Cleanup saved state
        store.toggleSave(lead)
        XCTAssertFalse(store.isSaved(lead))
    }
}
