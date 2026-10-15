---
title: Welcome Bubble - Plan
type: feat
date: 2026-10-15
topic: welcome-bubble
artifact_contract: ce-unified-plan/v1
artifact_readiness: implementation-ready
product_contract_source: ce-brainstorm
execution: code
---

# Welcome Bubble - Plan

## Goal Capsule

- **Objective:** On first launch, mac'd shows a pointer bubble that drops out of its menu bar item, so a new user immediately sees where the app lives and what it does.
- **Product authority:** This Product Contract. The direction was chosen from sketches (pointer bubble), and its motion from a looping prototype modelled on coast.app ("more alive").
- **Open blockers:** None.
- **Stop conditions:** Stop and ask if mac'd's menu bar item can't be located at all on macOS 26, because R2's pointing would then always fall back. Also stop if a borderless panel can't draw over the menu bar for the halo and glow.
- **Execution profile:** Native SwiftUI and AppKit with no new dependencies. Unit tests cover placement and the first-launch flag. The motion is verified by running the Debug app on a fresh-launch state and screenshotting it, with the user's OK.
- **Tail ownership:** Normal `ce-work` tail, then bump to 0.1.1, push, and release (the user asked for all three).

Product Contract preservation: Product Contract unchanged.

## Product Contract

### Summary

On first launch, a dark Disk Map–style bubble drops out of mac'd's menu bar item with Coast-style motion. A live scene inside it shows what clicking the readings does, and it offers two switches: Open at login and low-space alerts. "Got it" folds the bubble back into the menu bar item, which glows once. Opening mac'd again while it runs brings the bubble back.

### Problem Frame

mac'd has no Dock icon and no window. Opening it for the first time shows nothing, so a new user thinks it failed to launch until they happen to spot the readings in the menu bar. The repo owner hit this on their own fresh install of v0.1.0. Opening mac'd again while it runs also shows nothing, which repeats the same "is it broken?" moment.

Low-space alerts are on by default, but mac'd only asks for notification permission when the user flips that switch in Settings. On a fresh install the alert can never appear.

### Key Decisions

- **Pointer bubble over a centred welcome card.** It answers "where did it go?" at the exact spot, and a live scene explains the features instead of a text list. (session-settled: user-directed — chosen over a welcome card, a menu bar replica window, and opening the real panel: picked from four sketches.) Governs R1, R2, R5.
- **Coast-style, "more alive" motion.** It eases out on Coast's curve with staggered contents, a breathing Disk Map texture, and a live scene that continues into Free Up Space. (session-settled: user-directed — chosen over the base prototype and a calmer version: "make it beautiful and delightful like coast.app".) Governs R3, R4, R5, R6.
- **The alerts switch requests notification permission.** It fixes alerts that can never fire on a fresh install. (session-settled: user-approved — surfaced as a call-out and confirmed.) Governs R9.
- **Fall back when the menu bar item is hidden.** On a notched Mac with a full menu bar, the bubble centres under the menu bar instead of pointing at nothing. (session-settled: user-approved — surfaced as a call-out and confirmed.) Governs R2.
- **The bubble stays until dismissed.** A stray click elsewhere must not lose the only introduction. (session-settled: user-approved — surfaced as a call-out and confirmed.) Governs R10.

### Requirements

**When it appears**

- R1. The bubble appears once, automatically, on the first launch of mac'd.

**Placement**

- R2. The bubble points at mac'd's menu bar item. When that item is hidden or can't be located, the bubble centres under the menu bar and tells the user how to find mac'd.

**Motion**

- R3. The menu bar item pulses amber twice. The bubble then eases down out of it, and its contents rise in one after another.
- R4. A faint Disk Map treemap slowly reshapes behind the top of the bubble the whole time it is open.
- R5. A looping live scene shows a cursor clicking the readings, the panel opening, Free Up Space being picked, and a sized cleanup preview.
- R6. Dismissing folds the bubble back up into the menu bar item, and the item glows amber once.
- R7. With Reduce Motion on, the bubble fades in and out. The pulse, drift, scene loop and fold are replaced by stillness.

