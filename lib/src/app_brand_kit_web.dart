import 'dart:js_interop';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;

import 'app_brand_kit_platform_interface.dart';
import 'brand_models.dart';

/// Web implementation of [AppBrandKitPlatform] using `package:web`.
///
/// Updates browser tab favicons (`<link rel="icon">`) at runtime and persists
/// selection in `localStorage`. Installed PWA home-screen icons are cached by
/// the OS/browser from `manifest.json` at install time and cannot be swapped
/// dynamically via DOM APIs.
class AppBrandKitWeb extends AppBrandKitPlatform {
  static const String _storageKey = 'app_brand_kit.current_icon';

  static void registerWith(Registrar registrar) {
    AppBrandKitPlatform.instance = AppBrandKitWeb();
  }

  @override
  Future<BrandCapabilities> getCapabilities() async {
    return const BrandCapabilities(
      platform: 'web',
      launcherIcon: BrandCapabilitySupport.unsupported,
      dockIcon: BrandCapabilitySupport.unsupported,
      windowIcon: BrandCapabilitySupport.unsupported,
      taskbarIcon: BrandCapabilitySupport.unsupported,
      browserFavicon: BrandCapabilitySupport.supported,
      installedPwaIcon: BrandCapabilitySupport.unsupported,
      shortcutIcon: BrandCapabilitySupport.unsupported,
      immediateSwitch: BrandCapabilitySupport.supported,
      deferredSwitch: BrandCapabilitySupport.unsupported,
      requiresRestart: false,
      supportsPersistence: true,
      notes:
          'Browser tab favicon updates immediately via DOM. Installed PWA home-screen icons are cached by the browser from manifest.json at install time.',
    );
  }

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<String?> getCurrentIcon() async {
    final saved = web.window.localStorage.getItem(_storageKey);
    if (saved == null || saved.isEmpty) return null;
    return saved;
  }

  @override
  Future<BrandSwitchResult> initialize() async {
    final saved = await getCurrentIcon();
    if (saved == null) {
      return const BrandSwitchResult(
        status: BrandSwitchStatus.unchanged,
        osVerified: true,
        message: 'Default favicon active.',
      );
    }
    return setIconResult(saved);
  }

  String _assetPathFor(String? iconName) {
    if (iconName == null || iconName.isEmpty) {
      return 'favicon.png';
    }
    return 'icons/alt_$iconName.png';
  }

  Future<bool> _assetExists(String url) async {
    try {
      final resp = await web.window
          .fetch(url.toJS, web.RequestInit(method: 'HEAD'))
          .toDart;
      if (resp.ok) return true;
      if (resp.status == 405) {
        final getResp = await web.window.fetch(url.toJS).toDart;
        return getResp.ok;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<BrandSwitchResult> setIconResult(
    String? iconName, {
    bool restart = false,
  }) async {
    final normalized = (iconName == null || iconName.isEmpty) ? null : iconName;
    final assetPath = _assetPathFor(normalized);
    final exists = await _assetExists(assetPath);
    if (!exists) {
      return BrandSwitchResult(
        status: BrandSwitchStatus.failed,
        requestedIcon: normalized,
        persistedIcon: await getCurrentIcon(),
        osVerified: false,
        message:
            'Web favicon asset not found at "$assetPath". Run `dart run app_brand_kit` to generate alternate Web icons.',
      );
    }

    final cacheBustedHref =
        '$assetPath?v=${DateTime.now().millisecondsSinceEpoch}';
    final head = web.document.head;
    final existing = web.document.querySelectorAll("link[rel*='icon']");

    if (existing.length > 0) {
      for (var i = 0; i < existing.length; i++) {
        final node = existing.item(i);
        if (node is web.HTMLLinkElement) {
          node.type = 'image/png';
          node.href = cacheBustedHref;
        }
      }
    } else if (head != null) {
      final link =
          web.document.createElement('link') as web.HTMLLinkElement
            ..rel = 'icon'
            ..type = 'image/png'
            ..href = cacheBustedHref;
      head.appendChild(link);
    }

    if (normalized == null) {
      web.window.localStorage.removeItem(_storageKey);
    } else {
      web.window.localStorage.setItem(_storageKey, normalized);
    }

    return BrandSwitchResult(
      status: BrandSwitchStatus.applied,
      requestedIcon: normalized,
      appliedIcon: normalized,
      persistedIcon: normalized,
      osVerified: true,
      message: normalized == null
          ? 'Browser tab favicon restored to default.'
          : 'Browser tab favicon switched to "$normalized".',
    );
  }
}
