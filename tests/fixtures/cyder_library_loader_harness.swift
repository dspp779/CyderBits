import AppKit
import Foundation
import Darwin

func pump(_ condition: () -> Bool, timeout: TimeInterval = 5) {
    let until = ProcessInfo.processInfo.systemUptime + timeout
    while !condition() && ProcessInfo.processInfo.systemUptime < until { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    precondition(condition(), "library harness timeout")
}
func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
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
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let exe = root.appendingPathComponent("sample.exe")
try Data().write(to: exe)
let production = CyderLibraryLoader()
var snapshot: CyderLibrarySnapshot?
var failed = false
production.onUpdate = { update in
    if case .ready(let value) = update { snapshot = value }
    if case .failed = update { failed = true }
}
production.request(.add(exe))
pump { snapshot != nil }
precondition(snapshot!.games.count == 1)
let firstID = snapshot!.games[0].id
try FileManager.default.removeItem(at: exe)
snapshot = nil
production.request()
pump { snapshot != nil }
precondition(snapshot!.games.first?.id == firstID, "unmounted/missing EXE deleted from library")
let library = CyderPaths.support.appendingPathComponent("game-library.json")
let beforeReadOnly = try Data(contentsOf: library)
let readOnly = CyderLibraryLoader(readOnly: true)
var readOnlySnapshot: CyderLibrarySnapshot?
readOnly.onUpdate = { if case .ready(let value) = $0 { readOnlySnapshot = value } }
readOnly.request(); pump { readOnlySnapshot != nil }
precondition(readOnlySnapshot!.games.count == 1)
var denied: Bool?
precondition(!readOnly.request(.add(exe)) { denied = $0 })
precondition(denied == false)
let afterReadOnly = try Data(contentsOf: library)
precondition(beforeReadOnly == afterReadOnly, "read-only browse mutated library history")
readOnly.quiesce()
let corrupt = Data("malformed-history".utf8)
try corrupt.write(to: library)
production.request()
pump { failed }
let preserved = try Data(contentsOf: library)
precondition(preserved == corrupt, "failed refresh overwrote corrupt history")
production.quiesce()

let app = NSApplication.shared
quietWindows()
app.setActivationPolicy(.accessory)
final class Counter {
    let lock = NSLock(); var count = 0
    func increment() { precondition(!Thread.isMainThread); lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
let counter = Counter(), gate = DispatchSemaphore(value: 0)
let loader = CyderLibraryLoader(deadline: 0.05, read: { _ in
    counter.increment(); gate.wait()
    return .init(games: [], independentIDs: [])
})
let start = ProcessInfo.processInfo.systemUptime
let controller = CyderGameLibraryWindowController(loader: loader)
controller.updateEnvironmentState(.current(.ready))
controller.showWindow(nil)
controller.prepareForDisplay()
precondition(ProcessInfo.processInfo.systemUptime - start < 1, "window creation waited for data")
var preferences = 0, prepare = 0
controller.onOpenPreferences = { preferences += 1 }
controller.onPrepareEnvironment = { prepare += 1 }
let buttons = views(controller.window!.contentView!.superview!).compactMap { $0 as? NSButton }
let preferencesButton = buttons.first { $0.toolTip == "偏好設定" }!
preferencesButton.performClick(nil)
controller.updateEnvironmentState(.current(.unknown))
let environmentButton = buttons.first { $0.title == "重新檢查" }!
environmentButton.performClick(nil)
controller.updateEnvironmentState(.current(.ready))
precondition(preferences == 1 && prepare == 1)
for _ in 0..<50 { controller.prepareForDisplay() }
var tick = false
DispatchQueue.main.async { tick = true }
pump { tick && views(controller.window!.contentView!).contains { ($0 as? NSTextField)?.stringValue.contains("讀取時間較長") == true } }
precondition(counter.value == 1, "refresh grew blocked workers")
gate.signal()
pump { !loader.isBusy }
precondition(views(controller.window!.contentView!).contains { ($0 as? NSTextField)?.stringValue == "尚未加入遊戲" })
precondition(typeScaleViolations(controller.window!.contentView!.superview!).isEmpty, "empty library leaves the type scale: \(typeScaleViolations(controller.window!.contentView!.superview!))")
controller.showRecoveryNotice()
let dismiss = views(controller.window!.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "關閉提示" }!
dismiss.performClick(nil)
precondition(dismiss.superview!.isHidden)
if let path = ProcessInfo.processInfo.environment["CYDER_TEST_RENDER"] {
    controller.updateEnvironmentState(.current(.needsUpdate))
    controller.showRecoveryNotice()
    controller.window!.contentView!.layoutSubtreeIfNeeded()
    let view = controller.window!.contentView!
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
controller.quiesce(); controller.close()
let lateGate = DispatchSemaphore(value: 0)
var updates = 0
let late = CyderLibraryLoader(deadline: 0.05, read: { _ in lateGate.wait(); return .init(games: [], independentIDs: []) })
late.onUpdate = { _ in updates += 1 }
late.request(); late.quiesce(); lateGate.signal()
var completed = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { completed = true }
pump { completed }
precondition(updates == 1 && !late.request(), "quit permitted late update/new work")
let readonlyLoader = CyderLibraryLoader(readOnly: true, read: { _ in
    .init(games: [.init(id: firstID, executablePath: exe.path)], independentIDs: [])
})
let readonlyController = CyderGameLibraryWindowController(loader: readonlyLoader, readOnly: true)
var forbiddenActions = 0
readonlyController.onLaunch = { _, _ in forbiddenActions += 1 }
readonlyController.onPrepareEnvironment = { forbiddenActions += 1 }
readonlyController.onOpenPreferences = { forbiddenActions += 1 }
readonlyController.showWindow(nil); readonlyController.prepareForDisplay()
pump { !readonlyLoader.isBusy }
let readonlyButtons = views(readonlyController.window!.contentView!.superview!).compactMap { $0 as? NSButton }
for button in readonlyButtons where button.title == "重新檢查" || button.toolTip == "偏好設定" || button.toolTip == "加入遊戲" {
    precondition(!button.isEnabled); button.performClick(nil)
}
let collection = views(readonlyController.window!.contentView!).compactMap { $0 as? NSCollectionView }.first!
let tile = readonlyController.collectionView(collection, itemForRepresentedObjectAt: IndexPath(item: 0, section: 0)) as! CyderGameTileItem
precondition(tile.view.accessibilityHelp()?.contains("唯讀") == true)
tile.onDoubleClick?()
guard let context = tile.onContextMenu?() else { fputs("FAIL missing read-only context menu\n", stderr); exit(1) }
precondition(context.items[0].isEnabled == false && context.items[1].isEnabled == false)
precondition(forbiddenActions == 0, "read-only UI invoked a mutation/launch callback")
precondition(!readonlyController.addDroppedFiles([exe]), "read-only library accepted a dropped EXE")
precondition(forbiddenActions == 0 && !readonlyLoader.isBusy)
readonlyController.quiesce(); readonlyController.close()

// Exercise the actual context-menu targets with stalled filesystem and
// installer adapters. No Finder opening or user Applications writes occur.
let fileGame = CyderGameRecord(id: firstID, executablePath: exe.path)
let otherGame = CyderGameRecord(id: "second", executablePath: root.appendingPathComponent("other.exe").path)
let metadataGate = DispatchSemaphore(value: 0), metadataCounter = Counter()
let fileLoader = CyderLibraryLoader(read: { operation in
    if case .setMacApp = operation { metadataCounter.increment(); metadataGate.wait() }
    return .init(games: [fileGame, otherGame], independentIDs: [])
})
DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
    fputs("FAIL: file-action fixture deadline\n", stderr); _exit(79)
}
let fileController = CyderGameLibraryWindowController(loader: fileLoader)
fileController.updateEnvironmentState(.current(.ready))
fileController.fileActionDeadline = 0.05
fileController.showWindow(nil); fileController.prepareForDisplay()
pump { !fileLoader.isBusy }
let fileCollection = views(fileController.window!.contentView!).compactMap { $0 as? NSCollectionView }.first!
let fileTile = fileController.collectionView(fileCollection, itemForRepresentedObjectAt: IndexPath(item: 0, section: 0)) as! CyderGameTileItem
let otherTile = fileController.collectionView(fileCollection, itemForRepresentedObjectAt: IndexPath(item: 1, section: 0)) as! CyderGameTileItem
// VoiceOver, mouse and native keyboard selection must agree on the game that Return launches.
var launched: [URL] = []
fileController.onLaunch = { url, _ in launched.append(url) }
precondition(otherTile.view.accessibilityLabel() == otherGame.displayName)
precondition(otherTile.view.accessibilityPerformPress())
precondition(fileCollection.selectionIndexPaths == [IndexPath(item: 1, section: 0)])
func pressReturn(repeated: Bool) {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                timestamp: 0, windowNumber: fileController.window!.windowNumber,
                                context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                isARepeat: repeated, keyCode: 36)!
    fileCollection.keyDown(with: event)
}
pressReturn(repeated: false)
pressReturn(repeated: true)
precondition(launched == [otherGame.executableURL])
fileController.prepareForDisplay()
pump { !fileLoader.isBusy }
precondition(fileCollection.selectionIndexPaths == [IndexPath(item: 1, section: 0)])
let launchButton = views(fileController.window!.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "啟動遊戲" }!
fileTile.onClick?()
launchButton.performClick(nil)
precondition(launched == [otherGame.executableURL, fileGame.executableURL])
for count in 1...3 {
    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [],
                                 timestamp: 0, windowNumber: fileController.window!.windowNumber,
                                 context: nil, eventNumber: count, clickCount: count, pressure: 1)!
    otherTile.view.mouseDown(with: event)
}
precondition(launched == [otherGame.executableURL, fileGame.executableURL, otherGame.executableURL],
             "triple-click accepted two launches")
print("PASS selection: native index, AX press, Return repeat suppression, visible primary action, refresh keeps selected ID")
// Real AppKit events and previously-created menus cannot bypass preparation.
let beforeBlocked = launched.count
var updateRequests = 0, forbiddenPreferences = 0
fileController.onPrepareEnvironment = { updateRequests += 1 }
fileController.onOpenPreferences = { forbiddenPreferences += 1 }
fileController.updateEnvironmentState(.current(.notPrepared))
precondition(!fileCollection.isSelectable, "fresh environment was interactive before automatic preparation admission")
let pendingButtons = views(fileController.window!.contentView!.superview!).compactMap { $0 as? NSButton }
precondition(pendingButtons.filter { $0.title == "初始化環境" }.allSatisfy { $0.isHidden })
precondition(pendingButtons.filter { ["遊戲選項…", "啟動遊戲"].contains($0.title) }.allSatisfy { !$0.isEnabled })
precondition(views(fileController.window!.contentView!.superview!).compactMap { $0 as? NSProgressIndicator }.contains { !$0.isHidden })
fileController.updateEnvironmentState(.current(.needsUpdate))
let allFileButtons = views(fileController.window!.contentView!.superview!).compactMap { $0 as? NSButton }
let updateLink = allFileButtons.first { $0.title == "有可用的引擎更新" }!
precondition(!updateLink.isBordered && updateLink.isEnabled && updateLink.contentTintColor == .systemYellow)
let staleMenu = fileTile.onContextMenu!()!
updateLink.performClick(nil)
precondition(updateRequests == 1)
for button in allFileButtons where ["偏好設定", "重新整理遊戲庫", "加入遊戲"].contains(button.toolTip ?? "") || ["遊戲選項…", "啟動遊戲"].contains(button.title) {
    precondition(!button.isEnabled, "busy library left a command enabled")
    // sendAction deliberately bypasses disabled-button dispatch.
    if let action = button.action { NSApp.sendAction(action, to: button.target, from: button) }
}
pressReturn(repeated: false)
fileTile.onClick?(); fileTile.onDoubleClick?()
for index in staleMenu.items.indices { staleMenu.performActionForItem(at: index) }
precondition(launched.count == beforeBlocked && forbiddenPreferences == 0 && updateRequests == 1)
precondition(!fileCollection.isSelectable)
precondition(fileTile.onContextMenu!()!.items.isEmpty)
fileController.window!.contentView!.layoutSubtreeIfNeeded()
for visible in fileCollection.visibleItems() {
    precondition(!visible.view.accessibilityPerformPress(), "disabled icon accepted accessibility press")
}
precondition(views(fileController.window!.contentView!.superview!).compactMap { $0 as? NSProgressIndicator }.contains { !$0.isHidden })
fileController.updateEnvironmentState(.failed("fixture update failed; manual retry"))
let retryUpdate = allFileButtons.first { $0.title == "重試" }!
precondition(retryUpdate.isEnabled)
retryUpdate.performClick(nil)
precondition(updateRequests == 2)
fileController.updateEnvironmentState(.current(.ready))
precondition(launchButton.isEnabled && fileCollection.isSelectable)
pressReturn(repeated: false)
precondition(launched.count == beforeBlocked + 1, "success did not restore launch interaction")
// Title-bar status pill: an idle, ready library says so; program counts and
// actionable environment states share the pill and never hide each other.
let frameView = fileController.window!.contentView!.superview!
func titleBarLabel(_ text: String) -> NSTextField? {
    views(frameView).compactMap { $0 as? NSTextField }.first { $0.stringValue == text && !$0.isHiddenOrHasHiddenAncestor }
}
fileController.updateProgramActivity(CyderLifecycle.ProgramActivity())
precondition(titleBarLabel("環境已就緒") != nil, "idle ready library did not say 環境已就緒")
var busyActivity = CyderLifecycle.ProgramActivity()
busyActivity.running = 123; busyActivity.launchers = 45
fileController.updateProgramActivity(busyActivity)
fileController.window!.setContentSize(NSSize(width: 500, height: 320))
let content = fileController.window!.contentView!
frameView.layoutSubtreeIfNeeded()
let activity = views(frameView).compactMap { $0 as? NSTextField }.first { $0.toolTip == "執行中 123 · 啟動器 45" }!
precondition(!activity.isHiddenOrHasHiddenAncestor && !views(content).contains(activity), "activity is not in the title bar")
let activityFrame = activity.convert(activity.bounds, to: nil)
let titleBarButtons = views(frameView).compactMap { $0 as? NSButton }.filter { ["偏好設定", "重新整理遊戲庫", "加入遊戲"].contains($0.toolTip ?? "") }
precondition(titleBarButtons.count == 3)
for button in titleBarButtons {
    precondition(!activityFrame.intersects(button.convert(button.bounds, to: nil)), "status pill overlaps a title-bar button")
}
fileController.updateEnvironmentState(.failed("fixture failure"))
precondition(!retryUpdate.isHiddenOrHasHiddenAncestor && !activity.isHiddenOrHasHiddenAncestor,
             "a running count hid an actionable environment state")
fileController.updateEnvironmentState(.current(.ready))
// Selection bar: the selected game's name and state beside its actions.
fileController.runningLaunch = { $0 == fileGame.executableURL ? "fixture-launch" : nil }
fileController.programClosePhase = { _ in .none }
fileTile.onClick?()
fileController.refreshRunningState()
content.layoutSubtreeIfNeeded()
let barTitle = views(content).compactMap { $0 as? NSTextField }.first { $0.stringValue == fileGame.displayName }!
precondition(views(content).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "執行中" && !$0.isHidden })
precondition(typeScaleViolations(frameView).isEmpty, "library leaves the type scale: \(typeScaleViolations(frameView))")
// Status text uses the role colours; 沒有回應 is not colour alone.
let runningLabel = views(content).compactMap { $0 as? NSTextField }.first { $0.stringValue == "執行中" }!
precondition(runningLabel.textColor == CyderDesign.Role.ready, "執行中 is not the ready role colour")
fileController.programClosePhase = { _ in .notResponding }
fileController.refreshRunningState()
precondition(runningLabel.stringValue == "▲ 沒有回應" && runningLabel.textColor == CyderDesign.Role.warning
             && runningLabel.accessibilityLabel() == "沒有回應", "沒有回應 lacks ▲ or the warning colour")
