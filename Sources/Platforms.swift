import Cocoa

enum Platform: String, CaseIterable {
    case bilibili
    case youtube
    case douyin

    var label: String {
        switch self {
        case .bilibili: return "B站"
        case .youtube: return "YouTube"
        case .douyin: return "抖音"
        }
    }

    var shortLabel: String {
        switch self {
        case .bilibili: return "B站"
        case .youtube: return "YT"
        case .douyin: return "抖音"
        }
    }

    var urlString: String {
        switch self {
        case .bilibili: return "https://www.bilibili.com"
        case .youtube: return "https://www.youtube.com"
        case .douyin: return "https://www.douyin.com"
        }
    }

    var url: URL { URL(string: urlString)! }

    var dotColor: NSColor {
        switch self {
        case .bilibili: return NSColor(red: 0.984, green: 0.447, blue: 0.600, alpha: 1.0)
        case .youtube: return NSColor(red: 1.000, green: 0.231, blue: 0.188, alpha: 1.0)
        case .douyin: return NSColor(red: 0.145, green: 0.957, blue: 0.933, alpha: 1.0)
        }
    }

    var asSiteItem: SiteItem {
        SiteItem(
            id: rawValue,
            label: label,
            shortLabel: shortLabel,
            url: url,
            fallbackURLs: [],
            dotColor: dotColor,
            preferIPadUA: false,
            isCustom: false
        )
    }

    static func detect(from url: URL?) -> Platform? {
        guard let host = url?.host?.lowercased() else { return nil }
        if host.contains("bilibili.com") || host.contains("b23.tv") { return .bilibili }
        if host.contains("youtube.com") || host.contains("youtu.be") { return .youtube }
        if host.contains("douyin.com") || host.contains("iesdouyin.com") { return .douyin }
        return nil
    }
}

struct SiteItem: Equatable {
    let id: String
    let label: String
    let shortLabel: String
    let url: URL
    let fallbackURLs: [URL]
    let dotColor: NSColor
    let preferIPadUA: Bool
    let isCustom: Bool

    static func allItems(customSites: [CustomSite]) -> [SiteItem] {
        var result = Platform.allCases.map { $0.asSiteItem }
        for custom in customSites {
            guard let url = PlatformHelper.normalizeInputURL(custom.url) else { continue }
            let fallbacks = custom.fallbackURLs.compactMap { PlatformHelper.normalizeInputURL($0) }
            result.append(SiteItem(
                id: custom.id,
                label: custom.label,
                shortLabel: custom.shortLabel.isEmpty ? custom.label : custom.shortLabel,
                url: url,
                fallbackURLs: fallbacks,
                dotColor: PlatformHelper.color(fromHex: custom.colorHex),
                preferIPadUA: custom.preferIPadUA,
                isCustom: true
            ))
        }
        return result
    }

    static func detect(from url: URL?, customSites: [CustomSite]) -> SiteItem? {
        if let builtIn = Platform.detect(from: url) {
            return builtIn.asSiteItem
        }
        guard let host = url?.host?.lowercased() else { return nil }
        for item in allItems(customSites: customSites) where item.isCustom {
            let candidates = [item.url] + item.fallbackURLs
            for c in candidates {
                if let ch = c.host?.lowercased(), host == ch || host.hasSuffix("." + ch) {
                    return item
                }
            }
        }
        return nil
    }
}

