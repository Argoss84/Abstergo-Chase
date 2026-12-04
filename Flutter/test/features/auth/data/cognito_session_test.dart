import 'dart:async';
import 'dart:convert';

import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _token(int expiry) =>
    'header.${base64Url.encode(utf8.encode(jsonEncode({'exp': expiry}))).replaceAll('=', '')}.signature';
Map<String, dynamic> _session(int expiry) => {
  'username': 'Agent',
  'idToken': _token(expiry),
  'accessToken': _token(expiry),
  'refreshToken': 'refresh',
  'expiresAt': expiry,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  test(
    'legacy tokens move to encrypted storage before preferences are removed',
    () async {
      SharedPreferences.setMockInitialValues({
        'auth.cognito.username': 'Agent',
        'auth.cognito.id_token': 'id',
        'auth.cognito.access_token': 'access',
        'auth.cognito.refresh_token': 'refresh',
        'auth.cognito.expires_at': 4000000000,
        'other.setting': true,
      });
      final restored = await CognitoAuthService().restoreSession();
      expect(restored?.username, 'Agent');
      final encrypted = jsonDecode(
        (await storage.read(key: 'auth.cognito.session'))!,
      );
      expect(encrypted['accessToken'], 'access');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('auth.cognito.')),
        isEmpty,
      );
      expect(prefs.getBool('other.setting'), true);
    },
  );
  test('logout clears encrypted and legacy credentials', () async {
    FlutterSecureStorage.setMockInitialValues({
      'auth.cognito.session': jsonEncode(_session(4000000000)),
    });
    final service = CognitoAuthService();
    expect(await service.restoreSession(), isNotNull);
    await service.clearSession();
    expect(await storage.read(key: 'auth.cognito.session'), null);
    expect(await service.restoreSession(), null);
  });
  test(
    'simultaneous restores refresh one expired session and persist the new tokens',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth.cognito.session': jsonEncode(_session(1)),
      });
      final response = Completer<http.Response>();
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          final service = CognitoAuthService(
            userPool: CognitoUserPool('eu-west-3_test', 'mobile-client'),
          );
          final first = service.restoreSession();
          final second = service.restoreSession();
          response.complete(
            http.Response(
              jsonEncode({
                'AuthenticationResult': {
                  'IdToken': _token(4000000000),
                  'AccessToken': _token(4000000000),
                  'ExpiresIn': 3600,
                },
              }),
              200,
            ),
          );
          final sessions = await Future.wait([first, second]);
          expect(
            sessions.every(
              (session) => session?.expiresAtEpochSeconds == 4000000000,
            ),
            true,
          );
          expect(requests, hasLength(1));
          expect(
            jsonDecode(requests.single.body)['AuthFlow'],
            'REFRESH_TOKEN_AUTH',
          );
          expect(
            jsonDecode(
              (await storage.read(key: 'auth.cognito.session'))!,
            )['refreshToken'],
            'refresh',
          );
        },
        () => MockClient((request) {
          requests.add(request);
          return response.future;
        }),
      );
    },
  );
  test('a revoked refresh token removes the local session', () async {
    FlutterSecureStorage.setMockInitialValues({
      'auth.cognito.session': jsonEncode(_session(1)),
    });
    await http.runWithClient(
      () async {
        final service = CognitoAuthService(
          userPool: CognitoUserPool('eu-west-3_test', 'mobile-client'),
        );
        expect(await service.restoreSession(), null);
        expect(await storage.read(key: 'auth.cognito.session'), null);
      },
      () => MockClient(
        (_) async => http.Response(
          '{"__type":"NotAuthorizedException","message":"revoked"}',
          400,
        ),
      ),
    );
  });
}
