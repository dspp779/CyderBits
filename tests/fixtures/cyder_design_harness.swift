import AppKit

// Checks the shared visual spec in scripts/cyder_design.swift on its own:
// role text contrast, the type scale, and that Reduce Motion skips motion.

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("FAIL \(message)\n".utf8))
    exit(1)
}

// MARK: Contrast (WCAG 2.1 AA, 4.5:1 for small text)

let rgb = CyderDesign.Role.rgb
precondition(abs(CyderDesign.Role.contrast(.white, .black) - 21) < 0.01, "contrast formula")
for (appearanceName, backgrounds) in [(NSAppearance.Name.aqua, CyderDesign.Role.lightBackgrounds),
                                      (.darkAqua, CyderDesign.Role.darkBackgrounds)] {
    guard let appearance = NSAppearance(named: appearanceName) else { fail("no \(appearanceName.rawValue)") }
    appearance.performAsCurrentDrawingAppearance {
        // The real window background of this appearance joins the fixed list.
        let window = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)!
        for (name, role) in CyderDesign.Role.all {
            let text = role.usingColorSpace(.sRGB)!
            for background in backgrounds.map(rgb) + [window] {
                let ratio = CyderDesign.Role.contrast(text, background)
                if ratio < 4.5 { fail("\(name) on \(background) in \(appearanceName.rawValue): \(ratio) < 4.5") }
            }
        }
    }
}
// Light and dark really differ (a dynamic colour, not one value).
let light = NSAppearance(named: .aqua)!, dark = NSAppearance(named: .darkAqua)!
for (name, role) in CyderDesign.Role.all {
    var a = NSColor.clear, b = NSColor.clear
    light.performAsCurrentDrawingAppearance { a = role.usingColorSpace(.sRGB)! }
    dark.performAsCurrentDrawingAppearance { b = role.usingColorSpace(.sRGB)! }
    if a == b { fail("\(name) has no dark variant") }
}
print("PASS role text colours reach 4.5:1 in light and dark")

// MARK: Type scale

let fonts: [(String, NSFont)] = [
    ("title", CyderDesign.Font.title), ("body", CyderDesign.Font.body),
    ("bodyEmphasis", CyderDesign.Font.bodyEmphasis), ("bodyMedium", CyderDesign.Font.bodyMedium), ("caption", CyderDesign.Font.caption),
    ("captionEmphasis", CyderDesign.Font.captionEmphasis), ("captionDigits", CyderDesign.Font.captionDigits),
    ("gameName", CyderDesign.Font.gameName()), ("gameName+", CyderDesign.Font.gameName(emphasized: true)),
    ("input", CyderDesign.Font.input),
]
for (name, font) in fonts where !CyderDesign.Font.sizes.contains(font.pointSize) {
    fail("\(name) is \(font.pointSize)pt, outside \(CyderDesign.Font.sizes.sorted())")
}
precondition(CyderDesign.Font.title.pointSize == 15 && CyderDesign.Font.body.pointSize == 13
             && CyderDesign.Font.caption.pointSize == 11, "three levels are 15 / 13 / 11")
precondition(CyderDesign.Font.gameName().pointSize == CyderDesign.Font.exceptionSize
             && CyderDesign.Font.input.pointSize == CyderDesign.Font.exceptionSize, "12pt exceptions")
precondition(CyderDesign.Font.input.fontDescriptor.symbolicTraits.contains(.monoSpace), "input is monospaced")
for value in [CyderDesign.Space.xxs, CyderDesign.Space.xs, CyderDesign.Space.s, CyderDesign.Space.m,
              CyderDesign.Space.l, CyderDesign.Space.xl, CyderDesign.Space.window, CyderDesign.Space.rowHeight]
where value.truncatingRemainder(dividingBy: 4) != 0 {
    fail("spacing \(value) is off the 4pt grid")
}
print("PASS type scale 15/13/11 with 12pt exceptions; spacing on the 4pt grid")

// MARK: Motion

let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
let content = NSView(frame: window.contentLayoutRect)
content.wantsLayer = true
window.contentView = content
let view = NSView(frame: NSRect(x: 10, y: 10, width: 64, height: 64))
view.wantsLayer = true
let shadow = NSShadow()
shadow.shadowBlurRadius = 12
shadow.shadowColor = .systemPink
view.shadow = shadow
content.addSubview(view)

CyderDesign.Motion.reduceMotionOverride = true
precondition(CyderDesign.Motion.isReduced)
view.alphaValue = 0
if CyderDesign.Motion.fade(view, to: 1) { fail("fade animated with Reduce Motion on") }
precondition(view.alphaValue == 1, "reduced fade did not land on the final alpha")
if CyderDesign.Motion.bounce(view) { fail("bounce animated with Reduce Motion on") }
if CyderDesign.Motion.revealShadow(of: view) { fail("glow animated with Reduce Motion on") }
precondition((view.layer?.animationKeys() ?? []).isEmpty, "Reduce Motion left animations on the layer")

CyderDesign.Motion.reduceMotionOverride = false
view.alphaValue = 0
precondition(CyderDesign.Motion.fade(view, to: 1), "fade did not animate")
precondition(view.alphaValue == 1, "fade did not set the final alpha at once")
precondition(view.layer?.animation(forKey: "cyder.fade")?.duration == CyderDesign.Motion.hover, "fade is not 120 ms")
precondition(CyderDesign.Motion.bounce(view) && view.layer?.animation(forKey: "cyder.bounce") != nil, "no bounce")
precondition(CyderDesign.Motion.revealShadow(of: view) && view.layer?.animation(forKey: "cyder.reveal-shadow")?.duration == CyderDesign.Motion.selection,
             "glow is not revealed over 180 ms")
// Off-window views and equal values never animate.
let loose = NSView(); loose.wantsLayer = true
precondition(!CyderDesign.Motion.fade(loose, to: 0.5) && loose.alphaValue == 0.5, "off-window fade animated")
precondition(!CyderDesign.Motion.fade(view, to: 1), "fade to the same alpha animated")
print("PASS motion: 120/180 ms, model value set at once, skipped under Reduce Motion")
