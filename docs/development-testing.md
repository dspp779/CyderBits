# Development and testing guide

How to check a change to the Cyder app layer: offline tests, a local test build,
clicking through the real app, and launching a real game. Release steps
(notarization, publishing) are in [release-pipeline.zh-TW.md](release-pipeline.zh-TW.md);
Wine engine builds are in the sibling `cyder-wine-engine` repo.

## Which check for which change

| Change | Minimum check |
|---|---|
| Shell / Ruby / Python script | The test for that change; `--changed` before the push |
| Swift source (`scripts/cyder_*.swift`) | `bash tests/lib/typecheck-app.sh` and the test for that change; `--changed` before the push |
| Documentation only | Nothing (`--changed` selects no tests) |
| Settings or game-options UI, alerts | Suite **and** click through a test build (tests cannot see layout or main-thread traps) |
| Launch path, graphics install, engine handling | Suite **and** launch a real game from a Developer ID signed test build |
| DirectDraw / cnc-ddraw | The above with BlueCG ([guide](games/bluecg/testing.md)) |
| Engine pin, graphics payloads, version | `release-cyder.sh --channel release` (runs `cyder-release-verify`) |

A hash match, a passing suite or a notarized zip is never evidence that a game
runs. Say "not game-tested" in the report when no game was launched.

## Offline tests

```bash
bash tests/run.sh test-cyder-foo.sh  # one test (any word in the name works)
bash tests/lib/typecheck-app.sh      # typecheck every app Swift source (~15 s)
bash tests/run.sh --changed          # before a push: unpushed work only
bash tests/run.sh --changed REF      # ... against another base
bash tests/run.sh                    # whole suite: merges to main, releases
bash tests/run.sh --jobs 1           # one test at a time (default: 4 side by side)
bash tests/run.sh --list
```

Run a single test directly with `bash tests/test-<name>.sh`,
`python3 tests/test-<name>.py` or `ruby tests/test-<name>.rb`. The runner writes
one log per test and prints the log directory; pass `--log-dir` to choose it.

When to run what:

| Moment | Run | Typical cost |
|---|---|---|
| Each edit | The test written for the change; after a Swift edit also `tests/lib/typecheck-app.sh`. If you changed wording, a constant or a menu's shape, grep `tests/` for short fragments of the old text | Seconds |
| Same edit, only if cheap | `python3 tests/select-changed.py --files <files you edited>`: run the list when it is about ten tests or fewer, otherwise leave it for the push | Under a minute |
| Before each push or PR | `bash tests/run.sh --changed` once, on the committed tree; note the commit it ran on. Skip it when only documentation changed | Minutes |
| Merge to `main` | The whole suite, once | About 3 min |
| Release candidate | `CYDER_TEST_FULL_TIMING=1 bash tests/run.sh` on an idle Mac | About 12 min |

When a test fails, do this once and then decide:

1. Read its log. A Swift UI test prints the end of the app's log, where its
   `FAIL` line is.
2. Rerun that test alone, once. If it passes, load or something running on the
   Mac (an open game) was the cause; say so.
3. If it fails again, run it on the base commit, once. If the base fails the
   same way, the change did not cause it: report it and carry on. Fixing it is
   separate work, so do not look for its cause in the middle of a merge.

Checks in the real app open real windows. Say so before starting them while
someone is using the Mac, and do them in one go.

Do not rerun `--changed` or the whole suite after each small edit: on a branch
that touches the core Swift files it costs minutes each time and repeats work
already covered.

`--changed` (`tests/select-changed.py`) takes the files changed against the
base and selects every test whose text names one of them, by path or file name,
or names a `scripts/` file that uses one (a launcher sourcing
`cyder-common.sh`), plus the tests that run a selected test. Without `REF` the
base is the branch's upstream, so only work not yet pushed is covered (a branch
with no upstream uses `main`). Changed files include uncommitted ones, and
untracked ones under `scripts/`, `tests/` and `config/`; a stray log elsewhere
is ignored. When a Swift file changed, the whole app is typechecked first instead of
running every app-build test; a Swift file no test names is covered by that
typecheck. Documentation selects nothing; a change to the runner, or to another
file no test names, runs everything. Word filters pick by test name only, so
they miss tests that compile a file under another name.

