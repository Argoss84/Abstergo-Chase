import 'dart:convert';

import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:broken_veil_protocol/features/auth/data/cognito_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'signup sends a normalized email and an unchanged eight-character password',
    () async {
      final requests = <http.Request>[];
      final confirmed = await http.runWithClient(
        () =>
            CognitoAuthService(
              userPool: CognitoUserPool('eu-west-3_test', 'mobile-client'),
            ).signUp(
              username: ' Agent-47 ',
              email: ' \u200eAgent+beta@\u200bexample.com\u200f ',
              password: 'eight888',
            ),
        () => MockClient((request) async {
          requests.add(request);
          return http.Response(jsonEncode({'UserConfirmed': false}), 200);
        }),
      );
      expect(confirmed, isFalse);
      expect(requests, hasLength(1));
      expect(requests.single.headers['x-amz-target'], endsWith('.SignUp'));
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['Username'], 'Agent-47');
      expect(body['Password'], 'eight888');
      expect(body['UserAttributes'], [
        {'Name': 'email', 'Value': 'Agent+beta@example.com'},
      ]);
    },
  );

  test(
    'signup rejects an invalid email without sending an AWS request',
    () async {
      var requests = 0;
      await http.runWithClient(
        () async {
          final service = CognitoAuthService(
            userPool: CognitoUserPool('eu-west-3_test', 'mobile-client'),
          );
          await expectLater(
            service.signUp(
              username: 'Agent-47',
              email: 'agent@example..com',
              password: 'eight888',
            ),
            throwsA(isA<CognitoClientException>()),
          );
        },
        () => MockClient((request) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );
      expect(requests, 0);
    },
  );
}
