import Cocoa
import Foundation

struct CyderWinetricksComponent {
    let title: String
    let verb: String
}

let cyderWinetricksComponentGroups: [(String, [CyderWinetricksComponent])] = [
    ("Legacy multimedia", [
        CyderWinetricksComponent(title: "Windows Media Player 9", verb: "wmp9"),
        CyderWinetricksComponent(title: "Quartz DirectShow", verb: "quartz"),
        CyderWinetricksComponent(title: "DirectShow Devenum", verb: "devenum"),
        CyderWinetricksComponent(title: "Visual Basic 6 Runtime", verb: "vb6run"),
    ]),
]

/// The Winetricks picker's checkbox list: as tall as its rows up to
/// `maxHeight`, then scrolling, with the first group at the top. A fixed-height
/// scroll view leaves a gap above a short list, because an unflipped document
/// view sits at the bottom of the clip view.
func cyderWinetricksPickerList(
    _ groups: [(String, [CyderWinetricksComponent])],
    width: CGFloat = 430, maxHeight: CGFloat = 310
) -> (view: NSScrollView, checkboxes: [(NSButton, String)]) {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    var checkboxes: [(NSButton, String)] = []
    for (index, (groupTitle, components)) in groups.enumerated() {
        if index > 0 {
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.heightAnchor.constraint(equalToConstant: 4).isActive = true
            stack.addArrangedSubview(spacer)
        }
        let group = NSTextField(labelWithString: groupTitle)
        group.font = CyderDesign.Font.captionEmphasis
        group.textColor = .secondaryLabelColor
        stack.addArrangedSubview(group)
        for component in components {
            let checkbox = NSButton(checkboxWithTitle: component.title, target: nil, action: nil)
            checkbox.font = CyderDesign.Font.body
            stack.addArrangedSubview(checkbox)
            checkboxes.append((checkbox, component.verb))
        }
    }
    let listWidth = width - 30
    stack.widthAnchor.constraint(equalToConstant: listWidth).isActive = true
    // Room below the last checkbox for its focus ring.
    let height = ceil(stack.fittingSize.height) + 4

    let document = CyderSettingsFlippedView(frame: NSRect(x: 0, y: 0, width: listWidth, height: height))
    document.addSubview(stack)
    stack.topAnchor.constraint(equalTo: document.topAnchor).isActive = true
    stack.leadingAnchor.constraint(equalTo: document.leadingAnchor).isActive = true

    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: min(height, maxHeight)))
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.documentView = document
    return (scroll, checkboxes)
}

/// Loaded with settings on the same bounded background owner, never by menu
/// validation or AppKit control construction.
struct CyderSettingsPresentation {
    var engineVersion = "尚未安裝"
    var hasD3DMetal = false
    var hasDxmt = false
    var hasDxvk = false
    var gptkStatus: String?
    var hasInstalledGptk = false
    var profiles: [CyderProfileRecord] = []
    var defaults = CyderSettings(fontMingLiuTarget: "songti")

    static func load() -> Self {
        var result = Self()
        let caps = CyderGraphicsCapabilities.current(engineRoot: CyderPaths.engine)
        result.hasD3DMetal = CyderGptk.preferredSource() != nil
        result.hasDxmt = caps.hasDxmt; result.hasDxvk = caps.hasDxvk
        result.engineVersion = CyderPaths.installedEngineVersion ?? "尚未安裝"
        result.gptkStatus = CyderGptk.activeInfo()?.statusLine
        result.hasInstalledGptk = FileManager.default.fileExists(atPath: CyderPaths.appleGptkRuntime.path)
        result.profiles = CyderProfileStore(root: CyderPaths.support).listRecords()
        result.defaults = .defaults
        return result
    }
}

private final class CyderSettingsBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) { NSColor.windowBackgroundColor.setFill(); dirtyRect.fill() }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

private extension NSAppearance {
    var cyderIsDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

/// Sizes and colours shared by the preferences pages (System Settings style:
/// sidebar, page header, titled groups of 44pt rows).
enum CyderSettingsLayout {
    static let windowSize = NSSize(width: 760, height: 560)
    static let sidebarWidth: CGFloat = 200
    static let headerHeight: CGFloat = 52
    static let pageInset = CyderDesign.Space.l
    static let rowInset = CyderDesign.Space.m
    static let rowMinHeight = CyderDesign.Space.rowHeight
    /// Width of a group on a page: the content column minus the page insets.
    static var groupWidth: CGFloat { windowSize.width - sidebarWidth - 1 - pageInset * 2 }
    static let pageFill = NSColor(name: nil) { appearance in
        appearance.cyderIsDark ? NSColor.windowBackgroundColor : NSColor(srgbRed: 0.969, green: 0.969, blue: 0.973, alpha: 1)
    }
    static let groupFill = NSColor(name: nil) { appearance in
        appearance.cyderIsDark ? NSColor(white: 1, alpha: 0.05) : .white
    }
    static let groupStroke = NSColor(name: nil) { appearance in
        appearance.cyderIsDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.07)
    }
    static let rowSeparator = NSColor(name: nil) { appearance in
        appearance.cyderIsDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.06)
    }
}

struct CyderSettingsPage { let view: NSView }

extension NSStackView {
    /// Make every arranged view as wide as this vertical stack (minus its
    /// edge insets). `alignment = .width` alone does not do it.
    func fillWidth() {
        for view in arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edgeInsets.left).isActive = true
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edgeInsets.right).isActive = true
        }
    }
}

final class CyderSettingsFlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class CyderSettingsFillView: NSView {
    var fill: NSColor = CyderSettingsLayout.pageFill { didSet { needsDisplay = true } }
    var bottomLine = false
    var topLine = false
    override func draw(_ dirtyRect: NSRect) {
        // Fill bounds, not dirtyRect: since macOS 14 views do not clip to
        // their bounds, and dirtyRect can cover the sidebar next to this view.
        fill.setFill(); bounds.intersection(dirtyRect).fill()
        CyderSettingsLayout.rowSeparator.setFill()
        if bottomLine {
            NSRect(x: 0, y: isFlipped ? bounds.maxY - 1 : 0, width: bounds.width, height: 1).fill()
        }
        if topLine {
            NSRect(x: 0, y: isFlipped ? 0 : bounds.maxY - 1, width: bounds.width, height: 1).fill()
        }
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// One row of a group: text on the leading side, a control on the trailing
/// side. A control's `superview` is the row, so hiding that superview hides
/// the whole row (refreshGraphicsControls relies on this).
final class CyderSettingsRowView: NSStackView {
    convenience init(rowViews views: [NSView], alignment: NSLayoutConstraint.Attribute = .centerY, verticalInset: CGFloat = 9) {
        self.init(frame: .zero)
        orientation = .horizontal
        self.alignment = alignment
        distribution = .fill
        spacing = 12
        edgeInsets = NSEdgeInsets(top: verticalInset, left: CyderSettingsLayout.rowInset, bottom: verticalInset, right: CyderSettingsLayout.rowInset)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: CyderSettingsLayout.rowMinHeight).isActive = true
        setRowViews(views)
    }

    /// Set the row's views. A stack view treats its top and bottom insets as
    /// optional when it centres its views, so tall text would spill out of
    /// the row; these required constraints keep the padding.
    func setRowViews(_ views: [NSView]) {
        setViews(views, in: .leading)
        for view in views {
            view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: edgeInsets.top).isActive = true
            view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -edgeInsets.bottom).isActive = true
        }
    }

    /// Line width left for the text column of a row in a group, given the
    /// widths of the other views in the row. The window has a fixed width,
    /// so this is known when the row is built.
    static func textWidth(besides others: [CGFloat], spacing: CGFloat = 12,
                          groupWidth: CGFloat = CyderSettingsLayout.groupWidth) -> CGFloat {
        groupWidth - CyderSettingsLayout.rowInset * 2
            - others.reduce(0, +) - spacing * CGFloat(others.count)
    }
}

/// A rounded group of rows. It draws its own fill, outline and the
/// separators between rows that are currently visible.
final class CyderSettingsGroupView: NSStackView {
    convenience init(rows: [NSView]) {
        self.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
        translatesAutoresizingMaskIntoConstraints = false
        setViews(rows, in: .top)
        fillWidth()
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: CyderDesign.Radius.group, yRadius: CyderDesign.Radius.group)
        CyderSettingsLayout.groupFill.setFill(); shape.fill()
        CyderSettingsLayout.groupStroke.setStroke(); shape.lineWidth = 1; shape.stroke()
        let visible = arrangedSubviews.filter { !$0.isHidden }
        CyderSettingsLayout.rowSeparator.setFill()
        for row in visible.dropFirst() {
            let y = isFlipped ? row.frame.minY : row.frame.maxY
            NSRect(x: CyderSettingsLayout.rowInset, y: y - 0.5, width: bounds.width - CyderSettingsLayout.rowInset * 2, height: 1).fill()
        }
    }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// A coloured 20pt square with a white SF Symbol, as in System Settings.
private final class CyderSettingsChipView: NSView {
    private let color: NSColor
    init(symbol: String, color: NSColor, size: CGFloat = 20) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
        let image = NSImageView()
        image.translatesAutoresizingMaskIntoConstraints = false
        image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size * 0.55, weight: .semibold))
        image.contentTintColor = .white
        addSubview(image)
        NSLayoutConstraint.activate([
            image.centerXAnchor.constraint(equalTo: centerXAnchor),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.width / 4, yRadius: bounds.width / 4).fill()
    }
}

/// A sidebar entry. Deliberately not an NSControl: the environment lock
/// disables every control in the window, and navigation must stay usable.
final class CyderSettingsNavItemView: NSView {
    let title: String
    var onSelect: (() -> Void)?
    var isSelected = false {
        didSet {
            needsDisplay = true
            label.font = isSelected ? CyderDesign.Font.bodyEmphasis : CyderDesign.Font.body
            setAccessibilitySelected(isSelected)
        }
    }
    private let label: NSTextField

    init(title: String, symbol: String, color: NSColor) {
        self.title = title
        label = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        label.font = CyderDesign.Font.body
        label.lineBreakMode = .byTruncatingTail
        let chip = CyderSettingsChipView(symbol: symbol, color: color)
        let stack = NSStackView(views: [chip, label])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard isSelected else { return }
        NSColor.labelColor.withAlphaComponent(effectiveAppearance.cyderIsDark ? 0.12 : 0.08).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: CyderDesign.Radius.control, yRadius: CyderDesign.Radius.control).fill()
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        // Keep keyboard focus on the sidebar so ↑/↓ continue from here.
        if let sidebar = superview { window?.makeFirstResponder(sidebar) }
        onSelect?()
    }
    override func accessibilityPerformPress() -> Bool { onSelect?(); return true }
}

/// The sidebar list. It takes keyboard focus so ↑/↓ move between pages.
private final class CyderSettingsSidebarView: NSStackView {
    var onMove: ((Int) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: onMove?(1)
        case 126: onMove?(-1)
        default: super.keyDown(with: event)
        }
    }
}

