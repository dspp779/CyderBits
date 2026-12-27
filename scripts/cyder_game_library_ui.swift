import Cocoa
import Foundation
import UniformTypeIdentifiers

private enum CyderLibraryTheme {
    static let cyberCyan = NSColor(calibratedRed: 0.12, green: 0.78, blue: 0.93, alpha: 1)

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// The average colour of an icon, used for the selected tile's glow.
    /// Transparent pixels are ignored; a grey placeholder yields a soft grey.
    static func averageColor(of image: NSImage) -> NSColor? {
        let side = 8
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, weight: CGFloat = 0
        for x in 0..<side {
            for y in 0..<side {
                guard let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.1 else { continue }
                let alpha = color.alphaComponent
                red += color.redComponent * alpha
                green += color.greenComponent * alpha
                blue += color.blueComponent * alpha
                weight += alpha
            }
        }
        guard weight > 0 else { return nil }
        return NSColor(deviceRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)
    }
}

private enum CyderTitlebarBrandAlignment {
    case centered
    case leading
}

private func addCyderTitlebarBrand(
    to window: NSWindow,
    title: String,
    alignment: CyderTitlebarBrandAlignment = .centered,
    image: NSImage? = nil,
    hideImageWhenMissing: Bool = false
) {
    window.title = title
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.styleMask.insert(.fullSizeContentView)

    let titlebar = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 32))
    let titleLabel = NSTextField(labelWithString: title)
    titleLabel.font = CyderDesign.Font.bodyEmphasis
    titleLabel.textColor = .labelColor
    let brandViews: [NSView]
    if let image {
        let imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 18).isActive = true
        brandViews = [imageView, titleLabel]
    } else if hideImageWhenMissing {
        brandViews = [titleLabel]
    } else {
        let imageView = NSImageView(image: NSImage(named: NSImage.applicationIconName) ?? NSImage())
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 18).isActive = true
        brandViews = [imageView, titleLabel]
    }
    let brand = NSStackView(views: brandViews)
    brand.orientation = .horizontal
    brand.alignment = .centerY
    brand.spacing = 6
    brand.translatesAutoresizingMaskIntoConstraints = false
    titlebar.addSubview(brand)
    brand.centerYAnchor.constraint(equalTo: titlebar.centerYAnchor).isActive = true
    switch alignment {
    case .centered:
        brand.centerXAnchor.constraint(equalTo: titlebar.centerXAnchor).isActive = true
    case .leading:
        brand.leadingAnchor.constraint(equalTo: titlebar.leadingAnchor, constant: 8).isActive = true
    }

    let accessory = NSTitlebarAccessoryViewController()
    accessory.view = titlebar
    accessory.layoutAttribute = .top
    window.addTitlebarAccessoryViewController(accessory)
}

private func addCyderTitlebarButtons(to window: NSWindow, buttons: [NSButton], leading: NSView? = nil) {
    window.title = ""
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.styleMask.insert(.fullSizeContentView)

    let titlebar = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 32))
    let stack = NSStackView(views: buttons)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    titlebar.addSubview(stack)
    for button in buttons {
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 28),
        ])
    }
    NSLayoutConstraint.activate([
        stack.trailingAnchor.constraint(equalTo: titlebar.trailingAnchor, constant: -8),
        stack.centerYAnchor.constraint(equalTo: titlebar.centerYAnchor),
        stack.leadingAnchor.constraint(greaterThanOrEqualTo: titlebar.leadingAnchor, constant: 8),
    ])
    if let leading {
        // AppKit already places the accessory after the traffic lights.
        leading.translatesAutoresizingMaskIntoConstraints = false
        titlebar.addSubview(leading)
        NSLayoutConstraint.activate([
            leading.leadingAnchor.constraint(equalTo: titlebar.leadingAnchor, constant: 4),
            leading.centerYAnchor.constraint(equalTo: titlebar.centerYAnchor),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: stack.leadingAnchor, constant: -10),
        ])
    }

    let accessory = NSTitlebarAccessoryViewController()
    accessory.view = titlebar
    accessory.layoutAttribute = .top
    window.addTitlebarAccessoryViewController(accessory)
}

/// An information control that works consistently in stack views. Native
/// `toolTip` handling can be easy to miss in a modal panel, so this control
/// explicitly tracks hover and presents the same explanation on click.
private final class CyderInformationButton: NSButton {
    private let explanation: String
    private var trackingAreaRef: NSTrackingArea?
    private var hoverTimer: Timer?
    private var popover: NSPopover?
    private var popoverWasOpenedByHover = false

    init(explanation: String) {
        self.explanation = explanation
        let symbol = NSImage(systemSymbolName: "info.circle", accessibilityDescription: "說明") ?? NSImage()
        // Avoid NSButton(image:target:action:). Apple Swift 6.2.3 can emit
        // an ownership assertion in optimized builds for that Obj-C bridge.
        super.init(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        image = symbol
        bezelStyle = .inline
        isBordered = false
        focusRingType = .none
        imageScaling = .scaleProportionallyUpOrDown
        contentTintColor = .secondaryLabelColor
        toolTip = explanation
        setAccessibilityLabel("說明")
        setAccessibilityHelp(explanation)
        target = self
        action = #selector(buttonPressed)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 16).isActive = true
        heightAnchor.constraint(equalToConstant: 16).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        trackingAreaRef = trackingArea
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.showExplanation(openedByHover: true)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverTimer?.invalidate()
        hoverTimer = nil
        if popoverWasOpenedByHover {
            popover?.close()
            popover = nil
            popoverWasOpenedByHover = false
        }
    }

    @objc private func buttonPressed() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        if let popover, popover.isShown {
            popover.close()
            self.popover = nil
            popoverWasOpenedByHover = false
        } else {
            showExplanation(openedByHover: false)
        }
    }

    private func showExplanation(openedByHover: Bool) {
        guard window != nil else { return }
        if let popover, popover.isShown { return }

        let label = NSTextField(wrappingLabelWithString: explanation)
        label.font = CyderDesign.Font.body
        label.textColor = .labelColor
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        let width: CGFloat = 280, inset = CyderDesign.Space.m, vertical = CyderDesign.Space.s
        label.preferredMaxLayoutWidth = width - inset * 2
        let height = ceil(label.fittingSize.height) + vertical * 2

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: vertical),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -vertical),
        ])

        let controller = NSViewController()
        controller.view = container
        let nextPopover = NSPopover()
        nextPopover.behavior = .transient
        nextPopover.animates = true
        nextPopover.contentSize = container.frame.size
        nextPopover.contentViewController = controller
        nextPopover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
        popover = nextPopover
        popoverWasOpenedByHover = openedByHover
    }
}

/// CGColor caches one resolved value; resolve it in this view's drawing appearance.
private func refreshCyderWindowBackground(_ view: NSView?) {
    guard let view else { return }
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }
}

/// A small root view is used because layer-backed colors resolve once when
/// assigned. Re-apply them when macOS changes the effective appearance so a
/// live light/dark switch never needs a relaunch.
private final class CyderAppearanceView: NSView {
    var onAppearanceChanged: (() -> Void)?
    /// Set by the library: whether these dropped files would be accepted, and
    /// the drop itself. Other windows leave them nil and accept no drops.
    var acceptsDroppedFiles: (([URL]) -> Bool)?
    var onDropFiles: (([URL]) -> Bool)?
    private var isDropTargeted = false { didSet { needsDisplay = true } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshCyderWindowBackground(self)
        onAppearanceChanged?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isDropTargeted else { return }
        // Below the 32 pt title bar, inset like the tiles.
        let area = NSRect(x: 6, y: 6, width: max(0, bounds.width - 12), height: max(0, bounds.height - 44))
        let shape = NSBezierPath(roundedRect: area, xRadius: 12, yRadius: 12)
        NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
        shape.fill()
        NSColor.controlAccentColor.setStroke()
        shape.lineWidth = 2
        shape.stroke()
    }

    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let accepted = acceptsDroppedFiles?(droppedFiles(sender)) == true
        isDropTargeted = accepted
        return accepted ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDropTargeted ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { isDropTargeted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargeted = false
        return onDropFiles?(droppedFiles(sender)) == true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { isDropTargeted = false }
}

/// The empty library's dashed outline: a place to drop an EXE.
private final class CyderDropZoneView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14)
        shape.lineWidth = 1.5
        shape.setLineDash([6, 4], count: 2, phase: 0)
        NSColor.tertiaryLabelColor.setStroke()
        shape.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// The capsule in the library's title bar that carries environment and
/// program status. Drawn rather than layer-filled so colours follow a live
/// light/dark switch.
private final class CyderStatusPillView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.labelColor.withAlphaComponent(CyderLibraryTheme.isDark(effectiveAppearance) ? 0.10 : 0.05).setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// A small filled circle whose colour is a semantic system colour.
private final class CyderStatusDotView: NSView {
    var color: NSColor = .systemGreen { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 8, height: 8) }
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)).fill()
    }
}

/// The bar under the grid: the selected game, its state and its actions.
private final class CyderSelectionBarView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.labelColor.withAlphaComponent(CyderLibraryTheme.isDark(effectiveAppearance) ? 0.04 : 0.025).setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override var isFlipped: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

private extension CyderEnvironmentReadinessObserver.State {
    var isFailed: Bool { if case .failed = self { return true }; return false }
}

private final class CyderGameTileView: NSView {
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onContextMenu: (() -> NSMenu?)?
    var isInteractionEnabled = true {
        didSet {
            alphaValue = isInteractionEnabled ? 1 : 0.45
            setAccessibilityEnabled(isInteractionEnabled)
            if !isInteractionEnabled { isHovered = false }
        }
    }
    var isTileSelected = false { didSet { needsDisplay = true; refreshHover() } }
    var onAppearanceChanged: (() -> Void)?
    private(set) var isHovered = false { didSet { if isHovered != oldValue { refreshHover() } } }
    private var trackingAreaRef: NSTrackingArea?
    /// The hover fill fades in and out (120 ms) on its own layer; selection
    /// is drawn by the tile itself and replaces it.
    let hoverFill = CyderGameTileHoverView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hoverFill.frame = bounds
        hoverFill.autoresizingMask = [.width, .height]
        hoverFill.wantsLayer = true
        hoverFill.alphaValue = 0
        addSubview(hoverFill)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func refreshHover() {
        CyderDesign.Motion.fade(hoverFill, to: isHovered && !isTileSelected ? 1 : 0, duration: CyderDesign.Motion.hover)
    }

