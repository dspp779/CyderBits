# MapleStory stutter: status after 0.15.0 and direction for 0.16.0

Date: 2026-11-22, first-hit part updated 2026-12-28. Issues: [#22](https://github.com/dspp779/CyderBits/issues/22)
(the three symptoms), [#25](https://github.com/dspp779/CyderBits/issues/25)
(the first-hit read study). Measurements and methods:
[stutter-test-plan.md](stutter-test-plan.md).

## Update 2026-12-28: D0 measured, first-hit reads solved

D0 is done and answers its question: **0.15.0's read-ahead helps every backend,
DXMT included, and reads were still the larger part of what was left.** So D1 and
D2 were built (engine branch `claude/wz-lazy-position`, app branch
`claude/maplestory-first-hit`; not released).

Total time in gaps over 33.4 ms during the first hit, ms, one line per cell,
every valid run listed (discarded ones are in the test plan), median in bold. Cold process, WZ files evicted before launch,
hit confirmed on a screenshot (except the 770 ms run, see limits), normal exit each time (M4, 16 GB, one character,
one map, skill `a`):

| Backend | Optimization off | 0.15 behaviour (read-ahead) | New (D1 + D2) |
|---|---|---|---|
| DXMT | 612, 618, 604 → **612** | 362, 338, 357, 388, 365, 377 → **364** | 134, 110, 106, 154, 158, 99, 180 → **134** |
| DXVK | 722, 712, 770 → **722** | 421, 422, 391, 421 → **421** | 550, 272, 234, 192, 196, 326, 309, 246 → **259** |
| D3DMetal | 647, 715, 654 → **654** | 389, 378, 443, 457 → **416** | 213, 146, 151, 139, 153, 175 → **152** |

Runs were added in the night of 2026-12-28, old and new builds in turn. The medians
first published here were 110, 234 and 151 ms for the new build: DXMT and DXVK looked better than they are.
The added runs hit monsters on the other side of the character (it logs in at another spot now),
so compare them on their own: DXMT 377 -> 158, D3DMetal 457 (one run) -> 153, DXVK 421 (one run) -> 309.
The spread of the new build is not missed prefetch: every hit read only 2.6-4.9 MB of new data.

Longest single gap, median of the first runs: DXMT 347 → 198 → 110; DXVK 398 → 222 → 177;
D3DMetal 366 → 215 → 151.

**After standing in the map for about 140 s** (what players usually do), DXMT:

| | Runs | Median | Longest gap, median |
|---|---|---|---|
| 0.15 behaviour | 526, 537, 475 | **526** | 372 |
| D1 + D2, prefetch without locking | 342, 240 | - | 210, 195 |
| D1 + D2, prefetch with locked pages (final) | 177, 186, 190 | **186** | 186 |

D1 alone (DXMT, no idle): 275, 246, 284 → **275**.

What the two changes do:

- **D1, `CYDER_MAPLESTORY_LAZY_POSITION`** (under the existing WZ read
  optimization setting, so on by default): the hit does about 200,000 `ReadFile`
  calls of a few bytes; each cached one cost two host `lseek`s and a slot search.
  0.79 → 0.24 µs per call.
- **D2, `CYDER_MAPLESTORY_PREFETCH`** (own setting, **off by default**): the
  engine, not an app helper, remembers the 8 KiB windows filled after loading and
  reads only those in the background in the next session. The hit needs 46 MB from
  three files; read-ahead reads 200-380 MB to get them. macOS dropped 109 of
  4,111 windows within 140 s, enough to lose most of the gain, so the unread
  windows are locked in memory (at most 128 MB) until the game has read them.

The first swing of a session stalls for about 106 ms (median of nine, 76-147) even when it hits
nothing, on every build tried. Whether one swing in the air removes the cost is not settled.

Sustained play, DXMT, 13 minutes and about 130 attacks per run, slow frames in four recorded windows
(187 s) after the first: 0.15 537 and 511 ms, D1 only 562 ms, D1 + D2 840 and 479 ms. No gap reached
100 ms. No difference is shown: the gain is in the first hit. The list stayed at about 15,000 windows
(118 MB of the 128 MB limit).

What is left (about 100-180 ms on DXMT) is one gap at the start of the hit: about
100 ms of extra user-mode CPU on the main thread. Perhaps half of it is Rosetta
translating code for the first time (an estimate); the rest is code running. Whether that is game work
that Windows also does is unknown. No remedy for it has been
measured; the hint (D6) only moves it to a moment the player chooses.

Limits:

- "0.15 behaviour" is the test engine with the new switches off. One DXMT run with
  the released engine gave 365 ms, in line with it; DXVK and D3DMetal were not
  repeated with the released engine.
- "New" is the final build, with page locking. Before locking the cells were 138 (DXMT),
  208 (DXVK) and 220 (D3DMetal).
- The idle case was measured on DXMT only.
- The 550 ms DXVK run had a Flutter test run using several cores at the same time.
- DXVK, optimization off, 770 ms: the game ignored the first key press, so this is the
  second press, which has no screenshot. The median is 722 with or without it.
- One Mac, one character, one map, one skill. No Intel Mac and no 8 GB Mac.
- The first session after a game update has to learn again: it gets D1 only.
- Sustained play was checked for 13 minutes on DXMT, not for hours. An earlier 100 s
  check of the final build: longest gap 66 ms, 656 ms in gaps over 33.4 ms in total, with a screenshot after
  every attack and three potions; the build without locking gave 68 ms and 223 ms
  without the screenshots. Both leave out the recorder's own stall at the start.
  Afterwards the three files the hit reads were no longer locked, and the game quit
  normally.

Known limitation: the first time the character's "attack nullified" skill triggers in a session
(an aura circles the character), the game still stalls for about half a second. Measured on DXMT
with D1 + D2 on 2026-12-28: frame gaps of 481 and 537 ms in two sessions, and a 434 ms busy loop
in a third (frames not recorded). Later triggers in the same session did not stall. Neither change
can help: about 90% of the samples in the second and third session are in one loop inside
`MapleStory.exe` (4.0 instructions per cycle in the third), not in file reads. Whether Windows
stalls there too has not been tested.

The rest of this page is the analysis of 2026-11-22 that led here.

## Summary

MapleStory on Cyder has three kinds of "first time" stutter. Only one of them
has been measured:

| Symptom | Where | Measured? | Fixed in 0.15.0? |
|---|---|---|---|
| **First real hit** after login freezes the picture | All Macs | Yes, on Apple Silicon (M4), one cold run per condition | Partly: WZ read-ahead removes ~250 ms of read waiting; the rest remains |
| **First use of a skill or effect** stutters | All Macs | No valid measurement | No |
| **Walking through a map** stutters | Old Intel Macs (DXVK + MoltenVK) | Never | No |

The first-hit freeze has two parts: waiting for WZ file reads (about
two-thirds of the DXVK freeze before 0.15.0) and the game's own first-use work
on the CPU under Rosetta. 0.15.0 attacks the first part. How much of it players
on the default backend (DXMT, macOS 15+ Apple Silicon) actually feel is **not
established**: the only DXMT pair did not show a shorter freeze.

## 1. First hit (Apple Silicon)

### What happens

On the first damaging attack after login, the main game thread stops producing
frames for about 0.4–1.0 s. The graphics threads go idle; the main thread is
busy in game code or waiting on file reads. The same hit later in the session
does not stall. All three backends (DXVK, DXMT, D3DMetal) show it.

The waiting part is a fixed read set: about 5,500 forward-strided 8 KiB reads
(8–208 KiB apart) in `Data/Sound/Sound_030.wz` and
`Data/Etc/_Canvas/_Canvas_009.wz`, 43 MB in total, identical between sessions
([read set](first-hit-readset-2026-11.tsv)). macOS only reads ahead for
contiguous reads, so each 8 KiB fill of Cyder's WZ cache waited for the SSD
alone (~70 µs), about 370–390 ms per first hit. Windows avoids this with
cache-manager read-ahead and a long-lived standby list.

### What 0.15.0 ships

`maplestory-cx26-wz-readahead.patch` (engine Cyder014): once fills on a handle
move forward, it issues an asynchronous `fcntl(F_RDADVISE)` for the next 2 MiB.
Cyder turns it on with the WZ cache under one setting, **MapleStory WZ read
optimization, on by default**.

One cold run per cell (runs 7–14 in the test plan):

| Backend | Read waiting, off → on | Longest freeze, off → on |
|---|---|---|
| DXVK | 388 → 108 ms | ~1.0 s → 0.29 s (+ a second gap of 0.21 s) |
| DXMT | 379 → 135 ms | 0.38 s → 0.44 s (the "on" run killed two monsters: more CPU work) |
| D3DMetal | 379 → 112 ms | 0.40 s → 0.28 s |

### What remains (read-ahead on)

Main game thread, 1.1 s after the first hit. A normal second is ~250–310 ms
on the CPU, almost all game code.

| Part | DXVK | DXMT | D3DMetal | Can Cyder reduce it? |
|---|---|---|---|---|
| Game code under Rosetta | ~420 ms | ~400 ms | ~360 ms | No. About 170 ms more than a normal second: the game's first-use work |
| Wine syscall entry and exit | ~100 ms | ~220 ms | ~110 ms | Partly, with fewer calls. DXMT's extra share is its graphics unix calls |
| WZ cache work (fills from page cache, hits) | ~85 ms | ~120 ms | ~95 ms | Yes |
| I/O trace logging | ~25 ms | ~25 ms | ~25 ms | Test-only; absent in normal play |

The longest single gap is a misleading summary: the DXVK run with read-ahead
has a 0.29 s gap followed by a 0.21 s one, about 0.5 s of disturbed frames.
Report both the longest gap and the total time below ~30 fps.

### How sure we are

- **Every number above is one run.** The planned repeats ([0.15.0 plan](../../releases/plan-0.15.0.md) A5) were
  skipped for 0.15.0.
- **DXMT is the default on macOS 15+ Apple Silicon**, and its pair is the
  weakest evidence: read waiting dropped, the freeze did not. Whether 0.15.0
  shortens the freeze for most players is unknown.
- Measured on one Mac (M4, 16 GB, internal SSD), one character, one map, one
  skill. Other classes and maps read other files.
- The engine-side estimates below (100–130 ms more) come from profiles, not
  from runs.

### Superseded statements

These still appear in older documents and should not drive the plan:

| Statement | Where | Why it is superseded |
|---|---|---|
| The stall is mostly `AGXBuffer initImplWithHeap` / Metal buffer allocation ("first-use materialization") | Issue #22 body; engine `maplestory-wine-breakthrough-opportunities.zh-TW.md` §1.2 (2026-11-11) | Run 5 (Time Profiler on the game thread) shows the graphics thread idle and the main thread in game code and `NtReadFile`. Thread names in earlier samples did not show where the main thread was |
| WZ I/O work should stop being a first-hit direction | Same engine document, §7 | Runs 7–14: read waiting was ~two-thirds of the DXVK freeze; the earlier prewarms warmed the wrong files or warmed them minutes too early |
| "Warming 119 MiB changed nothing, so reads are not the cause" | Test plan, 2026-09 evidence | Those ranges were not the hit-path files, and page-cache residency on a 16 GB Mac lasts only minutes |
| Frame-gap numbers in runs 1–4 | Test plan | ScreenCaptureKit kept reporting frames while the game was stopped. Only Metal System Trace present gaps are valid |

## 2. First use of a skill or effect

Each skill, buff, passive trigger, level-up and critical effect seems to stall
once, separately. No valid measurement exists: the S2 runs used the invalid
frame-gap method, and the one warm cast under a valid trace had a 994 ms gap
with no idle baseline to compare.

The same read-set method applies: record `CYDER_IO cache_fill` events around
the first cast and see which files it scans. Whether read-ahead already helps
here is unknown.

## 3. Walking on old Intel Macs

Never measured. Known so far (iMac12,2, GTX 780M, macOS 15.8, 2026-11-16):
MapleStory runs on DXVK 1.10.3 + MoltenVK 1.4.2; walking and skills work; the
WZ cache and read-ahead variables reach the game; a DXVK state cache file from
11-11 exists and a short session added no entries. That Mac has no Xcode, so
Metal System Trace is not available there.

Candidate causes, from reading the source only (issue #22 comment,
2026-11-12), none timed:

1. DXVK 1.10.3 compiles missing pipelines synchronously inside the draw call,
   and MoltenVK compiles Metal shaders synchronously below it.
2. Texture creation while walking: Cyder's 0.14 black-texture fix expands every
   4-bit texture to 8-bit with a scalar CPU loop on Intel/AMD GPUs.
3. WZ cache fills on a slower disk.

## Directions for 0.16.0

Ranked by evidence and cost. Each step has the measurement that decides
whether to go on.

| # | Direction | Work | Expected effect | Go / no-go |
|---|---|---|---|---|
| D0 | **Repeat the first-hit baseline** with the 0.15.0 release engine: DXMT first, then DXVK and D3DMetal; read optimization on and off; ≥3 cold runs each, alternating | Hours per backend, no code. Tools exist: `wine-game-compat-testing/scripts/xctrace-frames.py`, `readbench.c`, `replay-readahead.c` | Establishes whether 0.15.0 helps the default backend, and the size of what is left | Gates everything below. If on/off differ by less than the run-to-run spread on DXMT, the remaining DXMT freeze is CPU work: skip D1/D2 for DXMT and go to D3 |
| D1 | **Engine WZ cache follow-ups** (issue #25): a 256 KiB fill window once a handle is in read-ahead mode; serve hits without the two `lseek`s (0.81 → 0.53 µs per hit, measured); fill outside the global mutex | Engine patch plus patch tests; a game A/B | ~100–130 ms of the DXVK freeze (estimate); less CPU in normal play | Do if D0 shows ≥100 ms of `NtReadFile`/cache work left on the main thread |
| D2 | **Learned hit-path prefetch (app only)**: record the windows the first hit fills, keyed by game version and file size/mtime; after the game window appears, a low-priority helper reads them with many reads in flight and re-touches them every 1–2 minutes | App helper plus tests; ~43 MB page cache | Run 8 (files warmed just before): fills 13 ms versus 108–135 ms with read-ahead, ~100 ms more | Do if D0 shows read-ahead leaves ≥100 ms of fills. Must relearn after a game patch and union read sets across characters and maps |
| D3 | **DXMT first-use CPU**: finish the DXMT resource lab (built, CPU tests pass, GPU acceptance never run) and use its upload/submit timers on a real first hit; count DXMT unix calls during the freeze | Engine/DXMT work already half done | Unknown; DXMT's syscall share is ~110 ms higher than the other backends | Do if D0 confirms DXMT's freeze is not reads |
| D4 | **Old Intel Mac: measure walking first.** DXVK HUD `compiler,pipelines,frametimes` while walking Henesys; WZ optimization on and off | Hours, no code | Tells pipeline compile from texture upload from disk | Compiler indicator lights with each hitch: try MoltenVK concurrent compilation, then a default-off DXVK async-pipeline patch. It does not: vectorize the 4-bit texture expansion, or look at reads |
| D5 | **Skill-effect read sets** (symptom 2): same `cache_fill` capture for two or three skills | Hours, no code | Shows whether D1/D2 also cover skills | If the files differ per skill, D2's learned list must cover them |
| D6 | **Player hint:** "after entering a map, hit a monster once" in the player guide and the game's tips | Minutes | Moves the remaining freeze to a moment the player chooses | Always; the only measured remedy for the CPU part (not in the guide today) |

### Not planned for 0.16.0

- Whole-file `cat`/prewarm at launch: pages are evicted within minutes.
- More Skill/Effect range prewarm, `FAST_HIT`, H2 in-process prewarm: already
  shown to warm the wrong data.
- Switching backends as a fix: all three stall.
- The ~170 ms of extra game code under Rosetta. Only a different architecture
  (ARM64 Wine + FEX) could change it; that is long-term research, not a 0.16.0
  item.

## Proposed 0.16.0 goal

Measured, not promised as a percentage:

- For each backend, the first real hit after a cold start (same character, map
  and skill) has a **median of at least three runs** for the longest present
  gap and for the total time below ~30 fps, with the read optimization on and
  off.
- Any new change (D1, D2, D3) ships behind a setting or flag, with its own
  on/off median, and login, sustained play and exit checked.
- The old Intel Mac has a reproducible walking route with DXVK HUD frame
  times, and a stated cause.

## Open questions

- ~~Does read-ahead shorten the freeze on DXMT, the default backend? (D0)~~ Yes:
  612 → 364 ms.
- Is the DXVK state cache read back on the next launch on the Intel Mac, and
  does it matter for walking? (D4)
- Do other characters, classes and maps read the same 43 MB? (D2, D5)
- What does prefetch (up to 128 MB locked) do to memory pressure on 8 GB Macs? (D2)
