import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_brand_kit_platform_interface.dart';
import 'brand_models.dart';

/// Default [AppBrandKitPlatform] implementation backed by [MethodChannel].
class MethodChannelAppBrandKit extends AppBrandKitPlatform {
  final MethodChannel _channel = const MethodChannel('app_brand_kit');

  String get _fallbackPlatformName {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }

  @override
  Future<BrandCapabilities> getCapabilities() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getCapabilities',
      );
      if (raw != null) {
        return BrandCapabilities.fromMap(raw);
      }
      final supported =
          await _channel.invokeMethod<bool>('isSupported') ?? false;
      if (defaultTargetPlatform == TargetPlatform.android) {
        return BrandCapabilities(
          platform: 'android',
          launcherIcon: supported
              ? BrandCapabilitySupport.supported
              : BrandCapabilitySupport.unsupported,
          immediateSwitch: BrandCapabilitySupport.conditional,
          deferredSwitch: supported
              ? BrandCapabilitySupport.supported
              : BrandCapabilitySupport.unsupported,
          supportsPersistence: true,
          notes:
              'Uses <activity-alias> + PackageManager. Applies on task removal by default (restart=false).',
        );
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        return BrandCapabilities(
          platform: 'ios',
          launcherIcon: supported
              ? BrandCapabilitySupport.supported
              : BrandCapabilitySupport.unsupported,
          immediateSwitch: supported
              ? BrandCapabilitySupport.supported
              : BrandCapabilitySupport.unsupported,
          supportsPersistence: true,
          notes:
              'Uses UIApplication.shared.setAlternateIconName. Apple shows a system confirmation alert.',
        );
      }
      return BrandCapabilities(
        platform: _fallbackPlatformName,
        launcherIcon: supported
            ? BrandCapabilitySupport.supported
            : BrandCapabilitySupport.unsupported,
      );
    } on MissingPluginException {
      return BrandCapabilities(
        platform: _fallbackPlatformName,
        notes: 'No native app_brand_kit implementation registered.',
      );
    }
  }

  @override
  Future<bool> isSupported() async {
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      if (supported != null) return supported;
      final caps = await getCapabilities();
      return caps.hasAnyRuntimeSupport;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<BrandSwitchResult> initialize() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'initialize',
      );
      if (raw != null) {
        return BrandSwitchResult.fromMap(raw);
      }
      final current = await getCurrentIcon();
      return BrandSwitchResult(
        status: BrandSwitchStatus.unchanged,
        appliedIcon: current,
        persistedIcon: current,
      );
    } on MissingPluginException {
      return const BrandSwitchResult(
        status: BrandSwitchStatus.unsupported,
        message: 'No native app_brand_kit implementation registered.',
      );
    }
  }

  @override
  Future<BrandSwitchResult> setIconResult(
    String? iconName, {
    bool restart = false,
  }) async {
    try {
      try {
        final raw = await _channel.invokeMapMethod<Object?, Object?>(
          'setIconWithResult',
          {
            'iconName': iconName,
            'restart': restart,
          },
        );
        if (raw != null) {
          return BrandSwitchResult.fromMap(raw, requestedIcon: iconName);
        }
      } on MissingPluginException {
        // Fallback for Android/iOS native implementations that expose `setIcon`.
      }
      await _channel.invokeMethod<void>('setIcon', {
        'iconName': iconName,
        'restart': restart,
      });
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android && !restart) {
        return BrandSwitchResult(
          status: BrandSwitchStatus.pending,
          requestedIcon: iconName,
          pendingIcon: iconName,
          osVerified: false,
          message: 'Queued icon switch; will apply when app task is closed.',
        );
      }
      return BrandSwitchResult(
        status: BrandSwitchStatus.applied,
        requestedIcon: iconName,
        appliedIcon: iconName,
        persistedIcon: iconName,
        osVerified: true,
      );
    } on MissingPluginException {
      return BrandSwitchResult(
        status: BrandSwitchStatus.unsupported,
        requestedIcon: iconName,
        message: 'No native app_brand_kit implementation registered.',
      );
    } on PlatformException catch (e) {
      return BrandSwitchResult(
        status: BrandSwitchStatus.failed,
        requestedIcon: iconName,
        message: e.message ?? e.code,
      );
    }
  }

  @override
  Future<String?> getCurrentIcon() async {
    try {
      return await _channel.invokeMethod<String?>('getCurrentIcon');
    } on MissingPluginException {
      return null;
    }
  }
}
