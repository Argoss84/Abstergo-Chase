import 'package:broken_veil_protocol/app/config/app_runtime_config.dart';
import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/account/presentation/account_page.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Auth extends CognitoAuthController {
  _Auth() {
    username = 'Agent';
    isAuthenticated = true;
    isInitializing = false;
  }

  int tokenReads = 0;

  @override
  Future<String?> getAccessToken() async {
    tokenReads++;
    return 'test-access';
  }
}

void main() {
  // Run with --dart-define=SERVERBDD_PRODUCTION_URL= to reproduce the debug
  // APK's actual beta configuration without overriding the profile provider.
  final betaProfilesDisabled =
      const bool.hasEnvironment('SERVERBDD_PRODUCTION_URL') &&
      AppRuntimeConfig.serverBddProductionUrl.isEmpty;

  test(
    'release configuration routes profile reads and writes to o2switch',
    () async {
      final requests = <http.Request>[];
      final api = AccountApiService();
      expect(api.isConfigured, isTrue);
      await http.runWithClient(
        () async {
          await api.syncUser('test-access', username: 'Agent');
          final profile = await api.getMyProfile('test-access');
          expect(profile.displayName, 'Agent o2switch');
          await api.updateMyProfile(
            'test-access',
            username: 'Agent',
            displayName: 'Agent o2switch',
            avatarUrl: '',
            bio: '',
            region: '',
          );
        },
        () => MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"user":{"id":"1","cognito_sub":"test-sub","username":"Agent","display_name":"Agent o2switch"}}',
            200,
          );
        }),
      );
      expect(requests.map((request) => request.method), [
        'POST',
        'GET',
        'PATCH',
      ]);
      expect(requests.map((request) => request.url.toString()), [
        'https://brokenveilprotocol.fr/player-api/api/auth/sync',
        'https://brokenveilprotocol.fr/player-api/api/users/me',
        'https://brokenveilprotocol.fr/player-api/api/users/me',
      ]);
      expect(
        requests.every(
          (request) => request.headers['Authorization'] == 'Bearer test-access',
        ),
        isTrue,
      );
    },
    skip: AppRuntimeConfig.serverBddProductionUrl.isEmpty,
  );

  test(
    'an empty beta profile URL never sends a token to a local server',
    () async {
      var requests = 0;
      final api = AccountApiService();
      expect(api.isConfigured, isFalse);
      await http.runWithClient(
        () async {
          await expectLater(
            api.syncUser('test-access'),
            throwsA(isA<ProfileServiceNotConfiguredException>()),
          );
          await expectLater(
            api.getMyProfile('test-access'),
            throwsA(isA<ProfileServiceNotConfiguredException>()),
          );
        },
        () => MockClient((_) async {
          requests++;
          throw StateError('No profile server is configured for this beta');
        }),
      );
      expect(requests, 0);
    },
    skip: !betaProfilesDisabled,
  );

  testWidgets(
    'the real beta profile provider displays the Cognito account without an error',
    (tester) async {
      final auth = _Auth();
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWithValue(auth)],
          child: const MaterialApp(home: AccountPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(auth.tokenReads, 0);
      expect(find.textContaining('Profil indisponible'), findsNothing);
      expect(
        find.textContaining('La personnalisation du profil'),
        findsOneWidget,
      );
      final name = tester.widget<TextField>(find.byType(TextField));
      expect(name.controller!.text, 'Agent');
      expect(name.readOnly, isTrue);
      expect(find.text('Sauvegarder'), findsNothing);
      expect(find.text('Actualiser'), findsNothing);
      expect(find.text('Supprimer mon compte'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: !betaProfilesDisabled,
  );
}
