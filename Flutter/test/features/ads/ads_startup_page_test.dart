import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/app/router/app_router.dart';
import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';
import 'package:broken_veil_protocol/features/ads/data/ads_consent_gateway.dart';
import 'package:broken_veil_protocol/features/ads/domain/ads_config.dart';
import 'package:broken_veil_protocol/features/ads/presentation/ads_startup_page.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/auth/presentation/account_access_page.dart';
import 'package:broken_veil_protocol/features/auth/presentation/login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements AdsConsentGateway {
  final events = <String>[];
  bool fail = false;
  @override
  Future<void> updateConsent() async {
    events.add('update');
    if (fail) throw StateError('offline');
  }

  @override
  Future<void> showConsentIfRequired() async => events.add('form');
  @override
  Future<bool> canRequestAds() async => true;
  @override
  Future<bool> privacyOptionsRequired() async => true;
  @override
  Future<void> showPrivacyOptions() async {}
  @override
  Future<void> initializeAds() async => events.add('sdk');
}

void main() {
  Future<void> launch(
    WidgetTester tester,
    _Gateway gateway, {
    bool enabled = true,
    String? destination,
  }) async {
    final auth = CognitoAuthController()..isInitializing = false;
    final ads = AdsController(
      config: AdsConfig(enabled: enabled, isAndroid: true),
      gateway: gateway,
    );
    final router = buildAppRouter(auth, ads: ads);
    if (destination != null) router.go(destination);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      ads.dispose();
      auth.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWithValue(auth),
          adsControllerProvider.overrideWithValue(ads),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'startup precedes login and automatically triggers adult consent',
    (tester) async {
      final gateway = _Gateway();
      await launch(tester, gateway);
      expect(find.byType(AdsStartupPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(gateway.events, isEmpty);
      await tester.tap(find.text('16 ans ou plus'));
      await tester.pumpAndSettle();
      expect(gateway.events, ['update', 'form', 'sdk']);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AdsStartupPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('13 to 15 can continue without invoking UMP or ads', (
    tester,
  ) async {
    final gateway = _Gateway();
    await launch(tester, gateway);
    await tester.tap(find.text('13 à 15 ans'));
    await tester.pumpAndSettle();
    expect(gateway.events, isEmpty);
    expect(find.byType(LoginPage), findsOneWidget);
  });
  testWidgets('under 13 cannot advance to login', (tester) async {
    final gateway = _Gateway();
    await launch(tester, gateway);
    await tester.tap(find.text('Moins de 13 ans'));
    await tester.pumpAndSettle();
    expect(find.text('À partir de 13 ans'), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
    expect(gateway.events, isEmpty);
  });
  testWidgets('a consent failure offers retry and continuation without ads', (
    tester,
  ) async {
    final gateway = _Gateway()..fail = true;
    await launch(tester, gateway);
    await tester.tap(find.text('16 ans ou plus'));
    await tester.pumpAndSettle();
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
    await tester.tap(find.text('Continuer sans publicité'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(gateway.events, ['update']);
  });
  testWidgets('the user may defer without ad requests', (tester) async {
    final gateway = _Gateway();
    await launch(tester, gateway);
    await tester.tap(find.text('Plus tard'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(gateway.events, isEmpty);
  });
  testWidgets('disabled ads bypass the age and consent screen', (tester) async {
    final gateway = _Gateway();
    await launch(tester, gateway, enabled: false);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(gateway.events, isEmpty);
  });
  testWidgets('startup preserves password recovery links', (tester) async {
    final gateway = _Gateway();
    await launch(
      tester,
      gateway,
      destination: '/reset-password?username=Agent47',
    );
    await tester.tap(find.text('13 à 15 ans'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountAccessPage), findsOneWidget);
    expect(find.text('Agent47'), findsOneWidget);
    expect(gateway.events, isEmpty);
  });
}
