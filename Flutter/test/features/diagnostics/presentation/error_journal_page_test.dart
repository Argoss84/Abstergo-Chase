import 'dart:convert';

import 'package:broken_veil_protocol/core/logging/error_journal.dart';
import 'package:broken_veil_protocol/core/logging/error_record.dart';
import 'package:broken_veil_protocol/features/diagnostics/presentation/error_journal_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryJournal extends ErrorJournal {
  final records = <ErrorRecord>[];

  @override
  Future<void> record(ErrorRecord record) async {
    records.add(record);
  }

  @override
  Future<List<ErrorRecord>> entries({
    String? sessionId,
    int? limit = 200,
    int offset = 0,
    bool pendingOnly = false,
    bool? anonymous,
  }) async {
    final rows = records
        .where((record) => sessionId == null || record.sessionId == sessionId)
        .skip(offset);
    return (limit == null ? rows : rows.take(limit)).toList();
  }

  @override
  Future<List<Map<String, Object?>>> sessions() async => records
      .map((entry) => entry.sessionId)
      .toSet()
      .map(
        (id) => {
          'session_id': id,
          'first_error_at': records
              .firstWhere((record) => record.sessionId == id)
              .occurredAt
              .toIso8601String(),
          'error_count': records
              .where((record) => record.sessionId == id)
              .length,
        },
      )
      .toList();

  @override
  Future<int> pendingCount() async => records.length;

  @override
  Future<void> clear({String? sessionId}) async {
    records.removeWhere(
      (entry) => sessionId == null || entry.sessionId == sessionId,
    );
  }
}

void main() {
  late _MemoryJournal journal;
  setUp(() {
    journal = _MemoryJournal();
  });
  tearDown(() async {
    await journal.close();
  });

  Future<void> showPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ErrorJournalPage(journal: journal)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a test error can be recorded and inspected without a server', (
    tester,
  ) async {
    await showPage(tester);
    expect(find.text('Aucune erreur enregistrée.'), findsOneWidget);
    await tester.tap(find.text('Vérifier la collecte'));
    await tester.pumpAndSettle();
    expect(journal.records, hasLength(1));
    expect(journal.records.single.source, 'diagnostics.test');
    expect(
      find.text('Erreur de test volontaire pour vérifier la collecte.'),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.text('Erreur de test volontaire pour vérifier la collecte.'),
    );
    await tester.tap(
      find.text('Erreur de test volontaire pour vérifier la collecte.'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Écran : /error-journal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy exports JSON and deletion requires confirmation', (
    tester,
  ) async {
    journal.records.add(
      ErrorRecord.capture(
        sessionId: 'a' * 32,
        message: 'Failure',
        source: 'test',
      ),
    );
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await showPage(tester);
    await tester.tap(find.text('Copier'));
    await tester.pumpAndSettle();
    expect((jsonDecode(clipboard!) as Map)['events'], hasLength(1));
    await tester.tap(find.text('Effacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(journal.records, hasLength(1));
    await tester.tap(find.text('Effacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Effacer').last);
    await tester.pumpAndSettle();
    expect(journal.records, isEmpty);
    expect(find.text('Aucune erreur enregistrée.'), findsOneWidget);
  });

  testWidgets('details can be reopened, selected and refreshed independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (var i = 0; i < 2; i++) {
      journal.records.add(
        ErrorRecord.capture(
          sessionId: 'a' * 32,
          message: 'Failure $i',
          source: 'test',
          error: StateError('Failure $i'),
          stackTrace: StackTrace.fromString('#0 test.call\n#1 test.run'),
        ),
      );
    }
    // A keyed route must not mix expansion booleans with text scroll offsets.
    await tester.pumpWidget(
      MaterialApp(
        home: ErrorJournalPage(
          key: const PageStorageKey('journal-route'),
          journal: journal,
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (var attempt = 0; attempt < 3; attempt++) {
      for (var i = 0; i < 2; i++) {
        final title = find.text('Failure $i');
        await tester.ensureVisible(title);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final details = find.byType(SelectableText);
        expect(details, findsOneWidget);
        await tester.ensureVisible(details);
        await tester.longPress(details);
        await tester.pumpAndSettle();
        expect(
          tester
              .state<EditableTextState>(find.byType(EditableText))
              .textEditingValue
              .selection
              .isCollapsed,
          isFalse,
        );
        await tester.ensureVisible(title);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }

    await tester.tap(find.byTooltip('Actualiser'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Failure 0'));
    await tester.tap(find.text('Failure 0'));
    await tester.pumpAndSettle();
    expect(find.textContaining('#0 test.call'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('journal remains usable on a small display with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    journal.records.add(
      ErrorRecord.capture(
        sessionId: 'a' * 32,
        message:
            'Connexion interrompue pendant la récupération de la position GPS.',
        source: 'test.gps',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: ErrorJournalPage(journal: journal),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.textContaining('Connexion interrompue'),
      200,
    );
    expect(find.textContaining('Connexion interrompue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
