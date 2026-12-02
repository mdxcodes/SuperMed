import 'package:json_annotation/json_annotation.dart';
import 'emergency_enums.dart';
import 'emergency_models.dart';

part 'operator_models.g.dart';

@JsonSerializable()
class OperatorAssignment {
  final String id;
  final String emergencyId;
  final EmergencyType emergencyType;
  final EmergencyPriority priority;
  final EmergencyStatus status;
  final EmergencyLocation pickupLocation;
  final EmergencyLocation? hospitalLocation;
  final PatientAssessment patientAssessment;
  final String patientId;
  final String? patientPhone;
  final String? callerPhone;
  final String? notes;
  final AmbulanceSummary ambulance;
  final int? estimatedArrivalMinutes;
  final AssignmentStatus assignmentStatus;
  final DateTime assignedAt;
  final DateTime? acceptedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final TripState? currentTripState;

  const OperatorAssignment({
    required this.id,
    required this.emergencyId,
    required this.emergencyType,
    required this.priority,
    required this.status,
    required this.pickupLocation,
    this.hospitalLocation,
    required this.patientAssessment,
    required this.patientId,
    this.patientPhone,
    this.callerPhone,
    this.notes,
    required this.ambulance,
    this.estimatedArrivalMinutes,
    required this.assignmentStatus,
    required this.assignedAt,
    this.acceptedAt,
    this.startedAt,
    this.completedAt,
    this.currentTripState,
  });

  factory OperatorAssignment.fromJson(Map<String, dynamic> json) =>
      _$OperatorAssignmentFromJson(json);

  Map<String, dynamic> toJson() => _$OperatorAssignmentToJson(this);

  OperatorAssignment copyWith({
    String? id,
    String? emergencyId,
    EmergencyType? emergencyType,
    EmergencyPriority? priority,
    EmergencyStatus? status,
    EmergencyLocation? pickupLocation,
    EmergencyLocation? hospitalLocation,
    PatientAssessment? patientAssessment,
    String? patientId,
    String? patientPhone,
    String? callerPhone,
    String? notes,
    AmbulanceSummary? ambulance,
    int? estimatedArrivalMinutes,
    AssignmentStatus? assignmentStatus,
    DateTime? assignedAt,
    DateTime? acceptedAt,
    DateTime? startedAt,
    DateTime? completedAt,
    TripState? currentTripState,
  }) {
    return OperatorAssignment(
      id: id ?? this.id,
      emergencyId: emergencyId ?? this.emergencyId,
      emergencyType: emergencyType ?? this.emergencyType,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      pickupLocation: pickupLocation ?? this.pickupLocation,
      hospitalLocation: hospitalLocation ?? this.hospitalLocation,
      patientAssessment: patientAssessment ?? this.patientAssessment,
      patientId: patientId ?? this.patientId,
      patientPhone: patientPhone ?? this.patientPhone,
      callerPhone: callerPhone ?? this.callerPhone,
      notes: notes ?? this.notes,
      ambulance: ambulance ?? this.ambulance,
      estimatedArrivalMinutes: estimatedArrivalMinutes ?? this.estimatedArrivalMinutes,
      assignmentStatus: assignmentStatus ?? this.assignmentStatus,
      assignedAt: assignedAt ?? this.assignedAt,
      acceptedAt: acceptedAt ?? this.acceptedAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      currentTripState: currentTripState ?? this.currentTripState,
    );
  }
}

@JsonEnum(valueField: 'value')
enum AssignmentStatus {
  @JsonValue('PENDING')
  pending('Pending Acceptance'),
  @JsonValue('ACCEPTED')
  accepted('Accepted'),
  @JsonValue('EXPIRED')
  expired('Expired'),
  @JsonValue('REJECTED')
  rejected('Rejected'),
  @JsonValue('CANCELLED')
  cancelled('Cancelled'),
  @JsonValue('REASSIGNED')
  reassigned('Reassigned');

  final String displayName;

  const AssignmentStatus(this.displayName);
}

