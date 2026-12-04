import 'dart:async';

import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';
import 'package:broken_veil_protocol/features/ads/data/ads_consent_gateway.dart';
import 'package:broken_veil_protocol/features/ads/domain/ads_config.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements AdsConsentGateway {
  final events = <String>[];
  bool allowed = true;
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<void> updateConsent() async {
    events.add('update');
    if (fail) throw StateError('offline');
    await pending?.future;
  }

  @override
  Future<void> showConsentIfRequired() async {
    events.add('form');
  }

  @override
  Future<bool> canRequestAds() async {
    events.add('eligibility');
    return allowed;
  }

  @override
  Future<bool> privacyOptionsRequired() async => true;
  @override
  Future<void> showPrivacyOptions() async {
    events.add('options');
    allowed = false;
  }

  @override
  Future<void> initializeAds() async {
    events.add('sdk');
  }
}

void main() {
  const testConfig = AdsConfig(enabled: true, isAndroid: true);
  test('disabled ads and missing production IDs make no SDK calls', () async {
    for (final config in [
      const AdsConfig(isAndroid: true),
      const AdsConfig(enabled: true, isAndroid: false),
      const AdsConfig(
        enabled: true,
        isAndroid: true,
        isRelease: true,
        useTestIds: false,
      ),
    ]) {
      final gateway = _Gateway();
      final ads = AdsController(config: config, gateway: gateway);
      addTearDown(ads.dispose);
      await ads.selectAudience(AdsAudience.age16plus);
      expect(gateway.events, isEmpty);
      expect(ads.canRequestAds, false);
    }
  });
  test(
    'debug builds always use Google test IDs even with production configuration',
    () {
      const config = AdsConfig(
        enabled: true,
        useTestIds: false,
        isRelease: false,
        isAndroid: true,
      );
      expect(config.isConfigured, true);
      expect(config.bannerId, AdsConfig.testBannerId);
    },
  );
  test('the SDK starts only after current consent and eligibility', () async {
    final gateway = _Gateway();
    final ads = AdsController(config: testConfig, gateway: gateway);
    addTearDown(ads.dispose);
    await ads.selectAudience(AdsAudience.age16plus);
    await ads.initialize();
    expect(gateway.events, ['update', 'form', 'eligibility', 'sdk']);
    expect(ads.canRequestAds, true);
    await ads.showPrivacyOptions();
    expect(ads.canRequestAds, false);
    expect(ads.generation, 2);
    expect(gateway.events.where((event) => event == 'sdk'), hasLength(1));
  });
  test('a consent failure or no permission never initializes ads', () async {
    for (final gateway in [
      _Gateway()..fail = true,
      _Gateway()..allowed = false,
    ]) {
      final ads = AdsController(config: testConfig, gateway: gateway);
      addTearDown(ads.dispose);
      await ads.selectAudience(AdsAudience.age16plus);
      expect(ads.canRequestAds, false);
      expect(gateway.events, isNot(contains('sdk')));
    }
  });
  test('concurrent initialization requests gather consent only once', () async {
    final gateway = _Gateway()..pending = Completer<void>();
    final ads = AdsController(config: testConfig, gateway: gateway);
    addTearDown(ads.dispose);
    final first = ads.selectAudience(AdsAudience.age16plus);
    final second = ads.initialize();
    gateway.pending!.complete();
    await Future.wait([first, second]);
    expect(gateway.events.where((event) => event == 'update'), hasLength(1));
  });
  test(
    'leaving the app while updating consent cannot initialize the SDK',
    () async {
      final gateway = _Gateway()..pending = Completer<void>();
      final ads = AdsController(config: testConfig, gateway: gateway);
      final pending = ads.selectAudience(AdsAudience.age16plus);
      await Future<void>.delayed(Duration.zero);
      ads.dispose();
      gateway.pending!.complete();
      await pending;
      expect(gateway.events, ['update']);
    },
  );
  test(
    'unknown age and players under 16 never call the advertising SDKs',
    () async {
      final gateway = _Gateway();
      final ads = AdsController(config: testConfig, gateway: gateway);
      addTearDown(ads.dispose);
      await ads.initialize();
      await ads.selectAudience(AdsAudience.under13);
      await ads.initialize();
      await ads.selectAudience(AdsAudience.age13to15);
      await ads.initialize();
      await ads.showPrivacyOptions();
      expect(gateway.events, isEmpty);
      expect(ads.canRequestAds, false);
    },
  );
  test(
    'changing account during consent discards eligibility and the age choice',
    () async {
      final gateway = _Gateway()..pending = Completer<void>();
      final ads = AdsController(config: testConfig, gateway: gateway);
      addTearDown(ads.dispose);
      ads.setUser('older-player');
      final pending = ads.selectAudience(AdsAudience.age16plus);
      await Future<void>.delayed(Duration.zero);
      ads.setUser(null);
      ads.setUser('another-player');
      gateway.pending!.complete();
      await pending;
      expect(ads.audience, null);
      expect(ads.canRequestAds, false);
      expect(gateway.events, ['update']);
    },
  );
  test('correcting age to under 16 removes previous permission', () async {
    final gateway = _Gateway();
    final ads = AdsController(config: testConfig, gateway: gateway);
    addTearDown(ads.dispose);
    await ads.selectAudience(AdsAudience.age16plus);
    expect(ads.canRequestAds, true);
    final calls = gateway.events.length;
    await ads.selectAudience(AdsAudience.age13to15);
    await ads.showPrivacyOptions();
    expect(ads.canRequestAds, false);
    expect(ads.privacyOptionsRequired, false);
    expect(gateway.events.length, calls);
  });
  test(
    'the anonymous startup choice survives the first sign-in only',
    () async {
      final gateway = _Gateway();
      final ads = AdsController(config: testConfig, gateway: gateway);
      addTearDown(ads.dispose);
      expect(ads.startupComplete, false);
      await ads.selectAudience(AdsAudience.age16plus);
      ads.finishStartup();
      final generation = ads.generation;
      ads.setUser('first-player');
      expect(ads.startupComplete, true);
      expect(ads.audience, AdsAudience.age16plus);
      expect(ads.generation, generation);
      expect(gateway.events.where((event) => event == 'update'), hasLength(1));
      ads.setUser(null);
      expect(ads.startupComplete, false);
      expect(ads.audience, null);
      expect(ads.canRequestAds, false);
      ads.setUser('second-player');
      expect(ads.startupComplete, false);
      expect(ads.audience, null);
    },
  );
  test(
    'deferring startup makes no SDK call and under 13 cannot continue',
    () async {
      final gateway = _Gateway();
      final ads = AdsController(config: testConfig, gateway: gateway);
      addTearDown(ads.dispose);
      ads.finishStartup();
      expect(ads.startupComplete, true);
      expect(gateway.events, isEmpty);
      ads.setUser('new-player');
      expect(ads.startupComplete, true);
      ads.setUser(null);
      ads.setUser('another-player');
      await ads.selectAudience(AdsAudience.under13);
      ads.finishStartup();
      expect(ads.startupComplete, false);
      expect(gateway.events, isEmpty);
    },
  );
}