    /// Keep the visual padding around the icon and title balanced. The tile
    /// content sits near the top, so the highlight extends to the top edge
    /// while trimming excess space below the title.
    static func highlightRect(in bounds: NSRect) -> NSRect {
        NSRect(x: bounds.minX + 4, y: bounds.minY + 4, width: max(0, bounds.width - 8), height: max(0, bounds.height - 4))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let highlightRect = Self.highlightRect(in: bounds)
        let radius = CyderDesign.Radius.tile
        let shape = NSBezierPath(roundedRect: highlightRect, xRadius: radius, yRadius: radius)
        let dark = CyderLibraryTheme.isDark(effectiveAppearance)
        if isTileSelected {
            // A tint of the system accent, so the selection follows the
            // user's accent colour instead of a fixed grey block.
            NSColor.controlAccentColor.withAlphaComponent(dark ? 0.30 : 0.16).setFill()
            shape.fill()
            NSColor.controlAccentColor.withAlphaComponent(dark ? 0.55 : 0.35).setStroke()
            let ring = NSBezierPath(roundedRect: highlightRect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
            ring.lineWidth = 1
            ring.stroke()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        hoverFill.needsDisplay = true
        onAppearanceChanged?()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { if isInteractionEnabled { isHovered = true } }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func resetInteractionState() {
        isHovered = false
        isTileSelected = false
        // A reused tile starts clean, without fading out an old hover.
        hoverFill.layer?.removeAllAnimations()
        hoverFill.alphaValue = 0
    }

    override func accessibilityPerformPress() -> Bool {
        guard isInteractionEnabled, let onClick else { return false }
        onClick()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractionEnabled else { return }
        if event.clickCount == 2 {
            onDoubleClick?()
        } else if event.clickCount == 1 {
            onClick?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard isInteractionEnabled else { return nil }
        return onContextMenu?() ?? super.menu(for: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The hover fill under a library tile's icon and name.
final class CyderGameTileHoverView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let radius = CyderDesign.Radius.tile
        let shape = NSBezierPath(roundedRect: CyderGameTileView.highlightRect(in: bounds), xRadius: radius, yRadius: radius)
        Self.fill(dark: CyderLibraryTheme.isDark(effectiveAppearance)).setFill()
        shape.fill()
    }

    /// A faint tint of the opposite tone, so hover shows on the window
    /// background in both appearances. (controlColor is white in light mode
    /// and vanished on the white library.)
    static func fill(dark: Bool) -> NSColor {
        dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@objc(CyderGameTileItem)
final class CyderGameTileItem: NSCollectionViewItem {
    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let runningBadge = NSView()
    private var iconTopConstraint: NSLayoutConstraint!
    private var glowColor: NSColor?
    private var tile: CyderGameTileView { view as! CyderGameTileView }
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onContextMenu: (() -> NSMenu?)?

    override func loadView() {
        let tile = CyderGameTileView(frame: NSRect(x: 0, y: 0, width: 96, height: CyderGameTileItem.height))
        view = tile
        tile.setAccessibilityElement(true)
        tile.setAccessibilityRole(.button)

        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        // The selected tile's glow is a shadow in the icon's own colour.
        icon.wantsLayer = true
        icon.layer?.masksToBounds = false
        nameLabel.alignment = .center
        nameLabel.usesSingleLineMode = false
        nameLabel.maximumNumberOfLines = 2
        // byTruncatingTail never wraps. Word wrapping keeps Latin names whole
        // ("Pretty Derby", not "Pre/tty"); CJK text still breaks between
        // characters under Unicode line breaking, and one word wider than the
        // tile falls back to a character break. Line 2 is ellipsized.
        if let cell = nameLabel.cell as? NSTextFieldCell {
            cell.wraps = true
            cell.isScrollable = false
            cell.lineBreakMode = .byWordWrapping
            cell.truncatesLastVisibleLine = true
        }
        nameLabel.identifier = NSUserInterfaceItemIdentifier("library-tile-name")
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.alignment = .center
        status.font = CyderDesign.Font.caption
        status.textColor = .secondaryLabelColor
        status.translatesAutoresizingMaskIntoConstraints = false

        runningBadge.wantsLayer = true
        runningBadge.layer?.cornerRadius = 6
        runningBadge.layer?.borderWidth = 2
        runningBadge.isHidden = true
        runningBadge.translatesAutoresizingMaskIntoConstraints = false
        runningBadge.toolTip = "執行中"

        tile.addSubview(icon)
        tile.addSubview(runningBadge)
        tile.addSubview(nameLabel)
        tile.addSubview(status)
        iconTopConstraint = icon.topAnchor.constraint(equalTo: tile.topAnchor, constant: 12)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            iconTopConstraint,
            icon.widthAnchor.constraint(equalToConstant: CyderGameTileItem.iconSize),
            icon.heightAnchor.constraint(equalToConstant: CyderGameTileItem.iconSize),
            runningBadge.widthAnchor.constraint(equalToConstant: 12),
            runningBadge.heightAnchor.constraint(equalToConstant: 12),
            runningBadge.centerXAnchor.constraint(equalTo: icon.trailingAnchor, constant: -4),
            runningBadge.centerYAnchor.constraint(equalTo: icon.bottomAnchor, constant: -4),
            nameLabel.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -8),
            nameLabel.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 6),
            nameLabel.heightAnchor.constraint(equalToConstant: 30),
            status.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 6),
            status.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -6),
            status.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
        ])
        tile.onClick = { [weak self] in self?.onClick?() }
        tile.onDoubleClick = { [weak self] in self?.onDoubleClick?() }
        tile.onContextMenu = { [weak self] in self?.onContextMenu?() }
        tile.onAppearanceChanged = { [weak self] in self?.refreshDecorations() }
    }

    static let iconSize: CGFloat = 64
    static let height: CGFloat = 132

    /// A green dot on the icon while the game runs.
    func setRunning(_ running: Bool) {
        runningBadge.isHidden = !running
        tile.setAccessibilityValue([isSelected ? "已選取" : nil, running ? "執行中" : nil].compactMap { $0 }.joined(separator: "，"))
    }

    private func refreshDecorations() {
        tile.effectiveAppearance.performAsCurrentDrawingAppearance {
            runningBadge.layer?.backgroundColor = NSColor.systemGreen.cgColor
            runningBadge.layer?.borderColor = NSColor.windowBackgroundColor.cgColor
            // NSView.shadow, not the backing layer's shadow properties:
            // AppKit owns that layer and resets them when it redisplays.
            if isSelected, let glowColor {
                let glow = NSShadow()
                glow.shadowColor = glowColor.withAlphaComponent(CyderLibraryTheme.isDark(tile.effectiveAppearance) ? 0.75 : 0.55)
                glow.shadowBlurRadius = 12
                glow.shadowOffset = NSSize(width: 0, height: -3)
                icon.shadow = glow
            } else {
                icon.shadow = nil
            }
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let width = nameLabel.bounds.width
        if width > 1, abs(nameLabel.preferredMaxLayoutWidth - width) > 0.5 {
            nameLabel.preferredMaxLayoutWidth = width
        }
    }

    func configure(record: CyderGameRecord, independent: Bool, readOnly: Bool, image: NSImage?) {
        tile.resetInteractionState()
        icon.image = image
        glowColor = image.flatMap(CyderLibraryTheme.averageColor(of:))
        icon.toolTip = record.executablePath
        nameLabel.stringValue = record.displayName
        tile.setAccessibilityLabel(record.displayName)
        tile.setAccessibilityHelp(readOnly ? "唯讀遊戲庫，可選取遊戲" : "選取遊戲以顯示啟動與選項按鈕")
        tile.setAccessibilityValue(isSelected ? "已選取" : "")
        nameLabel.textColor = .labelColor
        nameLabel.font = CyderDesign.Font.gameName(emphasized: independent)
        status.stringValue = independent ? "獨立設定" : ""
        status.isHidden = !independent
        iconTopConstraint.constant = independent ? 8 : 12
        tile.isTileSelected = isSelected
        runningBadge.isHidden = true
        refreshDecorations()
    }

    func setInteractionEnabled(_ enabled: Bool) { tile.isInteractionEnabled = enabled }

    /// The glow grows in (180 ms) when the user picks this game; reloads and
    /// reused tiles show it at once.
    @discardableResult
    func revealGlow() -> Bool { CyderDesign.Motion.revealShadow(of: icon) }

    override func prepareForReuse() {
        super.prepareForReuse()
        if isViewLoaded { tile.resetInteractionState() }
    }

    override var isSelected: Bool {
        didSet {
            if isViewLoaded {
                tile.isTileSelected = isSelected
                setRunning(!runningBadge.isHidden)
                refreshDecorations()
            }
        }
    }
}

private final class CyderLibraryCollectionView: NSCollectionView {
    var isInteractionEnabled = true
    override var acceptsFirstResponder: Bool { isInteractionEnabled }
    var onLaunchSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        guard isInteractionEnabled else { return }
        let modifiers = event.modifierFlags.intersection([.command, .control, .shift, .option])
        if (event.keyCode == 36 || event.keyCode == 76), modifiers.isEmpty {
            if !event.isARepeat { onLaunchSelection?() }
            return
        }
        super.keyDown(with: event)
    }
}

/// A compact five-column grid. Every game owns one fifth of the available row
/// and incomplete rows continue from the leading edge.
private final class CyderFiveColumnGridLayout: NSCollectionViewLayout {
    private let itemHeight: CGFloat = CyderGameTileItem.height
    private let horizontalPadding: CGFloat = 10
    private let topPadding: CGFloat = 10
    private let bottomPadding: CGFloat = 10
    private let rowSpacing: CGFloat = 6
    private var attributes: [IndexPath: NSCollectionViewLayoutAttributes] = [:]
    private var contentSize = NSSize.zero
    private weak var observedViewport: NSClipView?
    private var viewportObserver: NSObjectProtocol?
    private var observedViewportWidth: CGFloat?

    deinit {
        if let viewportObserver { NotificationCenter.default.removeObserver(viewportObserver) }
    }

    private func availableWidth(for collectionView: NSCollectionView) -> CGFloat {
        let viewport = collectionView.enclosingScrollView?.contentView
        if observedViewport !== viewport {
            if let viewportObserver { NotificationCenter.default.removeObserver(viewportObserver) }
            viewportObserver = nil
            observedViewport = viewport
            observedViewportWidth = viewport?.bounds.width
            if let viewport {
                viewport.postsBoundsChangedNotifications = true
                viewportObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: viewport, queue: nil
                ) { [weak self, weak viewport] _ in
                    guard let self, let viewport,
                          self.collectionView?.enclosingScrollView?.contentView === viewport else { return }
                    let width = viewport.bounds.width
                    guard width != self.observedViewportWidth else { return }
                    self.observedViewportWidth = width
                    self.invalidateLayout()
                }
            }
        }
        // The document width is an output of this layout, not the available width.
        // Before attachment (or before a positive viewport exists), retain the old fallback.
        if let width = viewport?.bounds.width, width.isFinite, width > 0 { return width }
        return collectionView.bounds.width
    }

    override func prepare() {
        super.prepare()
        attributes.removeAll(keepingCapacity: true)
        guard let collectionView else {
            contentSize = .zero
            return
        }

        let availableWidth = availableWidth(for: collectionView)
        let itemCount = collectionView.numberOfItems(inSection: 0)
        guard itemCount > 0 else {
            contentSize = NSSize(width: availableWidth, height: 0)
            return
        }

        let width = max(availableWidth, horizontalPadding * 2 + 5)
        let columnWidth = max(1, (width - horizontalPadding * 2) / 5)
        let rowCount = Int(ceil(Double(itemCount) / 5.0))
        for row in 0..<rowCount {
            let rowStart = row * 5
            let rowItemCount = min(5, itemCount - rowStart)
            let y = topPadding + CGFloat(row) * (itemHeight + rowSpacing)

            for offset in 0..<rowItemCount {
                let indexPath = IndexPath(item: rowStart + offset, section: 0)
                let frame = NSRect(
                    x: horizontalPadding + CGFloat(offset) * columnWidth,
                    y: y,
                    width: columnWidth,
                    height: itemHeight
                )
                let itemAttributes = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
                itemAttributes.frame = frame
                attributes[indexPath] = itemAttributes
            }
        }

        contentSize = NSSize(
            width: width,
            height: topPadding + CGFloat(rowCount) * itemHeight
                + CGFloat(max(0, rowCount - 1)) * rowSpacing + bottomPadding
        )
    }

    override var collectionViewContentSize: NSSize { contentSize }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        attributes.values.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        attributes[indexPath]
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }
}

/// A dedicated macOS window for per-game launch settings. It keeps advanced
/// controls out of the library until people explicitly ask for them.
/// Multiline text view with a simple empty-state placeholder (NSTextView has none).
private final class CyderPlaceholderTextView: NSTextView {
    var placeholderString: String = "" {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholderString.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.placeholderTextColor,
            .font: font ?? CyderDesign.Font.input,
        ]
        let origin = NSPoint(
            x: textContainerOrigin.x + 5,
            y: textContainerOrigin.y
        )
        (placeholderString as NSString).draw(at: origin, withAttributes: attributes)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }
}

/// DirectDraw actions save immediately; the other display controls use Apply.
/// The cnc-ddraw switch enables or disables the wrapper; its options stay
/// disabled until cnc-ddraw is confirmed on.
/// Sizes for the game options window (same row and group style as the
/// preferences pages, without the sidebar).
enum CyderGameOptionsLayout {
    static let windowSize = NSSize(width: 640, height: 560)
    static let headerHeight: CGFloat = 96
    static let pageInset = CyderDesign.Space.window
    static var groupWidth: CGFloat { windowSize.width - pageInset * 2 }
}