fileController.programClosePhase = { _ in .none }
fileController.refreshRunningState()
precondition(runningLabel.stringValue == "執行中" && runningLabel.accessibilityLabel() == "執行中")
let barTitleFrame = barTitle.convert(barTitle.bounds, to: content)
let right = launchButton.convert(launchButton.bounds, to: content)
precondition(launchButton.title == "顯示" && content.bounds.contains(right), "launch action left the window")
precondition(!barTitleFrame.intersects(right) && barTitleFrame.maxX <= right.minX, "selected name overlaps the actions")
precondition(abs(barTitleFrame.midY - right.midY) < 12, "selected name is not beside its actions")
func liveTile(_ index: Int) -> CyderGameTileItem { fileCollection.item(at: IndexPath(item: index, section: 0)) as! CyderGameTileItem }
precondition(liveTile(0).view.accessibilityValue() as? String == "已選取，執行中", "running tile is not announced")
precondition(liveTile(1).view.accessibilityValue() as? String ?? "" == "", "idle tile is announced as running")
// Hover fades in (120 ms) under the tile's content; Reduce Motion lands it at once.
let hoverTile = liveTile(1).view
let hover = views(hoverTile).compactMap { $0 as? CyderGameTileHoverView }.first!
precondition(hoverTile.subviews.first === hover && hover.alphaValue == 0, "hover fill is not under the tile content")
func pointer(_ type: NSEvent.EventType) -> NSEvent {
    NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                           windowNumber: fileController.window!.windowNumber, context: nil,
                           eventNumber: 0, trackingNumber: 0, userData: nil)!
}
CyderDesign.Motion.reduceMotionOverride = true
hoverTile.mouseEntered(with: pointer(.mouseEntered))
precondition(hover.alphaValue == 1 && hover.layer?.animation(forKey: "cyder.fade") == nil, "reduced hover animated")
hoverTile.mouseExited(with: pointer(.mouseExited))
precondition(hover.alphaValue == 0)
CyderDesign.Motion.reduceMotionOverride = false
hoverTile.mouseEntered(with: pointer(.mouseEntered))
precondition(hover.alphaValue == 1 && hover.layer?.animation(forKey: "cyder.fade") != nil, "hover does not fade")
hoverTile.mouseExited(with: pointer(.mouseExited))
precondition(hover.alphaValue == 0)
CyderDesign.Motion.reduceMotionOverride = nil
// A tile made again by a reload keeps its running dot.
fileController.prepareForDisplay()
pump { !fileLoader.isBusy }
content.layoutSubtreeIfNeeded()
precondition(liveTile(0).view.accessibilityValue() as? String == "已選取，執行中", "reload dropped the running dot")
fileController.runningLaunch = nil
fileController.refreshRunningState()
precondition(launchButton.title == "啟動遊戲" && liveTile(0).view.accessibilityValue() as? String == "已選取")
// The selected tile's glow grows in once; a reload does not replay it.
func tileIcon(_ index: Int) -> NSImageView { views(liveTile(index).view).compactMap { $0 as? NSImageView }.first! }
CyderDesign.Motion.reduceMotionOverride = false
liveTile(1).onClick?()
pump { tileIcon(1).shadow != nil }
precondition(tileIcon(1).layer?.animation(forKey: "cyder.reveal-shadow") != nil, "selection glow does not grow in")
tileIcon(1).layer?.removeAllAnimations()
fileController.prepareForDisplay()
pump { !fileLoader.isBusy }
content.layoutSubtreeIfNeeded()
precondition(tileIcon(1).shadow != nil && tileIcon(1).layer?.animation(forKey: "cyder.reveal-shadow") == nil,
             "a reload replayed the selection glow")
