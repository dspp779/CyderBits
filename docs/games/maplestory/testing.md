# Testing TW MapleStory

How an agent logs in, plays and measures TW MapleStory (新楓之谷) on this Mac.
Follow the `wine-game-compat-testing` skill for the general rules; this page
adds the game-specific steps. Scripts are in
`.agents/skills/wine-game-compat-testing/scripts/`.

Learned in the first-hit stutter work (November 2026, issue #22,
[stutter-test-plan.md](stutter-test-plan.md)).

## Before starting

| Who | What |
|---|---|
| User | Signs in to the **Beanfun OTP** app (scans the QR code). Sessions expire; when the app shows the QR code again, ask the user to rescan. |
| User | Switches the Beanfun OTP app to **advanced mode** when the game is to be started from the command line; it then shows the launch arguments. |
| User | Parks the test character somewhere safe (for the first-hit test: a pillar where monsters cannot reach it, next to spawning monsters). |
| User | Grants Screen Recording and Accessibility to the app that runs the agent's commands (System Settings → Privacy & Security). The agent never edits TCC. |
| User | Runs `sudo purge` when a cold page cache is needed; it needs the admin password. |
| Agent | Compiles the control tools once (below). |
| Agent | Checks that no other MapleStory or Cyder test build is running. |

```bash
S="${TMPDIR:-/tmp}"; K=.agents/skills/wine-game-compat-testing/scripts
swiftc -O -o "$S/gkey" "$K/guarded-key.swift"
swiftc -O -o "$S/gclick" "$K/guarded-click.swift"
swiftc -O -o "$S/wine-windows" "$K/wine-windows.swift"
```

`swift script.swift` compiles on every call (1–2 s); compiled binaries respond at once,
which matters when a key must land at a known moment.

## Start the game

Each launch needs a **fresh OTP**: an OTP works once. In the app, press 立即更新
or 取得 OTP before every launch.

**Normal route (tests Cyder too):** the user presses 啟動遊戲 in the Beanfun OTP
app. Cyder opens `MapleStory.exe` with the account and OTP as arguments.

**Command-line route (tests the engine alone):** use it when the Cyder app is
being changed, or to set a backend, an engine copy or the I/O trace per run.
The account ID is the `ServiceAccountID` (`T9…`) shown in advanced mode, not the
display name; with a display name the game starts and then the server says the
account is not registered.

```bash
MS_ACCOUNT_ID=T9… MS_OTP=… "$K/maplestory-launch.sh" \
  --game-dir ~/games/tms --backend dxvk          # dxmt | d3dmetal | wined3d
# prints:  log=…  pid=… window_id=… title=MapleStory size=…  graphics backend=…
```

- The script passes the account ID and OTP to the game only. It never prints them
  or writes them to the log; `--dry-run` shows the command with both masked.
- The game's command line still holds the OTP while it runs. Do not paste `ps`
  output into notes, issues or chat.
- Check the `graphics backend=` line before measuring. An engine copy with
  relative `lib/dxvk` or `lib/dxmt` links silently falls back to wined3d.
- `--engine DIR` runs a test engine; the installed engine at
  `~/.cyder/runtime/Engines/wine-x86_64` is never replaced.
- `--io-trace` adds the engine's WZ I/O trace (see Inspect below).

## Start from the web page (Chrome)

This route covers both 新楓之谷 and 新楓之谷：經典版 and tests the whole chain
a player uses. The agent can run it alone once the user's Chrome is signed in.
First verified December 2026 with `dist/Cyder.app`.

```text
web page → gamaniagames:// (新楓之谷) or nexonplug:// (經典版)
         → CitrusGate.app (fetches the OTP, builds the arguments)
         → /usr/bin/open <exe> --args …
         → the default app for .exe (Cyder.app) → the game logs in by itself
```

Check the handlers before the first run (read-only):

```bash
for s in gamaniagames nexonplug; do printf "%s -> " $s; osascript -l JavaScript -e "ObjC.import('AppKit'); var u=\$.NSWorkspace.sharedWorkspace.URLForApplicationToOpenURL(\$.NSURL.URLWithString('$s://x')); u.isNil()?'(none)':u.path.js"; done
```

