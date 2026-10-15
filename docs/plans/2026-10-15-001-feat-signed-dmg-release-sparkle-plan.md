---
title: "feat: Signed DMG releases with Sparkle updates, app icon, and download-first README"
type: feat
status: active
date: 2026-10-15
---

# feat: Signed DMG releases with Sparkle updates, app icon, and download-first README

## Summary

Turn mac'd from build-from-source into a downloadable app. A single local command builds a Developer ID–signed, notarized DMG and publishes it to GitHub Releases with a Sparkle update feed. The app gains an icon and a "Check for Updates…" item. The README leads with a download link and says plainly that the app now checks for updates.

---

## Problem Frame

mac'd is already a native menu bar app, and its public repo already has a README, screenshots, and a release script (`scripts/notarize.sh`). Nobody can install it without Xcode, though: no release has been published, the README says "There's no signed release yet", and the app has no icon. The release script signs the DMG with the bare name "Developer ID Application", which matches whichever such certificate the keychain holds. Once there is a second one, that name is ambiguous and the signing fails or uses the wrong team. Once builds are public there is also no way to get fixes to people, which is why Sparkle is now in scope. Sparkle breaks the README's "mac'd makes no network requests" promise, so the privacy copy has to change in the same release.

---

## Requirements

**Signing and notarization**
- R1. Releases are signed with Developer ID team `728M4WMSGG`, notarized, and stapled, and open on another Mac without a Gatekeeper warning.
- R2. The release build can't pick up a different team's certificate.

**App**
- R3. The app has an icon in Finder, the DMG, the Gatekeeper prompt, and low-space notifications.
- R4. Sparkle updates work in the app: a "Check for Updates…" menu item, an automatic-check toggle in Settings, and Sparkle's default permission prompt on the second launch. Every update is EdDSA-signed.

**Release**
- R5. One local command publishes a GitHub Release for the version in `project.yml`, with the DMG, the update feed, and the bundled Mole source attached.
- R6. The feed URL and the DMG download link never change between releases.

**Docs**
- R7. The README leads with a download link and first-launch notes. It adds a Free Up Space screenshot, discloses the update check, and documents the release steps.
- R8. Sparkle's MIT notice ships with the app, and the repo has topics and a homepage link.

---

## Scope Boundaries

- Mac App Store distribution. The sandbox would block the temperature sensors and running Mole (unchanged from the original brainstorm).
- Building or publishing releases in CI. Releases run from the author's Mac.
- A styled DMG background or window layout.
- Sparkle delta updates and system-profile reporting.

### Deferred to Follow-Up Work

- A Homebrew cask that points at the GitHub Release DMG.
- A final Liquid Glass `.icon` authored in Icon Composer, if the first icon is the generator's flat art.

---

## Context & Research

### Relevant Code and Patterns

- `project.yml`: the XcodeGen source of truth. `Macd.xcodeproj` is gitignored and generated. It sets the version (`0.1.0`, build `1`), `ENABLE_HARDENED_RUNTIME: YES`, and `ENABLE_APP_SANDBOX: NO`, and declares the Info.plist keys under `info.properties`.
- `scripts/notarize.sh`: already builds Release with Developer ID, makes the DMG with `hdiutil` and an `/Applications` symlink, then signs, notarizes, staples, and checks it with `spctl`. Its output is a fixed `build/macd.dmg`.
- `scripts/embed-mole.sh`: signs Mole's Mach-O helpers with `EXPANDED_CODE_SIGN_IDENTITY` and hardened runtime during the build. A Developer ID build therefore produces Developer ID–signed helpers.
- `scripts/fetch-mole.sh`: pins Mole by commit and verifies its source-tree hash. It is the model for pinning the Sparkle version.
- `Macd/App/MacdApp.swift`: the `MenuBarExtra` and `Window` scenes. `Macd/UI/PanelView.swift` has a `MenuRow` list (Settings…, Quit). `Macd/UI/SettingsView.swift` has a `Form` with a "General" section that holds "Open at login".
- `Macd/Resources/THIRD_PARTY_NOTICES.md`: the pattern for license notices (Mole, disktree).

