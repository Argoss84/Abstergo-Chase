import 'package:flutter/foundation.dart';

class AdsConfig {
  const AdsConfig({
    this.enabled = const bool.fromEnvironment('ADS_ENABLED'),
    this.useTestIds = const bool.fromEnvironment(
      'ADS_USE_TEST_IDS',
      defaultValue: true,
    ),
    this.androidAppId = const String.fromEnvironment('ADMOB_ANDROID_APP_ID'),
    this.androidBannerId = const String.fromEnvironment(
      'ADMOB_ANDROID_BANNER_ID',
    ),
    this.isRelease = kReleaseMode,
    this.isAndroid,
  });

  static const testAppId = 'ca-app-pub-3940256099942544~3347511713';
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';
  final bool enabled;
  final bool useTestIds;
  final String androidAppId;
  final String androidBannerId;
  final bool isRelease;
  final bool? isAndroid;

  bool get usesTestAds => !isRelease || useTestIds;
  bool get isSupported =>
      isAndroid ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
  bool get isConfigured =>
      enabled &&
      isSupported &&
      (usesTestAds ||
          (RegExp(r'^ca-app-pub-\d{16}~\d{10}$').hasMatch(androidAppId) &&
              RegExp(r'^ca-app-pub-\d{16}/\d{10}$').hasMatch(androidBannerId) &&
              !androidAppId.startsWith('ca-app-pub-3940256099942544') &&
              !androidBannerId.startsWith('ca-app-pub-3940256099942544') &&
              !androidAppId.startsWith('ca-app-pub-0000000000000000') &&
              androidAppId.split('~').first ==
                  androidBannerId.split('/').first));

  String get bannerId => usesTestAds ? testBannerId : androidBannerId;
}
