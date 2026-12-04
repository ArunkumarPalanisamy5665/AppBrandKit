# AppBrandKit — Runtime Verification Report (Web, macOS, Windows, Linux)

**Date:** 2026-12-04  
**Host Environment:** macOS 26.6 (`darwin-arm64`), Xcode, Flutter SDK, Dart SDK `>=3.3.0 <4.0.0`

---

## 1. Strict Platform Protection (Android & iOS)

- **Status:** **Passed**
- No files inside `android/`, `ios/`, `example/android/`, or `example/ios/` were modified.
- `git diff -- android/ ios/ example/android/ example/ios/` returned empty (exit code `0`).
- Shared `MethodChannelAppBrandKit` behavior for Android and iOS was preserved untouched.

---

## 2. Platform Capability & Verification Matrix

| Platform | Implementation & Compilation | Mocked Unit Tests | Native Integration Tests | Visual / Browser Verification | Overall Runtime Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Web** | **Passed** (`flutter build web`, `flutter build web --wasm`) | **Passed** (`flutter test`: 10/10) | **Not Tested** (no headless browser driver) | **Blocked** (Chrome absent; Safari `safaridriver` requires enabling "Allow remote automation") | **Passed** (build/Wasm) / **Blocked** (live browser) |
| **macOS** | **Passed** (`flutter build macos --debug`) | **Passed** (`flutter test`: 10/10) | **Passed** (`xcodebuild test` `RunnerTests.testMacosCapabilitiesAndLifecycle`) | **Blocked** (`screencapture` denied without Screen Recording TCC permission) | **Passed** (native AppKit + persistence + relaunch) |
| **Windows** | **Not Tested** (Windows host unavailable; CI configured) | **Passed** (`MethodChannel` contract) | **Not Tested** (Windows host unavailable) | **Not Tested** | **Not Tested** |
| **Linux** | **Not Tested** (Linux host unavailable; CI configured) | **Passed** (`MethodChannel` contract) | **Not Tested** (Linux host unavailable) | **Not Tested** | **Not Tested** |

---

## 3. Detailed Platform Findings

### A. Web (`lib/src/app_brand_kit_web.dart`)
- **Icon Scope:** Updates browser tab `<link rel*="icon">` via DOM; installed PWA home-screen icons are cached from `manifest.json` at install time (`installedPwaIcon: unsupported`).
- **Fixes Applied:**
  1. Added `_domMatches(expectedAssetPath)` alongside `_hasAppliedInSession` so duplicate `setIconResult` requests do not falsely return `unchanged` if `<link rel*="icon">` was externally modified or removed.
  2. Replaced `node is web.HTMLLinkElement` with `node != null && node.nodeName.toUpperCase() == 'LINK'` so both `flutter build web` and `flutter build web --wasm` compile cleanly under `sdk: ">=3.3.0 <4.0.0"`.
- **Verification:**
  - `flutter build web --wasm`: **Passed** (exit `0`).
  - Live browser execution: **Blocked** — Google Chrome is not installed; `safaridriver` returned `"You must enable 'Allow remote automation' in the Developer section of Safari Settings"`.
  - **Manual Web Verification Steps:**
    1. Run `cd example && flutter run -d chrome` (or enable Safari Develop > Allow Remote Automation).
    2. Click `Pizza` -> verify tab favicon updates without reload, `Status: applied`, `OS Verified: true`.
    3. Click `Pizza` again -> verify `Status: unchanged`.
    4. Click `Test Invalid` -> verify `Status: failed`, `Persisted: pizza`.
    5. Refresh / close and reopen browser -> verify `pizza` is restored on launch.
    6. Click `Reset` -> verify `favicon.png` restored and `localStorage` key cleared.

### B. macOS (`macos/Classes/AppBrandKitPlugin.swift`)
- **Icon Scope:** Updates Dock and `Cmd+Tab` switcher via `NSApplication.shared.applicationIconImage`. Finder and Launchpad `.app` bundle icons remain protected by code signing and App Sandbox (`launcherIcon: unsupported`).
- **Root Causes Discovered & Fixed:**
  1. **Example App Bundling (`example/macos/Runner.xcodeproj/project.pbxproj`):** `AlternateIcons` was in `RunnerTests`'s `PBXResourcesBuildPhase` instead of `Runner`'s `PBXResourcesBuildPhase`; moved to `Runner` so `Contents/Resources/AlternateIcons/` is bundled.
  2. **AppKit Snapshot Comparison (`AppBrandKitPlugin.swift`):** Assigning `NSApplication.shared.applicationIconImage = image` causes AppKit to wrap/copy it into an `NSCGImageSnapshotRep` (and setting `nil` returns the default `AppIcon` snapshot rather than `nil`). Updated `AppBrandKitPlugin` to track `appliedInSession` and `lastAppliedTiffData` (`NSApplication.shared.applicationIconImage?.tiffRepresentation`) so external resets are detected and duplicate `unchanged` detection is accurate.
  3. **Main-Thread Sync:** `setOnMain` executes directly when `Thread.isMainThread` is true (standard Flutter `MethodChannel` path), avoiding `DispatchQueue.main.sync` deadlocks.
  4. **Structured Errors:** `setIconWithResult` returns structured `failed` maps preserving `persistedIcon`.
