# Privacy Policy / 隱私權政策

**Effective Date / 生效日期：2026-12-29**

## 繁體中文

**Broadsheet** 是一款 100% 開源、純本機運行的全球新聞閱讀器。我們不營運任何後端伺服器、不要求註冊帳號、也不包含任何廣告 SDK 或使用行為分析工具。

### 我們收集哪些資料？
**不收集任何個人資料。** 你的收藏文章、自訂 RSS 訂閱源、字型與版面偏好、以及新聞快取，全部只儲存在你的裝置本機（`UserDefaults`、`Application Support` 與 `Caches`），不會上傳至任何開發者伺服器。

### App 的網路連線會送到哪裡？
為了抓取即時新聞與文章內容，App 會直接由你的裝置連線至以下公開來源：
1. **Google News 公開 RSS 介面（`news.google.com/rss`）**：僅帶入你所選取的國家與語言代碼（以及你主動輸入的搜尋關鍵字）。
2. **公開媒體直連 RSS 來源**：例如公視新聞網、聯合新聞網 UDN、BBC、NPR、NHK、The Verge、Ars Technica、Tagesschau、France 24、El País、G1 等，以及你自行選擇新增的 `https://` RSS 網址。
3. **新聞媒體原網站**：當你開啟文章閱讀（純淨閱讀或原網頁）時，直接向該媒體網站抓取頁面與新聞配圖；原網頁與轉址解碼一律使用非持久化（Non-Persistent）WebKit 工作階段，並預設啟用原生廣告與追蹤器阻擋規則。

### 聯絡與回報
如有隱私或安全問題，請透過 GitHub Issues 聯絡：
https://github.com/mickyyang-1407/broadsheet/issues

---

## English

**Broadsheet** is a 100% open-source, client-side worldwide news reader. We operate no backend servers, require no user accounts, and include zero advertising or analytics SDKs.

### Data Collected
**None.** All bookmarks, offline saved articles, reading preferences, custom RSS feeds, and headline caches stay strictly on your device (`UserDefaults`, `Application Support`, and `Caches`).

### Direct Network Requests
To fetch live headlines and readable articles, the app connects directly from your device to:
1. **Google News public RSS endpoints (`news.google.com/rss`)**, passing only your chosen country/language edition and any search query you enter.
2. **Public direct RSS/Atom feeds** from international news publishers (e.g., BBC, NPR, PTS, UDN, NHK, The Verge, Ars Technica, Tagesschau, France 24, El País, G1) and any optional `https://` RSS URLs you add.
3. **Publisher websites** when you open an article in Reader Mode or Web View. WebKit sessions are strictly non-persistent (no saved cross-site cookies) and apply native WebKit content-blocking rules by default.

### Contact
For privacy or security questions, please open an issue at:
https://github.com/mickyyang-1407/broadsheet/issues
