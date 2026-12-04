import 'package:broken_veil_protocol/features/account/application/account_settings_sync.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:broken_veil_protocol/features/auth/domain/auth_messages.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';

class CognitoAuthController extends ChangeNotifier {
  CognitoAuthController({
    CognitoAuthService? authService,
    AccountApiService? accountApiService,
  }) : _authService = authService ?? CognitoAuthService(),
       _accountApiService = accountApiService ?? AccountApiService();

  final CognitoAuthService _authService;
  final AccountApiService _accountApiService;
  bool _disposed = false;
  bool _guardInFlight = false;
  AccountApiService get accountApi => _accountApiService;
  Timer? _sessionGuardTimer;

  bool isInitializing = true;
  bool isAuthenticated = false;
  bool isSubmitting = false;
  String? username;
  String? error;
  String? usernameAwaitingConfirmation;

  bool get isConfigured => _authService.isConfigured;
  bool get isHostedUiConfigured => _authService.isHostedUiConfigured;

  Future<void> initialize() async {
    if (_disposed) return;
    isInitializing = true;
    error = null;
    notifyListeners();
    try {
      final session = await _authService.restoreSession();
      if (_disposed) return;
      if (session != null) {
        isAuthenticated = true;
        username = session.username;
        await _restorePlatformSession(session.accessToken);
        _startSessionGuard();
      } else {
        isAuthenticated = false;
        username = null;
        _stopSessionGuard();
      }
    } catch (e, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_controller.initialize',
        error: e,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_controller.initialize',
      );
      isAuthenticated = false;
      username = null;
      error = e.toString();
    } finally {
      isInitializing = false;
      notifyListeners();
    }
  }

  Future<bool> signIn({
    required String username,
    required String password,
  }) async {
    if (_disposed || isSubmitting) return false;
    isSubmitting = true;
    error = null;
    usernameAwaitingConfirmation = null;
    notifyListeners();
    try {
      final session = await _authService.signIn(
        username: username,
        password: password,
      );
      if (_disposed) return false;
      this.username = session.username;
      isAuthenticated = true;
      await _syncUserBestEffort(
        accessToken: session.accessToken,
        username: session.username,
      );
      _startSessionGuard();
      return true;
    } catch (e, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_controller.signIn',
        error: e,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_controller.signIn',
      );
      if (needsEmailConfirmation(e)) {
        usernameAwaitingConfirmation = username.trim();
      }
      error = e.toString();
      isAuthenticated = false;
      _stopSessionGuard();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<bool?> signUp({
    required String username,
    required String email,
    required String password,
  }) => _accountAction(
    () => _authService.signUp(
      username: username,
      email: email,
      password: password,
    ),
  );

  Future<bool> confirmSignUp({
    required String username,
    required String code,
  }) async =>
      await _accountAction(() async {
        await _authService.confirmSignUp(username: username, code: code);
        return true;
      }) ??
      false;

  Future<bool> resendSignUpCode(String username) async =>
      await _accountAction(() async {
        await _authService.resendSignUpCode(username);
        return true;
      }) ??
      false;

  Future<bool> requestPasswordReset(String username) async =>
      await _accountAction(() async {
        await _authService.requestPasswordReset(username);
        return true;
      }) ??
      false;

  Future<bool> confirmPasswordReset({
    required String username,
    required String code,
    required String password,
  }) async =>
      await _accountAction(() async {
        await _authService.confirmPasswordReset(
          username: username,
          code: code,
          password: password,
        );
        return true;
      }) ??
      false;

  Future<T?> _accountAction<T>(Future<T> Function() action) async {
    if (_disposed || isSubmitting) return null;
    isSubmitting = true;
    error = null;
    notifyListeners();
    try {
      final result = await action();
      return _disposed ? null : result;
    } catch (e) {
      // Do not journal account forms, passwords, or confirmation codes.
      if (!_disposed) error = friendlyAuthError(e);
      return null;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  void clearError() {
    error = null;
    usernameAwaitingConfirmation = null;
  }

  Future<bool> deleteAccount() async =>
      await _accountAction(() async {
        final token = await _authService.getAccessToken();
        if (token == null) throw StateError('Session expirée.');
        // The MySQL API deletes Cognito and decommissions application data.
        // Keep the local session available if the server operation fails.
        if (_accountApiService.isConfigured) {
          await _accountApiService.deleteMyAccount(token);
          await _authService.clearSession();
        } else {
          await _authService.deleteAccount();
        }
        if (_disposed) return false;
        isAuthenticated = false;
        username = null;
        _stopSessionGuard();
        return true;
      }) ??
      false;

  Future<void> signOut() async {
    if (_disposed) return;
    final token = await _authService.getAccessToken();
    await _authService.clearSession();
    if (_disposed) return;
    isAuthenticated = false;
    username = null;
    error = null;
    _stopSessionGuard();
    notifyListeners();

    if (!_accountApiService.isConfigured || token == null || token.isEmpty) {
      return;
    }
    unawaited(
      _accountApiService.logout(token).catchError((
        Object caughtError,
        StackTrace caughtStackTrace,
      ) {
        AppLogger.error(
          'Erreur interceptée : cognito_auth_controller.signOut',
          error: caughtError,
          stackTrace: caughtStackTrace,
          source: 'cognito_auth_controller.signOut',
        );
        // Logout API is best-effort and must not block UI navigation.
      }),
    );
  }

  Future<void> handleSessionInvalidated(String message) async {
    await _authService.clearSession();
    if (_disposed) return;
    isAuthenticated = false;
    username = null;
    error = message;
    _stopSessionGuard();
    notifyListeners();
  }

  Future<bool> signInWithGoogle() async {
    if (_disposed || isSubmitting) return false;
    isSubmitting = true;
    error = null;
    notifyListeners();
    try {
      final session = await _authService.signInWithGoogle();
      if (_disposed) return false;
      username = session.username;
      isAuthenticated = true;
      await _syncUserBestEffort(
        accessToken: session.accessToken,
        username: session.username,
      );
      _startSessionGuard();
      return true;
    } catch (e, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_controller.signInWithGoogle',
        error: e,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_controller.signInWithGoogle',
      );
      error = e.toString();
      isAuthenticated = false;
      _stopSessionGuard();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<String?> getAccessToken() {
    return _authService.getAccessToken();
  }

  Future<String?> getCurrentUserSub() {
    return _authService.getCurrentUserSub();
  }

  Future<void> _syncUserBestEffort({
    required String accessToken,
    required String username,
  }) async {
    if (!_accountApiService.isConfigured) return;
    try {
      await _accountApiService.syncUser(accessToken, username: username);
      await _bindAccountSettings(accessToken);
    } on SessionInvalidatedException {
      rethrow;
    } on BackendUnavailableException catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_controller._syncUserBestEffort',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_controller._syncUserBestEffort',
      );
      // Allow Cognito login when ServerBDD is temporarily unreachable.
      return;
    } on AccountApiException catch (failure) {
      if (failure.status == 403) {
        throw SessionInvalidatedException(failure.message);
      }
      rethrow;
    } catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_controller._syncUserBestEffort',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_controller._syncUserBestEffort',
      );
      // Do not reject Cognito authentication on backend sync errors.
      return;
    }
  }

  Future<void> _bindAccountSettings(String token) async {
    final profile = await _accountApiService.getMyProfile(token);
    await AccountSettingsSync.instance
        .bind(profile.id, _accountApiService, getAccessToken)
        .catchError((Object _) {});
  }

  Future<void> _restorePlatformSession(String token) async {
    if (!_accountApiService.isConfigured) return;
    try {
      await _bindAccountSettings(token);
    } on SessionInvalidatedException {
      await _authService.clearSession();
      rethrow;
    } on BackendUnavailableException {
      /* Keep the local session while offline. */
    }
  }

  Future<String?> signalingTicket() async {
    if (!isAuthenticated || !_accountApiService.isConfigured) return null;
    final token = await getAccessToken();
    if (token == null) return null;
    try {
      final value = await _accountApiService.request(
        token,
        '/auth/signaling-ticket',
        method: 'POST',
        body: {},
      );
      return value['ticket'] as String?;
    } on SessionInvalidatedException catch (failure) {
      await handleSessionInvalidated(failure.message);
      return null;
    }
  }

  void _startSessionGuard() {
    _sessionGuardTimer?.cancel();
    if (!_accountApiService.isConfigured) return;
    _sessionGuardTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) => unawaited(_checkPlatformSession()),
    );
  }

  Future<void> _checkPlatformSession() async {
    if (_disposed || !isAuthenticated || _guardInFlight) return;
    _guardInFlight = true;
    try {
      final token = await getAccessToken();
      if (token == null) {
        await handleSessionInvalidated('Session expirée. Reconnectez-vous.');
        return;
      }
      await _accountApiService.getMyProfile(token);
      await AccountSettingsSync.instance.flush();
    } on SessionInvalidatedException catch (failure) {
      await handleSessionInvalidated(failure.message);
    } catch (_) {
      /* Network outages do not sign out an existing session. */
    } finally {
      _guardInFlight = false;
    }
  }

  void _stopSessionGuard() {
    _sessionGuardTimer?.cancel();
    _sessionGuardTimer = null;
    AccountSettingsSync.instance.unbind();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSessionGuard();
    super.dispose();
  }
}