The runner prints the number of tests and an estimate from earlier runs
(durations are kept in `.tmp-tests/durations.tsv`). Each test has a 240 s limit
(600 s with `CYDER_TEST_FULL_TIMING=1`; `--timeout` overrides); the slowest
normal test takes about a minute, so a hang no longer costs 15 minutes.

The whole suite takes about three minutes: four tests run side by side, longest
first, so a test must not depend on another. Release runs
(`CYDER_TEST_FULL_TIMING=1`) use one lane because they measure real limits. All
`swiftc` calls in a run share one module cache (`tests/lib/swiftc`, first on
`PATH`), so SDK modules are built once instead of once per test.

A test that exits 77 is reported as `skip` with its last log line and does not
fail the run. A skipped test is not verified: when your change touches what it
checks (for `test-cyder-window-native`, menu or window code), run it alone with
`CYDER_TEST_DESKTOP=1 bash tests/run.sh --timeout 120 window-native`, or report
it as not verified. With `CYDER_TEST_FULL_TIMING=1` a skip is a failure, and timing
tests wait out the real limits (the 120 s preparation deadline in
`test-cyder-launch-preparation-budget`; 2 s otherwise, and its 31 s child, 1.2 s
otherwise).

Prerequisites on the development Mac:

- Xcode (not only Command Line Tools) for the Swift tests and app builds.
  On a Mac with only Command Line Tools, `swiftc` can fail on every file with
  `redefinition of module 'SwiftBridging'`; then every Swift test fails and
  the suite result says nothing about the branch. Check one `swiftc` call
  before starting the suite, and build small helpers there with `clang`
  (Objective-C) instead.
- `python3` with `PyYAML` (`test-cyder-compatdb-data`) and `Pillow`
  (`test-bluecg-cnc-profile-shader`). Both are test/tooling-only; the shipped
  app needs neither Python nor Apple's developer tools.
- System `ruby`, `perl` and `timeout`. Tests must not require `rg`; use `grep`.
- `install/` and `build/` may be links into `cyder-wine-engine`. Tests that
  need a real engine tree skip or fail when the link target is missing.

Writing tests:

- Source `tests/assert.sh`; create state under `mktemp -d` and remove it in a trap.
- Swift tests compile a subset of the app. When a source file is split, add the
  new file to every test that compiles its dependents (grep `tests/` for the
  old file name).
- A Swift test that opens windows or alerts compiles `tests/lib/quiet_windows.swift`
  and calls `quietWindows()` first. The windows work but are transparent and
  never take the focus. `test-quiet-windows` fails when one is missing.
- A test must not depend on what is installed on this Mac. Wait for the work
  itself (`isBusy`), not for a value that may already be right.
- Never show real UI or open real apps from a test. Stub `osascript` and `open`
  on `PATH` and assert on what they recorded. A real alert blocks the suite
  until someone dismisses it.
- Do not copy Apple platform binaries (`/bin/sleep`, …) to use as test
  processes; macOS kills them outside their system location. Build a small
  helper instead.
- Call Swift helpers the way the app does. `CyderSwift` subcommands start on the
  main thread, so a harness that only calls them from a background queue hides
  main-thread assertions.
- The launcher runs with `set -E` and an `ERR` trap. A helper that answers with
  a non-zero status inside `$(...)` logs a false `diagnostic event=error`. End
  such substitutions with `|| exit $?` and add an errtrap test.
- Timing assertions compare against a control run on the same machine, not
  against an absolute number.

