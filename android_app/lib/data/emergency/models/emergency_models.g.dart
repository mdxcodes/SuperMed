// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'emergency_models.dart';

T? _$enumByValue<T>(Map<T, String> map, String? value) {
  if (value == null) return null;
  for (final entry in map.entries) {
    if (entry.value == value) return entry.key;
  }
  return null;
}

const _$EmergencyTypeEnumMap = {
  EmergencyType.cardiac: 'CARDIAC',
  EmergencyType.trauma: 'TRAUMA',
  EmergencyType.breathing: 'BREATHING',
  EmergencyType.bleeding: 'BLEEDING',
  EmergencyType.unconscious: 'UNCONSCIOUS',
  EmergencyType.pregnancy: 'PREGNANCY',
  EmergencyType.other: 'OTHER',
};

EmergencyType? _$EmergencyTypeFromJson(String? value) =>
    _$enumByValue(_$EmergencyTypeEnumMap, value);

String? _$EmergencyTypeToJson(EmergencyType? value) =>
    _$EmergencyTypeEnumMap[value];

const _$ConsciousnessLevelEnumMap = {
  ConsciousnessLevel.yes: 'YES',
  ConsciousnessLevel.no: 'NO',
  ConsciousnessLevel.unknown: 'UNKNOWN',
};

ConsciousnessLevel? _$ConsciousnessLevelFromJson(String? value) =>
    _$enumByValue(_$ConsciousnessLevelEnumMap, value);

String? _$ConsciousnessLevelToJson(ConsciousnessLevel? value) =>
    _$ConsciousnessLevelEnumMap[value];

const _$BreathingStatusEnumMap = {
  BreathingStatus.normal: 'NORMAL',
  BreathingStatus.difficulty: 'DIFFICULTY',
  BreathingStatus.notBreathing: 'NOT_BREATHING',
  BreathingStatus.unknown: 'UNKNOWN',
};

BreathingStatus? _$BreathingStatusFromJson(String? value) =>
    _$enumByValue(_$BreathingStatusEnumMap, value);

String? _$BreathingStatusToJson(BreathingStatus? value) =>
    _$BreathingStatusEnumMap[value];

const _$BleedingSeverityEnumMap = {
  BleedingSeverity.none: 'NONE',
  BleedingSeverity.minor: 'MINOR',
  BleedingSeverity.severe: 'SEVERE',
  BleedingSeverity.unknown: 'UNKNOWN',
};

BleedingSeverity? _$BleedingSeverityFromJson(String? value) =>
    _$enumByValue(_$BleedingSeverityEnumMap, value);

String? _$BleedingSeverityToJson(BleedingSeverity? value) =>
    _$BleedingSeverityEnumMap[value];

const _$AgeGroupEnumMap = {
  AgeGroup.child: 'CHILD',
  AgeGroup.adult: 'ADULT',
  AgeGroup.elderly: 'ELDERLY',
  AgeGroup.unknown: 'UNKNOWN',
};

AgeGroup? _$AgeGroupFromJson(String? value) =>
    _$enumByValue(_$AgeGroupEnumMap, value);

String? _$AgeGroupToJson(AgeGroup? value) => _$AgeGroupEnumMap[value];

const _$EmergencyPriorityEnumMap = {
  EmergencyPriority.p1: 'P1',
  EmergencyPriority.p2: 'P2',
  EmergencyPriority.p3: 'P3',
};

EmergencyPriority? _$EmergencyPriorityFromJson(String? value) =>
    _$enumByValue(_$EmergencyPriorityEnumMap, value);

String? _$EmergencyPriorityToJson(EmergencyPriority? value) =>
    _$EmergencyPriorityEnumMap[value];

const _$EmergencyStatusEnumMap = {
  EmergencyStatus.requested: 'REQUESTED',
  EmergencyStatus.assessing: 'ASSESSING',
  EmergencyStatus.ambulanceMatching: 'AMBULANCE_MATCHING',
  EmergencyStatus.ambulanceAssigned: 'AMBULANCE_ASSIGNED',
  EmergencyStatus.cancelled: 'CANCELLED',
  EmergencyStatus.noAmbulanceAvailable: 'NO_AMBULANCE_AVAILABLE',
  EmergencyStatus.completed: 'COMPLETED',
};

EmergencyStatus? _$EmergencyStatusFromJson(String? value) =>
    _$enumByValue(_$EmergencyStatusEnumMap, value);

String? _$EmergencyStatusToJson(EmergencyStatus? value) =>
    _$EmergencyStatusEnumMap[value];

