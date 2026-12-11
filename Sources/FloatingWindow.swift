import Cocoa

final class FloatingPanel: NSPanel {
    // Layer 10: floats stably above all normal/fullscreen apps (0..3),
    // while staying cleanly BELOW macOS Volume/Brightness HUD (24..25+), IME (20), & menus (101+)
    static let preferredFloatingLevel = NSWindow.Level(rawValue: 10)

    var onCloseRequested: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = FloatingPanel.preferredFloatingLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        minSize = NSSize(width: 300, height: 200)
        animationBehavior = .none
    }

    // Allow key focus for typing & Chinese IME in search/address fields without Space switching
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Allow Option + drag anywhere on the window (even over video when toolbar is hidden)
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }

    override func performClose(_ sender: Any?) {
        onCloseRequested?()
    }
}

final class EdgePillButtonView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var isLeftSide: Bool = false {
        didSet { updatePillStyle() }
    }

    private let card = NSView()
    private let dot = NSView()
    private let chevronView = NSImageView()
    private var isHovered = false {
        didSet { updatePillStyle() }
    }
    private var trackingAreaRef: NSTrackingArea?
    private var mouseDownScreenY: CGFloat = 0
    private var initialWindowOriginY: CGFloat = 0
    private var didDragVertically = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        toolTip = "点击呼出 FloatVideo（按住上下拖动可调高度，右键菜单）"

        card.wantsLayer = true
        card.layer?.cornerRadius = 11
        card.layer?.borderWidth = 1.2
        addSubview(card)

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = NSColor(red: 0.984, green: 0.447, blue: 0.600, alpha: 1.0).cgColor
        card.addSubview(dot)

        chevronView.imageScaling = .scaleProportionallyDown
        card.addSubview(chevronView)

        updatePillStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        card.frame = NSRect(x: 0, y: 2, width: bounds.width, height: bounds.height - 4)
        dot.frame = NSRect(x: (card.bounds.width - 6) / 2, y: card.bounds.height - 19, width: 6, height: 6)
        chevronView.frame = NSRect(x: (card.bounds.width - 13) / 2, y: 14, width: 13, height: 15)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownScreenY = NSEvent.mouseLocation.y
        initialWindowOriginY = window?.frame.origin.y ?? 0
        didDragVertically = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let win = window else { return }
        let dy = NSEvent.mouseLocation.y - mouseDownScreenY
        if abs(dy) > 4 {
            didDragVertically = true
        }
        guard didDragVertically else { return }
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(win.frame) }) ?? NSScreen.main
        let wa = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let newY = round(min(max(initialWindowOriginY + dy, wa.minY + 20), wa.maxY - win.frame.height - 20))
        win.setFrameOrigin(NSPoint(x: win.frame.origin.x, y: newY))
    }

    override func mouseUp(with event: NSEvent) {
        if !didDragVertically && bounds.contains(convert(event.locationInWindow, from: nil)) {
            onLeftClick?()
        }
        didDragVertically = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    func updatePillStyle() {
        if isLeftSide {
            card.layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        } else {
            card.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        }

        let bg = isHovered
            ? NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 0.96)
            : NSColor(red: 0.086, green: 0.098, blue: 0.133, alpha: 0.90)
        card.layer?.backgroundColor = bg.cgColor
        card.layer?.borderColor = NSColor(white: 1.0, alpha: isHovered ? 0.55 : 0.32).cgColor

        let symName = isLeftSide ? "chevron.right" : "chevron.left"
        let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .bold)
        let img = NSImage(systemSymbolName: symName, accessibilityDescription: "呼出")?.withSymbolConfiguration(cfg)
        chevronView.image = img
        chevronView.contentTintColor = .white
        needsLayout = true
    }
}

final class EdgePillWindow: NSPanel {
    let pillView = EdgePillButtonView(frame: NSRect(x: 0, y: 0, width: 26, height: 68))

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 26, height: 68),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = FloatingPanel.preferredFloatingLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        contentView = pillView
    }

    override var canBecomeKey: Bool { false }
}
