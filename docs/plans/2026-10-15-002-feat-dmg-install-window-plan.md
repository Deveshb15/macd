---
title: DMG Install Window - Plan
type: feat
date: 2026-10-15
topic: dmg-install-window
artifact_contract: ce-unified-plan/v1
artifact_readiness: implementation-ready
product_contract_source: ce-brainstorm
execution: code
---

# DMG Install Window - Plan

## Goal Capsule

- **Objective:** Opening `macd.dmg` shows a branded install window in the Disk Map style that makes "drag mac'd into Applications" obvious and tells a first-time user where the app lives afterwards.
- **Authority:** The Product Contract owns what the window looks like and says. The Planning Contract owns how it is built. Units cite both and override neither.
- **Stop conditions:** Stop and ask if Finder cannot show a picture background behind both icons without white edges or scrollbars at any window size, or if `create-dmg`'s Finder step cannot be made to run on the release Mac. Either would change R7 or the layout tool (KTD2).
- **Execution profile:** Packaging and generated art. The proof is a styled DMG previewed on a Mac in Light and in Dark mode, plus the existing sign, notarize and Gatekeeper checks. There is no unit-test surface.
- **Tail ownership:** The normal `ce-work` tail. Ask before committing or pushing, per the repo owner's instructions.

---

## Product Contract

Product Contract preservation: restructured, no scope change. R5, AE1 and AE2 no longer presume which colour Finder draws names in. The pill shade moved to KTD1, and the label-colour assumption was updated with research evidence.

### Summary

Replace the plain DMG window with a near-black Disk Map canvas framed by faint treemap tiles. mac'd's icon sits on the left, an amber hatched arrow points to Applications on the right, both names sit on pills, and two lines of copy explain the drag and where the app lives. The release build generates and lays out this window on every release.

### Problem Frame

Today `macd.dmg` opens as a plain white Finder window holding the app and an Applications shortcut, with no background, arrow or text. For anyone downloading from the README, that window is the first thing they see of mac'd, and it looks unfinished next to the new app icon.

mac'd is also a menu bar app with no Dock icon and no window. A user who drags it in and opens it sees nothing happen unless they notice the new menu bar item. That is the most likely "it didn't work" moment after a successful install, and the install window is the one surface every new user passes through before it.

### Key Decisions

- **Dark Disk Map canvas over a native light look.** It matches the app and its icon, and makes the window memorable. (session-settled: user-directed — chosen over a native light window, a spotlight drop zone, and an arrowless shrinking treemap: picked from four sketched directions.) Governs R1, R2, R3.
- **Name pills over a lighter canvas or a shared tray.** Only the two names get a backing, which keeps the near-black mood intact. (session-settled: user-directed — chosen over a mid-slate canvas and a frosted dock tray: kept the most of direction A.) Governs R5.
- **Two lines of copy.** The second line heads off the menu-bar-app "nothing happened" moment. (session-settled: user-directed — chosen over one line or no text.) Governs R6.
- **Script-generated art.** The background is generated from the app's palette, the same way the app icon is, rather than drawn by hand in a design tool. (session-settled: user-approved — chosen over a hand-made design file: palette changes carry through.) Governs R9.
- **Branded mounted disk.** The mounted volume shows mac'd's icon too. (session-settled: user-approved — chosen over the default disk icon: cheap polish.) Governs R8.

### Requirements

**Look**

- R1. The window shows a near-black canvas in the Disk Map palette, framed at its edges by faint treemap tiles in the app's kind colours.
- R2. mac'd's icon sits on the left and the Applications folder on the right, as the window's focal pair.
- R3. An arrow drawn in the amber "reclaimable" hatch points from mac'd to Applications.
- R4. The art is sharp on both Retina and standard-resolution displays.

```mermaid
flowchart TB
  subgraph W["Install window: near-black canvas, faint treemap tiles at the edges"]
    direction TB
    subgraph Pair[" "]
      direction LR
      A["mac'd icon<br/>name on a pill"] -->|"amber hatched arrow"| B["Applications folder<br/>name on a pill"]
    end
    C["Drag mac'd into Applications"]
    D["Open it from Applications. It lives in your menu bar."]
    Pair ~~~ C ~~~ D
  end
```

**Legibility**

- R5. Each icon name sits on a pill that keeps it readable on Macs in both Light and Dark mode.

**Copy**

- R6. The window shows two lines of English copy: "Drag mac'd into Applications", then a quieter "Open it from Applications. It lives in your menu bar."