**Content and controls**

- R8. The bubble says mac'd lives in the menu bar and that clicking the readings opens cleanup, the Disk Map and settings.
- R9. Two switches, both on by default, apply on "Got it": Open mac'd at login, and Tell me when space runs low. The second asks macOS for notification permission.
- R10. The bubble stays open until "Got it" or Esc. After that it never appears on its own again.

**Reopening**

- R11. Opening mac'd while it is already running, from Finder, Spotlight or Launchpad, shows the bubble again.

### Acceptance Examples

- AE1. **Covers R1, R10.** Given a fresh install, when the user opens mac'd, the bubble appears. After "Got it", quitting and relaunching shows no bubble.
- AE2. **Covers R11.** Given mac'd is running and the bubble was dismissed, when the user opens mac'd from Applications, the bubble appears again.
- AE3. **Covers R2.** Given mac'd's menu bar item is hidden behind the notch, when the bubble appears, it is centred under the menu bar and explains where mac'd lives.
- AE4. **Covers R9.** Given both switches are on, when the user clicks "Got it", mac'd registers to open at login and macOS asks for notification permission.
- AE5. **Covers R7.** Given Reduce Motion is on, the bubble fades in, nothing drifts or loops, and it fades out on "Got it".

### Scope Boundaries

- A multi-page tour, or asking for folder access or Full Disk Access up front. The Disk Map already asks when it needs to.
- Accounts, analytics, or any network use.
- Rive or any other animation dependency. The scene and texture are built natively.

### Sources / Research

- Coast's motion, measured on coast.app and coast.app/downloaded:
  - Entrances fade in while rising 14px, over 520ms on `cubic-bezier(0.215, 0.61, 0.355, 1)`, staggered 80ms apart starting at 100ms.
  - Small pop-ins rise 8px and scale from 0.98 to 1.
  - Hover and press transitions take 200–220ms on the same curve.
  - Motion waits for fonts to load.
  - Illustrations are live Rive scenes.
- Existing code to reuse: `Macd/DiskMap/UI/Palette.swift` (kind colours, amber, canvas), `AppModel.setLowSpaceAlerts` (requests notification permission), `LaunchAtLogin` (login item), `AppSettings` (persisted flags).

---

## Planning Contract

### Key Technical Decisions

- KTD1. **One borderless `NSPanel` hosts the whole moment.** Its frame spans from mac'd's menu bar item down past the bubble's shadow. It floats above the menu bar, so the halo, the bubble with its tip, the fold-back and the glow are one SwiftUI view in one window. It can become key (for Esc and Return) and does not hide when the app deactivates (R10). Covers R2, R3, R6, R10.
- KTD2. **Locate the item by its status bar window.** That's the `NSStatusBarWindow` among the app's windows. A window that is missing, off-screen or not visible counts as hidden, which triggers R2's centred fallback. Placement is a pure function of the item frame, the screen frame and the bubble size. It clamps the bubble on-screen and slides the tip to keep pointing at the item. Covers R2.
- KTD3. **Motion uses Coast's numbers, on SwiftUI's `timingCurve(0.215, 0.61, 0.355, 1)`.**
  - The halo pulses twice, 900ms each.
  - The bubble eases down from 10pt above and 0.96 scale over 520ms, starting at 300ms.
  - Contents rise 8pt in 420ms each, 80ms apart.
  - The fold-back is a 280ms ease-in to 0.2 scale, followed by a 700ms glow.
  - The breathing treemap and the 7.2-second scene are both clocked by a `TimelineView`, so they stop when the panel closes.
  - Reduce Motion swaps all of it for a 200ms fade.

  Covers R3–R7. (session-settled: user-directed — chosen over a calmer cut: "more alive", modelled on coast.app.)