/// A small tinted capsule, e.g. 獨立設定 in the options header.
final class CyderGameOptionsBadgeView: NSView {
    private let label: NSTextField
    init(title: String) {
        label = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        label.font = CyderDesign.Font.captionEmphasis
        label.textColor = CyderDesign.Role.info
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

private final class CyderDirectDrawOptions: NSObject {
    let detail = NSTextField(wrappingLabelWithString: "正在檢查 DirectDraw…")
    let toggle = NSSwitch()
    /// Shown only when a previous legacy DLL switch did not finish.
    let repair = NSButton()
    let refresh = NSButton()
    let explanation = NSTextField(wrappingLabelWithString: "")
    let filter = NSPopUpButton()
    let frameRate = NSPopUpButton()
    /// cnc-ddraw built-in upscaling shaders, in menu order.
    static let filters: [(value: String, title: String)] = [
        ("bilinear", "雙線性（平滑）"),
        ("bicubic", "Bicubic（清晰）"),
        ("lanczos", "Lanczos（最清晰）"),
        ("nearest", "最近鄰（保留像素）"),
    ]
    var onBusy: ((Bool) -> Void)?
    var canMutate: (() -> Bool)?
    var selectedBackend: (() -> CyderGraphicsBackend?)?
    /// Called whenever `active` may have changed.
    var onStateChange: (() -> Void)?
    private let executable: URL
    private var mode = ""
    private var legacyMode = ""
    private var engineCapability: String?
    private var detailMessage = ""
    private(set) var busy = false
    private var operationInFlight = false
    private var operationID: UUID?
    private var observationGeneration = UUID()

    init(executable: URL) {
        self.executable = executable
        super.init()
        for (button, title, selector) in [
            (repair, "修復上次切換", #selector(repairLegacy)),
            (refresh, "重新檢查", #selector(reload))
        ] {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = selector
        }
        toggle.target = self
        toggle.action = #selector(toggleChanged)
        toggle.identifier = NSUserInterfaceItemIdentifier("game-cnc-toggle")
        toggle.setAccessibilityLabel("啟用 cnc-ddraw")
        repair.identifier = NSUserInterfaceItemIdentifier("game-cnc-repair")
        filter.identifier = NSUserInterfaceItemIdentifier("game-cnc-filter")
        frameRate.identifier = NSUserInterfaceItemIdentifier("game-cnc-frame-rate")
        filter.setAccessibilityLabel("縮放方式")
        frameRate.setAccessibilityLabel("畫面更新上限")
        filter.addItems(withTitles: Self.filters.map(\.title))
        frameRate.addItems(withTitles: ["30", "60", "120", "144", "240"])
        frameRate.selectItem(withTitle: "60")
        for control in [filter, frameRate] {
            control.target = self
            control.action = #selector(settingsChanged)
        }
        detail.font = CyderDesign.Font.caption
        detail.textColor = .secondaryLabelColor
        explanation.font = CyderDesign.Font.caption
        explanation.textColor = .secondaryLabelColor
        for label in [detail, explanation] {
            label.isSelectable = true
        }
        for button in [repair, refresh] { button.controlSize = .small; button.font = CyderDesign.Font.caption }
        repair.isHidden = true
        setControlsEnabled(false)
    }

    /// The views the options window lays out in its DirectDraw group.
    var controls: [NSView] { [toggle, detail, filter, frameRate, explanation, repair, refresh] }

    /// cnc-ddraw (or a legacy DLL install) is active for this game.
    var active: Bool { mode == "on" || (mode == "legacy" && ["on", "outdated"].contains(legacyMode)) }

    private func setControlsEnabled(_ enabled: Bool) {
        let known = enabled && (mode == "on" || mode == "off" || mode == "legacy")
        toggle.state = active ? .on : .off
        toggle.isEnabled = known && !(mode == "legacy" && legacyMode == "recovery")
        // Options apply only to the launch-time wrapper, and only once it is on.
        filter.isEnabled = enabled && mode == "on"
        frameRate.isEnabled = enabled && mode == "on"
        repair.isEnabled = enabled
        onStateChange?()
    }

    private func update(_ state: [String: Any]) {
        mode = state["mode"] as? String ?? ""
        legacyMode = state["legacyMode"] as? String ?? ""
        if let capability = state["capability"] as? String { engineCapability = capability }
        let settings = state["settings"] as? [String: Any] ?? [:]
        let saved = settings["filter"] as? String ?? "bilinear"
        filter.selectItem(at: Self.filters.firstIndex { $0.value == saved } ?? 0)
        let rate = String((settings["maxfps"] as? NSNumber)?.intValue ?? 60)
        if frameRate.item(withTitle: rate) == nil { frameRate.addItem(withTitle: rate) }
        frameRate.selectItem(withTitle: rate)
        detailMessage = "適用 32 位元 DirectDraw 老遊戲，圖形轉譯需為「預設」或 WineD3D。變更在下次啟動遊戲時生效。"
        repair.isHidden = true
        switch mode {
        case "on":
            detail.stringValue = "已啟用 cnc-ddraw \(state["version"] as? String ?? "")"
        case "off":
            detail.stringValue = "使用遊戲原本的 DirectDraw"
        case "legacy":
            if legacyMode == "off" {
                detail.stringValue = "舊版 DLL 已還原，可改用新的 cnc-ddraw"
            } else if legacyMode == "recovery" {
                detail.stringValue = "上次切換舊版 DLL 尚未完成"
                repair.isHidden = false
            } else {
                detail.stringValue = "此遊戲資料夾內裝有舊版 cnc-ddraw DLL"
                detailMessage = "關閉開關會還原舊版 DLL，請先關閉這個遊戲及其啟動器。備份與遊戲資料會保留。"
            }
        default:
            detail.stringValue = "無法確認 DirectDraw 狀態"
        }
        if engineCapability == "unavailable", mode != "legacy" {
            detailMessage = "目前引擎尚不支援 cnc-ddraw，請先更新引擎。"
        }
        setControlsEnabled(true)
        refreshBackend()
    }

    var rendererConflict: String? {
        guard active, let backend = selectedBackend?(),
              backend != .default, backend != .wined3d else { return nil }
        return "目前的圖形轉譯 " + backend.rawValue + " 無法與 cnc-ddraw 同時使用。請將圖形轉譯改為「預設」或 WineD3D，或關閉 cnc-ddraw。"
    }

    func refreshBackend() {
        guard !mode.isEmpty else { return }
        explanation.stringValue = rendererConflict ?? detailMessage
    }

    @objc private func toggleChanged() {
        if toggle.state == .on {
            if let backend = selectedBackend?(), backend != .default, backend != .wined3d {
                toggle.state = .off
                explanation.stringValue = "請先將圖形轉譯改為「預設」或 WineD3D，再啟用 cnc-ddraw。"
                return
            }
            enable()
        } else {
            run(mode == "legacy" ? "restore" : "disable", mutating: true) { [weak self] in self?.update($0) }
        }
    }

    @objc private func settingsChanged() {
        if mode == "on" { enable() }
    }

    @objc func reload() {
        run("status", argument: CyderPaths.engine.path) { [weak self] in self?.update($0) }
    }

    func cancelPendingRead() {
        guard !busy else { return }
        observationGeneration = UUID()
        if let operationID { CyderDirectDrawOperations.shared.cancelRead(operationID) }
        operationID = nil
        operationInFlight = false
    }

    @objc private func repairLegacy() {
        run("recover", mutating: true) { [weak self] in self?.update($0) }
    }

    private func enable() {
        let index = max(0, min(filter.indexOfSelectedItem, Self.filters.count - 1))
        let settings: [String: Any] = [
            "filter": Self.filters[index].value,
            "maxfps": Int(frameRate.titleOfSelectedItem ?? "60") ?? 60
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]),
              let argument = String(data: data, encoding: .utf8) else { return }
        run("enable", argument: argument, mutating: true) { [weak self] in self?.update($0) }
    }

    private func run(_ command: String, argument: String? = nil, mutating: Bool = false,
                     completion: @escaping ([String: Any]) -> Void) {
        guard !operationInFlight else { toggle.state = active ? .on : .off; return }
        if mutating && canMutate?() == false {
            detail.stringValue = "請等遊戲設定讀取或儲存完成，再試一次。"
            setControlsEnabled(true)
            return
        }
        operationInFlight = true
        busy = mutating
        if mutating { onBusy?(true) }
        refresh.isEnabled = false
        setControlsEnabled(false)
        detail.stringValue = mutating ? "正在儲存 DirectDraw 設定…" : "正在檢查 DirectDraw…"
        observationGeneration = UUID()
        let generation = observationGeneration
        operationID = CyderDirectDrawOperations.shared.run(command, executable: executable, argument: argument) { [weak self] update in
            guard let self, self.observationGeneration == generation else { return }
            switch update {
            case .stillRunning:
                self.detail.stringValue = "DirectDraw 作業仍在進行，尚未確認結果。"
                self.explanation.stringValue = "請等目前操作結束後再變更設定。"
            case .completed(let result):
                self.operationID = nil
                self.operationInFlight = false
                self.busy = false
                if mutating { self.onBusy?(false) }
                self.refresh.isEnabled = true
                switch result {
                case .success(let value): completion(value)
                case .failure(let error):
                    self.detail.stringValue = error.localizedDescription
                    self.explanation.stringValue = "目前設定尚未確認，請排除問題後重新檢查。"
                    // Leave only the re-check available; the switch shows the last confirmed state.
                    self.setControlsEnabled(false)
                }
            }
        }
    }
}

final class CyderGameSettingsWindowController: NSWindowController, NSWindowDelegate {
    var onLaunch: ((URL, CyderExecutableSettings) -> Void)?
    var onRemoveProfile: ((URL, @escaping (Bool) -> Void) -> Void)?
    var onSettingsChanged: (() -> Void)?
    private lazy var directDraw = CyderDirectDrawOptions(executable: game.executableURL)

    private let game: CyderGameRecord
    private var settingsValue = CyderSettings(fontMingLiuTarget: "songti")
    private var presentation = CyderSettingsPresentation()
    private var settingsReady = false
    private var executableAvailable = false
    private var settingsInFlight = false
    private let settingsAccess: CyderSettingsAccess
    private var settingsViewGeneration = UUID()
    private var independent: Bool

    private let launchButton = NSButton()
    /// Footer status: reading, saving, busy and failure messages. Empty when
    /// there is nothing to report; the launch hint is the button's tooltip.
    private let launchHint = NSTextField(wrappingLabelWithString: "")
    private static let launchTooltip = "使用目前選項啟動；測試會寫入 Logs/last-launch.log"
    private let removeProfileButton = NSButton()
    private let profileBadge = CyderGameOptionsBadgeView(title: "獨立設定")
    private let profileSummary = NSTextField(labelWithString: "")
    private let customizeFonts = NSSwitch()
    private let retina = NSSwitch()
    private let graphicsBackend = NSPopUpButton()
    private let wined3dRenderer = NSPopUpButton()
    private let wined3dRendererNote = NSTextField(wrappingLabelWithString: "")
    private var controlsEnabled = false
    private let fontMingLiu = NSPopUpButton()
    private let fontSongti = NSPopUpButton()
    private let smoothing = NSPopUpButton()
    private let scrolling = NSPopUpButton()
    private let environment = CyderPlaceholderTextView()
    private let arguments = CyderPlaceholderTextView()
    /// Page switcher (一般／顯示, plus 字體 while 自訂字體 is on). Pages stay
    /// in the view tree, hidden when not shown, so lookups and the enabled
    /// state reach every control.
    private let pageSwitcher = NSSegmentedControl()
    private var pages: [(title: String, view: NSView)] = []
    private(set) var selectedPageTitle = "一般"
    private var settingViews: [NSView] = []
    private let cancelButton = NSButton()
    private let confirmButton = NSButton()

    init(game: CyderGameRecord, independent: Bool, settingsAccess: CyderSettingsAccess = .shared) {
        self.game = game
        self.independent = independent
        self.settingsAccess = settingsAccess
        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: CyderGameOptionsLayout.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isFloatingPanel = true
        window.becomesKeyOnlyIfNeeded = false
        window.hidesOnDeactivate = false
        window.level = .modalPanel
        window.isReleasedWhenClosed = false
        window.delegate = self
        let appearanceRoot = CyderAppearanceView(frame: window.contentView?.bounds ?? .zero)
        appearanceRoot.autoresizingMask = [.width, .height]
        window.contentView = appearanceRoot
        window.title = "\(game.displayName) 的選項"
        buildUI()
        prepareForDisplay()
    }

    required init?(coder: NSCoder) { nil }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !directDraw.busy }

    func windowWillClose(_ notification: Notification) {
        settingsViewGeneration = UUID()
        directDraw.cancelPendingRead()
        if NSApp.modalWindow === window {
            NSApp.stopModal(withCode: .cancel)
        }
    }

    func prepareForDisplay(independent: Bool? = nil) {
        if let independent { self.independent = independent }
        guard !settingsInFlight else { return }
        settingsInFlight = true; settingsReady = false
        setControlsEnabled(false); launchButton.isEnabled = false; confirmButton.isEnabled = false
        removeProfileButton.isEnabled = false
        launchHint.stringValue = "正在讀取設定…"
        let generation = settingsViewGeneration
        let executablePath = game.executablePath
        settingsAccess.perform({ store in
            (store.value, CyderSettingsPresentation.load(), FileManager.default.fileExists(atPath: executablePath))
        }) { [weak self] update in
            guard let self else { return }
            if case .ready = update { self.settingsInFlight = false }
            if case .failed = update { self.settingsInFlight = false }
            guard self.settingsViewGeneration == generation else { return }
            switch update {
            case .ready(let result):
                self.settingsInFlight = false; self.settingsReady = true
                self.settingsValue = result.0; self.presentation = result.1
                self.applyLoadedSettings(executableExists: result.2)
                self.launchHint.stringValue = result.2 ? "" : "找不到遊戲執行檔；只能套用選項，無法測試。"
            case .unconfirmed: self.launchHint.stringValue = "讀取尚未確認；可關閉視窗，稍後再開啟。"
            case .busy:
                self.settingsInFlight = false
                self.launchHint.stringValue = "另一項設定操作仍在進行；請稍後重新開啟。"
            case .failed:
                self.settingsInFlight = false
                self.launchHint.stringValue = "無法讀取設定；原檔未變更。"
            }
        }
    }

    private func applyLoadedSettings(executableExists: Bool) {
        executableAvailable = executableExists
        let global = settingsValue
        let rule = settingsValue.perProfile[game.id]
        let hasFonts = rule?.fontMingLiuTarget != nil
            || rule?.fontSongtiTarget != nil
            || rule?.fontSmoothing != nil
        let mingLiuValue = rule?.fontMingLiuTarget ?? global.fontMingLiuTarget
        let songtiValue = rule?.fontSongtiTarget ?? global.fontSongtiTarget
        let smoothingValue = rule?.fontSmoothing ?? global.fontSmoothing
        customizeFonts.state = hasFonts ? .on : .off
        // Checked = force Retina + 192 DPI; unchecked = follow global preferences.
        retina.state = rule?.retinaMode == true ? .on : .off
        graphicsBackend.selectItem(at: graphicsBackendIndex(rule?.graphicsBackend))
        wined3dRenderer.selectItem(at: CyderWined3dRenderer.menuIndex(rule?.wined3dRenderer))
        scrolling.selectItem(at: rule?.scrolling.map { $0.menuIndex + 1 } ?? 0)
        refreshGraphicsControls()
        fontMingLiu.selectItem(at: cyderFontTargetIndex(mingLiuValue))
        fontSongti.selectItem(at: cyderFontTargetIndex(songtiValue))
        smoothing.selectItem(at: smoothingValues.firstIndex(of: smoothingValue) ?? 2)
        environment.string = (rule?.environment ?? [:]).sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "\n")
        arguments.string = formatArguments(rule?.arguments ?? [])
        refreshOptionalTabs()

        confirmButton.isEnabled = true
        launchButton.isEnabled = executableExists
        removeProfileButton.isEnabled = self.independent
        refreshProfileHeader()
        setControlsEnabled(executableExists)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true
        refreshCyderWindowBackground(content)
        if let appearanceRoot = content as? CyderAppearanceView {
            appearanceRoot.onAppearanceChanged = { [weak self] in self?.refreshAppearance() }
        }
        let layout = CyderGameOptionsLayout.self

        // The leading space keeps the play icon off the first character.
        launchButton.title = " 以目前選項測試"
        launchButton.setAccessibilityLabel("以目前選項測試")
        launchButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        launchButton.imagePosition = .imageLeading
        launchButton.bezelStyle = .rounded
        launchButton.toolTip = Self.launchTooltip
        launchButton.target = self
        launchButton.action = #selector(launchGame)
        launchButton.identifier = NSUserInterfaceItemIdentifier("game-settings-test")
        launchHint.font = CyderDesign.Font.caption
        launchHint.textColor = .secondaryLabelColor
        launchHint.alignment = .right
        launchHint.maximumNumberOfLines = 2
        launchHint.isSelectable = false
        launchHint.preferredMaxLayoutWidth = 250
        launchHint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // A link-style button: the action asks before it deletes anything.
        removeProfileButton.title = "移除獨立設定…"
        removeProfileButton.attributedTitle = NSAttributedString(string: "移除獨立設定…", attributes: [
            .font: CyderDesign.Font.caption, .foregroundColor: CyderDesign.Role.danger,
        ])
        removeProfileButton.bezelStyle = .inline
        removeProfileButton.isBordered = false
        removeProfileButton.identifier = NSUserInterfaceItemIdentifier("game-settings-remove-profile")
        removeProfileButton.target = self
        removeProfileButton.action = #selector(removeProfile)
        cancelButton.title = "取消"
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelSettings)
        cancelButton.keyEquivalent = "\u{1b}"
        confirmButton.identifier = NSUserInterfaceItemIdentifier("game-settings-save")
        retina.identifier = NSUserInterfaceItemIdentifier("game-settings-retina")
        confirmButton.title = "套用"
        confirmButton.bezelStyle = .rounded
        confirmButton.keyEquivalent = "\r"
        confirmButton.target = self
        confirmButton.action = #selector(confirmSettings)

        graphicsBackend.addItems(withTitles: graphicsBackendTitles)
        // Availability comes from the loaded graphics capabilities, not action validation.
        graphicsBackend.menu?.autoenablesItems = false
        updateD3DMetalMenuItemAvailability()
        updateDxmtMenuItemAvailability()
        graphicsBackend.target = self
        graphicsBackend.action = #selector(graphicsBackendChanged)
        wined3dRenderer.identifier = NSUserInterfaceItemIdentifier("game-settings-wined3d-renderer")
        wined3dRenderer.addItems(withTitles: CyderWined3dRenderer.gameTitles)
        wined3dRendererNote.font = CyderDesign.Font.caption
        wined3dRendererNote.textColor = .secondaryLabelColor
        for popup in [fontMingLiu, fontSongti] {
            popup.addItems(withTitles: cyderFontTargetTitles)
        }
        scrolling.identifier = NSUserInterfaceItemIdentifier("game-settings-scrolling")
        scrolling.addItems(withTitles: CyderScrolling.gameTitles)
        smoothing.addItems(withTitles: ["關閉", "灰階", "ClearType RGB"])
        for textView in [environment, arguments] {
            textView.isRichText = false
            textView.isSelectable = true
            textView.isEditable = true
            textView.drawsBackground = false
            textView.font = CyderDesign.Font.input
            textView.textColor = .labelColor
            textView.textContainerInset = NSSize(width: 4, height: 6)
        }
        environment.placeholderString = "KEY=value  KEY2=value2"
        arguments.placeholderString = "例如：--fullscreen --width 1920"
        customizeFonts.target = self
        customizeFonts.action = #selector(customizeChanged)

        directDraw.canMutate = { [weak self] in
            guard let self else { return false }
            return self.settingsReady && !self.settingsInFlight
        }
        directDraw.selectedBackend = { [weak self] in
            guard let self, self.settingsReady else { return nil }
            return self.graphicsBackendOverride ?? self.settingsValue.graphicsBackend
        }
        directDraw.onStateChange = { [weak self] in self?.refreshWined3dRenderer() }
        directDraw.onBusy = { [weak self] busy in
            guard let self else { return }
            self.launchButton.isEnabled = !busy && self.executableAvailable
            self.confirmButton.isEnabled = !busy && self.settingsReady
            self.cancelButton.isEnabled = !busy
            self.removeProfileButton.isEnabled = !busy && self.independent
        }
        directDraw.reload()

        // Header: game icon, title, where its settings live, page switcher.
        let header = CyderSettingsFillView()
        header.fill = .windowBackgroundColor
        header.bottomLine = true
        header.translatesAutoresizingMaskIntoConstraints = false
        let icon = NSImageView()
        icon.image = CyderGameIconStore.shared.logo(for: game)
            ?? NSWorkspace.shared.icon(forFile: game.executablePath)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setAccessibilityElement(false)
        let title = NSTextField(labelWithString: "\(game.displayName) 的選項")
        title.font = CyderDesign.Font.title
        title.lineBreakMode = .byTruncatingTail
        title.toolTip = title.stringValue
        title.setAccessibilityRole(.staticText)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        profileSummary.font = CyderDesign.Font.caption
        profileSummary.textColor = .secondaryLabelColor
        let subtitle = NSStackView(views: [profileBadge, profileSummary, removeProfileButton])
        subtitle.spacing = 6
        let titleStack = NSStackView(views: [title, subtitle])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 3
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        titleStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pageSwitcher.segmentStyle = .rounded
        pageSwitcher.trackingMode = .selectOne
        pageSwitcher.identifier = NSUserInterfaceItemIdentifier("game-settings-pages")
        pageSwitcher.setAccessibilityLabel("選項分頁")
        pageSwitcher.target = self
        pageSwitcher.action = #selector(pageSwitcherChanged)
        pageSwitcher.translatesAutoresizingMaskIntoConstraints = false
        pageSwitcher.setContentCompressionResistancePriority(.required, for: .horizontal)
        [icon, titleStack, pageSwitcher].forEach(header.addSubview)

        pages = [("一般", makeGeneralTab()), ("顯示", makeDisplayTab()), ("字體", makeFontsTab())]
        let pageHost = NSView()
        pageHost.translatesAutoresizingMaskIntoConstraints = false
        for page in pages {
            page.view.identifier = NSUserInterfaceItemIdentifier("game-settings-page-\(page.title)")
            page.view.translatesAutoresizingMaskIntoConstraints = false
            pageHost.addSubview(page.view)
            NSLayoutConstraint.activate([
                page.view.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
                page.view.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
                page.view.topAnchor.constraint(equalTo: pageHost.topAnchor),
                page.view.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),
            ])
        }

