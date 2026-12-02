import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/traffic/repositories/traffic_repository.dart';

class GetTrafficTasksUseCase {
  final TrafficRepositoryInterface _repository;

  GetTrafficTasksUseCase(this._repository);

  Future<ClearanceTaskListResponse> call() {
    return _repository.getTasks();
  }
}

class GetTrafficTaskDetailUseCase {
  final TrafficRepositoryInterface _repository;

  GetTrafficTaskDetailUseCase(this._repository);

  Future<ClearanceTaskDetailResponse> call(String taskId) {
    return _repository.getTaskDetail(taskId);
  }
}

class UpdateClearanceTaskUseCase {
  final TrafficRepositoryInterface _repository;

  UpdateClearanceTaskUseCase(this._repository);

  /// Prepare a route segment (mark as preparing for clearance)
  Future<ClearanceTask> prepareSegment(String segmentId) async {
    final response = await _repository.prepareSegment(segmentId);
    return response.task;
  }

  /// Clear a route segment (mark as cleared)
  Future<ClearanceTask> clearSegment(String segmentId) async {
    final response = await _repository.clearSegment(segmentId);
    return response.task;
  }

  /// Block a route segment (mark as blocked with reason and notes)
  Future<ClearanceTask> blockSegment(
    String segmentId, {
    String? reason,
    String? notes,
  }) async {
    final response = await _repository.blockSegment(segmentId, reason: reason, notes: notes);
    return response.task;
  }
}

class GetJunctionsUseCase {
  final TrafficRepositoryInterface _repository;

  GetJunctionsUseCase(this._repository);

  Future<JunctionListResponse> call() {
    return _repository.getJunctions();
  }
}

class GetCorridorUseCase {
  final TrafficRepositoryInterface _repository;

  GetCorridorUseCase(this._repository);

  Future<CorridorResponse> call(String corridorId) {
    return _repository.getCorridor(corridorId);
  }
}

class GetOperatorCorridorStatusUseCase {
  final TrafficRepositoryInterface _repository;

  GetOperatorCorridorStatusUseCase(this._repository);

  Future<OperatorCorridorStatus> call() {
    return _repository.getOperatorCorridorStatus();
  }
}

class GetOfficerSelfUseCase {
  final TrafficRepositoryInterface _repository;

  GetOfficerSelfUseCase(this._repository);

  Future<OfficerSelfResponse> call() {
    return _repository.getMe();
  }
}

class UpdateOfficerLocationUseCase {
  final TrafficRepositoryInterface _repository;

  UpdateOfficerLocationUseCase(this._repository);

  Future<UpdateOfficerLocationResponse> call(
    UpdateOfficerLocationRequest request,
  ) {
    return _repository.updateMyLocation(request);
  }
}

class UpdateDutyStatusUseCase {
  final TrafficRepositoryInterface _repository;

  UpdateDutyStatusUseCase(this._repository);

  Future<UpdateDutyStatusResponse> call(UpdateDutyStatusRequest request) {
    return _repository.updateDutyStatus(request);
  }
}

class GetUnassignedTasksUseCase {
  final TrafficRepositoryInterface _repository;

  GetUnassignedTasksUseCase(this._repository);

  Future<UnassignedTasksResponse> call() {
    return _repository.getUnassignedTasks();
  }
}

class ManualAssignTaskUseCase {
  final TrafficRepositoryInterface _repository;

  ManualAssignTaskUseCase(this._repository);

  Future<ManualAssignResponse> call(String taskId, ManualAssignRequest request) {
    return _repository.manualAssignTask(taskId, request);
  }
}
