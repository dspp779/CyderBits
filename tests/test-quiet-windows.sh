#!/usr/bin/env bash
# Tests must not put windows in front of the person using this Mac. Every test
# program that opens one calls quietWindows() (tests/lib/quiet_windows.swift),
# and that helper really hides them. test-cyder-window-native is the exception:
# it needs real windows and runs only on an idle desktop.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for file in "$ROOT"/tests/fixtures/*.swift; do
  name="$(basename "$file")"
  [[ "$name" != cyder_window_native_harness.swift ]] || continue
  if grep -Eq '\.showWindow\(|orderFront|\.runModal\(|WindowController' "$file"; then
    grep -q '^quietWindows()' "$file" || { echo "ASSERT failed: $name opens windows without quietWindows()" >&2; exit 1; }
  fi
done
# The same for programs written inside a test script.
for file in "$ROOT"/tests/test-*.sh; do
  if grep -q 'NSApplication\.shared' "$file" && grep -Eq '\.showWindow\(|\.orderFront|\.runModal\(\)' "$file"; then
    grep -q '^quietWindows()' "$file" || { echo "ASSERT failed: $(basename "$file") opens windows without quietWindows()" >&2; exit 1; }
  fi
done

cat >"$TMP/main.swift" <<'SWIFT'
import AppKit
quietWindows()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
precondition(app.activationPolicy() == .accessory, "a test program appeared in the Dock")
for (name, show) in [("orderFront", { $0.orderFront(nil) }), ("orderFrontRegardless", { $0.orderFrontRegardless() }),
                     ("makeKeyAndOrderFront", { $0.makeKeyAndOrderFront(nil) }), ("order", { $0.order(.above, relativeTo: 0) }),
                     ("showWindow", { NSWindowController(window: $0).showWindow(nil) })] as [(String, (NSWindow) -> Void)] {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 40), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    show(window)
    precondition(window.isVisible, "\(name): the window no longer opens")
    precondition(window.alphaValue == 0 && window.ignoresMouseEvents, "\(name): the window can be seen or clicked")
    window.close()
}
let alert = NSAlert(); alert.messageText = "test"
var alpha: CGFloat = 1
let timer = Timer(timeInterval: 0.1, repeats: false) { _ in alpha = alert.window.alphaValue; NSApp.stopModal() }
RunLoop.main.add(timer, forMode: .common)
_ = alert.runModal()
precondition(alpha == 0, "an alert can be seen")
app.activate(ignoringOtherApps: true)
_ = NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
precondition(!app.isActive, "a test program took the focus")
SWIFT
swiftc -module-cache-path "$TMP/cache" "$ROOT/tests/lib/quiet_windows.swift" "$TMP/main.swift" -o "$TMP/test"
"$TMP/test"
echo "PASS test windows stay invisible and leave the focus alone"