        let footer = CyderSettingsFillView()
        footer.fill = .windowBackgroundColor
        footer.topLine = true
        footer.translatesAutoresizingMaskIntoConstraints = false
        let buttonBar = NSStackView(views: [launchButton, launchHint, cancelButton, confirmButton])
        buttonBar.orientation = .horizontal
        buttonBar.alignment = .centerY
        buttonBar.spacing = 8
        buttonBar.setCustomSpacing(12, after: launchHint)
        buttonBar.translatesAutoresizingMaskIntoConstraints = false
        launchHint.setContentHuggingPriority(.init(1), for: .horizontal)
        [launchButton, cancelButton, confirmButton].forEach {
            $0.setContentHuggingPriority(.required, for: .horizontal)
            $0.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        confirmButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        footer.addSubview(buttonBar)

        [header, pageHost, footer].forEach(content.addSubview)
        let inset = layout.pageInset
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: layout.headerHeight),
            icon.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: inset),
            icon.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -12),
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
            titleStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            titleStack.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: pageSwitcher.leadingAnchor, constant: -12),
            pageSwitcher.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -inset),
            pageSwitcher.centerYAnchor.constraint(equalTo: icon.centerYAnchor),

            pageHost.topAnchor.constraint(equalTo: header.bottomAnchor),
            pageHost.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pageHost.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pageHost.bottomAnchor.constraint(equalTo: footer.topAnchor),

            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 56),
            buttonBar.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: inset),
            buttonBar.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -inset),
            buttonBar.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])
        refreshProfileHeader()
        refreshOptionalTabs()
        refreshAppearance()
    }

    private func makeGeneralTab() -> NSView {
        let environmentField = fieldRow(
            "環境變數", multilineInput(environment),
            note: "以空白或換行分隔多組；值含空白請用引號。",
            information: "寫 KEY=value。可同行以空白分隔多組，也可換行；換行會當成空白。值含空白請用引號，例如 NAME=\"hello world\"。"
        )
        let argumentsField = fieldRow(
            "啟動選項", multilineInput(arguments),
            note: "直接接在遊戲執行指令後；含空白的參數可用引號包住。",
            information: "直接接在遊戲執行指令後；以空白分隔參數，含空白的參數可用引號包住。可換行書寫，換行視同空白。"
        )
        let rows: [NSView] = [
            row("自訂字體", customizeFonts, detail: "開啟後會出現「字體」分頁；關閉則跟隨偏好設定。"),
            row("滾輪相容", scrolling, detail: "同一 prefix 內同名 EXE 會共用滾輪設定；變更需重新啟動遊戲。",
                information: "選「跟隨全域設定」使用偏好設定的精準捲動開關；預設關閉，使用傳統捲動。傳統捲動可用於新楓之谷等遊戲；精準捲動保留細緻 delta。不自動套用會在下次啟動前還原 Cyder 保存的原值。同一 prefix 內同名 EXE 會共用設定；不同設定請使用獨立遊戲環境。需重新啟動遊戲生效。"),
        ]
        let sections = [section("啟動", [environmentField, argumentsField]), section("相容性", rows)]
        settingViews.append(contentsOf: [environmentField, argumentsField] + rows)
        return page(sections)
    }

    private func makeDisplayTab() -> NSView {
        let displayRows: [NSView] = [
            row("高解析度", retina, detail: "開啟時強制 Retina Mode 與 192 DPI；關閉則跟隨偏好設定。"),
            row("圖形轉譯", graphicsBackend, detail: "選「跟隨全域」會使用 Cyder 偏好設定的圖形後端。"),
            row("WineD3D 繪圖方式", wined3dRenderer, detailLabel: wined3dRendererNote,
                information: "只影響由 WineD3D 繪圖的遊戲，例如 DirectDraw 老遊戲。GDI 可降低 CPU 用量與耗電，但會停用 WineD3D 的 3D，3D 遊戲請用 OpenGL。放大時的鋸齒不會改變；要平滑放大請用下方的 cnc-ddraw。環境變數已填 WINE_D3D_CONFIG 時，以環境變數為準。下次啟動遊戲時生效。"),
        ]
        // DirectDraw: the toggle's row carries the live status; the last row
        // explains conflicts or failures and holds repair / re-check.
        let ddraw = directDraw
        let explanationWidth = CyderSettingsRowView.textWidth(
            besides: [ddraw.repair.fittingSize.width, ddraw.refresh.fittingSize.width],
            groupWidth: CyderGameOptionsLayout.groupWidth)
        ddraw.explanation.preferredMaxLayoutWidth = explanationWidth
        ddraw.explanation.setContentHuggingPriority(.init(1), for: .horizontal)
        ddraw.explanation.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let statusRow = CyderSettingsRowView(rowViews: [ddraw.explanation, ddraw.repair, ddraw.refresh])
        let directDrawRows: [NSView] = [
            row("cnc-ddraw", ddraw.toggle, detailLabel: ddraw.detail),
            row("縮放方式", ddraw.filter),
            row("畫面更新上限", ddraw.frameRate),
            statusRow,
        ]
        settingViews.append(contentsOf: displayRows)
        return page([section("畫面", displayRows), section("DirectDraw", directDrawRows)])
    }

    private func makeFontsTab() -> NSView {
        let rows: [NSView] = [
            row("細明體取代", fontMingLiu, detail: "選細明體表示不強制取代，需系統已安裝 MingLiU。"),
            row("宋體取代", fontSongti, detail: "選宋體時仍會寫入 Songti TC 以確保可讀性。"),
            row("字體平滑", smoothing, detail: "控制 Windows 字體平滑方式。"),
        ]
        settingViews.append(contentsOf: rows)
        return page([section("字體", rows)])
    }

    private func page(_ sections: [NSView]) -> NSView {
        let stack = NSStackView(views: sections)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.fillWidth()
        let container = CyderSettingsFlippedView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        let inset = CyderGameOptionsLayout.pageInset
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -16),
        ])
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = CyderSettingsLayout.pageFill
        scroll.documentView = container
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            container.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            container.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            container.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
        ])
        return scroll
    }

    private func section(_ title: String, _ rows: [NSView]) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = CyderDesign.Font.captionEmphasis
        heading.textColor = .secondaryLabelColor
        let headingRow = NSStackView(views: [heading])
        headingRow.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        let stack = NSStackView(views: [headingRow, CyderSettingsGroupView(rows: rows)])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.fillWidth()
        return stack
    }

    private func row(_ title: String, _ control: NSView, detail: String? = nil, information: String? = nil) -> NSView {
        row(title, control, detailLabel: detail.map(note), information: information)
    }

    /// A row with a title (an optional "?" with the full explanation, and an
    /// optional line under it) and a control on the trailing edge.
    private func row(_ title: String, _ control: NSView, detailLabel: NSTextField?, information: String? = nil) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = CyderDesign.Font.body
        control.setAccessibilityLabel(title)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let titleLine = NSStackView(views: [label] + (information.map { [CyderInformationButton(explanation: $0)] } ?? []))
        titleLine.spacing = 6
        let text = NSStackView(views: [titleLine] + (detailLabel.map { [$0] } ?? []))
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = CyderSettingsRowView(rowViews: [text, control])
        detailLabel?.preferredMaxLayoutWidth = CyderSettingsRowView.textWidth(
            besides: [control.fittingSize.width], groupWidth: CyderGameOptionsLayout.groupWidth)
        return row
    }

    /// A text field row: title (with "?"), a full-width input, a short note.
    private func fieldRow(_ title: String, _ input: NSView, note text: String, information: String) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = CyderDesign.Font.body
        let titleLine = NSStackView(views: [label, CyderInformationButton(explanation: information)])
        titleLine.spacing = 6
        let noteLabel = note(text)
        noteLabel.preferredMaxLayoutWidth = CyderSettingsRowView.textWidth(besides: [], groupWidth: CyderGameOptionsLayout.groupWidth)
        let stack = NSStackView(views: [titleLine, input, noteLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 10, left: CyderSettingsLayout.rowInset, bottom: 10, right: CyderSettingsLayout.rowInset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        input.translatesAutoresizingMaskIntoConstraints = false
        input.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: CyderSettingsLayout.rowInset).isActive = true
        input.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -CyderSettingsLayout.rowInset).isActive = true
        (input as? NSScrollView)?.documentView?.setAccessibilityLabel(title)
        return stack
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = CyderDesign.Font.caption
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        return label
    }

    /// The header line under the title: an independent profile shows a badge
    /// and the remove link; a shared one only says where its settings live.
    private func refreshProfileHeader() {
        profileBadge.isHidden = !independent
        removeProfileButton.isHidden = !independent
        profileSummary.stringValue = independent ? "專屬的 Windows 環境 ·" : "使用共用的 Windows 環境"
    }

    func selectPage(_ title: String) {
        guard pages.contains(where: { $0.title == title }) else { return }
        selectedPageTitle = title
        for page in pages { page.view.isHidden = page.title != title }
        let labels = visiblePageTitles
        if let index = labels.firstIndex(of: title) { pageSwitcher.selectedSegment = index }
        if let scroll = pages.first(where: { $0.title == title })?.view as? NSScrollView {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private var visiblePageTitles: [String] {
        customizeFonts.state == .on ? ["一般", "顯示", "字體"] : ["一般", "顯示"]
    }

    @objc private func pageSwitcherChanged() {
        let labels = visiblePageTitles
        guard labels.indices.contains(pageSwitcher.selectedSegment) else { return }
        selectPage(labels[pageSwitcher.selectedSegment])
    }

    /// 字體 is a page only while 自訂字體 is on; keep the current page if
    /// it is still there.
    private func refreshOptionalTabs() {
        let labels = visiblePageTitles
        pageSwitcher.segmentCount = labels.count
        for (index, label) in labels.enumerated() {
            pageSwitcher.setLabel(label, forSegment: index)
            pageSwitcher.setWidth(0, forSegment: index)
        }
        selectPage(labels.contains(selectedPageTitle) ? selectedPageTitle : "一般")
    }

    @objc private func customizeChanged() {
        refreshOptionalTabs()
    }

    private func refreshAppearance() {
        refreshCyderWindowBackground(window?.contentView)
        window?.contentView?.needsDisplay = true
    }

    private func multilineInput(_ textView: NSTextView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 44).isActive = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        return scroll
    }

    /// cnc-ddraw replaces the DirectDraw that WineD3D would draw, so the
    /// choice is kept but locked while cnc-ddraw is on.
    private func refreshWined3dRenderer() {
        wined3dRenderer.isEnabled = controlsEnabled && !directDraw.active
        wined3dRendererNote.stringValue = directDraw.active
            ? "已啟用 cnc-ddraw，此設定不會生效。"
            : "GDI 可降低 CPU 用量與耗電，但不支援 3D。"
    }

    private func setControlsEnabled(_ enabled: Bool) {
        controlsEnabled = enabled
        refreshWined3dRenderer()
        [customizeFonts, retina, graphicsBackend, fontMingLiu, fontSongti, smoothing, scrolling].forEach {
            $0.isEnabled = enabled
        }
        environment.isEditable = enabled
        arguments.isEditable = enabled
        settingViews.forEach { $0.alphaValue = enabled ? 1 : 0.52 }
    }

    @objc private func launchGame() {
        guard settingsReady, executableAvailable, !settingsInFlight, !directDraw.busy else { return }
        if let conflict = directDraw.rendererConflict {
            showAlert(title: "圖形轉譯設定互斥", message: conflict)
            return
        }
        // Testing is intentionally non-destructive: keep the draft window
        // open so the user can compare, adjust, and test again before Apply.
        onLaunch?(game.executableURL, currentRule())
    }

    @objc private func removeProfile() {
        guard settingsReady, independent, !settingsInFlight, !directDraw.busy else { return }
        let alert = NSAlert()
        alert.messageText = "移除「\(game.displayName)」的獨立設定？"
        alert.informativeText = "這會刪除專屬的 Windows 環境；遊戲檔案與遊戲庫項目不會刪除。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移除獨立設定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        setControlsEnabled(false)
        removeProfileButton.isEnabled = false
        stopModal(.OK)
        onRemoveProfile?(game.executableURL) { [weak self] succeeded in
            guard let self else { return }
            if succeeded {
                self.independent = false
                self.onSettingsChanged?()
                self.prepareForDisplay()
            } else {
                self.prepareForDisplay()
                self.showAlert(title: "移除失敗", message: "請查看錯誤訊息後再試。")
            }
        }
    }

    @objc private func graphicsBackendChanged() {
        refreshGraphicsControls()
    }

    @objc private func cancelSettings() {
        guard !directDraw.busy else { return }
        stopModal(.cancel)
    }

    @objc private func confirmSettings() {
        persistRule()
    }

    private func stopModal(_ response: NSApplication.ModalResponse) {
        directDraw.cancelPendingRead()
        if NSApp.modalWindow === window {
            NSApp.stopModal(withCode: response)
        }
    }

    private func currentRule() -> CyderExecutableSettings {
        var rule = settingsValue.perProfile[game.id] ?? CyderExecutableSettings()
        // Sync / power are global-only; clear any legacy per-game overrides.
        rule.msync = nil
        rule.esync = nil
        rule.powerMode = nil
        if retina.state == .on {
            rule.retinaMode = true
            rule.dpi = 192
        } else {
            rule.retinaMode = nil
            rule.dpi = nil
        }
        if customizeFonts.state == .on {
            rule.fontMingLiuTarget = cyderFontTarget(at: fontMingLiu.indexOfSelectedItem)
            rule.fontSongtiTarget = cyderFontTarget(at: fontSongti.indexOfSelectedItem)
            rule.fontSmoothing = smoothingValues[max(0, smoothing.indexOfSelectedItem)]
        } else {
            rule.fontMingLiuTarget = nil
            rule.fontSongtiTarget = nil
            rule.fontSmoothing = nil
        }
        rule.scrolling = CyderScrolling.gameSelection(scrolling.indexOfSelectedItem)
        rule.graphicsBackend = graphicsBackendOverride
        rule.wined3dRenderer = CyderWined3dRenderer.gameSelection(wined3dRenderer.indexOfSelectedItem)
        rule.dxvkFrameRate = nil
        rule.environment = parseEnvironment(environment.string)
        // Newlines in the multiline field are treated as whitespace separators.
        rule.arguments = parseArguments(
            arguments.string
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        )
        return rule
    }

    /// Accepts `KEY=value` pairs separated by spaces and/or newlines.
    /// Quoted values keep internal spaces: `NAME="hello world"`.
    private func parseEnvironment(_ text: String) -> [String: String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let characters = Array(normalized)
        var result: [String: String] = [:]
        var index = 0

        func skipWhitespace() {
            while index < characters.count && characters[index].isWhitespace {
                index += 1
            }
        }

        while index < characters.count {
            skipWhitespace()
            guard index < characters.count else { break }

            let keyStart = index
            let first = characters[index]
            guard first.isLetter || first == "_" else {
                while index < characters.count && !characters[index].isWhitespace {
                    index += 1
                }
                continue
            }
            index += 1
            while index < characters.count {
                let character = characters[index]
                if character.isLetter || character.isNumber || character == "_" {
                    index += 1
                } else {
                    break
                }
            }
            let key = String(characters[keyStart..<index])
            guard index < characters.count, characters[index] == "=" else { continue }
            index += 1

            let value: String
            if index < characters.count, characters[index] == "\"" {
                index += 1
                var buffer = ""
                while index < characters.count {
                    let character = characters[index]
                    if character == "\\" {
                        let next = index + 1
                        if next < characters.count {
                            buffer.append(characters[next])
                            index = next + 1
                        } else {
                            index = next
                        }
                    } else if character == "\"" {
                        index += 1
                        break
                    } else {
                        buffer.append(character)
                        index += 1
                    }
                }
                value = buffer
            } else {
                let valueStart = index
                while index < characters.count && !characters[index].isWhitespace {
                    index += 1
                }
                value = String(characters[valueStart..<index])
            }
            if !key.isEmpty {
                result[key] = value
            }
        }
        return result
    }

    private func formatArguments(_ values: [String]) -> String {
        values.map { value in
            guard !value.isEmpty else { return "\"\"" }
            let needsQuotes = value.rangeOfCharacter(from: .whitespacesAndNewlines) != nil
                || value.contains("\\")
                || value.contains("\"")
                || value.contains("'")
            guard needsQuotes else { return value }
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }.joined(separator: " ")
    }

    private func parseArguments(_ text: String) -> [String] {
        let characters = Array(text)
        var result: [String] = []
        var current = ""
        var quote: Character?
        var tokenStarted = false
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                    tokenStarted = true
                } else if character == "\\",
                          index + 1 < characters.count,
                          ["\\", "\"", "'"].contains(characters[index + 1]) {
                    current.append(characters[index + 1])
                    index += 1
                    tokenStarted = true
                } else {
                    current.append(character)
                    tokenStarted = true
                }
            } else if character == "\"" || character == "'" {
                quote = character
                tokenStarted = true
            } else if character.isWhitespace {
                if tokenStarted {
                    result.append(current)
                    current.removeAll(keepingCapacity: true)
                    tokenStarted = false
                }
            } else if character == "\\",
                      index + 1 < characters.count,
                      ["\\", "\"", "'"].contains(characters[index + 1]) {
                current.append(characters[index + 1])
                index += 1
                tokenStarted = true
            } else {
                current.append(character)
                tokenStarted = true
            }
            index += 1
        }
        if tokenStarted { result.append(current) }
        return result
    }

    private func persistRule() {
        guard settingsReady, !settingsInFlight, !directDraw.busy else { return }
        if let conflict = directDraw.rendererConflict {
            showAlert(title: "圖形轉譯設定互斥", message: conflict)
            return
        }
        var draft = settingsValue
        draft.perProfile[game.id] = currentRule()
        let patch = CyderSettingsPatch(before: settingsValue, after: draft)
        settingsInFlight = true
        let generation = settingsViewGeneration
        confirmButton.isEnabled = false
        setControlsEnabled(false); launchButton.isEnabled = false
        launchHint.stringValue = "正在儲存…"
        settingsAccess.perform({ store in try store.apply(patch); return store.value }) { [weak self] update in
            guard let self else { return }
            if case .ready = update { self.settingsInFlight = false }
            if case .failed = update { self.settingsInFlight = false }
            guard self.settingsViewGeneration == generation else { return }
            switch update {
            case .ready(let value):
                self.settingsInFlight = false; self.settingsValue = value
                self.confirmButton.isEnabled = true
                self.onSettingsChanged?()
                self.stopModal(.OK)
            case .unconfirmed: self.launchHint.stringValue = "儲存尚未確認；關閉視窗不代表取消。"
            case .busy:
                self.settingsInFlight = false; self.confirmButton.isEnabled = true
                self.setControlsEnabled(self.executableAvailable); self.launchButton.isEnabled = self.executableAvailable
                self.launchHint.stringValue = "另一項設定操作仍在進行；請稍後套用。"
            case .failed:
                self.settingsInFlight = false; self.confirmButton.isEnabled = true
                self.setControlsEnabled(self.executableAvailable); self.launchButton.isEnabled = self.executableAvailable
                self.launchHint.stringValue = "無法儲存或設定已被其他視窗修改；草稿仍保留。"
            }
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    private var smoothingValues: [String] { ["off", "grayscale", "cleartype-rgb"] }

    private var supportsD3DMetalOS: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14
    }

    private var canSelectD3DMetal: Bool {
        supportsD3DMetalOS && presentation.hasD3DMetal
    }

    /// DXMT raises the OS floor to macOS 15 (Sequoia); it does not share
    /// D3DMetal's macOS 14 floor.
    private var supportsDxmtOS: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 15
    }

    private var canSelectDxmt: Bool {
        supportsDxmtOS && presentation.hasDxmt
    }

    private var canSelectDxvk: Bool {
        presentation.hasDxvk
    }

    private var graphicsBackendTitles: [String] {
        return ["跟隨全域", "預設", "D3DMetal", "DXMT", "DXVK", "WineD3D"]
    }

    // Index map (shared by OEM and official): 0 nil/follow, 1 default, 2 d3dmetal, 3 dxmt, 4 dxvk, 5 wined3d.
    private func updateD3DMetalMenuItemAvailability() {
        guard let item = graphicsBackend.item(at: 2) else { return }
        item.isEnabled = canSelectD3DMetal
        if !supportsD3DMetalOS {
            item.toolTip = "需要 macOS 14+"
        } else if !presentation.hasD3DMetal {
            item.toolTip = "需要本機 CrossOver 或已安裝的評估版 GPTK"
        } else {
            item.toolTip = nil
        }
    }

    private func updateDxmtMenuItemAvailability() {
        guard let item = graphicsBackend.item(at: 3) else { return }
        item.isEnabled = canSelectDxmt
        if !supportsDxmtOS {
            item.toolTip = "需要 macOS 15+"
        } else if !presentation.hasDxmt {
            item.toolTip = "需要支援 DXMT 的 GPU（Metal GPU Family Mac 2）與已安裝的 DXMT 圖形元件"
        } else {
            item.toolTip = nil
        }
    }

    private func updateDxvkMenuItemAvailability() {
        guard let item = graphicsBackend.item(at: 4) else { return }
        item.isEnabled = canSelectDxvk
        if !canSelectDxvk {
            item.toolTip = "需要已安裝的 DXVK 圖形元件"
        } else {
            item.toolTip = nil
        }
    }

    private var graphicsBackendOverride: CyderGraphicsBackend? {
        switch graphicsBackend.indexOfSelectedItem {
        case 1: return .default
        case 2: return canSelectD3DMetal ? .d3dmetal : nil
        case 3: return canSelectDxmt ? .dxmt : nil
        case 4: return canSelectDxvk ? .dxvk : nil
        case 5: return .wined3d
        default: return nil
        }
    }

    private func graphicsBackendIndex(_ value: CyderGraphicsBackend?) -> Int {
        guard let value else { return 0 }
        switch value {
        case .default: return 1
        case .d3dmetal: return canSelectD3DMetal ? 2 : 0
        case .dxmt: return canSelectDxmt ? 3 : 0
        case .dxvk: return canSelectDxvk ? 4 : 0
        case .wined3d: return 5
        }
    }

    private func refreshGraphicsControls() {
        directDraw.refreshBackend()
        updateD3DMetalMenuItemAvailability()
        updateDxmtMenuItemAvailability()
        updateDxvkMenuItemAvailability()
    }

    private func cyderFontTargetIndex(_ target: String) -> Int {
        cyderFontTargetIDs.firstIndex(of: target) ?? 1
    }

    private func cyderFontTarget(at index: Int) -> String {
        cyderFontTargetIDs[max(0, min(index, cyderFontTargetIDs.count - 1))]
    }
}

