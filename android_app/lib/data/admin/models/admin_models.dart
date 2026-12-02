/// Models for the Admin Command Center.
///
/// Hand-written serialisation, matching the project's `.g.dart` decision: the
/// generated-equivalent output is kept committed and hand-maintained, so no
/// code generation step is required to build these screens.
library;

enum StaffRole {
  patient,
  operator,
  provider,
  trafficPolice,
  admin;

  static StaffRole? tryFromWire(String? value) {
    switch (value) {
      case 'PATIENT':
        return StaffRole.patient;
      case 'AMBULANCE_OPERATOR':
        return StaffRole.operator;
      case 'AMBULANCE_PROVIDER':
        return StaffRole.provider;
      case 'TRAFFIC_POLICE':
        return StaffRole.trafficPolice;
      case 'ADMIN':
        return StaffRole.admin;
      default:
        return null;
    }
  }

  String get wireValue {
    switch (this) {
      case StaffRole.patient:
        return 'PATIENT';
      case StaffRole.operator:
        return 'AMBULANCE_OPERATOR';
      case StaffRole.provider:
        return 'AMBULANCE_PROVIDER';
      case StaffRole.trafficPolice:
        return 'TRAFFIC_POLICE';
      case StaffRole.admin:
        return 'ADMIN';
    }
  }

  String get label {
    switch (this) {
      case StaffRole.patient:
        return 'Patient';
      case StaffRole.operator:
        return 'Ambulance Operator';
      case StaffRole.provider:
        return 'Provider';
      case StaffRole.trafficPolice:
        return 'Traffic Police';
      case StaffRole.admin:
        return 'Administrator';
    }
  }

  /// Roles an administrator may assign through the command center. Patients
  /// self-register and are excluded, matching the backend's own guard.
  static const List<StaffRole> adminAssignable = [
    StaffRole.operator,
    StaffRole.provider,
    StaffRole.trafficPolice,
    StaffRole.admin,
  ];
}

/// A staff or patient account as exposed to the command center.
///
/// The backend never returns `passwordHash`; this type has no field for it, so
/// authentication material cannot be surfaced through the admin UI at all.
class AdminUser {
  final String id;
  final String email;
  final String name;
  final StaffRole role;
  final String? phone;
  final bool isActive;
  final DateTime createdAt;

  const AdminUser({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    this.phone,
    this.isActive = true,
    required this.createdAt,
  });

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
        id: json['id'] as String,
        email: json['email'] as String? ?? '',
        name: json['name'] as String? ?? '',
        role: StaffRole.tryFromWire(json['role'] as String?) ?? StaffRole.patient,
        phone: json['phone'] as String?,
        isActive: json['isActive'] as bool? ?? true,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

/// Aggregate command-center summary. All values come from the backend.
class AdminOverview {
  final DateTime generatedAt;

  final int emergenciesTotal;
  final int emergenciesActive;
  final int awaitingAmbulance;
  final int noAmbulanceAvailable;
  final Map<String, int> emergenciesByStatus;

  final int assignmentsPending;
  final Map<String, int> assignmentsByStatus;

  final int fleetTotal;
  final int fleetDispatchReady;
  final int fleetNotEligible;
  final Map<String, int> fleetByStatus;

  final int providersTotal;
  final Map<String, int> activeStaffByRole;

  final int realtimeConnectedSessions;
  final int realtimeStaleSessions;

  final int outboxTotal;
  final int outboxUnpublished;

