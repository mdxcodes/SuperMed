/// Models for the Ambulance Provider fleet management and inspection screens.
///
/// Serialisation is hand-written rather than generated: `build_runner` cannot
/// complete in this environment (see README "Code generation and the .g.dart
/// files"), and the project deliberately keeps its generated-equivalent output
/// committed and hand-maintained.
library;

import 'dart:convert';

/// Vehicle lifecycle status. Only `AVAILABLE` may be selected by automatic
/// matching, so `MAINTENANCE` and `OUT_OF_SERVICE` are distinct from simply
/// being inactive.
enum AmbulanceStatus {
  available,
  maintenance,
  outOfService;

  static AmbulanceStatus fromWire(String? value) {
    switch (value) {
      case 'MAINTENANCE':
        return AmbulanceStatus.maintenance;
      case 'OUT_OF_SERVICE':
        return AmbulanceStatus.outOfService;
      default:
        return AmbulanceStatus.available;
    }
  }

  /// Wire value the backend expects.
  String get wireValue {
    switch (this) {
      case AmbulanceStatus.maintenance:
        return 'MAINTENANCE';
      case AmbulanceStatus.outOfService:
        return 'OUT_OF_SERVICE';
      case AmbulanceStatus.available:
        return 'AVAILABLE';
    }
  }

  String get label {
    switch (this) {
      case AmbulanceStatus.maintenance:
        return 'Maintenance';
      case AmbulanceStatus.outOfService:
        return 'Out of service';
      case AmbulanceStatus.available:
        return 'Available';
    }
  }
}

/// Clinical capability level of the vehicle.
enum AmbulanceType {
  bls,
  als,
  icu,
  neonatal,
  other;

  static AmbulanceType fromWire(String? value) {
    switch (value) {
      case 'ALS':
        return AmbulanceType.als;
      case 'ICU':
        return AmbulanceType.icu;
      case 'NEONATAL':
        return AmbulanceType.neonatal;
      case 'OTHER':
        return AmbulanceType.other;
      default:
        return AmbulanceType.bls;
    }
  }

  String get wireValue {
    switch (this) {
      case AmbulanceType.als:
        return 'ALS';
      case AmbulanceType.icu:
        return 'ICU';
      case AmbulanceType.neonatal:
        return 'NEONATAL';
      case AmbulanceType.other:
        return 'OTHER';
      case AmbulanceType.bls:
        return 'BLS';
    }
  }

  String get label {
    switch (this) {
      case AmbulanceType.als:
        return 'ALS';
      case AmbulanceType.icu:
        return 'ICU';
      case AmbulanceType.neonatal:
        return 'Neonatal';
      case AmbulanceType.other:
        return 'Other';
      case AmbulanceType.bls:
        return 'BLS';
    }
  }
}

/// Inspection outcome. The vocabulary matches the backend exactly, because a
/// `FAIL` is what removes the ambulance from automatic matching.
enum InspectionOutcome {
  pass,
  conditionalPass,
  fail;

  static InspectionOutcome? tryFromWire(String? value) {
    switch (value) {
      case 'PASS':
        return InspectionOutcome.pass;
      case 'CONDITIONAL_PASS':
        return InspectionOutcome.conditionalPass;
      case 'FAIL':
        return InspectionOutcome.fail;
      default:
        return null;
    }
  }

  String get wireValue {
    switch (this) {
      case InspectionOutcome.pass:
        return 'PASS';
      case InspectionOutcome.conditionalPass:
        return 'CONDITIONAL_PASS';
      case InspectionOutcome.fail:
        return 'FAIL';
    }
  }

  String get label {
    switch (this) {
      case InspectionOutcome.pass:
        return 'Pass';
      case InspectionOutcome.conditionalPass:
        return 'Conditional pass';
      case InspectionOutcome.fail:
        return 'Fail';
    }
  }
}

enum EquipmentCategory {
  medical,
  safety,
  communication,
  transport,
  other;

  static EquipmentCategory fromWire(String? value) {
    switch (value) {
      case 'SAFETY':
        return EquipmentCategory.safety;
      case 'COMMUNICATION':
        return EquipmentCategory.communication;
      case 'TRANSPORT':
        return EquipmentCategory.transport;
      case 'OTHER':
        return EquipmentCategory.other;
      default:
        return EquipmentCategory.medical;
    }
  }

