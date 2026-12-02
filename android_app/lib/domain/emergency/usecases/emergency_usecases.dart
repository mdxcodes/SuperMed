import 'package:supermed/domain/emergency/repositories/emergency_repository.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';

class CreateEmergencyUseCase {
  final EmergencyRepositoryInterface _repository;

  CreateEmergencyUseCase(this._repository);

  Future<CreateEmergencyResponse> call(CreateEmergencyRequest request) {
    return _repository.createEmergency(request);
  }
}

class GetEmergencyStatusUseCase {
  final EmergencyRepositoryInterface _repository;

  GetEmergencyStatusUseCase(this._repository);

  Future<EmergencyStatusResponse> call(String emergencyId) {
    return _repository.getEmergencyStatus(emergencyId);
  }
}

class PollEmergencyStatusUseCase {
  final EmergencyRepositoryInterface _repository;

  PollEmergencyStatusUseCase(this._repository);

  Future<EmergencyStatusResponse> call(String emergencyId) {
    return _repository.pollEmergencyStatus(emergencyId);
  }
}

class CancelEmergencyUseCase {
  final EmergencyRepositoryInterface _repository;

  CancelEmergencyUseCase(this._repository);

  Future<void> call(String emergencyId) {
    return _repository.cancelEmergency(emergencyId);
  }
}

// Operator use cases
class GetOperatorAssignmentUseCase {
  final EmergencyRepositoryInterface _repository;

  GetOperatorAssignmentUseCase(this._repository);

  Future<OperatorAssignmentResponse> call() {
    return _repository.getOperatorAssignment();
  }
}

class GetOperatorAssignmentsUseCase {
  final EmergencyRepositoryInterface _repository;

  GetOperatorAssignmentsUseCase(this._repository);

  Future<OperatorAssignmentListResponse> call() {
    return _repository.getOperatorAssignments();
  }
}

class AcceptAssignmentUseCase {
  final EmergencyRepositoryInterface _repository;

  AcceptAssignmentUseCase(this._repository);

  Future<AcceptAssignmentResponse> call(String assignmentId) {
    return _repository.acceptAssignment(assignmentId);
  }
}

class UpdateTripStateUseCase {
  final EmergencyRepositoryInterface _repository;

  UpdateTripStateUseCase(this._repository);

  Future<UpdateTripStateResponse> call(String assignmentId, UpdateTripStateRequest request) {
    return _repository.updateTripState(assignmentId, request);
  }
}