import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/core/location/simulated_location_service.dart';

void main() {
  group('DemoRouteSimulator', () {
    test('buildPath emits pointCount fixes from start to end', () {
      const start = LocationFix(latitude: 22.7196, longitude: 75.8577);
      const end = LocationFix(latitude: 22.7120, longitude: 75.8400);
      final sim = DemoRouteSimulator(start: start, end: end, pointCount: 5);

      final path = sim.buildPath();

      expect(path.length, 5);
      expect(path.first.latitude, closeTo(start.latitude, 1e-9));
      expect(path.first.longitude, closeTo(start.longitude, 1e-9));
      expect(path.last.latitude, closeTo(end.latitude, 1e-9));
      expect(path.last.longitude, closeTo(end.longitude, 1e-9));
    });

    test('buildPath interpolates monotonically toward the endpoint', () {
      const start = LocationFix(latitude: 22.7196, longitude: 75.8577);
      const end = LocationFix(latitude: 22.7120, longitude: 75.8400);
      final sim = DemoRouteSimulator(start: start, end: end, pointCount: 10);

      final path = sim.buildPath();

      // Latitudes decrease from 22.7196 to 22.7120 along the route.
      for (var i = 1; i < path.length; i++) {
        expect(path[i].latitude, lessThanOrEqualTo(path[i - 1].latitude));
      }
      // Longitudes decrease from 75.8577 to 75.8400 along the route.
      for (var i = 1; i < path.length; i++) {
        expect(path[i].longitude, lessThanOrEqualTo(path[i - 1].longitude));
      }
    });

    test('every emitted fix is a usable coordinate', () {
      const start = LocationFix(latitude: 22.7196, longitude: 75.8577);
      const end = LocationFix(latitude: 22.7120, longitude: 75.8400);
      final sim = DemoRouteSimulator(start: start, end: end, pointCount: 20);

      for (final fix in sim.buildPath()) {
        expect(
          LocationService.isUsableFix(fix.latitude, fix.longitude),
          isTrue,
        );
        expect(fix.latitude.isFinite, isTrue);
        expect(fix.longitude.isFinite, isTrue);
      }
    });

    test('pointCount <= 1 still yields start and end', () {
      const start = LocationFix(latitude: 22.7196, longitude: 75.8577);
      const end = LocationFix(latitude: 22.7120, longitude: 75.8400);
      final path = DemoRouteSimulator(
        start: start,
        end: end,
        pointCount: 1,
      ).buildPath();

      expect(path.length, 2);
      expect(path.first.latitude, closeTo(start.latitude, 1e-9));
      expect(path.last.latitude, closeTo(end.latitude, 1e-9));
    });
  });

  group('SimulatedLocationService', () {
    test('reports services enabled and grants location permission', () async {
      final service = SimulatedLocationService(
        simulator: DemoRouteSimulator(
          start: const LocationFix(latitude: 22.7196, longitude: 75.8577),
          end: const LocationFix(latitude: 22.7120, longitude: 75.8400),
          pointCount: 5,
        ),
        interval: Duration.zero,
      );

      expect(await service.isLocationServiceEnabled(), isTrue);
      expect(await service.checkPermission(), LocationPermissionStatus.granted);
      expect(
        await service.requestPermission(),
        LocationPermissionStatus.granted,
      );
    });

    test('getCurrentLocation returns the first demo fix', () async {
      final service = SimulatedLocationService(
        simulator: DemoRouteSimulator(
          start: const LocationFix(latitude: 22.7196, longitude: 75.8577),
          end: const LocationFix(latitude: 22.7120, longitude: 75.8400),
          pointCount: 5,
        ),
        interval: Duration.zero,
      );

      final result = await service.getCurrentLocation();
      expect(result, isA<LocationSuccess>());
      final fix = (result as LocationSuccess).fix;
      expect(fix.latitude, closeTo(22.7196, 1e-9));
      expect(fix.longitude, closeTo(75.8577, 1e-9));
    });

    test(
      'positionStream emits the full demo path from pickup to hospital',
      () async {
        const start = LocationFix(latitude: 22.7196, longitude: 75.8577);
        const end = LocationFix(latitude: 22.7120, longitude: 75.8400);
        final service = SimulatedLocationService(
          simulator: DemoRouteSimulator(start: start, end: end, pointCount: 6),
          interval: Duration.zero,
        );

        final fixes = await service.positionStream().toList();

        expect(fixes.length, 6);
        expect(fixes.first.latitude, closeTo(start.latitude, 1e-9));
        expect(fixes.last.latitude, closeTo(end.latitude, 1e-9));
      },
    );
  });
}
