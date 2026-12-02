import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/traffic/repositories/traffic_repository.dart';
import 'package:supermed/domain/traffic/usecases/traffic_usecases.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_providers.dart';
import 'package:supermed/features/traffic_police/presentation/screens/traffic_operations_screen.dart';
import 'package:supermed/features/traffic_police/presentation/screens/junction_detail_screen.dart';
import 'package:supermed/features/traffic_police/presentation/screens/blockage_report_screen.dart';
import 'package:supermed/features/operator/presentation/widgets/corridor_status_card.dart';

// ---------------------------------------------------------------------------
// Test data helpers
// ---------------------------------------------------------------------------

ClearanceTask buildTask({
  String id = 'task-1',
  String junctionName = 'Palasia Junction',
  String status = 'PENDING',
  String? blockageReason,
  String? blockageReasonLabel,
  String? blockageNotes,
  int? etaMinutes = 6,
  List<ClearanceTaskEvent>? events,
}) {
  return ClearanceTask(
    id: id,
    routeSegmentId: 'segment-1',
    emergencyId: 'emergency-1',
    emergencyType: 'CARDIAC',
    priority: 'P1',
    taskStatus: _statusFromString(status),
    junction: TrafficJunction(
      id: 'junction-1',
      name: junctionName,
      description: 'Demo junction',
      latitude: 37.78,
      longitude: -122.41,
      approachDirections: const ['NORTH', 'SOUTH'],
      signalState: 'RED',
    ),
    roadSegmentName: '$junctionName approach',
    approachDirection: 'NORTH',
    routePhase: 'TO_PATIENT',
    sequenceNumber: 1,
    ambulanceCallSign: 'AMB-001',
    ambulanceEtaMinutes: etaMinutes,
    blockageReason: blockageReason,
    blockageReasonLabel: blockageReasonLabel,
    blockageNotes: blockageNotes,
    createdAt: '2026-10-12T05:00:00.000Z',
    notifiedAt: '2026-10-12T05:00:00.000Z',
    updatedAt: '2026-10-12T05:00:00.000Z',
    events: events,
  );
}

ClearanceTaskStatus _statusFromString(String value) {
  switch (value) {
    case 'PENDING':
      return ClearanceTaskStatus.pending;
    case 'PREPARING':
      return ClearanceTaskStatus.preparing;
    case 'CLEARED':
      return ClearanceTaskStatus.cleared;
    case 'BLOCKED':
      return ClearanceTaskStatus.blocked;
    case 'CANCELLED':
      return ClearanceTaskStatus.cancelled;
    default:
      return ClearanceTaskStatus.expired;
  }
}

RouteSegmentSummary buildSegment({
  String id = 'seg-1',
  int sequenceNumber = 1,
  String clearanceState = 'PENDING',
  String junctionName = 'Palasia Junction',
  int? etaMinutes,
}) {
  return RouteSegmentSummary(
    id: id,
    sequenceNumber: sequenceNumber,
    routePhase: 'TO_PATIENT',
    clearanceState: clearanceState,
    junction: TrafficJunction(
      id: 'junction-$id',
      name: junctionName,
      approachDirections: const ['NORTH'],
      signalState: 'RED',
    ),
    roadSegmentName: '$junctionName approach',
    approachDirection: 'NORTH',
    ambulanceEtaMinutes: etaMinutes,
  );
}

// ---------------------------------------------------------------------------
// Mock repository
// ---------------------------------------------------------------------------

class MockTrafficRepository implements TrafficRepositoryInterface {
  List<ClearanceTask> tasks = [];
  ClearanceTaskDetailResponse? detailResponse;
  UpdateClearanceTaskResponse? updateResponse;
  OperatorCorridorStatus? corridorStatus;

  Exception? tasksError;
  Exception? detailError;
  Exception? updateError;

  final List<UpdateClearanceTaskRequest> submittedRequests = [];
  int taskListCallCount = 0;
  int detailCallCount = 0;
  int corridorCallCount = 0;
  int meCallCount = 0;
  int locationCallCount = 0;
  int dutyCallCount = 0;

  /// Test doubles for the officer self-service endpoints.
  OfficerSelfResponse? selfResponse;
  UpdateOfficerLocationResponse? locationResponse;
  Exception? locationError;
  UpdateDutyStatusResponse? dutyResponse;

