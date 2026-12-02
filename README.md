# app_brand_kit

A single Flutter package to manage your **App Icon**, **App Name**, and **Package Name** across **Android, iOS, Web, macOS, Windows, and Linux**.

It gives you two things in one package:
1. **Build-Time Setup (CLI + Python)**: Set your app name, package name, and app icon for all platforms together or separately for each platform.
2. **Offline Runtime Switching (`onTap`)**: Let users switch the app icon (and app name on Android) offline inside the app on button tap.

---

## Supported Platforms

| Platform | Build-Time Icon / Name / ID | Runtime Icon Switch (`onTap` / `initialize`) | What Changes at Runtime |
| :--- | :---: | :---: | :--- |
| **Android** | Yes (Standard + `66dp` Adaptive) | Yes (`<activity-alias>`) | Launcher icon & label (applied on task close, or immediately with `restart: true`) |
| **iOS** | Yes (Opaque PNGs, App Store safe) | Yes (`setAlternateIconName`) | Home screen, Spotlight, App Switcher (shows Apple alert) |
| **Web** | Yes (Favicon + `80%` Maskable PWA) | Yes (Tab Favicon) | Browser tab `<link rel="icon">` (installed PWA icons are cached by OS) |
| **macOS** | Yes | Yes (`NSApp.applicationIconImage`) | Dock & `Cmd+Tab` icon (Finder/Launchpad bundle icon is code-signed) |
| **Windows** | Yes (`.ico`) | Yes (`WM_SETICON`) | Window titlebar, `Alt+Tab`, unpinned taskbar (pinned `.lnk` caches `.exe` icon) |
| **Linux** | Yes (Name, `APPLICATION_ID`, PNGs) | Conditional (`GTK3`) | Window/taskbar on X11 & supported Wayland compositors (`xdg-toplevel-icon-v1`) |

---

## 1. Install

Add `app_brand_kit` to your Flutter app's `pubspec.yaml`:

```yaml
dependencies:
  app_brand_kit:
    path: ../app_brand_kit
```

Then run:

```bash
flutter pub get
```

---

## 2. Configure in `pubspec.yaml`

### Option A: Same App Name, Package Name & Icon for All Platforms
Set them once at the top level. Every enabled platform will use these values:

```yaml
app_brand_kit:
  app_name: "My App"
  package_name: "com.example.myapp"
  app_icon: "assets/icons/default.png"
```

### Option B: Different Settings for Separate Platforms
Keep global defaults, and override `app_name`, `package_name`, or `app_icon` for any platform under `platforms:`:

```yaml
app_brand_kit:
  # Global defaults (used when a platform does not override them)
  app_name: "My App"
  package_name: "com.example.myapp"
  app_icon: "assets/icons/default.png"

  # Optional: extra icons bundled for offline runtime switching (Android & iOS)
  alternate_icons:
    festive:
      icon: "assets/icons/festive.png"
      label: "My App Festive"   # Shown on Android launcher
    dark:
      icon: "assets/icons/dark.png"
      label: "My App Dark"

  # Per-platform settings and overrides
  platforms:
    android:
      enabled: true
      app_name: "My App Android"
      package_name: "com.example.myapp.android"
      app_icon: "assets/icons/android_icon.png"
      adaptive_background: "#FFFFFF"
      # Optional Android 13-16+ adaptive & themed icon controls:
      # adaptive_foreground: "assets/icons/android_logo_transparent.png"
      # adaptive_foreground_scale: 0.62   # Fits 66dp safe zone (use 1.0 if already padded)
      # monochrome_icon: "assets/icons/android_monochrome.png"
    ios:
      enabled: true
      app_name: "My App iOS"
      package_name: "com.example.myapp.ios"
      app_icon: "assets/icons/ios_icon.png"
      ios_background_color: "#FFFFFF"   # Removes transparency (prevents App Store error 90717)
      launch_image: false               # Set true to also update iOS LaunchImage
    web:
      enabled: true
      app_name: "My Web App"
      # maskable_background: "#FFFFFF"  # Opaque background for 80% safe-zone maskable PWA icons
    macos:
      enabled: true
      app_name: "My Mac App"
      package_name: "com.example.myapp.macos"
    windows:
      enabled: false
      app_name: "My Windows App"
    linux:
      enabled: false
      app_name: "My Linux App"
```

---

## 3. How to Run Commands

