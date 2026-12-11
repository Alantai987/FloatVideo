import Carbon
import Cocoa
import WebKit

enum SnapPosition: String, CaseIterable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case center

    var label: String {
        switch self {
        case .topLeft: return "左上角 (⌘1)"
        case .topRight: return "右上角 (⌘2)"
        case .bottomLeft: return "左下角 (⌘3)"
        case .bottomRight: return "右下角 (⌘4)"
        case .center: return "屏幕居中 (⌘5)"
        }
    }

    var keyEquivalent: String {
        switch self {
        case .topLeft: return "1"
        case .topRight: return "2"
        case .bottomLeft: return "3"
        case .bottomRight: return "4"
        case .center: return "5"
        }
    }

    static let clockwiseCorners: [SnapPosition] = [.topRight, .bottomRight, .bottomLeft, .topLeft]
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    private let wakeNotificationName = Notification.Name("com.floatvideo.native.wake")

    private var settings = AppSettings.defaultSettings
    private var panel: FloatingPanel!
    private var rootView: NSView!
    private var webContainer: NSView!
    private var toolbarView: ToolbarView!
    private var webView: WKWebView!
    private var edgePill: EdgePillWindow!
    private var statusItem: NSStatusItem!
    private let hotKeyManager = HotKeyManager()
    private var authWindows: [NSPanel] = []

    private var isWindowVisible = true
    private var isQuitting = false
    private var clickThrough = false
    private var preClickThroughOpacity: Double = 1.0
    private var addressBarOpen = false
    private var isImmerseActive = false
    private var effectiveZoom: Double = 1.0
    private var activeHideShortcutLabel = "⌘⇧H"
    private var pendingTargetURL: URL?
    private var fallbackQueue: [URL] = []
    private var navTimeoutWorkItem: DispatchWorkItem?
    private var progressObservation: NSKeyValueObservation?
    private var retryCountForPendingURL = 0

    private var isProgrammaticResize = false
    private var programmaticResizeWorkItem: DispatchWorkItem?

    private var autoHideRevealed = false
    private var interactionLocked = false
    private var autoHideTimer: Timer?
    private var autoHideCollapseWorkItem: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance check (skip in smoke test)
        let isSmoke = ProcessInfo.processInfo.environment["FLOATVIDEO_SMOKE_TEST"] == "1"
        if !isSmoke, let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                DistributedNotificationCenter.default().postNotificationName(
                    wakeNotificationName,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
                NSApp.terminate(nil)
                return
            }
        }

        // Menu-bar accessory app: zero Dock icon, zero Space switching
        NSApp.setActivationPolicy(.accessory)

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalWake),
            name: wakeNotificationName,
            object: nil
        )

        settings = SettingsStore.shared.load()
        setupMainMenu()
        setupFloatingWindow()
        setupEdgePill()
        setupTray()
        let hotKeyStatus = registerGlobalShortcuts()

        let initialSite = allSites().first(where: { $0.id == settings.platform }) ?? Platform.bilibili.asSiteItem
        loadSite(initialSite)

        panel.orderFrontRegardless()
        updateAutoHideWatcher()
        syncToolbarUI()

        if isSmoke {
            runSmokeTest(hotKeyStatus: hotKeyStatus)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showFloatingWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        isQuitting = true
        autoHideTimer?.invalidate()
        hotKeyManager.unregisterAll()
        SettingsStore.shared.save(settings, immediate: true)
    }

    @objc private func handleExternalWake() {
        DispatchQueue.main.async { [weak self] in
            self?.showFloatingWindow()
        }
    }

    // MARK: - Window & WebView Setup
    private func setupFloatingWindow() {
        let rect = initialWindowRect()
        panel = FloatingPanel(contentRect: rect)
        panel.delegate = self
        panel.alphaValue = CGFloat(settings.opacity)
        panel.onCloseRequested = { [weak self] in
            self?.hideFloatingWindow()
        }

        rootView = NSView(frame: NSRect(origin: .zero, size: rect.size))
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor(red: 0.059, green: 0.067, blue: 0.082, alpha: 1.0).cgColor
        rootView.layer?.cornerRadius = 10
        rootView.layer?.masksToBounds = true
        panel.contentView = rootView

        // Configure WKWebView with persistent storage + native VideoToolbox hardware decoding
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.minimumFontSize = 0
        // Enable HTML5 fullscreen so NBA/live players' native fullscreen button works cleanly!
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Inject compact responsive CSS automatically at document end when enabled
        let userContent = WKUserContentController()
        if settings.compactWebLayout {
            let script = WKUserScript(
                source: PlatformHelper.compactLayoutJS(enabled: true),
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
            userContent.addUserScript(script)
        }
        config.userContentController = userContent

        webContainer = NSView(frame: .zero)
        webContainer.wantsLayer = true
        webContainer.layer?.masksToBounds = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent = PlatformHelper.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.pageZoom = 1.0
        webView.setValue(false, forKey: "drawsBackground")
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            DispatchQueue.main.async {
                self?.toolbarView.setLoadingProgress(wv.estimatedProgress)
            }
        }
        webContainer.addSubview(webView)

        toolbarView = ToolbarView(frame: .zero)
        bindToolbarCallbacks()

        // Add webContainer first, toolbarView second so toolbar overlays cleanly in auto-hide mode
        rootView.addSubview(webContainer)
        rootView.addSubview(toolbarView)
        layoutSubviews()
    }

    private func setupEdgePill() {
        edgePill = EdgePillWindow()
        edgePill.pillView.onLeftClick = { [weak self] in
            self?.showFloatingWindow()
        }
        edgePill.pillView.onRightClick = { [weak self] event in
            self?.showEdgePillMenu(with: event)
        }
    }

    private func bindToolbarCallbacks() {
        toolbarView.onSwitchSite = { [weak self] site in
            self?.loadSite(site)
        }
        toolbarView.onBack = { [weak self] in
            if self?.webView.canGoBack == true { self?.webView.goBack() }
        }
        toolbarView.onReload = { [weak self] in
            self?.webView.reload()
        }
        toolbarView.onToggleAddressBar = { [weak self] in
            guard let self = self else { return }
            self.addressBarOpen.toggle()
            if self.addressBarOpen && self.settings.autoHideTopBar {
                self.autoHideRevealed = true
            }
            self.layoutSubviews()
            self.syncToolbarUI()
        }
        toolbarView.onNavigateURL = { [weak self] raw in
            self?.navigateToInputURL(raw)
        }
        toolbarView.onToggleImmerse = { [weak self] in
            self?.toggleImmerseMode()
        }
        toolbarView.onToggleOrientation = { [weak self] in
            guard let self = self else { return }
            let next = (self.settings.orientation == "landscape") ? "portrait" : "landscape"
            self.applyOrientationSize(next)
        }
        toolbarView.onToggleAutoHide = { [weak self] enabled in
            self?.setAutoHideTopBar(enabled)
        }
        toolbarView.onOpacityChanged = { [weak self] val in
            self?.setWindowOpacity(val)
        }
        toolbarView.onCycleScaleTier = { [weak self] in
            self?.cycleScaleTierForCurrentPlatform()
        }
        toolbarView.onSelectScaleTier = { [weak self] tier in
            self?.setScaleForCurrentPlatform(tier.zoomFactor)
        }
        toolbarView.onStepZoom = { [weak self] delta in
            self?.stepZoom(delta)
        }
        toolbarView.onResetZoomStandard = { [weak self] in
            self?.setScaleForCurrentPlatform(DisplayScaleTier.standard.zoomFactor)
        }
        toolbarView.onHideWindow = { [weak self] in
            self?.hideFloatingWindow()
        }
        toolbarView.onInteractionLockChanged = { [weak self] locked in
            self?.interactionLocked = locked
            if locked && self?.settings.autoHideTopBar == true {
                self?.revealAutoHideToolbar()
            }
        }
        toolbarView.onCycleCorner = { [weak self] in
            self?.cycleSnapCorner()
        }
        toolbarView.onShowPositionMenu = { [weak self] event, anchorView in
            guard let self = self else { return }
            let menu = self.buildPositionMenu()
            NSMenu.popUpContextMenu(menu, with: event, for: anchorView)
        }
    }

    // MARK: - Geometry, Layout & Proportional Zoom
    private func initialWindowRect() -> NSRect {
        let size = (settings.orientation == "portrait") ? settings.portraitSize : settings.landscapeSize
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = settings.position?.x ?? Double(screenFrame.maxX - CGFloat(size.width) - 24)
        let y = settings.position?.y ?? Double(screenFrame.maxY - CGFloat(size.height) - 24)
        return clampRectToVisibleScreen(NSRect(x: x, y: y, width: size.width, height: size.height))
    }

    private func clampRectToVisibleScreen(_ rect: NSRect) -> NSRect {
        let matching = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let wa = matching?.visibleFrame else { return rect }
        let w = min(rect.width, wa.width)
        let h = min(rect.height, wa.height)
        let x = min(max(rect.origin.x, wa.minX), wa.maxX - w)
        let y = min(max(rect.origin.y, wa.minY), wa.maxY - h)
        return NSRect(x: round(x), y: round(y), width: round(w), height: round(h))
    }

    private func currentToolbarHeight() -> CGFloat {
        addressBarOpen ? (ToolbarView.baseHeight + ToolbarView.addressRowHeight) : ToolbarView.baseHeight
    }

    private func layoutSubviews() {
        guard rootView != nil, webContainer != nil, webView != nil, toolbarView != nil else { return }
        let w = rootView.bounds.width
        let h = rootView.bounds.height
        let barH = currentToolbarHeight()
        let webH: CGFloat

        if !settings.autoHideTopBar {
            toolbarView.isHidden = false
            toolbarView.alphaValue = 1.0
            toolbarView.frame = NSRect(x: 0, y: h - barH, width: w, height: barH)
            webH = max(1, h - barH)
        } else {
            webH = max(1, h)
            if autoHideRevealed || addressBarOpen || interactionLocked {
                toolbarView.isHidden = false
                toolbarView.alphaValue = 1.0
                toolbarView.frame = NSRect(x: 0, y: h - barH, width: w, height: barH)
            } else {
                toolbarView.isHidden = true
                toolbarView.alphaValue = 0.0
                toolbarView.frame = NSRect(x: 0, y: h, width: w, height: barH)
            }
        }

        webContainer.frame = NSRect(x: 0, y: 0, width: w, height: webH)
        applyPageZoom()
    }

    private func computeTargetZoom() -> Double {
        settings.scale(for: settings.platform)
    }

    // True optical proportional scaling via AppKit container bounds (avoids WebKit's 9pt CJK font floor)
    // Fixed per-platform display scale: enlarging window keeps font size & reveals more space (iPad feel)
    private func applyPageZoom() {
        guard webContainer != nil, webView != nil else { return }
        let target = computeTargetZoom()
        effectiveZoom = target
        let visibleW = max(1, webContainer.frame.width)
        let visibleH = max(1, webContainer.frame.height)
        let virtualW = round(visibleW / CGFloat(target))
        let virtualH = round(visibleH / CGFloat(target))

        webView.pageZoom = 1.0
        webContainer.setBoundsOrigin(.zero)
        webContainer.setBoundsSize(NSSize(width: virtualW, height: virtualH))
        webView.frame = NSRect(x: 0, y: 0, width: virtualW, height: virtualH)
    }

    private func setScaleForCurrentPlatform(_ scale: Double) {
        settings.setScale(scale, for: settings.platform)
        SettingsStore.shared.save(settings)
        applyPageZoom()
        syncToolbarUI()
    }

    private func cycleScaleTierForCurrentPlatform() {
        let cur = settings.scale(for: settings.platform)
        if let matched = DisplayScaleTier.matching(zoom: cur) {
            setScaleForCurrentPlatform(matched.next.zoomFactor)
        } else {
            // Jump to next larger preset tier, or wrap to compact
            let next = DisplayScaleTier.allCases.first(where: { $0.zoomFactor > cur + 0.01 }) ?? .compact
            setScaleForCurrentPlatform(next.zoomFactor)
        }
    }

    private func stepZoom(_ delta: Double) {
        let base = settings.scale(for: settings.platform)
        setScaleForCurrentPlatform(base + delta)
    }

    private func refreshCompactUserScript() {
        let uc = webView.configuration.userContentController
        uc.removeAllUserScripts()
        if settings.compactWebLayout {
            let script = WKUserScript(
                source: PlatformHelper.compactLayoutJS(enabled: true),
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
            uc.addUserScript(script)
        }
        webView.evaluateJavaScript(PlatformHelper.compactLayoutJS(enabled: settings.compactWebLayout), completionHandler: nil)
    }

    private func applyOrientationSize(_ nextOrientation: String) {
        let target = (nextOrientation == "portrait") ? "portrait" : "landscape"
        if settings.orientation != target {
            let cur = panel.frame
            if settings.orientation == "portrait" {
                settings.portraitSize = WindowSize(width: cur.width, height: cur.height)
            } else {
                settings.landscapeSize = WindowSize(width: cur.width, height: cur.height)
            }
        }
        settings.orientation = target
        let targetSize = (target == "portrait") ? settings.portraitSize : settings.landscapeSize
        // Anchor top-left corner nicely when resizing
        let cur = panel.frame
        let newY = cur.maxY - CGFloat(targetSize.height)
        let nextRect = clampRectToVisibleScreen(
            NSRect(x: cur.origin.x, y: newY, width: CGFloat(targetSize.width), height: CGFloat(targetSize.height))
        )

        isProgrammaticResize = true
        programmaticResizeWorkItem?.cancel()
        panel.setFrame(nextRect, display: true, animate: false)
        layoutSubviews()

        let work = DispatchWorkItem { [weak self] in
            self?.isProgrammaticResize = false
        }
        programmaticResizeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)

        SettingsStore.shared.save(settings)
        syncToolbarUI()
    }

    // MARK: - Auto-Hide Top Bar Watcher
    private func setAutoHideTopBar(_ enabled: Bool) {
        settings.autoHideTopBar = enabled
        autoHideRevealed = enabled
        SettingsStore.shared.save(settings)
        layoutSubviews()
        updateAutoHideWatcher()
        syncToolbarUI()
    }

    private func revealAutoHideToolbar() {
        autoHideCollapseWorkItem?.cancel()
        guard settings.autoHideTopBar, !autoHideRevealed else { return }
        autoHideRevealed = true
        let w = rootView.bounds.width
        let h = rootView.bounds.height
        let barH = currentToolbarHeight()
        toolbarView.isHidden = false
        toolbarView.frame = NSRect(x: 0, y: h, width: w, height: barH)
        toolbarView.alphaValue = 0.0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            toolbarView.animator().frame = NSRect(x: 0, y: h - barH, width: w, height: barH)
            toolbarView.animator().alphaValue = 1.0
        }
    }

    private func scheduleAutoHideCollapse() {
        if autoHideCollapseWorkItem != nil { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.autoHideCollapseWorkItem = nil
            guard self.settings.autoHideTopBar, !self.addressBarOpen, !self.interactionLocked else { return }
            let w = self.rootView.bounds.width
            let h = self.rootView.bounds.height
            let barH = self.currentToolbarHeight()
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.toolbarView.animator().frame = NSRect(x: 0, y: h, width: w, height: barH)
                self.toolbarView.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                guard let self = self else { return }
                if self.settings.autoHideTopBar && !self.addressBarOpen && !self.interactionLocked {
                    self.autoHideRevealed = false
                    self.toolbarView.isHidden = true
                }
            })
        }
        autoHideCollapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: item)
    }

    private func updateAutoHideWatcher() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        autoHideCollapseWorkItem?.cancel()
        autoHideCollapseWorkItem = nil

        guard settings.autoHideTopBar else {
            autoHideRevealed = false
            layoutSubviews()
            return
        }

        autoHideTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self, self.isWindowVisible, !self.clickThrough else { return }
            let mouse = NSEvent.mouseLocation // macOS global screen coords (bottom-up)
            let frame = self.panel.frame
            let barH = self.currentToolbarHeight()

            let inTopTrigger =
                mouse.x >= frame.minX &&
                mouse.x <= frame.maxX &&
                mouse.y >= frame.maxY - 14 &&
                mouse.y <= frame.maxY + 2

            let inKeepOpen =
                mouse.x >= frame.minX - 16 &&
                mouse.x <= frame.maxX + 16 &&
                mouse.y >= frame.maxY - barH - 14 &&
                mouse.y <= frame.maxY + 8

            if self.addressBarOpen || self.interactionLocked {
                self.revealAutoHideToolbar()
                return
            }

            if !self.autoHideRevealed && inTopTrigger {
                self.revealAutoHideToolbar()
            } else if self.autoHideRevealed && inKeepOpen {
                self.autoHideCollapseWorkItem?.cancel()
                self.autoHideCollapseWorkItem = nil
            } else if self.autoHideRevealed && !inKeepOpen {
                self.scheduleAutoHideCollapse()
            }
        }
    }

    // MARK: - Platform & Navigation
    private func scheduleFallbackTimeoutIfNeeded(for expectedURL: URL) {
        navTimeoutWorkItem?.cancel()
        navTimeoutWorkItem = nil
        guard !fallbackQueue.isEmpty else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.pendingTargetURL == expectedURL else { return }
            self.tryNextFallbackURL()
        }
        navTimeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: item)
    }

    @discardableResult
    private func tryNextFallbackURL() -> Bool {
        navTimeoutWorkItem?.cancel()
        navTimeoutWorkItem = nil
        guard !fallbackQueue.isEmpty else { return false }
        let next = fallbackQueue.removeFirst()
        pendingTargetURL = next
        retryCountForPendingURL = 0
        webView.stopLoading()
        webView.load(URLRequest(url: next, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12))
        scheduleFallbackTimeoutIfNeeded(for: next)
        return true
    }

    private func allSites() -> [SiteItem] {
        SiteItem.allItems(customSites: settings.customSites)
    }

    private func activeSiteItem() -> SiteItem {
        allSites().first(where: { $0.id == settings.platform }) ?? Platform.bilibili.asSiteItem
    }

    private func loadSite(_ site: SiteItem) {
        settings.platform = site.id
        isImmerseActive = false
        pendingTargetURL = site.url
        fallbackQueue = site.fallbackURLs
        retryCountForPendingURL = 0
        SettingsStore.shared.save(settings)
        applyPageZoom()
        webView.customUserAgent = PlatformHelper.userAgent(for: site)
        webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        webView.stopLoading()
        let req = URLRequest(url: site.url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 12)
        webView.load(req)
        scheduleFallbackTimeoutIfNeeded(for: site.url)
        syncToolbarUI()
    }

    private func navigateToInputURL(_ raw: String) {
        guard let url = PlatformHelper.normalizeInputURL(raw) else { return }
        if let detected = SiteItem.detect(from: url, customSites: settings.customSites) {
            settings.platform = detected.id
            webView.customUserAgent = PlatformHelper.userAgent(for: detected)
        } else {
            webView.customUserAgent = PlatformHelper.safariUserAgent
        }
        isImmerseActive = false
        addressBarOpen = false
        pendingTargetURL = url
        fallbackQueue = []
        navTimeoutWorkItem?.cancel()
        retryCountForPendingURL = 0
        layoutSubviews()
        webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        webView.stopLoading()
        webView.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20))
        syncToolbarUI()
    }

    private func toggleImmerseMode() {
        webView.evaluateJavaScript(PlatformHelper.immerseToggleJS) { [weak self] result, _ in
            guard let self = self else { return }
            self.isImmerseActive = (result as? Bool) ?? false
            self.syncToolbarUI()
        }
    }

    // MARK: - Hide / Show, Edge Pill, Click-Through & Opacity
    private func hideFloatingWindow() {
        guard isWindowVisible else { return }
        isWindowVisible = false
        // Pause & suspend media decoding immediately (drops CPU/audio to ~0% while hidden!)
        webView.evaluateJavaScript(PlatformHelper.pauseMediaJS, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        panel.orderOut(nil)
        showEdgePillIfEnabled()
        updateTrayAppearance()
    }

    private func showFloatingWindow() {
        edgePill.orderOut(nil)
        isWindowVisible = true
        panel.level = FloatingPanel.preferredFloatingLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        panel.orderFrontRegardless()
        updateTrayAppearance()
        syncToolbarUI()
    }

    private func toggleWindowVisibility() {
        if isWindowVisible {
            hideFloatingWindow()
        } else {
            showFloatingWindow()
        }
    }

    private func showEdgePillIfEnabled() {
        guard settings.showEdgePillWhenHidden else { return }
        let frame = panel.frame
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main ?? NSScreen.screens.first
        let wa = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let isLeft = frame.midX < wa.midX
        let pillW: CGFloat = 26
        let pillH: CGFloat = 68
        let x = isLeft ? wa.minX : (wa.maxX - pillW)
        let y = round(min(max(frame.midY - pillH / 2, wa.minY + 40), wa.maxY - pillH - 40))

        edgePill.pillView.isLeftSide = isLeft
        edgePill.pillView.updatePillStyle()
        edgePill.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        edgePill.level = FloatingPanel.preferredFloatingLevel
        edgePill.alphaValue = 1.0
        edgePill.setFrame(NSRect(x: x, y: y, width: pillW, height: pillH), display: true)
        edgePill.orderFrontRegardless()
        edgePill.displayIfNeeded()
    }

    private func showEdgePillMenu(with event: NSEvent) {
        let menu = NSMenu()
        let showItem = NSMenuItem(title: "呼出 FloatVideo 小窗 (\(activeHideShortcutLabel))", action: #selector(menuShowWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let hidePillItem = NSMenuItem(title: "仅隐藏到顶部菜单栏（隐藏此标签）", action: #selector(menuDisableEdgePill), keyEquivalent: "")
        hidePillItem.target = self
        menu.addItem(hidePillItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 FloatVideo", action: #selector(menuQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: edgePill.pillView)
    }

    private func setClickThrough(_ enabled: Bool) {
        guard enabled != clickThrough else { return }
        clickThrough = enabled
        if clickThrough {
            preClickThroughOpacity = settings.opacity
            panel.ignoresMouseEvents = true
            panel.alphaValue = 0.6
        } else {
            panel.ignoresMouseEvents = false
            panel.alphaValue = CGFloat(preClickThroughOpacity)
        }
        syncToolbarUI()
    }

    private func toggleClickThrough() {
        setClickThrough(!clickThrough)
    }

    private func setWindowOpacity(_ value: Double) {
        let clamped = (min(max(value, 0.4), 1.0) * 100).rounded() / 100
        settings.opacity = clamped
        preClickThroughOpacity = clamped
        if !clickThrough {
            panel.alphaValue = CGFloat(clamped)
        }
        SettingsStore.shared.save(settings)
    }

    private func resetWindowSizeOnly() {
        let targetSize: NSSize
        if settings.orientation == "portrait" {
            settings.portraitSize = WindowSize(width: 360, height: 640)
            targetSize = NSSize(width: 360, height: 640)
        } else {
            settings.landscapeSize = WindowSize(width: 480, height: 300)
            targetSize = NSSize(width: 480, height: 300)
        }
        let cur = panel.frame
        // Keep top-right or top-left edge anchored naturally based on which side the window sits on
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(cur) }) ?? NSScreen.main ?? NSScreen.screens.first
        let wa = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let newX = (cur.midX >= wa.midX) ? (cur.maxX - targetSize.width) : cur.minX
        let newY = (cur.midY >= wa.midY) ? (cur.maxY - targetSize.height) : cur.minY
        let nextRect = clampRectToVisibleScreen(NSRect(x: newX, y: newY, width: targetSize.width, height: targetSize.height))

        isProgrammaticResize = true
        programmaticResizeWorkItem?.cancel()
        panel.setFrame(nextRect, display: true, animate: true)
        layoutSubviews()
        let work = DispatchWorkItem { [weak self] in
            self?.isProgrammaticResize = false
        }
        programmaticResizeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)

        settings.position = WindowPosition(x: nextRect.origin.x, y: nextRect.origin.y)
        SettingsStore.shared.save(settings)
        syncToolbarUI()
    }

    private func resetWindowGeometry() {
        settings.landscapeSize = WindowSize(width: 480, height: 300)
        settings.portraitSize = WindowSize(width: 360, height: 640)
        settings.position = nil
        let rect = initialWindowRect()
        isProgrammaticResize = true
        panel.setFrame(rect, display: true)
        layoutSubviews()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.isProgrammaticResize = false
        }
        SettingsStore.shared.save(settings)
        syncToolbarUI()
    }

    private func originForSnapPosition(_ pos: SnapPosition, size: NSSize, in visibleFrame: NSRect) -> NSPoint {
        let margin: CGFloat = 16
        let leftX = visibleFrame.minX + margin
        let rightX = visibleFrame.maxX - size.width - margin
        let topY = visibleFrame.maxY - size.height - margin
        let bottomY = visibleFrame.minY + margin
        let centerX = visibleFrame.midX - size.width / 2
        let centerY = visibleFrame.midY - size.height / 2

        let pt: NSPoint
        switch pos {
        case .topLeft: pt = NSPoint(x: leftX, y: topY)
        case .topRight: pt = NSPoint(x: rightX, y: topY)
        case .bottomLeft: pt = NSPoint(x: leftX, y: bottomY)
        case .bottomRight: pt = NSPoint(x: rightX, y: bottomY)
        case .center: pt = NSPoint(x: centerX, y: centerY)
        }
        let clamped = clampRectToVisibleScreen(NSRect(origin: pt, size: size))
        return clamped.origin
    }

    private func currentClosestSnapPosition() -> SnapPosition? {
        let frame = panel.frame
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let wa = screen?.visibleFrame else { return nil }
        for pos in SnapPosition.allCases {
            let target = originForSnapPosition(pos, size: frame.size, in: wa)
            if hypot(frame.origin.x - target.x, frame.origin.y - target.y) <= 28 {
                return pos
            }
        }
        return nil
    }

    private func snapWindow(to pos: SnapPosition) {
        if !isWindowVisible {
            showFloatingWindow()
        }
        let frame = panel.frame
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let wa = screen?.visibleFrame else { return }
        let targetOrigin = originForSnapPosition(pos, size: frame.size, in: wa)
        let targetFrame = NSRect(origin: targetOrigin, size: frame.size)
        panel.setFrame(targetFrame, display: true, animate: true)
        settings.position = WindowPosition(x: targetOrigin.x, y: targetOrigin.y)
        SettingsStore.shared.save(settings)
    }

    private func cycleSnapCorner() {
        let corners = SnapPosition.clockwiseCorners
        if let cur = currentClosestSnapPosition(), let idx = corners.firstIndex(of: cur) {
            snapWindow(to: corners[(idx + 1) % corners.count])
        } else {
            snapWindow(to: .topRight)
        }
    }

    private func buildPositionMenu() -> NSMenu {
        let sub = NSMenu()
        let active = currentClosestSnapPosition()
        for pos in SnapPosition.allCases {
            let item = NSMenuItem(title: pos.label, action: #selector(menuSnapPosition(_:)), keyEquivalent: "")
            item.representedObject = pos.rawValue
            item.state = (active == pos) ? .on : .off
            item.target = self
            sub.addItem(item)
        }
        sub.addItem(.separator())
        let sizeHint = settings.orientation == "portrait" ? "360×640" : "480×300"
        let resetSizeItem = NSMenuItem(title: "恢复默认尺寸 (\(sizeHint))", action: #selector(menuResetSizeOnly), keyEquivalent: "")
        resetSizeItem.target = self
        sub.addItem(resetSizeItem)

        let resetAllItem = NSMenuItem(title: "重置尺寸与位置", action: #selector(menuResetGeometry), keyEquivalent: "")
        resetAllItem.target = self
        sub.addItem(resetAllItem)
        return sub
    }

    private func syncToolbarUI() {
        let sites = allSites()
        let active = activeSiteItem()
        toolbarView.update(
            sites: sites,
            activeSite: active,
            canGoBack: webView.canGoBack,
            addressBarOpen: addressBarOpen,
            currentURL: webView.url?.absoluteString ?? active.url.absoluteString,
            isPortrait: settings.orientation == "portrait",
            autoHide: settings.autoHideTopBar,
            opacity: clickThrough ? 0.6 : settings.opacity,
            isImmerse: isImmerseActive,
            effectiveZoom: effectiveZoom,
            hideShortcutLabel: activeHideShortcutLabel
        )
    }

    // MARK: - Tray (Menu Bar)
    private func setupTray() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        if let iconURL = Bundle.main.url(forResource: "trayTemplate", withExtension: "png"),
           let img = NSImage(contentsOf: iconURL) {
            img.isTemplate = true
            img.size = NSSize(width: 18, height: 18)
            button.image = img
        } else if let sym = NSImage(systemSymbolName: "pip.enter", accessibilityDescription: "FloatVideo") {
            sym.isTemplate = true
            button.image = sym
        }

        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        updateTrayAppearance()
    }

    private func updateTrayAppearance() {
        guard let button = statusItem?.button else { return }
        button.title = isWindowVisible ? "" : "·"
        button.toolTip = "FloatVideo — 悬浮视频小窗（左键菜单，右键快速隐/显，快捷键 \(activeHideShortcutLabel)）"
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            toggleWindowVisibility()
            return
        }
        let menu = buildTrayMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func buildTrayMenu() -> NSMenu {
        let menu = NSMenu()

        let visTitle = isWindowVisible
            ? "隐藏小窗 (⌥→ / \(activeHideShortcutLabel))"
            : "呼出小窗 (⌥← / \(activeHideShortcutLabel))  [已暂停隐藏]"
        let visItem = NSMenuItem(title: visTitle, action: #selector(menuToggleVisibility), keyEquivalent: "")
        visItem.target = self
        menu.addItem(visItem)

        let optArrowItem = NSMenuItem(
            title: "快捷键 ⌥→ 收起 / ⌥← 拉回",
            action: #selector(menuToggleOptionArrow),
            keyEquivalent: ""
        )
        optArrowItem.state = settings.optionArrowHideEnabled ? .on : .off
        optArrowItem.target = self
        menu.addItem(optArrowItem)

        let ctItem = NSMenuItem(
            title: clickThrough ? "关闭鼠标穿透 (⌘⇧X) ✓" : "开启鼠标穿透 (⌘⇧X)",
            action: #selector(menuToggleClickThrough),
            keyEquivalent: ""
        )
        ctItem.state = clickThrough ? .on : .off
        ctItem.target = self
        menu.addItem(ctItem)

        menu.addItem(.separator())

        // Platform & custom site submenu
        let platRoot = NSMenuItem(title: "切换平台", action: nil, keyEquivalent: "")
        let platSub = NSMenu()
        for site in allSites() {
            let item = NSMenuItem(title: site.label, action: #selector(menuSelectSite(_:)), keyEquivalent: "")
            item.representedObject = site.id
            item.state = (settings.platform == site.id) ? .on : .off
            item.target = self
            platSub.addItem(item)
        }
        platRoot.submenu = platSub
        menu.addItem(platRoot)

        // Custom sites manager submenu
        let customRoot = NSMenuItem(title: "自定义快捷站点", action: nil, keyEquivalent: "")
        let customSub = NSMenu()
        let addCurrentItem = NSMenuItem(title: "收藏当前网页为快捷按钮...", action: #selector(menuAddCurrentAsCustomSite), keyEquivalent: "")
        addCurrentItem.target = self
        customSub.addItem(addCurrentItem)
        if !settings.customSites.isEmpty {
            customSub.addItem(.separator())
            for cs in settings.customSites {
                let rm = NSMenuItem(title: "移除「\(cs.label)」", action: #selector(menuRemoveCustomSite(_:)), keyEquivalent: "")
                rm.representedObject = cs.id
                rm.target = self
                customSub.addItem(rm)
            }
        }
        customSub.addItem(.separator())
        let openCfg = NSMenuItem(title: "编辑配置文件 (JSON)", action: #selector(menuOpenSettingsFile), keyEquivalent: "")
        openCfg.target = self
        customSub.addItem(openCfg)
        customRoot.submenu = customSub
        menu.addItem(customRoot)

        let orientItem = NSMenuItem(
            title: settings.orientation == "landscape" ? "切换为竖屏小窗" : "切换为横屏小窗",
            action: #selector(menuToggleOrientation),
            keyEquivalent: ""
        )
        orientItem.target = self
        menu.addItem(orientItem)

        let posRoot = NSMenuItem(title: "固定位置", action: nil, keyEquivalent: "")
        posRoot.submenu = buildPositionMenu()
        menu.addItem(posRoot)

        let autoHideItem = NSMenuItem(title: "自动隐藏顶栏", action: #selector(menuToggleAutoHide), keyEquivalent: "")
        autoHideItem.state = settings.autoHideTopBar ? .on : .off
        autoHideItem.target = self
        menu.addItem(autoHideItem)

        let pillItem = NSMenuItem(title: "隐藏时显示贴边小标签", action: #selector(menuToggleEdgePill), keyEquivalent: "")
        pillItem.state = settings.showEdgePillWhenHidden ? .on : .off
        pillItem.target = self
        menu.addItem(pillItem)

        let immerseItem = NSMenuItem(title: isImmerseActive ? "退出沉浸满屏" : "沉浸满屏", action: #selector(menuToggleImmerse), keyEquivalent: "")
        immerseItem.target = self
        menu.addItem(immerseItem)

        let compactItem = NSMenuItem(title: "小屏精简排版（隐藏多余侧边栏）", action: #selector(menuToggleCompactLayout), keyEquivalent: "")
        compactItem.state = settings.compactWebLayout ? .on : .off
        compactItem.target = self
        menu.addItem(compactItem)

        // Display scale tier submenu (per-platform memory)
        let activeSite = activeSiteItem()
        let zoomPct = Int(round(effectiveZoom * 100))
        let matchedTier = DisplayScaleTier.matching(zoom: effectiveZoom)
        let zoomTitle = "\(activeSite.label)显示大小 (\(matchedTier?.label ?? "\(zoomPct)%"))"
        let zoomRoot = NSMenuItem(title: zoomTitle, action: nil, keyEquivalent: "")
        let zoomSub = NSMenu()
        for tier in DisplayScaleTier.allCases {
            let item = NSMenuItem(title: tier.fullLabel, action: #selector(menuSelectScaleTier(_:)), keyEquivalent: "")
            item.representedObject = tier.rawValue
            item.state = (matchedTier == tier) ? .on : .off
            item.target = self
            zoomSub.addItem(item)
        }
        zoomSub.addItem(.separator())
        let zoomInItem = NSMenuItem(title: "微调放大 +5% (⌘+)", action: #selector(menuZoomIn), keyEquivalent: "")
        zoomInItem.target = self
        zoomSub.addItem(zoomInItem)
        let zoomOutItem = NSMenuItem(title: "微调缩小 -5% (⌘-)", action: #selector(menuZoomOut), keyEquivalent: "")
        zoomOutItem.target = self
        zoomSub.addItem(zoomOutItem)
        zoomRoot.submenu = zoomSub
        menu.addItem(zoomRoot)

        menu.addItem(.separator())

        let resetSizeHint = settings.orientation == "portrait" ? "360×640" : "480×300"
        let resetSizeTray = NSMenuItem(title: "恢复默认尺寸 (\(resetSizeHint))", action: #selector(menuResetSizeOnly), keyEquivalent: "")
        resetSizeTray.target = self
        menu.addItem(resetSizeTray)

        let resetItem = NSMenuItem(title: "重置窗口尺寸与位置", action: #selector(menuResetGeometry), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 FloatVideo", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - Main Application Menu (Cmd+W/H/R/[/+/-/0/C/V/Q)
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "FloatVideo")
        appMenu.addItem(withTitle: "隐藏小窗", action: #selector(menuHideWindow), keyEquivalent: "h")
        appMenu.addItem(withTitle: "隐藏小窗 (关闭窗口)", action: #selector(menuHideWindow), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 FloatVideo", action: #selector(menuQuit), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "刷新页面", action: #selector(menuReload), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "后退", action: #selector(menuBack), keyEquivalent: "[")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "放大画面", action: #selector(menuZoomIn), keyEquivalent: "=")
        viewMenu.addItem(withTitle: "缩小画面", action: #selector(menuZoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "恢复标准大小 (65%)", action: #selector(menuResetZoomStandard), keyEquivalent: "0")
        let resetWinSizeItem = NSMenuItem(title: "恢复默认窗口尺寸", action: #selector(menuResetSizeOnly), keyEquivalent: "0")
        resetWinSizeItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(resetWinSizeItem)
        viewMenu.addItem(.separator())
        for pos in SnapPosition.allCases {
            let item = NSMenuItem(title: "停靠：\(pos.label)", action: #selector(menuSnapPosition(_:)), keyEquivalent: pos.keyEquivalent)
            item.representedObject = pos.rawValue
            item.target = self
            viewMenu.addItem(item)
        }
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Global Carbon HotKeys
    private func applyOptionArrowHotKeys() -> (okHideArrow: Bool, okShowArrow: Bool) {
        hotKeyManager.unregister(id: 3)
        hotKeyManager.unregister(id: 4)
        guard settings.optionArrowHideEnabled else {
            return (false, false)
        }
        let okHideArrow = hotKeyManager.register(
            id: 3,
            keyCode: UInt32(kVK_RightArrow),
            modifiers: UInt32(optionKey)
        ) { [weak self] in
            self?.hideFloatingWindow()
        }
        let okShowArrow = hotKeyManager.register(
            id: 4,
            keyCode: UInt32(kVK_LeftArrow),
            modifiers: UInt32(optionKey)
        ) { [weak self] in
            self?.showFloatingWindow()
        }
        return (okHideArrow, okShowArrow)
    }

    private func registerGlobalShortcuts() -> (okHide: Bool, okClickThrough: Bool, okOptRight: Bool, okOptLeft: Bool, label: String) {
        var okHide = hotKeyManager.register(
            id: 1,
            keyCode: UInt32(kVK_ANSI_H),
            modifiers: UInt32(cmdKey | shiftKey)
        ) { [weak self] in
            self?.toggleWindowVisibility()
        }
        if okHide {
            activeHideShortcutLabel = "⌘⇧H"
        } else {
            okHide = hotKeyManager.register(
                id: 1,
                keyCode: UInt32(kVK_ANSI_H),
                modifiers: UInt32(optionKey | shiftKey)
            ) { [weak self] in
                self?.toggleWindowVisibility()
            }
            if okHide { activeHideShortcutLabel = "⌥⇧H" }
        }

        let okClickThrough = hotKeyManager.register(
            id: 2,
            keyCode: UInt32(kVK_ANSI_X),
            modifiers: UInt32(cmdKey | shiftKey)
        ) { [weak self] in
            self?.toggleClickThrough()
        }

        let arrowStatus = applyOptionArrowHotKeys()
        updateTrayAppearance()
        return (okHide, okClickThrough, arrowStatus.okHideArrow, arrowStatus.okShowArrow, activeHideShortcutLabel)
    }

    // MARK: - Menu Selectors
    @objc private func menuToggleVisibility() { toggleWindowVisibility() }
    @objc private func menuToggleOptionArrow() {
        settings.optionArrowHideEnabled.toggle()
        SettingsStore.shared.save(settings)
        _ = applyOptionArrowHotKeys()
    }
    @objc private func menuHideWindow() { hideFloatingWindow() }
    @objc private func menuShowWindow() { showFloatingWindow() }
    @objc private func menuToggleClickThrough() { toggleClickThrough() }
    @objc private func menuToggleOrientation() {
        applyOrientationSize(settings.orientation == "landscape" ? "portrait" : "landscape")
    }
    @objc private func menuSnapPosition(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let pos = SnapPosition(rawValue: raw) else { return }
        snapWindow(to: pos)
    }
    @objc private func menuToggleAutoHide() { setAutoHideTopBar(!settings.autoHideTopBar) }
    @objc private func menuToggleEdgePill() {
        settings.showEdgePillWhenHidden.toggle()
        SettingsStore.shared.save(settings)
        if !isWindowVisible {
            if settings.showEdgePillWhenHidden { showEdgePillIfEnabled() } else { edgePill.orderOut(nil) }
        }
    }
    @objc private func menuDisableEdgePill() {
        settings.showEdgePillWhenHidden = false
        SettingsStore.shared.save(settings)
        edgePill.orderOut(nil)
    }
    @objc private func menuToggleImmerse() { toggleImmerseMode() }
    @objc private func menuSelectSite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let site = allSites().first(where: { $0.id == id }) else { return }
        showFloatingWindow()
        loadSite(site)
    }
    @objc private func menuAddCurrentAsCustomSite() {
        guard let url = webView.url, url.scheme == "http" || url.scheme == "https" else { return }
        let alert = NSAlert()
        alert.messageText = "收藏当前网页为顶栏快捷按钮"
        alert.informativeText = "网址：\(url.absoluteString)"
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")

        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 280, height: 54))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8

        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        let hostPrefix = (url.host ?? "Site")
            .replacingOccurrences(of: "www.", with: "")
            .split(separator: ".").first.map(String.init) ?? "Site"
        nameField.stringValue = String(hostPrefix.prefix(4))
        nameField.placeholderString = "按钮短名（建议 2–4 字，如 Twitch / 虎牙）"
        stack.addArrangedSubview(nameField)

        let ipadCheck = NSButton(checkboxWithTitle: "启用 iPad 原生硬件 HLS 模式（适合直播站）", target: nil, action: nil)
        ipadCheck.state = .off
        stack.addArrangedSubview(ipadCheck)
        alert.accessoryView = stack

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }
        let label = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        let slug = "custom-\(Int(Date().timeIntervalSince1970))"
        let palette = ["#FF9500", "#A855F7", "#22C55E", "#38BDF8"]
        let color = palette[settings.customSites.count % palette.count]
        let site = CustomSite(
            id: slug,
            label: label,
            shortLabel: String(label.prefix(4)),
            url: url.absoluteString,
            fallbackURLs: [],
            colorHex: color,
            preferIPadUA: ipadCheck.state == .on
        )
        settings.customSites.append(site)
        settings.platform = slug
        SettingsStore.shared.save(settings, immediate: true)
        syncToolbarUI()
    }
    @objc private func menuRemoveCustomSite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.customSites.removeAll { $0.id == id }
        if settings.platform == id {
            settings.platform = Platform.bilibili.rawValue
            loadSite(Platform.bilibili.asSiteItem)
        } else {
            SettingsStore.shared.save(settings, immediate: true)
            syncToolbarUI()
        }
    }
    @objc private func menuOpenSettingsFile() {
        SettingsStore.shared.save(settings, immediate: true)
        NSWorkspace.shared.open(SettingsStore.shared.fileURL)
    }
    @objc private func menuToggleCompactLayout() {
        settings.compactWebLayout.toggle()
        SettingsStore.shared.save(settings)
        refreshCompactUserScript()
    }
    @objc private func menuSelectScaleTier(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let tier = DisplayScaleTier(rawValue: raw) else { return }
        setScaleForCurrentPlatform(tier.zoomFactor)
    }
    @objc private func menuResetZoomStandard() {
        setScaleForCurrentPlatform(DisplayScaleTier.standard.zoomFactor)
    }
    @objc private func menuZoomIn() { stepZoom(0.05) }
    @objc private func menuZoomOut() { stepZoom(-0.05) }
    @objc private func menuReload() { webView.reload() }
    @objc private func menuBack() { if webView.canGoBack { webView.goBack() } }
    @objc private func menuResetSizeOnly() {
        showFloatingWindow()
        resetWindowSizeOnly()
    }
    @objc private func menuResetGeometry() {
        setClickThrough(false)
        showFloatingWindow()
        resetWindowGeometry()
    }
    @objc private func menuQuit() {
        isQuitting = true
        NSApp.terminate(nil)
    }

    // MARK: - NSWindowDelegate
    func windowDidResize(_ notification: Notification) {
        guard (notification.object as? NSWindow) == panel else { return }
        layoutSubviews()
        if !isProgrammaticResize {
            let s = panel.frame.size
            if settings.orientation == "portrait" {
                settings.portraitSize = WindowSize(width: s.width, height: s.height)
            } else {
                settings.landscapeSize = WindowSize(width: s.width, height: s.height)
            }
            SettingsStore.shared.save(settings)
        }
        syncToolbarUI()
    }

    func windowDidMove(_ notification: Notification) {
        guard (notification.object as? NSWindow) == panel else { return }
        settings.position = WindowPosition(x: panel.frame.origin.x, y: panel.frame.origin.y)
        SettingsStore.shared.save(settings)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender == panel && !isQuitting {
            hideFloatingWindow()
            return false
        }
        return true
    }

    // MARK: - WKNavigationDelegate & WKUIDelegate
    // Block non-web custom URL schemes (e.g. Douyin probing bitbrowser://, douyin://, bilibili://)
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        let allowedSchemes: Set<String> = ["http", "https", "about", "blob", "data"]
        if allowedSchemes.contains(scheme) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        isImmerseActive = false
        navTimeoutWorkItem?.cancel()
        navTimeoutWorkItem = nil
        retryCountForPendingURL = 0
        applyPageZoom()
        if let detected = SiteItem.detect(from: webView.url, customSites: settings.customSites) {
            settings.platform = detected.id
            SettingsStore.shared.save(settings)
        }
        if settings.compactWebLayout {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, self.settings.compactWebLayout else { return }
                self.webView.evaluateJavaScript(PlatformHelper.compactLayoutJS(enabled: true), completionHandler: nil)
            }
        }
        syncToolbarUI()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyPageZoom()
        if settings.compactWebLayout {
            webView.evaluateJavaScript(PlatformHelper.compactLayoutJS(enabled: true), completionHandler: nil)
        }
        syncToolbarUI()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        // Ignore benign cancellations & policy redirects
        if nsErr.code == NSURLErrorCancelled || (nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102) {
            return
        }
        if tryNextFallbackURL() {
            return
        }
        if let target = pendingTargetURL, retryCountForPendingURL < 1 {
            retryCountForPendingURL += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self = self, self.pendingTargetURL == target else { return }
                self.webView.stopLoading()
                self.webView.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
            }
            return
        }
        let targetStr = pendingTargetURL?.absoluteString ?? ""
        let safeMsg = nsErr.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#0f1115;color:#e5e7eb;font-family:-apple-system,sans-serif;text-align:center;}
        .card{max-width:460px;padding:20px 24px;border-radius:12px;background:#181b22;border:1px solid rgba(255,255,255,.1);}
        h3{margin:0 0 8px;font-size:16px;}
        p{margin:0 0 14px;font-size:13px;color:#9ca3af;word-break:break-all;}
        a{display:inline-block;padding:7px 16px;border-radius:8px;background:#6366f1;color:#fff;text-decoration:none;font-size:13px;}
        </style></head><body><div class="card"><h3>页面加载失败</h3><p>\(targetStr)<br/>\(safeMsg)</p><a href="\(targetStr)">重新加载</a></div></body></html>
        """
        webView.loadHTMLString(html, baseURL: pendingTargetURL)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let fallback = pendingTargetURL ?? activeSiteItem().url
        webView.load(URLRequest(url: fallback))
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }

    // Intercept target="_blank" (Bilibili video cards etc.) to open in-place; allow auth popups
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let targetURL = navigationAction.request.url
        if PlatformHelper.isAuthPopup(url: targetURL) {
            let authPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 620),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            authPanel.title = "账号登录"
            authPanel.level = FloatingPanel.preferredFloatingLevel
            authPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            authPanel.center()
            let authWebView = WKWebView(frame: authPanel.contentView!.bounds, configuration: configuration)
            authWebView.autoresizingMask = [.width, .height]
            authWebView.customUserAgent = PlatformHelper.safariUserAgent
            authPanel.contentView?.addSubview(authWebView)
            authPanel.makeKeyAndOrderFront(nil)
            authWindows.append(authPanel)
            return authWebView
        }

        if let url = targetURL, url.scheme == "http" || url.scheme == "https" {
            pendingTargetURL = url
            retryCountForPendingURL = 0
            // Preserve original Referer header for sites that validate referer on video links
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - Automated Smoke Self-Test
    private func runSmokeTest(hotKeyStatus: (okHide: Bool, okClickThrough: Bool, okOptRight: Bool, okOptLeft: Bool, label: String)) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self else { return }
            self.webView.evaluateJavaScript(
                "JSON.stringify({innerWidth: window.innerWidth, innerHeight: window.innerHeight, scrollWidth: document.documentElement.scrollWidth})"
            ) { vpVal, _ in
                let bilibiliURL = self.webView.url?.absoluteString ?? ""
                let bilibiliZoom = self.effectiveZoom

                // Test orientation toggle & restore
                self.applyOrientationSize("portrait")
                let portraitSize = self.panel.frame.size
                self.applyOrientationSize("landscape")
                let landscapeSize = self.panel.frame.size

                // Test click-through opacity
                self.setClickThrough(true)
                let ctOnAlpha = Double(self.panel.alphaValue)
                self.setClickThrough(false)
                let ctOffAlpha = Double(self.panel.alphaValue)

                // Test hide -> edge pill -> show
                self.hideFloatingWindow()
                let hiddenPanelVisible = self.panel.isVisible
                let pillVisibleWhenHidden = self.edgePill.isVisible
                self.showFloatingWindow()
                let restoredPanelVisible = self.panel.isVisible
                let pillHiddenOnRestore = !self.edgePill.isVisible

                let report: [String: Any] = [
                    "engine": "native-swift-wkwebview",
                    "hotKeyHide": hotKeyStatus.okHide,
                    "hotKeyClickThrough": hotKeyStatus.okClickThrough,
                    "hotKeyOptionRightHide": hotKeyStatus.okOptRight,
                    "hotKeyOptionLeftShow": hotKeyStatus.okOptLeft,
                    "hideShortcut": hotKeyStatus.label,
                    "levelFloatingBelowOSD": self.panel.level == FloatingPanel.preferredFloatingLevel,
                    "bilibiliURL": bilibiliURL,
                    "bilibiliZoom": (bilibiliZoom * 1000).rounded() / 1000,
                    "bilibiliViewportRaw": vpVal as? String ?? "",
                    "landscapeSize": [Int(landscapeSize.width), Int(landscapeSize.height)],
                    "portraitSize": [Int(portraitSize.width), Int(portraitSize.height)],
                    "clickThroughOnOpacity": (ctOnAlpha * 100).rounded() / 100,
                    "clickThroughOffOpacity": (ctOffAlpha * 100).rounded() / 100,
                    "hiddenPanelVisible": hiddenPanelVisible,
                    "pillVisibleWhenHidden": pillVisibleWhenHidden,
                    "restoredPanelVisible": restoredPanelVisible,
                    "pillHiddenOnRestore": pillHiddenOnRestore,
                ]
                if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]),
                   let json = String(data: data, encoding: .utf8) {
                    print("NATIVE_SMOKE_TEST_REPORT=\(json)")
                    fflush(stdout)
                }
                self.isQuitting = true
                NSApp.terminate(nil)
            }
        }
    }
}
