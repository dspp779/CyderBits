import AppKit
import Foundation
import Darwin
func check(_ condition: @autoclosure () -> Bool, _ message: String = "assertion failed", line: UInt = #line) {
    if !condition() { fputs("FAIL settings UI line \(line): \(message)\n", stderr); exit(1) }
}
var diagnosticState: () -> String = { "" }
func pump(_ condition: () -> Bool, timeout: TimeInterval = 10, line: UInt = #line) {
    let end = ProcessInfo.processInfo.systemUptime + timeout
    while !condition() && ProcessInfo.processInfo.systemUptime < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    check(condition(), "settings UI callback missing: \(diagnosticState())", line: line)
}
func views(_ root: NSView) -> [NSView] {
    var seen = Set<ObjectIdentifier>(), result: [NSView] = []
    func visit(_ view: NSView) {
        guard seen.insert(ObjectIdentifier(view)).inserted else { return }
        result.append(view)
        view.subviews.forEach(visit)
    }
    visit(root); return result
}
/// Every text in a window uses the shared type scale (cyder_design.swift):
/// 15 / 13 / 11pt, and 12pt only for a library tile's name or monospaced input.
func typeScaleViolations(_ root: NSView) -> [String] {
    views(root).compactMap { view -> String? in
        let font: NSFont?
        if let text = view as? NSTextView { font = text.font }
        else if let control = view as? NSControl, !(view is NSScroller) { font = control.font }
        else { font = nil }
        guard let font else { return nil }
        let size = font.pointSize
        let named12 = size == CyderDesign.Font.exceptionSize
            && (font.fontDescriptor.symbolicTraits.contains(.monoSpace) || view.identifier?.rawValue == "library-tile-name")
        if CyderDesign.Font.sizes.contains(size) && (size != CyderDesign.Font.exceptionSize || named12) { return nil }
        let text = (view as? NSTextField)?.stringValue ?? (view as? NSButton)?.title ?? view.identifier?.rawValue ?? ""
        return "\(type(of: view)) '\(text)' \(size)pt"
    }
}
func renderScrollingUI(_ window: NSWindow, name: String, tab: String? = nil) throws {
    guard let folder = ProcessInfo.processInfo.environment["CYDER_SCROLL_UI_RENDER_DIR"],
          let content = window.contentView else { return }
    if let tab, let preferences = window.windowController as? CyderSettingsWindowController {
        preferences.selectPage(tab)
    } else if let tab, let options = window.windowController as? CyderGameSettingsWindowController {
        options.selectPage(tab)
    }
    content.layoutSubtreeIfNeeded()
    if let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
}
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let settingsURL = root.appendingPathComponent("settings.json")
let original = CyderSettings(fontMingLiuTarget: "songti")
try JSONEncoder().encode(original).write(to: settingsURL)
let app = NSApplication.shared
quietWindows()
app.setActivationPolicy(.accessory)
let gate = DispatchSemaphore(value: 0), pendingSave = DispatchSemaphore(value: 0), secondPendingSave = DispatchSemaphore(value: 0), countLock = NSLock()
var reads = 0
let access = CyderSettingsAccess(url: settingsURL, deadline: 0.05, read: { url in
    check(!Thread.isMainThread)
    countLock.lock(); reads += 1; let count = reads; countLock.unlock()
    if count == 1 { gate.wait() }
    if count == 2 { pendingSave.wait() }
    if count == 3 { secondPendingSave.wait() }
    return try CyderSettingsStore.readValidated(at: url)
})
let started = ProcessInfo.processInfo.systemUptime
let preferences = CyderSettingsWindowController(settingsAccess: access)
preferences.hasRunningExes = { false }
var applied = 0
preferences.onImmediateSave = { _ in applied += 1; return true }
preferences.showWindow(nil)
check(ProcessInfo.processInfo.systemUptime - started < 1, "preferences constructor waited for disk")
let controls = views(preferences.window!.contentView!)
diagnosticState = { "applied=\(applied); " + controls.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: " | ") }
let retina = controls.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
check(!retina.isEnabled)
check(!controls.contains { ($0 as? NSButton)?.title == "打開遊戲庫…" }, "preferences still exposes the library button")
// Sidebar navigation: seven pages, all kept in the view tree, one visible.
check(!controls.contains { $0 is NSTabView }, "preferences still use a tab view")
let pageTitles = ["一般", "顯示", "字體", "圖形", "進階", "URI 協定", "除錯"]
func page(_ title: String) -> NSView { controls.first { $0.identifier?.rawValue == "settings-page-" + title }! }
let navItems = controls.compactMap { $0 as? CyderSettingsNavItemView }
check(navItems.map(\.title) == pageTitles, "sidebar pages: \(navItems.map(\.title))")
check(preferences.selectedPageTitle == "一般" && !page("一般").isHidden && page("顯示").isHidden)
check(navItems[3].accessibilityPerformPress() && preferences.selectedPageTitle == "圖形")
check(page("一般").isHidden && !page("圖形").isHidden && navItems[3].isAccessibilitySelected() && !navItems[0].isAccessibilitySelected())
preferences.selectPage("一般")
check(pageTitles.filter { !page($0).isHidden } == ["一般"], "more than one page visible")
// Real mouse path: the title bar must not swallow sidebar clicks, and a
// click keeps keyboard focus on the sidebar so arrow keys move pages.
let prefsWindow = preferences.window!, themeFrame = prefsWindow.contentView!.superview!
func windowPoint(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: prefsWindow.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}
let displayItem = navItems[1], displayPoint = windowPoint(displayItem)
check(themeFrame.hitTest(displayPoint)?.isDescendant(of: displayItem) == true, "sidebar click does not reach its item")
// The window cannot become key in this background test process, so the
// hit test above stands in for routing; the item's own handler runs here.
prefsWindow.makeFirstResponder(nil)
displayItem.mouseDown(with: mouse(.leftMouseDown, displayPoint))
check(preferences.selectedPageTitle == "顯示", "mouse click did not select 顯示 (key=\(prefsWindow.isKeyWindow), responder=\(String(describing: prefsWindow.firstResponder)))")
let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: prefsWindow.windowNumber,
                            context: nil, characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125)!
