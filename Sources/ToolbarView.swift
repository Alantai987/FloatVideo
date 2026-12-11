import Cocoa

final class PillControlButton: NSButton {
    var dotColor: NSColor?
    var isActivePill: Bool = false {
        didSet { updateAppearance() }
    }
    var isDangerHover: Bool = false
    var isAccentBorder: Bool = false {
        didSet { updateAppearance() }
    }

    private var isHovered: Bool = false {
        didSet { updateAppearance() }
    }
    private var trackingAreaRef: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.borderWidth = 1
        font = NSFont.systemFont(ofSize: 11, weight: .medium)
        alignment = .center
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func updateAppearance() {
        if isActivePill {
            layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.16).cgColor
            layer?.borderColor = NSColor(white: 1.0, alpha: 0.18).cgColor
            contentTintColor = .white
        } else if isHovered && isDangerHover {
            layer?.backgroundColor = NSColor(red: 1.0, green: 0.37, blue: 0.34, alpha: 0.28).cgColor
            layer?.borderColor = NSColor(red: 1.0, green: 0.37, blue: 0.34, alpha: 0.5).cgColor
            contentTintColor = NSColor(red: 1.0, green: 0.72, blue: 0.70, alpha: 1.0)
        } else if isHovered {
            layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
            layer?.borderColor = NSColor(white: 1.0, alpha: 0.14).cgColor
            contentTintColor = .white
        } else {
            layer?.backgroundColor = isAccentBorder
                ? NSColor(white: 1.0, alpha: 0.06).cgColor
                : NSColor.clear.cgColor
            layer?.borderColor = isAccentBorder
                ? NSColor(red: 0.506, green: 0.549, blue: 0.973, alpha: 0.45).cgColor
                : NSColor.clear.cgColor
            contentTintColor = isAccentBorder
                ? NSColor(red: 0.78, green: 0.82, blue: 1.0, alpha: 1.0)
                : NSColor(white: 1.0, alpha: 0.76)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let dot = dotColor {
            let d: CGFloat = 5.0
            let dotRect = NSRect(x: 5.5, y: (bounds.height - d) / 2, width: d, height: d)
            dot.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }
}

final class DragGripView: NSView {
    var onDoubleClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        toolTip = "按住拖拽位置｜双击顺时针切四角｜右键选固定位置"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 1.0, alpha: 0.42).setFill()
        let d: CGFloat = 2.2
        let cols: [CGFloat] = [3.5, 7.5]
        let rows: [CGFloat] = [6.5, 11.0, 15.5]
        for x in cols {
            for y in rows {
                NSBezierPath(ovalIn: NSRect(x: x, y: y, width: d, height: d)).fill()
            }
        }
    }
}

final class ToolbarView: NSView, NSTextFieldDelegate {
    static let baseHeight: CGFloat = 32
    static let addressRowHeight: CGFloat = 34

    var onSwitchSite: ((SiteItem) -> Void)?
    var onBack: (() -> Void)?
    var onReload: (() -> Void)?
    var onToggleAddressBar: (() -> Void)?
    var onNavigateURL: ((String) -> Void)?
    var onToggleImmerse: (() -> Void)?
    var onToggleOrientation: (() -> Void)?
    var onToggleAutoHide: ((Bool) -> Void)?
    var onOpacityChanged: ((Double) -> Void)?
    var onCycleScaleTier: (() -> Void)?
    var onSelectScaleTier: ((DisplayScaleTier) -> Void)?
    var onStepZoom: ((Double) -> Void)?
    var onResetZoomStandard: (() -> Void)?
    var onHideWindow: (() -> Void)?
    var onInteractionLockChanged: ((Bool) -> Void)?
    var onCycleCorner: (() -> Void)?
    var onShowPositionMenu: ((NSEvent, NSView) -> Void)?

    private let topRow = NSView()
    private let addressRow = NSView()
    private let bottomBorder = NSView()
    private let progressBar = NSView()
    private var loadingProgress: Double = 0.0

    private var sites: [SiteItem] = []
    private var siteButtons: [PillControlButton] = []
    private let dragGrip = DragGripView()
    private let backBtn = PillControlButton()
    private let reloadBtn = PillControlButton()
    private let urlBtn = PillControlButton()
    private let zoomPill = PillControlButton()
    private let immerseBtn = PillControlButton()
    private let orientBtn = PillControlButton()
    private let autoHideCheck = NSButton(checkboxWithTitle: "隐栏", target: nil, action: nil)
    private let opacitySlider = NSSlider(value: 1.0, minValue: 0.4, maxValue: 1.0, target: nil, action: nil)
    private let hideBtn = PillControlButton()