final class CyderGameLibraryWindowController: NSWindowController, NSWindowDelegate, NSCollectionViewDataSource, NSCollectionViewDelegate {
    var onLaunch: ((URL, CyderExecutableSettings?) -> Void)?
    var onRemoveProfile: ((URL, @escaping (Bool) -> Void) -> Void)?
    var onOpenPreferences: (() -> Void)?
    var onPrepareEnvironment: (() -> Void)?
    var onClose: (() -> Void)?

    var isGameSettingsVisible: Bool { gameSettingsController?.window?.isVisible == true }

    private var loader = CyderLibraryLoader()
    private var readOnly = false
    private var hasSnapshot = false
    private let loadStatus = NSTextField(labelWithString: "")
    private let environmentStatus = NSTextField(wrappingLabelWithString: "正在確認環境狀態…")
    private let environmentButton = NSButton()
    private let environmentProgress = NSProgressIndicator()
    private let environmentControls = NSStackView()
    private let statusPill = CyderStatusPillView()
    private let statusDot = CyderStatusDotView()
    private var programActivity = CyderLifecycle.ProgramActivity()
    private var environmentState = CyderEnvironmentReadinessObserver.State.checking
    private let recoveryNotice = NSStackView()
    private var recoveryHeight: NSLayoutConstraint?

