import 'package:broken_veil_protocol/shared/services/signaling_session.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'dart:async';

import 'package:broken_veil_protocol/shared/services/signaling_wake_service.dart';
import 'package:broken_veil_protocol/shared/utils/signaling_error_message.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

class LobbySocketService {
  LobbySocketService();
  static const String _clientVersion = 'flutter-2026.04.10';

  io.Socket? _socket;
  String? _connectedOrigin;
  String? _connectedPath;
  StreamController<Map<String, dynamic>>? _messageController;
  bool _hasConnectedAtLeastOnce = false;
  bool _disposed = false;
  int _connectionRevision = 0;

  Stream<Map<String, dynamic>> get messages {
    _messageController ??= StreamController<Map<String, dynamic>>.broadcast();
    return _messageController!.stream;
  }

  bool get isConnected => _socket?.connected == true;

  void _emitReconnected() {
    _messageController?.add(const <String, dynamic>{
      'type': 'socket:reconnected',
      'payload': <String, dynamic>{},
    });
  }

  Future<void> connect({
    required Uri serverUrl,
    required String socketPath,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_disposed) throw StateError('Connexion fermée.');
    _messageController ??= StreamController<Map<String, dynamic>>.broadcast();
    final origin = serverUrl.toString();
    final sameEndpoint =
        _connectedOrigin == origin && _connectedPath == socketPath;

    if (_socket != null && _socket!.connected && sameEndpoint) {
      return;
    }

    final revision = ++_connectionRevision;
    await SignalingWakeService.instance.ensureAwake(serverUrl);
    if (_disposed || revision != _connectionRevision) {
      throw StateError('Connexion annulée.');
    }

    if (_socket != null && !sameEndpoint) {
      _socket!.dispose();
      _socket = null;
      _hasConnectedAtLeastOnce = false;
    }

    if (_socket == null) {
      _socket = io.io(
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
      _connectedOrigin = origin;
      _connectedPath = socketPath;
      _hasConnectedAtLeastOnce = false;
      _socket!.on('connect_error', (error) {
        AppLogger.error(
          'Connexion au salon impossible',
          error: error,
          source: 'lobby.socket.connect_error',
        );
      });
      _socket!.on('message', (data) {
        if (data is Map) {
          final normalized = Map<String, dynamic>.from(
            data.map((key, value) => MapEntry(key.toString(), value)),
          );
          _messageController?.add(normalized);
        }
      });
      _socket!.on('connect', (_) {
        if (_hasConnectedAtLeastOnce) {
          _emitReconnected();
        }
        _hasConnectedAtLeastOnce = true;
      });
      _socket!.on('reconnect', (_) {
        _hasConnectedAtLeastOnce = true;
        _emitReconnected();
      });
      _socket!.on('disconnect', (_) {
        _messageController?.add(const <String, dynamic>{
          'type': 'socket:disconnected',
          'payload': <String, dynamic>{},
        });
      });
    }

    final socket = _socket!;
    if (socket.connected) {
      return;
    }

    final completer = Completer<void>();
    void onConnect(dynamic _) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    void onError(dynamic error) {
      if (!completer.isCompleted) {
        completer.completeError(Exception('Connexion impossible: $error'));
      }
    }

    socket.on('connect', onConnect);
    socket.on('connect_error', onError);
    socket.connect();

    try {
      await completer.future.timeout(timeout);
    } finally {
      socket.off('connect', onConnect);
      socket.off('connect_error', onError);
    }
  }

  Future<JoinLobbyResult> joinLobby({
    required String code,
    required String playerName,
    String? cognitoSub,
    String? previousPlayerId,
    bool reconnectAsHost = false,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw Exception('Connexion au salon indisponible.');
    }
    final wait = Completer<JoinLobbyResult>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    sub = messages.listen((event) {
      final type = event['type']?.toString();
      final payload = event['payload'];
      if (type == 'lobby:error') {
        if (!wait.isCompleted) {
          wait.completeError(
            Exception(
              signalingErrorMessage(payload, fallback: 'Erreur du salon'),
            ),
          );
        }
      }
      if (type == 'lobby:joined' && payload is Map) {
        final joinedCode = payload['code']?.toString();
        final playerId = payload['playerId']?.toString();
        final hostId = payload['hostId']?.toString();
        if (joinedCode != null && playerId != null && hostId != null) {
          if (!wait.isCompleted) {
            wait.complete(
              JoinLobbyResult(
                code: joinedCode,
                playerId: playerId,
                hostId: hostId,
              ),
            );
          }
        }
      }
    });

    final envelope = reconnectAsHost
        ? <String, dynamic>{
            'type': 'lobby:rejoin-host',
            'payload': <String, dynamic>{
              'code': code.toUpperCase(),
              'playerName': playerName,
              'playerId': previousPlayerId,
              if (cognitoSub != null && cognitoSub.isNotEmpty)
                'cognitoSub': cognitoSub,
            },
          }
        : <String, dynamic>{
            'type': 'lobby:join',
            'payload': <String, dynamic>{
              'code': code.toUpperCase(),
              'playerName': playerName,
              if (cognitoSub != null && cognitoSub.isNotEmpty)
                'cognitoSub': cognitoSub,
              if (previousPlayerId != null && previousPlayerId.isNotEmpty)
                'oldPlayerId': previousPlayerId,
            },
          };
    _emitMessage(envelope);

    try {
      return await wait.future.timeout(timeout);
    } finally {
      await sub.cancel();
    }
  }

  Future<SessionDestination> lookupSession({
    required String code,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (!isConnected) {
      throw StateError('Connexion au serveur indisponible.');
    }
    final normalizedCode = code.trim().toUpperCase();
    final requestId = _newRequestId();
    final wait = Completer<SessionDestination>();
    final subscription = messages.listen(
      (event) {
        if (event['type'] != 'session:resolved') return;
        final payload = event['payload'];
        if (payload is! Map ||
            payload['requestId'] != requestId ||
            payload['code'] != normalizedCode ||
            wait.isCompleted) {
          return;
        }
        final destination = switch (payload['destination']) {
          'lobby' => SessionDestination.lobby,
          'game' => SessionDestination.game,
          'notFound' => SessionDestination.notFound,
          _ => null,
        };
        if (destination == null) {
          wait.completeError(StateError('Réponse du serveur invalide.'));
        } else {
          wait.complete(destination);
        }
      },
      onDone: () {
        if (!wait.isCompleted) {
          wait.completeError(StateError('Recherche annulée.'));
        }
      },
    );
    _emitMessage(<String, dynamic>{
      'type': 'session:lookup',
      'payload': <String, dynamic>{
        'code': normalizedCode,
        'requestId': requestId,
      },
    });
    try {
      return await wait.future.timeout(timeout);
    } finally {
      await subscription.cancel();
    }
  }

  void sendLobbyChat(String text) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:chat',
      'payload': <String, dynamic>{'text': text},
    });
  }

  void sendRoleUpdate({required String playerId, required String? role}) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:role-update-request',
      'payload': <String, dynamic>{
        'playerId': playerId,
        'role': role,
        'requestId': _newRequestId(),
      },
    });
  }

  void sendLobbyConfigUpdate({required Map<String, dynamic> gameConfig}) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:config-update-request',
      'payload': <String, dynamic>{
        'gameConfig': gameConfig,
        'requestId': _newRequestId(),
      },
    });
  }

  Future<void> sendWebRtcSignal({
    required String targetId,
    required Map<String, dynamic> signal,
  }) async {
    _emitMessage(<String, dynamic>{
      'type': 'webrtc:signal',
      'payload': <String, dynamic>{
        'targetId': targetId,
        'signal': signal,
        'channel': 'voice',
      },
    });
  }

  Future<TurnCredentialsResult?> requestTurnCredentials({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_disposed || _socket?.connected != true) return null;
    final wait = Completer<TurnCredentialsResult?>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    final requestId = _newRequestId();
    sub = messages.listen((event) {
      final type = event['type']?.toString();
      if (type != 'turn:credentials') return;
      final payload = event['payload'];
      if (payload is! Map) return;
      if (payload['requestId']?.toString() != requestId) return;
      final urlsRaw = payload['urls'];
      final urls = urlsRaw is List
          ? urlsRaw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const <String>[];
      final username = payload['username']?.toString();
      final credential = payload['credential']?.toString();
      if (!wait.isCompleted) {
        wait.complete(
          TurnCredentialsResult(
            urls: urls,
            username: username,
            credential: credential,
          ),
        );
      }
    });
    _emitMessage(<String, dynamic>{
      'type': 'turn:credentials-request',
      'payload': <String, dynamic>{'requestId': requestId},
    });
    try {
      return await wait.future.timeout(timeout);
    } catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : lobby_socket_service.requestTurnCredentials',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'lobby_socket_service.requestTurnCredentials',
      );
      return null;
    } finally {
      await sub.cancel();
    }
  }

  void requestLatestState({
    String? code,
    String? oldPlayerId,
    String? cognitoSub,
  }) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:request-resync',
      'payload': <String, dynamic>{
        if (code != null && code.isNotEmpty) 'code': code.toUpperCase(),
        if (oldPlayerId != null && oldPlayerId.isNotEmpty)
          'oldPlayerId': oldPlayerId,
        if (cognitoSub != null && cognitoSub.isNotEmpty)
          'cognitoSub': cognitoSub,
      },
    });
  }

  void startGame(String code) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:start-game-request',
      'payload': <String, dynamic>{
        'code': code.toUpperCase(),
        'requestId': _newRequestId(),
      },
    });
  }

  String _newRequestId() {
    return '${DateTime.now().microsecondsSinceEpoch}-${(DateTime.now().millisecondsSinceEpoch % 997)}';
  }

  void leaveLobby({required String code, required String playerId}) {
    _emitMessage(<String, dynamic>{
      'type': 'lobby:leave',
      'payload': <String, dynamic>{
        'lobbyCode': code.toUpperCase(),
        'playerId': playerId,
      },
    });
  }

  void _emitMessage(Map<String, dynamic> message) {
    final meta = <String, dynamic>{
      ...((message['meta'] is Map)
          ? Map<String, dynamic>.from(message['meta'] as Map)
          : const <String, dynamic>{}),
      'clientVersion': _clientVersion,
    };
    final envelope = <String, dynamic>{...message, 'meta': meta};
    _socket?.emit('message', envelope);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _connectionRevision++;
    _socket?.dispose();
    _socket = null;
    _hasConnectedAtLeastOnce = false;
    _messageController?.close();
    _messageController = null;
  }
}

enum SessionDestination { lobby, game, notFound }

class TurnCredentialsResult {
  const TurnCredentialsResult({
    required this.urls,
    required this.username,
    required this.credential,
  });

  final List<String> urls;
  final String? username;
  final String? credential;
}

class JoinLobbyResult {
  const JoinLobbyResult({
    required this.code,
    required this.playerId,
    required this.hostId,
  });

  final String code;
  final String playerId;
  final String hostId;
}