prefsWindow.sendEvent(down)
check(preferences.selectedPageTitle == "字體", "down arrow did not move to the next page: \(preferences.selectedPageTitle)")
preferences.selectPage("一般")
// The content column once painted over the sidebar (dirtyRect past its
// bounds). Render the window and look inside the 圖形 chip for its orange.
func pixel(in view: NSView, at local: NSPoint) -> NSColor {
    let content = prefsWindow.contentView!
    content.layoutSubtreeIfNeeded()
    let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
    content.cacheDisplay(in: content.bounds, to: bitmap)
    let point = view.convert(local, to: content), scale = CGFloat(bitmap.pixelsWide) / content.bounds.width
    return bitmap.colorAt(x: Int(point.x * scale), y: Int((content.bounds.height - point.y) * scale))!.usingColorSpace(.sRGB)!
}
let graphicsChip = navItems[3].subviews.first!.subviews.first!
let chipColor = pixel(in: graphicsChip, at: NSPoint(x: 4, y: graphicsChip.bounds.midY))
check(chipColor.redComponent > 0.8 && chipColor.blueComponent < 0.4, "sidebar chip not drawn: \(chipColor)")
let generalViews = views(page("一般")), advancedViews = views(page("進階")), debugViews = views(page("除錯"))
let stopAll = controls.first { $0.identifier?.rawValue == "settings-stop-all-wine" } as! NSButton
check(!generalViews.contains(stopAll))
check(advancedViews.contains(stopAll), "stop action missing from advanced page")
// 全部恢復預設值 lives with the other tools on 除錯, not on every page.
let resetAll = controls.first { $0.identifier?.rawValue == "settings-reset-all" } as! NSButton
check(debugViews.contains(resetAll), "reset all is not on the debug page")
check(controls.filter { ($0 as? NSTextField)?.stringValue == "全部恢復預設值" }.count == 1)
check(!controls.contains { ($0 as? NSButton)?.title == "全部恢復預設值…" }, "reset all still in the footer")
// Rows keep their control's superview as the row, so hiding it hides the row.
check(retina.superview is CyderSettingsRowView, "retina switch is not directly in its row")
for _ in 0..<40 { preferences.prepareForDisplay() }
var ticked = false; DispatchQueue.main.async { ticked = true }
pump { ticked && controls.contains { ($0 as? NSTextField)?.stringValue.contains("讀取尚未確認") == true } }
countLock.lock(); check(reads == 1); countLock.unlock()
gate.signal(); pump { retina.isEnabled }
retina.state = .on
check(retina.sendAction(retina.action!, to: retina.target))
pump { controls.contains { ($0 as? NSTextField)?.stringValue.contains("儲存尚未確認") == true } }
check(applied == 0)
pendingSave.signal()
pump { applied == 1 && controls.contains { ($0 as? NSTextField)?.stringValue == "設定已儲存" } }
// The green dot sits beside 設定已儲存 only.
let statusLabel = controls.compactMap { $0 as? NSTextField }.first { $0.stringValue == "設定已儲存" }!
let statusDot = statusLabel.superview!.subviews.first { !($0 is NSControl) && $0.frame.width == 6 }!
check(!statusDot.isHidden, "saved status lacks its dot")
let saved = try CyderSettingsStore.readValidated(at: settingsURL)
check(saved.retinaMode, "formal settings action did not persist")
// A newer identical edit can arrive while the first write is physically busy.
// Retrying after the older write must still perform its pending prefix apply.
retina.state = .off
check(retina.sendAction(retina.action!, to: retina.target))
pump { controls.contains { ($0 as? NSTextField)?.stringValue.contains("儲存尚未確認") == true } }
check(retina.sendAction(retina.action!, to: retina.target))
pump { controls.contains { ($0 as? NSTextField)?.stringValue.contains("草稿尚未儲存") == true } }
check(statusDot.isHidden, "saved dot shown beside an unsaved draft")
secondPendingSave.signal(); pump { !access.isBusy }
check(applied == 1)
let retry = controls.compactMap { $0 as? NSButton }.first { $0.title == "重試" }!
check(!retry.isHidden)
check(themeFrame.hitTest(windowPoint(retry)) === retry, "the title bar covers 重試 in the header")
retry.performClick(nil)
pump { applied == 2 && controls.contains { ($0 as? NSTextField)?.stringValue == "設定已儲存" } }
let retried = try CyderSettingsStore.readValidated(at: settingsURL)
check(!retried.retinaMode)
let exe = root.appendingPathComponent("inert.exe"); try Data().write(to: exe)
let game = CyderGameRecord(id: "profile-aaaaaaaaaaaaaaaaaaaaaaaa", executablePath: exe.path)
let gameAccess = CyderSettingsAccess(url: settingsURL)
let options = CyderGameSettingsWindowController(game: game, independent: true, settingsAccess: gameAccess)
options.showWindow(nil)
let gameControls = views(options.window!.contentView!)
diagnosticState = { "game: " + gameControls.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: " | ") }
let saveButton = gameControls.first { $0.identifier?.rawValue == "game-settings-save" } as! NSButton
let gameRetina = gameControls.first { $0.identifier?.rawValue == "game-settings-retina" } as! NSSwitch
let gameScrolling = gameControls.first { $0.identifier?.rawValue == "game-settings-scrolling" } as! NSPopUpButton
check(gameScrolling.itemTitles == CyderScrolling.gameTitles)
pump { saveButton.isEnabled && gameRetina.isEnabled }
check(gameControls.contains { ($0 as? NSTextField)?.stringValue.contains("同一 prefix 內同名 EXE") == true })
// Header and page switcher: pages stay in the view tree, one is shown;
// 字體 is a page only while 自訂字體 is on, and the selection survives.
let gameWindow = options.window!, gameFrame = gameWindow.contentView!.superview!
func gamePage(_ title: String) -> NSView { gameControls.first { $0.identifier?.rawValue == "game-settings-page-\(title)" }! }
let pageSwitch = gameControls.first { $0.identifier?.rawValue == "game-settings-pages" } as! NSSegmentedControl
let customFonts = gameControls.compactMap { $0 as? NSSwitch }.first { $0.accessibilityLabel() == "自訂字體" }!
let removeLink = gameControls.first { $0.identifier?.rawValue == "game-settings-remove-profile" } as! NSButton
check(customFonts.state == .off && pageSwitch.segmentCount == 2, "字體 page shown without custom fonts")
check(["一般", "顯示", "字體"].filter { !gamePage($0).isHidden } == ["一般"], "options: more than one page visible")
for view in [pageSwitch, removeLink] as [NSView] {
    let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    check(gameFrame.hitTest(point)?.isDescendant(of: view) == true, "title bar covers \(view.identifier?.rawValue ?? "")")
}
check(!removeLink.isHidden && removeLink.isEnabled, "independent game lacks the remove link")
check(gameControls.contains { ($0 as? NSTextField)?.stringValue == "獨立設定" && !$0.isHidden })
customFonts.state = .on; _ = customFonts.sendAction(customFonts.action!, to: customFonts.target)
check(pageSwitch.segmentCount == 3 && pageSwitch.label(forSegment: 2) == "字體")
pageSwitch.selectedSegment = 2; _ = pageSwitch.sendAction(pageSwitch.action!, to: pageSwitch.target)
check(options.selectedPageTitle == "字體" && !gamePage("字體").isHidden && gamePage("一般").isHidden)
customFonts.state = .off; _ = customFonts.sendAction(customFonts.action!, to: customFonts.target)
check(pageSwitch.segmentCount == 2 && options.selectedPageTitle == "一般" && gamePage("字體").isHidden,
      "turning custom fonts off left the fonts page selected")
