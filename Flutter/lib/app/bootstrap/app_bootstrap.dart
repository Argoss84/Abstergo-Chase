import 'dart:async';

import 'package:broken_veil_protocol/app/app.dart';
import 'package:broken_veil_protocol/core/errors/global_error_handler.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/core/logging/error_journal.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

void bootstrapApp() {
  runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    final journal = ErrorJournal.instance;
    AppLogger.setErrorSink(journal.record);
    GlobalErrorHandler.initialize();
    if (AppLogger.appVersion.isEmpty) {
      try {
        final info = await PackageInfo.fromPlatform();
        AppLogger.appVersion = '${info.version}+${info.buildNumber}';
      } catch (error, stackTrace) {
        AppLogger.error(
          'Version de l’application indisponible',
          error: error,
          stackTrace: stackTrace,
          source: 'bootstrap.package_info',
        );
      }
    }
    try {
      await journal.initialize(
        accessTokenProvider: CognitoAuthService().getAccessToken,
      );
    } catch (_) {
      debugPrint('Le journal local est indisponible ; le démarrage continue.');
    }
    runApp(const ProviderScope(child: BrokenVeilProtocolApp()));
  }, GlobalErrorHandler.onZoneError);
}