// Launching bounces the bottom bar's icon, not the tile's (the progress window
// covers the tile at once); Reduce Motion keeps it still.
let barIcon = views(fileController.window!.contentView!).first { $0.identifier?.rawValue == "library-selection-icon" }!
barIcon.layer?.removeAllAnimations()  // earlier launches in this harness bounced it
var launches = 0
let previousLaunch = fileController.onLaunch
fileController.onLaunch = { _, _ in launches += 1 }
CyderDesign.Motion.reduceMotionOverride = true
launchButton.performClick(nil)
precondition(launches == 1 && barIcon.layer?.animation(forKey: "cyder.bounce") == nil, "reduced launch bounced")
CyderDesign.Motion.reduceMotionOverride = false
launchButton.performClick(nil)
precondition(launches == 2 && barIcon.layer?.animation(forKey: "cyder.bounce") != nil, "launch did not bounce the bar icon")
precondition(tileIcon(1).layer?.animation(forKey: "cyder.bounce") == nil, "launch bounced the tile hidden under the progress window")
fileController.onLaunch = previousLaunch
CyderDesign.Motion.reduceMotionOverride = nil
liveTile(0).onClick?()
// Hover must show on the window background in both appearances (it was
// white on white in light mode). Render the fill and compare with the window.
for name in [NSAppearance.Name.aqua, .darkAqua] {
    let appearance = NSAppearance(named: name)!
    let probe = CyderGameTileHoverView(frame: NSRect(x: 0, y: 0, width: 96, height: 120))
    probe.appearance = appearance
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 120, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    var window = NSColor.clear
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    appearance.performAsCurrentDrawingAppearance {
        window = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)!
        window.setFill(); probe.bounds.fill()
        probe.draw(probe.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    let fill = bitmap.colorAt(x: 48, y: 60)!.usingColorSpace(.sRGB)!
    let delta = abs(fill.redComponent - window.redComponent) + abs(fill.greenComponent - window.greenComponent) + abs(fill.blueComponent - window.blueComponent)
    precondition(delta * 255 >= 3 * 8, "hover fill is invisible in \(name.rawValue): \(fill) on \(window)")
}
// Names wrap between words ("Pretty Derby", not "Pre/tty"); CJK still breaks per character.
let nameCell = views(fileTile.view).compactMap { $0 as? NSTextField }.first { $0.stringValue == fileGame.displayName }!.cell!
precondition(nameCell.lineBreakMode == .byWordWrapping && nameCell.wraps && nameCell.truncatesLastVisibleLine)
let savedName = nameCell.stringValue
let oneLine = nameCell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: 1_000)).height
nameCell.stringValue = "仙劍奇俠傳四完整版加強重製紀念版本合輯"
precondition(nameCell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 80, height: 1_000)).height > oneLine * 1.8,
             "a CJK name with no spaces did not wrap")
