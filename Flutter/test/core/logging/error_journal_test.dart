import 'dart:convert';
import 'dart:io';

import 'package:broken_veil_protocol/core/errors/global_error_handler.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/core/logging/error_journal.dart';
import 'package:broken_veil_protocol/core/logging/error_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory directory;
  final journals = <ErrorJournal>[];

  ErrorJournal journal({
    http.Client? client,
    String collectorUrl = '',
    Future<String?> Function()? token,
    bool allowHttp = true,
    bool authenticated = true,
  }) {
    final result = ErrorJournal(
      databaseFactoryOverride: databaseFactoryFfi,
      databasePath: path.join(directory.path, 'errors.db'),
      client: client,
      collectorUrl: collectorUrl,
      accessTokenProvider: token,
      isAuthenticated: () => authenticated,
      allowInsecureTransport: allowHttp,
    );
    journals.add(result);
    return result;
  }

  ErrorRecord record({
    String sessionId = 'a',
    String message = 'GPS unavailable',
  }) => ErrorRecord.capture(
    sessionId: sessionId.padRight(32, 'a'),
    source: 'test.gps',
    message: message,
    error: StateError('offline'),
    stackTrace: StackTrace.fromString('#0 test.gps'),
    route: '/game',
    appState: 'resumed',
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('abstergo-errors-');
  });
  tearDown(() async {
    await AppLogger.flush();
    AppLogger.setErrorSink(null);
    AppLogger.currentRoute = null;
    AppLogger.appState = null;
    for (final store in journals) {
      await store.close();
    }
    journals.clear();
    await directory.delete(recursive: true);
  });

  test(
    'SQLite retains errors and full stack traces after reopening, with session filtering',
    () async {
      final first = journal();
      final entry = record();
      await first.record(entry);
      await first.record(entry);
      await first.record(record(sessionId: 'b'));
      await first.close();
      journals.remove(first);
      final reopened = journal();
      final rows = await reopened.entries(sessionId: entry.sessionId);
      expect(rows, hasLength(1));
      expect(rows.single.id, entry.id);
      expect(rows.single.stackTrace, '#0 test.gps');
      expect(rows.single.route, '/game');
      expect(await reopened.sessions(), hasLength(2));
      expect(await reopened.pendingCount(), 2);
      final exported =
          jsonDecode(await reopened.exportJson(sessionId: entry.sessionId))
              as Map;
      expect(exported['events'], hasLength(1));
      await reopened.clear(sessionId: entry.sessionId);
      expect(await reopened.entries(), hasLength(1));
    },
  );

  test(
    'offline errors remain queued and are acknowledged only after a successful retry',
    () async {
      var available = false;
      var calls = 0;
      final store = journal(
        collectorUrl: 'https://errors.example.test/api/errors',
        token: () async => 'test-token',
        client: MockClient((request) async {
          calls++;
          expect(request.headers['Authorization'], 'Bearer test-token');
          if (!available) throw const SocketException('offline');
          final events = (jsonDecode(request.body) as Map)['events'] as List;
          return http.Response(
            jsonEncode({'acceptedIds': events.map((e) => e['id']).toList()}),
            202,
          );
        }),
      );
      final entry = record();
      await store.record(entry);
      await store.uploadPending();
      expect(await store.pendingCount(), 1);
      expect(store.lastUploadError, contains('offline'));
      available = true;
      await store.uploadPending();
      expect(await store.pendingCount(), 0);
      expect((await store.entries()).single.uploadedAt, isNotNull);
      expect(store.lastUploadError, isNull);
      await store.uploadPending();
      expect(calls, 2);
      expect(await store.entries(), hasLength(1));
    },
  );

  test('batching drains more than 50 errors without losing any', () async {
    final sizes = <int>[];
    final store = journal(
      collectorUrl: 'https://errors.example.test/api/errors',
      token: () async => 'test-token',
      client: MockClient((request) async {
        final events = (jsonDecode(request.body) as Map)['events'] as List;
        sizes.add(events.length);
        return http.Response(
          jsonEncode({'acceptedIds': events.map((e) => e['id']).toList()}),
          202,
        );
      }),
    );
    for (var index = 0; index < 123; index++) {
      await store.record(record(message: 'Failure $index'));
    }
    await store.uploadPending();
    expect(sizes, [50, 50, 23]);
    expect(await store.pendingCount(), 0);
    expect(await store.entries(), hasLength(123));
  });

  test(
    'authentication failures and invalid acknowledgements retain pending errors',
    () async {
      var mode = 0;
      final store = journal(
        collectorUrl: 'https://errors.example.test/api/errors',
        token: () async => 'expired-token',
        client: MockClient(
          (_) async => mode == 0
              ? http.Response('', 401)
              : http.Response(
                  jsonEncode({
                    'acceptedIds': ['f' * 32],
                  }),
                  202,
                ),
        ),
      );
      await store.record(record());
      await store.uploadPending();
      expect(await store.pendingCount(), 1);
      mode = 1;
      await store.uploadPending();
      expect(await store.pendingCount(), 1);
      expect(store.lastUploadError, contains('invalide'));
    },
  );

  test('pre-auth errors use the anonymous route and production refuses HTTP', () async {
    var calls = 0;
    final store = journal(collectorUrl: 'https://errors.example.test/api/errors', authenticated: false,
      token: () async => null, client: MockClient((request) async {
        calls++;
        expect(request.url.path, '/api/errors/anonymous');
        expect(request.headers['Authorization'], isNull);
        final events = (jsonDecode(request.body) as Map)['events'] as List;
        return http.Response(jsonEncode({'acceptedIds': events.map((e) => e['id']).toList()}), 202);
      }));
    await store.record(record());
    await store.uploadPending();
    expect(calls, 1);
    expect(await store.pendingCount(), 0);
    final insecure = journal(collectorUrl: 'http://errors.example.test/api/errors', allowHttp: false,
      client: MockClient((_) async { calls++; return http.Response('', 202); }));
    await insecure.uploadPending();
    expect(calls, 1);
    expect(insecure.lastUploadError, contains('HTTPS'));
  });

  test(
    'logger persists errors, redacts tokens and does not store routine messages',
    () async {
      final store = journal();
      AppLogger.setErrorSink(store.record);
      AppLogger.currentRoute = '/login';
      AppLogger.info('Routine information');
      AppLogger.error(
        'Login failed password=secret123',
        error: StateError('Authorization: Bearer abc.def.xyz'),
        stackTrace: StackTrace.fromString('#0 login'),
        source: 'test.login',
      );
      await AppLogger.flush();
      final row = (await store.entries()).single;
      expect(row.message, isNot(contains('secret123')));
      expect(row.error, isNot(contains('abc.def.xyz')));
      expect(row.route, '/login');
      expect(row.sessionId, AppLogger.sessionId);
      expect(row.stackTrace, '#0 login');
    },
  );

  test('a failing sink does not cause recursive or unhandled errors', () async {
    var calls = 0;
    AppLogger.setErrorSink((_) async {
      calls++;
      throw StateError('disk unavailable');
    });
    AppLogger.error('first');
    AppLogger.error('second');
    await AppLogger.flush();
    expect(calls, 2);
  });

  test(
    'global zone errors are persisted with their original stack trace',
    () async {
      final store = journal();
      AppLogger.setErrorSink(store.record);
      GlobalErrorHandler.onZoneError(
        StateError('async failure'),
        StackTrace.fromString('#0 async'),
      );
      await AppLogger.flush();
      final row = (await store.entries()).single;
      expect(row.source, 'zone.unhandled');
      expect(row.stackTrace, '#0 async');
    },
  );

  test(
    'large errors fit collector limits and redact JWTs before persistence',
    () {
      final entry = record(
        message: '${'x' * 5000} eyJheader.eyJpayload.signature',
      );
      expect(entry.message.length, lessThanOrEqualTo(4096));
      expect(
        sanitizeErrorText('eyJheader.eyJpayload.signature'),
        '[REDACTED JWT]',
      );
      expect(
        sanitizeErrorText('{"refresh_token":"sensitive"}'),
        isNot(contains('sensitive')),
      );
    },
  );
}