- **Native Integration Test (`RunnerTests.testMacosCapabilitiesAndLifecycle`):** **Passed** (exit `0`, `0.261s`) verifying:
  - `getCapabilities`, first-launch `initialize` (`unchanged`).
  - `pizza` switch (`applied`, `osVerified: true`, live `applicationIconImage?.tiffRepresentation != defaultIconTiff`).
  - Duplicate `pizza` (`unchanged`), followed by external `NSApplication.shared.applicationIconImage = nil` -> re-applies (`applied`).
  - Invalid icon (`failed`, `persistedIcon: "pizza"`, live icon unchanged).
  - Rapid consecutive `burger` -> `pancake` (`applied`, `tiffRepresentation` differs from both `default` and `pizza`).
  - Simulated termination & relaunch (new `AppBrandKitPlugin()` instance `initialize()` restores `pancake`).
  - Corrupted persisted `UserDefaults` (`failed`, `osVerified: false`) and recovery (`burger` -> `applied`).
  - Reset (`iconName: NSNull()` -> `applied`, `persistedIcon` cleared, `tiffRepresentation == defaultIconTiff`).
- **Visual Capture:** `screencapture` **Blocked** (Screen Recording permission not granted to headless terminal session).

### C. Windows (`windows/app_brand_kit_plugin.cpp`)
- **Icon Scope:** Updates Win32 window titlebar, `Alt+Tab`, and unpinned taskbar icon via `WM_SETICON` (`ICON_SMALL` and `ICON_BIG`), destroying owned `HICON` handles after `SendMessageW`. Pinned taskbar shortcuts and `.exe` icons are not modified (`taskbarIcon: conditional`, `shortcutIcon: conditional`).
- **Fixes Applied:**
  1. Unicode/space-safe `GetStateFilePath()` using `std::wstring` (`stem().wstring()` + `L".txt"`).
  2. `IsValidIconName()` rejecting `/`, `\`, `..` and trimming `\r`/`\n`/spaces in `ReadPersistedIcon()`.
  3. Session tracking (`applied_in_session_`, `active_in_session_`) so duplicate `unchanged` only triggers after in-session application.
  4. Structured `failed` response preserving `persistedIcon` on `setIconWithResult`.
- **Verification:** **Passed** (mocked `MethodChannel` tests); **Not Tested** on native Windows host (CI configured in `.github/workflows/ci.yml`).

### D. Linux (`linux/app_brand_kit_plugin.cc`)
- **Icon Scope:** Uses `gtk_window_set_icon_from_file`. X11 updates `_NET_WM_ICON` (`windowIcon: supported`, `taskbarIcon: supported`); Wayland is `conditional` (GNOME/Wayland often ignores runtime window icons unless `xdg-toplevel-icon-v1` is supported). Installed `.desktop` launcher icons are not modified.
- **Fixes Applied:**
  1. `IsValidIconName()` rejecting `/` and `..`, plus trimming `\r`/`\n`/spaces in `ReadPersistedIcon()`.
  2. Persistence uses `g_get_user_config_dir()` (respecting `XDG_CONFIG_HOME` with `~/.config` fallback).
  3. Session tracking (`applied_in_session`, `active_in_session`, freed in `dispose`) and structured `failed` response preserving `persistedIcon`.
- **Verification:** **Passed** (mocked `MethodChannel` tests); **Not Tested** on native Linux host (CI configured in `.github/workflows/ci.yml`).

---

## 4. CI Workflow (`.github/workflows/ci.yml`)

Updated `.github/workflows/ci.yml` with:
- `min_supported_sdk` job targeting Flutter `3.19.0` (`dart analyze` + `flutter test`).
- `build_web` running both `flutter build web --release` and `flutter build web --wasm`.
- `build_macos` running `flutter build macos --debug`, `xcodebuild test` (`RunnerTests`), and `flutter build macos --release`.
- `build_windows` and `build_linux` jobs.
*(Note: CI workflow was configured, not remotely executed via GitHub Actions.)*

---

## 5. Commands & Exit Codes

| Command | Result | Exit Code |
| :--- | :--- | :---: |
| `dart analyze` | **Passed** (0 issues) | `0` |
| `flutter test` | **Passed** (10/10 tests) | `0` |
| `cd example && flutter analyze` | **Passed** (0 issues) | `0` |
| `cd example && flutter test` | **Passed** (1/1 widget test) | `0` |
| `cd example && flutter build web --wasm` | **Passed** | `0` |
| `cd example && flutter build macos --debug` | **Passed** | `0` |
| `xcodebuild test ... -only-testing:RunnerTests/RunnerTests/testMacosCapabilitiesAndLifecycle` | **Passed** (`0.261s`) | `0` |
| `git diff -- android/ ios/ example/android/ example/ios/` | **Passed** (empty) | `0` |