nameCell.stringValue = "Umamusume Pretty Derby"
precondition(nameCell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 80, height: 1_000)).height < oneLine * 2.5,
             "a spaced Latin name broke into more than two lines")
nameCell.stringValue = savedName
print("PASS environment UI: update link, real disabled buttons/targets/menus/keyboard/AX, progress, failed retry, success restore, title-bar status pill, selection bar")


func contextAction(_ tile: CyderGameTileItem, _ title: String) {
    let menu = tile.onContextMenu!()!
    guard let index = menu.items.firstIndex(where: { $0.title == title }) else {
        fputs("FAIL missing context action \(title); menu=\(menu.items.map(\.title))\n", stderr); exit(1)
    }
    menu.performActionForItem(at: index)
}
func fileMessage(_ text: String) -> Bool {
    views(fileController.window!.contentView!).contains { ($0 as? NSTextField)?.stringValue.contains(text) == true }
}
var revealed: [URL] = []
fileController.revealInFinder = { precondition(Thread.isMainThread); revealed += $0 }
let fileCounter = Counter(), fileGate = DispatchSemaphore(value: 0)
fileController.fileExists = { _ in fileCounter.increment(); fileGate.wait(); return true }
for _ in 0..<40 { contextAction(fileTile, "顯示於 Finder") }
pump { fileMessage("檔案位置尚未確認") }
precondition(fileCounter.value == 1)
precondition(fileTile.onContextMenu!()!.items.last!.isEnabled == false)
fileGate.signal()
pump { fileTile.onContextMenu!()!.items.last!.isEnabled }
precondition(revealed.isEmpty, "late filesystem result opened Finder")
fileController.fileExists = { _ in precondition(!Thread.isMainThread); return true }
contextAction(fileTile, "顯示於 Finder")
pump { revealed.count == 1 }
precondition(revealed == [exe])
// A newer selection also revokes the meaning of the original target.
let selectionGate = DispatchSemaphore(value: 0), selectionCounter = Counter()
fileController.fileExists = { _ in selectionCounter.increment(); selectionGate.wait(); return true }
contextAction(fileTile, "顯示於 Finder")
pump { selectionCounter.value == 1 }
_ = otherTile.onContextMenu?()
selectionGate.signal()
pump { otherTile.onContextMenu!()!.items.last!.isEnabled }
precondition(revealed.count == 1, "changed selection opened the old target")
var installs = 0
var installCompletion: ((Result<URL, Error>) -> Void)?
fileController.installMacLauncher = { _, completion in installs += 1; installCompletion = completion }
for _ in 0..<40 { contextAction(fileTile, "加入 macOS 應用程式") }
pump { fileMessage("建立結果尚未確認") }
precondition(installs == 1 && !fileTile.onContextMenu!()!.items[0].isEnabled)
installCompletion?(.success(root.appendingPathComponent("Late.app")))
precondition(fileMessage("建立結果尚未確認") && !fileLoader.isBusy, "late install changed presentation or metadata")
precondition(fileTile.onContextMenu!()!.items[0].isEnabled)
contextAction(fileTile, "加入 macOS 應用程式")
precondition(installs == 2)
installCompletion?(.success(root.appendingPathComponent("Saved.app")))
pump { metadataCounter.value == 1 }
precondition(!fileTile.onContextMenu!()!.items[0].isEnabled)
fileController.close(); fileController.showWindow(nil)
metadataGate.signal()
pump { !fileLoader.isBusy && fileTile.onContextMenu!()!.items[0].isEnabled }
precondition(NSApp.modalWindow == nil, "old persistence completion opened a success dialog")
contextAction(fileTile, "加入 macOS 應用程式")
precondition(installs == 3)
let quitGate = DispatchSemaphore(value: 0), quitCounter = Counter()
fileController.fileExists = { _ in quitCounter.increment(); quitGate.wait(); return true }
contextAction(fileTile, "顯示於 Finder")
pump { quitCounter.value == 1 }
let quitMenu = fileTile.onContextMenu!()!
fileController.quiesce()
installCompletion?(.success(root.appendingPathComponent("Quit.app")))
quitGate.signal()
precondition(fileTile.onContextMenu!()!.items.isEmpty, "quiesced library exposed a new menu")
for item in quitMenu.items {
    if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
}
var quitSettled = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { quitSettled = true }
pump { quitSettled }
precondition(installs == 3 && quitCounter.value == 1 && revealed.count == 1 && !fileLoader.isBusy)
fileController.close()
// The default installer also delivers preflight failure asynchronously on main.
var defaultInstallFinished = false
CyderMacLauncherInstaller.install(game: fileGame) { result in
    precondition(Thread.isMainThread)
    guard case .failure(CyderMacLauncherError.missingExecutable) = result else { preconditionFailure("missing executable preflight") }
    defaultInstallFinished = true
}
precondition(!defaultInstallFinished, "installer performed synchronous preflight completion")
pump { defaultInstallFinished }
// Run the production installer against an isolated helper that only emits a
// large failure. It never writes the computed Applications destination.
let helperDirectory = Bundle.main.resourceURL!.appendingPathComponent("ogom-scripts")
precondition(helperDirectory.path.hasPrefix(root.deletingLastPathComponent().path + "/"))
try FileManager.default.createDirectory(at: helperDirectory, withIntermediateDirectories: true)
let failingHelper = helperDirectory.appendingPathComponent("cyder-create-mac-launcher.sh")
try """
#!/bin/bash
for ((i=0; i<4096; i++)); do printf 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx'; done >&2
exit 7
""".write(to: failingHelper, atomically: true, encoding: .utf8)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: failingHelper.path)
try Data().write(to: exe)
var largeFailureFinished = false
CyderMacLauncherInstaller.install(game: fileGame) { result in
    precondition(Thread.isMainThread)
    guard case .failure(CyderMacLauncherError.scriptFailed(let detail)) = result else { preconditionFailure("helper failure lost") }
    precondition(detail.hasPrefix("（內容較長，以下為最後一段）\n"), "truncation was not disclosed")
    precondition(detail.filter { $0 == "x" }.count == 65_536, "helper error tail was not bounded")
    largeFailureFinished = true
}
pump { largeFailureFinished }
print("PASS installer: actual native child, 128 KiB stderr drained with 64 KiB tail, main completion, no Applications writes")
print("PASS file actions: actual menu, off-main stalled read, one physical worker, deadline/selection/quit fences, installer late result and asynchronous preflight")

