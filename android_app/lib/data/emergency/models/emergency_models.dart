import 'package:json_annotation/json_annotation.dart';
import 'emergency_enums.dart';

part 'emergency_models.g.dart';

@JsonSerializable()
class EmergencyLocation {
  final double latitude;
  final double longitude;
  final String? address;
  final String? landmark;
  final double? accuracy;

  const EmergencyLocation({
    required this.latitude,
    required this.longitude,
    this.address,
    this.landmark,
    this.accuracy,
  });

  factory EmergencyLocation.fromJson(Map<String, dynamic> json) =>
      _$EmergencyLocationFromJson(json);

  Map<String, dynamic> toJson() => _$EmergencyLocationToJson(this);

  EmergencyLocation copyWith({
    double? latitude,
    double? longitude,
    String? address,
    String? landmark,
    double? accuracy,
  }) {
    return EmergencyLocation(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      address: address ?? this.address,
      landmark: landmark ?? this.landmark,
      accuracy: accuracy ?? this.accuracy,
    );
  }
}

@JsonSerializable()
class PatientAssessment {
  final ConsciousnessLevel consciousness;
  final BreathingStatus breathing;
  final BleedingSeverity bleeding;
  final AgeGroup ageGroup;
  final String? additionalNotes;

  const PatientAssessment({
    required this.consciousness,
    required this.breathing,
    required this.bleeding,
    required this.ageGroup,
    this.additionalNotes,
  });

  factory PatientAssessment.fromJson(Map<String, dynamic> json) =>
      _$PatientAssessmentFromJson(json);

  Map<String, dynamic> toJson() => _$PatientAssessmentToJson(this);

  PatientAssessment copyWith({
    ConsciousnessLevel? consciousness,
    BreathingStatus? breathing,
    BleedingSeverity? bleeding,
    AgeGroup? ageGroup,
    String? additionalNotes,
  }) {
    return PatientAssessment(
      consciousness: consciousness ?? this.consciousness,
      breathing: breathing ?? this.breathing,
      bleeding: bleeding ?? this.bleeding,
      ageGroup: ageGroup ?? this.ageGroup,
      additionalNotes: additionalNotes ?? this.additionalNotes,
    );
  }
}

@JsonSerializable()
class CreateEmergencyRequest {
  final EmergencyType type;
  final PatientAssessment assessment;
  final EmergencyLocation location;
  final String? patientPhone;
  final String? callerPhone;
  final String? notes;

  const CreateEmergencyRequest({
    required this.type,
    required this.assessment,
    required this.location,
    this.patientPhone,
    this.callerPhone,
    this.notes,
  });

  factory CreateEmergencyRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateEmergencyRequestFromJson(json);

  Map<String, dynamic> toJson() => _$CreateEmergencyRequestToJson(this);
}

@JsonSerializable()
class AmbulanceSummary {
  final String id;
  final String callSign;
  final AmbulanceType type;
  final String? providerName;
  final double? currentLatitude;
  final double? currentLongitude;
  final List<String> capabilities;

  const AmbulanceSummary({
    required this.id,
    required this.callSign,
    required this.type,
    this.providerName,
    this.currentLatitude,
    this.currentLongitude,
    this.capabilities = const [],
  });

  factory AmbulanceSummary.fromJson(Map<String, dynamic> json) =>
      _$AmbulanceSummaryFromJson(json);

  Map<String, dynamic> toJson() => _$AmbulanceSummaryToJson(this);
}

@JsonSerializable()
class AmbulanceAssignment {
  final String id;
  final AmbulanceSummary ambulance;
  final int? estimatedArrivalMinutes;
  final String? status;
  final DateTime assignedAt;

  const AmbulanceAssignment({
    required this.id,
    required this.ambulance,
    this.estimatedArrivalMinutes,
    this.status,
    required this.assignedAt,
  });

  factory AmbulanceAssignment.fromJson(Map<String, dynamic> json) =>
      _$AmbulanceAssignmentFromJson(json);

  Map<String, dynamic> toJson() => _$AmbulanceAssignmentToJson(this);
}

@JsonSerializable()
class Emergency {
  final String id;
  final EmergencyType type;
  final EmergencyPriority priority;
  final EmergencyStatus status;
  final PatientAssessment assessment;
  final EmergencyLocation location;
  final String patientId;
  final String? patientPhone;
  final String? callerPhone;
  final String? notes;
  final AmbulanceAssignment? assignment;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? assignedAt;
  final DateTime? completedAt;

  const Emergency({
    required this.id,
    required this.type,
    required this.priority,
    required this.status,
    required this.assessment,
    required this.location,
    required this.patientId,
    this.patientPhone,
    this.callerPhone,
    this.notes,
    this.assignment,
    required this.createdAt,
    this.updatedAt,
    this.assignedAt,
    this.completedAt,
  });

  factory Emergency.fromJson(Map<String, dynamic> json) =>
      _$EmergencyFromJson(json);

  Map<String, dynamic> toJson() => _$EmergencyToJson(this);

  Emergency copyWith({
    String? id,
    EmergencyType? type,
    EmergencyPriority? priority,
    EmergencyStatus? status,
    PatientAssessment? assessment,
    EmergencyLocation? location,
    String? patientId,
    String? patientPhone,
    String? callerPhone,
    String? notes,
    AmbulanceAssignment? assignment,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? assignedAt,
    DateTime? completedAt,
  }) {
    return Emergency(
      id: id ?? this.id,
      type: type ?? this.type,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      assessment: assessment ?? this.assessment,
      location: location ?? this.location,
      patientId: patientId ?? this.patientId,
      patientPhone: patientPhone ?? this.patientPhone,
      callerPhone: callerPhone ?? this.callerPhone,
      notes: notes ?? this.notes,
      assignment: assignment ?? this.assignment,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      assignedAt: assignedAt ?? this.assignedAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }
}

@JsonSerializable()
class CreateEmergencyResponse {
  final Emergency emergency;

  const CreateEmergencyResponse({required this.emergency});

  factory CreateEmergencyResponse.fromJson(Map<String, dynamic> json) =>
      _$CreateEmergencyResponseFromJson(json);

  Map<String, dynamic> toJson() => _$CreateEmergencyResponseToJson(this);
}

@JsonSerializable()
class EmergencyStatusResponse {
  final Emergency emergency;

  const EmergencyStatusResponse({required this.emergency});

  factory EmergencyStatusResponse.fromJson(Map<String, dynamic> json) =>
      _$EmergencyStatusResponseFromJson(json);

  Map<String, dynamic> toJson() => _$EmergencyStatusResponseToJson(this);
}

@JsonSerializable()
class NoAmbulanceResponse {
  final String emergencyId;
  final String message;
  final bool isSearching;
  final DateTime nextCheckAt;

  const NoAmbulanceResponse({
    required this.emergencyId,
    required this.message,
    required this.isSearching,
    required this.nextCheckAt,
  });

  factory NoAmbulanceResponse.fromJson(Map<String, dynamic> json) =>
      _$NoAmbulanceResponseFromJson(json);

  Map<String, dynamic> toJson() => _$NoAmbulanceResponseToJson(this);
}