import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:broken_veil_protocol/features/auth/domain/auth_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new passwords accept eight characters and reject seven', () {
    expect(validateNewPassword('seven77'), isNotNull);
    expect(validateNewPassword('eight888'), isNull);
    expect(validateNewPassword('a longer passphrase'), isNull);
    expect(validateNewPassword('        '), isNotNull);
    expect(validateNewPassword('x' * 257), isNotNull);
  });

  test('pasted email formatting marks do not reach Cognito', () {
    const pasted = ' \u200eAgent+beta@\u200bexample.com\u200f ';
    expect(normalizeEmail(pasted), 'Agent+beta@example.com');
    expect(validateEmail(pasted), isNull);
    expect(validateEmail('agent@sub.example.com'), isNull);
  });

  test('malformed email addresses are rejected before submission', () {
    for (final email in [
      'agent@example..com',
      'agent@-example.com',
      '.agent@example.com',
      'agent..test@example.com',
      'agent@example.com,',
      'agent name@example.com',
      'agent@ex\u0430mple.com',
    ]) {
      expect(validateEmail(email), isNotNull, reason: email);
    }
  });

  test('email errors do not suggest recovering an unconfirmed account', () {
    final message = friendlyAuthError(
      CognitoClientException(
        'Invalid email address format.',
        code: 'InvalidParameterException',
      ),
    );
    expect(message, contains('adresse e-mail'));
    expect(message, isNot(contains('récupérer')));
    expect(message, isNot(contains('confirmée')));
  });

  test('password rejection displays the current eight-character minimum', () {
    expect(
      friendlyAuthError(
        CognitoClientException(
          'Password too short.',
          code: 'InvalidPasswordException',
        ),
      ),
      contains('8 caractères'),
    );
  });
}
