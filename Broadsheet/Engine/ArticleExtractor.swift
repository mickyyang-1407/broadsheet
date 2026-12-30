import Foundation

/// Pure-Swift clean Reader Mode HTML extractor + Readability JS snippet for WKWebView.
/// Preserves genuine in-article newsroom photographs & captions while ruthlessly stripping ads,
/// trackers, banners, logos, and multilingual boilerplate.
public enum ArticleExtractor {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
        return URLSession(configuration: config)
    }()

    private static let boilerplateNeedles: [String] = [
        // English
        "all rights reserved", "cookie policy", "subscribe to continue", "sign up for our newsletter",
        "already a subscriber", "terms of service", "privacy policy", "support our journalism",
        "follow us on", "share this article", "read more:", "advertisement",
        // Traditional & Simplified Chinese
        "非經授權", "不得轉載", "版權所有", "守護新聞自由", "您的每一份贊助", "選擇與事實站在一起",
        "延伸閱讀", "相關新聞", "訂閱電子報", "免費訂閱", "加入會員", "本網站之文字", "未經授權",
        "立即訂閱", "追蹤我們", "點此看更多", "廣告", "看更多相關新聞",
        // Japanese & Korean
        "無断転載", "著作権は", "会員登録", "저작권", "무단 전재", "구독하기"
    ]

    /// Fetches and extracts clean readable article content (paragraphs + subheadings + news photos) directly.
    public static func fetchAndExtract(url: URL, fallbackTitle: String) async throws -> ExtractedArticle {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await session.data(for: request)
        let resolvedURL = response.url ?? url
        let html = decodeHTMLData(data)
        return extract(fromHTML: html, resolvedURL: resolvedURL, fallbackTitle: fallbackTitle)
    }

    /// Lightweight metadata fetch for `og:image` enrichment on direct publisher URLs.
    /// Rejects generic publisher default logos and ad URLs.
    public static func fetchOpenGraphImage(url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue("bytes=0-32768", forHTTPHeaderField: "Range")
        guard let (data, _) = try? await session.data(for: request) else { return nil }
        let html = decodeHTMLData(data)
        guard let raw = extractMetaContent(in: html, propertyNames: ["og:image", "twitter:image", "twitter:image:src"]),
              let normalized = normalizeURL(raw, relativeTo: url),
              !AdBlockerEngine.isAdOrJunkImageURL(normalized) else {
            return nil
        }
        return normalized
    }

    /// Extracts title, lead image, byline, ordered paragraphs, subheadings, and real news photos from raw HTML.
    public static func extract(fromHTML html: String, resolvedURL: URL, fallbackTitle: String) -> ExtractedArticle {
        let ogTitle = extractMetaContent(in: html, propertyNames: ["og:title", "twitter:title"])
        let title = (ogTitle?.isEmpty == false ? ogTitle! : fallbackTitle)
        let rawImage = extractMetaContent(in: html, propertyNames: ["og:image", "twitter:image", "twitter:image:src"])
        let normalizedImg = normalizeURL(rawImage, relativeTo: resolvedURL)
        let cleanLeadImage = (normalizedImg != nil && !AdBlockerEngine.isAdOrJunkImageURL(normalizedImg!)) ? normalizedImg : nil
        let rawByline = extractMetaContent(in: html, propertyNames: ["author", "article:author", "parsely-author"])

        // Strip structural chrome and ad containers (keep <figure> so newsroom photos & captions survive!)
        let cleanedDoc = html
            .replacingOccurrences(
                of: #"(?is)<(script|style|noscript|nav|footer|aside|form|svg|iframe|ins)[^>]*>.*?</\1>"#,
                with: " ",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"(?is)<div[^>]+(?:class|id)=["'][^"']*(?:ad-banner|ad-slot|ad-container|ad-wrapper|taboola|outbrain|dable|popin|onead|sponsor|promo|recommend|related-news)[^"']*["'][^>]*>.*?</div>"#,
                with: " ",
                options: .regularExpression
            )

        var bestBlocks: [ReaderBlock] = []
        var bestParagraphs: [String] = []
        var bestScore = 0

        for candidate in extractContainerCandidates(from: cleanedDoc) {
            let result = extractOrderedBlocks(from: candidate, baseURL: resolvedURL, leadImageURL: cleanLeadImage)
            let score = result.paragraphs.reduce(0) { $0 + $1.count }
            if score > bestScore {
                bestScore = score
                bestBlocks = result.blocks
                bestParagraphs = result.paragraphs
            }
        }

        if bestScore < 220 {
            let docResult = extractOrderedBlocks(from: cleanedDoc, baseURL: resolvedURL, leadImageURL: cleanLeadImage)
            let docScore = docResult.paragraphs.reduce(0) { $0 + $1.count }
            if docScore > bestScore {
                bestBlocks = docResult.blocks
                bestParagraphs = docResult.paragraphs
            }
        }

        return ExtractedArticle(
            resolvedURLString: resolvedURL.absoluteString,
            title: RSSParser.decodeHTMLEntities(title),
            byline: rawByline.map { RSSParser.decodeHTMLEntities($0) },
            leadImageURLString: cleanLeadImage,
            paragraphs: bestParagraphs,
            blocks: bestBlocks
        )
    }

    /// JavaScript executed inside WKWebView once a Google News redirect lands on the publisher's page.
    /// Keeps ONLY genuine in-article newsroom photos (filtering out ads, banners, icons, logos)
    /// along with clean paragraphs and subheadings in exact reading order.
    public static let webViewReadabilityJS: String = """
    (function() {
        try {
            const getMeta = (names) => {
                for (const n of names) {
                    const el = document.querySelector(`meta[property="${n}"], meta[name="${n}"]`);
                    if (el && el.content && el.content.trim()) return el.content.trim();
                }
                return null;
            };
            const boilerplate = [
                'all rights reserved', 'cookie policy', 'subscribe to continue', 'sign up for our newsletter',
                'already a subscriber', 'terms of service', 'privacy policy', 'support our journalism',
                '非經授權', '不得轉載', '版權所有', '守護新聞自由', '您的每一份贊助', '選擇與事實站在一起',
                '延伸閱讀', '相關新聞', '訂閱電子報', '本網站之文字', '無断転載', '저작권', '무단 전재', '看更多相關新聞'
            ];
            const badImgHints = [
                'doubleclick', 'googlesyndication', 'adservice', 'taboola', 'outbrain', 'criteo',
                'amazon-adsystem', 'onead', 'tenmax', 'popin.cc', 'dable.io', 'scupio', 'innity',
                '/ads/', '/ad/', 'advert', 'sponsor', 'promo', 'banner', 'logo', 'default_og',
                'default-og', 'placeholder', 'favicon', 'avatar', 'badge', 'sprite', '1x1', '.svg',
                '728x90', '300x250', '320x50', '160x600'
            ];
            const isBoilerplate = (txt) => {
                const lower = txt.toLowerCase();
                return boilerplate.some(k => lower.includes(k));
            };
            const adTokenRegex = /(?:^|[\\s_-])(ad|ads|advert|advertisement|adunit|adslot|adbox|adbanner|adwrapper|adcontainer|google_ads|taboola|outbrain|dable|popin|onead|tenmax|scupio|sponsor|sponsored|promo|promoted|related|recommend|recommended)(?:$|[\\s_-])/i;
            const isAdNode = (el) => {
                if (!el) return false;
                if (el.closest('nav, footer, aside, header, form, ins, [role="complementary"], [role="navigation"]')) return true;
                let cur = el;
                while (cur && cur.nodeType === 1) {
                    const tag = cur.tagName ? cur.tagName.toLowerCase() : '';
                    if (tag === 'body' || tag === 'html') break;
                    const cls = typeof cur.className === 'string' ? cur.className : '';
                    const idStr = cur.id || '';
                    if ((cls && adTokenRegex.test(cls)) || (idStr && adTokenRegex.test(idStr))) return true;
                    cur = cur.parentElement;
                }
                return false;
            };
            const isCleanEditorialPhoto = (img) => {
                if (!img || isAdNode(img)) return null;
                let src = img.currentSrc || img.getAttribute('src') || img.getAttribute('data-src') || img.getAttribute('data-original') || '';
                if (!src || src.startsWith('data:')) return null;
                try { src = new URL(src, window.location.href).href; } catch (_) {}
                const lower = src.toLowerCase();
                if (!lower.startsWith('http://') && !lower.startsWith('https://')) return null;
                if (badImgHints.some(k => lower.includes(k))) return null;
                const w = img.naturalWidth || img.width || parseInt(img.getAttribute('width') || '0', 10) || 0;
                const h = img.naturalHeight || img.height || parseInt(img.getAttribute('height') || '0', 10) || 0;
                if (w > 0 && w < 220) return null;
                if (h > 0 && h < 120) return null;
                if (w > 0 && h > 0) {
                    const ratio = w / h;
                    // Reject skinny leaderboard ad banners or skyscraper strips
                    if (ratio > 3.2 || ratio < 0.35) return null;
                }
                return src.replace(/^http:\\/\\//i, 'https://');
            };

            const title = getMeta(['og:title', 'twitter:title']) || document.title || '';
            const rawLead = getMeta(['og:image', 'twitter:image', 'twitter:image:src']);
            let leadImage = null;
            if (rawLead && !badImgHints.some(k => rawLead.toLowerCase().includes(k))) {
                try { leadImage = new URL(rawLead, window.location.href).href.replace(/^http:\\/\\//i, 'https://'); } catch (_) {}
            }
            const byline = getMeta(['author', 'article:author', 'parsely-author']);

            const photoFingerprint = (u) => {
                if (!u) return '';
                const clean = u.split('?')[0].toLowerCase();
                // Extract underlying asset ID for Yahoo / CDN proxy URLs (e.g. s.yimg.com/ny/api/res/.../https://.../abc.jpg)
                const nested = clean.lastIndexOf('/http');
                const tail = nested >= 0 ? clean.slice(nested + 1) : clean;
                const parts = tail.split('/').filter(Boolean);
                return parts.length ? parts[parts.length - 1] : tail;
            };

            const collectBlocks = (root) => {
                if (!root) return { blocks: [], paragraphs: [] };
                const seenText = new Set();
                const seenImgs = new Set(leadImage ? [leadImage, photoFingerprint(leadImage)] : []);
                const blocks = [];
                const paragraphs = [];
                const lastBlockIsImage = () => blocks.length > 0 && blocks[blocks.length - 1].type === 'image';
                const nodes = root.querySelectorAll('p, h2, h3, figure, img');
                for (const node of Array.from(nodes)) {
                    if (isAdNode(node)) continue;
                    const tag = node.tagName.toLowerCase();
                    if (tag === 'p') {
                        if (node.closest('figure')) continue;
                        const text = (node.innerText || node.textContent || '').replace(/\\s+/g, ' ').trim();
                        const hasCJK = /[\\u4E00-\\u9FFF\\u3040-\\u30FF\\uAC00-\\uD7AF]/.test(text);
                        if (text.length < (hasCJK ? 18 : 40)) continue;
                        if (isBoilerplate(text) || seenText.has(text)) continue;
                        seenText.add(text);
                        paragraphs.push(text);
                        blocks.push({ type: 'paragraph', text: text });
                    } else if (tag === 'h2' || tag === 'h3') {
                        const text = (node.innerText || node.textContent || '').replace(/\\s+/g, ' ').trim();
                        if (text.length >= 4 && text.length <= 120 && !isBoilerplate(text) && !seenText.has(text)) {
                            seenText.add(text);
                            blocks.push({ type: 'subheading', text: text });
                        }
                    } else if (tag === 'figure') {
                        if (lastBlockIsImage()) continue;
                        const img = node.querySelector('img');
                        const url = isCleanEditorialPhoto(img);
                        const fp = photoFingerprint(url);
                        if (url && !seenImgs.has(url) && !seenImgs.has(fp)) {
                            seenImgs.add(url);
                            if (fp) seenImgs.add(fp);
                            const capEl = node.querySelector('figcaption');
                            const cap = capEl ? (capEl.innerText || capEl.textContent || '').replace(/\\s+/g, ' ').trim() : (img.getAttribute('alt') || '').trim();
                            blocks.push({ type: 'image', url: url, caption: cap && cap.length <= 180 ? cap : null });
                        }
                    } else if (tag === 'img') {
                        if (node.closest('figure') || lastBlockIsImage()) continue;
                        const url = isCleanEditorialPhoto(node);
                        const fp = photoFingerprint(url);
                        if (url && !seenImgs.has(url) && !seenImgs.has(fp)) {
                            seenImgs.add(url);
                            if (fp) seenImgs.add(fp);
                            const alt = (node.getAttribute('alt') || '').trim();
                            blocks.push({ type: 'image', url: url, caption: alt && alt.length >= 6 && alt.length <= 180 ? alt : null });
                        }
                    }
                    if (paragraphs.length >= 45 || blocks.length >= 65) break;
                }
                return { blocks, paragraphs };
            };

            const candidates = Array.from(document.querySelectorAll('article, main, [role="main"], .article-body, .story-body, .post-content, .entry-content, .caas-body'));
            let best = { blocks: [], paragraphs: [] };
            let bestChars = 0;
            for (const c of candidates) {
                const res = collectBlocks(c);
                const chars = res.paragraphs.reduce((sum, t) => sum + t.length, 0);
                if (chars > bestChars) {
                    bestChars = chars;
                    best = res;
                }
            }
            if (bestChars < 240) {
                const bodyRes = collectBlocks(document.body);
                const bodyChars = bodyRes.paragraphs.reduce((sum, t) => sum + t.length, 0);
                if (bodyChars > bestChars) best = bodyRes;
            }
            return JSON.stringify({
                resolvedURL: window.location.href,
                title: title,
                byline: byline,
                image: leadImage,
                paragraphs: best.paragraphs,
                blocks: best.blocks
            });
        } catch (e) {
            return JSON.stringify({ resolvedURL: window.location.href, title: document.title || '', paragraphs: [], blocks: [] });
        }
    })();
    """

    // MARK: - Helpers

    private static func decodeHTMLData(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let latin1 = String(data: data, encoding: .isoLatin1) { return latin1 }
        return String(decoding: data, as: UTF8.self)
    }

    private static func extractMetaContent(in html: String, propertyNames: [String]) -> String? {
        for name in propertyNames {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            let patterns = [
                #"<meta[^>]+(?:property|name)=["']\#(escaped)["'][^>]+content=["']([^"']+)["']"#,
                #"<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name)=["']\#(escaped)["']"#
            ]
            for pattern in patterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let ns = html as NSString
                    if let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: min(ns.length, 65_536))),
                       match.numberOfRanges >= 2 {
                        let val = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !val.isEmpty { return val }
                    }
                }
            }
        }
        return nil
    }

    private static func extractContainerCandidates(from html: String) -> [String] {
        var candidates: [String] = []
        let ns = html as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        for tag in ["article", "main"] {
            let pattern = #"(?is)<\#(tag)\b[^>]*>(.*?)</\#(tag)>"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                for match in regex.matches(in: html, range: fullRange) where match.numberOfRanges >= 2 {
                    let chunk = ns.substring(with: match.range(at: 1))
                    if chunk.count > 120 {
                        candidates.append(chunk)
                    }
                }
            }
        }
        return candidates
    }

    /// Extracts ordered paragraphs, subheadings, and genuine editorial photos (with captions) from HTML.
    private static func extractOrderedBlocks(
        from html: String,
        baseURL: URL,
        leadImageURL: String?
    ) -> (blocks: [ReaderBlock], paragraphs: [String]) {
        // Match <figure>...</figure>, <h2|h3>...</h2|h3>, <p>...</p>, or standalone <img ...> in document order
        let pattern = #"(?is)(<figure\b[^>]*>.*?</figure>|<h[23]\b[^>]*>.*?</h[23]>|<p\b[^>]*>.*?</p>|<img\b[^>]+>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return ([], []) }

        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var blocks: [ReaderBlock] = []
        var paragraphs: [String] = []
        var seenText = Set<String>()
        var seenImgs = Set<String>()
        if let leadImageURL { seenImgs.insert(leadImageURL) }

        for match in matches {
            let chunk = ns.substring(with: match.range)
            let lowerPrefix = chunk.prefix(8).lowercased()

            if lowerPrefix.hasPrefix("<figure") {
                if let imgURL = extractCleanPhotoURL(fromImgChunk: chunk, baseURL: baseURL), !seenImgs.contains(imgURL) {
                    seenImgs.insert(imgURL)
                    let caption = extractFigcaption(from: chunk) ?? extractAttribute("alt", from: chunk)
                    let cleanCap = caption.flatMap { c -> String? in
                        let t = RSSParser.stripHTMLTags(c)
                        return (t.count >= 4 && t.count <= 180) ? t : nil
                    }
                    blocks.append(.image(urlString: imgURL, caption: cleanCap))
                }
            } else if lowerPrefix.hasPrefix("<img") {
                if let imgURL = extractCleanPhotoURL(fromImgChunk: chunk, baseURL: baseURL), !seenImgs.contains(imgURL) {
                    seenImgs.insert(imgURL)
                    let alt = extractAttribute("alt", from: chunk).flatMap { c -> String? in
                        let t = RSSParser.stripHTMLTags(c)
                        return (t.count >= 6 && t.count <= 180) ? t : nil
                    }
                    blocks.append(.image(urlString: imgURL, caption: alt))
                }
            } else if lowerPrefix.hasPrefix("<h2") || lowerPrefix.hasPrefix("<h3") {
                let text = RSSParser.stripHTMLTags(chunk)
                let lower = text.lowercased()
                if text.count >= 4 && text.count <= 120 && !seenText.contains(text) && !boilerplateNeedles.contains(where: { lower.contains($0) }) {
                    seenText.insert(text)
                    blocks.append(.subheading(text))
                }
            } else if lowerPrefix.hasPrefix("<p") {
                // Also salvage a genuine photo nested inside <p><img .../></p>
                if chunk.lowercased().contains("<img"),
                   let imgURL = extractCleanPhotoURL(fromImgChunk: chunk, baseURL: baseURL),
                   !seenImgs.contains(imgURL) {
                    seenImgs.insert(imgURL)
                    let alt = extractAttribute("alt", from: chunk).flatMap { c -> String? in
                        let t = RSSParser.stripHTMLTags(c)
                        return (t.count >= 6 && t.count <= 180) ? t : nil
                    }
                    blocks.append(.image(urlString: imgURL, caption: alt))
                }
                let text = RSSParser.stripHTMLTags(chunk)
                let isCJK = text.unicodeScalars.contains {
                    (0x4E00...0x9FFF).contains($0.value) ||
                    (0x3040...0x30FF).contains($0.value) ||
                    (0xAC00...0xD7AF).contains($0.value)
                }
                let minLen = isCJK ? 18 : 40
                guard text.count >= minLen, !seenText.contains(text) else { continue }
                let lower = text.lowercased()
                if boilerplateNeedles.contains(where: { lower.contains($0) }) {
                    continue
                }
                seenText.insert(text)
                paragraphs.append(text)
                blocks.append(.paragraph(text))
            }

            if paragraphs.count >= 45 || blocks.count >= 65 { break }
        }
        return (blocks, paragraphs)
    }

    private static func extractCleanPhotoURL(fromImgChunk chunk: String, baseURL: URL) -> String? {
        let raw = extractAttribute("data-src", from: chunk)
            ?? extractAttribute("data-original", from: chunk)
            ?? extractAttribute("src", from: chunk)
        guard let normalized = normalizeURL(raw, relativeTo: baseURL),
              !AdBlockerEngine.isAdOrJunkImageURL(normalized) else {
            return nil
        }
        // Reject tiny explicit width/height icons or banner dimensions
        if let wStr = extractAttribute("width", from: chunk), let w = Int(wStr), w > 0 && w < 220 {
            return nil
        }
        if let hStr = extractAttribute("height", from: chunk), let h = Int(hStr), h > 0 && h < 120 {
            return nil
        }
        return normalized
    }

    private static func extractFigcaption(from figureHTML: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<figcaption\b[^>]*>(.*?)</figcaption>"#) else { return nil }
        let ns = figureHTML as NSString
        guard let match = regex.firstMatch(in: figureHTML, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func extractAttribute(_ name: String, from html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = #"(?i)\b\#(escaped)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        let val = RSSParser.decodeHTMLEntities(ns.substring(with: match.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
        return val.isEmpty ? nil : val
    }

    public static func normalizeURL(_ raw: String?, relativeTo base: URL) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("data:") { return nil }
        if raw.hasPrefix("//") { return "https:" + raw }
        guard let resolved = URL(string: raw, relativeTo: base)?.absoluteString else { return nil }
        if resolved.hasPrefix("http://") {
            return "https://" + String(resolved.dropFirst("http://".count))
        }
        return resolved.hasPrefix("https://") ? resolved : nil
    }
}
