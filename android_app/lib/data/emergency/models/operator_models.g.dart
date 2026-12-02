// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'operator_models.dart';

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
      'landmark': instance.landmark,
      'accuracy': instance.accuracy,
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
      'additionalNotes': instance.additionalNotes,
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

OperatorAssignment _$OperatorAssignmentFromJson(Map<String, dynamic> json) =>
    OperatorAssignment(
      id: json['id'] as String,
      emergencyId: json['emergencyId'] as String,
      emergencyType: _$EmergencyTypeFromJson(json['emergencyType'] as String?)!,
      priority: _$EmergencyPriorityFromJson(json['priority'] as String?)!,
      status: _$EmergencyStatusFromJson(json['status'] as String?)!,
      pickupLocation: _$EmergencyLocationFromJson(
          json['pickupLocation'] as Map<String, dynamic>),
      hospitalLocation: json['hospitalLocation'] == null
          ? null
          : _$EmergencyLocationFromJson(
              json['hospitalLocation'] as Map<String, dynamic>),
      patientAssessment: _$PatientAssessmentFromJson(
          json['patientAssessment'] as Map<String, dynamic>),
      patientId: json['patientId'] as String,
      patientPhone: json['patientPhone'] as String?,
      callerPhone: json['callerPhone'] as String?,
      notes: json['notes'] as String?,
      ambulance:
          _$AmbulanceSummaryFromJson(json['ambulance'] as Map<String, dynamic>),
      estimatedArrivalMinutes: (json['estimatedArrivalMinutes'] as num?)?.toInt(),
      assignmentStatus:
          _$AssignmentStatusFromJson(json['assignmentStatus'] as String?)!,
      assignedAt: DateTime.parse(json['assignedAt'] as String),
      acceptedAt: json['acceptedAt'] == null
          ? null
          : DateTime.parse(json['acceptedAt'] as String),
      startedAt: json['startedAt'] == null
          ? null
          : DateTime.parse(json['startedAt'] as String),
      completedAt: json['completedAt'] == null
          ? null
          : DateTime.parse(json['completedAt'] as String),
      currentTripState:
          _$TripStateFromJson(json['currentTripState'] as String?),
    );

Map<String, dynamic> _$OperatorAssignmentToJson(OperatorAssignment instance) =>
    <String, dynamic>{
      'id': instance.id,
      'emergencyId': instance.emergencyId,
      'emergencyType': _$EmergencyTypeToJson(instance.emergencyType),
      'priority': _$EmergencyPriorityToJson(instance.priority),
      'status': _$EmergencyStatusToJson(instance.status),
      'pickupLocation': _$EmergencyLocationToJson(instance.pickupLocation),
      'hospitalLocation': instance.hospitalLocation == null
          ? null
          : _$EmergencyLocationToJson(instance.hospitalLocation!),
      'patientAssessment': _$PatientAssessmentToJson(instance.patientAssessment),
      'patientId': instance.patientId,
      'patientPhone': instance.patientPhone,
      'callerPhone': instance.callerPhone,
      'notes': instance.notes,
      'ambulance': _$AmbulanceSummaryToJson(instance.ambulance),
      'estimatedArrivalMinutes': instance.estimatedArrivalMinutes,
      'assignmentStatus': _$AssignmentStatusToJson(instance.assignmentStatus),
      'assignedAt': instance.assignedAt.toIso8601String(),
      'acceptedAt': instance.acceptedAt?.toIso8601String(),
      'startedAt': instance.startedAt?.toIso8601String(),
      'completedAt': instance.completedAt?.toIso8601String(),
      'currentTripState': _$TripStateToJson(instance.currentTripState),
    };

const _$AssignmentStatusEnumMap = {
  AssignmentStatus.pending: 'PENDING',
  AssignmentStatus.accepted: 'ACCEPTED',
  AssignmentStatus.expired: 'EXPIRED',
  AssignmentStatus.rejected: 'REJECTED',
  AssignmentStatus.cancelled: 'CANCELLED',
  AssignmentStatus.reassigned: 'REASSIGNED',
};

AssignmentStatus? _$AssignmentStatusFromJson(String? value) =>
    _$enumByValue(_$AssignmentStatusEnumMap, value);

String? _$AssignmentStatusToJson(AssignmentStatus? value) =>
    _$AssignmentStatusEnumMap[value];

const _$TripStateEnumMap = {
  TripState.assigned: 'ASSIGNED',
  TripState.accepted: 'ACCEPTED',
  TripState.enRouteToPatient: 'EN_ROUTE_TO_PATIENT',
  TripState.patientReached: 'PATIENT_REACHED',
  TripState.patientOnboard: 'PATIENT_ONBOARD',
  TripState.enRouteToHospital: 'EN_ROUTE_TO_HOSPITAL',
  TripState.arrivedAtHospital: 'ARRIVED_AT_HOSPITAL',
  TripState.completed: 'COMPLETED',
  TripState.cancelled: 'CANCELLED',
};

TripState? _$TripStateFromJson(String? value) =>
    _$enumByValue(_$TripStateEnumMap, value);

String? _$TripStateToJson(TripState? value) => _$TripStateEnumMap[value];

OperatorAssignmentResponse _$OperatorAssignmentResponseFromJson(
        Map<String, dynamic> json) =>
    OperatorAssignmentResponse(
      assignment: json['assignment'] == null
          ? null
          : _$OperatorAssignmentFromJson(
              json['assignment'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$OperatorAssignmentResponseToJson(
        OperatorAssignmentResponse instance) =>
    <String, dynamic>{
      'assignment': instance.assignment == null
          ? null
          : _$OperatorAssignmentToJson(instance.assignment!),
    };

AcceptAssignmentResponse _$AcceptAssignmentResponseFromJson(
        Map<String, dynamic> json) =>
    AcceptAssignmentResponse(
      assignment: _$OperatorAssignmentFromJson(
          json['assignment'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$AcceptAssignmentResponseToJson(
        AcceptAssignmentResponse instance) =>
    <String, dynamic>{
      'assignment': _$OperatorAssignmentToJson(instance.assignment),
    };

UpdateTripStateRequest _$UpdateTripStateRequestFromJson(
        Map<String, dynamic> json) =>
    UpdateTripStateRequest(
      newState: _$TripStateFromJson(json['newState'] as String?)!,
      notes: json['notes'] as String?,
    );

Map<String, dynamic> _$UpdateTripStateRequestToJson(
        UpdateTripStateRequest instance) =>
    <String, dynamic>{
      'newState': _$TripStateToJson(instance.newState),
      'notes': instance.notes,
    };

UpdateTripStateResponse _$UpdateTripStateResponseFromJson(
        Map<String, dynamic> json) =>
    UpdateTripStateResponse(
      assignment: _$OperatorAssignmentFromJson(
          json['assignment'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$UpdateTripStateResponseToJson(
        UpdateTripStateResponse instance) =>
    <String, dynamic>{
      'assignment': _$OperatorAssignmentToJson(instance.assignment),
    };

OperatorAssignmentListResponse _$OperatorAssignmentListResponseFromJson(
        Map<String, dynamic> json) =>
    OperatorAssignmentListResponse(
      assignments: (json['assignments'] as List<dynamic>)
          .map((e) => _$OperatorAssignmentFromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$OperatorAssignmentListResponseToJson(
        OperatorAssignmentListResponse instance) =>
    <String, dynamic>{
      'assignments':
          instance.assignments.map((e) => _$OperatorAssignmentToJson(e)).toList(),
    };
