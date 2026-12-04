import 'dart:async';

import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/core/logging/error_record.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Auth extends CognitoAuthService {
  bool cleared = false;

  @override
  Future<String?> getAccessToken() async => 'test-access';

  @override
  Future<void> clearSession() async => cleared = true;

  @override
  Future<CognitoAuthSession> signIn({
    required String username,
    required String password,
  }) async => const CognitoAuthSession(
    username: 'Agent',
    idToken: 'test-id',
    accessToken: 'test-access',
    refreshToken: 'test-refresh',
    expiresAtEpochSeconds: 2000000000,
  );
}

class _UnconfiguredApi extends AccountApiService {
  _UnconfiguredApi() : super(useProduction: true, productionUrl: '');

  int syncs = 0;
  int logouts = 0;

  @override
  Future<void> syncUser(String accessToken, {String? username}) async {
    syncs++;
    throw StateError('The profile service is not deployed');
  }

  @override
  Future<void> logout(String accessToken) async {
    logouts++;
    throw StateError('The profile service is not deployed');
  }
}

void main() {
  const profileApi = 'https://profiles.example.com';

  test(
    'an absent production profile service never sends an HTTP request',
    () async {
      var requests = 0;
      final api = AccountApiService(useProduction: true, productionUrl: '  ');
      expect(api.isConfigured, isFalse);
      await http.runWithClient(
        () async {
          final notConfigured = throwsA(
            isA<ProfileServiceNotConfiguredException>(),
          );
          await expectLater(api.syncUser('test-token'), notConfigured);
          await expectLater(api.getMyProfile('test-token'), notConfigured);
          await expectLater(
            api.updateMyProfile(
              'test-token',
              username: 'Agent',
              displayName: '',
              avatarUrl: '',
              bio: '',
              region: '',
            ),
            notConfigured,
          );
          await expectLater(api.logout('test-token'), notConfigured);
        },
        () => MockClient((_) async {
          requests++;
          throw StateError('An undeployed service must not receive tokens');
        }),
      );
      expect(requests, 0);
    },
  );

  test(
    'Cognito login and logout work without a deployed profile service',
    () async {
      final auth = _Auth();
      final api = _UnconfiguredApi();
      final records = <ErrorRecord>[];
      AppLogger.setErrorSink((record) async => records.add(record));
      addTearDown(() => AppLogger.setErrorSink(null));
      final controller = CognitoAuthController(
        authService: auth,
        accountApiService: api,
      );
      addTearDown(controller.dispose);
      expect(
        await controller.signIn(username: 'Agent', password: 'test'),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.username, 'Agent');
      expect(controller.isAuthenticated, isTrue);
      await controller.signOut();
      await Future<void>.delayed(Duration.zero);
      await AppLogger.flush();
      expect(auth.cleared, isTrue);
      expect(controller.isAuthenticated, isFalse);
      expect(api.syncs, 0);
      expect(api.logouts, 0);
      expect(records, isEmpty);
    },
  );

  test(
    'profile transport failures retain their cause and original trace',
    () async {
      final cause = TimeoutException('Profile API did not respond');
      final trace = StackTrace.fromString('profile.transport.failure');
      await http.runWithClient(
        () async {
          try {
            await AccountApiService(
              useProduction: true,
              productionUrl: profileApi,
            ).syncUser('test-token');
            fail('The unavailable profile API must remain observable');
          } on BackendUnavailableException catch (error, stack) {
            expect(error.cause, same(cause));
            expect(error.toString(), contains('Profile API did not respond'));
            expect(stack.toString(), contains('profile.transport.failure'));
          }
        },
        () => MockClient((_) async => Error.throwWithStackTrace(cause, trace)),
      );
    },
  );

  test(
    'a failed sign-in profile sync is reported once and keeps Cognito login',
    () async {
      final records = <ErrorRecord>[];
      AppLogger.setErrorSink((record) async => records.add(record));
      addTearDown(() => AppLogger.setErrorSink(null));
      final controller = CognitoAuthController(
        authService: _Auth(),
        accountApiService: AccountApiService(
          useProduction: true,
          productionUrl: profileApi,
        ),
      );
      addTearDown(controller.dispose);
      await http.runWithClient(
        () async {
          expect(
            await controller.signIn(username: 'Agent', password: 'test'),
            isTrue,
          );
          await Future<void>.delayed(Duration.zero);
          await AppLogger.flush();
        },
        () => MockClient(
          (_) async => throw TimeoutException('Profile API offline'),
        ),
      );
      expect(controller.isAuthenticated, isTrue);
      expect(records, hasLength(1));
      expect(
        records.single.source,
        'cognito_auth_controller._syncUserBestEffort',
      );
      expect(records.single.error, contains('TimeoutException'));
    },
  );
}
