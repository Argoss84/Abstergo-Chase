import 'package:broken_veil_protocol/shared/widgets/discord_community_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/url_launcher');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('Opens Discord externally from settings and after a game', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    for (final afterGame in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DiscordCommunityLink(afterGame: afterGame)),
        ),
      );
      await tester.tap(
        find.text(
          afterGame ? 'Rejouer avec la communauté' : 'Communauté Discord',
        ),
      );
      await tester.pump();
      expect(calls.last.method, 'launch');
      expect(calls.last.arguments['url'], discordCommunityUrl);
      expect(calls.last.arguments['useWebView'], false);
      expect(calls.last.arguments['useSafariVC'], false);
    }
  });

  for (final throws in [false, true]) {
    testWidgets('Shows a recoverable launcher error (exception: $throws)', (
      tester,
    ) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            if (throws) throw PlatformException(code: 'unavailable');
            return false;
          });
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DiscordCommunityLink())),
      );
      await tester.tap(find.text('Communauté Discord'));
      await tester.pumpAndSettle();
      expect(
        find.text('Impossible d’ouvrir Discord. Réessayez plus tard.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
