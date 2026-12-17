# Compatibility comparisons and records

## Minimum record

For each run record: run ID, time, game / launcher / engine / backend
versions, OS and chip, a local nickname for the prefix, whether game data
finished downloading, settings differences, launcher and game PIDs,
reproduction steps, and which screenshots and media logs belong together. Look
for evidence in logs that already exist before adding diagnostics.

Keep raw logs in a private, gitignored location. Do not dump whole `env`,
`ps eww`, broad process arguments or network requests; publish only filtered
media and graphics lines. Use PIDs and times so that a codec probe from
another child process is not mistaken for a playback error in the game.

## Backend comparison

1. Same scene, same engine and media settings: reproduce on the original
   backend first.
2. Confirm which of DXMT, WineD3D, DXVK or D3DMetal this Cyder version
   actually provides. Test only the backends that apply; GPTK being installed
   does not mean this game run used it.
3. Quit the game and launcher normally, switch through Cyder's matching launch
   flow, and record the PIDs again.
4. Verify the DLLs and native components actually loaded in the game PID from
   module or loader logs, for example a targeted `lsof -p <pid> -Fn`; loading
   only `libd3dshared` is not enough to call it D3DMetal.
5. Report the result and its limits. If media settings changed at the same
   time, the effect cannot be attributed to the backend alone; different
   scenes, FPS caps or other games running at the same time make FPS
   comparisons invalid.

## White screen / missing video

| Stage | Useful evidence | Does not by itself prove |
|---|---|---|
| Plugin discovery | Factory missing, loader searching the wrong path | A new codec must be downloaded |
| Transform creation | H.264 input and raw output, creation success / failure | Every asset uses the same codec |
| Decoder output | Actual decoder, negotiated caps, output samples | D3D11 presents it correctly |
| Presentation | Video frames changing continuously in the same scene | Every game mode is compatible |

Check in this order:

- Whether data finished downloading, whether a modal dims the background on
  purpose, whether assets or video are still loading. Pick a screen that
  reproduces; do not treat a transient state during download as a fixed white
  screen.
- With Wine's GStreamer, tell apart the bundled library, plugins, scanner and
  registry. A plugin can exist and still not be found because its compiled-in
  default points at the build machine.
- Compare with a new, separate registry so scan caches do not interfere; do
  not clear the user's global cache. When needed, compare "default / plugins
  only / scanner only / both set", each with the same library and its own new
  registry.
- Prefer the app's existing helper to apply the media environment, so you test
  the real implementation. Record any external GST overrides so architectures
  or versions are not mixed by accident.
- For a short time, `GST_DEBUG=2,WINE:4` scoped to the process collects
  factories, caps and transforms. Check this Wine build's debug categories
  first: the GStreamer `WINE` category and Wine's `WINEDEBUG` channels are
  different mechanisms, and `trace+winegstreamer` may not give the PE-side
  logs you need.
- The fixed size of a capability probe is not the real video size; an H.264
  encoder error is not a decoder error; a missing `avdec_h264` does not mean
  no other H.264 decoder is available.
- Only when factories and decoding succeed but the screen is still blank,
  move on to video textures, color conversion and D3D11 presentation. Unity
  games may use third-party CRI or Media Foundation; do not infer VideoPlayer
  or the codec from the Unity version or file extensions alone.

If the full path fix still gives no output, do not keep adding DLL overrides
at random. Keep the usable evidence from the same batch, name the next test
that would separate the hypotheses, and stop comparisons you cannot control.

## Fixes and reports

Prefer fixes scoped to the process, game-specific settings, or the app's
launch contract. Confirm launcher child processes inherit them, and handle
relocation, Chinese or space-containing paths, old engines, incomplete
runtimes, explicit user overrides, and values left over after switching
engines. Add matching offline tests for launch-layer changes with shared
effects; a stubbed inheritance test is not a real decoding check.

Reports separate clearly: verified on this Mac / to be retested on the
original reporter's machine / modes not tested. A merged PR is not a release,
and does not mean the issue can be closed automatically; public comments and
issue actions need the user's approval.
