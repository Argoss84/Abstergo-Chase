class AppRuntimeConfig {
  const AppRuntimeConfig._();

  // Dedicated MySQL/MariaDB error collector. Empty keeps local logging only.
  static const String errorCollectorUrl = String.fromEnvironment(
    'ERROR_COLLECTOR_URL',
  );
  static const String errorReportingEnvironment = String.fromEnvironment(
    'ERROR_REPORTING_ENVIRONMENT',
    defaultValue: bool.fromEnvironment('dart.vm.product')
        ? 'production'
        : 'development',
  );
  static const String appVersion = String.fromEnvironment('APP_VERSION');

  // Intervalle de publication des mises a jour temps reel.
  static const int gameRealtimeRefreshIntervalMs = 1000;

  // Cognito configuration (inject via --dart-define at build/run time).
  static const String cognitoUserPoolId = String.fromEnvironment(
    'COGNITO_USER_POOL_ID',
    defaultValue: '',
  );
  static const String cognitoClientId = String.fromEnvironment(
    'COGNITO_CLIENT_ID',
    defaultValue: '',
  );
  static const String cognitoRegion = String.fromEnvironment(
    'COGNITO_REGION',
    defaultValue: 'eu-west-3',
  );
  static const String cognitoDomain = String.fromEnvironment(
    'COGNITO_DOMAIN',
    defaultValue: '',
  );
  static const String cognitoRedirectUri = String.fromEnvironment(
    'COGNITO_REDIRECT_URI',
    defaultValue: 'com.brokenveilprotocol.app://oauth/callback',
  );
  static const String cognitoLogoutRedirectUri = String.fromEnvironment(
    'COGNITO_LOGOUT_REDIRECT_URI',
    defaultValue: 'com.brokenveilprotocol.app://oauth/signout',
  );

  static const String ownedTurnHosts = String.fromEnvironment(
    'VOICE_OWNED_TURN_HOSTS', defaultValue: '35.181.228.185',
  );

  // Signaling + voice network configuration.
  static const String signalingProductionUrl = String.fromEnvironment(
    'SIGNALING_PRODUCTION_URL',
    defaultValue: 'https://signaling.brokenveilprotocol.fr',
  );
  static const String signalingDevelopmentUrl = String.fromEnvironment(
    'SIGNALING_DEVELOPMENT_URL',
    defaultValue: 'http://10.0.2.2:5174',
  );
  static const String socketPath = String.fromEnvironment(
    'SIGNALING_SOCKET_PATH',
    defaultValue: '/socket.io',
  );
  static const String defaultStunUrl = String.fromEnvironment(
    'VOICE_STUN_URL',
    defaultValue: 'stun:35.181.228.185:3478',
  );
  static const String signalingWakeUrl = String.fromEnvironment(
    'SIGNALING_WAKE_URL',
    defaultValue: '',
  );
  static const String signalingWakeToken = String.fromEnvironment(
    'SIGNALING_WAKE_TOKEN',
    defaultValue: '',
  );

  // Optional ServerBDD profile API. Enable production after deployment.
  static const String serverBddProductionUrl = String.fromEnvironment(
    'SERVERBDD_PRODUCTION_URL',
  );
  static const String serverBddDevelopmentUrl = String.fromEnvironment(
    'SERVERBDD_DEVELOPMENT_URL',
    defaultValue: 'http://10.0.2.2:5175',
  );
}
