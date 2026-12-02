import 'package:supermed/data/emergency/datasources/emergency_remote_data_source.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/domain/emergency/repositories/emergency_repository.dart';

class EmergencyRepository implements EmergencyRepositoryInterface {
  final EmergencyRemoteDataSource _remoteDataSource;

  EmergencyRepository(this._remoteDataSource);

  @override
  Future<CreateEmergencyResponse> createEmergency(CreateEmergencyRequest request) async {
    return await _remoteDataSource.createEmergency(request);
  }

  @override
  Future<EmergencyStatusResponse> getEmergencyStatus(String emergencyId) async {
    return await _remoteDataSource.getEmergencyStatus(emergencyId);
  }

  @override
  Future<EmergencyStatusResponse> pollEmergencyStatus(String emergencyId) async {
    return await _remoteDataSource.pollEmergencyStatus(emergencyId);
  }

  @override
  Future<void> cancelEmergency(String emergencyId) async {
    return await _remoteDataSource.cancelEmergency(emergencyId);
  }

  @override
  Future<OperatorAssignmentResponse> getOperatorAssignment() async {
    return await _remoteDataSource.getOperatorAssignment();
  }

  @override
  Future<OperatorAssignmentListResponse> getOperatorAssignments() async {
    return await _remoteDataSource.getOperatorAssignments();
  }

  @override
  Future<AcceptAssignmentResponse> acceptAssignment(String assignmentId) async {
    return await _remoteDataSource.acceptAssignment(assignmentId);
  }

  @override
  Future<UpdateTripStateResponse> updateTripState(String assignmentId, UpdateTripStateRequest request) async {
    return await _remoteDataSource.updateTripState(assignmentId, request);
  }
}