Both should print `CitrusGate.app`. CitrusGate opens the `.exe` with its
default app, so the Cyder that runs is whatever `.exe` is bound to (in
December 2026, `~/ogom/Cyderbits/dist/Cyder.app`). To test a test build,
change that binding or CitrusGate's 以 Cyder 開啟 setting, and only with the
user's go-ahead: it is a system setting.

| Who | What |
|---|---|
| User | Signs in to gamapass in the Chrome that has the Claude extension. The agent never types a password or code; choosing an account that is already signed in is fine. |
| User | Ticks 一律允許 on Chrome's "open CitrusGate?" dialog the first time. It is browser UI the agent cannot click. |
| Agent | Uses the `claude-in-chrome` tools, in its own tab. |
| Agent | Checks that no MapleStory, Cyder test build or `wineserver` is running. Run one game at a time: two anti-cheat stacks in one session interfere. |

**新楓之谷：經典版**

1. Open `https://maplestoryclassic.beanfun.com/Main` and press **啟動遊戲**.
2. If a sign-in page opens, choose **Sign in with gamapass**, then the saved
   account and the game account, then 繼續. After the sign-in the site starts
   the game by itself; pressing 啟動遊戲 again is not needed.
3. `~/games/tms_cw/Maplestory_Classic.exe` starts within seconds. The window
   `新楓之谷：經典版` reaches 選擇伺服器／頻道 by itself.

**新楓之谷**

1. From the classic site, **前往新楓之谷** opens `https://maplestory.beanfun.com/Main`
   in a new tab.
2. Hover **遊戲** in the gamania bar at the top centre and click **線上遊戲**
   (`https://tw.games.gamania.com/game_zone/`).
3. If the bar at the bottom shows 登入, sign in with gamapass, then open
   遊戲 › 線上遊戲 again. If it shows 登出, the session is already signed in.
4. **Reload the page** before each launch. When the web session has expired,
   the game still starts but stops at its own 帳號／密碼 login form instead
   of logging in by itself. Never type into that form; reload and launch again.
5. Hover the **新楓之谷 MapleStory** card and click **開始遊戲**. In the
   account dialog, hover an account and click its **開始遊戲**.
