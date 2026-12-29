# Broadsheet

**Open-source, zero-config worldwide news reader designed for iPhone Duo, iPhone, and iPad.**

New York Times–inspired broadsheet editorial layout, resizable sidebar, built-in typeface & eye-care paper controls, and native WebKit ad blocking that keeps only genuine news photography.

[繁體中文](#繁體中文說明) · [English](#english) · [Privacy Policy](PRIVACY.md)

<p align="center">
  <img src="docs/screenshots/broadsheet-nyt-dark.jpg" width="32%" alt="Broadsheet NYT Dark Spread" />
  <img src="docs/screenshots/broadsheet-narrow-sidebar.jpg" width="32%" alt="Broadsheet Resizable Narrow Sidebar" />
  <img src="docs/screenshots/broadsheet-sepia-reader.jpg" width="32%" alt="Broadsheet Sepia Editorial Reader" />
</p>

---

## 繁體中文說明

**Broadsheet** 是一款專為 **iPhone Duo**（同步適配一般 iPhone 與 iPad）打造的開源全球新聞 App，靈感來自 Google News 與傳統展開式報紙（Broadsheet）：

- **完全免設定、免 API 金鑰、全球開箱即用**：開啟即依系統地區自動偵測所屬國家與語言，點一下頂部「**一鍵全抓**」即可抓齊 9 大分類（焦點頭條、國際、本地、財經、科技、科學、藝文娛樂、體育、健康）；隨時可一鍵切換 56+ 精選國家版本或搜尋全球任一 ISO 國家。
- **Google News 風格「完整報導（Full Coverage）」**：自動整合多家媒體對同一事件的報導，點擊即可在同一頁切換比對不同媒體觀點。
- **專為 iPhone Duo 折疊體驗設計**：
  - **外螢幕（< 600pt）**：俐落單欄新聞流，水平分類列裁切避開 Duo 外螢幕右側安全區。
  - **內螢幕直放（600–839pt）**：置中焦點主卡＋雙欄雜誌格線。
  - **內螢幕展開橫放／iPad（≥ 840pt 且高 ≥ 480pt）**：真正的**雙頁展開報紙**——左頁瀏覽頭條與分類、右頁即時展開「純淨閱讀／原網頁」。
  - **半開轉軸保護（iOS 27.1+ `reservedRegions(kind: .division)`）**：書本半開（直向轉軸）左右兩頁嚴格避開轉軸；桌面半開（橫向轉軸）上方純淨閱讀、下方精簡清單；半開時設定與國家選單於單側窗格開啟、不跨壓轉軸。
  - **折合／展開狀態連續**：閱讀中的文章、切換的媒體來源、Reader/Web 模式與捲動位置在折合與展開時皆不重置。
- **可自由選擇字型、字體大小、行距與護眼紙色**：閱讀器右上角點擊 **`Aa`** 即可切換 4 種字型（報刊襯線、現代黑體、書卷明體、溫潤圓體）、調整字級與行距，並提供 5 種護眼紙張色調（跟隨系統、暖白紙、護眼米黃、柔霧灰、深墨黑）。
- **原生阻擋廣告、只留新聞裡的照片**：純淨閱讀模式以區塊排序保留新聞正文內的高清照片、圖說與小標，並濾除廣告橫幅、聯播網與頁尾募款／版權雜訊；切換「原網頁」時亦自動套用 Apple WebKit 原生 `WKContentRuleList` 封鎖全球與台灣主流廣告／追蹤網域（DoubleClick、Taboola、Outbrain、OneAD、TenMax、PopIn、Dable 等）。
- **隱私優先、純本機運行**：無後端伺服器、無帳號、無廣告與分析追蹤 SDK；僅在使用者切換「原網頁」或解析 Google News 轉址時按需掛載非持久化 `WKWebView`，擷取完成立即卸載；收藏文章會同步保存純淨內文供離線閱讀。

### 建置與執行

```bash
brew install xcodegen
xcodegen generate
open Broadsheet.xcodeproj
```

- 系統需求：Xcode 27+（iOS 27.1+ SDK 支援 iPhone Duo 轉軸 API，最低部署版本 iOS 17.0）。
- 授權條款：[MIT License](LICENSE)。

---

## English

**Broadsheet** is a 100% open-source, client-side, zero-configuration worldwide news reader built natively in SwiftUI for **iPhone Duo**, iPhone, and iPad.

### Highlights

1. **Zero-Config Worldwide News Engine**: Auto-detects the reader's country and language on launch, combines public Google News RSS editions (`news.google.com/rss`) with curated direct publisher RSS feeds (BBC, CNA, PTS, NHK, NPR, The Verge, Ars Technica, Tagesschau, France 24, CBC, ABC AU, Al Jazeera, etc.), and dynamically supports any ISO 3166-1 country on Earth—with **zero API keys** and polite HTTP 429 backoff.
2. **One-Tap "Grab All"**: Pulls all 9 news sections for the selected country with live progress and local disk caching.
3. **Full Coverage Clustering**: Parses Google News multi-outlet clusters and runs multilingual on-device clustering (Unicode word folding + CJK character bigrams) while stripping generic default share logos.
4. **Native iPhone Duo Foldable Architecture**:
   - Adaptive window-size tiers (Compact `<600pt`, Medium `600–839pt`, Expanded `≥840pt` & `H≥480pt`).
   - Native iOS 27.1+ `reservedRegions(kind: .division)` & `UIHingeInteraction` support for Book Mode (vertical hinge) and Tabletop Mode (horizontal hinge), including hinge-safe single-pane overlays.
   - Seamless bidirectional fold/unfold continuity and external keyboard shortcuts (`⌘R`, `⌘B`, `⌘↑/↓`, `⌘1–9`).
5. **Privacy-First Reader Mode & True Offline Bookmarks**: Pure-Swift Readability extraction with multilingual boilerplate stripping, lazy non-persistent `WKWebView` unmounted immediately after extraction, `https`-only custom RSS feeds (with private-IP SSRF guard), and OPML export.

### Build from Source

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project Broadsheet.xcodeproj -scheme Broadsheet -sdk iphonesimulator build
```

### Architecture

- `Broadsheet/Models/` — `NewsEdition` (56+ curated editions + 195-country dynamic builder), `NewsCategory`, `NewsStory`
- `Broadsheet/Engine/` — `RSSParser` (RSS 2.0/Atom + Google News clusters), `StoryClusterer`, `ArticleExtractor`, `NewsFetcher`, `NewsStore`
- `Broadsheet/Duo/` — `DuoLayout` (window tiers, hinge division observer, zero-overflow split math)
- `Broadsheet/Views/` — Editorial typography, cached imagery, `HeadlinesFeedView`, `ArticleReaderView`, `EditionPickerSheet`, `SavedStoriesView`, `SettingsAndFeedsView`, `RootBroadsheetView`

### License

MIT License — see [LICENSE](LICENSE).
