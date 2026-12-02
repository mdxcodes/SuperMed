import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/features/admin/data/models/map_models.dart';

void main() {
  group('MapSnapshot parsing', () {
    Map<String, dynamic> location({
      required String id,
      required String callSign,
      required String freshness,
      double? latitude,
      double? longitude,
      bool trackingActive = false,
      bool dispatchEligible = true,
      String? locationUpdatedAt,
      int? ageSeconds,
      Map<String, dynamic>? activeTrip,
    }) {
      return {
        'ambulanceId': id,
        'callSign': callSign,
        'type': 'ALS',
        'vehicleStatus': 'AVAILABLE',
        'dispatchEligible': dispatchEligible,
        'position': latitude == null
            ? null
            : {'latitude': latitude, 'longitude': longitude},
        'accuracyM': 8.5,
        'locationUpdatedAt': locationUpdatedAt,
        'deviceReportedAt': null,
        'freshness': freshness,
        'freshnessAgeSeconds': ageSeconds,
        'freshnessReason': 'Reported recently',
        'trackingActive': trackingActive,
        'activeTrip': activeTrip,
      };
    }

    Map<String, dynamic> snapshot(List<Map<String, dynamic>> locations) {
      int countOf(String f) => locations.where((l) => l['freshness'] == f).length;
      return {
        'schemaVersion': 1,
        'generatedAt': '2026-10-14T10:00:00.000Z',
        'freshnessThresholdSeconds': 60,
        'total': locations.length,
        'counts': {
          'live': countOf('LIVE'),
          'stale': countOf('STALE'),
          'unavailable': countOf('UNAVAILABLE'),
        },
        'locations': locations,
      };
    }

    test('parses counts, positions and trip summaries', () {
      final snap = MapSnapshot.fromJson(snapshot([
        location(
          id: 'a1',
          callSign: 'AMB-001',
          freshness: 'LIVE',
          latitude: 22.7196,
          longitude: 75.8577,
          trackingActive: true,
          activeTrip: {
            'assignmentId': 'as-1',
            'assignmentStatus': 'ACCEPTED',
            'currentTripState': 'EN_ROUTE_TO_PATIENT',
          },
        ),
        location(id: 'a2', callSign: 'AMB-002', freshness: 'STALE',
            latitude: 23.0, longitude: 76.0),
        location(id: 'a3', callSign: 'AMB-003', freshness: 'UNAVAILABLE'),
      ]));

      expect(snap.totalCount, 3);
      expect(snap.liveCount, 1);
      expect(snap.staleCount, 1);
      expect(snap.unavailableCount, 1);
      expect(snap.state, MapLoadState.ready);

      final live = snap.ambulances.first;
      expect(live.isLive, isTrue);
      expect(live.hasPosition, isTrue);
      expect(live.trackingActive, isTrue);
      expect(live.activeTrip?.currentTripState, 'EN_ROUTE_TO_PATIENT');
    });

    test('placeable excludes ambulances with no position', () {
      final snap = MapSnapshot.fromJson(snapshot([
        location(
            id: 'a1', callSign: 'AMB-001', freshness: 'LIVE',
            latitude: 22.7, longitude: 75.8),
        location(id: 'a3', callSign: 'AMB-003', freshness: 'UNAVAILABLE'),
      ]));

      // Only one marker can be drawn.
      expect(snap.placeable, hasLength(1));
      expect(snap.placeable.first.callSign, 'AMB-001');
    });

    test('an ambulance with registration coordinates but no fix is not live', () {
      final snap = MapSnapshot.fromJson(snapshot([
        location(
          id: 'a1',
          callSign: 'AMB-001',
          freshness: 'UNAVAILABLE',
          latitude: 22.7196,
          longitude: 75.8577,
          locationUpdatedAt: null,
        ),
      ]));

      final shown = snap.ambulances.first;
      // Registered coordinates exist, but without an accepted fix they are not
      // a live position and must be labelled as such.
      expect(shown.freshness, 'UNAVAILABLE');
      expect(shown.isLive, isFalse);
      expect(shown.locationUpdatedAt, isNull);
    });

    test('a snapshot with nothing drawable reports empty', () {
      final snap = MapSnapshot.fromJson(snapshot([
        location(id: 'a1', callSign: 'AMB-001', freshness: 'UNAVAILABLE'),
      ]));

      expect(snap.isEmpty, isTrue);
      expect(snap.placeable, isEmpty);
    });

    test('a snapshot with no records is empty', () {
      final snap = MapSnapshot.fromJson(snapshot([]));
      expect(snap.isEmpty, isTrue);
      expect(snap.totalCount, 0);
    });

    test('an error snapshot carries its message', () {
      final snap = MapSnapshot.error('Could not load ambulance locations');
      expect(snap.state, MapLoadState.error);
      expect(snap.errorMessage, 'Could not load ambulance locations');
      expect(snap.isEmpty, isTrue);
    });
  });

  group('Freshness presentation', () {
    test('labels every state in words, never colour alone', () {
      expect(freshnessLabel('LIVE'), 'Live');
      expect(freshnessLabel('STALE'), 'Stale');
      expect(freshnessLabel('UNAVAILABLE'), 'No live position');
    });

    test('marker colours are distinct per freshness', () {
      expect(MapMarkerColors.forFreshness('LIVE'),
          isNot(MapMarkerColors.forFreshness('STALE')));
      expect(MapMarkerColors.forFreshness('STALE'),
          isNot(MapMarkerColors.forFreshness('UNAVAILABLE')));
      expect(MapMarkerColors.forFreshness('LIVE'),
          isNot(MapMarkerColors.forFreshness('UNAVAILABLE')));
    });

    test('formats age compactly', () {
      expect(formatAge(DateTime.now(), 2), 'just now');
      expect(formatAge(DateTime.now(), 45), '45s ago');
      expect(formatAge(DateTime.now(), 90), '1m 30s ago');
      expect(formatAge(DateTime.now(), 3600), '1h 0m ago');
    });

    test('falls back to wall-clock when the age is not supplied', () {
      final thirtySecondsAgo =
          DateTime.now().subtract(const Duration(seconds: 30));
      expect(formatAge(thirtySecondsAgo, null), '30s ago');
    });
  });

  group('MapAmbulance', () {
    test('derives whether a marker can be placed', () {
      final withPosition = MapAmbulance(
        ambulanceId: 'a1',
        callSign: 'AMB-001',
        vehicleType: 'ALS',
        vehicleStatus: 'AVAILABLE',
        dispatchEligible: true,
        latitude: 22.7,
        longitude: 75.8,
        freshness: 'LIVE',
        freshnessReason: '',
        trackingActive: true,
      );

      final without = MapAmbulance(
        ambulanceId: 'a2',
        callSign: 'AMB-002',
        vehicleType: 'BLS',
        vehicleStatus: 'MAINTENANCE',
        dispatchEligible: false,
        freshness: 'UNAVAILABLE',
        freshnessReason: '',
        trackingActive: false,
      );

      expect(withPosition.isPlaceable, isTrue);
      expect(without.isPlaceable, isFalse);
      expect(without.hasPosition, isFalse);
    });

    test('keeps the server classification verbatim', () {
      final ambulance = MapAmbulance(
        ambulanceId: 'a1',
        callSign: 'AMB-001',
        vehicleType: 'ALS',
        vehicleStatus: 'AVAILABLE',
        dispatchEligible: true,
        latitude: 22.7,
        longitude: 75.8,
        freshness: 'STALE',
        freshnessAgeSeconds: 184,
        freshnessReason: 'Last reported 3m 4s ago',
        trackingActive: true,
      );

      // The model stores what the server classified rather than recomputing
      // from a device clock, so an old age accompanies a STALE label.
      expect(ambulance.freshness, 'STALE');
      expect(ambulance.freshnessAgeSeconds, 184);
    });
  });
}