    private var environmentBusy: Bool {
        guard !readOnly else { return false }
        switch environmentState { case .checking, .preparing, .current(.notPrepared): return true; default: return false }
    }
    private var canInteract: Bool { !environmentBusy && !isQuiescing }
    private var canMutate: Bool { canInteract && !readOnly }

    func updateEnvironmentState(_ state: CyderEnvironmentReadinessObserver.State) {
        environmentState = state
        let presentation = state.initialization
        let progressMessage = state == .current(.notPrepared) ? "正在初始化環境…" : presentation.message
        environmentStatus.stringValue = readOnly ? "目前僅可瀏覽；啟動與修改暫不可用" : (progressMessage ?? "")
        environmentStatus.isHidden = !readOnly && progressMessage == nil
        environmentStatus.textColor = state.isFailed && !readOnly ? CyderDesign.Role.danger : .secondaryLabelColor
        environmentStatus.toolTip = environmentStatus.stringValue
        let engineUpdate = state == .current(.needsUpdate)
        environmentButton.title = engineUpdate ? "有可用的引擎更新" : (state == .current(.needsBootstrapUpdate) ? "完成環境準備" : "重新檢查")
        if case .failed = state { environmentButton.title = "重試" }
        environmentButton.isBordered = !engineUpdate
        environmentButton.contentTintColor = engineUpdate ? .systemYellow : nil
        environmentButton.isHidden = readOnly || !presentation.showsButton || environmentBusy
        environmentButton.isEnabled = canMutate && presentation.canInitialize
        environmentProgress.isHidden = readOnly || !environmentBusy
        if environmentBusy && !readOnly { environmentProgress.startAnimation(nil) }
        else { environmentProgress.stopAnimation(nil) }
        environmentControls.isHidden = !readOnly && progressMessage == nil && !presentation.showsButton
        refreshStatusPill()
        refreshInteractionAvailability()
    }

    /// One capsule for environment and program status. An environment state
    /// that needs attention always shows; the program count joins it when
    /// something runs, and an idle, ready library reads 環境已就緒.
    private func refreshStatusPill() {
        let environmentShown = !environmentControls.isHidden
        let idle = programActivity == CyderLifecycle.ProgramActivity()
        activityStatus.stringValue = idle ? "環境已就緒" : programActivity.summary
        activityStatus.toolTip = idle ? nil : programActivity.summary
        activityStatus.setAccessibilityLabel(idle ? "環境已就緒" : "Windows 程式狀態，" + programActivity.summary)
        activityStatus.isHidden = idle && environmentShown
        let busy = !environmentProgress.isHidden
        statusDot.isHidden = busy
        if readOnly { statusDot.color = .tertiaryLabelColor }
        else if environmentState.isFailed { statusDot.color = .systemRed }
        else if environmentShown { statusDot.color = .systemOrange }
        else if programActivity.running > 0 || idle { statusDot.color = .systemGreen }
        else { statusDot.color = .tertiaryLabelColor }
    }

    private func refreshInteractionAvailability() {
        toolbarPreferencesButton.isEnabled = canMutate
        toolbarRefreshButton.isEnabled = canInteract && !loader.isBusy
        toolbarAddButton.isEnabled = canMutate && !loader.isBusy
        emptyAddButton.isEnabled = canMutate && !loader.isBusy
        selectionOptionsButton.isEnabled = canMutate && selectedGame != nil
        selectionLaunchButton.isEnabled = canMutate && selectedGame != nil
        selectionEndButton.isEnabled = canInteract && !selectionEndButton.isHidden
        collectionView.isSelectable = canInteract
        collectionView.isInteractionEnabled = canInteract
        collectionView.visibleItems().forEach { ($0 as? CyderGameTileItem)?.setInteractionEnabled(canInteract) }
        recoveryNotice.subviews.compactMap { $0 as? NSControl }.forEach { $0.isEnabled = canInteract }
    }
    func showRecoveryNotice() { recoveryNotice.isHidden = false; recoveryHeight?.constant = 28 }
    @objc private func dismissRecoveryNotice() { guard canInteract else { return }; recoveryNotice.isHidden = true; recoveryHeight?.constant = 0 }
    @objc private func openRecoveryLogs() { guard canInteract else { return }; NSWorkspace.shared.open(CyderPaths.support.appendingPathComponent("Logs")) }
    @objc private func prepareEnvironment() {
        guard canMutate, environmentState.initialization.canInitialize,
              let onPrepareEnvironment else { return }
        // Disable synchronously, before the owner starts its asynchronous work.
        updateEnvironmentState(.preparing(environmentState == .current(.needsUpdate) ? "正在更新引擎…" : "正在初始化環境…"))
        onPrepareEnvironment()
    }

