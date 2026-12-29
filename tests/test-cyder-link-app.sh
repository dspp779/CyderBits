#!/usr/bin/env bash
# The generated gamania Games Manager app: who declares gamaniagames://, when the
# app is offered, rebuilt and removed, and how it hands a link to Cyder. Nothing
# is registered with Launch Services and the real ~/Applications is not touched.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cyder-link-app.XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT

RES="$TMP/Resources"
mkdir -p "$RES/ogom-scripts" "$RES/tools/link-app" "$TMP/Cyder.app/Contents"
cp "$ROOT/scripts/cyder-create-mac-launcher.sh" "$RES/ogom-scripts/"
swiftc -module-cache-path "$TMP/cache" "$ROOT/scripts/cyder_link_app.swift" -o "$RES/tools/link-app/CyderLinkApp"
cp -R "$ROOT/tests/fixtures/url-handler/gamaniagames" "$TMP/bottle"

STUB="$(cat "$ROOT/scripts/cyder_link_app.swift")"
assert_not_contains "$STUB" 'Process()' "a link carries login data and must not reach an argv"
assert_not_contains "$STUB" 'NSLog' "a link must not be logged"
assert_not_contains "$STUB" 'print(' "a link must not be logged"
sources="$(sed -n '/^SWIFT_SOURCES=(/,/^)/p' "$ROOT/scripts/create-cyder-app.sh")"
assert_not_contains "$sources" 'cyder_link_app.swift' "the link helper has its own main"

cat >"$TMP/main.swift" <<'SWIFT'
import Foundation
final class CyderDiagnostics {
    static let shared = CyderDiagnostics()
    func info(_: String) {}
    func warning(_ text: String) { print("warning:", text) }
}
struct CyderGameRecord { let id: String; let executablePath: String; let displayName: String; let macAppPath: String? }
enum CyderLaunchContext { static func launcherPath(resourcePath: String) -> String { resourcePath } }
var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL:", what) } }

let args = CommandLine.arguments
let tmp = URL(fileURLWithPath: args[1]), launcher = args[2]
let bottle = tmp.appendingPathComponent("bottle"), out = tmp.appendingPathComponent("out")
let resources = tmp.appendingPathComponent("Resources"), cyder = tmp.appendingPathComponent("Cyder.app")
let suite = "cyder-link-app-test-\(getpid())"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var registered = 0
let manager = CyderURIHandlerManager(defaults: defaults, prefix: bottle, launchersRoot: out) { _ in registered += 1 }
let record = manager.scan(prefix: bottle, launcher: launcher)!
check(record.isValid, "fixture is a valid registration")

// The settings page explains each state in words, never with the raw code (#50).
func message(_ status: String) -> String {
    CyderURIHandlerRecord(scheme: "gamaniagames", sectionTimestamp: 0, windowsCommand: "", resolvedExecutable: "",
                          installPath: "", version: "", status: status, source: "").statusMessage
}
let states = ["valid", "missing", "stale", "unsupported", "other"]
check(Set(states.map(message)).count == states.count, "each state has its own message")
for state in states { check(!message(state).contains(state), "\(state): the raw code is not shown") }
for state in ["missing", "stale", "unsupported"] { check(message(state).contains("安裝"), "\(state): says what to do") }

let folder = URL(fileURLWithPath: record.resolvedExecutable).deletingLastPathComponent()

check(CyderURIHandlerManager.isGamesManager(folder.appendingPathComponent("Main.exe").path, record: record), "same folder is Games Manager")
check(!CyderURIHandlerManager.isGamesManager(folder.appendingPathComponent("unins000.exe").path, record: record), "uninstaller is not")
check(!CyderURIHandlerManager.isGamesManager("/other/Main.exe", record: record), "another folder is not")

