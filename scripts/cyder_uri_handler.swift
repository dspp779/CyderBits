// gamaniagames:// links — registry scan and the generated Games Manager app.
//
// Cyder.app does not declare the scheme. The handler is a small app under
// ~/Applications/Cyder (cyder_link_app.swift) that exists only while Games
// Manager is installed in the shared bottle and the user agreed to it.
import AppKit
import CoreServices
import Foundation

struct CyderURIHandlerRecord: Codable, Equatable {
    let scheme: String
    let sectionTimestamp: Int
    let windowsCommand: String
    let resolvedExecutable: String
    let installPath: String
    let version: String
    let status: String
    let source: String

    var isValid: Bool { status == "valid" && !resolvedExecutable.isEmpty }
    var executableName: String { URL(fileURLWithPath: resolvedExecutable).lastPathComponent }

    /// What the settings page says about the registration, with the next step.
    var statusMessage: String {
        switch status {
        case "valid":
            return "已偵測到 gamania Games Manager。"
        case "missing":
            return "尚未偵測到 gamania Games Manager。請先用 Cyder 安裝它，再按「重新掃描」。"
        case "stale":
            return "找不到 gamania Games Manager 的程式檔案，可能已移除或搬移。請用 Cyder 重新安裝，再按「重新掃描」。"
        case "unsupported":
            return "Cyder 不支援這個 gamania Games Manager 登記的啟動方式。請用 Cyder 安裝最新版，再按「重新掃描」。"
        default:
            return "無法判斷 gamania Games Manager 的狀態。請按「重新掃描」。"
        }
    }
}

@available(macOS 11.0, *)
enum CyderURIHandlerError: LocalizedError {
    case notEnabled
    case invalidHandler
    case launchUnavailable
    case linkAppPathInUse(String)
    case notDefaultHandler

    var errorDescription: String? {
        switch self {
        case .notEnabled:
            return "尚未啟用 gamania Games Manager 的網頁啟動。請至 Cyder 設定 → URI 協定 啟用。"
        case .invalidHandler:
            return "找不到 gamania Games Manager。請重新安裝遊戲橘子啟動器，或在 Cyder 設定 → URI 協定 檢查。"
        case .launchUnavailable:
            return "Cyder 無法啟動 Windows 程式。"
        case .linkAppPathInUse(let path):
            return "這個位置已有其他應用程式，Cyder 不會覆寫它：\n\(path)"
        case .notDefaultHandler:
            return "macOS 沒有把 gamania Games Manager 設為 gamaniagames:// 的處理程式。"
        }
    }
}

@available(macOS 11.0, *)
final class CyderURIHandlerManager {
    static let scheme = "gamaniagames"
    static let shared = CyderURIHandlerManager()

    static let linkAppName = "gamania Games Manager"
    static let linkAppBundleID = "local.cyder.launcher.gamaniagames"
    private static let offeredKey = "uriHandler.offered.\(scheme)"

    private let defaults: UserDefaults
    private let prefix: URL
    private let launchersRoot: URL
    private let register: (URL) -> Void

    init(defaults: UserDefaults = .standard, prefix: URL = CyderPaths.sharedBottle,
         launchersRoot: URL = CyderPaths.macLaunchersRoot,
         register: @escaping (URL) -> Void = CyderMacLauncherInstaller.registerWithLaunchServices) {
        self.defaults = defaults
        self.prefix = prefix
        self.launchersRoot = launchersRoot
        self.register = register
    }