@JsonEnum(valueField: 'value')
enum TripState {
  @JsonValue('ASSIGNED')
  assigned('Assigned'),
  @JsonValue('ACCEPTED')
  accepted('Accepted'),
  @JsonValue('EN_ROUTE_TO_PATIENT')
  enRouteToPatient('En Route to Patient'),
  @JsonValue('PATIENT_REACHED')
  patientReached('Patient Reached'),
  @JsonValue('PATIENT_ONBOARD')
  patientOnboard('Patient Onboard'),
  @JsonValue('EN_ROUTE_TO_HOSPITAL')
  enRouteToHospital('En Route to Hospital'),
  @JsonValue('ARRIVED_AT_HOSPITAL')
  arrivedAtHospital('Arrived at Hospital'),
  @JsonValue('COMPLETED')
  completed('Completed'),
  @JsonValue('CANCELLED')
  cancelled('Cancelled');

  final String displayName;

  const TripState(this.displayName);

  bool get isActive {
    return this != TripState.assigned &&
        this != TripState.cancelled &&
        this != TripState.completed;
  }

  bool get isCompletedOrCancelled {
    return this == TripState.completed || this == TripState.cancelled;
  }

  TripState? get nextState {
    switch (this) {
      case TripState.assigned:
        return TripState.accepted;
      case TripState.accepted:
        return TripState.enRouteToPatient;
      case TripState.enRouteToPatient:
        return TripState.patientReached;
      case TripState.patientReached:
        return TripState.patientOnboard;
      case TripState.patientOnboard:
        return TripState.enRouteToHospital;
      case TripState.enRouteToHospital:
        return TripState.arrivedAtHospital;
      case TripState.arrivedAtHospital:
        return TripState.completed;
      case TripState.completed:
      case TripState.cancelled:
        return null;
    }
  }

  String get actionLabel {
    switch (this) {
      case TripState.assigned:
        return 'Accept Assignment';
      case TripState.accepted:
        return 'Start to Patient';
      case TripState.enRouteToPatient:
        return 'Patient Reached';
      case TripState.patientReached:
        return 'Load Patient';
      case TripState.patientOnboard:
        return 'Depart to Hospital';
      case TripState.enRouteToHospital:
        return 'Arrived at Hospital';
      case TripState.arrivedAtHospital:
        return 'Complete Trip';
      case TripState.completed:
      case TripState.cancelled:
        return '';
    }
  }

  bool get isAcceptanceAction => this == TripState.assigned;
}

@JsonSerializable()
class OperatorAssignmentResponse {
  final OperatorAssignment? assignment;

  const OperatorAssignmentResponse({this.assignment});

  factory OperatorAssignmentResponse.fromJson(Map<String, dynamic> json) =>
      _$OperatorAssignmentResponseFromJson(json);

  Map<String, dynamic> toJson() => _$OperatorAssignmentResponseToJson(this);
}

@JsonSerializable()
class AcceptAssignmentResponse {
  final OperatorAssignment assignment;

  const AcceptAssignmentResponse({required this.assignment});

  factory AcceptAssignmentResponse.fromJson(Map<String, dynamic> json) =>
      _$AcceptAssignmentResponseFromJson(json);

  Map<String, dynamic> toJson() => _$AcceptAssignmentResponseToJson(this);
}

@JsonSerializable()
class UpdateTripStateRequest {
  final TripState newState;
  final String? notes;

  const UpdateTripStateRequest({
    required this.newState,
    this.notes,
  });

  Map<String, dynamic> toJson() => _$UpdateTripStateRequestToJson(this);
}

@JsonSerializable()
class UpdateTripStateResponse {
  final OperatorAssignment assignment;

  const UpdateTripStateResponse({required this.assignment});

  factory UpdateTripStateResponse.fromJson(Map<String, dynamic> json) =>
      _$UpdateTripStateResponseFromJson(json);

  Map<String, dynamic> toJson() => _$UpdateTripStateResponseToJson(this);
}

@JsonSerializable()
class OperatorAssignmentListResponse {
  final List<OperatorAssignment> assignments;

  const OperatorAssignmentListResponse({required this.assignments});

  factory OperatorAssignmentListResponse.fromJson(Map<String, dynamic> json) =>
      _$OperatorAssignmentListResponseFromJson(json);

  Map<String, dynamic> toJson() => _$OperatorAssignmentListResponseToJson(this);
}