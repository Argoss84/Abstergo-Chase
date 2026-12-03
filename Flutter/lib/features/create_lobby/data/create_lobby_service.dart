import 'package:broken_veil_protocol/shared/services/signaling_session.dart';
import 'dart:async';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';

import 'package:broken_veil_protocol/shared/services/signaling_wake_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

class CreateLobbyService {
  CreateLobbyService();

  static final CreateLobbyService instance = CreateLobbyService();
  static const String _clientVersion = 'flutter-2026.04.10';

  io.Socket? _socket;
  String? _connectedOrigin;
  String? _connectedPath;
  int _connectionRevision = 0;

  bool get isConnected => _socket?.connected == true;

  Future<void> _ensureConnected({
    required Uri serverUrl,
    required String socketPath,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final origin = serverUrl.toString();
    final sameEndpoint =
        _connectedOrigin == origin && _connectedPath == socketPath;

    if (_socket != null && _socket!.connected && sameEndpoint) {
      return;
    }

    final revision = ++_connectionRevision;
    await SignalingWakeService.instance.ensureAwake(serverUrl);
    if (revision != _connectionRevision) {
      throw StateError('Connexion annulée.');
    }

    if (_socket != null && !sameEndpoint) {
      _socket!.dispose();
      _socket = null;
    }

    if (_socket == null) {
      final socket = io.io(
        origin,
        io.OptionBuilder()
            .setPath(socketPath)
            .setTransports(<String>['websocket'])
            .setAuthFn(
              (callback) => SignalingSession.authenticate(serverUrl, callback),
            )
            .enableForceNew()
            .disableMultiplex()
            .disableAutoConnect()
            .enableReconnection()
            .build(),
      );
      _socket = socket;
      socket.on('connect_error', (error) {
        AppLogger.error(
          'Connexion au serveur impossible',
          error: error,
          source: 'create_lobby.socket.connect_error',
        );
      });
      _connectedOrigin = origin;
      _connectedPath = socketPath;
    }

    final socket = _socket!;
    if (socket.connected) {
      return;
    }

    final completer = Completer<void>();
    void onConnected(dynamic _) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    void onError(dynamic error) {
      if (!completer.isCompleted) {
        completer.completeError(Exception('Connexion impossible: $error'));
      }
    }

    socket.on('connect', onConnected);
    socket.on('connect_error', onError);
    socket.connect();

    try {
      await completer.future.timeout(timeout);
    } finally {
      socket.off('connect', onConnected);
      socket.off('connect_error', onError);
    }
  }

  void disconnect() {
    _connectionRevision++;
    _socket?.dispose();
    _socket = null;
    _connectedOrigin = null;
    _connectedPath = null;
  }

  Future<CreatedLobbySession> createLobby({
    required String playerName,
    required Uri serverUrl,
    required String socketPath,
    String? cognitoSub,
    Map<String, dynamic>? gameConfig,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final revision = _connectionRevision;
    await _ensureConnected(
      serverUrl: serverUrl,
      socketPath: socketPath,
      timeout: timeout,
    );

    if (_socket == null || _connectionRevision > revision + 1) {
      throw StateError('Création annulée.');
    }

    final completer = Completer<CreatedLobbySession>();
    final socket = _socket!;

    void completeWithError(Object error) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }

    void onMessage(dynamic data) {
      if (data is! Map) {
        return;
      }
      final type = data['type']?.toString();
      final payload = data['payload'];
      if (type == 'lobby:created' && payload is Map) {
        final code = payload['code']?.toString();
        final playerId = payload['playerId']?.toString();
        final hostId = payload['hostId']?.toString();
        if (code != null &&
            code.isNotEmpty &&
            playerId != null &&
            hostId != null &&
            !completer.isCompleted) {
          completer.complete(
            CreatedLobbySession(code: code, playerId: playerId, hostId: hostId),
          );
        }
      }
      if (type == 'lobby:error') {
        completeWithError(Exception(payload?.toString() ?? 'Erreur du salon'));
      }
    }

    void onError(dynamic error) {
      completeWithError(Exception('Erreur de connexion: $error'));
    }

    socket.on('message', onMessage);
    socket.on('error', onError);

    socket.emit('message', <String, dynamic>{
      'type': 'lobby:create',
      'payload': <String, dynamic>{
        'playerName': playerName,
        if (cognitoSub != null && cognitoSub.isNotEmpty)
          'cognitoSub': cognitoSub,
        'gameConfig': ?gameConfig,
      },
      'meta': <String, dynamic>{'clientVersion': _clientVersion},
    });

    try {
      return await completer.future.timeout(timeout);
    } finally {
      socket.off('message', onMessage);
      socket.off('error', onError);
    }
  }
}

class CreatedLobbySession {
  const CreatedLobbySession({
    required this.code,
    required this.playerId,
    required this.hostId,
  });

  final String code;
  final String playerId;
  final String hostId;
}