  String get wireValue {
    switch (this) {
      case EquipmentCategory.medical:
        return 'MEDICAL';
      case EquipmentCategory.safety:
        return 'SAFETY';
      case EquipmentCategory.communication:
        return 'COMMUNICATION';
      case EquipmentCategory.transport:
        return 'TRANSPORT';
      case EquipmentCategory.other:
        return 'OTHER';
    }
  }

  String get label {
    switch (this) {
      case EquipmentCategory.medical:
        return 'Medical';
      case EquipmentCategory.safety:
        return 'Safety';
      case EquipmentCategory.communication:
        return 'Communication';
      case EquipmentCategory.transport:
        return 'Transport';
      case EquipmentCategory.other:
        return 'Other';
    }
  }
}

/// A piece of equipment carried by an ambulance.
class Equipment {
  final String id;
  final String name;
  final EquipmentCategory category;
  final int quantity;
  final bool isMandatory;
  final bool isFunctional;
  final DateTime? expiryDate;
  final String? notes;

  const Equipment({
    required this.id,
    required this.name,
    required this.category,
    this.quantity = 1,
    this.isMandatory = false,
    this.isFunctional = true,
    this.expiryDate,
    this.notes,
  });

  factory Equipment.fromJson(Map<String, dynamic> json) => Equipment(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Unnamed equipment',
        category: EquipmentCategory.fromWire(json['category'] as String?),
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        isMandatory: json['isMandatory'] as bool? ?? false,
        isFunctional: json['isFunctional'] as bool? ?? true,
        expiryDate: json['expiryDate'] != null
            ? DateTime.tryParse(json['expiryDate'] as String)
            : null,
        notes: json['notes'] as String?,
      );

  /// True when this item would block dispatch eligibility today.
  bool blocksEligibility(DateTime now) {
    if (!isMandatory) return false;
    if (!isFunctional) return true;
    if (expiryDate != null && expiryDate!.isBefore(now)) return true;
    return false;
  }
}

/// The minimal operator information attached to a fleet ambulance.
class FleetOperator {
  final String id;
  final String name;
  final String email;
  final bool isActive;

  const FleetOperator({
    required this.id,
    required this.name,
    required this.isActive,
    this.email = '',
  });

  factory FleetOperator.fromJson(Map<String, dynamic> json) => FleetOperator(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Operator',
        email: json['email'] as String? ?? '',
        isActive: json['isActive'] as bool? ?? true,
      );
}

/// The latest inspection summary embedded in the fleet list.
class InspectionSummary {
  final String id;
  final InspectionOutcome outcome;
  final DateTime inspectedAt;
  final DateTime? validUntil;

  const InspectionSummary({
    required this.id,
    required this.outcome,
    required this.inspectedAt,
    this.validUntil,
  });

  factory InspectionSummary.fromJson(Map<String, dynamic> json) => InspectionSummary(
        id: json['id'] as String,
        outcome: InspectionOutcome.tryFromWire(json['outcome'] as String?) ??
            InspectionOutcome.fail,
        inspectedAt: DateTime.tryParse(json['inspectedAt'] as String? ?? '') ??
            DateTime.now(),
        validUntil: json['validUntil'] != null
            ? DateTime.tryParse(json['validUntil'] as String)
            : null,
      );

  /// An expired conditional pass no longer supports dispatch eligibility.
  bool isStillValid(DateTime now) {
    if (outcome == InspectionOutcome.fail) return false;
    if (outcome == InspectionOutcome.conditionalPass) {
      return validUntil == null || !validUntil!.isBefore(now);
    }
    return true;
  }
}

/// An ambulance owned by the signed-in provider.
class Ambulance {
  final String id;
  final String callSign;
  final AmbulanceType type;
  final String? providerName;
  final double? currentLat;
  final double? currentLng;
  final List<String> capabilities;
  final AmbulanceStatus status;
  final bool isActive;
  final List<Equipment> equipment;
  final List<FleetOperator> operators;
  final InspectionSummary? latestInspection;