  const AdminOverview({
    required this.generatedAt,
    required this.emergenciesTotal,
    required this.emergenciesActive,
    required this.awaitingAmbulance,
    required this.noAmbulanceAvailable,
    required this.emergenciesByStatus,
    required this.assignmentsPending,
    required this.assignmentsByStatus,
    required this.fleetTotal,
    required this.fleetDispatchReady,
    required this.fleetNotEligible,
    required this.fleetByStatus,
    required this.providersTotal,
    required this.activeStaffByRole,
    required this.realtimeConnectedSessions,
    required this.realtimeStaleSessions,
    required this.outboxTotal,
    required this.outboxUnpublished,
  });

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    final emergencies = (json['emergencies'] as Map?)?.cast<String, dynamic>() ?? const {};
    final assignments = (json['assignments'] as Map?)?.cast<String, dynamic>() ?? const {};
    final fleet = (json['fleet'] as Map?)?.cast<String, dynamic>() ?? const {};
    final staff = (json['staff'] as Map?)?.cast<String, dynamic>() ?? const {};
    final realtime = (json['realtime'] as Map?)?.cast<String, dynamic>() ?? const {};
    final outbox = (json['outbox'] as Map?)?.cast<String, dynamic>() ?? const {};
    final providers = (json['providers'] as Map?)?.cast<String, dynamic>() ?? const {};

    return AdminOverview(
      generatedAt: DateTime.tryParse(json['generatedAt'] as String? ?? '') ??
          DateTime.now(),
      emergenciesTotal: _int(emergencies['total']),
      emergenciesActive: _int(emergencies['active']),
      awaitingAmbulance: _int(emergencies['awaitingAmbulance']),
      noAmbulanceAvailable: _int(emergencies['noAmbulanceAvailable']),
      emergenciesByStatus: _intMap(emergencies['byStatus']),
      assignmentsPending: _int(assignments['pending']),
      assignmentsByStatus: _intMap(assignments['byStatus']),
      fleetTotal: _int(fleet['total']),
      fleetDispatchReady: _int(fleet['dispatchReady']),
      fleetNotEligible: _int(fleet['notEligible']),
      fleetByStatus: _intMap(fleet['byStatus']),
      providersTotal: _int(providers['total']),
      activeStaffByRole: _intMap(staff['activeByRole']),
      realtimeConnectedSessions: _int(realtime['connectedSessions']),
      realtimeStaleSessions: _int(realtime['staleSessions']),
      outboxTotal: _int(outbox['totalRecords']),
      outboxUnpublished: _int(outbox['unpublished']),
    );
  }

  static int _int(dynamic v) => (v as num?)?.toInt() ?? 0;

  static Map<String, int> _intMap(dynamic v) {
    if (v is! Map) return const {};
    return v.map((k, value) => MapEntry(k.toString(), _int(value)));
  }
}

/// An emergency as shown in the command center.
///
/// Deliberately carries no clinical assessment and no patient contact details:
/// the admin surface gets what it needs to operate (status, priority,
/// assignment, corridor) and nothing more.
class AdminEmergency {
  final String id;
  final String type;
  final String priority;
  final String status;
  final String patientId;
  final Map<String, dynamic>? location;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? assignedAt;
  final DateTime? completedAt;
  final AdminAssignment? assignment;
  final AdminCorridor? corridor;

  const AdminEmergency({
    required this.id,
    required this.type,
    required this.priority,
    required this.status,
    required this.patientId,
    this.location,
    required this.createdAt,
    required this.updatedAt,
    this.assignedAt,
    this.completedAt,
    this.assignment,
    this.corridor,
  });

  factory AdminEmergency.fromJson(Map<String, dynamic> json) => AdminEmergency(
        id: json['id'] as String,
        type: json['type'] as String? ?? '',
        priority: json['priority'] as String? ?? '',
        status: json['status'] as String? ?? '',
        patientId: json['patientId'] as String? ?? '',
        location: json['location'] is Map
            ? (json['location'] as Map).cast<String, dynamic>()
            : null,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
            DateTime.now(),
        assignedAt: DateTime.tryParse(json['assignedAt'] as String? ?? ''),
        completedAt: DateTime.tryParse(json['completedAt'] as String? ?? ''),
        assignment: json['assignment'] != null
            ? AdminAssignment.fromJson(json['assignment'] as Map<String, dynamic>)
            : null,
        corridor: json['corridor'] != null
            ? AdminCorridor.fromJson(json['corridor'] as Map<String, dynamic>)
            : null,
      );

  bool get isTerminal =>
      status == 'COMPLETED' || status == 'CANCELLED';

  bool get isActive => !isTerminal;
}

