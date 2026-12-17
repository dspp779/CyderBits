# Cyder UI design spec

The library, preferences and game options windows share one visual spec, in
`scripts/cyder_design.swift` (`CyderDesign`). Use its tokens instead of
literal font sizes, status colours or durations in those windows.

| Area | Rule | Token |
|---|---|---|
| Type | Three sizes: 15 semibold (window and page titles), 13 (content, labels, buttons), 11 (notes, status lines, group headings). Semibold is allowed at 13 and 11 for emphasis, medium for radio choice names. | `CyderDesign.Font.title` / `.body` / `.caption` (+ `Emphasis`, `bodyMedium`) |
| Type exceptions | 12pt only for a library tile's game name (two lines, word wrap) and monospaced input fields. | `.gameName(emphasized:)`, `.input` |
| Spacing | 4pt grid: 4, 8, 12, 16, 24, 32. Window inset 20–24, rows at least 44 high. | `CyderDesign.Space` |
| Radii | Groups 10, tiles 12, sidebar items and small fills 7. | `CyderDesign.Radius` |
| Status text | Ready, warning, danger and info text use role colours that reach 4.5:1 on every light and dark background the windows use. Dots, fills and icons keep the system colours. 沒有回應 also shows ▲, so it is not colour alone. | `CyderDesign.Role` |
| Primary action | Keeps `controlAccentColor`, so it follows the user's accent colour. | – |
| Motion | Hover fill fades in 120 ms; the selected tile's glow grows over 180 ms when the selection changes (not on reloads); launching bounces the bottom bar's icon 0.96 → 1 (not the tile: the launch progress window covers it at once). Every animation sets the final value first and only animates the paint, and nothing animates under Reduce Motion. | `CyderDesign.Motion` |

## Tests

- `tests/test-cyder-design.sh` checks the role colours' contrast in both
  appearances (against the fixed backgrounds and the real
  `windowBackgroundColor`), the type scale, the 4pt grid, and that Reduce
  Motion lands every animation at its final value without adding one.
- `tests/test-cyder-settings-ui.sh` and `tests/test-cyder-library-loader.sh`
  walk every view of the three windows (`typeScaleViolations`) and fail on any
  font outside the scale. They also check the status role colours, ▲ on
  沒有回應, and the tile hover fade.

## Differences from the design proposal

- The proposal's ready green `#16803F` reaches only 4.24:1 on the light window
  background (`#ECECEC`), so ready text is `#137336`. Dark values were not in
  the proposal; they were chosen for 4.5:1 on `#3D3D3D`.
- The proposal's fixed primary blue `#0064D2` is not used; buttons keep the
  accent colour.
- The empty library's 尚未加入遊戲 is 15pt (the spec's title size), not the
  17pt of the library mockup.
- Long single-word names such as MapleStoryLauncherExecutable truncate a little
  earlier at 12pt than they did at 11pt.
- The 3pt environment progress bar under the toolbar and a 正在啟動… state in
  the selection bar are not built: the library already shows an inline
  spinner, and a launch state needs launch-flow work.