**Window behaviour**

- R7. Opening the DMG shows the window at a fixed size holding only the two items, with no toolbar, sidebar or status bar, and each item sits where the art expects it.
- R8. The mounted disk shows mac'd's icon in the Finder sidebar and on the desktop.

**Release**

- R9. A script generates the background from the app's palette, and every release build produces the styled DMG with no manual step.
- R10. The styled DMG still passes code signing, notarization, stapling and Gatekeeper assessment, as the plain DMG does today.

### Acceptance Examples

- AE1. **Covers R5.** Given a Mac in Light mode, when the user opens `macd.dmg`, "mac'd" and "Applications" read clearly on their pills.
- AE2. **Covers R5.** Given a Mac in Dark mode, when the user opens `macd.dmg`, both names read clearly on their pills.
- AE3. **Covers R7, R2.** Given a fresh download, when the user double-clicks `macd.dmg`, the window opens at its designed size with both icons resting on their spots in the art. No scrollbars and no stray items such as a hidden background folder are visible.

### Success Criteria

- A first-time user drags mac'd into Applications without reading anything beyond the window itself.
- Side by side with the app icon, the window reads as the same product.

### Scope Boundaries

- Separate light and dark background art. Finder shows a single background image, and the pills (R5) cover both appearances.
- A `.pkg` installer, a license agreement shown on mount, or any animation.
- Localized copy. The window text is English only.

#### Deferred to Follow-Up Work

- A screenshot of the install window in the README.

### Dependencies / Assumptions

- **Assumption (evidence, unverified on macOS 26):** Forum reports from 2018–2020 (macOS 10.14–10.15) say that once a window has a picture background, Finder treats it as Light mode. It draws the window white underneath the picture and always draws names in black. If that still holds, AE2 reads black names on the pills. If Finder now follows the system appearance, the names turn white in Dark mode. KTD1 handles both outcomes.
- Depends on the existing release pipeline, which builds, signs and notarizes the DMG (`scripts/notarize.sh`, `scripts/release.sh`), and on the app icon in `Macd/Resources/Assets.xcassets/AppIcon.appiconset/`.

### Sources / Research

