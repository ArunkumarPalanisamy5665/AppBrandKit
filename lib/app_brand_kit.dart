import 'dart:async';

import 'package:flutter/services.dart';

import 'src/app_brand_kit_platform_interface.dart';
import 'src/brand_models.dart';

export 'src/app_brand_kit_platform_interface.dart';
export 'src/brand_models.dart';

/// Runtime API for offline app icon (and Android launcher label) switching
/// across Android, iOS, Web, macOS, Windows, and Linux.
///
/// Alternate icons must be pre-bundled at build time by running:
/// `dart run app_brand_kit`
class AppBrandKit {
  static Future<void> _queue = Future<void>.value();

  static Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Restores any previously persisted runtime icon on Web and Desktop
  /// platforms. Safe to call on all platforms before `runApp()`.
  static Future<BrandSwitchResult> initialize() {
    return _synchronized(() => AppBrandKitPlatform.instance.initialize());
  }

  /// Checks whether runtime icon switching (launcher, dock, window, or tab
  /// favicon) is supported on the current platform.
  static Future<bool> isSupported() {
    return AppBrandKitPlatform.instance.isSupported();
  }

  /// Returns granular runtime icon capabilities for the active platform.
  static Future<BrandCapabilities> getCapabilities() {
    return AppBrandKitPlatform.instance.getCapabilities();
  }

  /// Switches the system icon to [iconName] defined under
  /// `app_brand_kit.alternate_icons` in `pubspec.yaml`, returning a detailed
  /// [BrandSwitchResult] without throwing on platform failures.
  static Future<BrandSwitchResult> setIconWithResult(
    String? iconName, {
    bool restart = false,
  }) {
    return _synchronized(
      () => AppBrandKitPlatform.instance.setIconResult(
        iconName,
        restart: restart,
      ),
    );
  }

  /// Switches the system icon to [iconName] defined under
  /// `app_brand_kit.alternate_icons` in `pubspec.yaml`.
  ///
  /// Throws a [PlatformException] if the native operation fails.
  /// Pass `null` or call [resetIcon] to restore the default app icon.
  static Future<void> setIcon(String? iconName, {bool restart = false}) async {
    final result = await setIconWithResult(iconName, restart: restart);
    if (result.status == BrandSwitchStatus.failed) {
      throw PlatformException(
        code: 'SET_ICON_FAILED',
        message: result.message ?? 'Failed to switch app icon.',
      );
    }
  }

  /// Restores the default app icon.
  static Future<void> resetIcon({bool restart = false}) =>
      setIcon(null, restart: restart);

  /// Restores the default app icon and returns a detailed [BrandSwitchResult].
  static Future<BrandSwitchResult> resetIconWithResult({bool restart = false}) =>
      setIconWithResult(null, restart: restart);

  /// Returns the currently active alternate icon name, or `null` if default.
  static Future<String?> getCurrentIcon() {
    return AppBrandKitPlatform.instance.getCurrentIcon();
  }

  /// Switches to [iconName] only if supported and not already active.
  ///
  /// Useful for automatic switching (e.g. on Login, Splash, or Remote Config)
  /// so iOS does not re-trigger the system alert if the icon is already set.
  /// Returns `true` if a switch was triggered, `false` if skipped.
  static Future<bool> setIconIfNeeded(
    String? iconName, {
    bool restart = false,
  }) async {
    if (!await isSupported()) return false;
    final current = await getCurrentIcon();
    if (current == iconName) return false;
    final res = await setIconWithResult(iconName, restart: restart);
    return res.isSuccess;
  }
}