  const Ambulance({
    required this.id,
    required this.callSign,
    required this.type,
    this.providerName,
    this.currentLat,
    this.currentLng,
    this.capabilities = const [],
    this.status = AmbulanceStatus.available,
    this.isActive = true,
    this.equipment = const [],
    this.operators = const [],
    this.latestInspection,
  });

  factory Ambulance.fromJson(Map<String, dynamic> json) => Ambulance(
        id: json['id'] as String,
        callSign: json['callSign'] as String? ?? 'Unknown',
        type: AmbulanceType.fromWire(json['type'] as String?),
        providerName: json['providerName'] as String?,
        currentLat: (json['currentLat'] as num?)?.toDouble(),
        currentLng: (json['currentLng'] as num?)?.toDouble(),
        capabilities: _parseCapabilities(json['capabilities']),
        status: AmbulanceStatus.fromWire(json['status'] as String?),
        isActive: json['isActive'] as bool? ?? true,
        equipment: _parseList(json['equipment'], Equipment.fromJson),
        operators: _parseList(
          json['operators'],
          (o) => FleetOperator.fromJson({
                'id': (o['user']?['id'] ?? o['id']) as String,
                'name': o['user']?['name'] as String? ?? 'Operator',
                'email': o['user']?['email'] as String? ?? '',
                'isActive': (o['user']?['isActive'] as bool?) ??
                    (o['isActive'] as bool? ?? true),
              }),
        ),
        latestInspection: json['inspections'] is List &&
                (json['inspections'] as List).isNotEmpty
            ? InspectionSummary.fromJson(
                (json['inspections'] as List).first as Map<String, dynamic>)
            : null,
      );

  static List<String> _parseCapabilities(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    if (raw is String) {
      return raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static List<T> _parseList<T>(dynamic raw, T Function(Map<String, dynamic>) parse) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(parse)
        .toList(growable: false);
  }

  /// True when the vehicle currently satisfies every hard dispatch rule.
  ///
  /// Mirrors `services/ambulanceEligibility.ts` so the fleet list agrees with
  /// what the matching engine will actually do:
  ///   * active, not deactivated
  ///   * status AVAILABLE (MAINTENANCE / OUT_OF_SERVICE excluded)
  ///   * every mandatory item is functional and unexpired
  ///   * the latest inspection is not a FAIL, and a conditional pass has not
  ///     lapsed
  ///   * at least one active operator is attached
  bool isDispatchEligible(DateTime now) {
    if (!isActive) return false;
    if (status != AmbulanceStatus.available) return false;
    if (!hasActiveOperator) return false;
    if (equipment.any((e) => e.blocksEligibility(now))) return false;
    if (latestInspection != null && !latestInspection!.isStillValid(now)) {
      return false;
    }
    return true;
  }

  /// True when at least one active operator is attached.
  bool get hasActiveOperator =>
      operators.any((o) => o.isActive);

  /// Mandatory equipment that is currently blocking eligibility.
  List<Equipment> get blockedEquipment =>
      equipment.where((e) => e.blocksEligibility(DateTime.now())).toList();
}

/// A recorded ambulance inspection.
class AmbulanceInspection {
  final String id;
  final String ambulanceId;
  final InspectionOutcome outcome;
  final Map<String, bool> checklistItems;
  final Map<String, bool>? mandatoryEquipmentChecks;
  final Map<String, bool>? documentChecks;
  final List<String> failedItems;
  final String? notes;
  final DateTime inspectedAt;
  final DateTime? validUntil;
  final String? inspectorName;

  const AmbulanceInspection({
    required this.id,
    required this.ambulanceId,
    required this.outcome,
    this.checklistItems = const {},
    this.mandatoryEquipmentChecks,
    this.documentChecks,
    this.failedItems = const [],
    this.notes,
    required this.inspectedAt,
    this.validUntil,
    this.inspectorName,
  });

