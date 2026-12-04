import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'dart:convert';

import 'package:broken_veil_protocol/app/config/app_runtime_config.dart';
import 'package:broken_veil_protocol/features/auth/domain/auth_messages.dart';
import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CognitoAuthSession {
  const CognitoAuthSession({
    required this.username,
    required this.idToken,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAtEpochSeconds,
  });

  final String username;
  final String idToken;
  final String accessToken;
  final String refreshToken;
  final int expiresAtEpochSeconds;
}

class CognitoAuthService {
  CognitoAuthService({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    CognitoUserPool? userPool,
  }) : _storage = storage,
       _configuredPool = userPool;

  final FlutterSecureStorage _storage;
  final CognitoUserPool? _configuredPool;
  static const _kSecureSession = 'auth.cognito.session';
  Future<CognitoAuthSession?>? _restoring;
  int _sessionEpoch = 0;
  static const _kUsername = 'auth.cognito.username';
  static const _kIdToken = 'auth.cognito.id_token';
  static const _kAccessToken = 'auth.cognito.access_token';
  static const _kRefreshToken = 'auth.cognito.refresh_token';
  static const _kExpiresAt = 'auth.cognito.expires_at';

  final FlutterAppAuth _appAuth = const FlutterAppAuth();

  bool get isConfigured =>
      _configuredPool != null ||
      (AppRuntimeConfig.cognitoUserPoolId.isNotEmpty &&
          AppRuntimeConfig.cognitoClientId.isNotEmpty);
  bool get isHostedUiConfigured =>
      isConfigured && AppRuntimeConfig.cognitoDomain.isNotEmpty;

  CognitoUserPool _userPool() {
    if (_configuredPool != null) return _configuredPool;
    if (!isConfigured) {
      throw StateError('Le service de connexion est indisponible.');
    }
    return CognitoUserPool(
      AppRuntimeConfig.cognitoUserPoolId,
      AppRuntimeConfig.cognitoClientId,
    );
  }