Open your terminal inside your **Flutter app root folder** (where your app's `pubspec.yaml` is):

### A. Change Everything for All Enabled Platforms
```bash
dart run app_brand_kit
```

### B. Change Only App Name
```bash
# Using app_name from pubspec.yaml:
dart run app_brand_kit name
dart run app_brand_kit name --platform all
dart run app_brand_kit name --platform android,ios

# Or pass the new app name directly in the terminal:
dart run app_brand_kit name "My App" --platform all
dart run app_brand_kit name "My iOS App" --platform ios
```

### C. Change Only App Icon
```bash
# Using app_icon from pubspec.yaml:
dart run app_brand_kit icon
dart run app_brand_kit icon --platform ios
dart run app_brand_kit icon --platform android,macos

# Or pass the icon path directly in the terminal:
dart run app_brand_kit icon assets/icons/new_icon.png --platform ios,web
dart run app_brand_kit assets/icons/new_icon.png --platform android,macos
```

### D. Change Only Package Name / Bundle ID
```bash
# Using package_name from pubspec.yaml:
dart run app_brand_kit package
dart run app_brand_kit package --platform android
dart run app_brand_kit package --platform ios

# Or pass the package name / bundle ID directly in the terminal:
dart run app_brand_kit package com.example.expo --platform ios
dart run app_brand_kit com.example.expo --platform ios
```

### E. Two Ways to Apply Changes
1. **Using `pubspec.yaml`:** Put `app_name`, `package_name`, or `app_icon` under `app_brand_kit:` (globally or per platform under `platforms:`), then run `dart run app_brand_kit [name|icon|package] --platform ...`.
2. **Directly in Terminal:** Pass the value right in the command (even without an `app_brand_kit:` block in `pubspec.yaml`). For example:
   - `dart run app_brand_kit com.example.expo --platform ios` (package name)
   - `dart run app_brand_kit name "My App" --platform all` (app name)
   - `dart run app_brand_kit assets/icons/icon_a.png --platform android,macos` (same icon for Android & macOS)
   - `dart run app_brand_kit assets/icons/icon_b.png --platform ios,web` (another icon for iOS & Web)

> **Note:** Install Pillow (`pip install pillow`) so Android `66dp` adaptive safe-zone padding and `<monochrome>` themed icons work on all OSes (on macOS without Pillow, `sips` handles basic resizing and opaque Web maskable padding).

---

## 4. Switch App Icon Offline at Runtime (`onTap`)

All `alternate_icons` are bundled inside your app when you run `dart run app_brand_kit`. Inside your Flutter widget:

```dart
import 'package:app_brand_kit/app_brand_kit.dart';

// Call once in main() before runApp() to restore persisted Web/Desktop icon
await AppBrandKit.initialize();

// Check if supported on this device/platform
final supported = await AppBrandKit.isSupported();

// Inspect granular capabilities (launcher, dock, window, taskbar, favicon, PWA)
final caps = await AppBrandKit.getCapabilities();

// Switch to an alternate icon on button tap (works offline)
await AppBrandKit.setIcon('festive');

// Or get detailed result (status: applied / pending / unchanged / failed / unsupported)
final res = await AppBrandKit.setIconWithResult('festive');

// Or switch automatically (e.g. in initState / after login) only if changed:
await AppBrandKit.setIconIfNeeded('festive');

// Get the currently active alternate icon name (returns null if default)
final currentIcon = await AppBrandKit.getCurrentIcon();

// Restore the default app icon
await AppBrandKit.resetIcon();
```

### Important Notes for Runtime Switching
- **iOS**: Switches instantly offline and shows Apple's standard system alert. Only the icon changes at runtime (Apple does not allow changing the iOS app name at runtime).
- **Android**: Switches both the launcher icon and label offline using `<activity-alias>` in `AndroidManifest.xml`. By default (`restart: false`), the app stays open during pause/resume and applies the icon switch when the task is closed (`onTaskRemoved`).
- **Web**: Updates browser tab `<link rel="icon">` immediately and persists in `localStorage`. Installed PWA home-screen icons are cached at install time by the browser.
- **macOS**: Updates Dock & `Cmd+Tab` icon immediately and restores on launch via `initialize()`. Finder/Launchpad `.app` bundle icons are protected by code signing.
- **Windows / Linux**: Updates window/taskbar icons at runtime (`WM_SETICON` on Windows; GTK3 on Linux X11/Wayland) and restores on launch via `initialize()`.
- **Package Name**: Can only be changed at **build time** (`dart run app_brand_kit package`), not at runtime.
