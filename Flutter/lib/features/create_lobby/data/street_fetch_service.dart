import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'dart:async';
import 'dart:math';

import 'package:broken_veil_protocol/features/create_lobby/domain/geo_point.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

List<List<GeoPoint>> _parseWalkableStreets(String body) =>
    const StreetFetchService()._extractStreets(body);

class StreetFetchCancellation {
  final Completer<void> _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

class StreetFetchService {
  const StreetFetchService();

  static const double _metersPerDegreeLat = 111320.0;
  static const int _maxAttemptsPerEndpoint = 3;
  static const Duration _requestTimeout = Duration(seconds: 15);

  Future<List<List<GeoPoint>>> fetchWalkableStreets({
    required GeoPoint center,
    required int mapRadiusMeters,
    StreetFetchCancellation? cancellation,
  }) async {
    final bbox = _buildBbox(center, mapRadiusMeters.toDouble());
    final endpoints = <Uri>[
      Uri.https('api.openstreetmap.org', '/api/0.6/map', {'bbox': bbox}),
      Uri.https('www.openstreetmap.org', '/api/0.6/map', {'bbox': bbox}),
    ];

    Object? lastError;
    for (final endpoint in endpoints) {
      for (var attempt = 1; attempt <= _maxAttemptsPerEndpoint; attempt++) {
        if (cancellation?.isCancelled == true) {
          throw StateError('Chargement cartographique annulé.');
        }
        try {
          final client = http.Client();
          cancellation?.whenCancelled.then((_) => client.close());
          final http.Response response;
          try {
            response = await client.get(endpoint).timeout(_requestTimeout);
          } finally {
            client.close();
          }
          if (cancellation?.isCancelled == true) {
            throw StateError('Chargement cartographique annulé.');
          }
          if (response.statusCode < 200 || response.statusCode >= 300) {
            lastError = Exception(
              'Erreur récupération rues: ${response.statusCode} ${response.reasonPhrase}',
            );
            if (_shouldRetry(response.statusCode, attempt)) {
              await _backoffDelay(attempt);
              continue;
            }
            break;
          }

          final body = response.body;
          final streets = body.length < 65536
              ? _extractStreets(body)
              : await compute(
                  _parseWalkableStreets,
                  body,
                  debugLabel: 'street-xml',
                );
          if (streets.isEmpty) {
            lastError = Exception('Aucune rue trouvée pour cette zone.');
            break;
          }
          return streets;
        } catch (error, caughtStackTrace) {
          AppLogger.error(
            'Erreur interceptée : street_fetch_service.fetchWalkableStreets',
            error: error,
            stackTrace: caughtStackTrace,
            source: 'street_fetch_service.fetchWalkableStreets',
          );
          if (cancellation?.isCancelled == true) rethrow;
          lastError = error;
          if (attempt < _maxAttemptsPerEndpoint) {
            await _backoffDelay(attempt);
            continue;
          }
          break;
        }
      }
    }

    throw Exception(
      'Impossible de charger les rues (service cartographique indisponible). Détail: $lastError',
    );
  }

  String _buildBbox(GeoPoint center, double radiusMeters) {
    final latDelta = radiusMeters / _metersPerDegreeLat;
    final lngMetersPerDegree =
        _metersPerDegreeLat * cos(center.latitude * pi / 180);
    final lngDelta = radiusMeters / max(lngMetersPerDegree.abs(), 1e-6);
    final minLon = center.longitude - lngDelta;
    final minLat = center.latitude - latDelta;
    final maxLon = center.longitude + lngDelta;
    final maxLat = center.latitude + latDelta;
    return '$minLon,$minLat,$maxLon,$maxLat';
  }

  bool _shouldRetry(int statusCode, int attempt) {
    if (attempt >= _maxAttemptsPerEndpoint) {
      return false;
    }
    return statusCode == 429 || statusCode >= 500;
  }

  Future<void> _backoffDelay(int attempt) async {
    await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
  }

  List<List<GeoPoint>> _extractStreets(String body) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(body);
    } catch (caughtError, caughtStackTrace) {
      AppLogger.error(
        'Erreur interceptée : street_fetch_service._extractStreets',
        error: caughtError,
        stackTrace: caughtStackTrace,
        source: 'street_fetch_service._extractStreets',
      );
      throw Exception('Réponse cartographique invalide.');
    }

    final root = document.rootElement;
    if (root.name.local != 'osm') {
      throw Exception('Réponse cartographique inattendue.');
    }

    final nodes = <int, GeoPoint>{};
    for (final node in root.findElements('node')) {
      final id = int.tryParse(node.getAttribute('id') ?? '');
      final lat = double.tryParse(node.getAttribute('lat') ?? '');
      final lon = double.tryParse(node.getAttribute('lon') ?? '');
      if (id != null && lat != null && lon != null) {
        nodes[id] = GeoPoint(latitude: lat, longitude: lon);
      }
    }

    final wayNodeLists = <List<int>>[];
    for (final way in root.findElements('way')) {
      if (!_isWalkableWay(way)) {
        continue;
      }

      final wayNodes = way
          .findElements('nd')
          .map((nd) => int.tryParse(nd.getAttribute('ref') ?? ''))
          .whereType<int>()
          .toList(growable: false);

      if (wayNodes.length >= 2) {
        wayNodeLists.add(wayNodes.toList(growable: true));
      }
    }

    final streets = <List<GeoPoint>>[];
    for (final nodeList in wayNodeLists) {
      final points = <GeoPoint>[];
      for (final nodeId in nodeList) {
        final point = nodes[nodeId];
        if (point != null) {
          points.add(point);
        }
      }
      if (points.length >= 2) {
        streets.add(points);
      }
    }
    return streets;
  }

  bool _isWalkableWay(XmlElement way) {
    final tags = <String, String>{};
    for (final tag in way.findElements('tag')) {
      final key = tag.getAttribute('k');
      final value = tag.getAttribute('v');
      if (key != null && value != null) {
        tags[key] = value;
      }
    }

    if (tags['area'] == 'yes') return false;
    return tags.containsKey('highway');
  }
}