    private let iconStore = CyderGameIconStore.shared
    private let collectionView = CyderLibraryCollectionView()
    private let selectionRow = NSStackView()
    private let selectionBar = CyderSelectionBarView()
    private var selectionBarHeight: NSLayoutConstraint?
    private let selectionIcon = NSImageView()
    private let selectionTitle = NSTextField(labelWithString: "")
    private let selectionSubtitle = NSTextField(labelWithString: "")
    private let selectionOptionsButton = NSButton()
    private let selectionLaunchButton = NSButton()
    private let selectionEndButton = NSButton()
    /// The running launch of a game's executable, if any.
    var runningLaunch: ((URL) -> String?)?
    var onShowProgram: ((String) -> Void)?
    var onEndProgram: ((String) -> Void)?
    var onForceQuitProgram: ((String) -> Void)?
    var programClosePhase: ((String) -> CyderProgramControl.ClosePhase)?
    private var selectedRunningLaunch: String? { selectedGame.flatMap { runningLaunch?($0.executableURL) } }
    /// Follow the running state: 啟動遊戲 becomes 顯示, and 結束… appears.
    func refreshRunningState() {
        let launch = selectedRunningLaunch, running = launch != nil
        let phase = launch.flatMap { programClosePhase?($0) } ?? .none
        selectionLaunchButton.title = running ? "顯示" : "啟動遊戲"
        selectionLaunchButton.toolTip = running ? "這個遊戲正在執行；顯示它的視窗" : nil
        selectionEndButton.isHidden = !running
        // After a 結束 the program did not follow, offer 強制結束 (still confirmed).
        selectionEndButton.title = phase == .notResponding ? "強制結束…" : "結束…"
        selectionEndButton.toolTip = phase == .notResponding ? "立即結束，未儲存的進度會遺失；會先詢問。" : "像按下視窗的關閉鈕一樣結束；會先詢問。"
        let word = phase == .notResponding ? "沒有回應" : (phase == .closing ? "正在結束…" : "執行中")
        if let game = selectedGame {
            selectionTitle.stringValue = game.displayName
            selectionTitle.textColor = .labelColor
            selectionIcon.image = readOnly ? NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil) : iconStore.image(for: game)
            selectionIcon.isHidden = false
            if running {
                // Not colour alone: 沒有回應 also carries ▲ (spoken without it).
                selectionSubtitle.stringValue = phase == .notResponding ? "▲ " + word : word
                selectionSubtitle.setAccessibilityLabel(word)
                selectionSubtitle.textColor = phase == .notResponding ? CyderDesign.Role.warning : (phase == .closing ? .secondaryLabelColor : CyderDesign.Role.ready)
                selectionSubtitle.toolTip = nil
            } else {
                let path = (game.executablePath as NSString).abbreviatingWithTildeInPath
                selectionSubtitle.stringValue = independentIDs.contains(game.id) ? "獨立設定 · " + path : path
                selectionSubtitle.setAccessibilityLabel(nil)
                selectionSubtitle.textColor = .secondaryLabelColor
                selectionSubtitle.toolTip = game.executablePath
            }
        } else {
            selectionTitle.stringValue = games.isEmpty ? "" : "尚未選取遊戲"
            selectionTitle.textColor = .secondaryLabelColor
            selectionSubtitle.stringValue = games.isEmpty || readOnly ? "" : "按兩下遊戲即可啟動"
            selectionSubtitle.textColor = .tertiaryLabelColor
            selectionSubtitle.toolTip = nil
            selectionSubtitle.setAccessibilityLabel(nil)
            selectionIcon.image = nil
            selectionIcon.isHidden = true
        }
        selectionTitle.setAccessibilityLabel(running ? "\(selectionTitle.stringValue)，\(word)" : selectionTitle.stringValue)
        collectionView.visibleItems().forEach { item in
            guard let tile = item as? CyderGameTileItem, let path = collectionView.indexPath(for: item),
                  games.indices.contains(path.item) else { return }
            tile.setRunning(runningLaunch?(games[path.item].executableURL) != nil)
        }
        refreshInteractionAvailability()
    }
    @objc private func endSelection() {
        guard let launch = selectedRunningLaunch else { refreshRunningState(); return }
        if programClosePhase?(launch) == .notResponding { onForceQuitProgram?(launch) } else { onEndProgram?(launch) }
    }
    private let emptyAddButton = NSButton()
    private let emptyState = NSStackView()
    private var games: [CyderGameRecord] = []
    private var selectedGameID: String? {
        didSet {
            guard selectedGameID != oldValue, let id = selectedGameID,
                  let index = games.firstIndex(where: { $0.id == id }),
                  let item = collectionView.item(at: IndexPath(item: index, section: 0)) as? CyderGameTileItem else { return }
            item.revealGlow()
        }
    }
    private var independentIDs: Set<String> = []
    private var gameSettingsController: CyderGameSettingsWindowController?
    private var macLauncherInstallInProgress = false
    private var revealInProgress = false
    private var isQuiescing = false
    private var revealPresentation: UUID?
    private var installPresentation: UUID?
    var fileActionDeadline: TimeInterval = 5
    var fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    var revealInFinder: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var installMacLauncher: (CyderGameRecord, @escaping (Result<URL, Error>) -> Void) -> Void = {
        CyderMacLauncherInstaller.install(game: $0, completion: $1)
    }
    private let toolbarPreferencesButton = NSButton()
    private let toolbarRefreshButton = NSButton()
    private let toolbarAddButton = NSButton()
    private let activityStatus = NSTextField(labelWithString: "")
    func updateProgramActivity(_ activity: CyderLifecycle.ProgramActivity) {
        programActivity = activity
        refreshStatusPill()
    }
    convenience init(loader: CyderLibraryLoader? = nil, readOnly: Bool = false) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 420),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.init(window: window)
        self.readOnly = readOnly
        window.contentMinSize = NSSize(width: 500, height: 320)
        let loader = loader ?? CyderLibraryLoader(readOnly: readOnly)
        self.loader = loader
        loader.onUpdate = { [weak self] update in self?.apply(update) }
        window.collectionBehavior.insert(.fullScreenNone)
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        let appearanceRoot = CyderAppearanceView(frame: window.contentView?.bounds ?? .zero)
        appearanceRoot.autoresizingMask = [.width, .height]
        window.contentView = appearanceRoot
        buildUI()
        if readOnly {
            toolbarPreferencesButton.isEnabled = false
            toolbarAddButton.isEnabled = false
        }
        updateEnvironmentState(environmentState)
    }

    func windowWillClose(_ notification: Notification) {
        revealPresentation = nil; installPresentation = nil
        onClose?()
    }

    func prepareForDisplay() { loader.request() }

    func quiesce() {
        isQuiescing = true
        updateEnvironmentState(environmentState)
        updateSelectionRow()
        revealPresentation = nil; installPresentation = nil
        loader.quiesce()
    }

    private func apply(_ update: CyderLibraryLoader.Update) {
        precondition(Thread.isMainThread)
        switch update {
        case .loading: loadStatus.stringValue = "正在讀取遊戲庫…"
        case .unconfirmed: loadStatus.stringValue = readOnly ? "讀取時間較長；仍可退出" : "讀取時間較長；仍可開啟設定或退出"
        case .failed: loadStatus.stringValue = readOnly ? "暫時無法讀取遊戲庫；請重新整理" : "暫時無法讀取或儲存遊戲庫；請重新整理"
        case .ready(let snapshot):
            hasSnapshot = true
            games = snapshot.games; independentIDs = snapshot.independentIDs
            if let id = snapshot.selectedID { selectedGameID = id }
            if let id = selectedGameID, !games.contains(where: { $0.id == id }) { selectedGameID = nil }
            loadStatus.stringValue = ""
            ensureGameIcons()
        }
        reloadGrid()
        refreshInteractionAvailability()
    }

    /// Re-run extract after Wine bootstrap so tiles that opened during first-run
    /// setup are not stuck on placeholders until the user hits refresh.
    func retryMissingIcons() {
        guard window?.isVisible == true else { return }
        ensureGameIcons()
    }

    private func ensureGameIcons() {
        guard !readOnly else { return }
        iconStore.ensureExtracted(games: games) { [weak self] in
            self?.reloadGrid()
        }
    }

    private func buildUI() {
        guard let window, let content = window.contentView else { return }
        content.wantsLayer = true
        refreshCyderWindowBackground(content)
        if let appearanceRoot = content as? CyderAppearanceView {
            appearanceRoot.onAppearanceChanged = { [weak self] in self?.refreshAppearance() }
            appearanceRoot.acceptsDroppedFiles = { [weak self] in self?.droppedExecutable($0) != nil }
            appearanceRoot.onDropFiles = { [weak self] in self?.addDroppedFiles($0) == true }
            appearanceRoot.registerForDraggedTypes([.fileURL])
        }

        configureCollectionView()
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = collectionView
        scroll.translatesAutoresizingMaskIntoConstraints = false

        configureTitlebarButton(
            toolbarPreferencesButton,
            symbol: "gearshape",
            label: "偏好設定",
            action: #selector(openPreferences)
        )
        configureTitlebarButton(
            toolbarRefreshButton,
            symbol: "arrow.clockwise",
            label: "重新整理遊戲庫",
            action: #selector(refreshLibrary)
        )
        configureTitlebarButton(
            toolbarAddButton,
            symbol: "plus",
            label: "加入遊戲",
            action: #selector(addGame)
        )
        addCyderTitlebarButtons(
            to: window,
            buttons: [toolbarPreferencesButton, toolbarRefreshButton, toolbarAddButton],
            leading: statusPill
        )

        let emptyIcon = NSImageView(image: NSImage(systemSymbolName: "gamecontroller", accessibilityDescription: nil) ?? NSImage())
        emptyIcon.contentTintColor = .secondaryLabelColor
        emptyIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 34, weight: .regular)
        let emptyTitle = NSTextField(labelWithString: "尚未加入遊戲")
        emptyTitle.font = CyderDesign.Font.title
        let emptyDescription = NSTextField(labelWithString: "選擇 EXE 即可開始遊玩")
        emptyDescription.font = CyderDesign.Font.body
        emptyDescription.textColor = .secondaryLabelColor
        emptyAddButton.title = "加入遊戲"
        emptyAddButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "加入遊戲")
        emptyAddButton.target = self; emptyAddButton.action = #selector(addGame)
        emptyAddButton.imagePosition = .imageLeading
        emptyAddButton.bezelStyle = .rounded
        emptyAddButton.controlSize = .large
        emptyAddButton.bezelColor = .controlAccentColor
        let emptyDropHint = NSTextField(labelWithString: "也可以把 EXE 拖到這裡")
        emptyDropHint.font = CyderDesign.Font.caption
        emptyDropHint.textColor = .tertiaryLabelColor
        let emptyContent = NSStackView(views: [emptyIcon, emptyTitle, emptyDescription, emptyAddButton, emptyDropHint])
        emptyContent.orientation = .vertical
        emptyContent.alignment = .centerX
        emptyContent.spacing = 9
        emptyContent.setCustomSpacing(14, after: emptyDescription)
        emptyContent.setCustomSpacing(12, after: emptyAddButton)
        emptyContent.translatesAutoresizingMaskIntoConstraints = false
        let dropZone = CyderDropZoneView()
        dropZone.translatesAutoresizingMaskIntoConstraints = false
        dropZone.addSubview(emptyContent)
        NSLayoutConstraint.activate([
            emptyContent.topAnchor.constraint(equalTo: dropZone.topAnchor, constant: 28),
            emptyContent.bottomAnchor.constraint(equalTo: dropZone.bottomAnchor, constant: -24),
            emptyContent.leadingAnchor.constraint(equalTo: dropZone.leadingAnchor, constant: 40),
            emptyContent.trailingAnchor.constraint(equalTo: dropZone.trailingAnchor, constant: -40),
            dropZone.widthAnchor.constraint(greaterThanOrEqualToConstant: 300),
        ])
        emptyState.setViews([dropZone], in: .top)
        emptyState.orientation = .vertical
        emptyState.alignment = .centerX
        emptyState.isHidden = true
        emptyState.translatesAutoresizingMaskIntoConstraints = false

        loadStatus.font = CyderDesign.Font.caption
        loadStatus.textColor = .secondaryLabelColor
        loadStatus.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(loadStatus)

        selectionOptionsButton.title = "遊戲選項…"
        selectionOptionsButton.target = self; selectionOptionsButton.action = #selector(openSettingsForSelectedGame)
        selectionLaunchButton.title = "啟動遊戲"
        selectionLaunchButton.target = self; selectionLaunchButton.action = #selector(launchSelection)
        selectionEndButton.title = "結束…"
        selectionEndButton.target = self; selectionEndButton.action = #selector(endSelection)
        selectionEndButton.toolTip = "像按下視窗的關閉鈕一樣結束；會先詢問。"
        selectionEndButton.isHidden = true
        // NSButton() has no bezel style: macOS 26+ treats that as automatic,
        // older macOS draws a flat square box. Set it explicitly.
        for button in [selectionOptionsButton, selectionEndButton, selectionLaunchButton] {
            button.bezelStyle = .rounded
            button.controlSize = .large
        }
        // The one primary action. An accent bezel, not keyEquivalent "\r":
        // a key equivalent would fire before the grid's Return handling and
        // skip its key-repeat guard.
        selectionLaunchButton.bezelColor = .controlAccentColor
        selectionRow.setViews([selectionOptionsButton, selectionEndButton, selectionLaunchButton], in: .trailing)
        selectionRow.spacing = 8
        selectionRow.translatesAutoresizingMaskIntoConstraints = false

        selectionIcon.imageScaling = .scaleProportionallyUpOrDown
        selectionIcon.identifier = NSUserInterfaceItemIdentifier("library-selection-icon")
        selectionIcon.translatesAutoresizingMaskIntoConstraints = false
        selectionTitle.font = CyderDesign.Font.bodyEmphasis
        selectionTitle.lineBreakMode = .byTruncatingTail
        selectionSubtitle.font = CyderDesign.Font.caption
        selectionSubtitle.lineBreakMode = .byTruncatingMiddle
        for label in [selectionTitle, selectionSubtitle] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let selectionText = NSStackView(views: [selectionTitle, selectionSubtitle])
        selectionText.orientation = .vertical
        selectionText.alignment = .leading
        selectionText.spacing = 1
        selectionText.translatesAutoresizingMaskIntoConstraints = false
        selectionBar.translatesAutoresizingMaskIntoConstraints = false
        selectionBarHeight = selectionBar.heightAnchor.constraint(equalToConstant: 60)
        selectionBar.addSubview(selectionIcon)
        selectionBar.addSubview(selectionText)
        selectionBar.addSubview(selectionRow)
        content.addSubview(selectionBar)

        environmentStatus.font = CyderDesign.Font.caption
        environmentStatus.textColor = .secondaryLabelColor
        environmentStatus.maximumNumberOfLines = 1
        environmentStatus.lineBreakMode = .byTruncatingTail
        environmentStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        environmentButton.target = self; environmentButton.action = #selector(prepareEnvironment)
        environmentButton.bezelStyle = .rounded
        environmentButton.controlSize = .small
        environmentButton.font = CyderDesign.Font.caption
        environmentProgress.style = .spinning
        environmentProgress.controlSize = .small
        environmentProgress.setAccessibilityLabel("正在準備 Windows 環境")
        environmentProgress.widthAnchor.constraint(equalToConstant: 14).isActive = true
        environmentProgress.heightAnchor.constraint(equalToConstant: 14).isActive = true
        environmentControls.setViews([environmentProgress, environmentStatus, environmentButton], in: .leading)
        environmentControls.orientation = .horizontal; environmentControls.spacing = 6
        environmentControls.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        activityStatus.font = CyderDesign.Font.captionDigits
        activityStatus.textColor = .secondaryLabelColor
        activityStatus.maximumNumberOfLines = 1
        activityStatus.lineBreakMode = .byTruncatingTail
        activityStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Text keeps its full width while the title bar has room and
        // truncates (full text in the tooltip) only when it does not.
        for label in [environmentStatus, activityStatus] {
            label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(300), for: .horizontal)
        }
        let pillContent = NSStackView(views: [statusDot, environmentControls, activityStatus])
        pillContent.setHuggingPriority(.defaultLow, for: .horizontal)
        pillContent.orientation = .horizontal
        pillContent.alignment = .centerY
        pillContent.spacing = 7
        pillContent.translatesAutoresizingMaskIntoConstraints = false
        statusPill.addSubview(pillContent)
        NSLayoutConstraint.activate([
            statusPill.heightAnchor.constraint(equalToConstant: 22),
            pillContent.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 9),
            pillContent.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -10),
            pillContent.centerYAnchor.constraint(equalTo: statusPill.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])

        let recoveryLogs = NSButton(title: "上次未正常結束 · 查看記錄", target: self, action: #selector(openRecoveryLogs))
        recoveryLogs.bezelStyle = .rounded
        let dismissRecovery = NSButton(title: "關閉提示", target: self, action: #selector(dismissRecoveryNotice))
        dismissRecovery.bezelStyle = .rounded
        recoveryNotice.setViews([recoveryLogs, dismissRecovery], in: .leading)
        recoveryNotice.orientation = .horizontal; recoveryNotice.spacing = 8
        recoveryNotice.isHidden = true; recoveryNotice.translatesAutoresizingMaskIntoConstraints = false
        recoveryHeight = recoveryNotice.heightAnchor.constraint(equalToConstant: 0)
        content.addSubview(recoveryNotice)
        content.addSubview(scroll)
        content.addSubview(emptyState)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            recoveryNotice.topAnchor.constraint(equalTo: content.topAnchor, constant: 32),
            recoveryNotice.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            recoveryNotice.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -12),
            recoveryHeight!,
            scroll.topAnchor.constraint(equalTo: recoveryNotice.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: loadStatus.topAnchor, constant: -4),
            loadStatus.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            loadStatus.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            loadStatus.bottomAnchor.constraint(equalTo: selectionBar.topAnchor, constant: -4),
            selectionBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            selectionBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            selectionBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            selectionBarHeight!,
            selectionIcon.leadingAnchor.constraint(equalTo: selectionBar.leadingAnchor, constant: 14),
            selectionIcon.centerYAnchor.constraint(equalTo: selectionBar.centerYAnchor),
            selectionIcon.widthAnchor.constraint(equalToConstant: 36),
            selectionIcon.heightAnchor.constraint(equalToConstant: 36),
            selectionText.leadingAnchor.constraint(equalTo: selectionIcon.trailingAnchor, constant: 10),
            selectionText.centerYAnchor.constraint(equalTo: selectionBar.centerYAnchor),
            selectionText.trailingAnchor.constraint(lessThanOrEqualTo: selectionRow.leadingAnchor, constant: -12),
            selectionRow.trailingAnchor.constraint(equalTo: selectionBar.trailingAnchor, constant: -14),
            selectionRow.centerYAnchor.constraint(equalTo: selectionBar.centerYAnchor),
            emptyState.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyState.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.leadingAnchor, constant: 20),
            emptyState.trailingAnchor.constraint(lessThanOrEqualTo: scroll.trailingAnchor, constant: -20),
        ])
        selectionRow.setHuggingPriority(.required, for: .horizontal)
        selectionRow.setContentCompressionResistancePriority(.required, for: .horizontal)
        refreshStatusPill()
    }

    private func configureCollectionView() {
        collectionView.isSelectable = true
        collectionView.backgroundColors = [.clear]
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.setAccessibilityLabel("遊戲庫")
        collectionView.onLaunchSelection = { [weak self] in self?.launchSelection() }
        collectionView.register(CyderGameTileItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("CyderGameTileItem"))
        collectionView.collectionViewLayout = CyderFiveColumnGridLayout()
    }

    private func reloadGrid() {
        let selectedID = selectedGameID
        collectionView.reloadData()
        if let index = games.firstIndex(where: { $0.id == selectedID }) {
            selectGame(games[index])
        } else {
            selectedGameID = nil
            updateSelectionRow()
        }
        let isEmpty = games.isEmpty
        emptyState.isHidden = !isEmpty || !hasSnapshot
        collectionView.isHidden = isEmpty
        toolbarAddButton.isHidden = isEmpty && hasSnapshot
        // An empty library has nothing to select: its own 加入遊戲 is the action.
        selectionBar.isHidden = isEmpty && hasSnapshot
        selectionBarHeight?.constant = selectionBar.isHidden ? 0 : 60
        DispatchQueue.main.async { [weak self] in
            self?.collectionView.collectionViewLayout?.invalidateLayout()
        }
    }

    private func refreshAppearance() {
        refreshCyderWindowBackground(window?.contentView)
        collectionView.needsDisplay = true
        collectionView.visibleItems().forEach { $0.view.needsDisplay = true }
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { games.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let identifier = NSUserInterfaceItemIdentifier("CyderGameTileItem")
        let item = collectionView.makeItem(withIdentifier: identifier, for: indexPath) as! CyderGameTileItem
        let game = games[indexPath.item]
        item.onClick = { [weak self] in
            guard let self, self.canInteract else { return }
            self.selectGame(game)
            self.window?.makeFirstResponder(self.collectionView)
        }
        item.onDoubleClick = { [weak self] in self?.launch(game) }
        item.onContextMenu = { [weak self] in self?.contextMenu(for: game) }
        // image(for:) returns a PE logo or a neutral placeholder — never the
        // macOS generic EXE document icon — and schedules extraction when needed.
        item.configure(record: game, independent: independentIDs.contains(game.id), readOnly: readOnly, image: readOnly ? (NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil) ?? NSImage()) : iconStore.image(for: game))
        item.setInteractionEnabled(canInteract)
        item.isSelected = game.id == selectedGameID
        item.setRunning(runningLaunch?(game.executableURL) != nil)
        return item
    }

    private func selectGame(_ game: CyderGameRecord) {
        guard canInteract, let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        let paths: Set<IndexPath> = [IndexPath(item: index, section: 0)]
        if collectionView.selectionIndexPaths != paths { collectionView.selectionIndexPaths = paths }
        selectedGameID = game.id
        updateSelectionRow()
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard canInteract, let path = indexPaths.first, games.indices.contains(path.item) else { return }
        selectedGameID = games[path.item].id
        updateSelectionRow()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        guard canInteract, collectionView.selectionIndexPaths.isEmpty else { return }
        selectedGameID = nil
        updateSelectionRow()
    }

    private func updateSelectionRow() {
        selectionTitle.toolTip = selectedGame?.displayName
        refreshRunningState()
    }

    @objc private func launchSelection() {
        if let game = selectedGame { launch(game) }
    }

    private func contextMenu(for game: CyderGameRecord) -> NSMenu {
        guard canInteract else { return NSMenu() }
        selectGame(game)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let macAppTitle = game.macAppPath != nil
            ? "更新 macOS 應用程式"
            : "加入 macOS 應用程式"
        let macApp = menu.addItem(withTitle: macAppTitle, action: #selector(installMacAppForSelectedGame), keyEquivalent: "")
        macApp.target = self
        macApp.isEnabled = canMutate && !macLauncherInstallInProgress
        let options = menu.addItem(withTitle: "選項", action: #selector(openSettingsForSelectedGame), keyEquivalent: "")
        options.target = self
        options.isEnabled = canMutate
        let reveal = menu.addItem(withTitle: "顯示於 Finder", action: #selector(revealSelectedGameInFinder), keyEquivalent: "")
        reveal.target = self
        reveal.isEnabled = canInteract && !revealInProgress
        return menu
    }

    private func configureTitlebarButton(
        _ button: NSButton,
        symbol: String,
        label: String,
        action: Selector
    ) {
        button.title = ""
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        button.target = self
        button.action = action
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    @objc private func openPreferences() {
        guard canMutate else { return }
        onOpenPreferences?()
    }

    @objc private func refreshLibrary() { guard canInteract else { return }; prepareForDisplay() }

    @objc private func addGame() {
        guard canMutate, !loader.isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "加入遊戲"
        panel.message = "選擇 Windows 遊戲執行檔 (.exe)"
        panel.prompt = "加入"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if #available(macOS 11.0, *), let exeType = UTType(filenameExtension: "exe") {
            panel.allowedContentTypes = [exeType, .data]
        }
        guard panel.runModal() == .OK, canMutate, let url = panel.url else { return }
        loader.request(.add(url))
    }

    /// The one EXE a drop would add, under the same rules as 加入遊戲.
    private func droppedExecutable(_ urls: [URL]) -> URL? {
        // Not while the modal 遊戲選項 window is up: a drop bypasses buttons.
        guard canMutate, !loader.isBusy, gameSettingsController == nil, urls.count == 1, let url = urls.first,
              url.isFileURL, url.pathExtension.lowercased() == "exe" else { return nil }
        return url
    }

    /// Adds an EXE dropped on the window. Returns whether it was accepted.
    @discardableResult
    func addDroppedFiles(_ urls: [URL]) -> Bool {
        guard let url = droppedExecutable(urls) else { return false }
        return loader.request(.add(url))
    }

    private func launch(_ game: CyderGameRecord) {
        guard canMutate, games.contains(where: { $0.id == game.id }) else { return }
        // A running game is brought forward instead of started again.
        if let launch = runningLaunch?(game.executableURL) { onShowProgram?(launch); return }
        // The accepted launch path performs file validation off AppKit.
        onLaunch?(game.executableURL, nil)
        bounceLaunched(game)
    }

    /// Only the bottom bar's icon bounces: the launch progress window covers
    /// the tile within a frame of the press, so a tile bounce is never seen.
    private func bounceLaunched(_ game: CyderGameRecord) {
        if selectedGameID == game.id, !selectionIcon.isHidden {
            selectionIcon.wantsLayer = true
            CyderDesign.Motion.bounce(selectionIcon)
        }
    }

    @objc private func openSettingsForSelectedGame() {
        guard canMutate, let game = selectedGame else { return }
        let controller = CyderGameSettingsWindowController(game: game, independent: independentIDs.contains(game.id))
        controller.onLaunch = { [weak self] executable, settings in
            guard let self, self.canMutate else { return }
            self.onLaunch?(executable, settings)
        }
        controller.onRemoveProfile = { [weak self] executable, completion in
            guard let self, self.canMutate else { completion(false); return }
            self.onRemoveProfile?(executable) { succeeded in
                completion(succeeded)
                if succeeded { self.prepareForDisplay() }
            }
        }
        controller.onSettingsChanged = { [weak self] in self?.prepareForDisplay() }
        gameSettingsController = controller
        guard let libraryWindow = window, let settingsWindow = controller.window else { return }
        controller.showWindow(nil)
        let parentFrame = libraryWindow.frame
        let childSize = settingsWindow.frame.size
        settingsWindow.setFrameOrigin(NSPoint(
            x: parentFrame.midX - childSize.width / 2,
            y: parentFrame.midY - childSize.height / 2
        ))
        libraryWindow.addChildWindow(settingsWindow, ordered: .above)
        settingsWindow.makeKeyAndOrderFront(nil)
        _ = NSApp.runModal(for: settingsWindow)
        libraryWindow.removeChildWindow(settingsWindow)
        settingsWindow.orderOut(nil)
        settingsWindow.close()
        gameSettingsController = nil
        if libraryWindow.isVisible {
            libraryWindow.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func revealSelectedGameInFinder() {
        guard canInteract, !revealInProgress, let game = selectedGame else { return }
        let url = game.executableURL
        let presentation = UUID(), exists = fileExists
        revealInProgress = true; revealPresentation = presentation
        DispatchQueue.main.asyncAfter(deadline: .now() + fileActionDeadline) { [weak self] in
            guard let self, self.revealPresentation == presentation, !self.isQuiescing else { return }
            self.revealPresentation = nil
            self.loadStatus.stringValue = "檔案位置尚未確認；可先繼續使用，稍後再試"
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let available = exists(url.path)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.revealInProgress = false
                guard self.revealPresentation == presentation, !self.isQuiescing else { return }
                self.revealPresentation = nil
                guard self.canInteract, self.window?.isVisible == true, self.selectedGameID == game.id else { return }
                if available { self.loadStatus.stringValue = ""; self.revealInFinder([url]) }
                else { self.loadStatus.stringValue = "找不到遊戲：這個 EXE 已不在原本的位置" }
            }
        }
    }

    @objc private func installMacAppForSelectedGame() {
        guard canMutate, let game = selectedGame, !macLauncherInstallInProgress else { return }
        macLauncherInstallInProgress = true
        let updating = game.macAppPath != nil
        let presentation = UUID()
        installPresentation = presentation
        self.loadStatus.stringValue = "正在建立 macOS 應用程式…"
        DispatchQueue.main.asyncAfter(deadline: .now() + fileActionDeadline) { [weak self] in
            guard let self, self.installPresentation == presentation, !self.isQuiescing else { return }
            self.installPresentation = nil
            self.loadStatus.stringValue = "建立結果尚未確認；可先繼續使用，稍後在 Finder 檢查"
        }
        installMacLauncher(game) { [weak self] result in
            guard let self else { return }
            guard self.installPresentation == presentation, !self.isQuiescing else {
                self.macLauncherInstallInProgress = false
                return
            }
            switch result {
            case .success(let appURL):
                self.loader.request(.setMacApp(game.id, appURL.path)) { [weak self] saved in
                    guard let self else { return }
                    self.macLauncherInstallInProgress = false
                    guard self.installPresentation == presentation, !self.isQuiescing else { return }
                    self.installPresentation = nil
                    guard self.window?.isVisible == true else { return }
                    self.loadStatus.stringValue = ""
                    let persistFailed = !saved
                    let alert = NSAlert()
                    if persistFailed {
                        alert.messageText = updating ? "已更新應用程式，但未寫入遊戲庫" : "已建立應用程式，但未寫入遊戲庫"
                        alert.informativeText =
                            "\(appURL.path)\n\n可在 Finder 使用此捷徑，但遊戲庫可能仍顯示「加入 macOS 應用程式」。"
                        alert.alertStyle = .warning
                    } else {
                        alert.messageText = updating ? "已更新 macOS 應用程式" : "已加入 macOS 應用程式"
                        alert.informativeText =
                            "可在 Launchpad 或「\(CyderMacLauncherInstaller.outputDirectory().path)」找到 \(game.displayName)。"
                        alert.alertStyle = .informational
                    }
                    alert.addButton(withTitle: "在 Finder 中顯示")
                    alert.addButton(withTitle: "知道了")
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.activateFileViewerSelecting([appURL])
                    }
                }
            case .failure(let error):
                self.macLauncherInstallInProgress = false
                self.installPresentation = nil
                self.loadStatus.stringValue = ""
                self.showAlert(title: "無法建立 macOS 應用程式", message: error.localizedDescription)
            }
        }
    }

    private var selectedGame: CyderGameRecord? {
        guard let selectedGameID else { return nil }
        return games.first { $0.id == selectedGameID }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }
}
