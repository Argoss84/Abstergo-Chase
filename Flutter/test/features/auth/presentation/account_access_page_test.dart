import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/app/router/app_router.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:broken_veil_protocol/features/auth/presentation/account_access_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:broken_veil_protocol/shared/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends CognitoAuthService {
  int registrations = 0;
  String? confirmedCode;
  @override
  bool get isConfigured => true;
  @override
  Future<bool> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    registrations++;
    return false;
  }

  @override
  Future<void> confirmSignUp({
    required String username,
    required String code,
  }) async {
    confirmedCode = code;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (!const bool.fromEnvironment('SAVE_BETA_PREVIEWS')) return;
    final config = File('.dart_tool/package_config.json').absolute;
    final packages =
        jsonDecode(await config.readAsString())['packages'] as List;
    final flutter = packages.firstWhere(
      (package) => package['name'] == 'flutter',
    );
    final root = config.uri.resolve('${flutter['rootUri']}/');
    for (final (family, filename) in [
      ('Roboto', 'roboto-regular.ttf'),
      ('MaterialIcons', 'materialicons-regular.otf'),
    ]) {
      final bytes = await File.fromUri(
        root.resolve('../../bin/cache/artifacts/material_fonts/$filename'),
      ).readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });
  final previewKey = GlobalKey();
  Future<void> preview(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SAVE_BETA_PREVIEWS')) return;
    await tester.runAsync(() async {
      final boundary =
          previewKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final screenshot = await boundary.toImage(pixelRatio: 2);
      final png = await screenshot.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/beta-previews/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png!.buffer.asUint8List());
      screenshot.dispose();
    });
  }

  for (final size in [const Size(320, 568), const Size(360, 640)]) {
    testWidgets('registration is visible without scrolling at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      final previousVersion = AppLogger.appVersion;
      AppLogger.appVersion = '1.0.21+22';
      final auth = CognitoAuthController(authService: _Auth())
        ..isInitializing = false;
      final router = buildAppRouter(auth);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        auth.dispose();
        AppLogger.appVersion = previousVersion;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWithValue(auth)],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.light(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Version 1.0.21+22').hitTestable(), findsOneWidget);
      expect(find.text('Créer un compte').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountAccessPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a new player can register, enter the email code, then return to login',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      final service = _Auth();
      final auth = CognitoAuthController(authService: service)
        ..isInitializing = false;
      final router = buildAppRouter(auth);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        auth.dispose();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWithValue(auth)],
          child: RepaintBoundary(
            key: previewKey,
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.light(),
              debugShowCheckedModeBanner: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await preview(tester, 'login');
      await tester.ensureVisible(find.text('Créer un compte'));
      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountAccessPage), findsOneWidget);
      expect(find.text('Au moins 8 caractères.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'Agent-47');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'agent@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'eight888');
      await tester.enterText(
        find.byType(TextFormField).at(3),
        'different-password',
      );
      await tester.ensureVisible(find.text('Créer mon compte'));
      await tester.tap(find.text('Créer mon compte'));
      await tester.pumpAndSettle();
      expect(service.registrations, 0);
      expect(find.text('Les mots de passe sont différents.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(3), 'eight888');
      await tester.ensureVisible(find.text('Créer mon compte'));
      await tester.tap(find.text('Créer mon compte'));
      await tester.pumpAndSettle();
      expect(service.registrations, 0);
      expect(
        find.text('Le jeu est réservé aux personnes de 13 ans et plus.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.ensureVisible(find.text('Créer mon compte'));
      await tester.tap(find.text('Créer mon compte'));
      await tester.pumpAndSettle();
      expect(service.registrations, 1);
      expect(auth.isAuthenticated, false);
      expect(find.text('Agent-47'), findsOneWidget);
      expect(find.text('Vérifiez votre e-mail'), findsOneWidget);
      expect(find.textContaining('Renvoyer un code dans'), findsOneWidget);
      await preview(tester, 'confirmation');
      await tester.enterText(find.byType(TextFormField).last, '123456');
      await tester.tap(find.text('Confirmer mon compte'));
      await tester.pumpAndSettle();
      expect(service.confirmedCode, '123456');
      expect(find.text('Se connecter'), findsOneWidget);
      expect(find.text('Agent-47'), findsOneWidget);
      expect(
        find.text('Votre e-mail est confirmé. Vous pouvez vous connecter.'),
        findsOneWidget,
      );
      expect(auth.isAuthenticated, false);
      expect(tester.takeException(), null);
    },
  );

  testWidgets(
    'returning players can open email confirmation with an empty identifier',
    (tester) async {
      final auth = CognitoAuthController(authService: _Auth())
        ..isInitializing = false;
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWithValue(auth)],
          child: const MaterialApp(
            home: AccountAccessPage(
              flow: AccountAccessFlow.signUp,
              confirmation: true,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextFormField).first, 'Agent-47');
      expect(find.text('Agent-47'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byType(TextFormField).first,
                matching: find.byType(TextField),
              ),
            )
            .readOnly,
        false,
      );
      expect(tester.takeException(), null);
    },
  );
}
