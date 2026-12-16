---
name: cyder-release
description: >-
  Ship a Cyder release end to end: release notes, Developer ID engine and
  graphics pack, engine import, `release-cyder.sh --channel release`
  (sign, notarize, staple, verify), and publishing to GitHub. Use when cutting
  a version, notarizing Cyder.app, re-releasing after a failed check,
  publishing a release, or updating the release plan (`docs/releases/next.md`)
  and issues afterwards.
---

# Cyder release

Do the steps in order. Stop when a step fails; never publish a zip that did
not pass step 6. References: `docs/release-pipeline.zh-TW.md`,
`docs/release-signing.zh-TW.md`, `docs/graphics-signing-policy.zh-TW.md`.

## 1. Preflight

1. `config/cyder-app-version.txt` holds a clean version (no `-dev`).
2. Signing works:

```bash
security find-identity -v -p codesigning | grep "Developer ID Application"
```

```bash
xcrun notarytool history --keychain-profile cyder-notary
```

   If the profile is missing, create it per `docs/release-signing.zh-TW.md`.
   Values come from `.env` and `auth/`; never print them.
3. `xcode-select -p` is Xcode. Otherwise prefix every build command with
   `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (Command Line
   Tools cannot link the Intel half of the app).
4. `CYDER_TEST_FULL_TIMING=1 bash tests/run.sh` passes on an idle Mac (release
   mode: skips count as failures, timing tests wait out real limits). Bump
   `config/cyder-app-version.txt` and the version assertion in
   `tests/test-release-cyder.sh` together.
5. A real game was launched from a Developer ID signed build of this tree
   (skill `cyder-dev-test`). If not, write "not game-tested" in the notes'
   known issues and in your report.

## 2. Pack the engine and graphics (engine repo)

Follow `engine-release-pack` in `../cyder-wine-engine`. Skip the engine rebuild
only when the pin is already the engine you intend to ship. Then check the
result, because packers reuse what is already on disk:

1. `dist/artifacts/graphics/` in the engine repo holds **only**
   `dxvk-1.10.3.tar.zst` and the Developer ID signed `dxmt-0.80.tar.zst` (plus
   their version and checksum files). The app bundles every archive in that
   folder, so move anything else aside: `dxvk2-*`, old `cyder.N` archives, a
   legacy unsigned DXMT. Do not delete; move to `…-superseded-<reason>/`.
2. After any DXVK source or patch change, repack DXVK with `--force` and
   confirm the archive is new. A reused archive silently ships the old DXVK.
3. Signed DXMT is reused, never overwritten. Re-sign only when upstream DXMT or
   the signing policy changes, after moving the old archive aside.
4. Check the macOS floor of the MoltenVK shim and its 1.4.2 real (the only
   versioned real since Cyder014) in the packed engine with
   `otool -l <file> | grep -A3 LC_BUILD_VERSION`. A from-scratch build with a
   current Xcode SDK cannot target below macOS 12.

## 3. Import the engine

```bash
bash scripts/import-engine-release.sh --manifest <engine archive>.manifest.json --apply
```

Without `--apply` it only verifies. Importing does not copy graphics:
`CYDER_GRAPHICS_ARTIFACTS_DIR` (default `dist/artifacts/graphics`, a link to
the engine repo) is read at build time.

## 4. Write the notes

Follow `docs/release-notes-guide.md`: `docs/releases/vX.Y.Z.md` and `.en.md`,
`CHANGELOG.md`, and the row in `docs/README.md`, in one change.

- Describe the previous release's **actual** behaviour; check it in the code or
  the old notes instead of assuming.
- List only components that are in the build. DXVK 2 is not shipped. DXMT is
  "0.80 (upstream, Developer ID signed)".
- Leave size and SHA-256 blank until step 6 has passed.

## 5. Build, sign, notarize

```bash
bash scripts/release-cyder.sh --channel release
```

Move a previous attempt's outputs to `dist/superseded-<date>-<reason>/` first.
The script signs with Developer ID, notarizes, staples, writes
`dist/Cyder.app.zip` and `dist/Cyder-<version>.zip`, and runs the verify script.

Notarize only the final candidate. Any later change to the app, the engine pin
or the graphics folder means repeating this step and step 6. Notes and
CHANGELOG edits do not change the zip.

## 6. Verify

`release-cyder.sh` already ran it. To rerun:

```bash
bash .agents/skills/cyder-release-verify/scripts/verify-cyder-release.sh --app dist/Cyder.app --zip dist/Cyder-<version>.zip --baseline <previous release zip>
```

On failure, stop and fix the cause:

| Failure | Fix |
|---|---|
| Graphics archive too small or a symlink | Repack graphics from a real engine tree (step 2), rebuild |
| DXMT signature or provenance | Put the signed `dxmt-0.80.tar.zst` in the graphics folder; never ad-hoc sign or sign installed files |
| `dxvk2` found | Remove it from the graphics folder; lifting the block needs game-test results and a code change |
| Gatekeeper or stapler | Fix notarization (`notarytool log <id>`), rebuild |

`RELEASE_SKIP_VERIFY=1` is for emergencies, never for a shipped build.

With `--out-dir` the folder has no previous zip, so the size check is skipped;
rerun verify with `--baseline` pointing at the previous release zip. A zip more
than 1 MiB smaller fails: unzip both and compare files over 500 KB before
deciding (0.15.0 was 1.56 MB smaller only because the engine dropped
`libMoltenVK-1.2.10.dylib`), and record the reason in the build record.

After it passes: fill the size and SHA-256 into the notes from the final zip
and write `SHA256SUMS.txt` by hand (`shasum -a 256 Cyder-<version>.zip >
SHA256SUMS.txt`, then `shasum -a 256 -c`). Record the build in
`docs/build-records/<version>-draft-<date>.md`.

## 7. Publish (only when the user asks)

1. Commit, merge both repos to `main`, push.
2. Tag `vX.Y.Z` on Cyderbits `main` and push the tag. The compare link in the
   notes works only after this.
3. `gh release view vX.Y.Z`: if a draft exists, check its assets and target
   commit; an old draft carries a stale zip. Upload `Cyder-<version>.zip` and
   `SHA256SUMS.txt` with `gh release upload --clobber`, replacing anything
   else. `gh release create --target` rejects a short SHA; pass the branch or
   the full SHA.
4. Title `vX.Y.Z`. Body as in "GitHub release page" in
   `docs/release-notes-guide.md`: a patch release is a collapsed `<details>`
   section above the x.y.0 notes. Bodies fetched with `gh` use CRLF line
   endings; strip `\r` before editing them.
5. Download the published zip and run `shasum -a 256 -c SHA256SUMS.txt`. Open
   the English-notes and compare links.

## 8. After publishing: plan and issues

The plan is `docs/releases/next.md` (zh-TW). Update it in the same change as
the notes or right after publishing; commit on a branch as usual.

1. **Record the release in the plan.** In the plan the release came from
   (`next.md`, or `plan-X.Y.0.md` once it was rolled over), set the header
   `更新` date and the `狀態` line: the release link, the build record and the
   notes, and which items shipped. For each item, give the date and the result
   or decision (done, failed and replaced by …, decided not to do) with
   issue/PR links. Keep the old text under it as the record; do not rewrite it.
2. **Roll over to the next minor version** (after an x.y.0 release, or when the
   user asks for the next plan):
   - `git mv docs/releases/next.md docs/releases/plan-X.Y.0.md`. A patch release
     adds a note to that file; it gets no plan of its own.
   - Write a new `next.md` titled `X.(Y+1).0 規劃`. Its status says it is a
     draft whose scope is undecided, and it links the previous plan. Restate
     the fixed facts from `AGENTS.md` (macOS floor, engine label, no DXVK 2).
     Carry over every unfinished item with its issue links, plus open issues
     and goals the user named. Mark each one a candidate: the user decides the
     scope, and an item enters the release notes only after it passes its
     acceptance check.
   - `docs/README.md`: add an `X.(Y+1).0（規劃中）` row linking `next.md`, and
     point the `範圍與驗收` link of the released versions at
     `plan-X.Y.0.md`. Keep each link inside its own table column.
   - Fix other links to the old plan: `grep -rn 'next.md' docs .agents README*`.
     Check that every relative link in changed files resolves.
3. **Issues.** For each issue the release fixes or affects, draft a short
   comment: what changed, the version to try, and what was not tested on the
   reporter's kind of Mac. Show the drafts; post, ask reporters to retest, or
   close an issue only when the user says so. Close only issues fixed in the
   published release; a merged PR alone does not close one.
4. Report which plan items and issues are still open.

## Same-version DXMT changes

When the DXMT archive changes without a version change (new signature or
policy), the app must treat it as an update. The manifest's `installKey` binds
the archive digest and signing policy; the version marker alone is not the
predicate. Run `tests/test-cyder-graphics-update.rb` and
`tests/test-cyder-graphics-runtime.sh`, and read
`docs/dxmt-digest-update.zh-TW.md`. Never disable the update guard, overwrite
installed files by hand, or force-quit games to make a build launch.
