// Tests for the operator location tracker's lifecycle, retry and stop rules.
//
// Uses a fake location service and a fake uploader, so no real GPS sensor,
// permission prompt or network access is involved.

import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/operator/data/datasources/operator_location_remote_data_source.dart';
import 'package:supermed/features/operator/data/services/operator_location_tracker.dart';

/// Fake location service: scriptable permission, service state and a stream.
class FakeLocationService implements LocationService {
  LocationPermissionStatus permission = LocationPermissionStatus.granted;
  bool serviceEnabled = true;

  List<LocationFix> fixesToEmit = [];

  /// Set to make the stream itself fail.
  Object? streamError;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermissionStatus> checkPermission() async => permission;

  @override
  Future<LocationPermissionStatus> requestPermission() async => permission;

  @override
  Future<LocationResult> getCurrentLocation({String purpose = 'your location'}) async =>
      const LocationSuccess(LocationFix(latitude: 0, longitude: 0));

  @override
  Stream<LocationFix> positionStream({
    int distanceFilter = 10,
    Duration? interval,
    TrackingAccuracy accuracy = TrackingAccuracy.best,
  }) async* {
    if (streamError != null) throw streamError!;
    for (final fix in fixesToEmit) {
      yield fix;
    }
  }
}

/// Fake uploader that can be told to fail a number of times.
class FakeUploader implements OperatorLocationRemoteDataSource {
  final List<AcceptedLocation> accepted = [];
  final List<Object> errors = [];

  /// Errors queued, consumed in order; empty means success.
  final List<Object> queued = [];

  @override
  Future<AcceptedLocation> uploadLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    double? headingDeg,
    double? speedMps,
    DateTime? deviceReportedAt,
  }) async {
    if (queued.isNotEmpty) {
      final error = queued.removeAt(0);
      errors.add(error);
      throw error;
    }
    final result = AcceptedLocation(
      ambulanceId: 'amb-1',
      callSign: 'AMB-001',
      latitude: latitude,
      longitude: longitude,
      accuracyM: accuracyM,
      locationUpdatedAt: DateTime.now().toIso8601String(),
      freshness: 'LIVE',
      freshnessReason: 'Accepted',
      broadcast: true,
    );
    accepted.add(result);
    return result;
  }
}

const _fix = LocationFix(
  latitude: 22.7196,
  longitude: 75.8577,
  accuracyM: 10,
);

void main() {
  group('OperatorLocationTracker lifecycle', () {
    test('uploads an accepted fix and reports it as accepted', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();

      // Let the stream and upload settle.
      await Future<void>.delayed(Duration.zero);

      expect(uploader.accepted, hasLength(1));
      expect(uploader.accepted.first.latitude, 22.7196);
      expect(tracker.currentStatus.isTracking, isTrue);
      // The accepted fix is surfaced, so the UI never invents success.
      expect(tracker.currentStatus.lastAccepted?.latitude, 22.7196);
      expect(tracker.currentStatus.consecutiveFailures, 0);
    });

    test('refuses to start when GPS is switched off', () async {
      final locations = FakeLocationService()..serviceEnabled = false;
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();

      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.serviceDisabled);
      // No upload is attempted when the precondition fails.
      expect(uploader.accepted, isEmpty);
    });

    test('refuses to start when permission is denied', () async {
      final locations = FakeLocationService()
        ..permission = LocationPermissionStatus.denied;
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();

      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.permissionDenied);
      expect(uploader.accepted, isEmpty);
    });

    test('distinguishes permanent denial so settings can be offered', () async {
      final locations = FakeLocationService()
        ..permission = LocationPermissionStatus.deniedForever;
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();

      expect(
        tracker.currentStatus.stoppedReason,
        TrackingStopReason.permissionDeniedForever,
      );
    });

    test('stops tracking when the server says the trip is ineligible', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader()
        ..queued.add(EmergencyException.forbidden('No active accepted trip'));

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      // A refusal means tracking ends; it does not retry forever.
      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.tripIneligible);
      expect(tracker.currentStatus.message, 'No active accepted trip');
    });

    test('stops on unauthorized rather than retrying', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader()
        ..queued.add(EmergencyException.unauthorized('Session expired'));

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.tripIneligible);
    });

    test('a duplicate fix is accepted without retrying', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix, _fix];
      final uploader = FakeUploader()
        ..queued.add(EmergencyException.conflict('Duplicate fix'));

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      // Tracking continues and the failure count stays clear.
      expect(tracker.isTracking, isTrue);
      expect(tracker.currentStatus.consecutiveFailures, 0);
      expect(tracker.currentStatus.hasPendingRetry, isFalse);
    });

    test('a transient network failure keeps tracking and schedules a retry',
        () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      // The first attempt fails; the scheduled retry succeeds.
      final uploader = FakeUploader()..queued.add(EmergencyException.network());

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      // Still tracking, with the failure visible.
      expect(tracker.isTracking, isTrue);
      expect(tracker.currentStatus.consecutiveFailures, greaterThan(0));
      expect(tracker.currentStatus.hasPendingRetry, isTrue);

      // The scheduled retry eventually succeeds and resets the failure count.
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(tracker.currentStatus.consecutiveFailures, 0);
      expect(tracker.currentStatus.hasPendingRetry, isFalse);
      expect(tracker.currentStatus.lastAccepted, isNotNull);
    });

    test('stopByUser ends the session and reports why', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      tracker.stopByUser();

      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.stoppedByUser);
      // The last accepted fix survives so the UI can still show it.
      expect(tracker.currentStatus.lastAccepted, isNotNull);
    });

    test('stopForTripEnd stops reporting immediately', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await Future<void>.delayed(Duration.zero);

      tracker.stopForTripEnd();

      expect(tracker.isTracking, isFalse);
      expect(tracker.currentStatus.stoppedReason, TrackingStopReason.tripIneligible);
    });

    test('starting twice does not create a second stream', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final uploader = FakeUploader();

      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: uploader,
      );
      addTearDown(tracker.dispose);

      await tracker.start();
      await tracker.start();

      await Future<void>.delayed(Duration.zero);

      // Exactly one upload for the single fix.
      expect(uploader.accepted, hasLength(1));
    });

    test('dispose closes the status stream without leaking', () async {
      final locations = FakeLocationService()..fixesToEmit = const [_fix];
      final tracker = OperatorLocationTracker(
        locationService: locations,
        remote: FakeUploader(),
      );

      await tracker.start();
      await tracker.dispose();

      // No further events after disposal.
      tracker.stopByUser();
      expect(tracker.isTracking, isFalse);
    });
  });

  group('LocationService coordinate guards', () {
    test('rejects (0, 0) as a failed GPS fix', () {
      expect(LocationService.isUsableFix(0, 0), isFalse);
    });

    test('rejects out-of-range and non-finite values', () {
      expect(LocationService.isUsableFix(91, 0), isFalse);
      expect(LocationService.isUsableFix(0, 181), isFalse);
      expect(LocationService.isUsableFix(double.nan, 0), isFalse);
      expect(LocationService.isUsableFix(double.infinity, 0), isFalse);
    });

    test('accepts coordinates at the boundary', () {
      expect(LocationService.isUsableFix(90, 180), isTrue);
      expect(LocationService.isUsableFix(-90, -180), isTrue);
      expect(LocationService.isUsableFix(22.7196, 75.8577), isTrue);
    });
  });
}