// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'emergency_enums.dart';

// **************************************************************************
// JsonEnum
// **************************************************************************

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
