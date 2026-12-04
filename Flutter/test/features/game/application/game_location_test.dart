import 'dart:async';

import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/core/logging/error_record.dart';
import 'package:broken_veil_protocol/features/game/application/game_controller.dart';
import 'package:broken_veil_protocol/features/game/data/game_socket_service.dart';
import 'package:broken_veil_protocol/features/game/domain/game_models.dart';
import 'package:broken_veil_protocol/features/lobby/domain/lobby_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Location extends GeolocatorPlatform {
  final positions = StreamController<Position>.broadcast();
  final current = Completer<Position>();
  Future<Position?> cached = Future.value(null);
  int currentRequests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) =>
      cached;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    currentRequests++;
    return current.future;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;
}

class _Socket extends GameSocketService {
  final events = StreamController<Map<String, dynamic>>.broadcast();
  final actions = <Map<String, dynamic>>[];

  @override
  bool get isConnected => true;

  @override
  Stream<Map<String, dynamic>> get messages => events.stream;

  @override
  Future<void> connect({
    required Uri serverUrl,
    required String socketPath,
    Duration timeout = const Duration(seconds: 12),
  }) async {}

  @override
  void joinGame({
    required String code,
    required String playerName,
    String? cognitoSub,
    String? previousPlayerId,
  }) {}

  @override
  void sendGameAction(Map<String, dynamic> action) => actions.add(action);

  @override
  void dispose() {
    events.close();
    super.dispose();
  }
}

Position _position({double latitude = 45.764, DateTime? timestamp}) => Position(
  latitude: latitude,
  longitude: 4.8357,
  timestamp: timestamp ?? DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const data = GameBootstrapData(
    lobby: LobbyBootstrapData(
      code: 'ABC123',
      serverUrl: 'http://localhost:3000',
      socketPath: '/socket.io',
      playerName: 'Agent',
    ),
    playerId: 'self',
    players: [
      LobbyPlayer(id: 'self', name: 'Agent', isHost: false, role: 'AGENT'),
    ],
  );
  late GeolocatorPlatform previousPlatform;
  late _Location location;
  late _Socket socket;
  late GameController controller;
  final errors = <ErrorRecord>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({'voice.enabled': false});
    previousPlatform = GeolocatorPlatform.instance;
    location = _Location();
    GeolocatorPlatform.instance = location;
    socket = _Socket();
    controller = GameController(socketService: socket);
    errors.clear();
    AppLogger.setErrorSink((record) async => errors.add(record));
  });

  tearDown(() async {
    controller.dispose();
    if (!location.current.isCompleted) location.current.complete(_position());
    await location.positions.close();
    await _settle();
    await AppLogger.flush();
    AppLogger.setErrorSink(null);
    GeolocatorPlatform.instance = previousPlatform;
  });

  test('starts GPS stream and finishes loading before the first fix', () async {
    final initialization = controller.initialize(data);
    await _settle();
    expect(location.positions.hasListener, isTrue);
    expect(controller.isLoading, isFalse);
    expect(controller.hasRealtimePosition, isFalse);

    location.positions.add(_position());
    await _settle();
    expect(controller.hasRealtimePosition, isTrue);
    expect(controller.myPosition?.latitude, 45.764);
    expect(controller.players.single.latitude, 45.764);
    await initialization;
  });

  test(
    'stream fix resolves refresh without logging a late request timeout',
    () async {
      unawaited(controller.initialize(data));
      await _settle();
      expect(location.currentRequests, 1);
      final refresh = controller.onAppResumed();
      location.positions.add(_position());
      await _settle();
      var refreshed = false;
      unawaited(refresh.then((_) => refreshed = true));
      await _settle();
      expect(refreshed, isTrue);

      location.current.completeError(TimeoutException('Slow one-shot GPS'));
      await _settle();
      await AppLogger.flush();
      expect(errors, isEmpty);
      expect(controller.hasRealtimePosition, isTrue);
    },
  );

  test(
    'late cached position never replaces a newer streamed position',
    () async {
      final cache = Completer<Position?>();
      location.cached = cache.future;
      unawaited(controller.initialize(data));
      await _settle();
      final streamed = _position(latitude: 45.765);
      location.positions.add(streamed);
      await _settle();
      cache.complete(
        _position(
          timestamp: streamed.timestamp.subtract(const Duration(minutes: 5)),
        ),
      );
      await _settle();
      expect(controller.myPosition?.latitude, 45.765);
      expect(location.currentRequests, 0);
      expect(errors, isEmpty);
    },
  );

  test('recent cached fix avoids a redundant one-shot GPS request', () async {
    location.cached = Future.value(_position());
    unawaited(controller.initialize(data));
    await _settle();
    expect(controller.isLoading, isFalse);
    expect(controller.hasRealtimePosition, isTrue);
    expect(location.currentRequests, 0);
    expect(location.positions.hasListener, isTrue);
  });

  test('resume republishes a recent fix without another GPS request', () async {
    location.cached = Future.value(_position());
    unawaited(controller.initialize(data));
    await _settle();
    socket.events.add({
      'type': 'game:joined',
      'payload': {'playerId': 'self', 'hostId': 'other', 'code': 'ABC123'},
    });
    await _settle();
    socket.actions.clear();
    await controller.onAppResumed();
    expect(socket.actions.single['type'], 'position-update');
    expect(socket.actions.single['latitude'], 45.764);
    expect(location.currentRequests, 0);
  });

  test(
    'GPS failure remains traced when neither cache nor stream gives a fix',
    () async {
      unawaited(controller.initialize(data));
      await _settle();
      location.current.completeError(TimeoutException('GPS unavailable'));
      await _settle();
      await AppLogger.flush();
      expect(controller.isLoading, isFalse);
      expect(controller.hasRealtimePosition, isFalse);
      expect(errors.single.source, 'game_controller._readDevicePosition');
      expect(location.positions.hasListener, isTrue);
    },
  );

  test('closing while acquiring GPS does not log a late failure', () async {
    unawaited(controller.initialize(data));
    await _settle();
    final refresh = controller.onAppResumed();
    controller.dispose();
    // Replace the disposed controller so the shared teardown remains valid.
    controller = GameController(socketService: _Socket());
    location.current.completeError(TimeoutException('Late GPS result'));
    await refresh;
    await _settle();
    await AppLogger.flush();
    expect(errors, isEmpty);
  });
}