  factory AmbulanceInspection.fromJson(Map<String, dynamic> json) =>
      AmbulanceInspection(
        id: json['id'] as String,
        ambulanceId: (json['ambulanceId'] as String?) ??
            (json['ambulance']?['id'] as String? ?? ''),
        outcome:
            InspectionOutcome.tryFromWire(json['outcome'] as String?) ??
                InspectionOutcome.fail,
        checklistItems: _parseBoolMap(json['checklistItems']),
        mandatoryEquipmentChecks: json['mandatoryEquipmentChecks'] is String
            ? _parseBoolMap(json['mandatoryEquipmentChecks'] as String)
            : null,
        documentChecks: json['documentChecks'] is String
            ? _parseBoolMap(json['documentChecks'] as String)
            : null,
        failedItems: _parseStringList(json['failedItems']),
        notes: json['notes'] as String?,
        inspectedAt:
            DateTime.tryParse(json['inspectedAt'] as String? ?? '') ??
                DateTime.now(),
        validUntil: json['validUntil'] != null
            ? DateTime.tryParse(json['validUntil'] as String)
            : null,
        inspectorName: json['inspector']?['name'] as String?,
      );

  /// The backend stores the checklist documents as JSON strings (TEXT columns),
  /// so these arrive serialized and must be decoded. A malformed value is
  /// treated as "nothing checked" rather than throwing, so a single bad field
  /// cannot break the whole inspection screen.
  static Map<String, bool> _parseBoolMap(dynamic raw) {
    Object? value = raw;
    if (raw is String) {
      if (raw.trim().isEmpty) return const {};
      try {
        value = jsonDecode(raw);
      } catch (_) {
        return const {};
      }
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v == true));
    }
    return const {};
  }

  static List<String> _parseStringList(dynamic raw) {
    Object? value = raw;
    if (raw is String) {
      if (raw.trim().isEmpty) return const [];
      try {
        value = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (value is List) {
      return value.map((e) => e.toString()).toList(growable: false);
    }
    return const [];
  }

  int get passedCount => checklistItems.values.where((v) => v).length;
  int get failedChecklistCount => checklistItems.values.where((v) => !v).length;
}

/// The provider's own profile plus its fleet.
class ProviderProfile {
  final String id;
  final String name;
  final String? contactPhone;
  final String? contactEmail;
  final List<Ambulance> ambulances;

  const ProviderProfile({
    required this.id,
    required this.name,
    this.contactPhone,
    this.contactEmail,
    this.ambulances = const [],
  });

  factory ProviderProfile.fromJson(Map<String, dynamic> json) => ProviderProfile(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Provider',
        contactPhone: json['contactPhone'] as String?,
        contactEmail: json['contactEmail'] as String?,
        ambulances: json['ambulances'] is List
            ? (json['ambulances'] as List)
                .whereType<Map<String, dynamic>>()
                .map(Ambulance.fromJson)
                .toList(growable: false)
            : const [],
      );
}

/// Server-reported dispatch eligibility for one ambulance.
class EligibilityReport {
  final bool eligible;
  final List<String> reasons;
  final List<Equipment> blockedEquipment;
  final DateTime? failedInspectionAt;
  final InspectionSummary? latestInspection;

  const EligibilityReport({
    required this.eligible,
    this.reasons = const [],
    this.blockedEquipment = const [],
    this.failedInspectionAt,
    this.latestInspection,
  });

  factory EligibilityReport.fromJson(Map<String, dynamic> json) => EligibilityReport(
        eligible: json['eligible'] as bool? ?? false,
        reasons: (json['reasons'] as List?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
        blockedEquipment: json['blockedEquipment'] is List
            ? (json['blockedEquipment'] as List)
                .whereType<Map<String, dynamic>>()
                .map((e) => Equipment(
                      id: e['id'] as String,
                      name: e['name'] as String? ?? 'Equipment',
                      category: EquipmentCategory.other,
                      isMandatory: true,
                      isFunctional: e['issue'] != 'NOT_FUNCTIONAL',
                      notes: e['issue'] as String?,
                    ))
                .toList(growable: false)
            : const [],
        failedInspectionAt: json['failedInspectionAt'] != null
            ? DateTime.tryParse(json['failedInspectionAt'] as String)
            : null,
        latestInspection: json['latestInspection'] != null
            ? InspectionSummary.fromJson(
                json['latestInspection'] as Map<String, dynamic>)
            : null,
      );
}
