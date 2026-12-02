import 'package:app_brand_kit/app_brand_kit.dart';
import 'package:app_brand_kit/src/method_channel_app_brand_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlatform extends AppBrandKitPlatform {
  String? current;
  bool shouldFail = false;
  bool throwMissingPlugin = false;
  int callCount = 0;

  @override
  Future<BrandCapabilities> getCapabilities() async {
    if (throwMissingPlugin) {
      throw MissingPluginException('not registered');
    }
    return const BrandCapabilities(
      platform: 'macos',
      dockIcon: BrandCapabilitySupport.supported,
      immediateSwitch: BrandCapabilitySupport.supported,
      supportsPersistence: true,
    );
  }

  @override
  Future<BrandSwitchResult> initialize() async {
    return BrandSwitchResult(
      status: current == null
          ? BrandSwitchStatus.unchanged
          : BrandSwitchStatus.applied,
      appliedIcon: current,
      persistedIcon: current,
      osVerified: true,
    );
  }

  @override
  Future<String?> getCurrentIcon() async => current;

  @override
  Future<BrandSwitchResult> setIconResult(
    String? iconName, {
    bool restart = false,
  }) async {
    callCount++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (shouldFail) {
      return BrandSwitchResult(
        status: BrandSwitchStatus.failed,
        requestedIcon: iconName,
        persistedIcon: current,
        message: 'Icon not found',
      );
    }
    if (current == iconName) {
      return BrandSwitchResult(
        status: BrandSwitchStatus.unchanged,
        requestedIcon: iconName,
        appliedIcon: current,
        persistedIcon: current,
        osVerified: true,
      );
    }
    current = iconName;
    return BrandSwitchResult(
      status: BrandSwitchStatus.applied,
      requestedIcon: iconName,
      appliedIcon: iconName,
      persistedIcon: iconName,
      osVerified: true,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BrandModels', () {
    test('BrandCapabilities.fromMap parses all capability fields', () {
      final caps = BrandCapabilities.fromMap({
        'platform': 'windows',
        'windowIcon': 'supported',
        'taskbarIcon': 'conditional',
        'installedPwaIcon': 'unsupported',
        'requiresRestart': false,
        'supportsPersistence': true,
      });
      expect(caps.platform, 'windows');
      expect(caps.windowIcon, BrandCapabilitySupport.supported);
      expect(caps.taskbarIcon, BrandCapabilitySupport.conditional);
      expect(caps.installedPwaIcon, BrandCapabilitySupport.unsupported);
      expect(caps.hasAnyRuntimeSupport, isTrue);
      expect(caps.supportsPersistence, isTrue);
    });

    test('BrandSwitchResult.fromMap distinguishes pending vs applied', () {
      final pending = BrandSwitchResult.fromMap({
        'status': 'pending',
        'requestedIcon': 'pizza',
        'pendingIcon': 'pizza',
        'osVerified': false,
      });
      expect(pending.status, BrandSwitchStatus.pending);
      expect(pending.isSuccess, isTrue);
      expect(pending.osVerified, isFalse);
      expect(pending.appliedIcon, isNull);
    });
  });

  group('AppBrandKit unified API', () {
    late _FakePlatform fake;

    setUp(() {
      fake = _FakePlatform();
      AppBrandKitPlatform.instance = fake;
    });

    test('initialize, setIcon, getCurrentIcon, and resetIcon work', () async {
      final init = await AppBrandKit.initialize();
      expect(init.status, BrandSwitchStatus.unchanged);
      expect(await AppBrandKit.isSupported(), isTrue);

      await AppBrandKit.setIcon('pizza');
      expect(await AppBrandKit.getCurrentIcon(), 'pizza');

      await AppBrandKit.resetIcon();
      expect(await AppBrandKit.getCurrentIcon(), isNull);
    });

    test('setIconIfNeeded skips when already active', () async {
      expect(await AppBrandKit.setIconIfNeeded('burger'), isTrue);
      expect(await AppBrandKit.setIconIfNeeded('burger'), isFalse);
      expect(fake.callCount, 1);
    });

    test('setIcon throws PlatformException on failure while setIconWithResult returns failed', () async {
      fake.shouldFail = true;
      final res = await AppBrandKit.setIconWithResult('missing');
      expect(res.status, BrandSwitchStatus.failed);
      expect(res.isSuccess, isFalse);

      expect(
        () => AppBrandKit.setIcon('missing'),
        throwsA(isA<PlatformException>()),
      );
    });

    test('rapid consecutive setIcon calls serialize safely', () async {
      final f1 = AppBrandKit.setIcon('pizza');
      final f2 = AppBrandKit.setIcon('burger');
      final f3 = AppBrandKit.setIcon('pancake');
      await Future.wait([f1, f2, f3]);
      expect(await AppBrandKit.getCurrentIcon(), 'pancake');
      expect(fake.callCount, 3);
    });
  });

  group('MethodChannel MissingPluginException safety', () {
    test('MethodChannelAppBrandKit handles MissingPluginException gracefully', () async {
      AppBrandKitPlatform.instance = MethodChannelAppBrandKit();
      expect(await AppBrandKit.isSupported(), isFalse);
      expect(await AppBrandKit.getCurrentIcon(), isNull);
      final res = await AppBrandKit.setIconWithResult('pizza');
      expect(res.status, BrandSwitchStatus.unsupported);
      final init = await AppBrandKit.initialize();
      expect(init.status, BrandSwitchStatus.unsupported);
    });
  });
}
