# Reference case: white login screen in Umamusume (Traditional Chinese release)

Controlled local test on 2026-10-30: M4, macOS 27.2, Cyder012, game
2.18.6-10300, DXMT 0.80. This is not a direct check of the original
reporter's M3 Pro / macOS 27.0.

- Same game, bottle and DXMT; each group used a new registry. In the original
  environment the logo and UI were visible and the background was all white;
  with Cyder's media helper the video kept playing.
- The white-screen game PID's log: no H.264 parser / decoder factory found,
  `Failed to create winegstreamer transform`.
- After the fix the same decode path built `h264parse → vtdec_hw`, and the
  actual output negotiated I420, 1920×1088, 24 fps; the earlier 1920×1080
  transform was Wine's capability probe.
- Four offline groups: default and scanner-only found no components;
  plugins-only found them but the external scanner failed and fell back; both
  set found them with no fallback warning.
- Another child's H.264 encoder probe can still fail; it is not a failure to
  decode the login video. When full-video has no libav, a missing
  `avdec_h264` does not stop `vtdec_hw` from playing.

Root cause: the bundled GStreamer's compiled-in search locations still pointed
at the build machine; fixing dylib dependencies does not fix the plugins /
scanner default strings. Cyder sets, in the process environment, paths under
the actual engine root:

- `GST_PLUGIN_PATH_1_0`, `GST_PLUGIN_SYSTEM_PATH_1_0`: `lib/wine/gstreamer-1.0`
- `GST_PLUGIN_SCANNER`: `libexec/gstreamer-1.0/gst-plugin-scanner`
- `GST_REGISTRY_1_0`: a writable cache kept separate per engine identity

That was this engine's layout; other engines must be explored for real. Use
the existing `cyder_apply_media_launch_environment` first, and do not
overwrite the user's GST settings unconditionally. The earlier DXMT and GPTK
comparisons both got video back because of the media environment fix, so the
result cannot be attributed to switching backends. The game's main 3D and UI
displayed normally.

Historical sources (read again when you need the current state):

- [Issue #11](https://github.com/dspp779/CyderBits/issues/11): original report
  and later retests.
- [PR #13](https://github.com/dspp779/CyderBits/pull/13): merged app-layer fix
  and offline tests.
- [DXMT v0.73](https://github.com/3Shain/dxmt/releases/tag/v0.73): lists an
  upstream fix for the login video, but it cannot be assumed to cover every
  regional release, media discovery or later versions.

Do not apply this case's conclusions, PIDs, install paths or screen positions
to games that have not been verified.