- KTD4. **The live scene is drawn natively from mac'd's own pieces.** It uses the real menu bar text (`MenuBarText.compose` on the current snapshot), `Palette` colours, and the amber hatch, with no Rive. Covers R5.
- KTD5. **Dismissal applies the switches, whether by "Got it" or Esc.**
  - Open at login goes through `LaunchAtLogin`.
  - Low-space alerts go through `AppModel.setLowSpaceAlerts`, which already asks for notification permission.
  - Dismissal also sets a new `AppSettings.hasSeenWelcome` flag.

  Esc applies the switches too, because otherwise a fresh install would keep alerts that can never fire. Covers R9, R10.
- KTD6. **Re-opening arrives through an app delegate.** `applicationShouldHandleReopen` posts a notification that `AppModel` observes and turns into showing the bubble. Activation events are not used, because clicking the menu bar item also activates the app. Covers R11.

### High-Level Technical Design

```mermaid
stateDiagram-v2
  [*] --> Hidden
  Hidden --> Entering: first launch (not hasSeenWelcome) or reopen
  Entering --> Open: halo pulses, bubble eases down, contents stagger
  Open --> Open: treemap breathes, scene loops (7.2 s)
  Open --> Folding: Got it, Return or Esc (applies switches, sets hasSeenWelcome)
  Folding --> Glow: 280 ms fold into the menu bar item
  Glow --> Hidden: 700 ms glow, panel closes
```

---

## Implementation Units

### U1. First-launch flag and placement

**Goal:** mac'd knows whether to welcome the user and where the bubble goes.

**Requirements:** R1, R2, R10. KTD2, KTD5.

**Dependencies:** None.

**Files:**
- Modify: `Macd/App/AppSettings.swift` (`hasSeenWelcome`)
- Create: `Macd/Welcome/WelcomePlacement.swift`
- Test: `MacdTests/AppSettingsTests.swift`, `MacdTests/WelcomePlacementTests.swift`

**Approach:**
1. Add `hasSeenWelcome` the same way as the existing persisted flags, defaulting to false.
2. Write placement as a pure value. It takes the item frame (or nil), the screen frame and the bubble size, and returns the panel frame, the tip's x within the bubble, the halo rect within the panel, and whether it fell back.

**Patterns to follow:** `AppSettings` keys and `didSet` persistence. `MenuBarText` for pure, tested UI logic.

**Test scenarios:**
- A fresh install has `hasSeenWelcome` false. It persists as true across `AppSettings` instances.
- With the item in the middle of the menu bar, the bubble's tip sits under the item's centre and the bubble hangs below the menu bar.
- With the item near the screen's right edge, the bubble is clamped inside the screen and the tip slides right to keep pointing at the item.
- Covers AE3. With no item frame, the result falls back: the bubble is centred under the menu bar, with no tip and no halo.
- With an item frame that is off this screen, the result falls back the same way.

**Verification:** The placement and settings tests pass.

---

### U2. The bubble and its motion

**Goal:** The animated bubble itself, as specified.

**Requirements:** R2–R9. KTD1, KTD3, KTD4.

**Dependencies:** U1.

**Files:**
- Create: `Macd/Welcome/WelcomeView.swift`

**Approach:**
1. Build the halo and glow at the item rect, and the dark bubble (`Palette.background`) with an upward tip.
2. Add the breathing treemap: kind colours at about 13% opacity behind the top, masked to fade out.
3. Add the 7.2-second scene: the mini menu bar with the real readings, a cursor click, the panel, Free Up Space, and a sized preview with hatched bars.
4. Add the title, body, the two switches and an amber "Got it" button. Return triggers it and Esc cancels.
5. Choreograph the phases per KTD3, branching on Reduce Motion.
6. Mark the scene and the treemap hidden from VoiceOver. In the fallback, the copy says how to find mac'd.

**Patterns to follow:** `Macd/DiskMap/UI/Palette.swift` (colours and amber), the treemap hatch in `scripts/generate-art.swift`, and `Toggle`/`Form` styling in `Macd/UI/SettingsView.swift`.

**Test expectation:** none for the view itself. Its logic lives in U1 and U3, and the motion is verified visually in U4.

**Verification:** A screenshot of the open bubble matches the prototype's layout and copy.