  /// When true, the first [updateTaskState] throws to simulate a duplicate.
  bool failFirstUpdateAsDuplicate = false;

  MockTrafficRepository();

  @override
  Future<OfficerSelfResponse> getMe() async {
    meCallCount++;
    return selfResponse ??
        OfficerSelfResponse(
          officer: OfficerSelfState(
            dutyStatus: 'ON_DUTY',
            dutyStatusUpdatedAt: '2026-10-12T06:00:00.000Z',
            badgeNumber: 'TP-1001',
            department: 'Test Traffic Department',
            isActive: true,
            lastLatitude: 37.7801,
            lastLongitude: -122.4105,
            locationAccuracyM: 12,
            locationUpdatedAt: '2026-10-12T06:00:00.000Z',
            hasBaseLocation: true,
            locationState: 'FRESH',
          ),
        );
  }

  @override
  Future<UpdateOfficerLocationResponse> updateMyLocation(
    UpdateOfficerLocationRequest request,
  ) async {
    locationCallCount++;
    if (locationError != null) throw locationError!;
    return locationResponse ??
        UpdateOfficerLocationResponse(
          latitude: request.latitude,
          longitude: request.longitude,
          accuracyM: request.accuracyM,
          updatedAt: '2026-10-12T07:00:00.000Z',
          dutyStatus: request.dutyStatus ?? 'OFF_DUTY',
        );
  }

  @override
  Future<UpdateDutyStatusResponse> updateDutyStatus(
    UpdateDutyStatusRequest request,
  ) async {
    dutyCallCount++;
    return dutyResponse ??
        UpdateDutyStatusResponse(
          dutyStatus: request.dutyStatus,
          dutyStatusUpdatedAt: '2026-10-12T07:00:00.000Z',
        );
  }

  @override
  Future<UnassignedTasksResponse> getUnassignedTasks() async =>
      UnassignedTasksResponse(tasks: const []);

  @override
  Future<ManualAssignResponse> manualAssignTask(
    String taskId,
    ManualAssignRequest request,
  ) async =>
      ManualAssignResponse(
        task: buildTask(id: taskId),
        assignmentMethod: 'MANUAL',
        changed: true,
      );

  @override
  Future<ClearanceTaskListResponse> getTasks() async {
    taskListCallCount++;
    if (tasksError != null) throw tasksError!;
    return ClearanceTaskListResponse(tasks: tasks);
  }

  @override
  Future<ClearanceTaskDetailResponse> getTaskDetail(String taskId) async {
    detailCallCount++;
    if (detailError != null) throw detailError!;
    return detailResponse ??
        ClearanceTaskDetailResponse(task: buildTask(id: taskId));
  }

  @override
  Future<UpdateClearanceTaskResponse> updateTaskState(
    String taskId,
    UpdateClearanceTaskRequest request,
  ) async {
    submittedRequests.add(request);
    if (failFirstUpdateAsDuplicate && submittedRequests.length == 1) {
      throw EmergencyException.conflict(
          'Invalid transition from CLEARED to CLEARED');
    }
    if (updateError != null) throw updateError!;
    return updateResponse ??
        UpdateClearanceTaskResponse(task: buildTask(id: taskId));
  }

  @override
  Future<JunctionListResponse> getJunctions() async {
    return JunctionListResponse(junctions: const []);
  }

  @override
  Future<CorridorResponse> getCorridor(String corridorId) async {
    return CorridorResponse(
      corridor: Corridor(
        id: corridorId,
        emergencyId: 'emergency-1',
        currentRoutePhase: 'TO_PATIENT',
        corridorStatus: 'ACTIVE',
        segments: const [],
        createdAt: '2026-10-12T05:00:00.000Z',
        updatedAt: '2026-10-12T05:00:00.000Z',
      ),
    );
  }

  @override
  Future<OperatorCorridorStatus> getOperatorCorridorStatus() async {
    corridorCallCount++;
    return corridorStatus ?? const OperatorCorridorStatus();
  }
}