if case .failure(.notEnabled) = manager.validateLaunch(prefix: bottle, launcher: launcher) {} else { check(false, "no app, no launch") }
check(manager.review(nil) == .nothing, "a failed scan changes nothing")
check(manager.review(record) == .offer, "an installed Games Manager is offered, updates included")
manager.markOffered(record)
check(manager.review(record) == .nothing, "offered once")

let program = folder.appendingPathComponent("Main.exe")
FileManager.default.createFile(atPath: program.path, contents: Data())
func build(_ p: String? = nil) throws -> URL { try manager.buildLinkApp(for: record, program: p, cyderApp: cyder, resources: resources) }
func plist() -> NSDictionary { NSDictionary(contentsOf: manager.linkAppURL.appendingPathComponent("Contents/Info.plist"))! }
_ = try build(program.path)
check(registered == 1 && manager.hasLinkApp(), "app created and registered")
let types = plist()["CFBundleURLTypes"] as? [[String: Any]]
check(types?.first?["CFBundleURLSchemes"] as? [String] == ["gamaniagames"], "app declares only gamaniagames")
check(plist()["CyderAppPath"] as? String == cyder.path, "app names its Cyder")
_ = try build()
check(plist()["CyderProgramPath"] as? String == program.path, "a rebuild keeps the program")
if case .success = manager.validateLaunch(prefix: bottle, launcher: launcher) {} else { check(false, "app plus valid registration launches") }
let other = CyderURIHandlerManager(defaults: defaults, prefix: tmp.appendingPathComponent("else"), launchersRoot: out) { _ in }
check(!other.hasLinkApp(), "an app made for another bottle is not consent")

check(manager.review(record) == .nothing, "nothing to do while Cyder is there")
try FileManager.default.moveItem(at: cyder, to: tmp.appendingPathComponent("Moved.app"))
check(manager.review(record) == .rebuild, "a moved Cyder needs a rebuild")

try FileManager.default.removeItem(atPath: record.resolvedExecutable)
let stale = manager.scan(prefix: bottle, launcher: launcher)!
if case .failure(.invalidHandler) = manager.validateLaunch(prefix: bottle, launcher: launcher) {} else { check(false, "removed Games Manager must not launch") }
check(manager.review(stale) == .removed && !FileManager.default.fileExists(atPath: manager.linkAppURL.path), "removing Games Manager removes the app")
check(manager.review(record) == .offer, "a reinstall is offered again")

try FileManager.default.createDirectory(at: manager.linkAppURL, withIntermediateDirectories: true)
FileManager.default.createFile(atPath: record.resolvedExecutable, contents: Data())
try FileManager.default.moveItem(at: tmp.appendingPathComponent("Moved.app"), to: cyder)
do { _ = try build(); check(false, "a foreign app must not be overwritten") } catch {}
try FileManager.default.removeItem(at: manager.linkAppURL)
_ = try build(program.path)
print(failures == 0 ? "manager ok" : "manager failed")
exit(failures == 0 ? 0 : 1)
SWIFT
swiftc -module-cache-path "$TMP/cache" "$ROOT/scripts/cyder_paths.swift" "$ROOT/scripts/cyder_uri_handler.swift" \
  "$ROOT/scripts/cyder_mac_launcher.swift" "$TMP/main.swift" -o "$TMP/test"
"$TMP/test" "$TMP" "$ROOT/scripts/cyder_launcher.sh"

APP="$TMP/out/gamania Games Manager.app"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --verify --strict "$APP"
file -b "$APP/Contents/MacOS/CyderGame" | grep -q Mach-O || { echo "FAIL: a link app must be native" >&2; exit 1; }

# An ordinary game launcher declares no link.
touch "$TMP/game.exe"
bash "$ROOT/scripts/cyder-create-mac-launcher.sh" --exe "$TMP/game.exe" --cyder-app "$TMP/Cyder.app" --output "$TMP/Game.app" >/dev/null
assert_not_contains "$(cat "$TMP/Game.app/Contents/Info.plist")" 'CFBundleURLTypes' "ordinary launchers declare no link"

echo "PASS test-cyder-link-app"