const _$AmbulanceTypeEnumMap = {
  AmbulanceType.bls: 'BLS',
  AmbulanceType.als: 'ALS',
  AmbulanceType.icu: 'ICU',
  AmbulanceType.neonatal: 'NEONATAL',
  AmbulanceType.other: 'OTHER',
};

AmbulanceType? _$AmbulanceTypeFromJson(String? value) =>
    _$enumByValue(_$AmbulanceTypeEnumMap, value);

String? _$AmbulanceTypeToJson(AmbulanceType? value) =>
    _$AmbulanceTypeEnumMap[value];

EmergencyLocation _$EmergencyLocationFromJson(Map<String, dynamic> json) =>
    EmergencyLocation(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      address: json['address'] as String?,
      landmark: json['landmark'] as String?,
      accuracy: (json['accuracy'] as num?)?.toDouble(),
    );

Map<String, dynamic> _$EmergencyLocationToJson(EmergencyLocation instance) =>
    <String, dynamic>{
      'latitude': instance.latitude,
      'longitude': instance.longitude,
      'address': instance.address,
      if (instance.landmark != null) 'landmark': instance.landmark,
      if (instance.accuracy != null) 'accuracy': instance.accuracy,
    };

PatientAssessment _$PatientAssessmentFromJson(Map<String, dynamic> json) =>
    PatientAssessment(
      consciousness:
          _$ConsciousnessLevelFromJson(json['consciousness'] as String?)!,
      breathing: _$BreathingStatusFromJson(json['breathing'] as String?)!,
      bleeding: _$BleedingSeverityFromJson(json['bleeding'] as String?)!,
      ageGroup: _$AgeGroupFromJson(json['ageGroup'] as String?)!,
      additionalNotes: json['additionalNotes'] as String?,
    );

Map<String, dynamic> _$PatientAssessmentToJson(PatientAssessment instance) =>
    <String, dynamic>{
      'consciousness': _$ConsciousnessLevelToJson(instance.consciousness),
      'breathing': _$BreathingStatusToJson(instance.breathing),
      'bleeding': _$BleedingSeverityToJson(instance.bleeding),
      'ageGroup': _$AgeGroupToJson(instance.ageGroup),
      if (instance.additionalNotes != null) 'additionalNotes': instance.additionalNotes,
    };

CreateEmergencyRequest _$CreateEmergencyRequestFromJson(
        Map<String, dynamic> json) =>
    CreateEmergencyRequest(
      type: _$EmergencyTypeFromJson(json['type'] as String?)!,
      assessment: _$PatientAssessmentFromJson(
          json['assessment'] as Map<String, dynamic>),
      location: _$EmergencyLocationFromJson(
          json['location'] as Map<String, dynamic>),
      patientPhone: json['patientPhone'] as String?,
      callerPhone: json['callerPhone'] as String?,
      notes: json['notes'] as String?,
    );

Map<String, dynamic> _$CreateEmergencyRequestToJson(
        CreateEmergencyRequest instance) =>
    <String, dynamic>{
      'type': _$EmergencyTypeToJson(instance.type),
      'assessment': _$PatientAssessmentToJson(instance.assessment),
      'location': _$EmergencyLocationToJson(instance.location),
      if (instance.patientPhone != null) 'patientPhone': instance.patientPhone,
      if (instance.callerPhone != null) 'callerPhone': instance.callerPhone,
      if (instance.notes != null) 'notes': instance.notes,
    };

