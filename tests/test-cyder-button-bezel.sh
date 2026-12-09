#!/usr/bin/env bash
# Every NSButton() in the app must get a bezel style. The plain initializer
# leaves the style at 0: macOS 26+ draws that as "automatic", but macOS 12-15
# draw a flat square box (seen on the home page on macOS 13 Ventura).
# A button counts as styled when the file sets NAME.bezelStyle or
# NAME.isBordered = false, sets bezelStyle in a `for x in [..., NAME, ...]`
# loop, or passes NAME first to a function whose body sets bezelStyle.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

/usr/bin/python3 -I - "$ROOT/scripts" <<'PY'
import pathlib, re, sys

failures = []
checked = 0
for path in sorted(pathlib.Path(sys.argv[1]).glob("*.swift")):
    text = path.read_text()
    lines = text.splitlines()
    styling_funcs = set()
    for m in re.finditer(r"func (\w+)\(", text):
        body = text[m.end():m.end() + 2000].split("\n    func ")[0]
        body = body.split("\n    private func ")[0]
        if ".bezelStyle =" in body:
            styling_funcs.add(m.group(1))
    for m in re.finditer(r"(?:let|var) (\w+)\s*=\s*NSButton\(\)", text):
        name = m.group(1)
        checked += 1
        if re.search(rf"\b{name}\.(bezelStyle\s*=|isBordered\s*=\s*false)", text):
            continue
        styled = False
        for i, line in enumerate(lines):
            loop = re.search(r"for (?:\(?(\w+)).* in \[(.*)", line)
            if loop and re.search(rf"\b{name}\b", line + "".join(lines[i + 1:i + 4])):
                window = "\n".join(lines[i:i + 10])
                if re.search(rf"\b{loop.group(1)}\.bezelStyle\s*=", window):
                    styled = True
                    break
            call = re.search(r"(\w+)\($", line.strip())
            if call and call.group(1) in styling_funcs and i + 1 < len(lines) \
                    and re.match(rf"\s*{name},", lines[i + 1]):
                styled = True
                break
            call = re.search(r"(\w+)\(\s*" + name + r"\b", line)
            if call and call.group(1) in styling_funcs:
                styled = True
                break
        if not styled:
            line_no = text[:m.start()].count("\n") + 1
            failures.append(f"{path.name}:{line_no}: {name} = NSButton() has no bezelStyle")

if checked == 0:
    sys.exit("no NSButton() found: the scan is broken")
if failures:
    print("\n".join(failures), file=sys.stderr)
    sys.exit(1)
print(f"PASS test-cyder-button-bezel ({checked} buttons)")
PY
