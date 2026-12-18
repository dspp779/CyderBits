---
name: wine-game-compat-testing
description: >-
  Drive and test a Windows game under Wine/Cyder on macOS: find Wine windows
  that have no bundle ID and that ordinary desktop tools cannot see, follow
  launcher child processes, send guarded clicks and keys, measure stutter, and
  run controlled comparisons when a graphics backend or video playback
  misbehaves. Use when asked to "test <game>", reproduce a game bug, or check
  why a game shows a black or white screen, missing video, or stutter. Not for
  Wine engine builds or shipping Cyder.
---

# Wine game compatibility testing

Goal: connect "what is on screen", "what was actually loaded" and "which
change altered the result". Work only on a screen the user named and that can
be reproduced; once the scope is narrowed, do not wander into other modes.

Go in order. If any step cannot be confirmed, stop and report; do not guess.

## 1. Prepare

1. Read `AGENTS.md`: launch layer, settings and diagnostics are fixed in this
   repo; Wine source and builds belong in the engine repo.
2. Find the game's fixed steps: `docs/games/<game>/testing.md` (BlueCG,
   MapleStory and Cities: Skylines II have one; MapleStory's covers login,
   controls and stutter measurement), `docs/games/README.md`,
   `docs/games/compatibility-matrix.md`.
3. To launch a game from Cyder.app, the test build must be signed with
   Developer ID (see `cyder-dev-test`). An ad-hoc build stops at graphics
   preparation (`publisher_unverified`).
4. Record: game and launcher version, engine version, graphics backend, macOS
   and chip, prefix, whether game data finished downloading, and the screen
   that reproduces the problem. Public reports contain no local paths,
   accounts or credentials.
5. Prefer a separate bottle. If you use an existing one (a test build shares
   the user's real settings and environment), note the settings and progress
   you will change first, and restore them afterwards.

## 2. Find the right window

A Wine window may be called only `wine` in the Dock, with no bundle ID and no
AX buttons; the launcher PID is usually not the game PID.

1. Try the available desktop tools first. If they cannot see the Wine window,
   use [macOS controls](references/macos-controls.md).
2. `scripts/wine-windows.swift` prints permission status and the visible Wine
   windows. Confirm the target by title, PID, window ID, engine executable and
   a **fresh screenshot**. Take the screenshot with
   `screencapture -x -o -l <window_id> shot.jpg`.
3. If Screen Recording or Accessibility is missing, tell the user which one
   to turn on in System Settings and for which app, then wait. Do not edit the
   TCC database.

## 3. Operate

1. Compile the scripts you need into `$TMPDIR` with `swiftc -O` first
   (`swift file` costs 1–2 s per run and throws off key timing). Run
   `scripts/guarded-click.swift` without `--click` to preview; add `--click`
   only after confirming the target, to send one click (`--double-click`
   for lists that only react to a double-click, such as BlueCG's sub-server
   list). The target must be the topmost window under the click point; small
   sibling windows of the same game (BlueCG's `☰`) elsewhere do not block
   it. For keys (movement,
   attack, skills) use `scripts/guarded-key.swift`: preview first, then add
   `--send` to send one key press or one `--hold` long press.
2. The scripts refuse a mismatched PID, window ID or title, out-of-bounds
   coordinates, and a target window that is not frontmost. If a check fails,
   go back to step 2 and observe again; do not retry blindly or click another
   Wine window.
3. A successful click only means the event was sent; always take another
   screenshot to confirm the screen changed.
   - Some game UIs (for example Coherent Gameface in CS2) ignore a click
     pressed right after the cursor moves in: send a harmless key (`shift`)
     before clicking, or click twice when a repeat is harmless; `return` often
     triggers the default button. Exclusive fullscreen windows (layer ≠ 0) are
     refused; use the game's windowed-mode option instead.
4. Permission to play the game is not permission to spend money, pull gacha,
   delete saves or post publicly; ask separately for those.
5. Quit the game through its own exit flow. Do not kill a shared wineserver
   globally.

## 4. Controlled comparisons

Read [comparisons and records](references/diagnostic-matrix.md) first and pick
the smallest experiment:

1. Change one kind of variable at a time; keep scene, game files, download
   state and other settings the same.
2. Confirm the backend from the modules and logs of the game process itself.
   A backend selected in settings is not proof that it was loaded.
3. Limit environment changes to the process launched for that run, so they
   can be undone. Do not turn a hypothesis about one game into a global DXMT
   setting, and do not modify game binaries.
4. Stay clean-room: a result may become a Wine bug report, so do not
   disassemble or read Microsoft code, do not look at its debug symbols, do
   not look at ReactOS, and do not use `+relay` or debugging on native
   Microsoft DLLs. To learn what Windows does, run a test program on Windows.
   Full checklist: section 10 of the engine repo's
   `docs/upstream-contribution-plan.md`.

Common wrong inferences:

| Observation | Does not by itself mean |
|---|---|
| UI fine, video area white | 3D rendering failed (first separate component discovery, decoding, output format and texture presentation) |
| Decoder factory exists | Decoding succeeded |
| Input was sent | The action happened |
| Two runs show different FPS | Performance differs (not comparable if scene or FPS cap differ) |

For GStreamer relocation or H.264 problems, also read the
[Umamusume case](references/umamusume-case.md); it is evidence from one
environment, not a general fix.

## 5. Deliver

1. List separately: the reproduced symptom, the cause the logs directly
   support, the effect of a controlled fix, and hypotheses not yet verified.
2. Attach short retest steps and the versions that matter; keep filtered logs
   and screenshots with no sensitive information.
3. Say which processes and settings were left behind by the test and how to
   undo them.
4. Passing on this Mac does not verify the original reporter's environment.
   Opening a PR, commenting or closing an issue needs the user's approval.
5. When a new game has fixed test steps, write them up as
   `docs/games/<game>/testing.md`.
