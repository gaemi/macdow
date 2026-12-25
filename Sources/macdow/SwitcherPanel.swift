import Cocoa
import MacdowCore

/// The switcher's window: a borderless panel that takes keyboard focus without activating macdow,
/// so the app the user is leaving stays the active one until a window is chosen.
final class SwitcherPanel: NSPanel, NSWindowDelegate {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    /// Whether the panel should take key status back when it loses it, as it must for as long as a
    /// session is on screen: key presses meant for the switcher would otherwise reach another app.
    var holdsKey: (() -> Bool)?

    private let scrollView = NSScrollView()
    private let grid = GridView()
    private var tiles = [TileView]()
    private var items = [SwitcherItem]()
    private var selected = -1
    private var hovered = -1
    private var backdrop: Backdrop?
    /// The sheet the tiles sit on. It is inset from the window's edges by `shadowMargin`.
    private var surface: NSView?
    /// Room around the sheet for the soft shadow Liquid Glass draws around itself, which fades
    /// out over about this distance and would otherwise be cut off at the window's edges.
    private static let shadowMargin: CGFloat = 28

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        delegate = self
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.documentView = grid
        grid.panel = self
    }

    // MARK: Background

    private enum Backdrop { case material, opaque }

    /// The panel is one surface: a single sheet of the system material with the tiles as plain
    /// content on it, never glass on glass. With Reduce Transparency on it is an opaque sheet in the
    /// window background colour instead.
    private func applyBackdrop(radius: CGFloat) {
        let wanted: Backdrop = DisplayOptions.reduceTransparency ? .opaque : .material
        if wanted != backdrop {
            scrollView.removeFromSuperview()
            surface?.removeFromSuperview()
            let sheet = wanted == .opaque ? Self.opaqueBackground(containing: scrollView) : Self.materialBackground(containing: scrollView)
            contentView?.addSubview(sheet)
            surface = sheet
            backdrop = wanted
            layoutSurface()
        }
        // Glass brings its own shadow. The window's shadow under it is a second, hard-edged one
        // that shows as a dark rim below the sheet, so it is only used for the other backgrounds.
        if #available(macOS 26.0, *), surface is NSGlassEffectView {
            hasShadow = false
        } else {
            hasShadow = true
        }
        if #available(macOS 26.0, *), let glass = surface as? NSGlassEffectView {
            glass.cornerRadius = radius
        } else if let box = surface as? NSBox {
            box.cornerRadius = radius
            box.borderWidth = DisplayOptions.increaseContrast ? 2 : 1
        } else {
            surface?.layer?.cornerRadius = radius
        }
    }

    private func layoutSurface() {
        guard let contentView, contentView.bounds.width > 2 * Self.shadowMargin else { return }
        surface?.frame = contentView.bounds.insetBy(dx: Self.shadowMargin, dy: Self.shadowMargin)
    }

    /// Liquid Glass on macOS 26 and later, the classic blurred material before that.
    private static func materialBackground(containing content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            // The regular style is the one meant for a surface that carries text.
            glass.style = .regular
            glass.contentView = content
            return glass
        }
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        content.frame = effect.bounds
        content.autoresizingMask = [.width, .height]
        effect.addSubview(content)
        return effect
    }

    private static func opaqueBackground(containing content: NSView) -> NSView {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.fillColor = .windowBackgroundColor
        box.borderColor = .separatorColor
        box.contentViewMargins = .zero
        box.contentView = content
        return box
    }

    // MARK: Content

    func present(_ items: [SwitcherItem], layout: GridLayout, selected: Int, on screen: NSScreen, maxSize: CGSize,
                 metrics: GridMetrics, theme: Theme, thumbnail: (SwitcherItem) -> CGImage?) {
        switch theme {
        case .system: appearance = nil
        case .light: appearance = NSAppearance(named: .aqua)
        case .dark: appearance = NSAppearance(named: .darkAqua)
        }
        applyBackdrop(radius: metrics.panelRadius)
        update(items, layout: layout, selected: selected, on: screen, maxSize: maxSize, metrics: metrics, thumbnail: thumbnail)
        alphaValue = 1
        makeKeyAndOrderFront(nil)
    }

    func update(_ items: [SwitcherItem], layout: GridLayout, selected: Int, on screen: NSScreen, maxSize: CGSize,
                metrics: GridMetrics, thumbnail: (SwitcherItem) -> CGImage?) {
        self.items = items
        while tiles.count < items.count {
            let tile = TileView(frame: .zero)
            grid.addSubview(tile)
            tiles.append(tile)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, tile) in tiles.enumerated() {
            tile.isHidden = index >= items.count
            guard index < items.count else { continue }
            tile.frame = layout.frames[index]
            tile.configure(items[index], metrics: metrics, thumbnail: thumbnail(items[index]))
            tile.isSelected = index == selected
            tile.isHovered = false
        }
        self.selected = selected
        hovered = -1
        grid.frame = CGRect(origin: .zero, size: layout.contentSize)
        let size = CGSize(width: min(layout.contentSize.width, maxSize.width),
                          height: min(layout.contentSize.height, maxSize.height))
        // Centred in the part of the display the menu bar and the Dock leave free.
        let area = screen.visibleFrame
        let origin = CGPoint(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded())
        setFrame(CGRect(origin: origin, size: size).insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin), display: true)
        layoutSurface()
        CATransaction.commit()
        scrollToSelection()
    }

    func select(_ index: Int) {
        guard index != selected else { return }
        if tiles.indices.contains(selected) { tiles[selected].isSelected = false }
        selected = index
        if tiles.indices.contains(index) { tiles[index].isSelected = true }
        scrollToSelection()
    }

    func setThumbnail(_ image: CGImage?, for key: SwitcherItem.Key) {
        guard let index = items.firstIndex(where: { $0.key == key }), tiles.indices.contains(index) else { return }
        tiles[index].setThumbnail(image, fallbackIcon: items[index].app.icon)
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        setHovered(-1)
    }

    private func scrollToSelection() {
        guard tiles.indices.contains(selected), grid.frame.height > scrollView.frame.height else { return }
        grid.scrollToVisible(tiles[selected].frame.insetBy(dx: 0, dy: -16))
    }

    // MARK: Mouse

    private func setHovered(_ index: Int) {
        guard index != hovered else { return }
        if tiles.indices.contains(hovered) { tiles[hovered].isHovered = false }
        hovered = index
        if tiles.indices.contains(index) { tiles[index].isHovered = true }
    }

    fileprivate func tileIndex(at point: CGPoint) -> Int? {
        for index in items.indices where tiles[index].frame.contains(point) { return index }
        return nil
    }

    fileprivate func pointerMoved(to point: CGPoint) {
        let index = tileIndex(at: point) ?? -1
        setHovered(index)
        if index >= 0 { onHover?(index) }
    }

    fileprivate func pointerLeft() {
        setHovered(-1)
    }

    fileprivate func clicked(at point: CGPoint) {
        if let index = tileIndex(at: point) { onClick?(index) }
    }

    // MARK: Key status

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, !self.isKeyWindow, self.holdsKey?() == true else { return }
            self.makeKeyAndOrderFront(nil)
        }
    }
}

/// The scrolling content of the panel. Uses a top-left origin so tile frames match the layout.
private final class GridView: NSView {
    weak var panel: SwitcherPanel?
    private var pressed: Int?

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        panel?.pointerMoved(to: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        panel?.pointerLeft()
    }

    override func mouseDown(with event: NSEvent) {
        pressed = panel?.tileIndex(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let pressed, panel?.tileIndex(at: point) == pressed { panel?.clicked(at: point) }
        pressed = nil
    }
}
