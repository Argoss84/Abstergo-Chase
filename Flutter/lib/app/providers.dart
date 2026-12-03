import 'package:broken_veil_protocol/core/logging/error_journal.dart';
import 'package:broken_veil_protocol/features/account/application/play_billing.dart';
import 'package:broken_veil_protocol/shared/services/signaling_session.dart';
import 'package:broken_veil_protocol/app/router/app_router.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';

final adsControllerProvider = Provider<AdsController>((ref) {
  final controller = AdsController();
  final auth = ref.watch(authControllerProvider);
  void syncUser() =>
      controller.setUser(auth.isAuthenticated ? auth.username : null);
  syncUser();
  auth.addListener(syncUser);
  ref.onDispose(() {
    auth.removeListener(syncUser);
    controller.dispose();
  });
  return controller;
});

final accountApiServiceProvider = Provider<AccountApiService>(
  (ref) => AccountApiService(),
);

final authControllerProvider = Provider<CognitoAuthController>((ref) {
  final controller = CognitoAuthController(
    accountApiService: ref.read(accountApiServiceProvider),
  );
  SignalingSession.ticketProvider = controller.signalingTicket;
  ErrorJournal.instance
      .initialize(
        accessTokenProvider: controller.getAccessToken,
        isAuthenticated: () => controller.isAuthenticated,
      )
      .catchError((Object _) {});
  controller.initialize();
  ref.onDispose(controller.dispose);
  return controller;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authControllerProvider);
  final router = buildAppRouter(auth, ads: ref.watch(adsControllerProvider));
  ref.onDispose(router.dispose);
  return router;
});

final playBillingProvider = Provider<PlayBilling>((ref) {
  final billing = PlayBilling(ref.watch(authControllerProvider));
  ref.onDispose(billing.dispose);
  return billing;
});