Widget wrapWithProviders(
  Widget child,
  TrafficRepositoryInterface repo, {
  List<Override> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      trafficRemoteDataSourceProvider.overrideWith((ref) => throw UnimplementedError()),
      trafficRepositoryProvider.overrideWith((ref) => repo),
      getTrafficTasksUseCaseProvider.overrideWith(
        (ref) => GetTrafficTasksUseCase(repo),
      ),
      getTrafficTaskDetailUseCaseProvider.overrideWith(
        (ref) => GetTrafficTaskDetailUseCase(repo),
      ),
      updateClearanceTaskUseCaseProvider.overrideWith(
        (ref) => UpdateClearanceTaskUseCase(repo),
      ),
      getJunctionsUseCaseProvider.overrideWith(
        (ref) => GetJunctionsUseCase(repo),
      ),
      getCorridorUseCaseProvider.overrideWith(
        (ref) => GetCorridorUseCase(repo),
      ),
      getOperatorCorridorStatusUseCaseProvider.overrideWith(
        (ref) => GetOperatorCorridorStatusUseCase(repo),
      ),
      ...extraOverrides,
    ],
    child: MaterialApp(
      theme: AppTheme.getPatientTheme(),
      home: child,
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Drags the page down until [finder] exists in the lazily built list, then
/// centres and settles it.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 25; i++) {
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      return;
    }
    final scrollable = find.byType(Scrollable).first;
    if (scrollable.evaluate().isEmpty) return;
    await tester.drag(scrollable, const Offset(0, -250));
    await tester.pumpAndSettle();
  }
  throw StateError('scrollTo: finder $finder never became visible');
}

