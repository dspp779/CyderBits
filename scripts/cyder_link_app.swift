// Executable of the generated "gamania Games Manager.app" (~/Applications/Cyder).
//
// This app, not Cyder.app, declares gamaniagames://, so the link has a handler
// only after Games Manager is installed and the user agreed. macOS delivers a
// link as an Apple event, which the shell-script launchers of ordinary games
// never see; that is why this one is native. It is built on its own by
// create-cyder-app.sh and must stay out of SWIFT_SOURCES (it has its own main).
//
// It forwards the link to the Cyder.app named in its Info.plist and quits.
// A link carries login data: never log it and never put it in an argv.
import Cocoa

final class CyderLinkAppDelegate: NSObject, NSApplicationDelegate {
    private let info = Bundle.main.infoDictionary ?? [:]
    private var receivedLink = false
    private var pending = 0

    private var name: String { info["CFBundleName"] as? String ?? "gamania Games Manager" }
    private var schemes: Set<String> {
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return Set(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.map { $0.lowercased() })
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receivedLink = true
        let links = urls.filter { schemes.contains($0.scheme?.lowercased() ?? "") }
        guard !links.isEmpty else { quitIfDone(); return }
        handOff(links, newInstance: false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A link event is delivered before or just behind this callback. Only a
        // launch without one is a double-click on the app itself.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            guard !receivedLink else { return }
            openProgram()
        }
    }

    private func openProgram() {
        guard let program = info["CyderProgramPath"] as? String, !program.isEmpty else {
            // Created from the registration alone: the program to open is not known.
            handOff([], newInstance: false)
            return
        }
        guard FileManager.default.fileExists(atPath: program) else {
            fail("找不到 \(name)", "程式檔案已不存在：\n\(program)\n\n請在 Cyder 重新安裝後，再到遊戲庫選擇「更新 macOS 應用程式」。")
            return
        }
        handOff([URL(fileURLWithPath: program)], newInstance: true)
    }

    private func handOff(_ urls: [URL], newInstance: Bool) {
        let path = info["CyderAppPath"] as? String ?? ""
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            fail("找不到 Cyder", "Cyder.app 已不存在或已搬移：\n\(path)\n\n請開啟目前的 Cyder，再從網頁重新啟動遊戲。")
            return
        }
        let cyder = URL(fileURLWithPath: path, isDirectory: true)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = newInstance
        pending += 1
        let done: (NSRunningApplication?, Error?) -> Void = { _, error in
            DispatchQueue.main.async { [self] in
                pending -= 1
                if let error { fail("無法開啟 Cyder", error.localizedDescription) } else { quitIfDone() }
            }
        }
        if urls.isEmpty {
            NSWorkspace.shared.openApplication(at: cyder, configuration: configuration, completionHandler: done)
        } else {
            NSWorkspace.shared.open(urls, withApplicationAt: cyder, configuration: configuration, completionHandler: done)
        }
    }

    private func quitIfDone() {
        if pending == 0 { NSApp.terminate(nil) }
    }

    private func fail(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        quitIfDone()
    }
}

let application = NSApplication.shared
let delegate = CyderLinkAppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
