import 'package:amazon_cognito_identity_dart_2/cognito.dart';

const minimumPasswordLength = 8;
const maximumPasswordLength = 256;

bool needsEmailConfirmation(Object error) {
  return error is CognitoUserConfirmationNecessaryException ||
      error.toString().contains('UserNotConfirmedException');
}

String friendlyAuthError(Object error) {
  final text = error.toString().toLowerCase();
  if (needsEmailConfirmation(error)) {
    return 'Confirmez votre adresse e-mail avec le code reçu avant de vous connecter.';
  }
  if (text.contains('usernameexistsexception')) {
    return 'Ce nom de joueur est déjà utilisé. Choisissez-en un autre ou connectez-vous.';
  }
  if (text.contains('aliasexistsexception')) {
    return 'Cette adresse e-mail est déjà associée à un compte. Connectez-vous ou réinitialisez votre mot de passe.';
  }
  if (text.contains('codemismatchexception')) {
    return 'Le code est incorrect. Vérifiez le dernier e-mail reçu.';
  }
  if (text.contains('expiredcodeexception')) {
    return 'Le code a expiré. Demandez un nouveau code.';
  }
  if (text.contains('invalidpasswordexception')) {
    return 'Choisissez un mot de passe d’au moins $minimumPasswordLength caractères.';
  }
  if (text.contains('limitexceededexception') ||
      text.contains('toomanyrequestsexception') ||
      text.contains('toomanyfailedattemptsexception')) {
    return 'Trop de tentatives. Patientez quelques minutes avant de réessayer.';
  }
  if (text.contains('notauthorizedexception') ||
      text.contains('usernotfoundexception')) {
    return 'Le nom de joueur, l’e-mail ou le mot de passe est incorrect.';
  }
  if (text.contains('invalidparameterexception')) {
    if (text.contains('invalid email address')) {
      return 'Cette adresse e-mail n’est pas acceptée. Vérifiez son format ou ressaisissez-la.';
    }
    if (text.contains('no registered/verified email or phone_number')) {
      return 'Pour récupérer ce compte, son adresse e-mail doit être confirmée.';
    }
    return 'Certaines informations ne sont pas acceptées. Vérifiez les champs et réessayez.';
  }
  if (text.contains('socketexception') ||
      text.contains('timeout') ||
      text.contains('clientexception')) {
    return 'Connexion impossible. Vérifiez votre accès Internet et réessayez.';
  }
  if (text.contains('codenotdelivered') ||
      text.contains('codedeliveryfailure')) {
    return 'L’e-mail n’a pas pu être envoyé. Réessayez dans un instant.';
  }
  return 'L’opération a échoué. Réessayez dans un instant.';
}

String? validatePlayerName(String? value) {
  final name = value?.trim() ?? '';
  if (!RegExp(r'^[a-zA-Z0-9_-]{3,32}$').hasMatch(name)) {
    return '3 à 32 lettres, chiffres, tirets ou traits de soulignement.';
  }
  return null;
}

String normalizeEmail(String value) => value
    // Formatting marks can be pasted from a message without being visible in
    // the field. Use the same address for local validation and the AWS request.
    .replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]'), '')
    .trim();

String? validateEmail(String? value) {
  final email = normalizeEmail(value ?? '');
  final parts = email.split('@');
  if (parts.length != 2 || email.length > 254) {
    return 'Saisissez une adresse e-mail valide.';
  }
  final local = parts[0];
  final domain = parts[1];
  final labels = domain.split('.');
  final validLocal = RegExp(r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+$");
  final validLabel = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
  if (local.isEmpty ||
      local.length > 64 ||
      !validLocal.hasMatch(local) ||
      local.startsWith('.') ||
      local.endsWith('.') ||
      local.contains('..') ||
      domain.length > 253 ||
      labels.length < 2 ||
      labels.any((label) => !validLabel.hasMatch(label))) {
    return 'Saisissez une adresse e-mail valide.';
  }
  return null;
}

String? validateNewPassword(String? value) {
  final password = value ?? '';
  if (password.length < minimumPasswordLength ||
      password.length > maximumPasswordLength ||
      password.trim().isEmpty) {
    return 'Utilisez entre $minimumPasswordLength et $maximumPasswordLength caractères.';
  }
  return null;
}
