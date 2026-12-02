import 'package:supermed/data/traffic/datasources/traffic_remote_data_source.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/traffic/repositories/traffic_repository.dart';

class TrafficRepository implements TrafficRepositoryInterface {
  final TrafficRemoteDataSource _remoteDataSource;

  TrafficRepository(this._remoteDataSource);

  @override
  Future<ClearanceTaskListResponse> getTasks() async {
    return await _remoteDataSource.getTasks();
  }

  @override
  Future<ClearanceTaskDetailResponse> getTaskDetail(String taskId) async {
    return await _remoteDataSource.getTaskDetail(taskId);
  }

  @override
  Future<UpdateClearanceTaskResponse> prepareSegment(String segmentId) async {
    return await _remoteDataSource.prepareSegment(segmentId);
  }

  @override
  Future<UpdateClearanceTaskResponse> clearSegment(String segmentId) async {
    return await _remoteDataSource.clearSegment(segmentId);
  }

  @override
  Future<UpdateClearanceTaskResponse> blockSegment(
    String segmentId, {
    String? reason,
    String? notes,
  }) async {
    return await _remoteDataSource.blockSegment(segmentId, reason: reason, notes: notes);
  }

  @override
  Future<JunctionListResponse> getJunctions() async {
    return await _remoteDataSource.getJunctions();
  }

  @override
  Future<CorridorResponse> getCorridor(String corridorId) async {
    return await _remoteDataSource.getCorridor(corridorId);
  }

  @override
  Future<OperatorCorridorStatus> getOperatorCorridorStatus() async {
    return await _remoteDataSource.getOperatorCorridorStatus();
  }

  @override
  Future<OfficerSelfResponse> getMe() async {
    return await _remoteDataSource.getMe();
  }

  @override
  Future<UpdateOfficerLocationResponse> updateMyLocation(
    UpdateOfficerLocationRequest request,
  ) async {
    return await _remoteDataSource.updateMyLocation(request);
  }

  @override
  Future<UpdateDutyStatusResponse> updateDutyStatus(
    UpdateDutyStatusRequest request,
  ) async {
    return await _remoteDataSource.updateDutyStatus(request);
  }

  @override
  Future<UnassignedTasksResponse> getUnassignedTasks() async {
    return await _remoteDataSource.getUnassignedTasks();
  }

  @override
  Future<ManualAssignResponse> manualAssignTask(
    String taskId,
    ManualAssignRequest request,
  ) async {
    return await _remoteDataSource.manualAssignTask(taskId, request);
  }
}