6. `~/games/tms/MapleStory.exe` starts at once; GGMWebStart is not involved
   while CitrusGate is the handler. When the handler is Cyder's
   `gamania Games Manager.app`, GGM starts instead. On its first run it asks
   to download the game: choose 選擇遊戲安裝目錄 and pick the existing
   `MapleStory.exe`, close GGM, then launch again from the page. Keep the
   graphics setting on 預設 (with DXVK, GGM's window has no text). A game
   started by GGM ran on WineD3D, not DXMT: do not use it for measurements.
   After about a minute of LOADING the window `MapleStory` reaches the
   character screen (快速登入). Stop there unless the user asked for more.
7. About 2 s after the launch the page shows the alert
   「遊戲管理器尚未更新或安裝，請前往下載。」 The site looks for the Windows
   game manager; the game has already started, so it does no harm. **Get it
   closed right after each launch**: while it is open every extension call
   times out (a JS alert blocks the extension), and the next launch fails.
   Escape from the extension does not close it; ask the user to press 取消.
   To avoid it, replace `alert` in the page and its frames **before** pressing
   開始遊戲 (after the account dialog is open):
   `(function f(w){try{w.alert=()=>{};for(let i=0;i<w.frames.length;i++)f(w.frames[i])}catch(e){}})(window)`.
   This worked for every launch of the 2026-12-27 session.
8. The order of the accounts in the dialog changes between launches. Read the
   name on the row before each click; never reuse an old position.

**Check the result**

- Start time: `ps -o lstart= -p $(pgrep -f 'MapleStory.exe|Maplestory_Classic.exe')`.
  Print only the time, never the command line.
- Window and screenshot: `wine-windows` and `screencapture -l` as in
  "See the window". The window title is `MapleStory` or `新楓之谷：經典版`.
- `grep -cE 'diagnostic event=error' ~/Library/Application\ Support/Cyder/Logs/last-launch.log`
  should be 0. Read only `diagnostic event=` lines; the `cmd=` line holds the
  session token.
- Close the game normally, as in "Exit and clean up": the window's close
  button, then the game's own confirm dialog. Do **not** `pkill` the game:
  that also kills NGS (the anti-cheat) running in the background. Afterwards
  check with `pgrep` that no `wineserver` or `grap` process is left.

The launch links, the login page URL (`OTT:…`) and the game arguments carry
sign-in tokens. Keep them out of replies, logs, commits and issues.

## See the window

Wine windows have no bundle ID, so computer-use tools cannot grant or capture
them. Use the window ID instead:

```bash
"$S/wine-windows" | python3 -I -c 'import json,sys;[print(w["pid"],w["window_id"],w["title"],w["bounds"]) for w in json.load(sys.stdin)["windows"] if w["layer"]==0]'
screencapture -x -o -l <window_id> -t jpg shot.jpg && sips -Z 1366 shot.jpg --out shot-small.jpg
```

- Take the window ID again after login and after changing maps; a new window
  gets a new ID.
- Click and key coordinates are in window **points including the title bar**.
  Scale from the screenshot with `bounds.Width / image width`.

## Enter the world

1. The character screen appears about a minute after the window. Take a screenshot
   before clicking.
2. Click **快速登入** (bottom left of the character screen) with
   `"$S/gclick" <pid> <window_id> MapleStory <x> <y>`, check the target, then add `--click`.
3. The first click often only brings the window forward. Take another screenshot
   and click again if the screen did not change.
4. Wait about 30 s for the map to load, then take the window ID again.

## Controls (the test character's key setup)

| Action | Key |
|---|---|
| Move | `left` / `right`; `up` on a portal (the shining spot) enters it |
| Jump | `command` (alone) |
| Attack | `control` (alone) |
| Skills | `a` `s` `d` `f` `q` `w` `e` `r` (`a` damages nearby monsters) |

```bash
"$S/gkey" <pid> <window_id> MapleStory left --hold 400            # preview
"$S/gkey" <pid> <window_id> MapleStory left --hold 400 --send     # send
```

- The **first direction key is ignored**; press it twice to turn.
- Hold a direction with `--hold MS` to walk. To jump while walking, start a second
  `gkey` for `command` while the first is holding.
- `gkey` does not re-activate a game that is already in front: re-activating
  stalls MapleStory for about 200 ms.
- No monsters nearby: wait for them to respawn, or change channel (key `,`, pick
  a channel, confirm). Walking far
  usually gets the character hurt.
- Never spend, trade, chat, use the cash shop, or delete anything without the
  user's explicit permission.

## Inspect a problem

| Question | Method |
|---|---|
| Which graphics backend really loaded | The `graphics backend=` line in the launch log, and the modules the game loaded. A setting alone proves nothing. |
| Does the frame output stall, and for how long | Metal System Trace + Time Profiler with `xctrace-frames.py` (see "量測卡頓" in [macos-controls.md](../../../.agents/skills/wine-game-compat-testing/references/macos-controls.md)). Do not count ScreenCaptureKit frames: they keep arriving while the game is stopped. |
| What the main thread does during a stall | The `threads` and `where` commands of `xctrace-frames.py` on the Time Profiler table. |
| Whether disk reads cause it | `--io-trace`: `cache_fill` lines carry `t=` (CLOCK_MONOTONIC µs) and `dur_us=`. `<log>.mono` holds the offset to epoch seconds, the clock of `gkey`'s `down_at=`. |
| Cold vs warm | A cold run needs a fresh launch and cold files. `sudo purge` (user) drops everything; without a password, `mmap` a WZ file and `msync(MS_INVALIDATE)` it to drop just that file, and check with `mincore`. Do it only while the game is not running. |
| What a hit reads | `mincore` snapshots of the WZ files just before and after the key, compared. No tracing in the game is needed. |

Timing a first hit:

1. Start the trace with `--time-limit 15s`. Attaching stalls the game for 0.5–4 s,
   so send the key about 8 s after the trace starts.
2. Cast `a` with `--hold 100 --send` and keep the `down_at=` value.
3. A second cast about 3.5 s later gives the warm comparison in the same trace.
4. Keep traces to 13–16 s; a longer one once hung while saving.

Traps found in December 2026:

- Check that the hit landed. A swing that misses gives a plausible but small gap
  (100-127 ms). For the test character a hit shows a green level-difference
  notice at the top of the window; look at a screenshot taken 1.6 s after the key.
- Report `xctrace-frames.py slow` (longest gap **and** total time in gaps over
  33.4 ms): the first hit is two gaps, about 0.07 s and 0.65 s after the key.
- Also measure after standing in the map for 2-3 minutes. macOS drops cached
  file pages by then, so a run that hits right after loading looks better than
  what a player gets.
- Recording does not start at once: take the last snapshot after the recorder
  is attached, just before the key.
- Do not compile or run test suites during a run.

Do not run `sample` on the game while measuring: it freezes the game and the HUD.
Change one thing per run (backend, engine patch, cache state) and keep the map,
channel, character position and FPS cap the same.

## Graphics on an Intel Mac (remote test machine)

Learned in the #26 B5 test (December 2026, MacBookPro14,3, macOS 13.7.4,
MapleStory Classic, DXVK).