- Current DMG step: `scripts/notarize.sh` builds a UDZO image from a staging folder holding the app and an `/Applications` symlink.
- Pattern for generated art and the palette: `scripts/generate-icon.swift` and `Macd/DiskMap/UI/Palette.swift`.
- Finder label colour over picture backgrounds: [c-command forum, Oct 2020](https://forum.c-command.com/t/dark-light-mode-support/13260), [c-command forum on light/dark background images](https://forum.c-command.com/t/light-and-dark-mode-background-images/11916), [Apple Community thread](https://discussions-cn-prz.apple.com/thread/250919246).
- Mobbin references for teaching the drag: [Perplexity's download-started sheet](https://mobbin.com/screens/31203340-bf5d-4fa1-ab83-21fbbb541e26) and [Tines' insert-cartridge scene](https://mobbin.com/screens/a285ae90-0ffd-4611-91ae-6a6a824ddf77).

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Pick the pill shade from a label-colour check on macOS 26.** If Finder always draws names in black over a picture, use light pills (around `#e6e7ec`) for strong contrast with black text. If names follow the system appearance, use the mid-gray `#737885`, which gives about 4.6:1 against both black and white. Covers R5, and inherits the name-pills decision.
- KTD2. **Lay out the window with `create-dmg`.** It is already installed (Homebrew, 1.2.3) and handles the background, icon positions, the Applications link, the volume icon and hiding the extension. It drives Finder through AppleScript, so it needs a logged-in session and a one-time macOS permission for the calling app to control Finder. (session-settled: user-approved — chosen over `dmgbuild`: no new Python dependency.) Covers R7, R8.
- KTD3. **One art script draws both the app icon and the DMG background.** Rename `scripts/generate-icon.swift` to `scripts/generate-art.swift`, so the palette and tile drawing are defined once. Its default mode still writes the icon into the asset catalog. A `dmg-background` mode writes the background at 1x and 2x, and `tiffutil -cathidpicheck` joins them into one multi-resolution TIFF for R4. Covers R1, R3, R4, R9, and inherits the script-generated-art decision.
- KTD4. **Generate the background at release time instead of committing it.** The DMG build writes the art into its temp folder. (session-settled: user-approved — chosen over a committed image: it can't drift from the palette.) Covers R9.
- KTD5. **A new `scripts/make-dmg.sh` builds the styled DMG from any `.app`, and `scripts/notarize.sh` calls it.** It owns the window geometry, icon size, text size and icon positions, and passes them to the art script so the art and the Finder layout share one set of numbers. It can build from the Debug app, so the layout can be previewed without signing or notarizing. Signing stays in `notarize.sh`. Covers R2, R7, R9.
- KTD6. **The volume icon is the exported app's own `Contents/Resources/AppIcon.icns`.** Xcode already produces it from the asset catalog, so no separate `.icns` step is needed. Covers R8.
- KTD7. **Bake the copy into the background image with the system font.** Finder cannot place free text in a window. The first line uses `#c9ccd6`, and the second is dimmer. Covers R6.

### High-Level Technical Design

```mermaid
flowchart TB
  N["notarize.sh: archive and export Macd.app"] --> M["make-dmg.sh: app path, output path"]
  M --> G["generate-art.swift dmg-background: 1x and 2x PNG at the shared geometry"]
  G --> T["tiffutil: one multi-resolution TIFF"]
  T --> C["create-dmg: stage mac'd.app, Applications link, background, volume icon, Finder layout"]
  C --> S["notarize.sh: codesign the DMG, notarize, staple, spctl"]
  M -. "Debug app for a preview" .-> P["build/preview.dmg, opened in Light and Dark mode"]
```

### Implementation Constraints

- Finder window bounds include the title bar. The window size must leave the content area exactly the background's size, or Finder shows a white strip or scrollbars (AE3).
- Finder keeps view settings per volume. Eject the previous preview before opening a new one during calibration, so stale settings don't mislead.
- The volume name `mac'd` contains an apostrophe that passes through `create-dmg`'s AppleScript and shell steps. Quote it carefully, and confirm the Finder step finds the disk.

---

## Implementation Units

### U1. One art script with a DMG background mode

**Goal:** One script draws the app icon and the DMG background from a single palette.

**Requirements:** R1, R3, R4, R5, R6, R9. KTD1, KTD3, KTD7.

**Dependencies:** None.

**Files:**
- Rename: `scripts/generate-icon.swift` to `scripts/generate-art.swift`
- Modify: `scripts/generate-art.swift`

**Approach:**
1. Keep the icon drawing and its default invocation unchanged, so regenerating leaves the asset catalog byte-identical.
2. Add a `dmg-background` mode. It takes an output folder plus the geometry from KTD5: window content size, icon size, text size, and both icon centres.
3. Draw at 1x and 2x:
   - the near-black canvas with faint edge tiles in the kind colours;
   - the amber hatched arrow between the icon centres;
   - a pill under each name, sized from the name measured in the system font at the Finder text size;
   - the two lines of copy.
4. Fail with a usage message on missing or invalid arguments. Assert each output image's pixel size before exiting.

**Patterns to follow:** `scripts/generate-icon.swift` (the palette constants, the tile and hatch drawing, the top-down layout with a flipped y-axis). `Macd/DiskMap/UI/Palette.swift` is the colour source of truth.

**Test scenarios:**
- Running the script with no mode regenerates every `AppIcon.appiconset` PNG with no git diff.
- `dmg-background` at 660 x 400 writes a 660 x 400 image and a 1320 x 800 image.
- The "Applications" pill is wider than the name measured at the given text size, with padding on both sides.
- `dmg-background` with a missing argument exits non-zero and prints usage.

**Verification:** Both images look like the chosen sketch: canvas, edge tiles, arrow, pills and copy, in the right places at both scales.

---

### U2. Styled DMG builder wired into the release

**Goal:** `scripts/make-dmg.sh` turns any `.app` into the styled DMG, and the release uses it.

**Requirements:** R2, R4, R5, R7, R8, R9, R10. KTD1, KTD2, KTD4, KTD5, KTD6.

**Dependencies:** U1.

**Files:**
- Create: `scripts/make-dmg.sh`
- Modify: `scripts/notarize.sh` (replace the `hdiutil` staging block with a call to `make-dmg.sh`, and keep signing, notarizing, stapling and `spctl`)

**Approach:**
1. Take the app path and output path. Fail fast when `create-dmg` is missing, with the `brew install create-dmg` hint.
2. Stage the app as `mac'd.app` in a temp folder that a `trap` cleans up.
3. Generate the background with U1 at the geometry this script owns, then join the two images into one TIFF.
4. Run `create-dmg` with:
   - the volume name `mac'd` and the exported app's `AppIcon.icns` as the volume icon;
   - the background, window size, icon size and text size;
   - the app position, the Applications link position, and the hidden `.app` extension.
5. Leave the unsigned DMG at the output path. On failure, leave nothing behind.

**Execution note:** Calibrate before wiring the release. Build `build/preview.dmg` from the Debug app at `build/dd/Build/Products/Debug/Macd.app`. Ask the user before opening it or taking screenshots. Check the label colour in Light and in Dark mode to settle KTD1. Then adjust the geometry until the pills sit under the names, with no white edges and no scrollbars.

**Patterns to follow:** `scripts/fetch-mole.sh` and `scripts/notarize.sh` for `set -euo pipefail`, temp-folder `trap` cleanup and fail-fast guards.

**Test scenarios:**
- Covers AE1. On a Light-mode Mac, the preview DMG's names read clearly on their pills.
- Covers AE2. On a Dark-mode Mac, the same DMG's names read clearly on their pills.
- Covers AE3. Double-clicking the DMG opens the window at its designed size with both icons on their spots, no scrollbars, and no visible `.background` folder.
- The mounted disk shows the mac'd icon in the Finder sidebar and on the desktop.
- Without `create-dmg` on `PATH`, the script exits non-zero with the install hint and creates no DMG.
- If Finder automation is denied, the script exits non-zero and leaves no DMG or mounted volume behind.
- Integration: `scripts/notarize.sh` produces a styled `build/macd.dmg` that is notarized and stapled, and `spctl` accepts it.

**Verification:** The preview matches the chosen sketch in both appearances, and a real release run passes every existing signing and notarization check.

---

### U3. Release docs

**Goal:** The README covers the new prerequisite, the one-time Finder permission, the preview command and the renamed art script.

**Requirements:** R9.

**Dependencies:** U1, U2.

**Files:**
- Modify: `README.md` (the Develop and Release sections)

**Approach:**
1. In Release one-time setup, add `brew install create-dmg`, and note that the first release asks to let the terminal control Finder.
2. In Develop, replace the `scripts/generate-icon.swift` line with `scripts/generate-art.swift`, and add the `make-dmg.sh` preview command for the Debug app.

**Test expectation:** none — documentation only.

**Verification:** Every command named in the README exists and runs as described.

---

## Verification Contract

| Gate | Command or check | Applies to |
|---|---|---|
| Icon unchanged | `swift scripts/generate-art.swift`, then `git status --short Macd/Resources/Assets.xcassets` shows nothing | U1 |
| Background sizes | `swift scripts/generate-art.swift dmg-background <dir> …` writes the 1x and 2x images, and its own size assertions pass | U1 |
| Script syntax | `bash -n scripts/make-dmg.sh scripts/notarize.sh` | U2 |
| Visual preview | `scripts/make-dmg.sh build/dd/Build/Products/Debug/Macd.app build/preview.dmg`, opened on a Mac in Light and in Dark mode, with the user's OK before any screenshot | U2 (AE1, AE2, AE3) |
| Release path | `NOTARY_PROFILE=macd-notary scripts/notarize.sh` ends with `spctl` accepting the DMG and the app | U2 (R10), once the notary profile exists |

App code does not change, so `xcodebuild test` is not required for this plan.

---

## Definition of Done

- Every unit's Verification is met, and every Verification Contract gate that applies has passed or is recorded as waiting on the notary profile.
- The preview DMG matches the chosen direction in both Light and Dark mode, and the user has seen it.
- `scripts/generate-icon.swift` no longer exists. Nothing in the repo still refers to it.
- No preview DMGs, screenshots, calibration scratch files or abandoned drawing code are left in the diff.

---

## Risks & Dependencies

| Risk | Mitigation |
|---|---|
| Finder's AppleScript step fails or times out ("Can't get disk", -1728) | `create-dmg` already sleeps and retries for this. If it stays flaky on the release Mac, switching to `dmgbuild` is the documented fallback (KTD2). |
| The first run hangs on the macOS permission prompt to control Finder | The README documents it (U3). Run the first preview interactively so the prompt can be approved. |
| The apostrophe in `mac'd` breaks `create-dmg`'s quoting | Check this during U2 calibration. If it fails, find out whether the `mac'd` volume name is required before changing it, since it is the window title. |
| Names land beside the pills because Finder's label offset differs from the estimate | U2 calibration adjusts the geometry, which `make-dmg.sh` owns in one place (KTD5). |