enum PlatformHelper {
    // Native macOS Safari UA matching WKWebView's real WebKit engine
    static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    // Optional iPadOS Safari UA for custom live-stream sites that prefer native Apple HLS <video>
    static let iPadSafariUserAgent =
        "Mozilla/5.0 (iPad; CPU OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    static func userAgent(for site: SiteItem) -> String {
        site.preferIPadUA ? iPadSafariUserAgent : safariUserAgent
    }

    static func color(fromHex hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else {
            return NSColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1.0)
        }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    private static let authPopupHosts: [String] = [
        "accounts.google.com",
        "accounts.youtube.com",
        "appleid.apple.com",
        "open.weixin.qq.com",
        "graph.qq.com",
        "xui.ptlogin2.qq.com",
        "ssl.ptlogin2.qq.com",
        "api.weibo.com",
        "passport.bilibili.com",
        "sso.douyin.com",
        "open.douyin.com",
        "login.microsoftonline.com",
    ]

    static func isAuthPopup(url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        if authPopupHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
            return true
        }
        if host == "github.com", let path = url?.path, path.hasPrefix("/login/oauth") {
            return true
        }
        return false
    }

    static func normalizeInputURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed)
        }
        if trimmed.contains(".") && !trimmed.contains(" ") {
            return URL(string: "https://" + trimmed)
        }
        return nil
    }

    static let immerseToggleJS: String = #"""
    (() => {
      const host = location.hostname.toLowerCase();

      // 1) Bilibili (preserves danmaku & player controls)
      if (host.includes('bilibili.com')) {
        const selectors = [
          '.bpx-player-ctrl-web',
          '.squirtle-pagefullscreen-inactive',
          '.squirtle-pagefullscreen-active',
          '.bilibili-player-video-web-fullscreen',
          '.web-full-screen',
          '[aria-label="网页全屏"]',
          '[aria-label="退出网页全屏"]'
        ];
        for (const sel of selectors) {
          const btn = document.querySelector(sel);
          if (btn) {
            btn.click();
            const isWebFs = Boolean(
              document.querySelector('.bpx-state-web-fullscreen, .webscreen-fix, .player-full-win, .squirtle-pagefullscreen-active')
            );
            return isWebFs;
          }
        }
        const styleId = 'fv-bili-immerse-style';
        const existing = document.getElementById(styleId);
        if (existing) {
          existing.remove();
          document.documentElement.classList.remove('fv-bili-immerse');
          window.dispatchEvent(new Event('resize'));
          return false;
        }
        const style = document.createElement('style');
        style.id = styleId;
        style.textContent = `
          html.fv-bili-immerse, html.fv-bili-immerse body { overflow: hidden !important; background: #000 !important; }
          html.fv-bili-immerse #bilibili-player,
          html.fv-bili-immerse .bpx-player-container,
          html.fv-bili-immerse #live-player-ctnr {
            position: fixed !important; inset: 0 !important;
            width: 100vw !important; height: 100vh !important;
            max-width: none !important; max-height: none !important;
            z-index: 2147483640 !important; margin: 0 !important;
          }
        `;
        document.head.appendChild(style);
        document.documentElement.classList.add('fv-bili-immerse');
        window.dispatchEvent(new Event('resize'));
        return true;
      }

      // 2) YouTube (preserves subtitles & settings menus)
      if (host.includes('youtube.com')) {
        const styleId = 'fv-yt-immerse-style';
        const existing = document.getElementById(styleId);
        if (existing) {
          existing.remove();
          document.documentElement.classList.remove('fv-yt-immerse');
          setTimeout(() => window.dispatchEvent(new Event('resize')), 50);
          return false;
        }
        const style = document.createElement('style');
        style.id = styleId;
        style.textContent = `
          html.fv-yt-immerse, html.fv-yt-immerse body { overflow: hidden !important; background: #000 !important; }
          html.fv-yt-immerse #masthead-container,
          html.fv-yt-immerse ytd-masthead,
          html.fv-yt-immerse #guide,
          html.fv-yt-immerse tp-yt-app-drawer,
          html.fv-yt-immerse ytd-mini-guide-renderer,
          html.fv-yt-immerse #secondary,
          html.fv-yt-immerse #below,
          html.fv-yt-immerse #comments,
          html.fv-yt-immerse #related { display: none !important; }
          html.fv-yt-immerse ytd-app,
          html.fv-yt-immerse #page-manager,
          html.fv-yt-immerse ytd-watch-flexy,
          html.fv-yt-immerse ytd-watch-grid { margin: 0 !important; padding: 0 !important; }
          html.fv-yt-immerse #movie_player {
            position: fixed !important; inset: 0 !important;
            width: 100vw !important; height: 100vh !important;
            max-width: 100vw !important; max-height: 100vh !important;
            z-index: 2147483640 !important; background: #000 !important;
          }
          html.fv-yt-immerse #movie_player .html5-video-container { width: 100% !important; height: 100% !important; }
          html.fv-yt-immerse #movie_player video.html5-main-video {
            width: 100% !important; height: 100% !important;
            left: 0 !important; top: 0 !important; object-fit: contain !important;
          }
          html.fv-yt-immerse #movie_player .ytp-chrome-bottom { width: calc(100vw - 24px) !important; left: 12px !important; }
          html.fv-yt-immerse #movie_player .ytp-caption-window-container { z-index: 2147483645 !important; }
          html.fv-yt-immerse #movie_player .ytp-popup,
          html.fv-yt-immerse #movie_player .ytp-settings-menu {
            z-index: 2147483647 !important;
            max-height: calc(100vh - 68px) !important;
          }
        `;
        document.head.appendChild(style);
        document.documentElement.classList.add('fv-yt-immerse');
        setTimeout(() => window.dispatchEvent(new Event('resize')), 50);
        return true;
      }

      // 3) Douyin
      if (host.includes('douyin.com')) {
        const btn = document.querySelector(
          'xg-icon.xgplayer-cssfullscreen, [data-e2e="video-player-web-fullscreen"], .xgplayer-cssfullscreen'
        );
        if (btn) {
          btn.click();
          return true;
        }
        const styleId = 'fv-dy-immerse-style';
        const existing = document.getElementById(styleId);
        if (existing) {
          existing.remove();
          document.documentElement.classList.remove('fv-dy-immerse');
          window.dispatchEvent(new Event('resize'));
          return false;
        }
        const style = document.createElement('style');
        style.id = styleId;
        style.textContent = `
          html.fv-dy-immerse #douyin-navigation,
          html.fv-dy-immerse #douyin-header,
          html.fv-dy-immerse header,
          html.fv-dy-immerse nav { display: none !important; }
          html.fv-dy-immerse #douyin-right-container,
          html.fv-dy-immerse main { margin: 0 !important; padding: 0 !important; width: 100vw !important; height: 100vh !important; }
        `;
        document.head.appendChild(style);
        document.documentElement.classList.add('fv-dy-immerse');
        window.dispatchEvent(new Event('resize'));
        return true;
      }

      // 4) Generic web-fullscreen for any custom video / live-stream site (largest video or player iframe)
      const styleId = 'fv-generic-immerse-style';
      const existing = document.getElementById(styleId);
      if (existing) {
        existing.remove();
        document.documentElement.classList.remove('fv-generic-immerse');
        document.querySelectorAll('.fv-immerse-target').forEach((el) => el.classList.remove('fv-immerse-target'));
        window.dispatchEvent(new Event('resize'));
        return false;
      }

      const candidates = Array.from(document.querySelectorAll('video, iframe[allowfullscreen], iframe')).filter((el) => {
        const r = el.getBoundingClientRect();
        return r.width >= 160 && r.height >= 90;
      });
      candidates.sort((a, b) => {
        const ra = a.getBoundingClientRect();
        const rb = b.getBoundingClientRect();
        return (rb.width * rb.height) - (ra.width * ra.height);
      });
      const target = candidates[0] || null;
      if (!target) return false;

      target.classList.add('fv-immerse-target');
      const style = document.createElement('style');
      style.id = styleId;
      style.textContent = `
        html.fv-generic-immerse, html.fv-generic-immerse body {
          overflow: hidden !important;
          background: #000 !important;
        }
        html.fv-generic-immerse .fv-immerse-target,
        html.fv-generic-immerse iframe.fv-immerse-target,
        html.fv-generic-immerse video.fv-immerse-target {
          position: fixed !important;
          inset: 0 !important;
          top: 0 !important;
          left: 0 !important;
          width: 100vw !important;
          height: 100vh !important;
          min-height: 100vh !important;
          max-width: 100vw !important;
          max-height: 100vh !important;
          border: none !important;
          margin: 0 !important;
          padding: 0 !important;
          z-index: 2147483647 !important;
          background: #000 !important;
          object-fit: contain !important;
        }
      `;
      (document.head || document.documentElement).appendChild(style);
      document.documentElement.classList.add('fv-generic-immerse');
      window.dispatchEvent(new Event('resize'));
      return true;
    })();
    """#

    static let pauseMediaJS: String = #"""
    (() => {
      const pauseInRoot = (root) => {
        if (!root || !root.querySelectorAll) return;
        root.querySelectorAll('video, audio').forEach((el) => {
          try { if (!el.paused) el.pause(); } catch {}
        });
        root.querySelectorAll('*').forEach((el) => {
          if (el.shadowRoot) pauseInRoot(el.shadowRoot);
        });
      };
      pauseInRoot(document);
      return true;
    })();
    """#

    // Responsive compact CSS so 52%-92% phone/tablet scale has zero horizontal scrollbars
    // while keeping search bar, login entry, and full player subtitle/quality/speed menus.
    static func compactLayoutJS(enabled: Bool) -> String {
        if !enabled {
            return #"""
            (() => {
              const el = document.getElementById('fv-compact-layout-style');
              if (el) el.remove();
              document.documentElement.classList.remove('fv-compact-on');
              window.dispatchEvent(new Event('resize'));
            })();
            """#
        }
        return #"""
        (() => {
          const host = location.hostname.toLowerCase();
          const styleId = 'fv-compact-layout-style';
          let css = '';

          if (host.includes('bilibili.com')) {
            css = `
              html, body {
                min-width: 0 !important;
                max-width: 100vw !important;
                overflow-x: hidden !important;
              }
              #app, #i_cecream, .bili-feed4, .bili-feed4-layout,
              .bili-header, .bili-header__bar, .bili-header__banner, .bili-header__channel,
              .video-container-v1, .left-container, .bpx-player-container,
              .search-layout, .search-header {
                min-width: 0 !important;
                max-width: 100vw !important;
                box-sizing: border-box !important;
              }
              .bili-header .bili-header__bar {
                padding: 0 10px !important;
                gap: 6px !important;
              }
              .bili-header .left-entry > li:nth-child(n+3),
              .bili-header .download-client-trigger,
              .bili-header .vip-wrap,
              .bili-header .right-entry__outside:nth-child(n+3) {
                display: none !important;
              }
              .bili-header .center-search-container {
                flex: 1 1 auto !important;
                min-width: 120px !important;
                margin: 0 6px !important;
              }
              .bili-header .bili-header__banner {
                height: 74px !important;
                min-height: 74px !important;
              }
              .bili-header .bili-header__channel {
                padding: 0 10px !important;
                height: auto !important;
                min-height: 44px !important;
              }
              .bili-header .channel-icons {
                margin-right: 8px !important;
              }
              .bili-header .right-channel-container .channel-items__right {
                display: none !important;
              }
              .bili-feed4-layout, .feed2 {
                padding: 0 10px !important;
              }
              .recommended-container_floor-aside .container,
              .feed2 .container {
                display: grid !important;
                grid-template-columns: repeat(2, minmax(0, 1fr)) !important;
                grid-gap: 10px !important;
                width: 100% !important;
              }
              .recommended-swipe {
                grid-column: span 2 !important;
                grid-row: span 1 !important;
                max-height: 220px !important;
              }
              .feed-card, .bili-video-card {
                min-width: 0 !important;
                width: 100% !important;
              }
              .feed-roll-btn {
                right: 6px !important;
              }
              .video-container-v1 {
                display: flex !important;
                flex-direction: column !important;
                padding: 0 8px !important;
                width: 100% !important;
              }
              .video-container-v1 .left-container {
                width: 100% !important;
              }
              .video-container-v1 .right-container {
                width: 100% !important;
                margin-left: 0 !important;
                margin-top: 12px !important;
              }
              #bilibili-player {
                width: 100% !important;
                max-width: 100% !important;
              }
            `;
          } else if (host.includes('douyin.com')) {
            css = `
              html, body {
                min-width: 0 !important;
                max-width: 100vw !important;
                overflow-x: hidden !important;
              }
              #douyin-navigation,
              [data-e2e="douyin-navigation"] {
                display: none !important;
                width: 0 !important;
              }
              #douyin-right-container,
              #douyin-header,
              main {
                margin-left: 0 !important;
                min-width: 0 !important;
                max-width: 100vw !important;
                width: 100% !important;
              }
              #douyin-header {
                padding: 0 8px !important;
              }
              #douyin-header a[href*="download"],
              #douyin-header a[href*="creator"],
              #douyin-header [data-e2e="download-client"] {
                display: none !important;
              }
            `;
          } else if (host.includes('youtube.com')) {
            css = `
              html, body {
                min-width: 0 !important;
                max-width: 100vw !important;
                overflow-x: hidden !important;
              }
              ytd-mini-guide-renderer {
                display: none !important;
              }
              ytd-app[mini-guide-visible] #page-manager,
              #page-manager {
                margin-left: 0 !important;
              }
              ytd-masthead #container {
                padding: 0 8px !important;
              }
              ytd-watch-flexy #columns {
                flex-direction: column !important;
              }
              ytd-watch-flexy #primary {
                min-width: 0 !important;
                width: 100% !important;
                max-width: 100% !important;
                padding: 0 6px !important;
                margin: 0 !important;
              }
              ytd-watch-flexy #secondary {
                width: 100% !important;
                max-width: 100% !important;
                padding: 0 6px !important;
              }
              ytd-rich-grid-renderer {
                --ytd-rich-grid-items-per-row: 2 !important;
              }
            `;
          } else {
            // Generic overflow protection for any custom site
            css = `
              html, body {
                min-width: 0 !important;
                max-width: 100vw !important;
                overflow-x: hidden !important;
              }
              html:not(.fv-generic-immerse) iframe[allowfullscreen] {
                max-width: 100vw !important;
              }
            `;
          }

          if (!css) return;
          let style = document.getElementById(styleId);
          if (!style) {
            style = document.createElement('style');
            style.id = styleId;
            (document.head || document.documentElement).appendChild(style);
          }
          if (style.textContent !== css) {
            style.textContent = css;
          }
          document.documentElement.classList.add('fv-compact-on');
          setTimeout(() => window.dispatchEvent(new Event('resize')), 60);
        })();
        """#
    }
}
