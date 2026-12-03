import 'package:dio/dio.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

class EmergencyRemoteDataSource {
  final ApiClient _apiClient;

  EmergencyRemoteDataSource(this._apiClient);

  Future<CreateEmergencyResponse> createEmergency(CreateEmergencyRequest request) async {
    try {
      final response = await _apiClient.dio.post(
        '/emergencies',
        data: request.toJson(),
      );
      return CreateEmergencyResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<EmergencyStatusResponse> getEmergencyStatus(String emergencyId) async {
    try {
      final response = await _apiClient.dio.get('/emergencies/$emergencyId');
      return EmergencyStatusResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<EmergencyStatusResponse> pollEmergencyStatus(String emergencyId) async {
    try {
      final response = await _apiClient.dio.get('/emergencies/$emergencyId/poll');
      return EmergencyStatusResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> cancelEmergency(String emergencyId) async {
    try {
      await _apiClient.dio.post('/emergencies/$emergencyId/cancel');
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // Operator endpoints
  Future<OperatorAssignmentResponse> getOperatorAssignment() async {
    try {
      final response = await _apiClient.dio.get('/operator/assignment');
      return OperatorAssignmentResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<OperatorAssignmentListResponse> getOperatorAssignments() async {
    try {
      final response = await _apiClient.dio.get('/operator/assignments');
      return OperatorAssignmentListResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<AcceptAssignmentResponse> acceptAssignment(String assignmentId) async {
    try {
      final response = await _apiClient.dio.post('/operator/assignments/$assignmentId/accept');
      return AcceptAssignmentResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UpdateTripStateResponse> updateTripState(String assignmentId, UpdateTripStateRequest request) async {
    try {
      final response = await _apiClient.dio.post(
        '/operator/assignments/$assignmentId/trip-state',
        data: request.toJson(),
      );
      return UpdateTripStateResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Exception _handleError(DioException e) {
    switch (e.type) {
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ?? 'Emergency request failed';
        if (statusCode == 401) {
          return EmergencyException.unauthorized(message);
        } else if (statusCode == 403) {
          return EmergencyException.forbidden(message);
        } else if (statusCode == 404) {
          return EmergencyException.notFound(message);
        } else if (statusCode == 409) {
          return EmergencyException.conflict(message);
        } else if (statusCode == 422) {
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
        return EmergencyException.network("${e.type.name} (HTTP ${e.response?.statusCode ?? 'none'}): ${e.message ?? e.error ?? ''} [${e.requestOptions.uri}]");
      default:
        return EmergencyException.unknown(e.message ?? 'Unknown error');
    }
  }
}