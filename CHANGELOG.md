# Changelog

## 1.0.0

- **Cross-Platform Runtime Icon Engine**:
  - Added federated `AppBrandKitPlatform` interface, `BrandCapabilities`, `BrandSwitchResult`, `BrandCapabilitySupport`, and `BrandSwitchStatus`.
  - Added `AppBrandKit.initialize()`, `AppBrandKit.getCapabilities()`, `AppBrandKit.setIconWithResult()`, `AppBrandKit.resetIconWithResult()`, and `AppBrandKit.setIconIfNeeded()`.
  - Added concurrency serialization and graceful `MissingPluginException` handling.
- **Platform Implementations**:
  - **Android**: `<activity-alias>` + `PackageManager`, `AppBrandKitTaskService` deferred switch on task removal (`restart: false`) and `AlarmManager` relaunch (`restart: true`), plus `66dp` adaptive icon safe-zone padding and `<monochrome>` support.
  - **iOS**: `UIApplication.shared.setAlternateIconName` with `Assets.xcassets/<name>.appiconset` and `ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES`.
  - **Web**: `package:web` DOM favicon switching (`<link rel="icon">`) with `HEAD`/`GET` asset validation, cache-busting, and `localStorage` persistence.
  - **macOS**: `NSApplication.shared.applicationIconImage` Dock & `Cmd+Tab` switching with `UserDefaults` persistence and `AlternateIcons` bundle registration.
  - **Windows**: Win32 `WM_SETICON` (`ICON_SMALL` + `ICON_BIG`) with multi-resolution `.ico` loading, safe `DestroyIcon` cleanup, and `%LOCALAPPDATA%` persistence.
  - **Linux**: GTK3 `gtk_window_set_icon_from_file` with X11 vs Wayland detection and XDG config persistence.
- **CLI & Generator (`scripts/brand_generator.py`)**:
  - Extended `brand_generator.py` to bundle runtime alternate icons for all 6 platforms (`android`, `ios`, `web`, `macos`, `windows`, `linux`).
  - Added inline CLI overrides (`dart run app_brand_kit com.example.expo --platform ios`).
- **Example & Tests**:
  - Added 6-platform `example/` app and unit/widget tests in `test/`.
