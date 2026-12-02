import 'dart:math';

import 'package:supermed/core/location/location_service.dart';

/// Indore demo city centre coordinates used by the seeded three-device demo
/// (see backend `prisma/seed-demo.ts`). The pickup is reported here; the
/// simulated ambulance moves toward the hospital endpoint below.
class _DemoCoordinates {
  static const LocationFix pickup = LocationFix(
    latitude: 22.7196,
    longitude: 75.8577,
    accuracyM: 5,
  );

  static const LocationFix hospital = LocationFix(
    latitude: 22.7120,
    longitude: 75.8400,
    accuracyM: 5,
  );
}

/// Pure, synchronous generator of the simulated ambulance route.
///
/// Emits [pointCount] fixes linearly interpolated between [start] and [end].
/// It owns no platform dependency (no geolocator), so the waypoint sequence is
/// fully unit-testable. `bearingDeg` is computed per segment so a map marker can
/// rotate along the route.
class DemoRouteSimulator {
  final LocationFix start;
  final LocationFix end;
  final int pointCount;

  const DemoRouteSimulator({
    required this.start,
    required this.end,
    this.pointCount = 40,
  });

  DemoRouteSimulator.demo()
    : this(
        start: _DemoCoordinates.pickup,
        end: _DemoCoordinates.hospital,
        pointCount: 40,
      );

  List<LocationFix> buildPath() {
    final int count = pointCount <= 1 ? 2 : pointCount;
    final fixes = List<LocationFix>.filled(
      count,
      const LocationFix(latitude: 0, longitude: 0),
    );

    final latStep = (end.latitude - start.latitude) / (count - 1);
    final lngStep = (end.longitude - start.longitude) / (count - 1);

    LocationFix previous = start;
    for (int i = 0; i < count; i++) {
      final lat = start.latitude + latStep * i;
      final lng = start.longitude + lngStep * i;
      final fix = LocationFix(
        latitude: lat,
        longitude: lng,
        accuracyM: 5,
        headingDeg: _bearing(previous, lat, lng),
        speedMps: 12.0,
      );
      fixes[i] = fix;
      previous = fix;
    }
    return fixes;
  }

  /// Initial (bearing from origin, due-east) for the first segment.
  double _bearing(LocationFix previous, double lat, double lng) {
    if (previous.latitude == start.latitude &&
        previous.longitude == start.longitude &&
        lat == start.latitude &&
        lng == start.longitude) {
      return 90.0;
    }
    return _bearingDegrees(previous.latitude, previous.longitude, lat, lng);
  }

  double _bearingDegrees(double lat1, double lon1, double lat2, double lon2) {
    final lat1r = _deg2rad(lat1);
    final lat2r = _deg2rad(lat2);
    final dLon = _deg2rad(lon2 - lon1);
    final y = sin(dLon) * cos(lat2r);
    final x = cos(lat1r) * sin(lat2r) - sin(lat1r) * cos(lat2r) * cos(dLon);
    return (_rad2deg(atan2(y, x)) + 360) % 360;
  }

  double _deg2rad(double d) => d * pi / 180.0;
  double _rad2deg(double r) => r * 180.0 / pi;
}

/// `LocationService` backed by [DemoRouteSimulator] instead of real GPS.
///
/// Used automatically when `AppConfig.demoMode` is `true` on the operator trip
/// screen, so the ambulance position moves along the seeded demo route without
/// requiring device location services. The first emitted fix is the pickup
/// point; every fix is uploaded to the same backend endpoint as a real one, so
/// the demo exercises the full location-ingestion path.
class SimulatedLocationService extends LocationService {
  final DemoRouteSimulator simulator;
  final Duration interval;

  SimulatedLocationService({
    DemoRouteSimulator? simulator,
    this.interval = const Duration(seconds: 2),
  }) : simulator = simulator ?? DemoRouteSimulator.demo();

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermissionStatus> checkPermission() async =>
      LocationPermissionStatus.granted;

  @override
  Future<LocationPermissionStatus> requestPermission() async =>
      LocationPermissionStatus.granted;

  @override
  Future<LocationResult> getCurrentLocation({
    String purpose = 'your location',
  }) async {
    return LocationSuccess(simulator.buildPath().first);
  }

  @override
  Stream<LocationFix> positionStream({
    int distanceFilter = 10,
    Duration? interval,
    TrackingAccuracy accuracy = TrackingAccuracy.best,
  }) async* {
    final effectiveInterval = interval ?? this.interval;
    for (final fix in simulator.buildPath()) {
      yield fix;
      await Future.delayed(effectiveInterval);
    }
  }
}