void main() {
  group('Traffic Operations screen', () {
    testWidgets('1. renders loading state initially', (tester) async {
      final repo = MockTrafficRepository();
      await tester.pumpWidget(
        wrapWithProviders(const TrafficOperationsScreen(), repo),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();
    });

    testWidgets('2. renders empty state when no tasks assigned', (tester) async {
      final repo = MockTrafficRepository();
      await tester.pumpWidget(
        wrapWithProviders(const TrafficOperationsScreen(), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Assigned Tasks'), findsOneWidget);
      expect(repo.taskListCallCount, 1);
    });

    testWidgets('3. renders assigned tasks with status and details',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.tasks = [
        buildTask(id: 't1', junctionName: 'Palasia Junction'),
        buildTask(id: 't2', junctionName: 'MG Road Junction', status: 'PREPARING'),
      ];

      await tester.pumpWidget(
        wrapWithProviders(const TrafficOperationsScreen(), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Palasia Junction'), findsOneWidget);
      expect(find.text('MG Road Junction'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Preparing Traffic'), findsOneWidget);
      expect(find.text('P1'), findsWidgets);
      expect(find.text('2 active tasks'), findsOneWidget);
    });

    testWidgets('4. shows retryable error state on failure', (tester) async {
      final repo = MockTrafficRepository();
      repo.tasksError = EmergencyException.network();

      await tester.pumpWidget(
        wrapWithProviders(const TrafficOperationsScreen(), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      // Recover by clearing the error and tapping retry.
      repo.tasksError = null;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();

      expect(find.text('No Assigned Tasks'), findsOneWidget);
    });

    testWidgets('5. shows blocked task with reason', (tester) async {
      final repo = MockTrafficRepository();
      repo.tasks = [
        buildTask(
          id: 't1',
          status: 'BLOCKED',
          blockageReason: 'ROAD_BLOCKED',
          blockageReasonLabel: 'Road blocked',
          blockageNotes: 'Two car pileup',
        ),
      ];

      await tester.pumpWidget(
        wrapWithProviders(const TrafficOperationsScreen(), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Blocked'), findsOneWidget);
      expect(find.text('Road blocked'), findsOneWidget);
      expect(find.text('Two car pileup'), findsOneWidget);
    });
  });

  group('Junction detail screen', () {
    testWidgets('6. renders junction detail with next action', (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse =
          ClearanceTaskDetailResponse(task: buildTask(id: 'task-1'));

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Palasia Junction'), findsOneWidget);
      expect(find.text('Start Preparing'), findsOneWidget);
      expect(find.text('Confirm Route Clear'), findsOneWidget);
      expect(find.text('Report Blockage'), findsOneWidget);

      await scrollTo(tester, find.text('Task History'));
      expect(find.text('Task History'), findsOneWidget);
    });

    testWidgets('7. successful clearance submits CLEARED and shows snackbar',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse = ClearanceTaskDetailResponse(
        task: buildTask(id: 'task-1', status: 'PREPARING'),
      );
      repo.updateResponse = UpdateClearanceTaskResponse(
        task: buildTask(id: 'task-1', status: 'CLEARED'),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Route Clear'));
      await tester.pumpAndSettle();

      // Confirmation step must be used to avoid accidental submissions.
      expect(find.text('Confirm'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(repo.submittedRequests, hasLength(1));
      expect(repo.submittedRequests.single.newState, 'CLEARED');
      expect(find.text('Segment confirmed clear'), findsOneWidget);
      // Backend-confirmed state is reflected.
      expect(find.text('Cleared'), findsOneWidget);
    });

    testWidgets('8. failed clearance shows recoverable error', (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse = ClearanceTaskDetailResponse(
        task: buildTask(id: 'task-1', status: 'PREPARING'),
      );
      repo.updateError = EmergencyException.conflict(
          'Task already cleared by another action');

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Route Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(
        find.text('Task already cleared by another action'),
        findsOneWidget,
      );
      // Task remains PREPARING - not optimistically changed to cleared.
      expect(find.text('Preparing Traffic'), findsOneWidget);
    });

    testWidgets('9. duplicate action is rejected and does not change state',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse = ClearanceTaskDetailResponse(
        task: buildTask(id: 'task-1', status: 'PREPARING'),
      );
      // A repeat of an already-applied state is rejected server-side, which is
      // the authoritative guard against a double submission.
      repo.failFirstUpdateAsDuplicate = true;

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      // First submission is rejected with a recoverable conflict.
      await tester.tap(find.text('Confirm Route Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(
        find.text('Invalid transition from CLEARED to CLEARED'),
        findsOneWidget,
      );
      // Task was not optimistically flipped to cleared.
      expect(find.text('Preparing Traffic'), findsOneWidget);
      expect(repo.submittedRequests, hasLength(1));

      // A clean retry is still possible after the recoverable failure.
      repo.failFirstUpdateAsDuplicate = false;
      repo.updateResponse = UpdateClearanceTaskResponse(
        task: buildTask(id: 'task-1', status: 'CLEARED'),
      );

      await tester.tap(find.text('Confirm Route Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      // Two attempts reached the backend, and the displayed state came back
      // from the server response rather than being guessed locally.
      expect(repo.submittedRequests, hasLength(2));
      expect(repo.submittedRequests.last.newState, 'CLEARED');
      expect(find.text('Cleared'), findsOneWidget);
    });

    testWidgets('10. blocks a task and reports through backend', (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse =
          ClearanceTaskDetailResponse(task: buildTask(id: 'task-1'));
      repo.updateResponse = UpdateClearanceTaskResponse(
        task: buildTask(
          id: 'task-1',
          status: 'BLOCKED',
          blockageReason: 'HEAVY_CONGESTION',
          blockageReasonLabel: 'Heavy congestion',
        ),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Report Blockage'));
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('Heavy congestion'));
      await tester.tap(find.text('Heavy congestion'));
      await tester.pump();
      await scrollTo(tester, find.text('Submit Blockage Report'));
      await tester.tap(find.text('Submit Blockage Report'));
      await tester.pumpAndSettle();

      expect(repo.submittedRequests, hasLength(1));
      expect(repo.submittedRequests.single.newState, 'BLOCKED');
      expect(
        repo.submittedRequests.single.blockageReason,
        BlockageReason.heavyCongestion,
      );
      expect(find.text('Blockage reported'), findsOneWidget);
    });

    testWidgets('11. terminal task shows no actions', (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse = ClearanceTaskDetailResponse(
        task: buildTask(id: 'task-1', status: 'CANCELLED'),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start Preparing'), findsNothing);
      expect(find.text('Confirm Route Clear'), findsNothing);
      expect(find.text('Report Blockage'), findsNothing);
      expect(
        find.text('This task was cancelled and cannot be reopened.'),
        findsOneWidget,
      );
    });

    testWidgets('11b. cleared task records explicit passage', (tester) async {
      final repo = MockTrafficRepository();
      repo.detailResponse = ClearanceTaskDetailResponse(
        task: buildTask(id: 'task-1', status: 'CLEARED'),
      );
      repo.updateResponse = UpdateClearanceTaskResponse(
        task: buildTask(id: 'task-1', status: 'CLEARED'),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cleared'), findsOneWidget);
      // Clearing alone must not offer or imply that passage already happened.
      expect(find.text('Mark Passed'), findsOneWidget);
      expect(find.text('Confirm Route Clear'), findsNothing);

      await tester.tap(find.text('Mark Passed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(repo.submittedRequests, hasLength(1));
      expect(repo.submittedRequests.single.newState, 'PASSED');
      expect(find.text('Ambulance passage recorded'), findsOneWidget);
    });

    testWidgets('12. stale assignment state surfaces a load error',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.detailError = EmergencyException.forbidden(
          'Not authorized to view this task');

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not authorized to view this task'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });
  });

  group('Blockage report screen', () {
    testWidgets('13. returns selected reason and note', (tester) async {
      BlockageReportResult? result;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getPatientTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const BlockageReportScreen(taskId: 'task-1'),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('Accident ahead'));
      await tester.tap(find.text('Accident ahead'));
      await tester.pump();
      await scrollTo(tester, find.byType(TextFormField));
      await tester.enterText(find.byType(TextFormField), 'Two car pileup');
      await scrollTo(tester, find.text('Submit Blockage Report'));
      await tester.tap(find.text('Submit Blockage Report'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.reason, BlockageReason.accidentAhead);
      expect(result!.notes, 'Two car pileup');
    });
  });

  group('Operator corridor status card', () {
    testWidgets('14. shows next junction with police status and ETA',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.corridorStatus = OperatorCorridorStatus(
        corridorStatus: 'ACTIVE',
        activePhase: 'TO_PATIENT',
        segments: [
          buildSegment(id: 's1', sequenceNumber: 1, clearanceState: 'PASSED'),
          buildSegment(
            id: 's2',
            sequenceNumber: 2,
            clearanceState: 'PENDING',
            junctionName: 'MG Road Junction',
            etaMinutes: 9,
          ),
        ],
        nextSegment: buildSegment(
          id: 's2',
          sequenceNumber: 2,
          clearanceState: 'PENDING',
          junctionName: 'MG Road Junction',
          etaMinutes: 9,
        ),
        blockedSegments: const [],
      );

      await tester.pumpWidget(
        wrapWithProviders(const Scaffold(body: CorridorStatusCard()), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('NEXT JUNCTION'), findsOneWidget);
      expect(find.text('MG Road Junction'), findsOneWidget);
      expect(find.text('POLICE STATUS'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('ETA'), findsOneWidget);
      expect(find.text('9 min'), findsOneWidget);
    });

    testWidgets('15. shows blocked obstruction notice', (tester) async {
      final repo = MockTrafficRepository();
      repo.corridorStatus = OperatorCorridorStatus(
        corridorStatus: 'ACTIVE',
        activePhase: 'TO_PATIENT',
        segments: [buildSegment(id: 's1', clearanceState: 'BLOCKED')],
        blockedSegments: [buildSegment(id: 's1', clearanceState: 'BLOCKED')],
      );

      await tester.pumpWidget(
        wrapWithProviders(const Scaffold(body: CorridorStatusCard()), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Route Obstruction'), findsOneWidget);
      expect(find.textContaining('Dispatch/control coordination is required'),
          findsOneWidget);
      // No fabricated replacement route is presented.
      expect(find.textContaining('Alternate route'), findsNothing);
    });

    testWidgets('16. hidden when no corridor exists', (tester) async {
      final repo = MockTrafficRepository();
      repo.corridorStatus = const OperatorCorridorStatus(
        corridorStatus: null,
        segments: [],
      );

      await tester.pumpWidget(
        wrapWithProviders(const Scaffold(body: CorridorStatusCard()), repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Green Corridor'), findsNothing);
    });
  });

  group('Authorization', () {
    testWidgets('17. unauthorized officer cannot manage another task',
        (tester) async {
      final repo = MockTrafficRepository();
      repo.detailError = EmergencyException.forbidden(
          'Not authorized to update this task');

      await tester.pumpWidget(
        wrapWithProviders(
          const TrafficJunctionDetailScreen(taskId: 'task-1'),
          repo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not authorized to update this task'), findsOneWidget);
      // No actionable buttons are offered.
      expect(find.text('Confirm Route Clear'), findsNothing);
      expect(find.text('Report Blockage'), findsNothing);
    });
  });
}