### Environment Findings

- The keychain holds `Developer ID Application: Pratyush Singh (728M4WMSGG)`, which is the author's account. It also holds three Apple Development identities, so a bare-name match is fragile.
- `xcodegen`, `create-dmg`, `gh`, and `notarytool` are installed. No notary keychain profile has been verified yet.
- The repo `Deveshb15/macd` is already public, with a description and no releases, tags, topics, or homepage.
- There is no asset catalog. The app ships with the generic icon.

### External References

- Sparkle 2 documentation: SPM integration, `SUFeedURL`/`SUPublicEDKey`, `generate_keys`/`generate_appcast`/`sign_update`, code signing nested helpers for notarization, and gentle reminders for background (`LSUIElement`) apps.
- Skills reviewed for this work. `app-icon-generator` (rshankras/claude-code-apple-skills, MIT) is installed for the icon. `fayazara/macos-app-skills` (`auto-update`, `release`) and `steipete/agent-scripts` (`release-mac-app`) were read as reference only, not installed.

---

## Key Technical Decisions

- **Sign as team `728M4WMSGG`, resolved by team ID.** The script defaults `DEVELOPMENT_TEAM` to `728M4WMSGG` and resolves the one "Developer ID Application" identity whose name ends in `(728M4WMSGG)`. That full identity is used for every `codesign` call. A team ID is public (it's in every signed binary), so a default is safe.
- **Archive and export with the `developer-id` method instead of a plain `build`.** Export re-signs Sparkle's nested helpers (Autoupdate, Updater.app, XPC services) with the app's identity and hardened runtime, which notarization requires. Mole's helpers are already Developer ID–signed by `embed-mole.sh` during the archive build.
- **Sparkle 2 via SPM, declared in `project.yml`.** It uses the standard updater controller, owned by the app scene. The updater does not start when the app is launched as a test host.
- **Sparkle's default permission flow.** Leave `SUEnableAutomaticChecks` unset so Sparkle asks on the second launch. The Settings toggle binds to the updater's own automatic-check setting, with no new `AppSettings` key. System profiling stays off.
- **Opt into gentle reminders.** mac'd is an `LSUIElement` app, and Sparkle warns that scheduled update alerts from background apps go unseen without them.
- **Publish the feed as a release asset.** `SUFeedURL` is `https://github.com/Deveshb15/macd/releases/latest/download/appcast.xml`, which is baked into every shipped build. It needs no commit to `main` per release and no Pages site.
- **The DMG keeps the fixed name `macd.dmg`.** The README links to `releases/latest/download/macd.dmg`. Each appcast item points at its own tag's asset.
- **Single-item appcast, no deltas.** `generate_appcast` runs over a folder that holds only the new DMG, with the download prefix set to that tag's release URL.
- **The EdDSA private key lives in the login keychain** (the `generate_keys` default) and is backed up once to a password manager. Without it no further update can ever be signed.
- **Add a new `scripts/release.sh` that wraps `scripts/notarize.sh`.** `notarize.sh` stays the "make a notarized DMG" step. `release.sh` adds the version and tag checks, the appcast, the Mole source archive, and the GitHub Release.
- **Draft first, then publish.** All assets are uploaded to a draft release, and it is published last. `releases/latest` ignores drafts, so the live feed never points at a half-uploaded release.
- **Attach the pinned Mole source archive to every release.** GPL-3 binary distribution needs the matching source available. Hosting the archive alongside the DMG removes the dependency on upstream keeping the tag up.
- **`project.yml` owns the version.** The author bumps `CFBundleShortVersionString` and `CFBundleVersion` by hand. Sparkle compares `CFBundleVersion`, so it must increase every release, and `release.sh` enforces that (U4).

---

## Open Questions

### Resolved During Planning

- Signing account: team `728M4WMSGG` is the author's own account.
- Where releases run: locally.
- Auto-updates: yes, with Sparkle and its default permission prompt.
- Icon tooling: the `app-icon-generator` skill.

### Deferred to Implementation

- The exact Sparkle 2.x version to pin.
- Whether the icon ships as the generator's flat asset-catalog art or as an Icon Composer `.icon`.
- Whether export re-signs or leaves Mole's helpers alone. Confirm from the notarization log.
- Whether DMG-only stapling is enough for an offline first launch. If not, notarize and staple the app before building the DMG.
- How to test an update before the first release. The fallback is in U6.

---

## High-Level Technical Design

```mermaid
flowchart TB
  A[Bump version in project.yml and commit] --> B[release.sh: clean tree? tag free?]
  B -->|no| X[Stop]
  B -->|yes| C[notarize.sh: archive, export developer-id]
  C --> D[DMG: sign, notarize, staple, spctl]
  D --> E[generate_appcast: EdDSA-sign, single item]
  E --> F[Fetch pinned Mole source archive]
  F --> G[Draft release vX: macd.dmg + appcast.xml + Mole source]
  G --> H[Tag and publish release]
  H --> I[releases/latest/download/appcast.xml]
  I -.->|Sparkle checks| J[Installed mac'd]
  J -.->|downloads, verifies EdDSA + Developer ID| D
```

---

## Implementation Units

### U1. Pin the signing identity and switch to archive and export

**Goal:** `notarize.sh` produces a notarized DMG signed by team `728M4WMSGG` and nothing else.

**Requirements:** R1, R2

**Dependencies:** None

**Files:**
- Modify: `scripts/notarize.sh`
- Create: `scripts/ExportOptions.plist`

**Approach:**
- Default `DEVELOPMENT_TEAM` to `728M4WMSGG`. Resolve the full "Developer ID Application … (TEAM)" identity from the keychain and fail if zero or several match.
- Replace `xcodebuild build` with `archive`, then `-exportArchive` using the `developer-id` method, manual signing, and the team. Keep `-derivedDataPath build/release` so Sparkle's tools land at a predictable path for U4.
- Sign the DMG with the resolved identity, not the bare name.
- Add `spctl --assess --type exec` on the exported app, alongside the existing DMG check.

**Patterns to follow:** The existing `set -euo pipefail` and `: "${VAR:?…}"` guard style in `scripts/notarize.sh`.

**Test scenarios:**
- Happy path: with only the `728M4WMSGG` Developer ID identity present, the script resolves it and the DMG passes `spctl`.
- Error path: when no identity matches the team, the script exits before building and names the team it looked for.
- Error path: when `NOTARY_PROFILE` is unset, the script exits before building.
- Integration: `codesign -dvv` on the app, a Mole Go helper, and the DMG shows the same team and authority.

**Verification:** `build/macd.dmg` is notarized and stapled. `spctl` accepts both the app and the DMG.

---

### U2. App icon

**Goal:** mac'd has an icon wherever macOS shows one.

**Requirements:** R3

**Dependencies:** None

**Files:**
- Create: `Macd/Resources/Assets.xcassets/` (with an `AppIcon` set), or `Macd/Resources/AppIcon.icon`
- Modify: `project.yml`, only if XcodeGen's default `ASSETCATALOG_COMPILER_APPICON_NAME` doesn't apply

**Approach:**
- Run the `app-icon-generator` skill against mac'd's existing palette in `Macd/UI/Theme.swift`. The art is a full square with no baked-in lighting or rounded corners, with light, dark, and tinted variants where the format supports them.
- The menu bar label is unchanged. The icon only affects Finder, the Dock while windows are open, notifications, and dialogs.

**Patterns to follow:** The colours and tone in `Macd/UI/Theme.swift`.

**Test expectation:** none, because this is an asset-only change.

**Verification:** The built app shows the icon in Finder and Get Info, in the DMG window, and on a low-space notification.

---

### U3. Sparkle integration

**Goal:** Installed copies can find, verify, and install new releases.

**Requirements:** R4, R6

**Dependencies:** U1, because export must handle Sparkle's nested code before the first notarized build that includes Sparkle.

**Files:**
- Modify: `project.yml` (Sparkle package and dependency, plus `SUFeedURL` and `SUPublicEDKey` in `info.properties`)
- Modify: `Macd/App/MacdApp.swift` (own the updater controller)
- Modify: `Macd/UI/PanelView.swift` ("Check for Updates…" row above Settings…)
- Modify: `Macd/UI/SettingsView.swift` ("Check for updates automatically" in General)
- Test: `MacdTests/UpdaterTests.swift`

**Approach:**
- One-time manual setup: build once so Sparkle's tools resolve, run `generate_keys`, put the public key in `project.yml`, and export a backup of the private key.
- Don't start the updater when the process is an XCTest host. Otherwise every test run counts as a launch, and the second one shows Sparkle's permission prompt.
- The menu row activates the app before checking, so Sparkle's window comes to the front from the menu bar panel.
- Adopt gentle reminders through the user-driver delegate.

**Execution note:** Do the one-time key generation before the first build that includes Sparkle is notarized. Every update must verify against the public key in that build.

**Patterns to follow:** `MenuRow` usage in `Macd/UI/PanelView.swift`, and the Toggle-plus-`Binding` style in `Macd/UI/SettingsView.swift`.

**Test scenarios:**
- Happy path: the shipped Info.plist has an `https` `SUFeedURL` that ends in `appcast.xml`, and a non-empty `SUPublicEDKey`.
- Edge case: under the test host, the updater has not been started.
- Integration (manual): on the second launch of a fresh install, Sparkle asks whether to check automatically, and the Settings toggle reflects the answer.
- Integration (manual): "Check for Updates…" from the panel opens Sparkle's window in front and reports "up to date" against the live feed.

**Verification:** The app builds and tests pass without Sparkle UI appearing. A manual check against the published feed reports the current version as up to date.

---

### U4. One-command release

**Goal:** `scripts/release.sh` takes a clean, bumped tree to a published GitHub Release.

**Requirements:** R5, R6

**Dependencies:** U1, U3

**Files:**
- Create: `scripts/release.sh`

**Approach:**
- Read the version from `project.yml`. Refuse a dirty tree or an existing `v<version>` tag. When a latest release exists, also refuse a `CFBundleVersion` that isn't higher than the one in its appcast.
- Run `scripts/notarize.sh`.
- Copy `macd.dmg` into a fresh staging folder. Run Sparkle's `generate_appcast` from `build/release/SourcePackages/artifacts/` with the download prefix `https://github.com/Deveshb15/macd/releases/download/v<version>/`.
- Download the Mole source archive at `MOLE_COMMIT` from `scripts/fetch-mole.sh`. Read the commit from that script rather than duplicating it.
- Create a draft release `v<version>` with `macd.dmg`, `appcast.xml`, and the Mole archive, then publish it. `gh release create` tags the current commit.

**Patterns to follow:** `scripts/fetch-mole.sh` for the temp-dir and `trap` cleanup and checksum discipline.

**Test scenarios:**
- Error path: a dirty working tree stops the script before any build.
- Error path: an existing `v<version>` tag stops the script before any build.
- Error path: a `CFBundleVersion` not above the live appcast's stops the script.
- Happy path: after a run, `releases/latest/download/appcast.xml` names the new version, and its enclosure URL downloads a DMG whose EdDSA signature verifies.
- Integration: a failure after the draft is created leaves a draft and no published release, and the live feed is unchanged.

**Verification:** The release page shows all three assets, and the feed URL and DMG URL both resolve to the new version.

---

### U5. README, notices, and repo metadata

**Goal:** Someone landing on the repo can download, install, and understand what the app sends over the network.

**Requirements:** R7, R8

**Dependencies:** U3, because the privacy copy describes the real update behavior. The final download link goes live with U6.

**Files:**
- Modify: `README.md`
- Modify: `Macd/Resources/THIRD_PARTY_NOTICES.md` (Sparkle, MIT)
- Create: `assets/free-up-space.png` (captured by the author from the running app)

**Approach:**
- Install leads with the `releases/latest/download/macd.dmg` link and a drag-to-Applications step. First-launch notes say there is no Dock icon (look in the menu bar), that folder-access prompts appear on the first scan, and that Full Disk Access is optional.
- Rewrite the privacy section. The one network request is the Sparkle update check to GitHub, Sparkle asks before checking automatically, it can be turned off in Settings, and no system profile is sent. Everything else stays local.
- Move build-from-source under Develop. Replace Release with the one-time setup (notary profile, Sparkle keys and backup) and the per-release steps (bump, commit, `scripts/release.sh`).
- Add Sparkle to the Third-party software list.
- Set repo topics and the homepage link with `gh repo edit` when releasing, after approval.

**Test expectation:** none, because this is docs and metadata only.

**Verification:** Every README link resolves after U6. The privacy section matches the shipped Sparkle behavior.

---

### U6. First release and clean-machine check

**Goal:** Ship `0.1.0` and prove the full install and update path before pointing anyone at it.

**Requirements:** R1, R3, R4, R5, R6

**Dependencies:** U1, U2, U3, U4, U5

**Files:** None (operational)

**Approach:**
- Release `0.1.0` with `scripts/release.sh`.
- Download the DMG in a fresh macOS user account, so it is quarantined. Check that it opens without a warning, the icon shows, a Free Up Space preview runs Mole, and the Disk Map scans. Mole running from the notarized bundle was an unverified assumption in the original brainstorm.
- Repeat the first launch with networking off to settle the stapling question.
- Before announcing, bump to `0.1.1` and release it. Confirm the installed `0.1.0` finds, verifies, and installs it through "Check for Updates…". A broken updater in the first public build would strand every user on it.

**Test scenarios:**
- Integration: a quarantined DMG download opens with no Gatekeeper warning on a Mac or account that has never built the app.
- Integration: an offline first launch succeeds. If it fails, pull app-level stapling into U1.
- Integration: `0.1.0` updates to `0.1.1` in-app and relaunches as `0.1.1`.

**Verification:** `0.1.1` is the latest release, installed copies report it as up to date, and the README download link serves it.

---

## System-Wide Impact

- **Privacy promise:** The app's first network access ships alongside the README rewrite, never before it.
- **Test runs:** The test target launches the app as host, so starting Sparkle has to be guarded (U3).
- **Shipped builds are permanent:** The feed URL and public key in `0.1.0` constrain every future release. Both are fixed by decisions above and tested in U6.
- **Unchanged:** Mole vendoring, disk-map behavior, settings storage, and the menu bar label.

---

## Risks & Dependencies

| Risk | Mitigation |
|---|---|
| Notarization rejects Sparkle's nested helpers | Archive and export with the `developer-id` method (U1). Fall back to Sparkle's documented manual re-sign of each helper. |
| Losing the EdDSA private key blocks every future update | Back it up once to a password manager when generating it (U3). |
| The first build's updater doesn't work, stranding users | Release `0.1.1` and update to it before announcing (U6). |
| Sparkle alerts from a menu bar app go unseen | Gentle reminders, plus activating the app on a manual check (U3). |
| DMG-only stapling fails offline | Test offline in U6. If it fails, staple the app before making the DMG. |
| Notary credentials missing on the release machine | One-time `notarytool store-credentials` step, documented in the README (U5). `notarize.sh` already fails fast without the profile. |

**Manual prerequisites (author only):** a notary keychain profile, Sparkle key generation and backup, the Free Up Space screenshot, and approval to publish releases and edit repo metadata.

---

## Sources & References

- Prior distribution intent: `docs/brainstorms/2026-09-24-macd-menu-bar-requirements.md` (notarized download, Mole-in-bundle assumption) and the signing unit in `docs/plans/2026-09-24-001-feat-macd-menu-bar-app-plan.md`.
- Sparkle documentation: https://sparkle-project.org/documentation/
- Installed skill: `app-icon-generator` from https://github.com/rshankras/claude-code-apple-skills
- Reference skills: https://github.com/fayazara/macos-app-skills and https://github.com/steipete/agent-scripts (`release-mac-app`)