    func scan(prefix: URL, launcher: String) -> CyderURIHandlerRecord? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            launcher,
            "--scan-uri-handlers",
            prefix.path,
            Self.scheme,
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            CyderDiagnostics.shared.warning("uri-handler scan failed: \(error)")
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let records = try? JSONDecoder().decode([CyderURIHandlerRecord].self, from: data) else {
            return nil
        }
        return records.first
    }

    func scanAsync(
        prefix: URL,
        launcher: String,
        completion: @escaping (CyderURIHandlerRecord?) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let record = self.scan(prefix: prefix, launcher: launcher)
            DispatchQueue.main.async {
                completion(record)
            }
        }
    }

    // MARK: Generated app

    var linkAppURL: URL {
        launchersRoot.appendingPathComponent("\(Self.linkAppName).app", isDirectory: true)
    }

    /// Read from disk: `Bundle` caches Info.plist and would miss a rebuild.
    private func linkAppInfo() -> [String: Any]? {
        guard let info = NSDictionary(contentsOf: linkAppURL.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              info["CFBundleIdentifier"] as? String == Self.linkAppBundleID else { return nil }
        return info
    }

    /// True when the app exists and was made for this bottle. This is the record
    /// of the user's consent.
    func hasLinkApp() -> Bool {
        (linkAppInfo()?["CyderPrefixPath"] as? String) == prefix.standardizedFileURL.path
    }

    /// The registry names GGMWebStart.exe while the library holds the main
    /// program, so the two are matched by install folder, never by file name.
    static func isGamesManager(_ executable: String, record: CyderURIHandlerRecord) -> Bool {
        guard record.isValid else { return false }
        // Resolve the folder, not the file: a missing file resolves differently.
        func folder(_ path: String) -> String {
            URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath().path
        }
        guard !URL(fileURLWithPath: executable).lastPathComponent.lowercased().hasPrefix("unins") else { return false }
        return folder(executable) == folder(record.resolvedExecutable)
    }

    /// Blocks while the generator runs; call it off the main thread.
    func buildLinkApp(for record: CyderURIHandlerRecord, program: String? = nil, icon: URL? = nil,
                      cyderApp: URL = Bundle.main.bundleURL, resources: URL? = Bundle.main.resourceURL) throws -> URL {
        guard record.isValid else { throw CyderURIHandlerError.invalidHandler }
        let destination = linkAppURL
        if FileManager.default.fileExists(atPath: destination.path) {
            let existing = NSDictionary(contentsOf: destination.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String
            guard existing?.hasPrefix("local.cyder.launcher.") == true else {
                throw CyderURIHandlerError.linkAppPathInUse(destination.path)
            }
        }
        guard let stub = resources?.appendingPathComponent("tools/link-app/CyderLinkApp"),
              FileManager.default.fileExists(atPath: stub.path) else { throw CyderMacLauncherError.missingHelper }
        // Keep the program an earlier 加入 macOS 應用程式 recorded.
        let known = program ?? (linkAppInfo()?["CyderProgramPath"] as? String ?? "")
        var arguments = [
            "--exe", record.resolvedExecutable, "--cyder-app", cyderApp.path,
            "--output", destination.path, "--name", Self.linkAppName,
            "--bundle-id", Self.linkAppBundleID, "--url-scheme", Self.scheme, "--link-stub", stub.path,
            "--prefix", prefix.standardizedFileURL.path,
            "--program", Self.isGamesManager(known, record: record) ? known : "",
        ]
        if let icon { arguments += ["--icon-png", icon.path] }
        try CyderMacLauncherInstaller.runHelper(arguments: arguments, resources: resources)
        register(destination)
        CyderDiagnostics.shared.info("link app created scheme=\(Self.scheme)")
        return destination
    }

    /// Creates the app and makes it the handler. The completion runs on main.
    func enableLinkApp(for record: CyderURIHandlerRecord, completion: @escaping (Error?) -> Void) {
        markOffered(record)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try self.buildLinkApp(for: record)
                self.makeLinkAppDefault(completion: completion)
            } catch {
                CyderDiagnostics.shared.warning("link app creation failed: \(error)")
                DispatchQueue.main.async { completion(error) }
            }
        }
    }

    /// By URL, not bundle ID: several Cyder copies share one ID.
    func makeLinkAppDefault(completion: @escaping (Error?) -> Void) {
        let finish: (Error?) -> Void = { error in
            DispatchQueue.main.async {
                let result = error ?? (self.isLinkAppDefault() ? nil : CyderURIHandlerError.notDefaultHandler)
                if let result { CyderDiagnostics.shared.warning("link app is not the default handler: \(result)") }
                completion(result)
            }
        }
        if #available(macOS 12.0, *) {
            NSWorkspace.shared.setDefaultApplication(at: linkAppURL, toOpenURLsWithScheme: Self.scheme, completion: finish)
        } else {
            let status = LSSetDefaultHandlerForURLScheme(Self.scheme as CFString, Self.linkAppBundleID as CFString)
            finish(status == noErr ? nil : NSError(domain: NSOSStatusErrorDomain, code: Int(status)))
        }
    }

    @discardableResult
    func removeLinkApp() -> Bool {
        guard hasLinkApp() else { return true }
        do {
            try FileManager.default.removeItem(at: linkAppURL)
            CyderDiagnostics.shared.info("link app removed scheme=\(Self.scheme)")
            return true
        } catch {
            CyderDiagnostics.shared.warning("link app removal failed: \(error)")
            return false
        }
    }

    func defaultHandlerURL() -> URL? {
        URL(string: "\(Self.scheme)://").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
    }

    func isLinkAppDefault() -> Bool {
        hasLinkApp() && defaultHandlerURL()?.resolvingSymlinksInPath().path == linkAppURL.resolvingSymlinksInPath().path
    }

    /// Name of another app that opens these links now. Older Cyder copies still
    /// declare the scheme and do not count.
    func otherHandlerName() -> String? {
        guard let url = defaultHandlerURL(), let id = Bundle(url: url)?.bundleIdentifier,
              id != "local.cyder.app", id != Self.linkAppBundleID else { return nil }
        return FileManager.default.displayName(atPath: url.path)
    }

    // MARK: Following the registration

    enum Review: Equatable { case nothing, offer, rebuild, removed }

    /// Compares the app with a finished scan. A scan that failed (nil) changes nothing.
    /// The offer is made once per registration, so a player who updates from a
    /// version where Cyder.app was the handler is asked too.
    func review(_ record: CyderURIHandlerRecord?) -> Review {
        guard let record else { return .nothing }
        guard record.isValid else {
            defaults.removeObject(forKey: Self.offeredKey)
            guard hasLinkApp() else { return .nothing }
            return removeLinkApp() ? .removed : .nothing
        }
        if hasLinkApp() {
            // Cyder.app was moved or replaced by a copy elsewhere.
            let cyder = linkAppInfo()?["CyderAppPath"] as? String ?? ""
            return FileManager.default.fileExists(atPath: cyder) ? .nothing : .rebuild
        }
        return defaults.string(forKey: Self.offeredKey) == record.windowsCommand ? .nothing : .offer
    }

    func markOffered(_ record: CyderURIHandlerRecord) {
        defaults.set(record.windowsCommand, forKey: Self.offeredKey)
    }

    func validateLaunch(prefix: URL, launcher: String) -> Result<CyderURIHandlerRecord, CyderURIHandlerError> {
        guard hasLinkApp() else { return .failure(.notEnabled) }
        guard let handler = scan(prefix: prefix, launcher: launcher), handler.isValid else {
            return .failure(.invalidHandler)
        }
        return .success(handler)
    }

    func filterHandledURLs(_ urls: [URL]) -> [String] {
        urls.compactMap { url in
            guard url.scheme?.lowercased() == Self.scheme else { return nil }
            // Preserve percent-encoding (e.g. %20) for Windows %1 semantics.
            return url.absoluteString
        }
    }
}
