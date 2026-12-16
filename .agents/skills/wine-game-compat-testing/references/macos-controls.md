# Driving Wine windows on macOS

## Discover windows without relying on Dock names

Run from the skill directory (check first that macOS and Swift / Command Line
Tools are available):

```bash
swift scripts/wine-windows.swift
```

It prints permissions, the executable of each Wine process, and the PID / ID /
title / bounds / layer of on-screen windows. It does not print full process
arguments, so launcher URLs, tokens or other programs' login details stay out.
If the program name does not contain Wine, pass the target PID:

```bash
swift scripts/wine-windows.swift --pid 12345
```

Several games may share the same engine executable, so the path alone does not
identify a game. Discover IDs again after the game starts; do not reuse the
launcher's ID.

## Screenshots and coordinates

Capture the named window with an available desktop tool. A Peekaboo call shape
that has worked is below; check with the local `--help` that your version
supports it, and do not hard-code the temporary binary path from an earlier
test:

```bash
peekaboo see --pid 12345 --window-id 678 --no-elements --path /private/tmp/game-window.png --json
```

Read the image with an image viewer before choosing a point. Peekaboo capture
can succeed while Wine's AX element queries or clicks still fail; then use the
native CGEvent fallback. Do not use a voice-only screen tool in place of a
normal desktop capture.

Script coordinates are **points relative to the CGWindow bounds, including the
title bar**, not pixels of an arbitrary thumbnail. If the screenshot holds the
whole window, convert a point by `bounds.width / image.width` and
`bounds.height / image.height` separately; if it is cropped, add the offset
back first. Recompute after Retina, resolution or window size changes; do not
reuse coordinates from a case.

## Native single click

```bash
# Preview: does not activate or raise the window, sends no input
swift scripts/guarded-click.swift 12345 678 'Exact game window title' 400 300
# Run: after checks, raise / focus and click once
swift scripts/guarded-click.swift 12345 678 'Exact game window title' 400 300 --click
```

Before running, have a fresh screenshot of that window and confirm what the
point means. `--click` is not permission to spend money or do anything else
not approved. When Wine has no AXWindowNumber, the script can still check the
CGWindow topmost order, but refuses if it cannot bring the exact target to the
front. When an overlay or modal appears, or the PID, ID or title changes,
capture and observe again. A window with an empty title must also be chosen by
its observed PID and ID.

Sending an event still has a very short race with the foreground changing;
do not use the desktop at the same time. Look at a new screenshot after each
click instead of running long scripts of fixed coordinates. Dragging needs a
different tool with the same target checks.

## Native single key

```bash
swift scripts/guarded-key.swift --list-keys            # key names that can be sent
# Preview: does not activate or raise the window, sends no input
swift scripts/guarded-key.swift 12345 678 'Exact game window title' left --hold 1500
# Run: after checks, raise / focus, hold left for 1.5 s, then release
swift scripts/guarded-key.swift 12345 678 'Exact game window title' left --hold 1500 --send
```

- Target checks are the same as the click script (PID, window ID, full title,
  layer 0, frontmost, bounds unchanged).
- One key at a time; `--hold` is 0–10000 ms, default 80. During a hold the
  target is checked again every 50 ms; losing focus or the window moving
  releases the key at once and refuses. Ctrl-C and termination signals also
  release the key first.
- A lone `command` / `cmd`, `shift`, `control` / `ctrl` or `option` / `alt` is
  sent as a flags-changed event (games often use these for jump or attack; for
  example the MapleStory test character jumps with Command).
- Only one key is down at a time and there are no key combinations, so a lone
  Command never becomes a macOS shortcut (quit, hide, switch app).
- It does not type text; do not chat or fill forms in a game key by key.
- Output includes `down_at` (epoch seconds) to line up with frame or I/O
  timelines.
- When the game is already frontmost the window is not activated again:
  re-activating stalls MapleStory for about 200 ms and spoils stutter
  measurements.
- When a terminal process raises a Wine window with
  `NSRunningApplication activate`, macOS 15 may ignore it (the original app
  stays frontmost). Use Accessibility instead:
  `osascript -e 'tell application "System Events" to set frontmost of (first process whose unix id is <pid>) to true'`,
  then check the frontmost window before sending.
- The game's own small popups (entirely inside the main window) may sit above
  the main window; another app's window on top is refused.
- For "move + jump", run two commands at once (one `--hold` on an arrow key,
  another a moment later sending the jump key); each checks and releases on its
  own.

## Measuring stutter (frame stalls)

Do not time ScreenCaptureKit "new frames": with the game stopped by
`kill -STOP` for 0.5 s it still reports about 60 fps. Pixel hashes do not work
either: a quiet scene can legitimately stay unchanged for 1 s.

Use Instruments' Metal System Trace and read the game's own
`ca-client-present-request`; add Time Profiler to see which thread runs during
a stall:

```bash
xcrun xctrace record --template "Metal System Trace" --instrument "Time Profiler" \
  --attach <PID> --time-limit 13s --output run.trace
xcrun xctrace export --input run.trace --toc > toc.xml
xcrun xctrace export --input run.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="ca-client-present-request"]' > presents.xml
xcrun xctrace export --input run.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' > profile.xml
T0=$(python3 -I scripts/xctrace-frames.py start toc.xml)
python3 -I scripts/xctrace-frames.py gaps presents.xml <PID> "$T0"
python3 -I scripts/xctrace-frames.py bins presents.xml <PID> "$T0" <A> <B>
python3 -I scripts/xctrace-frames.py threads profile.xml <PID> "$T0" <A> <B>
```

- Attaching stalls frame output for 0.5–4 s (length varies). Before acting,
  confirm frames are back to about 60 fps; `guarded-key`'s `down_at` uses the
  same epoch seconds as these times.
- If the game's main thread is barely on CPU during a stall, it is most likely
  the trace attach; a busy main thread means the game's own work.
- Stack addresses are not symbolicated (Rosetta JIT). Use
  `atos -p <PID> <addr>` for Wine `.so` files and `vmmap -wide <PID>` for
  regions, then count with the `where` subcommand.
- Do not run `sample` while measuring: it makes the game stutter by itself.

Verified (MapleStory, DXVK, 2026-11): arrow keys need the Fn / NumPad flags,
and lone modifiers need the left-side device bit, for Wine to receive them;
both are built in.

## Permissions and stopping

- Reading the screen needs Screen Recording; sending events needs
  Accessibility / PostEvent permission. The app to grant may be the tool that
  runs the script or its host app; go by the current diagnosis.
- A local sandbox may also need approval for the tool to run; macOS
  permissions do not lift the sandbox.
- To quit, prefer a normal exit from the confirmed game window. Only when a
  forced stop is needed, identify the exact process; avoid `killall wine` and
  `wineserver -k`, which affect other programs in the same bottle.
- Do not reuse any PID, window ID or absolute point from a case.