pageSwitch.selectedSegment = 1; _ = pageSwitch.sendAction(pageSwitch.action!, to: pageSwitch.target)
check(options.selectedPageTitle == "顯示")
customFonts.state = .on; _ = customFonts.sendAction(customFonts.action!, to: customFonts.target)
check(options.selectedPageTitle == "顯示", "showing the fonts page moved the selection")
customFonts.state = .off; _ = customFonts.sendAction(customFonts.action!, to: customFonts.target)
options.selectPage("一般")
let testButton = gameControls.first { $0.identifier?.rawValue == "game-settings-test" } as! NSButton
check(testButton.toolTip?.contains("last-launch.log") == true, "launch hint lost")
// A game in the shared environment: no badge, no remove link; a missing
// EXE says why testing is off.
let goneGame = CyderGameRecord(id: "profile-cccccccccccccccccccccccc", executablePath: root.appendingPathComponent("gone.exe").path)
let sharedOptions = CyderGameSettingsWindowController(game: goneGame, independent: false, settingsAccess: gameAccess)
sharedOptions.showWindow(nil)
let sharedViews = views(sharedOptions.window!.contentView!)
let sharedTest = sharedViews.first { $0.identifier?.rawValue == "game-settings-test" } as! NSButton
pump { sharedViews.contains { ($0 as? NSTextField)?.stringValue.contains("找不到遊戲執行檔") == true } }
check(!sharedTest.isEnabled)
check((sharedViews.first { $0.identifier?.rawValue == "game-settings-remove-profile" } as! NSButton).isHidden)
check(!sharedViews.contains { ($0 as? NSTextField)?.stringValue == "獨立設定" && !($0.superview?.isHidden ?? true) },
      "shared game shows the independent badge")
