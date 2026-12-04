import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/core/logging/error_record.dart';
import 'package:broken_veil_protocol/features/account/data/account_api_service.dart';
import 'package:broken_veil_protocol/features/account/presentation/account_page.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/create_lobby/application/create_lobby_controller.dart';
import 'package:broken_veil_protocol/features/create_lobby/presentation/create_lobby_page.dart';
import 'package:broken_veil_protocol/features/join_lobby/presentation/join_lobby_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends CognitoAuthController {
  _Auth() {
    username = 'Agent';
    isInitializing = false;
    isAuthenticated = true;
  }

  int tokenReads = 0;

  @override
  Future<String?> getAccessToken() async {
    tokenReads++;
    return 'test-access';
  }

  @override
  Future<String?> getCurrentUserSub() async => 'cognito-player';
}

class _MissingProfiles extends AccountApiService {
  _MissingProfiles() : super(useProduction: true, productionUrl: '');

  int calls = 0;

  @override
  Future<void> syncUser(String accessToken, {String? username}) async {
    calls++;
    throw StateError('Profiles have not been deployed');
  }

  @override
  Future<PlayerAccountProfile> getMyProfile(String accessToken) async {
    calls++;
    throw StateError('Profiles have not been deployed');
  }
}

class _Creation extends CreateLobbyController {
  @override
  Future<void> loadCurrentPosition() async {}
}

void main() {
  late _Auth auth;
  late _MissingProfiles api;
  late List<ErrorRecord> errors;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth();
    api = _MissingProfiles();
    errors = [];
    AppLogger.setErrorSink((record) async => errors.add(record));
  });

  tearDown(() async {
    await AppLogger.flush();
    AppLogger.setErrorSink(null);
    expect(api.calls, 0);
    expect(auth.tokenReads, 0);
    expect(errors, isEmpty);
    auth.dispose();
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWithValue(auth),
          accountApiServiceProvider.overrideWithValue(api),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'account shows the Cognito name without offering an unavailable save',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await show(tester, const AccountPage());
      expect(
        find.textContaining('La personnalisation du profil'),
        findsOneWidget,
      );
      final name = tester.widget<TextField>(find.byType(TextField));
      expect(name.controller!.text, 'Agent');
      expect(name.readOnly, isTrue);
      expect(find.text('Sauvegarder'), findsNothing);
      expect(find.text('Actualiser'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'creation preserves the Cognito identity without the profile API',
    (tester) async {
      final creation = _Creation();
      await show(tester, CreateLobbyPage(controllerFactory: () => creation));
      expect(creation.displayName, 'Agent');
      expect(creation.cognitoSub, 'cognito-player');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continuer'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'joining is available with the Cognito name before profiles are deployed',
    (tester) async {
      await show(tester, const JoinLobbyPage(initialCode: 'ABC123'));
      expect(find.text('Agent'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Rejoindre la partie'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