class AdminAssignment {
  final String id;
  final String? ambulanceCallSign;
  final String? ambulanceType;
  final String assignmentStatus;
  final String currentTripState;
  final DateTime assignedAt;
  final DateTime? acceptedAt;

  const AdminAssignment({
    required this.id,
    this.ambulanceCallSign,
    this.ambulanceType,
    required this.assignmentStatus,
    required this.currentTripState,
    required this.assignedAt,
    this.acceptedAt,
  });

  factory AdminAssignment.fromJson(Map<String, dynamic> json) => AdminAssignment(
        id: json['id'] as String,
        ambulanceCallSign: json['ambulanceCallSign'] as String?,
        ambulanceType: json['ambulanceType'] as String?,
        assignmentStatus: json['assignmentStatus'] as String? ?? '',
        currentTripState: json['currentTripState'] as String? ?? '',
        assignedAt:
            DateTime.tryParse(json['assignedAt'] as String? ?? '') ?? DateTime.now(),
        acceptedAt: DateTime.tryParse(json['acceptedAt'] as String? ?? ''),
      );
}

class AdminCorridor {
  final String id;
  final String phase;
  final int totalSegments;
  final int clearedSegments;
  final int blockedSegments;

  const AdminCorridor({
    required this.id,
    required this.phase,
    required this.totalSegments,
    required this.clearedSegments,
    required this.blockedSegments,
  });

  factory AdminCorridor.fromJson(Map<String, dynamic> json) => AdminCorridor(
        id: json['id'] as String,
        phase: json['phase'] as String? ?? '',
        totalSegments: (json['totalSegments'] as num?)?.toInt() ?? 0,
        clearedSegments: (json['clearedSegments'] as num?)?.toInt() ?? 0,
        blockedSegments: (json['blockedSegments'] as num?)?.toInt() ?? 0,
      );
}

/// An ambulance in the administrative fleet view, including why it is or is not
/// dispatch-eligible as reported by the backend.
class AdminAmbulance {
  final String id;
  final String callSign;
  final String type;
  final String status;
  final bool isActive;
  final String? providerName;
  final List<String> capabilities;
  final List<AdminEquipment> equipment;
  final List<String> operators;
  final AdminInspectionSummary? latestInspection;
  final bool dispatchEligible;
  final List<String> blockingReasons;

  const AdminAmbulance({
    required this.id,
    required this.callSign,
    required this.type,
    required this.status,
    required this.isActive,
    this.providerName,
    this.capabilities = const [],
    this.equipment = const [],
    this.operators = const [],
    this.latestInspection,
    this.dispatchEligible = false,
    this.blockingReasons = const [],
  });

