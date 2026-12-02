// Tests that the operator trip screen actually *renders* location-tracking
// status.
//
// These exist because an earlier version stored the tracking state without
// displaying it: the tracker logic was correct and fully unit-tested, yet the
// operator saw nothing about permission refusal, GPS being off, or uploads
// failing. State that is held but never rendered is a real defect, so it is
// asserted at the widget level rather than only in the tracker's own tests.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/data/provider/models/provider_models.dart' hide AmbulanceType;
import 'package:supermed/features/operator/data/datasources/operator_location_remote_data_source.dart';
import 'package:supermed/features/operator/data/services/operator_location_tracker.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';
import 'package:supermed/features/operator/presentation/providers/operator_notifier.dart';
import 'package:supermed/features/operator/presentation/providers/operator_providers.dart';
import 'package:supermed/features/operator/presentation/screens/trip_screen.dart';

class FakeUploader implements OperatorLocationRemoteDataSource {
  @override
  Future<AcceptedLocation> uploadLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    double? headingDeg,
    double? speedMps,
    DateTime? deviceReportedAt,
  }) async {
    return AcceptedLocation(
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
  }
}

class FakeLocationService implements LocationService {
  LocationPermissionStatus permission = LocationPermissionStatus.granted;
  bool serviceEnabled = true;

  /// Fixes the stream emits. Empty by default, which is correct for the
  /// permission-refusal tests where no stream should ever be produced.
  List<LocationFix> fixesToEmit = const [];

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
    for (final fix in fixesToEmit) {
      yield fix;
    }
  }
}

/// A live, accepted trip so the screen reaches its tracking branch rather than
/// sitting on the loading state.
OperatorAssignment _activeAssignment() {
  return OperatorAssignment(
    id: 'assignment-1',
    emergencyId: 'emergency-1',
    emergencyType: EmergencyType.cardiac,
    priority: EmergencyPriority.p1,
    status: EmergencyStatus.ambulanceAssigned,
    pickupLocation:
        const EmergencyLocation(latitude: 22.7196, longitude: 75.8577),
    patientAssessment: const PatientAssessment(
      consciousness: ConsciousnessLevel.yes,
      breathing: BreathingStatus.notBreathing,
      bleeding: BleedingSeverity.none,
      ageGroup: AgeGroup.adult,
    ),
    patientId: 'patient-1',
    ambulance: const AmbulanceSummary(
      id: 'amb-1',
      callSign: 'AMB-001',
      type: AmbulanceType.als,
      capabilities: ['BLS', 'ALS'],
    ),
    assignmentStatus: AssignmentStatus.accepted,
    assignedAt: DateTime(2026, 10, 14, 10),
    currentTripState: TripState.enRouteToPatient,
  );
}



void main() {
  group('Trip screen renders tracking state', () {
    /// Pumps the trip screen with the real tracker, and lets its first frame
    /// run so `_ensureTracking` subscribes and starts.
    Future<OperatorLocationTracker> pumpTrip(
      WidgetTester tester, {
      required OperatorLocationTracker tracker,
    }) async {
      // Use cases are resolved from a container that outlives the widget tree,
      // then injected by value, so nothing holds a `ref` past teardown.
      final container = ProviderContainer(
        overrides: [
          operatorLocationTrackerProvider.overrideWithValue(tracker),
        ],
      );
      addTearDown(container.dispose);

      final notifier = OperatorNotifier(
        container.read(getOperatorAssignmentUseCaseProvider),
        container.read(getOperatorAssignmentsUseCaseProvider),
        container.read(acceptAssignmentUseCaseProvider),
        container.read(updateTripStateUseCaseProvider),
      );
      notifier.state = OperatorState(
        flowState: OperatorFlowState.loaded,
        currentAssignment: _activeAssignment(),
      );
  
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: ProviderScope(
            overrides: [
              operatorNotifierProvider.overrideWith((_) => notifier),
            ],
            child: const MaterialApp(
              home: OperatorTripScreen(assignmentId: 'assignment-1'),
            ),
          ),
        ),
      );

      // The corridor status card animates continuously, so pumpAndSettle would
      // never return. A bounded number of frames advances past the post-frame
      // callback that starts tracking and renders its first status.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      return tracker;
    }

    testWidgets('shows permission-denied status, not an empty card',
        (tester) async {
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService()
          ..permission = LocationPermissionStatus.denied,
        remote: FakeUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Location permission denied'), findsOneWidget);
      expect(find.textContaining('Grant location access'), findsOneWidget);
    });

    testWidgets('distinguishes permanently-denied permission', (tester) async {
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService()
          ..permission = LocationPermissionStatus.deniedForever,
        remote: FakeUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.text('Location permission permanently denied'),
        findsOneWidget,
      );
      expect(find.textContaining('system settings'), findsOneWidget);
    });

    testWidgets('shows disabled device location', (tester) async {
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService()..serviceEnabled = false,
        remote: FakeUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Device location is turned off'), findsOneWidget);
      expect(find.textContaining('Turn on location services'), findsOneWidget);
    });

    testWidgets('shows tracking active when permissions are granted',
        (tester) async {
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService(),
        remote: FakeUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Sharing your position'), findsOneWidget);
    });

    testWidgets('reports that sharing stopped once the trip ends',
        (tester) async {
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService(),
        remote: FakeUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      tracker.stopForTripEnd();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Position sharing stopped'), findsOneWidget);
      expect(find.textContaining('no longer active'), findsOneWidget);
    });

    testWidgets('surfaces a failing upload rather than claiming success',
        (tester) async {
      // Permission is granted, so tracking starts; a fix is emitted and its
      // upload fails, so the retry state is what the operator sees.
      final tracker = OperatorLocationTracker(
        locationService: FakeLocationService()..fixesToEmit = const [
          LocationFix(
            latitude: 22.7196,
            longitude: 75.8577,
            accuracyM: 10,
          )
        ],
        remote: _AlwaysFailingUploader(),
      );
      addTearDown(tracker.dispose);

      await pumpTrip(tester, tracker: tracker);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Position upload failing'), findsOneWidget);
      expect(find.textContaining('Retrying automatically'), findsOneWidget);
      // A failed upload is never shown as "accepted".
      expect(find.textContaining('Position accepted'), findsNothing);
    });
  });
}

/// Uploader that always fails, to exercise the retry rendering path.
class _AlwaysFailingUploader implements OperatorLocationRemoteDataSource {
  @override
  Future<AcceptedLocation> uploadLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    double? headingDeg,
    double? speedMps,
    DateTime? deviceReportedAt,
  }) async {
    throw Exception('connection reset');
  }
}