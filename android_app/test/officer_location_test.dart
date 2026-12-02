import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/traffic/repositories/traffic_repository.dart';
import 'package:supermed/domain/traffic/usecases/traffic_usecases.dart';
import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/features/traffic_police/presentation/providers/officer_notifier.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_providers.dart';
import 'package:supermed/features/traffic_police/presentation/screens/traffic_operations_screen.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

/// Scriptable stand-in for the platform location service. Returns queued
/// responses so no real GPS sensor or permission prompt is involved.
class FakeLocationService implements LocationService {
  LocationPermissionStatus permissionStatus = LocationPermissionStatus.denied;
  bool serviceEnabled = true;

  /// Responses returned, in order, by successive [getCurrentLocation] calls.
  final List<LocationResult> responses = [];
  int getCurrentLocationCallCount = 0;
  int requestPermissionCallCount = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermissionStatus> checkPermission() async => permissionStatus;

  @override
  Future<LocationPermissionStatus> requestPermission() async {
    requestPermissionCallCount++;
    return permissionStatus;
  }

  /// Fixes produced by the tracking stream, if a test supplies them.
  final List<LocationFix> streamFixes = [];

  @override
  Stream<LocationFix> positionStream({
    int distanceFilter = 10,
    Duration? interval,
    TrackingAccuracy accuracy = TrackingAccuracy.best,
  }) async* {
    for (final fix in streamFixes) {
      yield fix;
    }
  }

  @override
  Future<LocationResult> getCurrentLocation({String purpose = 'your location'}) async {
    getCurrentLocationCallCount++;

    // Mirror the real service's own checks so tests can drive those branches.
    if (!serviceEnabled) {
      return const LocationFailure(
        LocationFailureReason.serviceDisabled,
        'Location services are turned off. Turn them on to report your duty location.',
      );
    }

    if (responses.isNotEmpty) {
      return responses.removeAt(0);
    }

    return const LocationSuccess(LocationFix(
      latitude: 22.7196,
      longitude: 75.8577,
      accuracyM: 10,
    ));
  }
}

class FakeTrafficRepository implements TrafficRepositoryInterface {
  OfficerSelfState officerState = OfficerSelfState(
    dutyStatus: 'OFF_DUTY',
    dutyStatusUpdatedAt: null,
    badgeNumber: 'TP-1001',
    department: 'Test Department',
    isActive: true,
    hasBaseLocation: false,
    locationState: 'NONE',
  );

  Exception? updateError;
  int updateCallCount = 0;
  UpdateOfficerLocationRequest? lastRequest;

  @override
  Future<ClearanceTaskListResponse> getTasks() async =>
      const ClearanceTaskListResponse(tasks: []);

  @override
  Future<ClearanceTaskDetailResponse> getTaskDetail(String taskId) async =>
      throw UnimplementedError();

  @override
  Future<UpdateClearanceTaskResponse> updateTaskState(
    String taskId,
    UpdateClearanceTaskRequest request,
  ) async =>
      throw UnimplementedError();

  @override
  Future<JunctionListResponse> getJunctions() async =>
      const JunctionListResponse(junctions: []);

  @override
  Future<CorridorResponse> getCorridor(String corridorId) async =>
      throw UnimplementedError();

  @override
  Future<OperatorCorridorStatus> getOperatorCorridorStatus() async =>
      const OperatorCorridorStatus();

  @override
  Future<OfficerSelfResponse> getMe() async =>
      OfficerSelfResponse(officer: officerState);

  @override
  Future<UpdateOfficerLocationResponse> updateMyLocation(
    UpdateOfficerLocationRequest request,
  ) async {
    updateCallCount++;
    lastRequest = request;
    if (updateError != null) throw updateError!;
    return UpdateOfficerLocationResponse(
      latitude: request.latitude,
      longitude: request.longitude,
      accuracyM: request.accuracyM,
      updatedAt: '2026-10-12T07:30:00.000Z',
      dutyStatus: request.dutyStatus ?? 'OFF_DUTY',
    );
  }

  @override
  Future<UpdateDutyStatusResponse> updateDutyStatus(
    UpdateDutyStatusRequest request,
  ) async =>
      UpdateDutyStatusResponse(
        dutyStatus: request.dutyStatus,
        dutyStatusUpdatedAt: '2026-10-12T07:30:00.000Z',
      );