check(sharedViews.contains { ($0 as? NSTextField)?.stringValue == "使用共用的 Windows 環境" })
sharedOptions.close()
try renderScrollingUI(options.window!, name: "game-scrolling")
try renderScrollingUI(options.window!, name: "game-display", tab: "顯示")
var savedEvents = 0
options.onSettingsChanged = { savedEvents += 1 }
gameRetina.state = .on
check(gameScrolling.indexOfSelectedItem == 0)
gameScrolling.selectItem(at: 2)
saveButton.performClick(nil)
pump { savedEvents == 1 }
let perGame = try CyderSettingsStore.readValidated(at: settingsURL)
check(perGame.perProfile[game.id]?.retinaMode == true && !perGame.retinaMode,
             "game edit lost global preferences")
check(perGame.perProfile[game.id]?.scrolling == .traditional && perGame.scrolling == .traditional,
      "per-game scrolling edit lost global preferences")
// Re-open and verify the saved menu selection, then exercise every choice
// through the actual Apply action without starting Wine.
for (index, expected): (Int, CyderScrolling?) in [(3, .precise), (1, .unmanaged), (0, nil)] {
    let reopened = CyderGameSettingsWindowController(game: game, independent: true, settingsAccess: gameAccess)
    reopened.showWindow(nil)
    let reopenedViews = views(reopened.window!.contentView!)
    let popup = reopenedViews.first { $0.identifier?.rawValue == "game-settings-scrolling" } as! NSPopUpButton
    let apply = reopenedViews.first { $0.identifier?.rawValue == "game-settings-save" } as! NSButton
    pump { apply.isEnabled && popup.isEnabled }
    if index == 3 { check(popup.indexOfSelectedItem == 2, "persisted scrolling choice not loaded") }
    var completed = false; reopened.onSettingsChanged = { completed = true }
    popup.selectItem(at: index); apply.performClick(nil)
    pump { completed }
    let persisted = try CyderSettingsStore.readValidated(at: settingsURL)
    check(persisted.perProfile[game.id]?.scrolling == expected)
    reopened.close()
}
// A separate preferences view tests global scrolling changes while the
// application reports a running game: save only, no live registry apply.
let scrollAccess = CyderSettingsAccess(url: settingsURL)
let scrollPreferences = CyderSettingsWindowController(settingsAccess: scrollAccess)
scrollPreferences.hasRunningExes = { true }
var scrollingRegistryApplies = 0
scrollPreferences.onImmediateSave = { _ in scrollingRegistryApplies += 1; return true }
scrollPreferences.showWindow(nil)
let scrollingViews = views(scrollPreferences.window!.contentView!)
let globalScrolling = scrollingViews.first { $0.identifier?.rawValue == "settings-scrolling" } as! NSSwitch
pump { globalScrolling.isEnabled }
check(globalScrolling.state == .off, "precise scrolling should default off")
for (state, expected) in [(NSControl.StateValue.on, CyderScrolling.precise), (.off, .traditional)] {
    globalScrolling.state = state
    check(globalScrolling.sendAction(globalScrolling.action!, to: globalScrolling.target))
    pump { (try? CyderSettingsStore.readValidated(at: settingsURL).scrolling) == expected }
}
check(scrollingRegistryApplies == 0, "scrolling preference edited a live prefix")
// Graphics backends are radio rows; an unavailable one says why.
let backendRadios = (0..<5).map { index in scrollingViews.first { $0.identifier?.rawValue == "settings-graphics-backend-\(index)" } as! NSButton }
check(backendRadios.map(\.title) == ["預設", "D3DMetal", "DXMT", "DXVK", "WineD3D"])
check(backendRadios[0].state == .on && backendRadios.dropFirst().allSatisfy { $0.state == .off })
// Availability comes from the runtime presentation; drive it both ways.
func reasonLabel(_ radio: NSButton) -> NSTextField { (radio.superview as! NSStackView).arrangedSubviews[2] as! NSTextField }
scrollPreferences.runtimePresentationReader = { CyderSettingsPresentation() }
scrollPreferences.environmentPreparationDidFinish()
// Wait for the refresh itself: without CrossOver both start out disabled.
pump { !scrollAccess.isBusy && !backendRadios[1].isEnabled && !backendRadios[3].isEnabled }
check(!reasonLabel(backendRadios[1]).isHidden && reasonLabel(backendRadios[1]).stringValue.hasPrefix("不可用：")
      && (reasonLabel(backendRadios[1]).stringValue.contains("macOS 14+") || reasonLabel(backendRadios[1]).stringValue.contains("GPTK")),
      "unavailable D3DMetal does not show its reason: \(reasonLabel(backendRadios[1]).stringValue)")
