import 'package:json_annotation/json_annotation.dart';

part 'emergency_enums.g.dart';

@JsonEnum(valueField: 'value')
enum EmergencyType {
  @JsonValue('CARDIAC')
  cardiac('Chest / Cardiac Symptoms'),
  @JsonValue('TRAUMA')
  trauma('Accident / Trauma'),
  @JsonValue('BREATHING')
  breathing('Breathing Difficulty'),
  @JsonValue('BLEEDING')
  bleeding('Severe Bleeding'),
  @JsonValue('UNCONSCIOUS')
  unconscious('Unconsciousness'),
  @JsonValue('PREGNANCY')
  pregnancy('Pregnancy-related Emergency'),
  @JsonValue('OTHER')
  other('Other');

  final String displayName;

  const EmergencyType(this.displayName);
}

@JsonEnum(valueField: 'value')
enum ConsciousnessLevel {
  @JsonValue('YES')
  yes('Yes'),
  @JsonValue('NO')
  no('No'),
  @JsonValue('UNKNOWN')
  unknown('Unknown');

  final String displayName;

  const ConsciousnessLevel(this.displayName);
}

@JsonEnum(valueField: 'value')
enum BreathingStatus {
  @JsonValue('NORMAL')
  normal('Normal'),
  @JsonValue('DIFFICULTY')
  difficulty('Difficulty'),
  @JsonValue('NOT_BREATHING')
  notBreathing('Not Breathing'),
  @JsonValue('UNKNOWN')
  unknown('Unknown');

  final String displayName;

  const BreathingStatus(this.displayName);
}

@JsonEnum(valueField: 'value')
enum BleedingSeverity {
  @JsonValue('NONE')
  none('None'),
  @JsonValue('MINOR')
  minor('Minor'),
  @JsonValue('SEVERE')
  severe('Severe'),
  @JsonValue('UNKNOWN')
  unknown('Unknown');

  final String displayName;

  const BleedingSeverity(this.displayName);
}

@JsonEnum(valueField: 'value')
enum AgeGroup {
  @JsonValue('CHILD')
  child('Child'),
  @JsonValue('ADULT')
  adult('Adult'),
  @JsonValue('ELDERLY')
  elderly('Elderly'),
  @JsonValue('UNKNOWN')
  unknown('Unknown');

  final String displayName;

  const AgeGroup(this.displayName);
}

@JsonEnum(valueField: 'value')
enum EmergencyPriority {
  @JsonValue('P1')
  p1('Critical - P1'),
  @JsonValue('P2')
  p2('Urgent - P2'),
  @JsonValue('P3')
  p3('Standard - P3');

  final String displayName;

  const EmergencyPriority(this.displayName);
}

@JsonEnum(valueField: 'value')
enum EmergencyStatus {
  @JsonValue('REQUESTED')
  requested('Requested'),
  @JsonValue('ASSESSING')
  assessing('Assessing'),
  @JsonValue('AMBULANCE_MATCHING')
  ambulanceMatching('Finding Ambulance'),
  @JsonValue('AMBULANCE_ASSIGNED')
  ambulanceAssigned('Ambulance Assigned'),
  @JsonValue('CANCELLED')
  cancelled('Cancelled'),
  @JsonValue('NO_AMBULANCE_AVAILABLE')
  noAmbulanceAvailable('No Ambulance Available'),
  @JsonValue('COMPLETED')
  completed('Completed');

  final String displayName;

  const EmergencyStatus(this.displayName);
}

@JsonEnum(valueField: 'value')
enum AmbulanceType {
  @JsonValue('BLS')
  bls('Basic Life Support'),
  @JsonValue('ALS')
  als('Advanced Life Support'),
  @JsonValue('ICU')
  icu('ICU / Critical Care'),
  @JsonValue('NEONATAL')
  neonatal('Neonatal'),
  @JsonValue('OTHER')
  other('Other');

  final String displayName;

  const AmbulanceType(this.displayName);
}