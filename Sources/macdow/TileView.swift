import Cocoa
import MacdowCore

/// One entry in the switcher: an icon and title above a window thumbnail, or a large app icon for
/// an app that has no window.
final class TileView: NSView {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let largeIconView = NSImageView()
    private let thumbnailLayer = CALayer()
    private var statusViews = [NSImageView]()
    private var metrics = GridMetrics(thumbnailHeight: 120, iconSize: 16, fontSize: 13)

    var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        thumbnailLayer.contentsGravity = .resizeAspect
        thumbnailLayer.minificationFilter = .trilinear
        thumbnailLayer.cornerCurve = .continuous
        thumbnailLayer.masksToBounds = true
        thumbnailLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull()]
        layer?.addSublayer(thumbnailLayer)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        largeIconView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.textColor = .labelColor
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.usesSingleLineMode = true
        for view in [iconView, titleLabel, largeIconView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(_ item: SwitcherItem, metrics: GridMetrics, thumbnail: CGImage?) {
        self.metrics = metrics
        iconView.image = item.app.icon
        titleLabel.stringValue = item.title
        titleLabel.font = .systemFont(ofSize: metrics.fontSize, weight: .medium)
        toolTip = item.title == item.app.name ? item.title : "\(item.app.name) — \(item.title)"
        setThumbnail(thumbnail, fallbackIcon: item.app.icon)
        let dimmed = item.traits.isMinimized || item.traits.isHidden
        thumbnailLayer.opacity = dimmed ? 0.55 : 1
        largeIconView.alphaValue = dimmed ? 0.55 : 1
        var symbols = [(String, String)]()
        if item.traits.isHidden { symbols.append(("eye.slash.fill", L("Hidden"))) }
        if item.traits.isMinimized { symbols.append(("minus.circle.fill", L("Minimized"))) }
        if item.traits.isFullscreen { symbols.append(("arrow.up.left.and.arrow.down.right.circle.fill", L("Full screen"))) }
        setStatus(symbols)
        needsLayout = true
        needsDisplay = true
    }

    /// Without an image (no Screen Recording permission, or the capture has not arrived) the app
    /// icon stands in for the window.
    func setThumbnail(_ image: CGImage?, fallbackIcon: NSImage?) {
        thumbnailLayer.contents = image
        thumbnailLayer.isHidden = image == nil
        largeIconView.image = image == nil ? fallbackIcon : nil
        largeIconView.isHidden = image != nil
        needsLayout = true
    }

    private func setStatus(_ symbols: [(name: String, label: String)]) {
        while statusViews.count < symbols.count {
            let view = NSImageView()
            view.contentTintColor = .secondaryLabelColor
            view.imageScaling = .scaleProportionallyUpOrDown
            addSubview(view)
            statusViews.append(view)
        }
        for (index, view) in statusViews.enumerated() {
            view.isHidden = index >= symbols.count
            guard index < symbols.count else { continue }
            view.image = NSImage(systemSymbolName: symbols[index].name, accessibilityDescription: symbols[index].label)
        }
    }

    override func layout() {
        super.layout()
        let inset = metrics.tileInset
        let titleHeight = metrics.titleHeight
        let content = bounds.insetBy(dx: inset, dy: inset)
        iconView.frame = CGRect(x: content.minX, y: content.minY + (titleHeight - metrics.iconSize) / 2,
                                width: metrics.iconSize, height: metrics.iconSize)
        var trailing = content.maxX
        let statusSize = (metrics.fontSize + 1).rounded()
        for view in statusViews where !view.isHidden {
            trailing -= statusSize
            view.frame = CGRect(x: trailing, y: content.minY + (titleHeight - statusSize) / 2, width: statusSize, height: statusSize)
            trailing -= 3
        }
        let labelHeight = titleLabel.intrinsicContentSize.height
        let labelX = iconView.frame.maxX + 6
        titleLabel.frame = CGRect(x: labelX, y: content.minY + ((titleHeight - labelHeight) / 2).rounded(),
                                  width: max(trailing - labelX, 0), height: labelHeight)
        let thumbnail = CGRect(x: content.minX, y: content.minY + titleHeight + metrics.titleGap,
                               width: content.width, height: content.height - titleHeight - metrics.titleGap)
        thumbnailLayer.frame = fitted(thumbnail)
        let iconSide = min(thumbnail.width, thumbnail.height) * 0.72
        largeIconView.frame = CGRect(x: thumbnail.midX - iconSide / 2, y: thumbnail.midY - iconSide / 2,
                                     width: iconSide, height: iconSide)
    }

    /// The part of `area` the window image covers, so the outline follows the image and not the
    /// empty space beside a window that is narrower or flatter than its tile.
    private func fitted(_ area: CGRect) -> CGRect {
        guard let contents = thumbnailLayer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return area }
        let image = contents as! CGImage
        guard image.width > 0, image.height > 0, area.width > 0, area.height > 0 else { return area }
        let scale = min(area.width / CGFloat(image.width), area.height / CGFloat(image.height))
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = metrics.tileRadius
        thumbnailLayer.cornerRadius = metrics.thumbnailRadius
        let accent = NSColor.controlAccentColor
        let contrast = DisplayOptions.increaseContrast
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // An outline keeps a white window distinct from a light panel, and a dark one from a dark panel.
            thumbnailLayer.borderWidth = contrast ? 1 : 0.5
            thumbnailLayer.borderColor = NSColor.labelColor.withAlphaComponent(contrast ? 0.6 : 0.18).cgColor
            if isSelected {
                // The selection is the one use of colour on the panel: a ring in the user's accent
                // colour over a light wash of it.
                layer.backgroundColor = accent.withAlphaComponent(contrast ? 0.3 : 0.18).cgColor
                layer.borderColor = accent.cgColor
                layer.borderWidth = contrast ? 4 : 2.5
            } else if isHovered {
                layer.backgroundColor = NSColor.labelColor.withAlphaComponent(contrast ? 0.14 : 0.07).cgColor
                layer.borderColor = NSColor.labelColor.withAlphaComponent(0.5).cgColor
                layer.borderWidth = contrast ? 1 : 0
            } else {
                layer.backgroundColor = nil
                layer.borderWidth = 0
            }
        }
    }
}
