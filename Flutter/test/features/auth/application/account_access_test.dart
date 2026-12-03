import 'dart:async';

import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:broken_veil_protocol/features/auth/domain/auth_messages.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends CognitoAuthService {
  final registration = Completer<bool>();
  final calls = <String>[];
  Object? failure;
  @override
  Future<bool> signUp({
    required String username,
    required String email,
    required String password,
  }) {
    calls.add('signup');
    return registration.future;
  }

  @override
  Future<void> confirmSignUp({
    required String username,
    required String code,
  }) async {
    calls.add('confirm');
    if (failure != null) throw failure!;
  }

  @override
  Future<void> resendSignUpCode(String username) async {
    calls.add('resend');
  }

  @override
  Future<void> requestPasswordReset(String username) async {
    calls.add('reset');
  }

  @override
  Future<void> confirmPasswordReset({
    required String username,
    required String code,
    required String password,
  }) async {
    calls.add('reset-confirm');
  }

  @override
  Future<String?> getAccessToken() async => 'access';
  @override
  Future<void> deleteAccount() async {
    calls.add('delete-cognito');
  }

  @override
  Future<void> clearSession() async {
    calls.add('clear-session');
  }
}

class _AccountApi extends AccountApiService {
  _AccountApi({this.fail = false});
  final bool fail;
  final calls = <String>[];
  @override
  bool get isConfigured => true;
  @override
  Future<void> deleteMyAccount(String token) async {
    calls.add('delete-data');
    if (fail) throw StateError('offline');
  }
}

void main() {
  test(
    'signup waits for email confirmation and never authenticates by itself',
    () async {
      final service = _Auth();
      final auth = CognitoAuthController(authService: service);
      addTearDown(auth.dispose);
      final pending = auth.signUp(
        username: 'Agent',
        email: 'agent@example.com',
        password: 'long-password',
      );
      expect(auth.isSubmitting, true);
      expect(
        await auth.signUp(
          username: 'Other',
          email: 'other@example.com',
          password: 'long-password',
        ),
        null,
      );
      service.registration.complete(false);
      expect(await pending, false);
      expect(service.calls, ['signup']);
      expect(auth.isAuthenticated, false);
      expect(await auth.confirmSignUp(username: 'Agent', code: '123456'), true);
      expect(auth.isAuthenticated, false);
    },
  );
  test(
    'a wrong code leaves the account unconfirmed with an actionable error',
    () async {
      final service = _Auth()
        ..failure = CognitoClientException(
          'CodeMismatchException',
          code: 'CodeMismatchException',
        );
      final auth = CognitoAuthController(authService: service);
      addTearDown(auth.dispose);
      expect(
        await auth.confirmSignUp(username: 'Agent', code: '000000'),
        false,
      );
      expect(auth.error, contains('code est incorrect'));
      expect(auth.isAuthenticated, false);
      expect(await auth.resendSignUpCode('Agent'), true);
      expect(auth.error, null);
    },
  );
  test('password recovery does not create an authenticated session', () async {
    final service = _Auth();
    final auth = CognitoAuthController(authService: service);
    addTearDown(auth.dispose);
    expect(await auth.requestPasswordReset('Agent'), true);
    expect(
      await auth.confirmPasswordReset(
        username: 'Agent',
        code: '123456',
        password: 'long-new-password',
      ),
      true,
    );
    expect(service.calls, ['reset', 'reset-confirm']);
    expect(auth.isAuthenticated, false);
  });
  test(
    'backend deletion failure preserves the Cognito account and session',
    () async {
      final service = _Auth();
      final auth = CognitoAuthController(
        authService: service,
        accountApiService: _AccountApi(fail: true),
      )..isAuthenticated = true;
      addTearDown(auth.dispose);
      expect(await auth.deleteAccount(), false);
      expect(service.calls, isEmpty);
      expect(auth.isAuthenticated, true);
    },
  );
  test(
    'successful account deletion signs the user out after data deletion',
    () async {
      final service = _Auth();
      final api = _AccountApi();
      final auth = CognitoAuthController(
        authService: service,
        accountApiService: api,
      )..isAuthenticated = true;
      addTearDown(auth.dispose);
      expect(await auth.deleteAccount(), true);
      expect(api.calls, ['delete-data']);
      expect(service.calls, ['clear-session']);
      expect(auth.isAuthenticated, false);
    },
  );
  test('account deletion without the API still deletes Cognito', () async {
    final service = _Auth();
    final auth = CognitoAuthController(
      authService: service,
      accountApiService: AccountApiService(
        useProduction: true,
        productionUrl: '',
      ),
    )..isAuthenticated = true;
    addTearDown(auth.dispose);
    expect(await auth.deleteAccount(), true);
    expect(service.calls, ['delete-cognito']);
    expect(auth.isAuthenticated, false);
  });
  test(
    'the form rejects names unusable in an email-alias pool and short passwords',
    () {
      expect(validatePlayerName('agent@example.com'), isNotNull);
      expect(validatePlayerName('Agent-47'), null);
      expect(validateEmail('bad-email'), isNotNull);
      expect(validateEmail('agent@example.com'), null);
      expect(validateNewPassword('short'), isNotNull);
      expect(validateNewPassword('a long passphrase'), null);
    },
  );
}