Baseline on `main` after 0.14.0 (2026-11-12): 157 of 158 pass. Known noise —
rerun a lone failure by itself before treating it as a regression:

- `test-cyder-window-native` opens real windows and reads them through
  Accessibility. It skips unless the desktop has been idle for 60 s
  (`CYDER_TEST_DESKTOP=1` forces it). It still fails when another app holds the
  front or Accessibility is not granted to the terminal running it.
- `test-cyder-launch-generation` is timing sensitive under load.

## Typecheck the Swift app without building it

```bash
bash -c 'srcs=($(sed -n "/^SWIFT_SOURCES=(/,/^)/p" scripts/create-cyder-app.sh | grep -o "cyder_[a-z_]*\.swift" | sed "s#^#scripts/#")); swiftc -typecheck -module-cache-path "${TMPDIR:-/tmp}/cyder-typecheck" "${srcs[@]}"'
```

## Local test build

Build into a separate folder so `dist/Cyder.app` (the last release build) is
left alone:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/release-cyder.sh --channel test --out-dir "${TMPDIR:-/tmp}/cyder-test-build"
```

- `DEVELOPER_DIR` is needed when `xcode-select` points at Command Line Tools:
  they can no longer link the Intel half of the universal `CyderSwift`. Setting
  it for one command leaves `xcode-select` unchanged.
- The pinned engine is read from `config/cyder-engine-archive.txt`. If that file
  is missing locally, pass `--engine-archive` with an archive whose SHA-256
  matches `config/cyder-engine-manifest.json` (the engine repo's
  `dist/artifacts/`, or the one inside an existing `Cyder.app`).
- Graphics payloads come from `CYDER_GRAPHICS_ARTIFACTS_DIR` (default
  `dist/artifacts/graphics`, normally a link to the engine repo). Everything in
  that folder is bundled, so it must hold only the DXVK and signed DXMT
  archives you intend to ship or test.

### Which signature a test build needs

| Goal | Signing | Command addition |
|---|---|---|
| Look at windows, settings, alerts | ad-hoc (default) | none |
| Launch a game | Developer ID, not notarized | `--sign-identity "Developer ID Application"` |
| Give the build to anyone else | Developer ID + notarized | use `--channel release` |

An ad-hoc build cannot launch games: the DXMT updater installs graphics only
from an app it can verify as signed by the Cyder Developer ID team, and the
launch stops at graphics preparation with `CYD-WIN-001` and
`{"status":"deferred","reason":"publisher_unverified"}`. A Developer ID test
build also needs the Developer ID signed `dxmt-0.80.tar.zst` in the graphics
folder. Never hand out a Developer ID build that was not notarized.

## Testing repair and graphics faults without the real bottle

The launcher takes its folders from `CYDER_SUPPORT`, `CYDER_RUNTIME_ROOT` and
`CYDER_SHARED_PREFIX`, so a test build can bootstrap, break and repair a
throwaway environment. Keep it under a `.tmp-*` folder in the checkout (not
`/tmp` or `~/Documents`); it needs about 1 GB and bootstrap takes ~30 s.

```bash
APP=$PWD/.tmp-cyder-test/Cyder.app; T=$PWD/.tmp-repair-home
export CYDER_SUPPORT=$T/support CYDER_RUNTIME_ROOT=$T/runtime CYDER_SHARED_PREFIX=$T/support/bottles/shared
L=$APP/Contents/Resources/ogom-scripts/cyder_launcher.sh; ENG=$(ls $APP/Contents/Resources/engine-*.tar.zst)
bash "$L" --engine-src "$ENG" --bootstrap-only     # then break things under $T
bash "$L" --engine-src "$ENG" --ensure-graphics-only  # what a normal launch does
bash "$L" --engine-src "$ENG" --repair-prefix         # what 修復 does
```

- The build must be Developer ID signed, or graphics stop at
  `publisher_unverified` before any fault is reached.
- Copy the broken `$T` (`cp -a`) before repairing, to run an older build
  against the same state.
- The wineserver namespace (`/private/tmp/.wine-UID`) and the process list are
  shared with the real Mac: a running game makes the probe busy.
- A process whose install folder was deleted while it runs is a real-kernel
  "unreadable image" (`path_errno=2`): build a small C sleeper in a folder,
  start it, delete the folder. Do not copy Apple binaries for this.

## Checking the real app

A test build uses the real `~/Library/Application Support/Cyder` settings and
Windows environment. Anything destructive done there (修復, 完全重設, changing a
game's options) acts on the developer's real setup: open those dialogs, read
them, and cancel unless the user asked for the action. Quit the normal Cyder
first, and quit the test build afterwards.

Checks that need no clicking:

```bash
APP="${TMPDIR:-/tmp}/cyder-test-build/Cyder.app"
codesign --verify --deep --strict "$APP"
lipo -info "$APP/Contents/MacOS/CyderSwift"
ENGINE="$HOME/.cyder/runtime/Engines/wine-x86_64"
for c in engine moltenvk gptk; do "$APP/Contents/MacOS/CyderSwift" --runtime-users "$ENGINE" "$c"; echo "$c=$?"; done
```

`--runtime-users` prints 0 when no Wine process uses the engine and 75 when one
does; anything else (for example 133) is a crash to fix before going further.

Clicking through needs macOS permissions that only the user can grant, in
System Settings → 隱私權與安全性: **Screen Recording** to take screenshots and
**Accessibility** (plus the "control System Events" prompt) to send clicks.
Ask, then wait; do not edit the TCC database. Once granted:

- Bring Cyder to the front before every click; answering a prompt puts the
  agent's own window in front.
- Take a new screenshot after each action. Wine windows have no bundle ID or
  accessibility tree, so use `.agents/skills/wine-game-compat-testing/scripts/`
  (`wine-windows.swift`, `guarded-click.swift`, `guarded-key.swift`) for them.
- Restore anything changed for the test (for example a language choice).

### Measuring launch time

The session log gives `operation=wine-prepare elapsed_ms=` and
`operation=wine-launch elapsed_ms=` per launch; compare them with an earlier
version's session logs on the same Mac, not with an absolute number. To see
where the time goes, record every process Cyder starts:

```bash
clang -O1 -o /tmp/launch-timeline .agents/skills/cyder-dev-test/scripts/launch-timeline.c
/tmp/launch-timeline "$(pgrep -x CyderSwift | head -1)" 45 >/tmp/timeline.txt &
open -b local.cyder.app "$HOME/Library/Application Support/Cyder/bottles/shared/drive_c/windows/system32/winver.exe"
wait; sort -n /tmp/timeline.txt | awk '$2 >= 0.25'
```

Columns: start offset, lifetime, pid, parent, command. `open -b` reaches a
translocated app that `open -a <path>` rejects. The preparation phase of a
launch whose settings are unchanged should start no Wine process: a
`wine reg add … UsePreciseScrolling` there means the scrolling helper took
the running-prefix path (in 0.14.1 it counted the launch's own session) and
costs about 3 s plus the wineserver drain. Do not judge a Finder launch by
"the window appeared after I clicked Cyder": in 0.14.1 the click was a
coincidence with a 30–40 s launch whose progress panel was hidden behind the
frontmost app.

Where a cold launch spent its time on an Apple Silicon Mac (macOS 27.2) before
and after the November 2026 changes, to compare against:

| Stage | Before | After |
|---|---|---|
| Cyder starts and accepts the request | 0.4 s | 0.4 s |
| Prepare phase | 2.7 s | 1.6 s |
| Final phase | 0.5 s | 0.5 s |
| Wine start to first window | 1.6–1.9 s | 1.6–1.9 s |
| Window to panel closing | 0.7–1.1 s (BlueLauncher 2.5 s) | 0.4–0.6 s |
| Second program while another is starting | waited up to 30 s | starts at once |

Each `CyderSwift --environment-state` answer of "empty" includes a 0.5 s
second sample. A launch that proves "empty" more than once, or waits for one
launch's observation before starting the next, shows up as whole half-seconds
or a 20–30 s gap in the session log.

### Checking how a launch is detected

| Need | Do |
|---|---|
| Whether the program ended up in front | Read `NSWorkspace.runningApplications` `isActive`, not `frontmostApplication`: an accessory Cyder can be active without owning the menu bar. Window order alone is not focus. |
| A real double-click | Finder must open the file (`tell application "Finder" to open … using …`); only then does Finder hand activation to Cyder. `open -a` from a shell offers none, so the program correctly stays behind. Finder refuses an unnotarized test build ("應用程式「(null)」沒有權限打開"); this check needs a notarized build or a person double-clicking. Never click through a Gatekeeper prompt. |
| Known outcomes | Build tiny test programs with `../cyder-wine-engine/build/llvm-mingw-*/bin/x86_64-w64-mingw32-clang`: exit with a code, import a missing DLL (`dlltool -d`), crash after a delay, show a window after a delay, run without a window. |
| Wine's own error text | Quiet launches keep `err+module`; `last-launch.log` names a missing DLL and the full status (`c0000135`). The exit status keeps only its low byte (53). |

What the session log says: `wine activation yielded pid=… accepted=…` (Cyder
passed activation on), `wine launch window presented pid=…` (a window of
the launch is on screen), then `stage=wine-activation
detail=notification-received` when that program is or becomes the frontmost
app (Wine asks Cyder to yield about 0.2 s before its window appears, so the two
arrive in either order). Without that stage line the program stayed in the
background. `wine crash dialog shown` means Wine's crash report closed the
progress panel.

After the program and Wine have exited, `pgrep -fl sentinel-connect` must
print nothing: a left-over helper means the launch helper missed its fifo
closing (fixed in `c05552a`; a dispatch read source never reports EOF on a
macOS fifo).

If `release-cyder.sh` prints `universal Swift build failed; CyderSwift falls
back to shell launcher`, the build is not usable: a source file changed during
the build or did not compile. Rebuild without touching the tree.

Logs for a launch are in `~/Library/Application Support/Cyder/Logs/`:
`last-launch.log` (latest game run), `sessions/` (app sessions),
`last-error.json`, `engine-install.log`. A clean launch has no
`diagnostic event=error` line.

## Testing a game

1. Read `.agents/skills/wine-game-compat-testing/SKILL.md`: record versions,
   change one variable per run, confirm what was actually loaded.
2. Check the per-game page under [games/](games/README.md) and the
   [compatibility matrix](games/compatibility-matrix.md) for the expected
   backend, launcher chain and known issues.
3. Launch from the Developer ID test build (or the release build) and stop at
   the first screen the user asked about. Logging in, spending, or deleting
   anything in a game needs the user's explicit go-ahead.
4. Report: what was reproduced, what the logs support, what was not tested.

Per-game guides: [BlueCG](games/bluecg/testing.md) (DirectDraw, PE32, cnc-ddraw).
MapleStory engine-level tests are run from `cyder-wine-engine` (its
`incremental-wine-build` skill), not from Cyder.app.

## Working-tree rules

- Scratch and large local data go in `.local/`, `.research/` or outside the
  repo; they are ignored and must never be committed. Check `du -sh .local`
  before a long build: it has grown to hundreds of GB before.
- Keep the checkouts outside `~/Documents`, `~/Desktop` and `~/Downloads`
  (now `~/ogom/Cyderbits` and `~/ogom/cyder-wine-engine`); macOS privacy prompts
  there block long unattended builds.
- Work on a `claude/<topic>` (or `cyder/<topic>`) branch; merge to `main` and
  push only when the user asks.
