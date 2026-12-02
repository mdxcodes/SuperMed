import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';

abstract class EmergencyRepositoryInterface {
  Future<CreateEmergencyResponse> createEmergency(CreateEmergencyRequest request);
  Future<EmergencyStatusResponse> getEmergencyStatus(String emergencyId);
  Future<EmergencyStatusResponse> pollEmergencyStatus(String emergencyId);
  Future<void> cancelEmergency(String emergencyId);

  // Operator endpoints
  Future<OperatorAssignmentResponse> getOperatorAssignment();
  Future<OperatorAssignmentListResponse> getOperatorAssignments();
  Future<AcceptAssignmentResponse> acceptAssignment(String assignmentId);
  Future<UpdateTripStateResponse> updateTripState(String assignmentId, UpdateTripStateRequest request);
}