  @override
  Future<UnassignedTasksResponse> getUnassignedTasks() async =>
      const UnassignedTasksResponse(tasks: []);

  @override
  Future<ManualAssignResponse> manualAssignTask(
    String taskId,
    ManualAssignRequest request,
  ) async =>
      throw UnimplementedError();
}

Widget wrapWithProviders(
  Widget child, {
  required FakeTrafficRepository repository,
  required FakeLocationService locationService,
}) {
  return ProviderScope(
    overrides: [
      trafficRepositoryProvider.overrideWith((ref) => repository),
      getTrafficTasksUseCaseProvider
          .overrideWith((ref) => GetTrafficTasksUseCase(repository)),
      getTrafficTaskDetailUseCaseProvider
          .overrideWith((ref) => GetTrafficTaskDetailUseCase(repository)),
      updateClearanceTaskUseCaseProvider
          .overrideWith((ref) => UpdateClearanceTaskUseCase(repository)),
      getJunctionsUseCaseProvider
          .overrideWith((ref) => GetJunctionsUseCase(repository)),
      getCorridorUseCaseProvider
          .overrideWith((ref) => GetCorridorUseCase(repository)),
      getOperatorCorridorStatusUseCaseProvider
          .overrideWith((ref) => GetOperatorCorridorStatusUseCase(repository)),
      getOfficerSelfUseCaseProvider
          .overrideWith((ref) => GetOfficerSelfUseCase(repository)),
      updateOfficerLocationUseCaseProvider
          .overrideWith((ref) => UpdateOfficerLocationUseCase(repository)),
      updateDutyStatusUseCaseProvider
          .overrideWith((ref) => UpdateDutyStatusUseCase(repository)),
      getUnassignedTasksUseCaseProvider
          .overrideWith((ref) => GetUnassignedTasksUseCase(repository)),
      manualAssignTaskUseCaseProvider
          .overrideWith((ref) => ManualAssignTaskUseCase(repository)),
      locationServiceProvider.overrideWith((ref) => locationService),
    ],
    child: MaterialApp(
      theme: AppTheme.getPatientTheme(),
      home: child,
    ),
  );
}