| Trap | Do |
|---|---|
| A dual-GPU MacBook Pro renders on the AMD GPU even with `pmset -a gpuswitch 0`; DXVK prefers the discrete adapter | Set the game's environment to `DXVK_FILTER_DEVICE_NAME=Intel` and check `Device name` in `<exe>_d3d11.log` (written to the game folder). A run on the wrong GPU says nothing about the other |
| `screencapture` over SSH shows only the wallpaper and menu bar (no Screen Recording for the SSH session) | Have the user save screenshots to the Desktop and copy them; `wine-windows` also reports `screen_capture: false` |
| Swapping the `libMoltenVK.real.dylib` link for an A/B run is undone: every launch points it back at `libMoltenVK-1.4.2.dylib` | Back up the file and copy the control build in under that name; check `MoltenVK version` in `last-launch.log` before counting the run |
| `otool`/`strings` over SSH on a Mac without Command Line Tools opens an install dialog | Inspect binaries on the development Mac |
| `last-launch.log` holds the Beanfun session token on its `cmd=` line | Never paste that line; copy only the lines you need |

Result: on the Intel HD 630, MoltenVK 1.4.2 drew the world black and 1.2.10
drew it but flickered; 1.4.2 with `MVK_CONFIG_USE_MTLHEAP=0` drew it with no
flicker. Cyder sets that default on Intel Macs
(`cyder_apply_moltenvk_host_defaults`); a value in the game's environment wins.

## Exit and clean up

- Exit the way a player does: click the window's close button (top left of
  the title bar), then confirm the game's exit dialog. Take a screenshot
  before each click. Without the computer-use tools, click with `gclick`
  (window points including the title bar; check the target, then add `--click`):
  `"$S/gclick" <pid> <window_id> MapleStory <x> <y>` (the title is
  `新楓之谷：經典版` for the classic game).
  For 新楓之谷 the close button is at about (21, 14) and the dialog
  「是否退出遊戲？」 has **遊戲結束** at about (595, 445) in a 1366×800 window.
  In a map the dialog is 「真的要結束嗎？」 instead, with **是** at about (629, 533).
- After 遊戲結束, 新楓之谷 opens a blank Nexon page (`cem.nexon.com`) in a
  `CrossOver Web Browser` window (Wine's `iexplore.exe`), and the Wine session
  stays up until it is closed. Close it with its own close button too:
  `"$S/gclick" <pid> <window_id> 'CrossOver Web Browser' 20 14`. Its URL
  carries a token; do not copy it. The session then ends within seconds.
  This happens because CX26 lacks the OEM engine's change that hands
  `iexplore.exe` URLs to the macOS browser (dspp779/cyder-wine-engine#19);
  once that lands, the page opens in the macOS browser and this step goes away.
- `gclick` refuses when another window is the topmost one under the point. Two
  causes seen in December 2026:
  - A transparent full-screen window of `screencaptureui` (owner 截圖, layer 24)
    that stayed after repeated `screencapture -l` calls. Check with
    `CGWindowListCopyWindowInfo` at the click point; with the user's OK,
    `kill` that process (macOS starts it again when needed).
  - The first click right after another app was in front. Check the point,
    then retry once.
- Never end the game with `pkill`/`kill`: it also kills NGS, the anti-cheat
  running in the background, instead of letting the game shut it down.
- If the game will not close, say so, then stop only the test session's server:
  `WINEPREFIX=<prefix> <engine>/bin/wineserver -k`, with the same engine the game ran on,
  and only when nothing else uses that prefix.
- Logs, traces and screenshots stay in `$TMPDIR` or `.local/`. Logs and screenshots
  can show the account, so do not commit them. Notes keep only de-identified timings
  and conclusions.