AmbulanceSummary _$AmbulanceSummaryFromJson(Map<String, dynamic> json) =>
    AmbulanceSummary(
      id: json['id'] as String,
      callSign: json['callSign'] as String,
      type: _$AmbulanceTypeFromJson(json['type'] as String?)!,
      providerName: json['providerName'] as String?,
      currentLatitude: (json['currentLatitude'] as num?)?.toDouble(),
      currentLongitude: (json['currentLongitude'] as num?)?.toDouble(),
      capabilities: (json['capabilities'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
    );

Map<String, dynamic> _$AmbulanceSummaryToJson(AmbulanceSummary instance) =>
    <String, dynamic>{
      'id': instance.id,
      'callSign': instance.callSign,
      'type': _$AmbulanceTypeToJson(instance.type),
      'providerName': instance.providerName,
      'currentLatitude': instance.currentLatitude,
      'currentLongitude': instance.currentLongitude,
      'capabilities': instance.capabilities,
    };

AmbulanceAssignment _$AmbulanceAssignmentFromJson(Map<String, dynamic> json) =>
    AmbulanceAssignment(
      id: json['id'] as String,
      ambulance:
          _$AmbulanceSummaryFromJson(json['ambulance'] as Map<String, dynamic>),
      estimatedArrivalMinutes: (json['estimatedArrivalMinutes'] as num?)?.toInt(),
      status: json['status'] as String?,
      assignedAt: DateTime.parse(json['assignedAt'] as String),
    );

Map<String, dynamic> _$AmbulanceAssignmentToJson(
        AmbulanceAssignment instance) =>
    <String, dynamic>{
      'id': instance.id,
      'ambulance': _$AmbulanceSummaryToJson(instance.ambulance),
      'estimatedArrivalMinutes': instance.estimatedArrivalMinutes,
      'status': instance.status,
      'assignedAt': instance.assignedAt.toIso8601String(),
    };

Emergency _$EmergencyFromJson(Map<String, dynamic> json) => Emergency(
      id: json['id'] as String,
      type: _$EmergencyTypeFromJson(json['type'] as String?)!,
      priority: _$EmergencyPriorityFromJson(json['priority'] as String?)!,
      status: _$EmergencyStatusFromJson(json['status'] as String?)!,
      assessment: _$PatientAssessmentFromJson(
          json['assessment'] as Map<String, dynamic>),
      location: _$EmergencyLocationFromJson(
          json['location'] as Map<String, dynamic>),
      patientId: json['patientId'] as String,
      patientPhone: json['patientPhone'] as String?,
      callerPhone: json['callerPhone'] as String?,
      notes: json['notes'] as String?,
      assignment: json['assignment'] == null
          ? null
          : _$AmbulanceAssignmentFromJson(
              json['assignment'] as Map<String, dynamic>),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: json['updatedAt'] == null
          ? null
          : DateTime.parse(json['updatedAt'] as String),
      assignedAt: json['assignedAt'] == null
          ? null
          : DateTime.parse(json['assignedAt'] as String),
      completedAt: json['completedAt'] == null
          ? null
          : DateTime.parse(json['completedAt'] as String),
    );

Map<String, dynamic> _$EmergencyToJson(Emergency instance) => <String, dynamic>{
      'id': instance.id,
      'type': _$EmergencyTypeToJson(instance.type),
      'priority': _$EmergencyPriorityToJson(instance.priority),
      'status': _$EmergencyStatusToJson(instance.status),
      'assessment': _$PatientAssessmentToJson(instance.assessment),
      'location': _$EmergencyLocationToJson(instance.location),
      'patientId': instance.patientId,
      'patientPhone': instance.patientPhone,
      'callerPhone': instance.callerPhone,
      'notes': instance.notes,
      'assignment': instance.assignment == null
          ? null
          : _$AmbulanceAssignmentToJson(instance.assignment!),
      'createdAt': instance.createdAt.toIso8601String(),
      'updatedAt': instance.updatedAt?.toIso8601String(),
      'assignedAt': instance.assignedAt?.toIso8601String(),
      'completedAt': instance.completedAt?.toIso8601String(),
    };

CreateEmergencyResponse _$CreateEmergencyResponseFromJson(
        Map<String, dynamic> json) =>
    CreateEmergencyResponse(
      emergency: _$EmergencyFromJson(json['emergency'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$CreateEmergencyResponseToJson(
        CreateEmergencyResponse instance) =>
    <String, dynamic>{
      'emergency': _$EmergencyToJson(instance.emergency),
    };

EmergencyStatusResponse _$EmergencyStatusResponseFromJson(
        Map<String, dynamic> json) =>
    EmergencyStatusResponse(
      emergency: _$EmergencyFromJson(json['emergency'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$EmergencyStatusResponseToJson(
        EmergencyStatusResponse instance) =>
    <String, dynamic>{
      'emergency': _$EmergencyToJson(instance.emergency),
    };

NoAmbulanceResponse _$NoAmbulanceResponseFromJson(Map<String, dynamic> json) =>
    NoAmbulanceResponse(
      emergencyId: json['emergencyId'] as String,
      message: json['message'] as String,
      isSearching: json['isSearching'] as bool,
      nextCheckAt: DateTime.parse(json['nextCheckAt'] as String),
    );

Map<String, dynamic> _$NoAmbulanceResponseToJson(
        NoAmbulanceResponse instance) =>
    <String, dynamic>{
      'emergencyId': instance.emergencyId,
      'message': instance.message,
      'isSearching': instance.isSearching,
      'nextCheckAt': instance.nextCheckAt.toIso8601String(),
    };