final class CyderSettingsWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onImmediateSave: ((_ registrySetting: String) async -> Bool)?
    /// Live Wine `reg add` with draft env; return true only after registry apply succeeds.
    var onApplyWhileRunning: ((_ draftEnvironment: [String: String]) async -> Bool)?
    /// Called with `true` for 完全重設, `false` for 修復.
    var onRepair: ((Bool) -> Void)?
    var onPrepareEnvironment: (() -> Void)?
    private var environmentState = CyderEnvironmentReadinessObserver.State.current(.ready)
    private var baseSettingsControlsEnabled = false
    private let environmentUpdateRow = CyderSettingsRowView(rowViews: [])
    private let environmentUpdateLabel = NSTextField(wrappingLabelWithString: "")
    private let environmentUpdateButton = NSButton()
    private let environmentProgress = NSProgressIndicator()
    private var environmentBusy: Bool {
        switch environmentState { case .preparing, .current(.notPrepared): return true; default: return false }
    }

    func updateEnvironmentState(_ state: CyderEnvironmentReadinessObserver.State) {
        let wasBusy = environmentBusy
        environmentState = state
        if wasBusy != environmentBusy {
            setSettingsControlsEnabled(baseSettingsControlsEnabled)
            if settingsReady {
                refreshGraphicsControls()
                setExecutableControlsEnabled(selectedProfileID != nil)
            }
        }
        refreshEnvironmentUpdateUI()
        enforceEnvironmentLock()
    }

    /// Refresh runtime facts only. Never reload persisted values over drafts.
    func environmentPreparationDidFinish() {
        refreshRuntimePresentation(completionMessage: nil)
    }

    private func refreshEnvironmentUpdateUI() {
        let message: String
        let title: String
        let visible: Bool
        switch environmentState {
        case .current(.needsUpdate):
            message = "有可用的引擎更新"; title = "更新"; visible = true
        case .current(.needsBootstrapUpdate):
            message = "環境準備記錄需要更新"; title = "完成準備"; visible = true
        case .current(.notPrepared):
            message = "正在初始化環境…"; title = "重新檢查"; visible = true
        case .current(.unknown):
            message = "暫時無法確認環境狀態"; title = "重新檢查"; visible = true
        case .failed(let reason): message = reason; title = "重試"; visible = true
        case .preparing(let progress): message = progress; title = "更新"; visible = true
        case .checking, .current(.ready): message = ""; title = "更新"; visible = false
        }
        environmentUpdateRow.isHidden = !visible
        environmentUpdateLabel.stringValue = message
        environmentUpdateLabel.toolTip = message
        environmentUpdateLabel.textColor = environmentState == .current(.needsUpdate) ? CyderDesign.Role.warning : .secondaryLabelColor
        environmentUpdateButton.title = title
        environmentUpdateButton.isHidden = environmentBusy
        environmentUpdateButton.isEnabled = settingsReady && !environmentBusy && environmentState.initialization.canInitialize && maintenanceToken == nil
        environmentProgress.isHidden = !environmentBusy
        if environmentBusy { environmentProgress.startAnimation(nil) } else { environmentProgress.stopAnimation(nil) }
    }

    @objc private func prepareEnvironment() {
        guard settingsReady, !environmentBusy, maintenanceToken == nil,
              environmentState.initialization.canInitialize, let onPrepareEnvironment else { return }
        updateEnvironmentState(.preparing(environmentState == .current(.needsUpdate) ? "正在更新引擎…" : "正在初始化環境…"))
        onPrepareEnvironment()
    }

    /// Reapply after background completions, which may update availability.
    private func enforceEnvironmentLock() {
        guard environmentBusy, let content = window?.contentView else { return }
        func visit(_ view: NSView) {
            if let control = view as? NSControl { control.isEnabled = false }
            view.subviews.forEach(visit)
        }
        visit(content)
    }
    var onCreateProfile: ((URL) -> Void)?
    var onOpenWinetricks: (([String]) -> Void)?
    var onExportLastGameLog: (() -> Void)?
    var onInspectComponents: (() -> Void)?
    var onCleanDebugLogs: (() -> Void)?
    var onScanURIHandlers: ((_ completion: @escaping (CyderURIHandlerRecord?, Bool) -> Void) -> Void)?
    var onEnableURIHandler: ((_ record: CyderURIHandlerRecord, _ completion: @escaping (Bool) -> Void) -> Void)?
    var onDisableURIHandler: (() -> Bool)?
    var onIsLinkAppDefault: (() -> Bool)?
    var onSaveStarted: (() -> Void)?
    var onSaveFailed: (() -> Void)?
    var onClose: (() -> Void)?
    var hasRunningExes: (() async -> Bool)?
    /// Stops all Cyder Wine processes (wineserver -k) and waits (-w). Returns true on success.
    var onStopAllWine: (() async -> Bool)?
    private var settingsValue = CyderSettings(fontMingLiuTarget: "songti")
    private var presentation = CyderSettingsPresentation()
    private var settingsReady = false
    private var settingsLoadInFlight = false
    private var loadGeneration = UUID()
    private var settingsAccess = CyderSettingsAccess.shared
    var maintenanceGate = CyderOperationGate()
    var runtimePresentationReader: () -> CyderSettingsPresentation = CyderSettingsPresentation.load
    private var maintenanceToken: UUID?
    private var maintenanceAcquisition: UUID?
    private var auxiliaryGeneration = UUID()
    private var presentationGeneration = UUID()
    private let applyButton = NSButton()
    private var wineIsRunning = false
    private let engineVersion = NSTextField(labelWithString: "")
    private let syncMode = NSPopUpButton()
    private let syncModeDescription = NSTextField(wrappingLabelWithString: "")
    private let wineLocale = NSPopUpButton()
    private let wineLocaleDescription = NSTextField(wrappingLabelWithString: "")
    private let retina = NSSwitch()
    private let dpi = NSPopUpButton()
    private let fontMingLiu = NSPopUpButton()
    private let fontSongti = NSPopUpButton()
    private let smoothing = NSPopUpButton()
    private let scrolling = NSSwitch()
    private let graphicsBackend = NSPopUpButton()
    private let dxvkFrameRate = NSPopUpButton()
    private let graphicsHud = NSPopUpButton()
    private let dxvkHudFrametimes = NSSwitch()
    private let d3dmetalStatus = NSTextField(labelWithString: "")
    private let gptkNote = NSTextField(wrappingLabelWithString: "")
    private let installGptkButton = NSButton()
    private let removeGptkButton = NSButton()
    private let stopAllWineButton = NSButton()
    private var settingsRevision = 0
    private var runningRefreshToken = UUID()
    private var explicitApplyInProgress = false
    private var prefixApplyPending = false
    private let wineDiagnostics = NSPopUpButton()
    private let maplestoryWZCache = NSSwitch()
    private let maplestoryWZPrefetch = NSSwitch()
    private let diagnosticsWarning = NSTextField(wrappingLabelWithString: "")
    private let executableList = NSPopUpButton()
    private let executableRecommendation = NSPopUpButton()
    private let executableName = NSTextField(labelWithString: "尚未選擇 EXE")
    private let executableSyncMode = NSPopUpButton()
    private let executableRetina = NSSwitch()
    private let executableDpi = NSPopUpButton()
    private let executablePowerMode = NSPopUpButton()
    private let executableFontMingLiu = NSPopUpButton()
    private let executableFontSongti = NSPopUpButton()
    private let executableSmoothing = NSPopUpButton()
    private let executableEnvironment = NSTextField()
    private let executableArguments = NSTextField()
    private var profileRecords: [String: CyderProfileRecord] = [:]
    private var selectedProfileID: String?
    private var profileDrafts: [String: CyderExecutableSettings] = [:]
    private var deletedProfiles: Set<String> = []
    private let status = NSTextField(wrappingLabelWithString: "正在讀取設定…")
    private let retrySettingsButton = NSButton(title: "重試", target: nil, action: nil)
    private var isDirty = false
    /// Every page stays in the view tree (unselected pages are hidden), so
    /// the environment lock and save paths reach controls on all pages.
    private var pages: [(title: String, view: NSView)] = []
    private var navItems: [CyderSettingsNavItemView] = []
    private let sidebar = CyderSettingsSidebarView()
    private let pageTitle = NSTextField(labelWithString: "")
    private let statusDot = NSView()
    private(set) var selectedPageTitle = ""
    private var graphicsBackendRadios: [(index: Int, radio: NSButton, reason: NSTextField)] = []
    private var gptkSection: NSView?
    /// Keeps a section's footer out of the layout while all of its notes are hidden.
    private var footerObservations: [NSKeyValueObservation] = []
    private var uriHandlerScanGeneration = 0
    private struct CyderURIHandlerRow {
        let record: CyderURIHandlerRecord
        var isLinkAppDefault: Bool
    }
    private var uriHandlerRows: [CyderURIHandlerRow] = []
    private let uriHandlerTable = NSTableView()
    private let uriHandlerStatusLabel = NSTextField(labelWithString: "開啟偏好設定時會在背景掃描 shared bottle。")
    private let uriHandlerProgress = NSProgressIndicator()
    private let uriHandlerRescanButton = NSButton()

    // Keep the production zero-argument entry explicit. Otherwise overload
    // resolution can select NSWindowController's inherited empty initializer
    // instead of the dependency-injected convenience initializer.
    convenience init() {
        self.init(settingsAccess: .shared)
    }

    convenience init(settingsAccess: CyderSettingsAccess) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: CyderSettingsLayout.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.init(window: window)
        self.settingsAccess = settingsAccess
        window.title = "Cyder 偏好設定"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        let background = CyderSettingsBackgroundView(frame: window.contentView?.bounds ?? .zero)
        background.autoresizingMask = [.width, .height]
        window.contentView = background
        buildUI()
        reload()
    }

    func windowWillClose(_ notification: Notification) {
        auxiliaryGeneration = UUID()
        presentationGeneration = UUID()
        maintenanceToken = nil
        if let id = maintenanceAcquisition { maintenanceGate.cancel(id); maintenanceAcquisition = nil }
        if NSApp.modalWindow === window {
            NSApp.stopModal()
        }
        onClose?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        true
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        let layout = CyderSettingsLayout.self

        // Sidebar: runs under the transparent title bar, like System Settings.
        let sidebarBackground = NSVisualEffectView()
        sidebarBackground.material = .sidebar
        sidebarBackground.blendingMode = .behindWindow
        sidebarBackground.state = .followsWindowActiveState
        sidebarBackground.translatesAutoresizingMaskIntoConstraints = false
        let sidebarEdge = CyderSettingsFillView()
        sidebarEdge.fill = .separatorColor
        sidebarEdge.translatesAutoresizingMaskIntoConstraints = false
        sidebar.orientation = .vertical
        sidebar.alignment = .width
        sidebar.spacing = 2
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.setAccessibilityElement(true)
        sidebar.setAccessibilityRole(.list)
        sidebar.setAccessibilityLabel("偏好設定分類")
        sidebar.onMove = { [weak self] step in self?.moveSelection(by: step) }
        sidebarBackground.addSubview(sidebar)

        // Content column: page header, then the selected page.
        let column = CyderSettingsFillView()
        column.translatesAutoresizingMaskIntoConstraints = false
        let header = CyderSettingsFillView()
        header.fill = NSColor.windowBackgroundColor
        header.bottomLine = true
        header.translatesAutoresizingMaskIntoConstraints = false
        pageTitle.font = CyderDesign.Font.title
        pageTitle.translatesAutoresizingMaskIntoConstraints = false
        pageTitle.setContentCompressionResistancePriority(.required, for: .horizontal)
        pageTitle.setAccessibilityRole(.staticText)

        status.font = CyderDesign.Font.caption
        status.textColor = .secondaryLabelColor
        status.alignment = .right
        // Two wrapped lines: the deferred-apply notice is an instruction and
        // must not collapse to one truncated line. Full text in the tooltip.
        status.maximumNumberOfLines = 2
        status.lineBreakMode = .byWordWrapping
        status.cell?.truncatesLastVisibleLine = true
        status.preferredMaxLayoutWidth = 300
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.translatesAutoresizingMaskIntoConstraints = false
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.setAccessibilityElement(false)

        applyButton.title = "套用設定"
        applyButton.bezelStyle = .rounded
        applyButton.controlSize = .small
        applyButton.target = self
        applyButton.action = #selector(applyRunningSettings)
        applyButton.translatesAutoresizingMaskIntoConstraints = false
        applyButton.isHidden = true
        retrySettingsButton.target = self
        retrySettingsButton.action = #selector(retrySettings)
        retrySettingsButton.bezelStyle = .rounded
        retrySettingsButton.controlSize = .small
        retrySettingsButton.isHidden = true
        retrySettingsButton.translatesAutoresizingMaskIntoConstraints = false
        let statusRow = NSStackView(views: [statusDot, status, retrySettingsButton, applyButton])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 6
        statusRow.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(pageTitle)
        header.addSubview(statusRow)

        let pageHost = NSView()
        pageHost.translatesAutoresizingMaskIntoConstraints = false
        column.addSubview(header)
        column.addSubview(pageHost)
        content.addSubview(sidebarBackground)
        content.addSubview(sidebarEdge)
        content.addSubview(column)

        let made: [(String, String, NSColor, () -> CyderSettingsPage)] = [
            ("一般", "gearshape.fill", .systemGray, makeGeneralTab),
            ("顯示", "display", .systemBlue, makeDisplayTab),
            ("字體", "f.cursive", .systemIndigo, makeFontsTab),
            ("圖形", "cpu", .systemOrange, makeGraphicsTab),
            ("進階", "wrench.and.screwdriver.fill", .systemBrown, makeAdvancedTab),
            ("URI 協定", "link", .systemTeal, makeURIHandlerTab),
            ("除錯", "ladybug.fill", .systemGreen, makeDiagnosticsTab),
        ]
        for (title, symbol, color, make) in made {
            let page = make()
            page.view.translatesAutoresizingMaskIntoConstraints = false
            page.view.identifier = NSUserInterfaceItemIdentifier("settings-page-" + title)
            page.view.isHidden = true
            pageHost.addSubview(page.view)
            NSLayoutConstraint.activate([
                page.view.topAnchor.constraint(equalTo: pageHost.topAnchor),
                page.view.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),
                page.view.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
                page.view.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
            ])
            pages.append((title, page.view))
            let item = CyderSettingsNavItemView(title: title, symbol: symbol, color: color)
            item.onSelect = { [weak self] in self?.selectPage(title) }
            navItems.append(item)
            sidebar.addArrangedSubview(item)
        }
        sidebar.fillWidth()

        NSLayoutConstraint.activate([
            sidebarBackground.topAnchor.constraint(equalTo: content.topAnchor),
            sidebarBackground.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sidebarBackground.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebarBackground.widthAnchor.constraint(equalToConstant: layout.sidebarWidth),
            sidebar.topAnchor.constraint(equalTo: sidebarBackground.topAnchor, constant: layout.headerHeight),
            sidebar.leadingAnchor.constraint(equalTo: sidebarBackground.leadingAnchor, constant: 10),
            sidebar.trailingAnchor.constraint(equalTo: sidebarBackground.trailingAnchor, constant: -10),
            sidebarEdge.topAnchor.constraint(equalTo: content.topAnchor),
            sidebarEdge.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sidebarEdge.leadingAnchor.constraint(equalTo: sidebarBackground.trailingAnchor),
            sidebarEdge.widthAnchor.constraint(equalToConstant: 1),
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: sidebarEdge.trailingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            header.topAnchor.constraint(equalTo: column.topAnchor),
            header.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: layout.headerHeight),
            pageTitle.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: layout.pageInset),
            pageTitle.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            statusRow.leadingAnchor.constraint(greaterThanOrEqualTo: pageTitle.trailingAnchor, constant: 16),
            statusRow.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -layout.pageInset),
            statusRow.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            pageHost.topAnchor.constraint(equalTo: header.bottomAnchor),
            pageHost.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            pageHost.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            pageHost.bottomAnchor.constraint(equalTo: column.bottomAnchor),
        ])
        retina.identifier = NSUserInterfaceItemIdentifier("settings-retina")
        window?.initialFirstResponder = sidebar
        selectPage("一般")
    }

    /// Shows one page. Other pages stay in the view tree, hidden.
    func selectPage(_ title: String) {
        guard let index = pages.firstIndex(where: { $0.title == title }) else { return }
        selectedPageTitle = title
        for (offset, page) in pages.enumerated() { page.view.isHidden = offset != index }
        for (offset, item) in navItems.enumerated() { item.isSelected = offset == index }
        pageTitle.stringValue = title
        (pages[index].view as? NSScrollView)?.contentView.scroll(to: .zero)
    }

    private func moveSelection(by step: Int) {
        guard let index = pages.firstIndex(where: { $0.title == selectedPageTitle }) else { return }
        let next = max(0, min(pages.count - 1, index + step))
        selectPage(pages[next].title)
    }

    private func makeGeneralTab() -> CyderSettingsPage {
        syncMode.addItems(withTitles: CyderSyncMode.allCases.map { $0.title })
        syncMode.target = self
        syncMode.action = #selector(syncModeChanged)
        configureNote(syncModeDescription)
        updateSyncModeDescription()
        engineVersion.font = CyderDesign.Font.body
        engineVersion.textColor = .secondaryLabelColor
        engineVersion.alignment = .right
        engineVersion.isSelectable = true
        refreshEngineVersionLabel()
        environmentUpdateLabel.font = CyderDesign.Font.caption
        environmentUpdateLabel.maximumNumberOfLines = 2
        environmentUpdateLabel.lineBreakMode = .byWordWrapping
        environmentUpdateLabel.cell?.truncatesLastVisibleLine = true
        environmentUpdateLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        environmentUpdateLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        environmentUpdateButton.target = self; environmentUpdateButton.action = #selector(prepareEnvironment)
        environmentUpdateButton.bezelStyle = .rounded
        environmentProgress.style = .spinning; environmentProgress.controlSize = .small
        environmentProgress.setAccessibilityLabel("正在準備 Windows 環境")
        environmentProgress.widthAnchor.constraint(equalToConstant: 16).isActive = true
        environmentProgress.heightAnchor.constraint(equalToConstant: 16).isActive = true
        environmentUpdateRow.setRowViews([environmentProgress, environmentUpdateLabel, environmentUpdateButton])
        environmentUpdateRow.spacing = 8
        environmentUpdateLabel.preferredMaxLayoutWidth = CyderSettingsLayout.groupWidth - 160
        refreshEnvironmentUpdateUI()
        wineLocale.removeAllItems()
        wineLocale.addItems(withTitles: CyderWineLocale.menuCases.map { $0.title })
        wineLocale.target = self
        wineLocale.action = #selector(wineLocaleChanged)
        configureNote(wineLocaleDescription)
        updateWineLocaleDescription()
        scrolling.identifier = NSUserInterfaceItemIdentifier("settings-scrolling")
        scrolling.target = self
        scrolling.action = #selector(scrollingChanged)
        return page([
            section("Windows 環境", [
                row("同步機制", syncMode, detail: syncModeDescription),
                row("Windows 語系", wineLocale, detail: wineLocaleDescription),
            ]),
            section("輸入", [
                row("精準捲動", scrolling, detail: note("啟用 macOS 平滑高解析度滾動，可能會造成滾動速度過快。")),
            ]),
            section("引擎", [
                row("引擎版本", engineVersion),
                environmentUpdateRow,
            ]),
        ])
    }

    @objc private func openWinetricks() {
        guard !environmentBusy else { return }
        let alert = NSAlert()
        alert.messageText = "選擇要安裝的 Windows 元件"
        alert.informativeText = "元件會安裝到 Cyder 的 shared prefix。VC++ Redistributable 與 .NET Desktop Runtime 請下載官方 Windows installer，再直接用 Cyder 開啟；此處保留需要 Wine 專用處理的元件。安裝前請先關閉所有遊戲。"
        alert.alertStyle = .informational

        let (scroll, checkboxes) = cyderWinetricksPickerList(cyderWinetricksComponentGroups)
        alert.accessoryView = scroll
        alert.addButton(withTitle: "安裝")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let verbs = checkboxes.compactMap { item in
            item.0.state == .on ? item.1 : nil
        }
        guard !verbs.isEmpty else {
            let empty = NSAlert()
            empty.messageText = "尚未選擇元件"
            empty.informativeText = "請至少選擇一個要安裝的 Windows 元件。"
            empty.addButton(withTitle: "好")
            empty.runModal()
            return
        }
        onOpenWinetricks?(verbs)
    }

    private func makeDisplayTab() -> CyderSettingsPage {
        retina.target = self
        retina.action = #selector(retinaChanged)
        dpi.addItems(withTitles: ["100%（96 DPI）", "125%（120 DPI）", "150%（144 DPI）", "175%（168 DPI）", "200%（192 DPI）", "250%（240 DPI）"])
        dpi.target = self
        dpi.action = #selector(dpiChanged)
        return page([
            section("解析度", [
                row("高解析度（Retina Mode）", retina),
                row("縮放比例 / DPI", dpi),
            ], footer: [
                note("建議使用高解析度模式與 200%。\n125%、150%、175%、250% 等非整數倍率，可能讓部分老遊戲的像素邊緣出現鋸齒或模糊。"),
            ]),
        ])
    }

    private func makeFontsTab() -> CyderSettingsPage {
        for popup in [fontMingLiu, fontSongti] {
            popup.addItems(withTitles: cyderFontTargetTitles)
        }
        fontMingLiu.target = self
        fontMingLiu.action = #selector(fontMingLiuChanged)
        fontSongti.target = self
        fontSongti.action = #selector(fontSongtiChanged)
        smoothing.addItems(withTitles: ["關閉", "灰階", "ClearType RGB"])
        smoothing.target = self
        smoothing.action = #selector(smoothingChanged)
        return page([
            section("字體取代", [
                row("細明體取代", fontMingLiu),
                row("宋體取代", fontSongti),
            ], footer: [
                note("Cyder 只設定 Wine 的字體替代規則，不會自動安裝受授權保護的字型。"),
            ]),
            section("顯示", [
                row("字體平滑", smoothing),
            ]),
        ])
    }

    private func makeGraphicsTab() -> CyderSettingsPage {
        graphicsBackend.addItems(withTitles: graphicsBackendTitles)
        // Availability comes from the loaded graphics capabilities, not action validation.
        graphicsBackend.menu?.autoenablesItems = false
        graphicsBackend.target = self
        graphicsBackend.action = #selector(graphicsBackendChanged)
        updateD3DMetalMenuItemAvailability()
        updateDxmtMenuItemAvailability()
        dxvkFrameRate.addItems(withTitles: ["60", "120", "144", "不限制"])
        dxvkFrameRate.target = self
        dxvkFrameRate.action = #selector(dxvkFrameRateChanged)
        graphicsHud.target = self
        graphicsHud.action = #selector(graphicsHudChanged)
        dxvkHudFrametimes.target = self
        dxvkHudFrametimes.action = #selector(dxvkHudFrametimesChanged)
        // The popup above stays the model (its menu items carry availability
        // and the reason a backend is unavailable); it is never shown. These
        // radio rows show every choice with its description and reason.
        var backendRows: [NSView] = []
        for (index, title) in graphicsBackendTitles.enumerated() {
            let radio = NSButton(radioButtonWithTitle: title, target: self, action: #selector(graphicsBackendRadioChanged(_:)))
            radio.tag = index
            radio.font = CyderDesign.Font.bodyMedium
            radio.identifier = NSUserInterfaceItemIdentifier("settings-graphics-backend-\(index)")
            let detail = NSTextField(wrappingLabelWithString: graphicsBackendHelp(graphicsBackendCase(at: index)))
            configureNote(detail)
            let reason = NSTextField(wrappingLabelWithString: "")
            configureNote(reason)
            reason.textColor = CyderDesign.Role.warning
            reason.isHidden = true
            let text = NSStackView(views: [radio, detail, reason])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 2
            text.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
            text.setContentHuggingPriority(.init(1), for: .horizontal)
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            for label in [detail, reason] {
                label.translatesAutoresizingMaskIntoConstraints = false
                label.leadingAnchor.constraint(equalTo: text.leadingAnchor, constant: 20).isActive = true
            }
            let row = CyderSettingsRowView(rowViews: [text], alignment: .top)
            for label in [detail, reason] { label.preferredMaxLayoutWidth = CyderSettingsRowView.textWidth(besides: []) - 20 }
            graphicsBackendRadios.append((index, radio, reason))
            backendRows.append(row)
        }
        d3dmetalStatus.textColor = .secondaryLabelColor
        d3dmetalStatus.font = CyderDesign.Font.body
        d3dmetalStatus.maximumNumberOfLines = 3
        d3dmetalStatus.lineBreakMode = .byWordWrapping
        d3dmetalStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        d3dmetalStatus.setContentHuggingPriority(.init(1), for: .horizontal)
        configureNote(gptkNote)
        gptkNote.preferredMaxLayoutWidth = CyderSettingsLayout.groupWidth - 8
        installGptkButton.title = "安裝 GPTK…"
        installGptkButton.target = self
        installGptkButton.action = #selector(installGptk)
        installGptkButton.bezelStyle = .rounded
        removeGptkButton.title = "移除已安裝 GPTK"
        removeGptkButton.bezelStyle = .rounded
        removeGptkButton.target = self
        removeGptkButton.action = #selector(removeGptk)
        let buttons = NSStackView(views: [installGptkButton, removeGptkButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.setContentHuggingPriority(.required, for: .horizontal)
        let gptkRow = CyderSettingsRowView(rowViews: [d3dmetalStatus, buttons])
        d3dmetalStatus.preferredMaxLayoutWidth = CyderSettingsLayout.groupWidth - 300
        let gptk = section("D3DMetal", [gptkRow], footer: [gptkNote])
        gptkSection = gptk
        return page([
            section("圖形轉譯", backendRows),
            section("幀率與 HUD", [
                row("限制幀率", dxvkFrameRate),
                row("顯示畫面流暢度", graphicsHud),
                row("顯示 frametimes", dxvkHudFrametimes, detail: note("只在選擇 DXVK HUD 時可用。")),
            ]),
            gptk,
        ])
    }

    private func makeAdvancedTab() -> CyderSettingsPage {
        maplestoryWZCache.target = self
        maplestoryWZCache.action = #selector(maplestoryWZCacheChanged)
        maplestoryWZPrefetch.target = self
        maplestoryWZPrefetch.action = #selector(maplestoryWZCacheChanged)
        stopAllWineButton.title = "全部關閉…"
        stopAllWineButton.bezelStyle = .rounded
        stopAllWineButton.target = self
        stopAllWineButton.action = #selector(stopAllWine)
        stopAllWineButton.identifier = NSUserInterfaceItemIdentifier("settings-stop-all-wine")
        return page([
            section("Windows 程序", [
                actionRow("關閉所有 Windows 程序", detail: "結束目前 Cyder 使用的 Wine 環境中所有遊戲與相關程序；會先詢問。",
                          symbol: "xmark.octagon.fill", color: .systemRed, button: stopAllWineButton),
            ]),
            section("Windows 環境", [
                actionRow("修復 Windows 遊戲環境", detail: "遊戲無法啟動或環境異常時使用。修復會保留已安裝的程式與存檔；仍無法解決時可選擇完全重設。",
                          symbol: "bandage.fill", color: .systemBlue,
                          button: actionButton("修復…", #selector(rebuildEnvironment))),
                actionRow("Winetricks 元件", detail: "安裝 WMP、Quartz、Devenum、VB6 等元件到共用的 Windows 環境。VC++ 與 .NET Desktop Runtime 請下載官方安裝程式透過 Cyder 執行",
                          symbol: "shippingbox.fill", color: .systemBrown,
                          button: actionButton("選擇元件…", #selector(openWinetricks))),
            ]),
            section("MapleStory", [
                row("MapleStory WZ 檔案讀取最佳化", maplestoryWZCache,
                    detail: note("快取並預先讀取 MapleStory 的唯讀 WZ 資料，減少登入後第一次打中怪物時的卡頓；如遇到異常請關閉。提示：進入地圖後先打一隻怪，剩下的停頓就不會發生在打王或組隊時")),
                row("預先讀取第一次打怪的資料", maplestoryWZPrefetch,
                    detail: note("實驗功能，需開啟上方的最佳化。記住上次第一次打中怪物時讀取的資料，下次進入地圖後先在背景讀好；遊戲更新後的第一次不會生效")),
            ]),
        ])
    }

    @available(macOS 11.0, *)
    private func makeURIHandlerTab() -> CyderSettingsPage {
        uriHandlerStatusLabel.font = CyderDesign.Font.caption
        uriHandlerStatusLabel.textColor = .secondaryLabelColor

        uriHandlerProgress.style = .spinning
        uriHandlerProgress.controlSize = .small
        uriHandlerProgress.isDisplayedWhenStopped = false
        uriHandlerProgress.isHidden = true

        uriHandlerRescanButton.title = "重新掃描"
        uriHandlerRescanButton.bezelStyle = .rounded
        uriHandlerRescanButton.target = self
        uriHandlerRescanButton.action = #selector(rescanURIHandlers)

        uriHandlerTable.headerView = NSTableHeaderView()
        uriHandlerTable.delegate = self
        uriHandlerTable.dataSource = self
        uriHandlerTable.rowHeight = 22
        uriHandlerTable.usesAlternatingRowBackgroundColors = true
        uriHandlerTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        uriHandlerTable.translatesAutoresizingMaskIntoConstraints = false

        for (id, title, width) in [
            ("enabled", "啟用", 44),
            ("uri", "URI", 110),
            ("exe", "EXE", 120),
            ("command", "命令", 180),
            ("version", "版本", 70),
        ] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = CGFloat(width)
            if id == "enabled" {
                let cell = NSButtonCell()
                cell.title = ""
                cell.setButtonType(.switch)
                column.dataCell = cell
            }
            uriHandlerTable.addTableColumn(column)
        }

        let tableScroll = NSScrollView()
        tableScroll.hasVerticalScroller = true
        tableScroll.autohidesScrollers = true
        tableScroll.documentView = uriHandlerTable
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        let loadingRow = NSStackView(views: [uriHandlerProgress, uriHandlerStatusLabel])
        loadingRow.orientation = .horizontal
        loadingRow.spacing = 8
        loadingRow.alignment = .centerY

        tableScroll.borderType = .noBorder
        tableScroll.drawsBackground = false
        tableScroll.setContentHuggingPriority(.init(1), for: .horizontal)
        loadingRow.setContentHuggingPriority(.init(1), for: .horizontal)
        let statusRow = CyderSettingsRowView(rowViews: [loadingRow, uriHandlerRescanButton])
        let tableRow = CyderSettingsRowView(rowViews: [tableScroll], verticalInset: 6)
        tableRow.edgeInsets.left = 6; tableRow.edgeInsets.right = 6
        tableScroll.heightAnchor.constraint(equalToConstant: 120).isActive = true
        return page([
            section("gamaniagames://", [statusRow, tableRow], footer: [
                note("啟用後，Cyder 會在「應用程式／Cyder」建立「gamania Games Manager」，由它開啟網頁上的 gamaniagames:// 連結；取消啟用會移除它。Cyder 本身不會登記這種連結。"),
            ]),
        ])
    }

    @available(macOS 11.0, *)
    @objc private func rescanURIHandlers() {
        guard !environmentBusy else { return }
        beginURIHandlerScan()
    }

    @available(macOS 11.0, *)
    private func beginURIHandlerScan() {
        guard !environmentBusy else { return }
        guard onScanURIHandlers != nil else {
            uriHandlerStatusLabel.stringValue = "Cyder 無法掃描 URI handler。"
            uriHandlerRows = []
            uriHandlerTable.reloadData()
            return
        }
        uriHandlerScanGeneration += 1
        let generation = uriHandlerScanGeneration
        uriHandlerProgress.isHidden = false
        uriHandlerProgress.startAnimation(nil)
        uriHandlerStatusLabel.stringValue = "掃描中…"
        uriHandlerTable.isEnabled = false
        uriHandlerRescanButton.isEnabled = false

        onScanURIHandlers? { [weak self] record, isLinkAppDefault in
            guard let self, generation == self.uriHandlerScanGeneration else { return }
            self.applyURIHandlerScanResult(record: record, isLinkAppDefault: isLinkAppDefault)
        }
    }

    @available(macOS 11.0, *)
    private func applyURIHandlerScanResult(record: CyderURIHandlerRecord?, isLinkAppDefault: Bool) {
        uriHandlerProgress.stopAnimation(nil)
        uriHandlerProgress.isHidden = true
        uriHandlerTable.isEnabled = !environmentBusy
        uriHandlerRescanButton.isEnabled = !environmentBusy

        if let record, record.status != "missing" {
            uriHandlerRows = [CyderURIHandlerRow(record: record, isLinkAppDefault: isLinkAppDefault)]
            uriHandlerStatusLabel.stringValue = record.isValid
                ? "共 1 個 URI handler"
                : "gamaniagames:// 註冊無效（\(record.status)）"
        } else {
            uriHandlerRows = []
            uriHandlerStatusLabel.stringValue = "尚未偵測到 gamaniagames://；請先在 shared bottle 安裝 gamania Games Manager。"
        }
        uriHandlerTable.reloadData()
    }

    @available(macOS 11.0, *)
    func refreshURIHandlerCheckboxState() {
        let isDefault = onIsLinkAppDefault?() ?? false
        guard !uriHandlerRows.isEmpty else { return }
        uriHandlerRows[0].isLinkAppDefault = isDefault
        uriHandlerTable.reloadData()
    }

    @available(macOS 11.0, *)
    func numberOfRows(in tableView: NSTableView) -> Int {
        uriHandlerRows.count
    }

    @available(macOS 11.0, *)
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard row < uriHandlerRows.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let item = uriHandlerRows[row]
        switch id {
        case "uri":
            return "\(item.record.scheme)://"
        case "exe":
            return item.record.executableName
        case "command":
            return item.record.windowsCommand
        case "version":
            return item.record.version.isEmpty ? "—" : item.record.version
        case "enabled":
            return item.isLinkAppDefault
        default:
            return nil
        }
    }

    @available(macOS 11.0, *)
    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        guard !environmentBusy, tableColumn?.identifier.rawValue == "enabled",
              row < uriHandlerRows.count,
              let wantsEnabled = object as? Bool else { return }
        let record = uriHandlerRows[row].record
        if wantsEnabled {
            guard record.isValid else {
                refreshURIHandlerCheckboxState()
                return
            }
            uriHandlerTable.isEnabled = false
            onEnableURIHandler?(record) { [weak self] _ in
                guard let self else { return }
                self.uriHandlerTable.isEnabled = !self.environmentBusy
                self.refreshURIHandlerCheckboxState()
            }
            return
        } else {
            _ = onDisableURIHandler?()
        }
        refreshURIHandlerCheckboxState()
    }

    @available(macOS 11.0, *)
    func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool {
        guard !environmentBusy, tableColumn?.identifier.rawValue == "enabled", row < uriHandlerRows.count else { return false }
        let item = uriHandlerRows[row]
        return item.record.isValid || item.isLinkAppDefault
    }

    @available(macOS 11.0, *)
    func tableView(_ tableView: NSTableView, toolTipFor cell: NSCell, rect: NSRectPointer, tableColumn: NSTableColumn?, row: Int, mouseLocation: NSPoint) -> String {
        guard row < uriHandlerRows.count, tableColumn?.identifier.rawValue == "command" else { return "" }
        return uriHandlerRows[row].record.windowsCommand
    }

    private func makeDiagnosticsTab() -> CyderSettingsPage {
        wineDiagnostics.addItems(withTitles: ["安靜（預設）", "只記錄錯誤", "等待與凍結追蹤", "完整堆疊追蹤"])
        wineDiagnostics.target = self
        wineDiagnostics.action = #selector(wineDiagnosticsChanged)

        diagnosticsWarning.stringValue = "⚠ 除錯記錄會快速佔用磁碟空間，也可能讓遊戲變慢。問題重現後請切回「安靜」並清理記錄。"
        diagnosticsWarning.textColor = CyderDesign.Role.danger
        diagnosticsWarning.font = CyderDesign.Font.captionEmphasis
        diagnosticsWarning.preferredMaxLayoutWidth = CyderSettingsLayout.groupWidth - 8
        diagnosticsWarning.isHidden = true

        let reset = actionButton("恢復…", #selector(resetAll))
        reset.identifier = NSUserInterfaceItemIdentifier("settings-reset-all")
        return page([
            section("記錄", [
                row("Wine 診斷記錄", wineDiagnostics, detail: note("平時請保持「安靜」。遇到問題選「只記錄錯誤」；遊戲卡住或凍結選「等待與凍結追蹤」；「完整堆疊追蹤」記錄量最大，只在短時間重現當機時使用。")),
            ], footer: [diagnosticsWarning]),
            section("工具", [
                actionRow("檢查執行元件", detail: "檢查 Wine、DXVK 與 DXMT 的檔案是否完整，不會自動修復。",
                          symbol: "checkmark.seal.fill", color: .systemBlue,
                          button: actionButton("檢查…", #selector(inspectComponents))),
                actionRow("匯出上次遊戲記錄", detail: "匯出上次遊戲的記錄，方便回報問題。啟動失敗時，也可以直接複製錯誤視窗中的資訊。",
                          symbol: "square.and.arrow.up.fill", color: .systemGray,
                          button: actionButton("匯出…", #selector(exportLastGameLog))),
                actionRow("清理除錯記錄", detail: "刪除所有除錯與啟動記錄，不會影響遊戲或設定。請先關閉遊戲。",
                          symbol: "trash.fill", color: .systemRed,
                          button: actionButton("清理…", #selector(cleanDebugLogs))),
                actionRow("全部恢復預設值", detail: "把所有偏好設定恢復為預設值，不會刪除遊戲所需元件、遊戲或個人檔案；會先詢問。",
                          symbol: "arrow.counterclockwise", color: .systemGray,
                          button: reset),
            ]),
        ])
    }

    /// A page: a scrolling column of sections on the page background.
    private func page(_ sections: [NSView]) -> CyderSettingsPage {
        let stack = NSStackView(views: sections)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.fillWidth()
        let container = CyderSettingsFlippedView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        let inset = CyderSettingsLayout.pageInset
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -inset),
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
        return CyderSettingsPage(view: scroll)
    }

    /// A titled group of rows, with optional notes under it.
    private func section(_ title: String, _ rows: [NSView], footer: [NSView] = []) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = CyderDesign.Font.captionEmphasis
        heading.textColor = .secondaryLabelColor
        heading.setAccessibilityRole(.staticText)
        let headingRow = NSStackView(views: [heading])
        headingRow.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        let group = CyderSettingsGroupView(rows: rows)
        let footerStack = NSStackView(views: footer)
        footerStack.orientation = .vertical
        footerStack.alignment = .leading
        footerStack.spacing = 6
        footerStack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        for label in footer.compactMap({ $0 as? NSTextField }) {
            label.preferredMaxLayoutWidth = CyderSettingsLayout.groupWidth - 8
        }
        for view in footer {
            footerObservations.append(view.observe(\.isHidden, options: [.initial]) { [weak footerStack] _, _ in
                DispatchQueue.main.async {
                    guard let footerStack else { return }
                    footerStack.isHidden = footerStack.arrangedSubviews.allSatisfy(\.isHidden)
                }
            })
        }
        let stack = NSStackView(views: footer.isEmpty ? [headingRow, group] : [headingRow, group, footerStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.fillWidth()
        return stack
    }

    /// A row with a title (and an optional description under it) and a
    /// control aligned to the trailing edge.
    private func row(_ title: String, _ control: NSView, detail: NSView? = nil) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = CyderDesign.Font.body
        control.setAccessibilityLabel(title)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let text = NSStackView(views: [label] + (detail.map { [$0] } ?? []))
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = CyderSettingsRowView(rowViews: [text, control])
        if let detail = detail as? NSTextField {
            detail.preferredMaxLayoutWidth = CyderSettingsRowView.textWidth(besides: [control.fittingSize.width])
        }
        return row
    }

    /// A row that runs an action: icon, title, description, button.
    private func actionRow(_ title: String, detail: String, symbol: String, color: NSColor, button: NSButton) -> NSView {
        let chip = CyderSettingsChipView(symbol: symbol, color: color, size: 26)
        let label = NSTextField(labelWithString: title)
        label.font = CyderDesign.Font.body
        let description = NSTextField(wrappingLabelWithString: detail)
        configureNote(description)
        description.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let text = NSStackView(views: [label, description])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setAccessibilityLabel(title)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = CyderSettingsRowView(rowViews: [chip, text, button], verticalInset: 11)
        description.preferredMaxLayoutWidth = CyderSettingsRowView.textWidth(besides: [chip.fittingSize.width, button.fittingSize.width])
        return row
    }

    private func actionButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        configureNote(label)
        return label
    }

    private func configureNote(_ label: NSTextField) {
        label.textColor = .secondaryLabelColor
        label.font = CyderDesign.Font.caption
        label.maximumNumberOfLines = 0
        label.isSelectable = false
    }

    private func updateWineLocaleDescription() {
        let locale = CyderWineLocale(menuIndex: wineLocale.indexOfSelectedItem)
        wineLocaleDescription.stringValue = locale == .system
            ? "系統目前偵測為\(CyderWineLocale.detectedSystemLabel())"
            : "使用\(locale.title) (\(locale.rawValue))"
    }

    private func updateSyncModeDescription() {
        let index = max(0, min(syncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))
        syncModeDescription.stringValue = CyderSyncMode.allCases[index].description
    }

    private func refreshEngineVersionLabel() {
        engineVersion.stringValue = presentation.engineVersion
    }

    private func setSettingsControlsEnabled(_ enabled: Bool) {
        baseSettingsControlsEnabled = enabled
        var visited = Set<ObjectIdentifier>()
        func visit(_ view: NSView) {
            guard visited.insert(ObjectIdentifier(view)).inserted else { return }
            if let control = view as? NSControl, control !== status, control !== retrySettingsButton {
                let navigation: [Selector] = [#selector(inspectComponents), #selector(exportLastGameLog), #selector(cleanDebugLogs), #selector(stopAllWine)]
                control.isEnabled = !environmentBusy && (control.action.map { navigation.contains($0) } == true || enabled)
            }
            for child in view.subviews { visit(child) }
        }
        if let content = window?.contentView { visit(content) }
        retrySettingsButton.isEnabled = !environmentBusy
        refreshEnvironmentUpdateUI()
    }

    private func reload() {
        guard !settingsLoadInFlight else { return }
        settingsLoadInFlight = true
        let wasReady = settingsReady
        let token = UUID(); loadGeneration = token
        settingsReady = false
        setSettingsControlsEnabled(false)
        setNormalStatus("正在讀取設定…")
        settingsAccess.perform({ store in (store.value, CyderSettingsPresentation.load()) }) { [weak self] update in
            guard let self, self.loadGeneration == token else { return }
            switch update {
            case .ready(let result):
                self.settingsLoadInFlight = false
                self.settingsValue = result.0; self.presentation = result.1; self.settingsReady = true
                self.setSettingsControlsEnabled(true)
                self.applyLoadedSettings()
            case .unconfirmed: self.showSettingsIssue("讀取尚未確認；可關閉視窗，稍後再開啟。")
            case .busy:
                self.settingsLoadInFlight = false; self.settingsReady = wasReady
                self.setSettingsControlsEnabled(wasReady)
                if wasReady { self.refreshGraphicsControls() }
                self.showSettingsIssue("另一項設定操作仍在進行；請稍後重新開啟。")
            case .failed:
                self.settingsLoadInFlight = false
                self.showSettingsIssue("無法讀取設定；保留原檔，請檢查記錄。")
            }
        }
    }

    private func applyLoadedSettings() {
        let value = settingsValue
        syncMode.selectItem(at: CyderSyncMode(msync: value.msync, esync: value.esync ?? false).rawValue)
        updateSyncModeDescription()
        wineLocale.selectItem(at: value.wineLocale.menuIndex)
        updateWineLocaleDescription()
        scrolling.state = value.scrolling == .precise ? .on : .off
        retina.state = value.retinaMode ? .on : .off
        let dpiValues = [96, 120, 144, 168, 192, 240]
        dpi.selectItem(at: dpiValues.firstIndex(of: value.dpi) ?? 4)
        fontMingLiu.selectItem(at: cyderFontTargetIndex(value.fontMingLiuTarget))
        fontSongti.selectItem(at: cyderFontTargetIndex(value.fontSongtiTarget))
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        smoothing.selectItem(at: smoothingValues.firstIndex(of: value.fontSmoothing) ?? 2)
        graphicsBackend.selectItem(at: graphicsBackendIndex(value.graphicsBackend))
        dxvkFrameRate.selectItem(at: value.dxvkFrameRate.menuIndex)
        refreshEngineVersionLabel()
        rebuildGraphicsHudMenu(selecting: value.graphicsHud)
        dxvkHudFrametimes.state = value.dxvkHudFrametimes ? .on : .off
        switch value.wineDiagnostics {
        case .quiet: wineDiagnostics.selectItem(at: 0)
        case .errors: wineDiagnostics.selectItem(at: 1)
        case .sync: wineDiagnostics.selectItem(at: 2)
        case .unwind: wineDiagnostics.selectItem(at: 3)
        }
        maplestoryWZCache.state = value.maplestoryWZCache ? .on : .off
        maplestoryWZPrefetch.state = value.maplestoryWZPrefetch ? .on : .off
        diagnosticsWarning.isHidden = value.wineDiagnostics == .quiet
        refreshGraphicsControls()
        profileDrafts = value.perProfile
        profileRecords = Dictionary(uniqueKeysWithValues: presentation.profiles.map { ($0.profileId, $0) })
        deletedProfiles.removeAll()
        selectedProfileID = nil
        executableName.stringValue = "尚未選擇 EXE"
        refreshExecutableList()
        isDirty = false
        refreshRunningChrome()
    }

    func prepareForDisplay() {
        reload()
        if #available(macOS 11.0, *) {
            beginURIHandlerScan()
        }
    }

    private func refreshRunningChrome(persistPendingWhenIdle: Bool = false) {
        let token = UUID()
        runningRefreshToken = token
        let revision = settingsRevision
        Task { @MainActor [weak self] in
            guard let self else { return }
            let running = await self.hasRunningExes?() ?? true
            guard self.runningRefreshToken == token, self.settingsReady, self.settingsRevision == revision else { return }
            self.wineIsRunning = running
            if !running && persistPendingWhenIdle && self.deferredSettingsChanged() {
                self.saveImmediately(registrySetting: "all", deferredChange: true)
                return
            }
            if running && self.deferredSettingsChanged() { self.showDeferredSettingsNotice() }
            else { self.applyButton.isHidden = true; self.setNormalStatus() }
        }
    }

    @objc private func retrySettings() {
        guard !environmentBusy else { return }
        if settingsReady { saveImmediately(registrySetting: "all", deferredChange: true) }
        else { reload() }
    }

    private func showSettingsIssue(_ message: String) {
        setNormalStatus(message)
        retrySettingsButton.isHidden = false
    }

    private func setNormalStatus(_ message: String = "設定已儲存") {
        retrySettingsButton.isHidden = true
        showStatus(message)
    }

    /// Every header status change goes through here, so the green "saved"
    /// dot shows only beside a saved message.
    private func showStatus(_ message: String, color: NSColor = .secondaryLabelColor, bold: Bool = false) {
        status.stringValue = message
        status.toolTip = message
        status.textColor = color
        status.font = bold ? CyderDesign.Font.captionEmphasis : CyderDesign.Font.caption
        statusDot.isHidden = message != "設定已儲存" && message != "已儲存"
    }

    private func showDeferredSettingsNotice() {
        applyButton.isHidden = false
        showStatus("待套用：同步機制、高解析度、字體設定。請關閉所有 Windows 程序後按「套用設定」。", color: CyderDesign.Role.warning, bold: true)
    }

    private func saveImmediately(registrySetting: String? = nil, deferredChange: Bool = false) {
        guard settingsReady, !environmentBusy else { return }
        settingsRevision += 1
        let revision = settingsRevision
        Task { @MainActor [weak self] in
            await self?.saveImmediatelyAsync(registrySetting: registrySetting, deferredChange: deferredChange, revision: revision)
        }
    }

    @MainActor private func saveImmediatelyAsync(registrySetting: String?, deferredChange: Bool, revision: Int) async {
        let running = await hasRunningExes?() ?? true
        guard settingsRevision == revision, !environmentBusy else { return }
        wineIsRunning = running
        if running && deferredChange && deferredSettingsChanged() {
            isDirty = true
            showDeferredSettingsNotice()
            return
        }

        let requiresPrefixApply = !running && (prefixApplyPending || prefixSettingsChanged())
        isDirty = true
        guard await saveControls(persistDeferredSettings: !running, revision: revision, needsPrefixApply: requiresPrefixApply), settingsRevision == revision else { return }
        if !running && requiresPrefixApply {
            showStatus("正在套用設定…")
            let ok = await onImmediateSave?(registrySetting ?? "all") ?? false
            guard settingsRevision == revision else { return }
            prefixApplyPending = !ok
            if !ok {
                showSettingsIssue("設定已儲存，但無法更新 Windows 環境；可重試。")
                showStatus(status.stringValue, color: CyderDesign.Role.danger)
                return
            }
        }
        isDirty = deferredSettingsChanged()
        if running && isDirty {
            showDeferredSettingsNotice()
        } else {
            setNormalStatus()
        }
    }

    @objc private func applyRunningSettings() {
        guard !environmentBusy else { return }
        guard !explicitApplyInProgress else { return }
        explicitApplyInProgress = true
        settingsRevision += 1
        let revision = settingsRevision
        Task { @MainActor [weak self] in
            await self?.applyRunningSettingsAsync(revision: revision)
        }
    }

    @MainActor private func applyRunningSettingsAsync(revision: Int) async {
        defer { explicitApplyInProgress = false }
        wineIsRunning = await hasRunningExes?() ?? true
        guard settingsRevision == revision, !environmentBusy else { return }
        guard wineIsRunning else {
            // Wine exited while the window was open — fall back to immediate save.
            saveImmediately(registrySetting: "all", deferredChange: true)
            return
        }
        let draft = draftApplyEnvironment()
        showStatus("正在套用設定…")
        onSaveStarted?()
        let ok = await onApplyWhileRunning?(draft) ?? false
        onSaveFailed?() // clears setup chrome; success path still continues below
        guard settingsRevision == revision else { return }
        guard ok else {
            showStatus("無法寫入 Windows 環境；設定尚未儲存", color: CyderDesign.Role.danger)
            return
        }
        guard await saveControls(persistDeferredSettings: true, revision: revision), settingsRevision == revision else { return }
        prefixApplyPending = false
        isDirty = false
        applyButton.isHidden = true
        setNormalStatus("設定已儲存；關閉所有 Windows 程序後重新啟動才會生效。")
    }

    private func draftApplyEnvironment() -> [String: String] {
        let dpiValues = [96, 120, 144, 168, 192, 240]
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        let mode = CyderSyncMode.allCases[max(0, min(syncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))]
        return [
            "CYDER_FORCE_SETTINGS": "1",
            "CYDER_RETINA_MODE": retina.state == .on ? "1" : "0",
            "CYDER_DPI": String(dpiValues[max(0, dpi.indexOfSelectedItem)]),
            "CYDER_FONT_SMOOTHING": smoothingValues[max(0, smoothing.indexOfSelectedItem)],
            "CYDER_FONT_MINGLIU_TARGET": cyderFontTarget(at: fontMingLiu.indexOfSelectedItem),
            "CYDER_FONT_SONGTI_TARGET": cyderFontTarget(at: fontSongti.indexOfSelectedItem),
            "CYDER_MSYNC": mode == .msync ? "1" : "0",
            "CYDER_ESYNC": mode == .esync ? "1" : "0",
        ]
    }

    @objc private func scrollingChanged() {
        guard !environmentBusy else { return }
        // Save the preference only. The next EXE launch performs the backed-up
        // registry update; do not edit live bottles from the preferences UI.
        saveImmediately()
    }

    @objc private func retinaChanged() {
        guard !environmentBusy else { return }
        // RetinaMode changes the effective coordinate scale.  Offer the
        // matching conventional DPI as a starting point, while leaving the
        // popup enabled so users can immediately choose a custom value.
        let dpiValues = [96, 120, 144, 168, 192, 240]
        let targetDPI = retina.state == .on ? 192 : 96
        dpi.selectItem(at: dpiValues.firstIndex(of: targetDPI) ?? 0)
        saveImmediately(registrySetting: "display", deferredChange: true)
    }

    @objc private func dpiChanged() {
        guard !environmentBusy else { return }
        saveImmediately(registrySetting: "dpi", deferredChange: true)
    }

    @objc private func smoothingChanged() {
        guard !environmentBusy else { return }
        saveImmediately(registrySetting: "smoothing", deferredChange: true)
    }

    @objc private func graphicsBackendChanged() {
        guard !environmentBusy else { return }
        let preferred: CyderGraphicsHud = !graphicsBackendValue.usesDxvkTranslation && settingsValue.graphicsHud == .dxvk
            ? .off : settingsValue.graphicsHud
        rebuildGraphicsHudMenu(selecting: preferred)
        refreshGraphicsControls()
        saveImmediately()
    }

    @objc private func dxvkFrameRateChanged() {
        guard !environmentBusy else { return }
        saveImmediately()
    }

    @objc private func graphicsHudChanged() {
        guard !environmentBusy else { return }
        refreshGraphicsControls()
        saveImmediately()
    }

    @objc private func dxvkHudFrametimesChanged() {
        guard !environmentBusy else { return }
        saveImmediately()
    }

    @objc private func wineDiagnosticsChanged() {
        guard !environmentBusy else { return }
        let selected: CyderWineDiagnostics
        switch wineDiagnostics.indexOfSelectedItem {
        case 1: selected = .errors
        case 2: selected = .sync
        case 3: selected = .unwind
        default: selected = .quiet
        }
        if selected != .quiet {
            let alert = NSAlert()
            switch selected {
            case .unwind:
                alert.messageText = "即將開啟高容量堆疊追蹤"
                alert.informativeText = "記錄量很大，可能讓遊戲變慢。請只在短時間重現問題時使用。"
            case .sync:
                alert.messageText = "即將開啟等待與凍結追蹤"
                alert.informativeText = "會持續寫入記錄。重現卡住問題後請切回「安靜」。"
            default:
                alert.messageText = "即將保存 Wine 錯誤記錄"
                alert.informativeText = "每次啟動遊戲都會保存記錄。問題處理完後請切回「安靜」並清理記錄。"
            }
            alert.alertStyle = .warning
            alert.addButton(withTitle: "啟用")
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn {
                switch settingsValue.wineDiagnostics {
                case .quiet: wineDiagnostics.selectItem(at: 0)
                case .errors: wineDiagnostics.selectItem(at: 1)
                case .sync: wineDiagnostics.selectItem(at: 2)
                case .unwind: wineDiagnostics.selectItem(at: 3)
                }
                return
            }
        }
        diagnosticsWarning.isHidden = selected == .quiet
        saveImmediately()
    }

    @objc private func maplestoryWZCacheChanged() {
        guard !environmentBusy else { return }
        saveImmediately()
    }

    @objc private func exportLastGameLog() {
        guard !environmentBusy else { return }
        onExportLastGameLog?()
    }

    @objc private func inspectComponents() {
        guard !environmentBusy else { return }
        onInspectComponents?()
    }

    @objc private func cleanDebugLogs() {
        guard !environmentBusy else { return }
        onCleanDebugLogs?()
    }

    @objc private func stopAllWine() {
        guard !environmentBusy else { return }
        let alert = NSAlert()
        alert.messageText = "關閉所有 Windows 程序？"
        alert.informativeText = "會結束目前 Cyder 使用的 Wine 環境中所有遊戲與相關程序。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "關閉")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stopAllWineButton.isEnabled = false
        showStatus("正在關閉 Windows 程序…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ok = await self.onStopAllWine?() ?? false
            self.stopAllWineButton.isEnabled = !self.environmentBusy
            self.refreshRunningChrome(persistPendingWhenIdle: ok)
            self.showStatus(ok ? "已送出環境停止操作" : "環境停止失敗或尚未確認", color: ok ? .secondaryLabelColor : CyderDesign.Role.danger)
        }
    }

    private static let gptkDownloadURL = URL(
        string: "https://developer.apple.com/download/all/?q=game%20porting%20toolkit"
    )!

    @objc private func installGptk() {
        guard !environmentBusy else { return }
        guard maintenanceToken == nil else { return }
        let generation = UUID(); auxiliaryGeneration = generation
        let revision = settingsRevision
        setNormalStatus("正在尋找 GPTK…")
        settingsAccess.performWork(CyderGptk.scanEvaluationVolumes) { [weak self] update in
            guard let self, self.auxiliaryGeneration == generation, self.settingsRevision == revision else { return }
            switch update {
            case .ready(let candidates): self.presentGptkCandidates(candidates)
            case .unconfirmed: self.setNormalStatus("尋找 GPTK 尚未確認；可關閉視窗。")
            case .busy: self.setNormalStatus("另一項設定操作仍在進行；請稍後安裝。")
            case .failed: self.setNormalStatus("無法讀取 GPTK 來源；請稍後再試。")
            }
        }
    }

    private func presentGptkCandidates(_ candidates: [CyderGptkVolumeCandidate]) {
        guard !candidates.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "找不到可安裝的 GPTK"
            alert.informativeText = """
            請先從 Apple Developer 下載「Evaluation environment for Windows games」DMG，掛載並同意授權後再回來安裝。

            若已安裝 CrossOver 且未另外安裝 GPTK，Cyder 會使用 CrossOver 內附版本。
            """
            alert.alertStyle = .informational
            alert.addButton(withTitle: "打開下載頁面")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(Self.gptkDownloadURL)
            }
            return
        }

        guard let chosen = chooseGptkCandidate(candidates) else { return }
        let confirm = NSAlert()
        confirm.messageText = "確定安裝此版本？"
        confirm.informativeText = chosen.displayName
        confirm.addButton(withTitle: "安裝")
        confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        performRuntimeMaintenance {
            try CyderGptk.install(from: chosen)
        }
    }

    /// Pick among mounted GPTK volumes. Prefer explicit buttons (reliable on
    /// NSAlert); fall back to a sized popup when there are many candidates.
    private func chooseGptkCandidate(
        _ candidates: [CyderGptkVolumeCandidate]
    ) -> CyderGptkVolumeCandidate? {
        let labels = candidates.map { CyderGptk.versionLabel(fromVolumeDisplayName: $0.displayName) }
        if candidates.count <= 4 {
            let alert = NSAlert()
            alert.messageText = "安裝 GPTK"
            alert.informativeText = "偵測到已掛載的 GPTK 卷宗，請選擇要安裝的版本："
            for label in labels {
                alert.addButton(withTitle: label)
            }
            alert.addButton(withTitle: "取消")
            let response = alert.runModal()
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard index >= 0, index < candidates.count else { return nil }
            return candidates[index]
        }

        let selector = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 420, height: 28), pullsDown: false)
        selector.addItems(withTitles: labels)
        let alert = NSAlert()
        alert.messageText = "安裝 GPTK"
        alert.informativeText = "偵測到已掛載的 GPTK 卷宗，請選擇要安裝的版本："
        alert.accessoryView = selector
        alert.addButton(withTitle: "安裝")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let index = max(0, min(selector.indexOfSelectedItem, candidates.count - 1))
        return candidates[index]
    }

    @objc private func removeGptk() {
        guard !environmentBusy else { return }
        performRuntimeMaintenance(CyderGptk.removeRuntimeInstall)
    }

    /// Holds the same all-environment lease used by launcher mutations until
    /// the real filesystem work returns, even if its UI observation expires.
    func performRuntimeMaintenance(_ work: @escaping () throws -> Void) {
        guard !environmentBusy, maintenanceToken == nil else { return }
        let token = UUID(); maintenanceToken = token
        setNormalStatus("正在等待其他環境操作完成…")
        let gate = maintenanceGate
        maintenanceAcquisition = gate.acquire(.allEnvironments) { [weak self] lease in
            guard let self, self.maintenanceToken == token else {
                if let lease { gate.release(lease) }; return
            }
            self.maintenanceAcquisition = nil
            guard let lease else {
                self.maintenanceToken = nil
                self.setNormalStatus("元件更新尚未開始；請稍後再試。")
                return
            }
            self.setNormalStatus("正在更新圖形元件…")
            self.settingsAccess.performWork({
                try CyderExecutionOwner.withScope(root: CyderPaths.support.appendingPathComponent("execution-owners"), scope: nil, work)
            }, onRelease: { gate.release(lease) }) { [weak self] update in
                guard let self, self.maintenanceToken == token else { return }
                switch update {
                case .ready:
                    self.maintenanceToken = nil
                    self.setNormalStatus("圖形元件已更新")
                    self.refreshRuntimePresentation()
                case .unconfirmed: self.setNormalStatus("元件更新尚未確認；關閉視窗不代表取消。")
                case .busy:
                    self.maintenanceToken = nil
                    self.setNormalStatus("另一項設定操作仍在進行；請稍後再試。")
                case .failed:
                    self.maintenanceToken = nil
                    self.setNormalStatus("圖形元件更新失敗；請檢查來源後再試。")
                }
            }
        }
    }

    private func refreshRuntimePresentation(completionMessage: String? = "圖形元件已更新") {
        let generation = UUID(); presentationGeneration = generation
        // Wait for a running save or an earlier refresh; only the newest
        // request then reads, so the window never keeps outdated facts.
        settingsAccess.whenIdle { [weak self] in
            guard let self, self.presentationGeneration == generation else { return }
            self.readRuntimePresentation(generation: generation, completionMessage: completionMessage)
        }
    }

    private func readRuntimePresentation(generation: UUID, completionMessage: String?) {
        settingsAccess.performWork(runtimePresentationReader) { [weak self] update in
            guard let self, self.presentationGeneration == generation else { return }
            switch update {
            case .ready(let presentation):
                self.presentation = presentation
                self.refreshEngineVersionLabel()
                self.refreshGraphicsControls()
                self.refreshEnvironmentUpdateUI()
                if let completionMessage { self.setNormalStatus(completionMessage) }
            case .unconfirmed:
                if completionMessage != nil { self.setNormalStatus("元件已更新；顯示狀態仍在確認。") }
            case .busy, .failed:
                if completionMessage != nil { self.setNormalStatus("元件已更新；請重新開啟偏好設定以更新顯示。") }
            }
        }
    }

    @objc private func wineLocaleChanged() {
        guard !environmentBusy else { return }
        updateWineLocaleDescription()
        saveImmediately()
    }

    @objc private func syncModeChanged() {
        guard !environmentBusy else { return }
        updateSyncModeDescription()
        saveImmediately(deferredChange: true)
    }

    @MainActor private func saveControls(persistDeferredSettings: Bool = true, revision: Int, needsPrefixApply: Bool = false) async -> Bool {
        guard settingsReady, !environmentBusy else { return false }
        let dpiValues = [96, 120, 144, 168, 192, 240]
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        var draft = settingsValue

        let previousProfiles = draft.perProfile
        let mode = CyderSyncMode.allCases[max(0, min(syncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))]
        if persistDeferredSettings {
            draft.msync = mode == .msync
            draft.esync = mode == .esync
            draft.retinaMode = retina.state == .on
            draft.dpi = dpiValues[max(0, dpi.indexOfSelectedItem)]
            draft.fontMingLiuTarget = cyderFontTarget(at: fontMingLiu.indexOfSelectedItem)
            draft.fontSongtiTarget = cyderFontTarget(at: fontSongti.indexOfSelectedItem)
            draft.fontSmoothing = smoothingValues[max(0, smoothing.indexOfSelectedItem)]
        }
        draft.scrolling = scrolling.state == .on ? .precise : .traditional
        draft.graphicsBackend = graphicsBackendValue
        draft.dxvkFrameRate = CyderDxvkFrameRate(menuIndex: dxvkFrameRate.indexOfSelectedItem)
        draft.graphicsHud = graphicsHudValue
        draft.dxvkHudFrametimes = dxvkHudFrametimes.state == .on
        switch wineDiagnostics.indexOfSelectedItem {
        case 1: draft.wineDiagnostics = .errors
        case 2: draft.wineDiagnostics = .sync
        case 3: draft.wineDiagnostics = .unwind
        default: draft.wineDiagnostics = .quiet
        }
        draft.wineLocale = CyderWineLocale(menuIndex: wineLocale.indexOfSelectedItem)
        draft.maplestoryWZCache = maplestoryWZCache.state == .on
        draft.maplestoryWZPrefetch = maplestoryWZPrefetch.state == .on
        for profileID in deletedProfiles {
            draft.perProfile.removeValue(forKey: profileID)
        }
        for (profileID, rule) in profileDrafts where !deletedProfiles.contains(profileID) {
            var next = rule
            if !persistDeferredSettings {
                let previous = previousProfiles[profileID]
                next.msync = previous?.msync
                next.esync = previous?.esync
                next.retinaMode = previous?.retinaMode
                next.dpi = previous?.dpi
                next.fontMingLiuTarget = previous?.fontMingLiuTarget
                next.fontSongtiTarget = previous?.fontSongtiTarget
                next.fontSmoothing = previous?.fontSmoothing
            }
            draft.perProfile[profileID] = next
        }
        let patch = CyderSettingsPatch(before: settingsValue, after: draft)
        showStatus("正在儲存…")
        return await withCheckedContinuation { continuation in
            var replied = false
            settingsAccess.perform({ store in try store.apply(patch); return store.value }) { [weak self] update in
                func finish(_ success: Bool) {
                    guard !replied else { return }; replied = true; continuation.resume(returning: success)
                }
                guard let self else { finish(false); return }
                switch update {
                case .ready(let value):
                    self.settingsValue = value
                    self.prefixApplyPending = self.prefixApplyPending || needsPrefixApply
                    if self.settingsRevision == revision {
                        self.isDirty = false; self.setNormalStatus("已儲存")
                    }
                    finish(true)
                case .unconfirmed:
                    // Keep the continuation until the physical outcome. Ending
                    // it here would skip the required prefix apply on late save.
                    if self.settingsRevision == revision { self.setNormalStatus("儲存尚未確認；仍在追蹤實際結果。") }
                case .busy:
                    if self.settingsRevision == revision { self.showSettingsIssue("另一項設定操作仍在進行；草稿尚未儲存。") }
                    finish(false)
                case .failed:
                    if self.settingsRevision == revision { self.showSettingsIssue("無法儲存或設定已被其他視窗修改；草稿仍保留。") }
                    finish(false)
                }
            }
        }
    }

    @objc private func fontMingLiuChanged() {
        guard !environmentBusy else { return }
        if fontMingLiu.indexOfSelectedItem == 0 {
            let alert = NSAlert()
            alert.messageText = "使用細明體前需要先安裝字型"
            alert.informativeText = "請先在 macOS「字體簿」安裝細明體，或將合法取得的 MingLiU 字型安裝到目前的 Wine 環境。Cyder 只切換字體設定，不會提供或自動安裝細明體。"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "我知道了")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertSecondButtonReturn {
                fontMingLiu.selectItem(at: cyderFontTargetIndex(settingsValue.fontMingLiuTarget))
            }
        }
        saveImmediately(registrySetting: "font-mingliu", deferredChange: true)
    }

    @objc private func fontSongtiChanged() {
        guard !environmentBusy else { return }
        saveImmediately(registrySetting: "font-songti", deferredChange: true)
    }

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
        return ["預設", "D3DMetal", "DXMT", "DXVK", "WineD3D"]
    }

    // Index map (shared by OEM and official): 0 default, 1 d3dmetal, 2 dxmt, 3 dxvk, 4 wined3d.
    private func updateD3DMetalMenuItemAvailability() {
        guard let item = graphicsBackend.item(at: 1) else { return }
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
        guard let item = graphicsBackend.item(at: 2) else { return }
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
        guard let item = graphicsBackend.item(at: 3) else { return }
        item.isEnabled = canSelectDxvk
        if !canSelectDxvk {
            item.toolTip = "需要已安裝的 DXVK 圖形元件"
        } else {
            item.toolTip = nil
        }
    }

    private var graphicsBackendValue: CyderGraphicsBackend {
        switch graphicsBackend.indexOfSelectedItem {
        case 1: return canSelectD3DMetal ? .d3dmetal : .default
        case 2: return canSelectDxmt ? .dxmt : .default
        case 3: return canSelectDxvk ? .dxvk : .default
        case 4: return .wined3d
        default: return .default
        }
    }

    private func graphicsBackendIndex(_ value: CyderGraphicsBackend) -> Int {
        switch value {
        case .default: return 0
        case .d3dmetal: return canSelectD3DMetal ? 1 : 0
        case .dxmt: return canSelectDxmt ? 2 : 0
        case .dxvk: return canSelectDxvk ? 3 : 0
        case .wined3d: return 4
        }
    }

    private var graphicsHudValue: CyderGraphicsHud {
        let titles = graphicsHud.itemTitles
        let index = max(0, graphicsHud.indexOfSelectedItem)
        guard index < titles.count else { return .off }
        switch titles[index] {
        case "Metal HUD": return .metal
        case "DXVK HUD": return .dxvk
        default: return .off
        }
    }

    private func rebuildGraphicsHudMenu(selecting preferred: CyderGraphicsHud? = nil) {
        let backend = graphicsBackendValue
        let previous = preferred ?? graphicsHudValue
        graphicsHud.removeAllItems()
        var titles = ["關閉", "Metal HUD"]
        if backend.usesDxvkTranslation {
            titles.append("DXVK HUD")
        }
        graphicsHud.addItems(withTitles: titles)
        let effective = CyderSettings.resolvedGraphicsHud(preference: backend, requested: previous)
        let wanted: String
        switch effective {
        case .metal: wanted = "Metal HUD"
        case .dxvk: wanted = "DXVK HUD"
        case .off: wanted = "關閉"
        }
        if let idx = titles.firstIndex(of: wanted) {
            graphicsHud.selectItem(at: idx)
        } else {
            graphicsHud.selectItem(at: 0)
        }
    }

    private func refreshGraphicsControls() {
        updateD3DMetalMenuItemAvailability()
        updateDxmtMenuItemAvailability()
        updateDxvkMenuItemAvailability()
        let backend = graphicsBackendValue
        let showFrameRate = backend.usesFrameLimiter
        let showDxvkFrametimes = backend.usesDxvkTranslation
        let enableDxvkFrametimes = graphicsHudValue == .dxvk
        let showGptkControls = supportsD3DMetalOS
            && backend != .dxvk && backend != .wined3d && backend != .dxmt
        dxvkFrameRate.isHidden = !showFrameRate
        (dxvkFrameRate.superview as? NSStackView)?.isHidden = !showFrameRate
        dxvkHudFrametimes.isHidden = !showDxvkFrametimes
        dxvkHudFrametimes.isEnabled = enableDxvkFrametimes && !environmentBusy
        (dxvkHudFrametimes.superview as? NSStackView)?.isHidden = !showDxvkFrametimes
        syncGraphicsBackendRadios()
        gptkNote.stringValue = "D3DMetal 可使用本機 CrossOver 內附的 GPTK，或自行從 Apple 下載並安裝；若兩者皆有，Cyder 優先使用已安裝版本。"
        if let line = presentation.gptkStatus {
            d3dmetalStatus.stringValue = line
        } else {
            d3dmetalStatus.stringValue = supportsD3DMetalOS
                ? "D3DMetal 不可用：找不到 CrossOver 或已安裝的 GPTK"
                : "D3DMetal 不可用：需要 macOS 14+"
        }
        removeGptkButton.isHidden = !presentation.hasInstalledGptk
        gptkSection?.isHidden = !showGptkControls
    }

    private func graphicsBackendHelp(_ backend: CyderGraphicsBackend) -> String {
        switch backend {
        case .default: "帶入預載的遊戲專屬設定；MapleStory 在 macOS 與 GPU 支援時自動選 DXMT，否則使用 DXVK。"
            + (CyderGraphicsCapabilities.dxmtUnavailableReason(hasDxmt: presentation.hasDxmt).map { "\n" + $0 } ?? "")
        case .wined3d: "使用 Wine 內建 Direct3D；相容性較廣，但效能通常較差。"
        case .dxvk: "使用 DXVK 將 Direct3D 轉為 Vulkan，再由 MoltenVK 轉為 Metal。"
        case .dxmt: "使用 DXMT 將 Direct3D 直接轉為 Metal；需要 macOS 15+、支援的 GPU（Metal GPU Family Mac 2）與引擎內建 DXMT。"
        case .d3dmetal: "使用 Apple D3DMetal／GPTK；需要 macOS 14+ 與可用的 GPTK。"
        }
    }

    /// Popup index → backend, regardless of availability (for descriptions).
    private func graphicsBackendCase(at index: Int) -> CyderGraphicsBackend {
        switch index {
        case 1: return .d3dmetal
        case 2: return .dxmt
        case 3: return .dxvk
        case 4: return .wined3d
        default: return .default
        }
    }

    /// Mirror the popup model onto the radio rows: selection, availability
    /// and the reason a backend cannot be chosen.
    private func syncGraphicsBackendRadios() {
        let selected = graphicsBackend.indexOfSelectedItem
        for (index, radio, reason) in graphicsBackendRadios {
            let item = graphicsBackend.item(at: index)
            let available = item?.isEnabled ?? false
            radio.state = index == selected ? .on : .off
            radio.isEnabled = available && baseSettingsControlsEnabled && !environmentBusy
            reason.stringValue = available ? "" : "不可用：" + (item?.toolTip ?? "目前無法使用")
            reason.isHidden = available
        }
        if let detail = graphicsBackendRadios.first.flatMap({ ($0.radio.superview as? NSStackView)?.arrangedSubviews[1] as? NSTextField }) {
            detail.stringValue = graphicsBackendHelp(.default)
        }
    }

    @objc private func graphicsBackendRadioChanged(_ sender: NSButton) {
        guard !environmentBusy, graphicsBackend.item(at: sender.tag)?.isEnabled == true else {
            syncGraphicsBackendRadios(); return
        }
        graphicsBackend.selectItem(at: sender.tag)
        graphicsBackendChanged()
    }

    private func showGptkAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    @objc private func chooseExecutable() {
        guard !environmentBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "選擇要套用個別設定的 EXE"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        resolveSelectedExecutable(url)
    }

    func resolveSelectedExecutable(_ url: URL) {
        guard !environmentBusy else { return }
        let generation = UUID(); auxiliaryGeneration = generation
        let revision = settingsRevision
        setNormalStatus("正在確認遊戲環境…")
        settingsAccess.performWork({ CyderProfileStore(root: CyderPaths.support).resolve(executable: url) }) { [weak self] update in
            guard let self, self.auxiliaryGeneration == generation, self.settingsRevision == revision else { return }
            switch update {
            case .ready(let state): self.presentSelectedExecutable(url, state: state)
            case .unconfirmed: self.setNormalStatus("遊戲環境尚未確認；可關閉視窗。")
            case .busy: self.setNormalStatus("另一項設定操作仍在進行；請稍後選取。")
            case .failed: self.setNormalStatus("無法確認遊戲環境；請稍後再試。")
            }
        }
    }

    private func presentSelectedExecutable(_ url: URL, state: CyderProfileState) {
        switch state {
        case .ready(let record):
            let profileID = record.profileId
            deletedProfiles.remove(profileID)
            selectedProfileID = profileID
            profileRecords[profileID] = record
            refreshExecutableList(selecting: profileID)
            loadExecutableSettings(profileID)
        case .uncreated:
            let alert = NSAlert()
            alert.messageText = "建立獨立遊戲環境？"
            alert.informativeText = "Cyder 會從乾淨的標準環境複製一份給 \(url.lastPathComponent)，不會修改共用環境。"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "建立")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            onCreateProfile?(url)
        case .damaged(let profileID, let reason):
            profileAlert("遊戲 Profile 無法使用", "Profile \(profileID) 目前損毀或不完整：\(reason)\n請先由主流程修復，再重新選擇 EXE。", warning: true)
        }
    }

    @objc private func selectConfiguredExecutable() {
        guard !environmentBusy else { return }
        guard executableList.isEnabled,
              let profileID = executableList.selectedItem?.representedObject as? String else { return }
        loadExecutableSettings(profileID)
    }

    @objc private func removeExecutableSettings() {
        guard !environmentBusy else { return }
        guard let profileID = selectedProfileID else { return }
        let alert = NSAlert()
        alert.messageText = "移除這個遊戲的 Profile 設定？"
        alert.informativeText = "這個 Profile 將立即改用一般設定；Profile bottle 本身不會刪除。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移除設定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        profileDrafts.removeValue(forKey: profileID)
        deletedProfiles.insert(profileID)
        selectedProfileID = nil
        executableName.stringValue = "尚未選擇 EXE"
        refreshExecutableList()
        saveImmediately()
    }

    @objc private func executableSettingChanged(deferredChange: Bool = false) {
        guard !environmentBusy else { return }
        executableRecommendation.selectItem(at: 0)
        captureExecutableSettings()
        saveImmediately(deferredChange: deferredChange)
    }

    @objc private func executableRetinaChanged() {
        guard !environmentBusy else { return }
        let dpiValues = [96, 120, 144, 168, 192, 240]
        let targetDPI = executableRetina.state == .on ? 192 : 96
        executableDpi.selectItem(at: dpiValues.firstIndex(of: targetDPI) ?? 0)
        executableSettingChanged(deferredChange: true)
    }

    @objc private func executableFontMingLiuChanged() {
        guard !environmentBusy else { return }
        if executableFontMingLiu.indexOfSelectedItem == 0 {
            let alert = NSAlert()
            alert.messageText = "使用細明體前需要先安裝字型"
            alert.informativeText = "請先在 macOS「字體簿」安裝細明體，或將合法取得的 MingLiU 字型安裝到目前的 Wine 環境。Cyder 只切換字體設定，不會提供或自動安裝細明體。"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "我知道了")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertSecondButtonReturn {
                executableFontMingLiu.selectItem(at: cyderFontTargetIndex(
                    profileDrafts[selectedProfileID ?? ""]?.fontMingLiuTarget
                        ?? defaultExecutableSettings().fontMingLiuTarget
                        ?? cyderDefaultMingLiuFontTarget()
                ))
            }
        }
        executableSettingChanged(deferredChange: true)
    }

    @objc private func executableFontSongtiChanged() {
        guard !environmentBusy else { return }
        executableSettingChanged(deferredChange: true)
    }

    @objc private func executableSyncModeChanged() {
        guard !environmentBusy else { return }
        executableSettingChanged(deferredChange: true)
    }

    @objc private func applyExecutableRecommendation() {
        guard !environmentBusy else { return }
        guard let profileID = selectedProfileID else {
            executableRecommendation.selectItem(at: 0)
            return
        }
        let recommendation = executableRecommendation.indexOfSelectedItem
        var rule = defaultExecutableSettings()
        switch recommendation {
        case 1:
            rule.retinaMode = false
        case 2:
            rule.dpi = 96
        case 3:
            rule.msync = false
            rule.esync = false
        case 4:
            rule.retinaMode = true
            rule.dpi = 192
        default:
            return
        }
        profileDrafts[profileID] = rule
        loadExecutableSettings(profileID)
        executableRecommendation.selectItem(at: recommendation)
        saveImmediately(deferredChange: true)
    }

    private func defaultExecutableSettings() -> CyderExecutableSettings {
        let value = settingsValue
        var rule = CyderExecutableSettings()
        rule.msync = value.msync
        rule.esync = value.esync ?? false
        rule.retinaMode = value.retinaMode
        rule.dpi = value.dpi
        rule.powerMode = "standard"
        rule.fontMingLiuTarget = value.fontMingLiuTarget
        rule.fontSongtiTarget = value.fontSongtiTarget
        rule.fontSmoothing = value.fontSmoothing
        return rule
    }

    private func captureExecutableSettings() {
        guard let profileID = selectedProfileID else { return }
        let dpiValues = [96, 120, 144, 168, 192, 240]
        var rule = profileDrafts[profileID] ?? defaultExecutableSettings()
        let mode = CyderSyncMode.allCases[max(0, min(executableSyncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))]
        rule.msync = mode == .msync
        rule.esync = mode == .esync
        rule.retinaMode = executableRetina.state == .on
        rule.dpi = dpiValues[max(0, executableDpi.indexOfSelectedItem)]
        rule.powerMode = ["standard", "energySaving"][max(0, executablePowerMode.indexOfSelectedItem)]
        rule.fontMingLiuTarget = cyderFontTarget(at: executableFontMingLiu.indexOfSelectedItem)
        rule.fontSongtiTarget = cyderFontTarget(at: executableFontSongti.indexOfSelectedItem)
        rule.fontSmoothing = ["off", "grayscale", "cleartype-rgb"][max(0, executableSmoothing.indexOfSelectedItem)]
        rule.environment = executableEnvironment.stringValue
            .split(separator: ";", omittingEmptySubsequences: true)
            .compactMap { entry -> (String, String)? in
                guard let separator = entry.firstIndex(of: "=") else { return nil }
                let key = String(entry[..<separator]).trimmingCharacters(in: .whitespaces)
                let value = String(entry[entry.index(after: separator)...])
                return (key, value)
            }
            .reduce(into: [String: String]()) { result, item in
                result[item.0] = item.1
            }
        rule.arguments = executableArguments.stringValue
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        profileDrafts[profileID] = rule
        deletedProfiles.remove(profileID)
    }

    private func loadExecutableSettings(_ profileID: String) {
        guard let record = profileRecords[profileID] else { return }
        let rule = profileDrafts[profileID] ?? defaultExecutableSettings()
        let defaults = defaultExecutableSettings()
        let dpiValues = [96, 120, 144, 168, 192, 240]
        selectedProfileID = profileID
        if let index = executableList.itemArray.firstIndex(where: { ($0.representedObject as? String) == profileID }) {
            executableList.selectItem(at: index)
        }
        let sourceURL = URL(fileURLWithPath: record.sourcePath)
        executableName.stringValue = "\(sourceURL.lastPathComponent)（\(sourceURL.deletingLastPathComponent().path)）"
        if executableSyncMode.numberOfItems == 0 {
            executableSyncMode.addItems(withTitles: CyderSyncMode.allCases.map { $0.title })
        }
        executableSyncMode.selectItem(at: CyderSyncMode(
            msync: rule.msync ?? defaults.msync ?? false,
            esync: rule.esync ?? defaults.esync ?? false
        ).rawValue)
        executableRetina.state = (rule.retinaMode ?? defaults.retinaMode ?? false) ? .on : .off
        executableDpi.selectItem(at: dpiValues.firstIndex(of: rule.dpi ?? defaults.dpi ?? 96) ?? 0)
        executablePowerMode.selectItem(at: rule.powerMode == "energySaving" ? 1 : 0)
        executableFontMingLiu.selectItem(at: cyderFontTargetIndex(
            rule.fontMingLiuTarget ?? defaults.fontMingLiuTarget ?? cyderDefaultMingLiuFontTarget()
        ))
        executableFontSongti.selectItem(at: cyderFontTargetIndex(
            rule.fontSongtiTarget ?? defaults.fontSongtiTarget ?? "songti"
        ))
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        executableSmoothing.selectItem(at: smoothingValues.firstIndex(of: rule.fontSmoothing ?? defaults.fontSmoothing ?? "cleartype-rgb") ?? 2)
        executableEnvironment.stringValue = rule.environment
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ";")
        executableArguments.stringValue = rule.arguments.joined(separator: " | ")
        executableRecommendation.selectItem(at: 0)
        setExecutableControlsEnabled(true)
    }

    private func refreshExecutableList(selecting preferred: String? = nil) {
        executableList.removeAllItems()
        let ids = profileRecords.keys
            .filter { !deletedProfiles.contains($0) }
            .sorted { profileDisplayName(profileRecords[$0]!).localizedStandardCompare(profileDisplayName(profileRecords[$1]!)) == .orderedAscending }
        guard !ids.isEmpty else {
            executableList.addItem(withTitle: "尚無已建立遊戲")
            executableList.isEnabled = false
            setExecutableControlsEnabled(false)
            return
        }
        for profileID in ids {
            executableList.addItem(withTitle: profileDisplayName(profileRecords[profileID]!))
            executableList.item(at: executableList.numberOfItems - 1)?.representedObject = profileID
        }
        executableList.isEnabled = !environmentBusy
        let selected = preferred.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
        loadExecutableSettings(selected)
    }

    private func profileDisplayName(_ record: CyderProfileRecord) -> String {
        let sourceURL = URL(fileURLWithPath: record.sourcePath)
        return "\(sourceURL.lastPathComponent) — \(sourceURL.deletingLastPathComponent().path)"
    }

    private func profileAlert(_ title: String, _ message: String, warning: Bool) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = warning ? .warning : .informational
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    private func setExecutableControlsEnabled(_ enabled: Bool) {
        executableRecommendation.isEnabled = enabled && !environmentBusy
        executableSyncMode.isEnabled = enabled && !environmentBusy
        executableRetina.isEnabled = enabled && !environmentBusy
        executableDpi.isEnabled = enabled && !environmentBusy
        executablePowerMode.isEnabled = enabled && !environmentBusy
        executableFontMingLiu.isEnabled = enabled && !environmentBusy
        executableFontSongti.isEnabled = enabled && !environmentBusy
        executableSmoothing.isEnabled = enabled && !environmentBusy
        executableEnvironment.isEnabled = enabled && !environmentBusy
        executableArguments.isEnabled = enabled && !environmentBusy
        if !enabled {
            executableSyncMode.selectItem(at: CyderSyncMode.off.rawValue)
            executableRetina.state = .off
            executableDpi.selectItem(at: 4)
            executablePowerMode.selectItem(at: 0)
            executableFontMingLiu.selectItem(at: cyderFontTargetIndex(cyderDefaultMingLiuFontTarget()))
            executableFontSongti.selectItem(at: cyderFontTargetIndex("songti"))
            executableSmoothing.selectItem(at: 2)
            executableEnvironment.stringValue = ""
            executableArguments.stringValue = ""
            executableRecommendation.selectItem(at: 0)
        }
    }

    @objc private func resetAll() {
        guard !environmentBusy else { return }
        let alert = NSAlert()
        alert.messageText = "恢復所有進階設定？"
        alert.informativeText = "這不會刪除遊戲所需元件、遊戲或個人檔案。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "恢復預設值")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = presentation.defaults
        let dpiValues = [96, 120, 144, 168, 192, 240]
        syncMode.selectItem(at: CyderSyncMode(msync: value.msync, esync: value.esync ?? false).rawValue)
        updateSyncModeDescription()
        wineLocale.selectItem(at: value.wineLocale.menuIndex)
        updateWineLocaleDescription()
        scrolling.state = .off
        retina.state = value.retinaMode ? .on : .off
        dpi.selectItem(at: dpiValues.firstIndex(of: value.dpi) ?? 0)
        fontMingLiu.selectItem(at: cyderFontTargetIndex(value.fontMingLiuTarget))
        fontSongti.selectItem(at: cyderFontTargetIndex(value.fontSongtiTarget))
        smoothing.selectItem(at: 2)
        graphicsBackend.selectItem(at: 0)
        dxvkFrameRate.selectItem(at: 0)
        rebuildGraphicsHudMenu(selecting: value.graphicsHud)
        dxvkHudFrametimes.state = value.dxvkHudFrametimes ? .on : .off
        wineDiagnostics.selectItem(at: 0)
        maplestoryWZCache.state = value.maplestoryWZCache ? .on : .off
        maplestoryWZPrefetch.state = value.maplestoryWZPrefetch ? .on : .off
        diagnosticsWarning.isHidden = true
        refreshGraphicsControls()
        saveImmediately(registrySetting: "all")
    }

    @objc private func rebuildEnvironment() {
        guard !environmentBusy else { return }
        let alert = NSAlert()
        alert.messageText = "修復 Windows 遊戲環境？"
        alert.informativeText = "重新安裝 Windows 引擎並更新共用的 Windows 環境。已安裝的程式、存檔與設定都會保留。\n\n如果修復後仍有問題，可以選擇「完全重設」。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "修復")
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "完全重設…")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            onRepair?(false)
            close()
        case .alertThirdButtonReturn:
            confirmReset()
        default:
            return
        }
    }

    private func confirmReset() {
        let programs = CyderSharedBottleContents.installedPrograms(in: CyderPaths.sharedBottle)
        let alert = NSAlert()
        alert.messageText = "完全重設 Windows 遊戲環境？"
        var text = "將建立全新的 Windows 環境。目前環境中安裝的程式、遊戲存檔、Windows 元件與設定都會移除，需要重新安裝。放在環境外的遊戲資料夾不受影響。"
        if !programs.isEmpty {
            let shown = programs.prefix(8).joined(separator: "、")
            text += "\n\n會移除的程式：" + shown + (programs.count > 8 ? " 等 \(programs.count) 個" : "")
        }
        text += "\n\n舊的環境會移到垃圾桶，清空垃圾桶前仍可找回檔案。"
        alert.informativeText = text
        alert.alertStyle = .critical
        alert.addButton(withTitle: "重設")
        alert.addButton(withTitle: "取消")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        onRepair?(true)
        close()
    }

    private func prefixSettingsChanged() -> Bool {
        let value = settingsValue
        let dpiValues = [96, 120, 144, 168, 192, 240]
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        return value.retinaMode != (retina.state == .on)
            || value.dpi != dpiValues[max(0, dpi.indexOfSelectedItem)]
            || value.fontMingLiuTarget != cyderFontTarget(at: fontMingLiu.indexOfSelectedItem)
            || value.fontSongtiTarget != cyderFontTarget(at: fontSongti.indexOfSelectedItem)
            || value.fontSmoothing != smoothingValues[max(0, smoothing.indexOfSelectedItem)]
    }

    /// Settings that cannot be committed while a shared Wine session is live.
    /// Keep this separate from graphics/HUD/diagnostics so those controls can
    /// continue to save immediately while a game is running.
    private func deferredSettingsChanged() -> Bool {
        let value = settingsValue
        let selectedMode = CyderSyncMode.allCases[max(0, min(syncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))]
        if value.msync != (selectedMode == .msync)
            || (value.esync ?? false) != (selectedMode == .esync) {
            return true
        }

        let dpiValues = [96, 120, 144, 168, 192, 240]
        let smoothingValues = ["off", "grayscale", "cleartype-rgb"]
        if value.retinaMode != (retina.state == .on)
            || value.dpi != dpiValues[max(0, dpi.indexOfSelectedItem)]
            || value.fontMingLiuTarget != cyderFontTarget(at: fontMingLiu.indexOfSelectedItem)
            || value.fontSongtiTarget != cyderFontTarget(at: fontSongti.indexOfSelectedItem)
            || value.fontSmoothing != smoothingValues[max(0, smoothing.indexOfSelectedItem)] {
            return true
        }

        for (profileID, rule) in profileDrafts where !deletedProfiles.contains(profileID) {
            let stored = value.perProfile[profileID]
            if stored?.msync != rule.msync
                || stored?.esync != rule.esync
                || stored?.retinaMode != rule.retinaMode
                || stored?.dpi != rule.dpi
                || stored?.fontMingLiuTarget != rule.fontMingLiuTarget
                || stored?.fontSongtiTarget != rule.fontSongtiTarget
                || stored?.fontSmoothing != rule.fontSmoothing {
                return true
            }
        }
        return false
    }

    private func sessionSettingsChanged() -> Bool {
        let value = settingsValue
        let selectedMode = CyderSyncMode.allCases[max(0, min(syncMode.indexOfSelectedItem, CyderSyncMode.allCases.count - 1))]
        if value.msync != (selectedMode == .msync)
            || (value.esync ?? false) != (selectedMode == .esync) {
            return true
        }
        for profileID in deletedProfiles {
            if value.perProfile[profileID] != nil { return true }
        }
        for (profileID, rule) in profileDrafts {
            let stored = value.perProfile[profileID]
            if stored?.msync != rule.msync
                || stored?.esync != rule.esync
                || stored?.powerMode != rule.powerMode
                || stored?.graphicsBackend != rule.graphicsBackend
                || stored?.dxvkFrameRate != rule.dxvkFrameRate {
                return true
            }
        }
        return false
    }

    private func cyderFontTargetIndex(_ target: String) -> Int {
        cyderFontTargetIDs.firstIndex(of: target) ?? 1
    }

    private func cyderFontTarget(at index: Int) -> String {
        cyderFontTargetIDs[max(0, min(index, cyderFontTargetIDs.count - 1))]
    }
}
