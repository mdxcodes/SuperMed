import 'package:supermed/data/traffic/models/traffic_models.dart';

abstract class TrafficRepositoryInterface {
  /// Clearance tasks assigned to the authenticated officer.
  Future<ClearanceTaskListResponse> getTasks();

  /// Detail for a single assigned clearance task.
  Future<ClearanceTaskDetailResponse> getTaskDetail(String taskId);

  /// Prepare a route segment (mark as preparing for clearance)
  Future<UpdateClearanceTaskResponse> prepareSegment(String segmentId);

  /// Clear a route segment (mark as cleared)
  Future<UpdateClearanceTaskResponse> clearSegment(String segmentId);

  /// Block a route segment (mark as blocked with reason and notes)
  Future<UpdateClearanceTaskResponse> blockSegment(
    String segmentId, {
    String? reason,
    String? notes,
  });

  /// Active junctions.
  Future<JunctionListResponse> getJunctions();

  /// Corridor status with ordered segments.
  Future<CorridorResponse> getCorridor(String corridorId);

  /// Corridor clearance state for the operator's active trip.
  Future<OperatorCorridorStatus> getOperatorCorridorStatus();

  /// The authenticated officer's own duty and location state.
  Future<OfficerSelfResponse> getMe();

  /// Report the officer's own duty location.
  Future<UpdateOfficerLocationResponse> updateMyLocation(
    UpdateOfficerLocationRequest request,
  );

  /// Set the officer's own duty status.
  Future<UpdateDutyStatusResponse> updateDutyStatus(UpdateDutyStatusRequest request);

  /// Tasks with no eligible officer (admin only).
  Future<UnassignedTasksResponse> getUnassignedTasks();

  /// Manual admin assignment of a task to a specific officer (admin only).
  Future<ManualAssignResponse> manualAssignTask(
    String taskId,
    ManualAssignRequest request,
  );
}
