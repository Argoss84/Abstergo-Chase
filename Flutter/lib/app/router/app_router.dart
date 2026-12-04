import 'package:broken_veil_protocol/features/account/presentation/player_platform_page.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/account/presentation/account_page.dart';
import 'package:broken_veil_protocol/features/auth/presentation/login_page.dart';
import 'package:broken_veil_protocol/features/auth/presentation/account_access_page.dart';
import 'package:broken_veil_protocol/features/bootstrap/presentation/bootstrap_page.dart';
import 'package:broken_veil_protocol/features/create_lobby/presentation/create_lobby_page.dart';
import 'package:broken_veil_protocol/features/game/domain/game_models.dart';
import 'package:broken_veil_protocol/features/game/presentation/game_page.dart';
import 'package:broken_veil_protocol/features/home/presentation/home_menu_page.dart';
import 'package:broken_veil_protocol/features/join_lobby/presentation/join_lobby_page.dart';
import 'package:broken_veil_protocol/features/lobby/domain/lobby_models.dart';
import 'package:broken_veil_protocol/features/lobby/presentation/lobby_page.dart';
import 'package:broken_veil_protocol/features/settings/presentation/vibration_settings_page.dart';
import 'package:go_router/go_router.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/features/diagnostics/presentation/error_journal_page.dart';
import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';
import 'package:broken_veil_protocol/features/ads/presentation/ads_startup_page.dart';
import 'package:flutter/foundation.dart';

GoRouter buildAppRouter(
  CognitoAuthController authController, {
  AdsController? ads,
}) {
  final router = GoRouter(
    initialLocation: ads == null
        ? BootstrapPage.routePath
        : AdsStartupPage.routePath,
    refreshListenable: ads == null
        ? authController
        : Listenable.merge([authController, ads]),
    redirect: (context, state) {
      if (state.uri.path == ErrorJournalPage.routePath) return null;
      final isStartup = state.uri.path == AdsStartupPage.routePath;
      if (ads != null && !ads.startupComplete) {
        if (isStartup) return null;
        return Uri(
          path: AdsStartupPage.routePath,
          queryParameters: {'next': state.uri.toString()},
        ).toString();
      }
      if (isStartup) {
        if (authController.isInitializing) return null;
        final next = Uri.tryParse(state.uri.queryParameters['next'] ?? '/');
        return next != null &&
                !next.hasScheme &&
                !next.hasAuthority &&
                next.path.startsWith('/') &&
                next.path != AdsStartupPage.routePath
            ? next.toString()
            : BootstrapPage.routePath;
      }
      final isLoggingIn = state.uri.path == LoginPage.routePath;
      final isAccessPage =
          isLoggingIn ||
          state.uri.path == AccountAccessPage.registerPath ||
          state.uri.path == AccountAccessPage.resetPath;
      if (authController.isInitializing) {
        return null;
      }
      if (!authController.isAuthenticated) {
        return isAccessPage ? null : LoginPage.routePath;
      }
      if (isAccessPage) {
        return BootstrapPage.routePath;
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '${PlayerPlatformPage.routePath}/:section',
        builder: (context, state) => PlayerPlatformPage(
          section: state.pathParameters['section'] ?? 'history',
        ),
      ),
      if (ads != null)
        GoRoute(
          path: AdsStartupPage.routePath,
          builder: (context, state) =>
              AdsStartupPage(ads: ads, auth: authController),
        ),
      GoRoute(
        path: ErrorJournalPage.routePath,
        name: ErrorJournalPage.routeName,
        builder: (context, state) => const ErrorJournalPage(),
      ),
      GoRoute(
        path: LoginPage.routePath,
        name: LoginPage.routeName,
        builder: (context, state) => LoginPage(
          initialUsername: state.uri.queryParameters['username'] ?? '',
          message: state.uri.queryParameters['message'],
        ),
      ),
      GoRoute(
        path: AccountAccessPage.registerPath,
        builder: (context, state) => AccountAccessPage(
          flow: AccountAccessFlow.signUp,
          initialUsername: state.uri.queryParameters['username'] ?? '',
          confirmation: state.uri.queryParameters['confirmation'] == 'true',
        ),
      ),
      GoRoute(
        path: AccountAccessPage.resetPath,
        builder: (context, state) => AccountAccessPage(
          flow: AccountAccessFlow.resetPassword,
          initialUsername: state.uri.queryParameters['username'] ?? '',
        ),
      ),
      GoRoute(
        path: BootstrapPage.routePath,
        name: BootstrapPage.routeName,
        builder: (context, state) => const BootstrapPage(),
      ),
      GoRoute(
        path: CreateLobbyPage.routePath,
        name: CreateLobbyPage.routeName,
        builder: (context, state) => const CreateLobbyPage(),
      ),
      GoRoute(
        path: HomeMenuPage.joinLobbyPath,
        name: JoinLobbyPage.routeName,
        builder: (context, state) => JoinLobbyPage(
          initialCode: state.uri.queryParameters['code'],
          initialError: state.uri.queryParameters['error'],
        ),
      ),
      GoRoute(
        path: LobbyPage.routePath,
        name: LobbyPage.routeName,
        builder: (context, state) => LobbyPage(
          initialCode: state.uri.queryParameters['code'],
          bootstrapData: state.extra is LobbyBootstrapData
              ? state.extra! as LobbyBootstrapData
              : null,
        ),
      ),
      GoRoute(
        path: GamePage.routePath,
        name: GamePage.routeName,
        builder: (context, state) =>
            GamePage(bootstrap: state.extra! as GameBootstrapData),
      ),
      GoRoute(
        path: SettingsPage.routePath,
        name: SettingsPage.routeName,
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: AccountPage.routePath,
        name: AccountPage.routeName,
        builder: (context, state) => const AccountPage(),
      ),
    ],
  );
  void updateLogRoute() {
    AppLogger.currentRoute = router.routeInformationProvider.value.uri.path;
  }

  updateLogRoute();
  router.routeInformationProvider.addListener(updateLogRoute);
  return router;
}