  Future<bool> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    final normalizedEmail = normalizeEmail(email);
    if (validateEmail(normalizedEmail) != null) {
      throw CognitoClientException(
        'Invalid email address format.',
        code: 'InvalidParameterException',
      );
    }
    final result = await _userPool().signUp(
      username.trim(),
      password,
      userAttributes: [AttributeArg(name: 'email', value: normalizedEmail)],
    );
    return result.userConfirmed == true;
  }

  Future<void> confirmSignUp({
    required String username,
    required String code,
  }) async {
    // Never transfer an existing user's email alias to a new account.
    await CognitoUser(
      username.trim(),
      _userPool(),
    ).confirmRegistration(code.trim(), forceAliasCreation: false);
  }

  Future<void> resendSignUpCode(String username) async {
    await CognitoUser(username.trim(), _userPool()).resendConfirmationCode();
  }

  Future<void> requestPasswordReset(String username) async {
    await CognitoUser(username.trim(), _userPool()).forgotPassword();
  }

  Future<void> confirmPasswordReset({
    required String username,
    required String code,
    required String password,
  }) async {
    await CognitoUser(
      username.trim(),
      _userPool(),
    ).confirmPassword(code.trim(), password);
  }

  Future<CognitoAuthSession?> restoreSession() =>
      _restoring ??= _restoreSession().whenComplete(() => _restoring = null);

  Future<CognitoAuthSession?> _restoreSession() async {
    final epoch = _sessionEpoch;
    final stored = await _storage.read(key: _kSecureSession);
    if (stored != null) {
      final data = jsonDecode(stored) as Map<String, dynamic>;
      return _restoreOrRefresh(
        CognitoAuthSession(
          username: data['username'] as String,
          idToken: data['idToken'] as String,
          accessToken: data['accessToken'] as String,
          refreshToken: data['refreshToken'] as String,
          expiresAtEpochSeconds: data['expiresAt'] as int,
        ),
        epoch,
      );
    }
    // Migrate existing installations only after the encrypted write succeeds.
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString(_kUsername);
    final idToken = prefs.getString(_kIdToken);
    final accessToken = prefs.getString(_kAccessToken);
    final refreshToken = prefs.getString(_kRefreshToken);
    final expiresAt = prefs.getInt(_kExpiresAt);

    if (username == null ||
        idToken == null ||
        accessToken == null ||
        refreshToken == null ||
        expiresAt == null) {
      return null;
    }
    final legacy = CognitoAuthSession(
      username: username,
      idToken: idToken,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAtEpochSeconds: expiresAt,
    );
    if (epoch != _sessionEpoch) return null;
    await _saveSession(legacy);
    return _restoreOrRefresh(legacy, epoch);
  }

  Future<CognitoAuthSession?> _restoreOrRefresh(
    CognitoAuthSession saved,
    int epoch,
  ) async {
    if (epoch != _sessionEpoch) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (saved.expiresAtEpochSeconds > now + 30) return saved;
    if (saved.refreshToken.isEmpty) {
      await clearSession();
      return null;
    }
    try {
      final refreshed = await CognitoUser(saved.username, _userPool())
          .refreshSession(CognitoRefreshToken(saved.refreshToken))
          .timeout(const Duration(seconds: 15));
      if (refreshed == null || epoch != _sessionEpoch) return null;
      final access = refreshed.accessToken.jwtToken!;
      final session = CognitoAuthSession(
        username: saved.username,
        idToken: refreshed.idToken.jwtToken!,
        accessToken: access,
        refreshToken: refreshed.refreshToken?.token ?? saved.refreshToken,
        expiresAtEpochSeconds: _extractExpiryEpochSeconds(access),
      );
      await _saveSession(session);
      return session;
    } on CognitoClientException catch (error) {
      if (error.code == 'NotAuthorizedException' ||
          error.code == 'UserNotFoundException') {
        await clearSession();
        return null;
      }
      rethrow;
    }
  }

  Future<CognitoAuthSession> signIn({
    required String username,
    required String password,
  }) async {
    if (!isConfigured) {
      throw Exception(
        'Cognito non configuré. Définissez COGNITO_USER_POOL_ID et COGNITO_CLIENT_ID.',
      );
    }
    final userPool = _userPool();
    final user = CognitoUser(username.trim(), userPool);
    final auth = AuthenticationDetails(
      username: username.trim(),
      password: password,
    );
    final session = await user.authenticateUser(auth);
    if (session == null) {
      throw Exception('Session Cognito invalide.');
    }
    final idToken = session.idToken.jwtToken;
    final accessToken = session.accessToken.jwtToken;
    final refreshToken = session.refreshToken?.token ?? '';
    if (idToken == null || accessToken == null) {
      throw Exception('Tokens Cognito manquants.');
    }
    final expiresAt = _extractExpiryEpochSeconds(accessToken);
    final authSession = CognitoAuthSession(
      username: username.trim(),
      idToken: idToken,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAtEpochSeconds: expiresAt,
    );
    await _saveSession(authSession);
    return authSession;
  }

  Future<CognitoAuthSession> signInWithGoogle() async {
    if (!isHostedUiConfigured) {
      throw Exception(
        'Hosted UI Cognito non configuré. Définissez COGNITO_DOMAIN.',
      );
    }

    final normalizedDomain = AppRuntimeConfig.cognitoDomain.endsWith('/')
        ? AppRuntimeConfig.cognitoDomain.substring(
            0,
            AppRuntimeConfig.cognitoDomain.length - 1,
          )
        : AppRuntimeConfig.cognitoDomain;

    final result = await _appAuth.authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        AppRuntimeConfig.cognitoClientId,
        AppRuntimeConfig.cognitoRedirectUri,
        issuer:
            'https://cognito-idp.${AppRuntimeConfig.cognitoRegion}.amazonaws.com/'
            '${AppRuntimeConfig.cognitoUserPoolId}',
        scopes: const ['openid', 'email', 'profile'],
        additionalParameters: const {'identity_provider': 'Google'},
        serviceConfiguration: AuthorizationServiceConfiguration(
          authorizationEndpoint: '$normalizedDomain/oauth2/authorize',
          tokenEndpoint: '$normalizedDomain/oauth2/token',
          endSessionEndpoint: '$normalizedDomain/logout',
        ),
      ),
    );

    if (result.idToken == null || result.accessToken == null) {
      throw Exception('Echec de la connexion Google via Cognito.');
    }
    final expiry = result.accessTokenExpirationDateTime;
    if (expiry == null) {
      throw Exception('Echec de la connexion Google via Cognito.');
    }

    final username = _extractUsernameFromIdToken(result.idToken!) ?? 'google';
    final session = CognitoAuthSession(
      username: username,
      idToken: result.idToken!,
      accessToken: result.accessToken!,
      refreshToken: result.refreshToken ?? '',
      expiresAtEpochSeconds: expiry.millisecondsSinceEpoch ~/ 1000,
    );
    await _saveSession(session);
    return session;
  }

  Future<void> clearSession() async {
    _sessionEpoch++;
    await _storage.delete(key: _kSecureSession);
    await _clearLegacySession();
  }

  Future<void> deleteAccount() async {
    final token = await getAccessToken();
    if (token == null) {
      throw StateError('Reconnectez-vous avant de supprimer le compte.');
    }
    await _userPool().client!.request('DeleteUser', {'AccessToken': token});
    await clearSession();
  }

  Future<void> _clearLegacySession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUsername);
    await prefs.remove(_kIdToken);
    await prefs.remove(_kAccessToken);
    await prefs.remove(_kRefreshToken);
    await prefs.remove(_kExpiresAt);
  }

  Future<String?> getAccessToken() async {
    final session = await restoreSession();
    return session?.accessToken;
  }

  Future<String?> getCurrentUserSub() async {
    final session = await restoreSession();
    if (session == null) return null;
    return _extractSubjectFromIdToken(session.idToken);
  }

  Future<void> _saveSession(CognitoAuthSession session) async {
    await _storage.write(
      key: _kSecureSession,
      value: jsonEncode({
        'username': session.username,
        'idToken': session.idToken,
        'accessToken': session.accessToken,
        'refreshToken': session.refreshToken,
        'expiresAt': session.expiresAtEpochSeconds,
      }),
    );
    await _clearLegacySession();
  }

  int _extractExpiryEpochSeconds(String jwt) {
    final parts = jwt.split('.');
    if (parts.length < 2) {
      throw Exception('Token Cognito invalide.');
    }
    final payload = parts[1];
    final normalized = base64Url.normalize(payload);
    final decoded = utf8.decode(base64Url.decode(normalized));
    final json = jsonDecode(decoded);
    if (json is! Map || json['exp'] == null) {
      throw Exception('Token Cognito sans expiration.');
    }
    return int.tryParse(json['exp'].toString()) ?? 0;
  }

  String? _extractUsernameFromIdToken(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length < 2) {
        return null;
      }
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is! Map) {
        return null;
      }
      final email = json['email']?.toString().trim();
      if (email != null && email.isNotEmpty) {
        return email;
      }
      final preferredUsername = json['preferred_username']?.toString().trim();
      if (preferredUsername != null && preferredUsername.isNotEmpty) {
        return preferredUsername;
      }
      final subject = json['sub']?.toString().trim();
      if (subject != null && subject.isNotEmpty) {
        return subject;
      }
      return null;
    } catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_service._extractUsernameFromIdToken',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_service._extractUsernameFromIdToken',
      );
      return null;
    }
  }

  String? _extractSubjectFromIdToken(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length < 2) return null;
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is! Map) return null;
      final subject = json['sub']?.toString().trim();
      if (subject == null || subject.isEmpty) return null;
      return subject;
    } catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : cognito_auth_service._extractSubjectFromIdToken',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'cognito_auth_service._extractSubjectFromIdToken',
      );
      return null;
    }
  }
}
