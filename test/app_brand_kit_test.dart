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

  group('MethodChannel desktop contract (mocked native channel)', () {
    const channel = MethodChannel('app_brand_kit');
    late String? persistedIcon;
    late String activePlatform;
    late bool failNextApply;

    setUp(() {
      persistedIcon = null;
      activePlatform = 'macos';
      failNextApply = false;
      AppBrandKitPlatform.instance = MethodChannelAppBrandKit();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        switch (call.method) {
          case 'isSupported':
            return true;
          case 'getCapabilities':
            return <String, Object?>{
              'platform': activePlatform,
              'dockIcon': activePlatform == 'macos' ? 'supported' : 'unsupported',
              'windowIcon': (activePlatform == 'windows' || activePlatform == 'linux')
                  ? 'supported'
                  : 'unsupported',
              'taskbarIcon': activePlatform == 'windows'
                  ? 'conditional'
                  : (activePlatform == 'linux' ? 'supported' : 'unsupported'),
              'immediateSwitch': 'supported',
              'requiresRestart': false,
              'supportsPersistence': true,
            };
          case 'getCurrentIcon':
            return persistedIcon;
          case 'initialize':
            if (persistedIcon == null) {
              return <String, Object?>{
                'status': 'unchanged',
                'osVerified': activePlatform == 'macos',
                'message': 'Default icon active.',
              };
            }
            if (failNextApply) {
              return <String, Object?>{
                'status': 'failed',
                'requestedIcon': persistedIcon,
                'persistedIcon': persistedIcon,
                'osVerified': false,
                'message': 'Asset missing on disk',
              };
            }
            return <String, Object?>{
              'status': 'applied',
              'requestedIcon': persistedIcon,
              'appliedIcon': persistedIcon,
              'persistedIcon': persistedIcon,
              'osVerified': activePlatform == 'macos',
              'message': 'Restored icon.',
            };
          case 'setIconWithResult':
            final args = call.arguments as Map<Object?, Object?>?;
            final raw = args?['iconName'] as String?;
            final iconName = (raw == null || raw.isEmpty) ? null : raw;
            if (persistedIcon == iconName) {
              return <String, Object?>{
                'status': 'unchanged',
                'requestedIcon': iconName,
                'appliedIcon': persistedIcon,
                'persistedIcon': persistedIcon,
                'osVerified': activePlatform == 'macos',
                'message': 'Already active.',
              };
            }
            if (failNextApply || iconName == 'invalid_icon') {
              return <String, Object?>{
                'status': 'failed',
                'requestedIcon': iconName,
                'persistedIcon': persistedIcon,
                'osVerified': false,
                'message': 'Unknown or missing icon.',
              };
            }
            persistedIcon = iconName;
            return <String, Object?>{
              'status': 'applied',
              'requestedIcon': iconName,
              'appliedIcon': iconName,
              'persistedIcon': iconName,
              'osVerified': activePlatform == 'macos',
              'message': 'Switched icon.',
            };
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('capability detection parses macOS, Windows, and Linux maps', () async {
      for (final plat in ['macos', 'windows', 'linux']) {
        activePlatform = plat;
        final caps = await AppBrandKit.getCapabilities();
        expect(caps.platform, plat);
        expect(caps.hasAnyRuntimeSupport, isTrue);
        expect(caps.supportsPersistence, isTrue);
        expect(caps.requiresRestart, isFalse);
      }
    });

    test('full lifecycle: init, switch, duplicate, failure recovery, persistence, reset', () async {
      final firstInit = await AppBrandKit.initialize();
      expect(firstInit.status, BrandSwitchStatus.unchanged);
      expect(await AppBrandKit.getCurrentIcon(), isNull);

      final s1 = await AppBrandKit.setIconWithResult('pizza');
      expect(s1.status, BrandSwitchStatus.applied);
      expect(s1.persistedIcon, 'pizza');
      expect(s1.osVerified, isTrue);

      // Duplicate request returns unchanged
      final dup = await AppBrandKit.setIconWithResult('pizza');
      expect(dup.status, BrandSwitchStatus.unchanged);

      // Failed request preserves persistedIcon ('pizza')
      final bad = await AppBrandKit.setIconWithResult('invalid_icon');
      expect(bad.status, BrandSwitchStatus.failed);
      expect(bad.persistedIcon, 'pizza');
      expect(await AppBrandKit.getCurrentIcon(), 'pizza');

      // Alternate-to-alternate switch
      final s2 = await AppBrandKit.setIconWithResult('burger');
      expect(s2.status, BrandSwitchStatus.applied);
      expect(s2.persistedIcon, 'burger');

      // Re-initialization restores persisted icon
      final reInit = await AppBrandKit.initialize();
      expect(reInit.status, BrandSwitchStatus.applied);
      expect(reInit.appliedIcon, 'burger');

      // Reset to default
      final reset = await AppBrandKit.resetIconWithResult();
      expect(reset.status, BrandSwitchStatus.applied);
      expect(reset.persistedIcon, isNull);
      expect(await AppBrandKit.getCurrentIcon(), isNull);
    });

    test('concurrent setIconWithResult calls serialize cleanly', () async {
      final results = await Future.wait([
        AppBrandKit.setIconWithResult('pizza'),
        AppBrandKit.setIconWithResult('burger'),
        AppBrandKit.setIconWithResult('pancake'),
      ]);
      expect(results.every((r) => r.isSuccess), isTrue);
      expect(await AppBrandKit.getCurrentIcon(), 'pancake');
    });
  });
}
