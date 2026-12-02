import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'brand_models.dart';
import 'method_channel_app_brand_kit.dart';

/// Platform interface for `app_brand_kit` runtime icon switching.
abstract class AppBrandKitPlatform extends PlatformInterface {
  AppBrandKitPlatform() : super(token: _token);

  static final Object _token = Object();

  static AppBrandKitPlatform _instance = MethodChannelAppBrandKit();

  static AppBrandKitPlatform get instance => _instance;

  static set instance(AppBrandKitPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<BrandCapabilities> getCapabilities() {
    throw UnimplementedError('getCapabilities() has not been implemented.');
  }

  Future<bool> isSupported() async {
    final caps = await getCapabilities();
    return caps.hasAnyRuntimeSupport;
  }

  Future<BrandSwitchResult> initialize() {
    throw UnimplementedError('initialize() has not been implemented.');
  }

  Future<BrandSwitchResult> setIconResult(
    String? iconName, {
    bool restart = false,
  }) {
    throw UnimplementedError('setIconResult() has not been implemented.');
  }

  Future<String?> getCurrentIcon() {
    throw UnimplementedError('getCurrentIcon() has not been implemented.');
  }
}