---

### U3. Show, dismiss, apply, reopen

**Goal:** The bubble appears at the right moments and dismissal does what R9 and R10 promise.

**Requirements:** R1, R9, R10, R11. KTD1, KTD2, KTD5, KTD6.

**Dependencies:** U1, U2.

**Files:**
- Create: `Macd/Welcome/WelcomeBubble.swift` (panel controller)
- Modify: `Macd/App/AppModel.swift` (own the controller, show on first launch, observe reopen)
- Modify: `Macd/App/MacdApp.swift` (app delegate adaptor for reopen)

**Approach:**
1. Have the controller find the status bar window, compute placement, and present the panel with the app activated.
2. On dismiss, play the fold and glow, close the panel, and apply the switches and the flag.
3. Have `AppModel` show the bubble shortly after launch when `hasSeenWelcome` is false, and never under tests (the existing `isRunningTests` guard). It also shows it on the reopen notification.
4. Showing while the bubble is already open does nothing.

**Patterns to follow:** The `AppModel` wiring of `notifications` and `metrics`, `AppModel.setLowSpaceAlerts`, `LaunchAtLogin`, and `MenuBarLabel`'s `NSApp.activate()` before opening windows.

**Test scenarios:**
- Covers AE1. The flag is true after dismissal. A new `AppModel` with that flag set does not schedule the bubble. This is checked through `AppSettings` in U1's tests, because the controller is AppKit-bound.
- Integration (manual): with the flag cleared, launching the Debug app shows the bubble pointing at the readings.
- Covers AE2 (manual): with mac'd running, opening it again from Finder shows the bubble.
- Covers AE4 (manual): "Got it" with both switches on registers the login item and shows macOS's notification prompt.
- Covers AE5 (manual): with Reduce Motion on, the bubble only fades.

**Verification:** The manual checks above pass on this Mac, and the app's test suite stays green.

---

### U4. Verify on device and release 0.1.1

**Goal:** Prove the moment on a real Mac, then ship it.

**Requirements:** All. This is the user's "test, then release and push".

**Dependencies:** U1, U2, U3.

**Files:**
- Modify: `project.yml` (`CFBundleShortVersionString` 0.1.1, `CFBundleVersion` 2)

**Approach:**
1. Build, run the tests, clear the flag, launch, and screenshot the bubble at rest, with the user's OK.
2. Commit after the review, then push `main`.
3. Run `scripts/release.sh`. 0.1.1 is also the first real 0.1.0 → 0.1.1 Sparkle update.

**Test expectation:** none beyond U1–U3. This unit is packaging.

**Verification:** v0.1.1 is published, notarized, and listed in the live feed with build 2.

---

## Verification Contract

| Gate | Check | Applies to |
|---|---|---|
| Unit tests | `xcodebuild test -project Macd.xcodeproj -scheme Macd` passes, including the new placement and settings tests | U1, U3 |
| Clean build | Debug build with no new warnings | U2, U3 |
| Visual | Fresh-launch run of the Debug app, with the bubble screenshotted at rest, with the user's OK | U2, U3 (AE1) |
| Release | `scripts/release.sh` publishes v0.1.1, notarized, with build 2 in the feed | U4 |

---

## Definition of Done

- Every unit's Verification is met, and the Verification Contract gates pass.
- The bubble shows on first launch and on re-open, points at the readings, and folds back on "Got it".
- No prototype HTML, scratch screenshots, or abandoned animation code are left in the diff.
- v0.1.1 is released and `main` is pushed.

---

## Risks & Dependencies

| Risk | Mitigation |
|---|---|
| The `NSStatusBarWindow` lookup isn't public API and could change | It is used only to place the bubble. A failed lookup falls back to the centred bubble (R2) rather than breaking. |
| SwiftUI's `MenuBarExtra` creates its status item after launch | Show the bubble after a short delay, and retry the lookup once before falling back. |
| A panel above the menu bar takes clicks meant for other menu bar items | The panel covers only the item's rect and the bubble, and closes on dismissal. |