    private let urlField = NSTextField()
    private let goBtn = PillControlButton()
    private let zoomOutBtn = PillControlButton()
    private let zoomAutoBtn = PillControlButton()
    private let zoomInBtn = PillControlButton()
    private let closeUrlBtn = PillControlButton()

    private var isAddressBarVisible = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        // Opaque-leaning dark chrome with zero backdrop-filter GPU blur overhead
        layer?.backgroundColor = NSColor(red: 0.082, green: 0.090, blue: 0.114, alpha: 0.96).cgColor
        setupSubviews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func styleTitle(_ text: String, color: NSColor, size: CGFloat = 11, weight: NSFont.Weight = .medium) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: size, weight: weight),
        ])
    }

    private func makeSymbolImage(_ name: String, pointSize: CGFloat = 11.5) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }

    private func setupSubviews() {
        addSubview(topRow)
        addSubview(addressRow)
        addSubview(bottomBorder)
        addSubview(progressBar)
        bottomBorder.wantsLayer = true
        bottomBorder.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.10).cgColor
        progressBar.wantsLayer = true
        progressBar.layer?.backgroundColor = NSColor(red: 0.506, green: 0.549, blue: 0.973, alpha: 0.95).cgColor
        progressBar.isHidden = true

        dragGrip.onDoubleClick = { [weak self] in
            self?.onCycleCorner?()
        }
        dragGrip.onRightClick = { [weak self] event in
            guard let self = self else { return }
            self.onShowPositionMenu?(event, self.dragGrip)
        }
        topRow.addSubview(dragGrip)

        backBtn.image = makeSymbolImage("chevron.left")
        backBtn.toolTip = "后退 (⌘[)"
        backBtn.target = self
        backBtn.action = #selector(backClicked)
        topRow.addSubview(backBtn)

        reloadBtn.image = makeSymbolImage("arrow.clockwise", pointSize: 11)
        reloadBtn.toolTip = "刷新 (⌘R)"
        reloadBtn.target = self
        reloadBtn.action = #selector(reloadClicked)
        topRow.addSubview(reloadBtn)

        urlBtn.image = makeSymbolImage("link", pointSize: 11)
        urlBtn.toolTip = "展开 / 收起迷你地址栏与缩放微调"
        urlBtn.target = self
        urlBtn.action = #selector(urlToggleClicked)
        topRow.addSubview(urlBtn)

        zoomPill.isAccentBorder = true
        zoomPill.attributedTitle = styleTitle("标准", color: NSColor(red: 0.78, green: 0.82, blue: 1.0, alpha: 1.0), size: 10)
        zoomPill.toolTip = "点击切换字号档位：紧凑 / 标准 / 大字 / 超大（⌘+ / ⌘- 微调）"
        zoomPill.target = self
        zoomPill.action = #selector(zoomPillClicked)
        topRow.addSubview(zoomPill)

        immerseBtn.image = makeSymbolImage("arrow.up.left.and.arrow.down.right", pointSize: 10.5)
        immerseBtn.toolTip = "沉浸满屏（保留 B站弹幕 / YouTube字幕）"
        immerseBtn.target = self
        immerseBtn.action = #selector(immerseClicked)
        topRow.addSubview(immerseBtn)

        orientBtn.image = makeSymbolImage("rectangle", pointSize: 11.5)
        orientBtn.toolTip = "横竖屏切换"
        orientBtn.target = self
        orientBtn.action = #selector(orientClicked)
        topRow.addSubview(orientBtn)

        autoHideCheck.controlSize = .mini
        autoHideCheck.attributedTitle = styleTitle("隐栏", color: NSColor(white: 1.0, alpha: 0.78), size: 10.5)
        autoHideCheck.toolTip = "勾选自动隐藏顶栏（鼠标移到顶边滑出）"
        autoHideCheck.target = self
        autoHideCheck.action = #selector(autoHideToggled)
        topRow.addSubview(autoHideCheck)

        opacitySlider.controlSize = .mini
        opacitySlider.isContinuous = true
        opacitySlider.toolTip = "窗口透明度 (40% - 100%)"
        opacitySlider.target = self
        opacitySlider.action = #selector(opacityChanged)
        topRow.addSubview(opacitySlider)

        hideBtn.isDangerHover = true
        hideBtn.image = makeSymbolImage("eye.slash", pointSize: 10.5)
        hideBtn.imagePosition = .imageLeading
        hideBtn.attributedTitle = styleTitle("隐藏", color: NSColor(white: 1.0, alpha: 0.90), size: 10.5)
        hideBtn.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        hideBtn.layer?.borderColor = NSColor(white: 1.0, alpha: 0.14).cgColor
        hideBtn.toolTip = "隐藏到屏幕边缘小标签（自动暂停静音，快捷键 ⌘⇧H / ⌘W）"
        hideBtn.target = self
        hideBtn.action = #selector(hideClicked)
        topRow.addSubview(hideBtn)

        // Row 2: Mini address bar + zoom fine-tune
        addressRow.isHidden = true
        urlField.placeholderString = "粘贴任意 B站 / YouTube / 抖音 链接，回车跳转..."
        urlField.font = NSFont.systemFont(ofSize: 11.5)
        urlField.textColor = .white
        urlField.backgroundColor = NSColor(white: 0.0, alpha: 0.40)
        urlField.isBezeled = true
        urlField.bezelStyle = .roundedBezel
        urlField.focusRingType = .none
        urlField.delegate = self
        addressRow.addSubview(urlField)

        goBtn.attributedTitle = styleTitle("前往", color: .white, size: 11)
        goBtn.layer?.backgroundColor = NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 1.0).cgColor
        goBtn.target = self
        goBtn.action = #selector(goClicked)
        addressRow.addSubview(goBtn)

        zoomOutBtn.attributedTitle = styleTitle("−", color: .white, size: 12)
        zoomOutBtn.isAccentBorder = true
        zoomOutBtn.toolTip = "缩小网页内容 (⌘-)"
        zoomOutBtn.target = self
        zoomOutBtn.action = #selector(zoomOutClicked)
        addressRow.addSubview(zoomOutBtn)

        zoomAutoBtn.attributedTitle = styleTitle("标准", color: NSColor(red: 0.85, green: 0.88, blue: 1.0, alpha: 1.0), size: 10.5)
        zoomAutoBtn.isAccentBorder = true
        zoomAutoBtn.toolTip = "点击循环切换 紧凑 / 标准 / 大字 / 超大（⌘0 恢复标准）"
        zoomAutoBtn.target = self
        zoomAutoBtn.action = #selector(zoomAutoClicked)
        addressRow.addSubview(zoomAutoBtn)

        zoomInBtn.attributedTitle = styleTitle("+", color: .white, size: 12)
        zoomInBtn.isAccentBorder = true
        zoomInBtn.toolTip = "放大网页内容 (⌘+)"
        zoomInBtn.target = self
        zoomInBtn.action = #selector(zoomInClicked)
        addressRow.addSubview(zoomInBtn)

        closeUrlBtn.image = makeSymbolImage("xmark", pointSize: 10)
        closeUrlBtn.toolTip = "收起地址栏 (Esc)"
        closeUrlBtn.target = self
        closeUrlBtn.action = #selector(urlToggleClicked)
        addressRow.addSubview(closeUrlBtn)
    }

    override func layout() {
        super.layout()
        let w = bounds.width

        bottomBorder.frame = NSRect(x: 0, y: 0, width: w, height: 1)
        let showProg = loadingProgress > 0.01 && loadingProgress < 0.99
        progressBar.isHidden = !showProg
        if showProg {
            progressBar.frame = NSRect(x: 0, y: 0, width: max(8, w * CGFloat(loadingProgress)), height: 2)
        }

        let topY = isAddressBarVisible ? ToolbarView.addressRowHeight : 0
        topRow.frame = NSRect(x: 0, y: topY, width: w, height: ToolbarView.baseHeight)
        addressRow.frame = NSRect(x: 0, y: 1, width: w, height: ToolbarView.addressRowHeight - 1)
        addressRow.isHidden = !isAddressBarVisible

        let compact = w < 460
        let wide = w >= 590

        // Left group: drag grip + 4 platforms + nav
        var lx: CGFloat = 4
        let btnH: CGFloat = 22
        let by: CGFloat = (ToolbarView.baseHeight - btnH) / 2

        let gripW: CGFloat = 13
        dragGrip.frame = NSRect(x: lx, y: by, width: gripW, height: btnH)
        lx += gripW + 2

        let maxVisibleSites = compact ? min(sites.count, 4) : min(sites.count, 5)
        for (idx, btn) in siteButtons.enumerated() {
            if idx >= maxVisibleSites {
                btn.isHidden = true
                continue
            }
            btn.isHidden = false
            let site = sites[idx]
            let text = (site.id == "youtube" && wide) ? site.label : site.shortLabel
            let pad = compact ? "  " : "   "
            btn.attributedTitle = styleTitle(
                pad + text,
                color: btn.isActivePill ? .white : NSColor(white: 1.0, alpha: 0.78),
                size: compact ? 10 : 10.5
            )
            let bw: CGFloat
            if site.id == "youtube" && wide {
                bw = 68
            } else if site.id == "youtube" {
                bw = compact ? 31 : 34
            } else if site.shortLabel.count >= 3 {
                bw = compact ? 37 : 41
            } else {
                bw = compact ? 33 : 36
            }
            btn.frame = NSRect(x: lx, y: by, width: bw, height: btnH)
            lx += bw + 1.5
        }

        lx += 3
        let iconW: CGFloat = compact ? 18 : 20
        backBtn.frame = NSRect(x: lx, y: by, width: iconW, height: btnH)
        lx += iconW + 1
        reloadBtn.frame = NSRect(x: lx, y: by, width: iconW, height: btnH)
        lx += iconW + 1
        urlBtn.frame = NSRect(x: lx, y: by, width: iconW, height: btnH)

        // Right group laid out from right to left (guarantees zero clipping on hide/controls!)
        var rx: CGFloat = w - 5

        let hideW: CGFloat = compact ? 22 : 44
        hideBtn.imagePosition = compact ? .imageOnly : .imageLeading
        hideBtn.frame = NSRect(x: rx - hideW, y: by, width: hideW, height: btnH)
        rx -= hideW + 3

        let sliderW: CGFloat = compact ? 30 : 38
        opacitySlider.frame = NSRect(x: rx - sliderW, y: by + 3, width: sliderW, height: 16)
        rx -= sliderW + 3

        let checkW: CGFloat = compact ? 17 : (wide ? 60 : 38)
        autoHideCheck.attributedTitle = styleTitle(
            compact ? "" : (wide ? "自动隐藏" : "隐栏"),
            color: NSColor(white: 1.0, alpha: 0.78),
            size: 10
        )
        autoHideCheck.frame = NSRect(x: rx - checkW, y: by + 2, width: checkW, height: 18)
        rx -= checkW + 2

        orientBtn.frame = NSRect(x: rx - iconW, y: by, width: iconW, height: btnH)
        rx -= iconW + 1.5

        immerseBtn.frame = NSRect(x: rx - iconW, y: by, width: iconW, height: btnH)
        rx -= iconW + 2.5

        if !compact {
            let zpW: CGFloat = 34
            zoomPill.isHidden = false
            zoomPill.frame = NSRect(x: rx - zpW, y: by + 1, width: zpW, height: 20)
        } else {
            zoomPill.isHidden = true
        }

        // Row 2 layout
        if isAddressBarVisible {
            let ry: CGFloat = 5
            let rh: CGFloat = 23
            var r2x = w - 6
            closeUrlBtn.frame = NSRect(x: r2x - 22, y: ry, width: 22, height: rh)
            r2x -= 26
            zoomInBtn.frame = NSRect(x: r2x - 22, y: ry, width: 22, height: rh)
            r2x -= 24
            zoomAutoBtn.frame = NSRect(x: r2x - 46, y: ry, width: 46, height: rh)
            r2x -= 48
            zoomOutBtn.frame = NSRect(x: r2x - 22, y: ry, width: 22, height: rh)
            r2x -= 28
            goBtn.frame = NSRect(x: r2x - 38, y: ry, width: 38, height: rh)
            r2x -= 44
            urlField.frame = NSRect(x: 6, y: ry, width: max(60, r2x - 6), height: rh)
        }
    }

    override func resetCursorRects() {
        addCursorRect(topRow.frame, cursor: .openHand)
    }

    // Native smooth macOS drag anywhere on the empty top bar background
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    func setLoadingProgress(_ progress: Double) {
        loadingProgress = min(max(progress, 0.0), 1.0)
        needsLayout = true
    }

    private func rebuildSiteButtonsIfNeeded(_ nextSites: [SiteItem]) {
        if nextSites == sites && siteButtons.count == nextSites.count {
            return
        }
        siteButtons.forEach { $0.removeFromSuperview() }
        siteButtons.removeAll()
        sites = nextSites
        for (idx, site) in sites.enumerated() {
            let btn = PillControlButton()
            btn.dotColor = site.dotColor
            btn.attributedTitle = styleTitle("   " + site.shortLabel, color: NSColor(white: 1.0, alpha: 0.88))
            btn.toolTip = "\(site.label)（\(site.url.absoluteString)）"
            btn.target = self
            btn.action = #selector(siteClicked(_:))
            btn.tag = idx
            topRow.addSubview(btn)
            siteButtons.append(btn)
        }
    }

    func update(
        sites: [SiteItem],
        activeSite: SiteItem,
        canGoBack: Bool,
        addressBarOpen: Bool,
        currentURL: String,
        isPortrait: Bool,
        autoHide: Bool,
        opacity: Double,
        isImmerse: Bool,
        effectiveZoom: Double,
        hideShortcutLabel: String
    ) {
        rebuildSiteButtonsIfNeeded(sites)
        for (idx, btn) in siteButtons.enumerated() where idx < self.sites.count {
            btn.isActivePill = (self.sites[idx].id == activeSite.id)
        }
        backBtn.isEnabled = canGoBack
        backBtn.alphaValue = canGoBack ? 1.0 : 0.35

        urlBtn.isActivePill = addressBarOpen
        immerseBtn.isActivePill = isImmerse

        orientBtn.image = makeSymbolImage(isPortrait ? "rectangle.portrait" : "rectangle", pointSize: 11.5)
        orientBtn.toolTip = isPortrait ? "当前竖屏 — 点击切换为横屏" : "当前横屏 — 点击切换为竖屏"

        autoHideCheck.state = autoHide ? .on : .off
        opacitySlider.doubleValue = opacity

        let pct = Int(round(effectiveZoom * 100))
        let matchedTier = DisplayScaleTier.matching(zoom: effectiveZoom)
        let pillText = matchedTier?.label ?? "\(pct)%"
        zoomPill.isAccentBorder = (matchedTier != nil)
        zoomPill.attributedTitle = styleTitle(
            pillText,
            color: NSColor(red: 0.80, green: 0.85, blue: 1.0, alpha: 1.0),
            size: 10
        )
        zoomPill.toolTip = "\(activeSite.label)当前显示大小：\(matchedTier?.fullLabel ?? "\(pct)%") — 点击切换下一档（紧凑/标准/大字/超大）"
        zoomAutoBtn.isActivePill = (matchedTier != nil)
        zoomAutoBtn.attributedTitle = styleTitle("\(pillText)", color: .white, size: 10)

        hideBtn.toolTip = "隐藏到屏幕边缘小标签（自动暂停静音，⌥→ 收起 / ⌥← 拉回，或按 \(hideShortcutLabel)）"

        let openedNow = addressBarOpen && !isAddressBarVisible
        isAddressBarVisible = addressBarOpen
        if openedNow {
            urlField.stringValue = currentURL
            needsLayout = true
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.window?.makeKey()
                self.window?.makeFirstResponder(self.urlField)
                self.urlField.currentEditor()?.selectAll(nil)
            }
        } else if !addressBarOpen {
            urlField.stringValue = currentURL
        }
        needsLayout = true
    }

    // MARK: - Actions
    @objc private func siteClicked(_ sender: NSButton) {
        if sender.tag >= 0 && sender.tag < sites.count {
            onSwitchSite?(sites[sender.tag])
        }
    }

    @objc private func backClicked() { onBack?() }
    @objc private func reloadClicked() { onReload?() }
    @objc private func urlToggleClicked() { onToggleAddressBar?() }
    @objc private func zoomPillClicked() { onCycleScaleTier?() }
    @objc private func immerseClicked() { onToggleImmerse?() }
    @objc private func orientClicked() { onToggleOrientation?() }
    @objc private func autoHideToggled() { onToggleAutoHide?(autoHideCheck.state == .on) }
    @objc private func opacityChanged() { onOpacityChanged?(opacitySlider.doubleValue) }
    @objc private func hideClicked() { onHideWindow?() }
    @objc private func goClicked() { onNavigateURL?(urlField.stringValue) }
    @objc private func zoomOutClicked() { onStepZoom?(-0.05) }
    @objc private func zoomAutoClicked() { onCycleScaleTier?() }
    @objc private func zoomInClicked() { onStepZoom?(0.05) }

    // MARK: - NSTextFieldDelegate
    func controlTextDidBeginEditing(_ obj: Notification) {
        onInteractionLockChanged?(true)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        onInteractionLockChanged?(false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onNavigateURL?(urlField.stringValue)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onToggleAddressBar?()
            return true
        }
        return false
    }
}