// Drag and drop: one .exe, through the same gates and add path as 加入遊戲.
let dropLock = NSLock()
var dropped: [URL] = []
let dropLoader = CyderLibraryLoader(read: { operation in
    if case .add(let url) = operation { dropLock.lock(); dropped.append(url); dropLock.unlock() }
    return .init(games: [], independentIDs: [])
})
let dropController = CyderGameLibraryWindowController(loader: dropLoader)
precondition(dropController.window!.contentView!.registeredDraggedTypes.contains(.fileURL), "library does not accept file drops")
dropController.updateEnvironmentState(.current(.notPrepared))
precondition(!dropController.addDroppedFiles([exe]), "drop accepted before the environment was ready")
dropController.updateEnvironmentState(.current(.ready))
dropController.showWindow(nil); dropController.prepareForDisplay()
pump { !dropLoader.isBusy }
precondition(!dropController.addDroppedFiles([root.appendingPathComponent("notes.txt")]), "drop accepted a non-EXE")
precondition(!dropController.addDroppedFiles([exe, exe]), "drop accepted several files at once")
precondition(!dropController.addDroppedFiles([URL(string: "https://example.invalid/game.exe")!]), "drop accepted a web URL")
precondition(dropController.addDroppedFiles([root.appendingPathComponent("UPPER.EXE")]), "drop refused an upper-case .EXE")
precondition(!dropController.addDroppedFiles([exe]), "drop accepted while the library was busy")
pump { !dropLoader.isBusy }
dropLock.lock(); let droppedNow = dropped; dropLock.unlock()
precondition(droppedNow == [root.appendingPathComponent("UPPER.EXE")], "drop did not go through the add path once")
precondition(views(dropController.window!.contentView!).contains { ($0 as? NSTextField)?.stringValue == "也可以把 EXE 拖到這裡" })
// The real AppKit entry points, with a private pasteboard.
final class FixtureDrag: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard
    init(_ urls: [URL]) {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("cyder-fixture-\(UUID().uuidString)"))
        pasteboard.clearContents(); pasteboard.writeObjects(urls as [NSURL])
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
let dropRoot = dropController.window!.contentView!
precondition(dropRoot.draggingEntered(FixtureDrag([root.appendingPathComponent("notes.txt")])) == [], "drag offered to accept a non-EXE")
let realDrag = FixtureDrag([root.appendingPathComponent("Dragged.exe")])
precondition(dropRoot.draggingEntered(realDrag) == .copy, "drag refused one EXE")
precondition(dropRoot.performDragOperation(realDrag), "drop of one EXE failed")
pump { !dropLoader.isBusy }
dropLock.lock(); let draggedNow = dropped; dropLock.unlock()
precondition(draggedNow.last == root.appendingPathComponent("Dragged.exe"), "real drop did not reach the add path")
realDrag.pasteboard.releaseGlobally()
dropController.quiesce(); dropController.close()
print("PASS drag and drop: one EXE, ready and idle only, read-only refused, same add path")
let unavailable = CyderUnavailableWindowController()
var browsed = 0, diagnostics = 0, quits = 0
unavailable.onLibrary = { browsed += 1 }; unavailable.onDiagnostics = { diagnostics += 1 }; unavailable.onQuit = { quits += 1 }
unavailable.update(.forwardUnconfirmed); unavailable.showWindow(nil)
let fallbackViews = views(unavailable.window!.contentView!)
precondition(fallbackViews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("不代表取消") })
for button in fallbackViews.compactMap({ $0 as? NSButton }) { button.performClick(nil) }
precondition(browsed == 1 && diagnostics == 1 && quits == 1)
if let path = ProcessInfo.processInfo.environment["CYDER_TEST_RENDER"] {
    let view = unavailable.window!.contentView!; view.layoutSubtreeIfNeeded()
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path + ".unavailable.png"))
}
unavailable.close()
print("PASS read-only fallback: unchanged persisted metadata, mutation refusal, disabled and guarded actual UI actions, uncertain wording, browse/log/quit controls")
try Data("ok".utf8).write(to: root.appendingPathComponent("ui-completed"))
print("PASS library: actual persisted add, unavailable EXE retained, corrupt history preserved, off-main bounded worker, actual AppKit controls during hang, inline deadline, no duplicate work, quit fences late results")
