// Compile this into any test program that shows AppKit windows and call
// quietWindows() before the first one. Windows still open, lay out and report
// isVisible, but are fully transparent, ignore the mouse and never take the
// focus from the person using the Mac. tests/test-quiet-windows.sh checks it.
import AppKit
import ObjectiveC

func quietWindows() {
    func swap(_ type: AnyClass, _ old: String, _ new: Selector) {
        guard let a = class_getInstanceMethod(type, NSSelectorFromString(old)),
              let b = class_getInstanceMethod(type, new) else { fatalError("quietWindows: no \(old)") }
        method_exchangeImplementations(a, b)
    }
    swap(NSWindow.self, "orderWindow:relativeTo:", #selector(NSWindow.quiet_order(_:relativeTo:)))
    swap(NSWindow.self, "orderFront:", #selector(NSWindow.quiet_orderFront(_:)))
    swap(NSWindow.self, "orderFrontRegardless", #selector(NSWindow.quiet_orderFrontRegardless))
    swap(NSWindow.self, "makeKeyAndOrderFront:", #selector(NSWindow.quiet_makeKeyAndOrderFront(_:)))
    swap(NSAlert.self, "runModal", #selector(NSAlert.quiet_runModal))
    swap(NSApplication.self, "activateIgnoringOtherApps:", #selector(NSApplication.quiet_activate(_:)))
    swap(NSRunningApplication.self, "activateWithOptions:", #selector(NSRunningApplication.quiet_activate(options:)))
    swap(NSApplication.self, "setActivationPolicy:", #selector(NSApplication.quiet_setActivationPolicy(_:)))
    if #available(macOS 14.0, *) {
        swap(NSApplication.self, "activate", #selector(NSApplication.quiet_activateCooperatively))
    }
}

// After the exchange each quiet_ name calls the original implementation.
extension NSWindow {
    fileprivate func hush() { animationBehavior = .none; alphaValue = 0; ignoresMouseEvents = true }
    @objc fileprivate func quiet_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        if place != .out { hush() }
        quiet_order(place, relativeTo: other)
    }
    @objc fileprivate func quiet_orderFront(_ sender: Any?) { hush(); quiet_orderFront(sender) }
    @objc fileprivate func quiet_orderFrontRegardless() { hush(); quiet_orderFrontRegardless() }
    @objc fileprivate func quiet_makeKeyAndOrderFront(_ sender: Any?) { hush(); quiet_makeKeyAndOrderFront(sender) }
}
extension NSAlert {
    // Alerts open through a private path.
    @objc fileprivate func quiet_runModal() -> NSApplication.ModalResponse { window.hush(); return quiet_runModal() }
}
extension NSRunningApplication {
    @objc fileprivate func quiet_activate(options: NSApplication.ActivationOptions) -> Bool { true }
}
extension NSApplication {
    @objc fileprivate func quiet_activate(_ flag: Bool) {}
    @objc fileprivate func quiet_activateCooperatively() {}
    @objc fileprivate func quiet_setActivationPolicy(_ policy: NSApplication.ActivationPolicy) -> Bool {
        quiet_setActivationPolicy(policy == .regular ? .accessory : policy)
    }
}