check(!reasonLabel(backendRadios[3]).isHidden && reasonLabel(backendRadios[3]).stringValue.contains("DXVK"), "unavailable DXVK does not say why")
check(reasonLabel(backendRadios[0]).isHidden && reasonLabel(backendRadios[4]).isHidden, "always-available backends show a reason")
var capable = CyderSettingsPresentation(); capable.hasD3DMetal = true; capable.hasDxvk = true
scrollPreferences.runtimePresentationReader = { capable }
scrollPreferences.environmentPreparationDidFinish()
pump { !scrollAccess.isBusy && backendRadios[3].isEnabled }
check(reasonLabel(backendRadios[3]).isHidden, "available DXVK still shows a reason")
if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14 {
    check(backendRadios[1].isEnabled && reasonLabel(backendRadios[1]).isHidden, "D3DMetal stays unavailable with GPTK present")
}
scrollPreferences.runtimePresentationReader = { CyderSettingsPresentation() }
scrollPreferences.environmentPreparationDidFinish()
pump { !scrollAccess.isBusy && !backendRadios[1].isEnabled }
check(backendRadios[4].isEnabled && backendRadios[0].isEnabled)
// A refresh asked for while other work runs must still show the newest facts.
let refreshGate = DispatchSemaphore(value: 0)
var overtakenReads = 0
scrollPreferences.runtimePresentationReader = { refreshGate.wait(); return CyderSettingsPresentation() }
scrollPreferences.environmentPreparationDidFinish()
scrollPreferences.runtimePresentationReader = { overtakenReads += 1; return CyderSettingsPresentation() }
scrollPreferences.environmentPreparationDidFinish()
scrollPreferences.runtimePresentationReader = { capable }
scrollPreferences.environmentPreparationDidFinish()
refreshGate.signal()
pump { !scrollAccess.isBusy && backendRadios[3].isEnabled }
check(overtakenReads == 0, "an overtaken refresh still ran")
// Nor may a refresh discard the answer to a choice the user is waiting for.
var choiceAnswered = false
let answer = Timer(timeInterval: 0.02, repeats: true) { _ in
    if NSApp.modalWindow != nil { choiceAnswered = true; NSApp.abortModal() }
}
RunLoop.main.add(answer, forMode: .common)
scrollPreferences.resolveSelectedExecutable(root.appendingPathComponent("unknown-game.exe"))
scrollPreferences.environmentPreparationDidFinish()
pump { choiceAnswered && !scrollAccess.isBusy }
answer.invalidate()
scrollPreferences.runtimePresentationReader = { CyderSettingsPresentation() }
scrollPreferences.environmentPreparationDidFinish()
pump { !scrollAccess.isBusy && !backendRadios[3].isEnabled }
backendRadios[4].performClick(nil)
pump { (try? CyderSettingsStore.readValidated(at: settingsURL).graphicsBackend) == .wined3d }
check(backendRadios[4].state == .on && backendRadios[0].state == .off, "radio rows did not follow the choice")
backendRadios[1].state = .on
check(backendRadios[1].sendAction(backendRadios[1].action!, to: backendRadios[1].target))
check(backendRadios[1].state == .off && backendRadios[4].state == .on, "unavailable backend was selected")
backendRadios[0].performClick(nil)
pump { (try? CyderSettingsStore.readValidated(at: settingsURL).graphicsBackend) == .default }
check(scrollingViews.contains { ($0 as? NSTextField)?.stringValue == "啟用 macOS 平滑高解析度滾動，可能會造成滾動速度過快。" })
try renderScrollingUI(scrollPreferences.window!, name: "global-scrolling", tab: "一般")
scrollPreferences.close(); scrollAccess.quiesce()
// A late successful physical write may persist, but closing the window must
// prevent its callback from closing a later modal or claiming a new UI success.
let saveGate = DispatchSemaphore(value: 0), saveLock = NSLock()
var saveReads = 0
let delayed = CyderSettingsAccess(url: settingsURL, deadline: 0.03, read: { url in
    saveLock.lock(); saveReads += 1; let count = saveReads; saveLock.unlock()
    if count == 2 { saveGate.wait() }
    return try CyderSettingsStore.readValidated(at: url)
})
let late = CyderGameSettingsWindowController(game: game, independent: true, settingsAccess: delayed)
late.showWindow(nil)
let lateViews = views(late.window!.contentView!)
diagnosticState = { "late: " + lateViews.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: " | ") }
let lateSave = lateViews.first { $0.identifier?.rawValue == "game-settings-save" } as! NSButton
let lateRetina = lateViews.first { $0.identifier?.rawValue == "game-settings-retina" } as! NSSwitch
pump { lateSave.isEnabled }
var lateUI = 0; late.onSettingsChanged = { lateUI += 1 }
lateRetina.state = .off; lateSave.performClick(nil)
pump { lateViews.contains { ($0 as? NSTextField)?.stringValue.contains("儲存尚未確認") == true } }
late.close(); saveGate.signal()
var checked = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { checked = true }
pump { checked }
check(lateUI == 0, "closed settings view accepted a late write callback")
// Runtime maintenance uses the real environment operation gate and retains
// the lease past observation timeout and window close until actual completion.
let maintenanceAccess = CyderSettingsAccess(url: settingsURL, deadline: 0.03)
let maintenance = CyderSettingsWindowController(settingsAccess: maintenanceAccess)
maintenance.hasRunningExes = { false }
maintenance.showWindow(nil)
let maintenanceViews = views(maintenance.window!.contentView!)
let maintenanceRetina = maintenanceViews.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
pump { maintenanceRetina.isEnabled }
let operationGate = CyderOperationGate()
maintenance.maintenanceGate = operationGate
let mutationGate = DispatchSemaphore(value: 0), mutationLock = NSLock()
var mutationStarted = false, duplicateMutation = false
maintenance.performRuntimeMaintenance {
    check(!Thread.isMainThread)
    mutationLock.lock(); mutationStarted = true; mutationLock.unlock()
    mutationGate.wait()
    try Data("finished".utf8).write(to: root.appendingPathComponent("maintenance-result"))
}
pump { mutationLock.lock(); defer { mutationLock.unlock() }; return mutationStarted }
maintenance.performRuntimeMaintenance { duplicateMutation = true }
pump { maintenanceViews.contains { ($0 as? NSTextField)?.stringValue.contains("元件更新尚未確認") == true } }
var followingLease: CyderOperationGate.Lease?
operationGate.acquire(.environment("test-bottle")) { followingLease = $0 }
RunLoop.main.run(until: Date().addingTimeInterval(0.04))
check(followingLease == nil && !duplicateMutation)
maintenance.close(); maintenanceAccess.quiesce()
mutationGate.signal(); pump { followingLease != nil }
let physicalResult = try Data(contentsOf: root.appendingPathComponent("maintenance-result"))
check(physicalResult == Data("finished".utf8))
operationGate.release(followingLease!)
// Post-mutation presentation reads do not extend mutation ownership.
let metadataAccess = CyderSettingsAccess(url: settingsURL, deadline: 0.03)
let metadataUI = CyderSettingsWindowController(settingsAccess: metadataAccess)
metadataUI.showWindow(nil)
let metadataViews = views(metadataUI.window!.contentView!)
let metadataRetina = metadataViews.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
pump { metadataRetina.isEnabled }
let metadataGate = DispatchSemaphore(value: 0), metadataLock = NSLock()
var metadataStarted = false
metadataUI.maintenanceGate = operationGate
metadataUI.runtimePresentationReader = {
    metadataLock.lock(); metadataStarted = true; metadataLock.unlock()
    metadataGate.wait(); return CyderSettingsPresentation()
}
metadataUI.performRuntimeMaintenance { }
pump { metadataLock.lock(); defer { metadataLock.unlock() }; return metadataStarted }
var duringMetadata: CyderOperationGate.Lease?
operationGate.acquire(.environment("other-bottle")) { duringMetadata = $0 }
pump { duringMetadata != nil }
pump { metadataViews.contains { ($0 as? NSTextField)?.stringValue.contains("顯示狀態仍在確認") == true } }
operationGate.release(duringMetadata!); metadataUI.close(); metadataAccess.quiesce(); metadataGate.signal()
// Closing before the gate grants authority cancels this unscheduled action.
let queuedAccess = CyderSettingsAccess(url: settingsURL)
let queuedUI = CyderSettingsWindowController(settingsAccess: queuedAccess)
queuedUI.showWindow(nil)
let queuedViews = views(queuedUI.window!.contentView!)
let queuedRetina = queuedViews.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
pump { queuedRetina.isEnabled }
queuedUI.maintenanceGate = operationGate
var blocker: CyderOperationGate.Lease?
operationGate.acquire(.allEnvironments) { blocker = $0 }; pump { blocker != nil }
var wronglyStarted = false
queuedUI.performRuntimeMaintenance { wronglyStarted = true }
queuedUI.close(); operationGate.release(blocker!)
var afterCancel: CyderOperationGate.Lease?
operationGate.acquire(.allEnvironments) { afterCancel = $0 }; pump { afterCancel != nil }
check(!wronglyStarted)
operationGate.release(afterCancel!); queuedAccess.quiesce(); operationGate.quiesce()
// Engine updates preserve unsaved draft controls and reject direct actions.
let updateAccess = CyderSettingsAccess(url: settingsURL)
let updateUI = CyderSettingsWindowController(settingsAccess: updateAccess)
updateUI.hasRunningExes = { false }
let updateViews = views(updateUI.window!.contentView!)
let updateRetina = updateViews.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
pump { updateRetina.isEnabled }
let diskBeforeUpdate = try Data(contentsOf: settingsURL)
let draftRetina = updateRetina.state == .on ? NSControl.StateValue.off : .on
updateRetina.state = draftRetina
var engineUpdates = 0
updateUI.onPrepareEnvironment = { engineUpdates += 1 }
updateUI.updateEnvironmentState(.current(.notPrepared))
check(!updateRetina.isEnabled, "fresh settings did not lock before automatic initialization admission")
check(updateViews.compactMap { $0 as? NSProgressIndicator }.contains { !$0.isHidden })
check(updateViews.compactMap { $0 as? NSButton }.filter { $0.title == "初始化環境" }.allSatisfy { $0.isHidden })
updateUI.updateEnvironmentState(.current(.needsUpdate))
let updateButton = updateViews.compactMap { $0 as? NSButton }.first { $0.title == "更新" && !$0.isHidden }!
check(updateButton.isEnabled)
updateButton.performClick(nil)
check(engineUpdates == 1 && !updateRetina.isEnabled)
check(updateRetina.sendAction(updateRetina.action!, to: updateRetina.target))
updateButton.performClick(nil)
check(engineUpdates == 1)
let diskDuringUpdate = try Data(contentsOf: settingsURL)
check(diskDuringUpdate == diskBeforeUpdate, "busy direct target changed persisted settings")
check(updateUI.windowShouldClose(updateUI.window!), "environment update prevented closing preferences")
updateUI.updateEnvironmentState(.failed("fixture failure"))
check(updateRetina.isEnabled && updateRetina.state == draftRetina)
let retryUpdate = updateViews.compactMap { $0 as? NSButton }.first { $0.title == "重試" && !$0.isHidden }!
retryUpdate.performClick(nil); check(engineUpdates == 2)
updateUI.updateEnvironmentState(.current(.ready))
var updatedPresentation = CyderSettingsPresentation(); updatedPresentation.engineVersion = "fixture-installed-new-engine"
updateUI.runtimePresentationReader = { updatedPresentation }
updateUI.environmentPreparationDidFinish()
pump { updateViews.contains { ($0 as? NSTextField)?.stringValue == "fixture-installed-new-engine" } }
check(updateRetina.state == draftRetina, "runtime facts refresh overwrote unsaved draft")
let diskAfterUpdate = try Data(contentsOf: settingsURL)
check(diskAfterUpdate == diskBeforeUpdate)
updateUI.close(); updateAccess.quiesce()
// A slow settings read completing during preparation cannot reenable controls.
let lateReadGate = DispatchSemaphore(value: 0)
let lateReadAccess = CyderSettingsAccess(url: settingsURL, read: { url in
    lateReadGate.wait(); return try CyderSettingsStore.readValidated(at: url)
})
let lateReadUI = CyderSettingsWindowController(settingsAccess: lateReadAccess)
lateReadUI.updateEnvironmentState(.preparing("fixture preparation"))
let lateReadViews = views(lateReadUI.window!.contentView!)
lateReadGate.signal(); pump { !lateReadAccess.isBusy }
check(lateReadViews.compactMap { $0 as? NSControl }.allSatisfy { !$0.isEnabled }, "late reload unlocked preparing settings")
let lockedNav = lateReadViews.compactMap { $0 as? CyderSettingsNavItemView }
check(lockedNav.last!.accessibilityPerformPress() && lateReadUI.selectedPageTitle == "除錯", "sidebar locked during preparation")
lateReadUI.updateEnvironmentState(.current(.ready))
let restoredRetina = lateReadViews.first { $0.identifier?.rawValue == "settings-retina" } as! NSSwitch
check(restoredRetina.isEnabled)
lateReadUI.close(); lateReadAccess.quiesce()
print("PASS engine settings: shared update/retry callback, busy direct-action refusal, close allowed, draft preservation, installed version refresh, late reload stays locked")
if let path = ProcessInfo.processInfo.environment["CYDER_TEST_RENDER"] {
    let content = preferences.window!.contentView!
    content.layoutSubtreeIfNeeded()
    if let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
preferences.close(); options.close(); access.quiesce(); gameAccess.quiesce(); delayed.quiesce()
for (name, window) in [("preferences", preferences.window!), ("game options", options.window!), ("shared game options", sharedOptions.window!)] {
    let bad = typeScaleViolations(window.contentView!.superview!)
    check(bad.isEmpty, "\(name) leaves the type scale: \(bad)")
}
// Winetricks picker: the list is as tall as its rows (no gap above a short
// list) and starts at the top when it has to scroll.
func checkWinetricksList(_ groups: [(String, [CyderWinetricksComponent])], name: String) {
    let (scroll, checkboxes) = cyderWinetricksPickerList(groups)
    let document = scroll.documentView!
    let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = scroll
    scroll.layoutSubtreeIfNeeded()
    let natural = document.frame.height
    check(natural > 0, "\(name): list has no height")
    check(abs(scroll.frame.height - min(natural, 310)) < 1,
          "\(name): picker list is \(scroll.frame.height)pt for \(natural)pt of rows (gap above the list)")
    let first = checkboxes.first!.0
    check(!first.visibleRect.isEmpty, "\(name): first checkbox starts out of view")
    let top = first.convert(first.bounds, to: scroll)
    let fromTop = scroll.isFlipped ? top.minY : scroll.bounds.height - top.maxY
    check(fromTop < 40, "\(name): first checkbox is \(fromTop)pt below the list top")
    let last = checkboxes.last!.0
    let lastInDocument = last.convert(last.bounds, to: document)
    check(natural - lastInDocument.maxY >= 3, "\(name): no room below the last checkbox for its focus ring")
}
checkWinetricksList(cyderWinetricksComponentGroups, name: "shipped catalog")
checkWinetricksList([("A", (0..<12).map { CyderWinetricksComponent(title: "Item \($0)", verb: "v\($0)") }),
                     ("B", (0..<12).map { CyderWinetricksComponent(title: "Item B\($0)", verb: "b\($0)") })],
                    name: "long catalog")
try Data("completed\n".utf8).write(to: root.appendingPathComponent("ui-completed"))
print("PASS formal settings AppKit: slow first load, bounded reopen, responsive event loop, global and per-game save actions, late close fence (no Wine)")
