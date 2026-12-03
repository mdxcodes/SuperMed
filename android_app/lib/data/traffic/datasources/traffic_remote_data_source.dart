import 'package:dio/dio.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

/// Remote data source for Traffic Police clearance endpoints.
///
/// Talks to `/traffic/*` and the operator corridor endpoint `/operator/corridor-status`.
class TrafficRemoteDataSource {
  final ApiClient _apiClient;

  TrafficRemoteDataSource(this._apiClient);

  /// GET /traffic/tasks - clearance tasks assigned to the authenticated officer.
  Future<ClearanceTaskListResponse> getTasks() async {
    try {
      final response = await _apiClient.dio.get('/traffic/tasks');
      return ClearanceTaskListResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /traffic/tasks/:id - detail for a single assigned clearance task.
  Future<ClearanceTaskDetailResponse> getTaskDetail(String taskId) async {
    try {
      final response = await _apiClient.dio.get('/traffic/tasks/$taskId');
      return ClearanceTaskDetailResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /route-segments/:id/prepare - mark a route segment as preparing for clearance.
  Future<UpdateClearanceTaskResponse> prepareSegment(String taskId) async {
    try {
      final response = await _apiClient.dio.post(
        '/traffic/tasks/$taskId/state',
        data: {'newState': 'PREPARING'},
      );
      return UpdateClearanceTaskResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /traffic/tasks/:id/state - mark a clearance task as cleared.
  Future<UpdateClearanceTaskResponse> clearSegment(String taskId) async {
    try {
      final response = await _apiClient.dio.post(
        '/traffic/tasks/$taskId/state',
        data: {'newState': 'CLEARED'},
      );
      return UpdateClearanceTaskResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /traffic/tasks/:id/state - mark a clearance task as blocked.
  Future<UpdateClearanceTaskResponse> blockSegment(
    String taskId, {
    String? reason,
    String? notes,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        '/traffic/tasks/$taskId/state',
        data: <String, dynamic>{
          'newState': 'BLOCKED',
          if (reason != null && reason.isNotEmpty) 'blockageReason': reason,
          if (notes != null && notes.isNotEmpty) 'blockageNotes': notes,
        },
      );
      return UpdateClearanceTaskResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /traffic/junctions - list active junctions.
  Future<JunctionListResponse> getJunctions() async {
    try {
      final response = await _apiClient.dio.get('/traffic/junctions');
      return JunctionListResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /traffic/corridors/:id - corridor status with ordered segments.
  Future<CorridorResponse> getCorridor(String corridorId) async {
    try {
      final response = await _apiClient.dio.get('/traffic/corridors/$corridorId');
      return CorridorResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /traffic/me - the authenticated officer's own duty + location state.
  Future<OfficerSelfResponse> getMe() async {
    try {
      final response = await _apiClient.dio.get('/traffic/me');
      return OfficerSelfResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /traffic/me/location - report the officer's own duty location.
  Future<UpdateOfficerLocationResponse> updateMyLocation(
    UpdateOfficerLocationRequest request,
  ) async {
    try {
      final response = await _apiClient.dio.post(
        '/traffic/me/location',
        data: request.toJson(),
      );
      return UpdateOfficerLocationResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// PATCH /traffic/me/duty-status - set the officer's own duty status.
  Future<UpdateDutyStatusResponse> updateDutyStatus(
    UpdateDutyStatusRequest request,
  ) async {
    try {
      final response = await _apiClient.dio.patch(
        '/traffic/me/duty-status',
        data: request.toJson(),
      );
      return UpdateDutyStatusResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /traffic/unassigned - tasks with no eligible officer (admin only).
  Future<UnassignedTasksResponse> getUnassignedTasks() async {
    try {
      final response = await _apiClient.dio.get('/traffic/unassigned');
      return UnassignedTasksResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /traffic/tasks/:id/assign - manual admin assignment (admin only).
  Future<ManualAssignResponse> manualAssignTask(
    String taskId,
    ManualAssignRequest request,
  ) async {
    try {
      final response = await _apiClient.dio.post(
        '/traffic/tasks/$taskId/assign',
        data: request.toJson(),
      );
      return ManualAssignResponse.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /operator/corridor-status - corridor clearance state for the active trip.
  Future<OperatorCorridorStatus> getOperatorCorridorStatus() async {
    try {
      final response = await _apiClient.dio.get('/operator/corridor-status');
      return OperatorCorridorStatus.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Exception _handleError(DioException e) {
    switch (e.type) {
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ??
            'Traffic request failed';
        if (statusCode == 401) {
          return EmergencyException.unauthorized(message);
        } else if (statusCode == 403) {
          return EmergencyException.forbidden(message);
        } else if (statusCode == 404) {
          return EmergencyException.notFound(message);
        } else if (statusCode == 409) {
          return EmergencyException.conflict(message);
        } else if (statusCode == 400) {
          return EmergencyException.validation(message);
        } else if (statusCode == 429) {
          return EmergencyException.tooManyRequests(message);
        }
        return EmergencyException.server(message);
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return EmergencyException.timeout();
      case DioExceptionType.connectionError:
        return EmergencyException.network();
      default:
        return EmergencyException.unknown(e.message ?? 'Unknown error');
    }
  }
}