void main() {
  group('Officer location and duty state', () {
    testWidgets('1. requests location permission when it has not been granted',
        (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.denied;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(location.requestPermissionCallCount, 1);
      // Still denied, so the flow must not submit.
      expect(repo.updateCallCount, 0);
      expect(find.textContaining('Location permission denied'), findsOneWidget);
    });

    testWidgets('2. explains a permanently denied permission', (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.deniedForever;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 0);
      expect(
        find.textContaining('permanently denied'),
        findsOneWidget,
      );
    });

    testWidgets('3. reports unavailable location services', (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted
        ..serviceEnabled = false;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 0);
      expect(find.textContaining('Location services are turned off'),
          findsOneWidget);
    });

    testWidgets('4. submits the fix and reflects the server-confirmed state',
        (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted
        ..responses.addAll([
          const LocationSuccess(LocationFix(
            latitude: 22.7196,
            longitude: 75.8577,
            accuracyM: 12,
          ))
        ]);

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 1);
      expect(repo.lastRequest?.latitude, 22.7196);
      expect(repo.lastRequest?.longitude, 75.8577);
      expect(repo.lastRequest?.accuracyM, 12);

      // The last-update line now reflects a successfully reported location.
      expect(find.textContaining('Reported'), findsOneWidget);
      // Coordinates are never shown to the officer.
      expect(find.textContaining('22.7196'), findsNothing);
    });

    testWidgets('5. a failed update is retryable', (tester) async {
      final repo = FakeTrafficRepository()
        ..updateError = EmergencyException.network();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 1);
      expect(find.textContaining('Network error'), findsOneWidget);

      // Clear the failure and retry.
      repo.updateError = null;
      await tester.tap(find.text('Update Location'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 2);
      expect(find.textContaining('Reported'), findsOneWidget);
    });

    testWidgets('6. shows the last successful update time', (tester) async {
      final repo = FakeTrafficRepository()
        ..officerState = OfficerSelfState(
          dutyStatus: 'ON_DUTY',
          dutyStatusUpdatedAt: '2026-10-12T07:00:00.000Z',
          badgeNumber: 'TP-1001',
          department: 'Test Department',
          isActive: true,
          lastLatitude: 22.7196,
          lastLongitude: 75.8577,
          locationUpdatedAt: '2026-10-12T07:00:00.000Z',
          hasBaseLocation: true,
          locationState: 'FRESH',
        );
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      expect(find.text('On Duty'), findsOneWidget);
      // A relative time is shown instead of raw coordinates.
      expect(find.textContaining('Reported'), findsOneWidget);
      expect(find.textContaining('22.7196'), findsNothing);
      expect(find.textContaining('-122.41'), findsNothing);
    });

    testWidgets('7. duty toggle reports the new duty status', (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      // Off duty -> going on duty submits a location AND sets ON_DUTY.
      await tester.tap(find.text('Go On Duty'));
      await tester.pumpAndSettle();

      expect(repo.updateCallCount, 1);
      expect(repo.lastRequest?.dutyStatus, 'ON_DUTY');
      expect(find.text('On Duty'), findsOneWidget);
    });

    testWidgets('8. avoids duplicate submissions while one is in flight',
        (tester) async {
      final repo = FakeTrafficRepository();
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted;

      await tester.pumpWidget(wrapWithProviders(
        const Scaffold(body: _TestHarness()),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      // Tap repeatedly while the first request is still in flight.
      const dutyButton = Key('duty-toggle');
      await tester.tap(find.byKey(dutyButton));
      await tester.pump();
      await tester.tap(find.byKey(dutyButton));
      await tester.pump();
      await tester.pumpAndSettle();

      // Only one request reaches the repository.
      expect(repo.updateCallCount, 1);
    });

    testWidgets('9. operations screen renders the duty panel', (tester) async {
      final repo = FakeTrafficRepository()
        ..officerState = OfficerSelfState(
          dutyStatus: 'ON_DUTY',
          dutyStatusUpdatedAt: '2026-10-12T07:00:00.000Z',
          badgeNumber: 'TP-1001',
          isActive: true,
          lastLatitude: 22.7196,
          lastLongitude: 75.8577,
          locationUpdatedAt: '2026-10-12T07:00:00.000Z',
          hasBaseLocation: false,
          locationState: 'FRESH',
        );
      final location = FakeLocationService()
        ..permissionStatus = LocationPermissionStatus.granted;

      await tester.pumpWidget(wrapWithProviders(
        const TrafficOperationsScreen(),
        repository: repo,
        locationService: location,
      ));
      await tester.pumpAndSettle();

      expect(find.text('On Duty'), findsOneWidget);
      expect(find.text('Update Location'), findsOneWidget);
      expect(find.text('Go Off Duty'), findsOneWidget);
      expect(
        find.textContaining('proximity to each junction'),
        findsOneWidget,
      );
    });
  });
}

/// Small harness that drives [OfficerSelfNotifier] so the location flow can be
/// exercised without the full operations screen.
class _TestHarness extends ConsumerWidget {
  const _TestHarness();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(officerSelfNotifierProvider);
    final notifier = ref.read(officerSelfNotifierProvider.notifier);

    if (state.flowState == OfficerSelfUiFlowState.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.load();
      });
    }

    final officer = state.officer;
    final isOnDuty = officer?.isOnDuty ?? false;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(isOnDuty ? 'On Duty' : 'Off Duty'),
        Text(officer?.locationSummary ?? 'No location reported yet'),
        if (state.error != null) Text(state.error!),
        ElevatedButton(
          key: const Key('update-location'),
          onPressed: state.isSubmittingLocation
              ? null
              : () => notifier.reportLocation(setOnDuty: false),
          child: const Text('Update Location'),
        ),
        ElevatedButton(
          key: const Key('duty-toggle'),
          onPressed: state.isSubmittingLocation
              ? null
              : () {
                  if (isOnDuty) {
                    notifier.setDutyStatus('OFF_DUTY');
                  } else {
                    notifier.reportLocation(setOnDuty: true);
                  }
                },
          child: Text(isOnDuty ? 'Go Off Duty' : 'Go On Duty'),
        ),
      ],
    );
  }
}