  factory AdminAmbulance.fromJson(Map<String, dynamic> json) => AdminAmbulance(
        id: json['id'] as String,
        callSign: json['callSign'] as String? ?? '',
        type: json['type'] as String? ?? '',
        status: json['status'] as String? ?? '',
        isActive: json['isActive'] as bool? ?? true,
        providerName: json['provider']?['name'] as String?,
        capabilities: (json['capabilities'] as List?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
        equipment: json['equipment'] is List
            ? (json['equipment'] as List)
                .whereType<Map<String, dynamic>>()
                .map(AdminEquipment.fromJson)
                .toList(growable: false)
            : const [],
        operators: (json['operators'] as List?)
                ?.map((e) => (e as Map)['name']?.toString() ?? 'Operator')
                .toList(growable: false) ??
            const [],
        latestInspection: json['latestInspection'] != null
            ? AdminInspectionSummary.fromJson(
                json['latestInspection'] as Map<String, dynamic>)
            : null,
        dispatchEligible: json['dispatchEligible'] as bool? ?? false,
        blockingReasons: (json['blockingReasons'] as List?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
      );

  /// Mandatory equipment that is currently blocking eligibility.
  List<AdminEquipment> get blockedEquipment =>
      equipment.where((e) => e.isMandatory && !e.isFunctional).toList();
}

class AdminEquipment {
  final String id;
  final String name;
  final String category;
  final int quantity;
  final bool isMandatory;
  final bool isFunctional;

  const AdminEquipment({
    required this.id,
    required this.name,
    required this.category,
    required this.quantity,
    required this.isMandatory,
    required this.isFunctional,
  });

  factory AdminEquipment.fromJson(Map<String, dynamic> json) => AdminEquipment(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        category: json['category'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        isMandatory: json['isMandatory'] as bool? ?? false,
        isFunctional: json['isFunctional'] as bool? ?? true,
      );
}

class AdminInspectionSummary {
  final String id;
  final String outcome;
  final DateTime inspectedAt;
  final DateTime? validUntil;

  const AdminInspectionSummary({
    required this.id,
    required this.outcome,
    required this.inspectedAt,
    this.validUntil,
  });

  factory AdminInspectionSummary.fromJson(Map<String, dynamic> json) =>
      AdminInspectionSummary(
        id: json['id'] as String,
        outcome: json['outcome'] as String? ?? '',
        inspectedAt:
            DateTime.tryParse(json['inspectedAt'] as String? ?? '') ?? DateTime.now(),
        validUntil: DateTime.tryParse(json['validUntil'] as String? ?? ''),
      );

  String get label {
    switch (outcome) {
      case 'PASS':
        return 'Passed';
      case 'CONDITIONAL_PASS':
        return 'Conditional pass';
      case 'FAIL':
        return 'Failed';
      default:
        return outcome;
    }
  }
}

class AdminProviderSummary {
  final String id;
  final String name;
  final bool isActive;
  final String? accountEmail;
  final String? accountName;
  final int fleetTotal;
  final int fleetDispatchReady;
  final int fleetNotEligible;

  const AdminProviderSummary({
    required this.id,
    required this.name,
    required this.isActive,
    this.accountEmail,
    this.accountName,
    required this.fleetTotal,
    required this.fleetDispatchReady,
    required this.fleetNotEligible,
  });

  factory AdminProviderSummary.fromJson(Map<String, dynamic> json) =>
      AdminProviderSummary(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        isActive: json['isActive'] as bool? ?? true,
        accountEmail: json['account']?['email'] as String?,
        accountName: json['account']?['name'] as String?,
        fleetTotal: (json['fleet']?['total'] as num?)?.toInt() ?? 0,
        fleetDispatchReady: (json['fleet']?['dispatchReady'] as num?)?.toInt() ?? 0,
        fleetNotEligible: (json['fleet']?['notEligible'] as num?)?.toInt() ?? 0,
      );
}

/// One administrative audit-trail entry.
class AdminAuditEntry {
  final String id;
  final String action;
  final String targetType;
  final String? targetId;
  final Map<String, dynamic>? metadata;
  final DateTime createdAt;
  final String actorName;
  final String actorEmail;
  final String actorRole;

  const AdminAuditEntry({
    required this.id,
    required this.action,
    required this.targetType,
    this.targetId,
    this.metadata,
    required this.createdAt,
    required this.actorName,
    required this.actorEmail,
    required this.actorRole,
  });

  factory AdminAuditEntry.fromJson(Map<String, dynamic> json) {
    final actor = (json['actor'] as Map?)?.cast<String, dynamic>() ?? const {};
    final metadata = json['metadata'];

    return AdminAuditEntry(
      id: json['id'] as String,
      action: json['action'] as String? ?? '',
      targetType: json['targetType'] as String? ?? '',
      targetId: json['targetId'] as String?,
      metadata: metadata is Map ? metadata.cast<String, dynamic>() : null,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      actorName: actor['name'] as String? ?? 'Unknown actor',
      actorEmail: actor['email'] as String? ?? '',
      actorRole: actor['role'] as String? ?? '',
    );
  }

  String get actionLabel {
    switch (action) {
      case 'STAFF_CREATED':
        return 'Staff account created';
      case 'STAFF_UPDATED':
        return 'Staff account updated';
      case 'EMERGENCY_CANCEL_ADMIN':
        return 'Emergency cancelled by admin';
      default:
        return action;
    }
  }
}
