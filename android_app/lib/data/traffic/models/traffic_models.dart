import 'package:json_annotation/json_annotation.dart';

part 'traffic_models.g.dart';

@JsonEnum(valueField: 'value')
enum ClearanceTaskStatus {
  @JsonValue('PENDING')
  pending('Pending', 'Not yet addressed'),
  @JsonValue('PREPARING')
  preparing('Preparing Traffic', 'Officer is preparing the junction'),
  @JsonValue('CLEARED')
  cleared('Cleared', 'Segment confirmed clear'),
  @JsonValue('BLOCKED')
  blocked('Blocked', 'Obstruction reported'),
  @JsonValue('CANCELLED')
  cancelled('Cancelled', 'Task cancelled'),
  @JsonValue('EXPIRED')
  expired('Expired', 'Task no longer relevant');

  final String displayName;
  final String description;

  const ClearanceTaskStatus(this.displayName, this.description);

  bool get isActive =>
      this == ClearanceTaskStatus.pending ||
      this == ClearanceTaskStatus.preparing ||
      this == ClearanceTaskStatus.cleared;

  bool get isTerminal =>
      this == ClearanceTaskStatus.cancelled ||
      this == ClearanceTaskStatus.expired;

  bool get isBlocked => this == ClearanceTaskStatus.blocked;
}

@JsonEnum(valueField: 'value')
enum BlockageReason {
  @JsonValue('ROAD_BLOCKED')
  roadBlocked('Road blocked'),
  @JsonValue('ACCIDENT_AHEAD')
  accidentAhead('Accident ahead'),
  @JsonValue('HEAVY_CONGESTION')
  heavyCongestion('Heavy congestion'),
  @JsonValue('EMERGENCY_VEHICLE_OBSTRUCTION')
  emergencyVehicleObstruction('Emergency vehicle obstruction'),
  @JsonValue('UNSAFE_CONDITIONS')
  unsafeConditions('Unsafe conditions'),
  @JsonValue('OTHER')
  other('Other');

  final String displayName;

  const BlockageReason(this.displayName);

  /// Returns the JSON value (e.g., 'ROAD_BLOCKED') for API calls.
  String get value {
    switch (this) {
      case BlockageReason.roadBlocked:
        return 'ROAD_BLOCKED';
      case BlockageReason.accidentAhead:
        return 'ACCIDENT_AHEAD';
      case BlockageReason.heavyCongestion:
        return 'HEAVY_CONGESTION';
      case BlockageReason.emergencyVehicleObstruction:
        return 'EMERGENCY_VEHICLE_OBSTRUCTION';
      case BlockageReason.unsafeConditions:
        return 'UNSAFE_CONDITIONS';
      case BlockageReason.other:
        return 'OTHER';
    }
  }
}

@JsonEnum(valueField: 'value')
enum RoutePhase {
  @JsonValue('TO_PATIENT')
  toPatient('To Patient'),
  @JsonValue('TO_HOSPITAL')
  toHospital('To Hospital');

  final String displayName;

  const RoutePhase(this.displayName);
}

@JsonEnum(valueField: 'value')
enum CorridorStatus {
  @JsonValue('ACTIVE')
  active('Active'),
  @JsonValue('PAUSED')
  paused('Paused'),
  @JsonValue('COMPLETED')
  completed('Completed'),
  @JsonValue('CANCELLED')
  cancelled('Cancelled'),
  @JsonValue('REPLACED')
  replaced('Replaced');

  final String displayName;

  const CorridorStatus(this.displayName);
}

/// How an officer was selected for a task, as reported by the backend.
@JsonEnum(valueField: 'value')
enum AssignmentMethod {
  @JsonValue('CURRENT_LOCATION')
  currentLocation('Assigned by current location'),
  @JsonValue('BASE_LOCATION')
  baseLocation('Assigned by base location'),
  @JsonValue('MANUAL')
  manual('Manually assigned by Admin'),
  @JsonValue('UNASSIGNED')
  unassigned('Awaiting assignment');

  final String displayName;

  const AssignmentMethod(this.displayName);
}

/// The authenticated officer's own duty and location state.
@JsonSerializable()
class OfficerSelfState {
  final String dutyStatus;
  final String? dutyStatusUpdatedAt;
  final String? badgeNumber;
  final String? department;
  final bool isActive;
  final double? lastLatitude;
  final double? lastLongitude;
  final double? locationAccuracyM;
  final String? locationUpdatedAt;
  final bool hasBaseLocation;
  final String locationState;

  const OfficerSelfState({
    required this.dutyStatus,
    this.dutyStatusUpdatedAt,
    this.badgeNumber,
    this.department,
    this.isActive = true,
    this.lastLatitude,
    this.lastLongitude,
    this.locationAccuracyM,
    this.locationUpdatedAt,
    this.hasBaseLocation = false,
    this.locationState = 'NONE',
  });

  factory OfficerSelfState.fromJson(Map<String, dynamic> json) =>
      _$OfficerSelfStateFromJson(json);

  Map<String, dynamic> toJson() => _$OfficerSelfStateToJson(this);

  bool get isOnDuty => dutyStatus == 'ON_DUTY';

  bool get hasLocation => lastLatitude != null && lastLongitude != null;

  bool get isStale => locationState == 'STALE';

  bool get isFresh => locationState == 'FRESH';

  DateTime? get lastUpdateAt =>
      locationUpdatedAt == null ? null : DateTime.tryParse(locationUpdatedAt!);

  /// Short, human summary suitable for display. Coordinates are never shown.
  String get locationSummary {
    switch (locationState) {
      case 'FRESH':
        return 'Reported ${_relativeTime(lastUpdateAt)}';
      case 'STALE':
        return 'Last reported ${_relativeTime(lastUpdateAt)} - refresh recommended';
      default:
        return 'No location reported yet';
    }
  }

  static String _relativeTime(DateTime? when) {
    if (when == null) return 'never';
    final diff = DateTime.now().difference(when);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    return '${diff.inDays} d ago';
  }
}

@JsonSerializable()
class UpdateOfficerLocationRequest {
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String? dutyStatus;

  const UpdateOfficerLocationRequest({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.dutyStatus,
  });

  Map<String, dynamic> toJson() => _$UpdateOfficerLocationRequestToJson(this);
}

@JsonSerializable()
class OfficerSelfResponse {
  final OfficerSelfState officer;

  const OfficerSelfResponse({required this.officer});

  factory OfficerSelfResponse.fromJson(Map<String, dynamic> json) =>
      _$OfficerSelfResponseFromJson(json);

  Map<String, dynamic> toJson() => _$OfficerSelfResponseToJson(this);
}

@JsonSerializable()
class UpdateOfficerLocationResponse {
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String? updatedAt;
  final String dutyStatus;

  const UpdateOfficerLocationResponse({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.updatedAt,
    required this.dutyStatus,
  });

  factory UpdateOfficerLocationResponse.fromJson(Map<String, dynamic> json) =>
      _$UpdateOfficerLocationResponseFromJson(json);

  Map<String, dynamic> toJson() => _$UpdateOfficerLocationResponseToJson(this);
}

@JsonSerializable()
class UpdateDutyStatusRequest {
  final String dutyStatus;

  const UpdateDutyStatusRequest({required this.dutyStatus});

  Map<String, dynamic> toJson() => _$UpdateDutyStatusRequestToJson(this);
}

@JsonSerializable()
class UpdateDutyStatusResponse {
  final String dutyStatus;
  final String? dutyStatusUpdatedAt;

  const UpdateDutyStatusResponse({
    required this.dutyStatus,
    this.dutyStatusUpdatedAt,
  });

  factory UpdateDutyStatusResponse.fromJson(Map<String, dynamic> json) =>
      _$UpdateDutyStatusResponseFromJson(json);

  Map<String, dynamic> toJson() => _$UpdateDutyStatusResponseToJson(this);
}

/// Unassigned task record returned by the admin triage endpoint.
@JsonSerializable()
class UnassignedTaskSummary {
  final String id;
  final String emergencyId;
  final String routeSegmentId;
  final String taskStatus;
  final String assignmentMethod;
  final TrafficJunction? junction;
  final String? createdAt;

  const UnassignedTaskSummary({
    required this.id,
    required this.emergencyId,
    required this.routeSegmentId,
    required this.taskStatus,
    required this.assignmentMethod,
    this.junction,
    this.createdAt,
  });

  factory UnassignedTaskSummary.fromJson(Map<String, dynamic> json) =>
      _$UnassignedTaskSummaryFromJson(json);

  Map<String, dynamic> toJson() => _$UnassignedTaskSummaryToJson(this);
}

@JsonSerializable()
class UnassignedTasksResponse {
  final List<UnassignedTaskSummary> tasks;

  const UnassignedTasksResponse({required this.tasks});

  factory UnassignedTasksResponse.fromJson(Map<String, dynamic> json) =>
      _$UnassignedTasksResponseFromJson(json);

  Map<String, dynamic> toJson() => _$UnassignedTasksResponseToJson(this);
}

@JsonSerializable()
class ManualAssignRequest {
  final String officerId;
  final String reason;

  const ManualAssignRequest({
    required this.officerId,
    required this.reason,
  });

  Map<String, dynamic> toJson() => _$ManualAssignRequestToJson(this);
}

@JsonSerializable()
class ManualAssignResponse {
  final ClearanceTask task;
  final String assignmentMethod;
  final bool changed;

  const ManualAssignResponse({
    required this.task,
    required this.assignmentMethod,
    required this.changed,
  });

  factory ManualAssignResponse.fromJson(Map<String, dynamic> json) =>
      _$ManualAssignResponseFromJson(json);

  Map<String, dynamic> toJson() => _$ManualAssignResponseToJson(this);
}

/// The next state an officer may submit for a task in its current state.
enum TaskAction {
  prepare('Start Preparing', 'Mark that you are preparing this segment for passage'),
  clear('Confirm Route Clear', 'Confirm the assigned segment is ready for the ambulance'),
  block('Report Blockage', 'Report an obstruction or unsafe condition'),
  passed('Mark Passed', 'Record that the ambulance has passed this segment');

  final String label;
  final String confirmation;

  const TaskAction(this.label, this.confirmation);
}

@JsonSerializable()
class TrafficJunction {
  final String id;
  final String name;
  final String? description;
  final double? latitude;
  final double? longitude;
  final List<String> approachDirections;

  /// SIMULATED visual signal state only. No real traffic infrastructure is controlled.
  final String signalState;

  const TrafficJunction({
    required this.id,
    required this.name,
    this.description,
    this.latitude,
    this.longitude,
    this.approachDirections = const [],
    this.signalState = 'UNKNOWN',
  });

  factory TrafficJunction.fromJson(Map<String, dynamic> json) =>
      _$TrafficJunctionFromJson(json);

  Map<String, dynamic> toJson() => _$TrafficJunctionToJson(this);

  /// Convenience getters for LatLng compatibility
  double get lat => latitude ?? 0.0;
  double get lng => longitude ?? 0.0;

  /// Check if this junction has valid coordinates
  bool get hasCoordinates => latitude != null && longitude != null;
}

@JsonSerializable()
class ClearanceTaskEvent {
  final String id;
  final String eventType;
  final String actorId;
  final String actorName;
  final String actorRole;
  final Map<String, dynamic>? details;
  final String createdAt;

  const ClearanceTaskEvent({
    required this.id,
    required this.eventType,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    this.details,
    required this.createdAt,
  });

  factory ClearanceTaskEvent.fromJson(Map<String, dynamic> json) =>
      _$ClearanceTaskEventFromJson(json);

  Map<String, dynamic> toJson() => _$ClearanceTaskEventToJson(this);
}

@JsonSerializable()
class ClearanceTask {
  final String id;
  final String routeSegmentId;
  final String emergencyId;
  final String? emergencyType;
  final String? priority;
  final ClearanceTaskStatus taskStatus;
  /// How this officer was selected. Null on older payloads.
  final AssignmentMethod? assignmentMethod;
  /// True when the backend has no officer for this task yet.
  final bool isUnassigned;
  final TrafficJunction? junction;
  final String? roadSegmentName;
  final String? approachDirection;
  final String? routePhase;
  final int? sequenceNumber;
  final String? ambulanceCallSign;
  final int? ambulanceEtaMinutes;
  final String? blockageReason;
  final String? blockageReasonLabel;
  final String? blockageNotes;
  final String createdAt;
  final String? notifiedAt;
  final String? preparedAt;
  final String? clearedAt;
  final String? passedAt;
  final String updatedAt;
  final List<ClearanceTaskEvent>? events;

  const ClearanceTask({
    required this.id,
    required this.routeSegmentId,
    required this.emergencyId,
    this.emergencyType,
    this.priority,
    required this.taskStatus,
    this.assignmentMethod,
    this.isUnassigned = false,
    this.junction,
    this.roadSegmentName,
    this.approachDirection,
    this.routePhase,
    this.sequenceNumber,
    this.ambulanceCallSign,
    this.ambulanceEtaMinutes,
    this.blockageReason,
    this.blockageReasonLabel,
    this.blockageNotes,
    required this.createdAt,
    this.notifiedAt,
    this.preparedAt,
    this.clearedAt,
    this.passedAt,
    required this.updatedAt,
    this.events,
  });

  factory ClearanceTask.fromJson(Map<String, dynamic> json) =>
      _$ClearanceTaskFromJson(json);

  Map<String, dynamic> toJson() => _$ClearanceTaskToJson(this);

  String get displayName => junction?.name ?? roadSegmentName ?? 'Unnamed segment';

  String get secondaryLabel => roadSegmentName ?? junction?.description ?? 'Route segment';

  List<TaskAction> get validActions {
    switch (taskStatus) {
      case ClearanceTaskStatus.pending:
        return const [TaskAction.prepare, TaskAction.clear, TaskAction.block];
      case ClearanceTaskStatus.preparing:
        return const [TaskAction.clear, TaskAction.block];
      case ClearanceTaskStatus.cleared:
        // Passage is only recorded after the officer has observed/confirmed it.
        return const [TaskAction.passed, TaskAction.block];
      case ClearanceTaskStatus.blocked:
        return const [TaskAction.prepare, TaskAction.clear];
      case ClearanceTaskStatus.cancelled:
      case ClearanceTaskStatus.expired:
        return const [];
    }
  }

  ClearanceTask copyWith({
    String? id,
    String? routeSegmentId,
    String? emergencyId,
    String? emergencyType,
    String? priority,
    ClearanceTaskStatus? taskStatus,
    AssignmentMethod? assignmentMethod,
    bool? isUnassigned,
    TrafficJunction? junction,
    String? roadSegmentName,
    String? approachDirection,
    String? routePhase,
    int? sequenceNumber,
    String? ambulanceCallSign,
    int? ambulanceEtaMinutes,
    String? blockageReason,
    String? blockageReasonLabel,
    String? blockageNotes,
    String? createdAt,
    String? notifiedAt,
    String? preparedAt,
    String? clearedAt,
    String? passedAt,
    String? updatedAt,
    List<ClearanceTaskEvent>? events,
  }) {
    return ClearanceTask(
      id: id ?? this.id,
      routeSegmentId: routeSegmentId ?? this.routeSegmentId,
      emergencyId: emergencyId ?? this.emergencyId,
      emergencyType: emergencyType ?? this.emergencyType,
      priority: priority ?? this.priority,
      taskStatus: taskStatus ?? this.taskStatus,
      assignmentMethod: assignmentMethod ?? this.assignmentMethod,
      isUnassigned: isUnassigned ?? this.isUnassigned,
      junction: junction ?? this.junction,
      roadSegmentName: roadSegmentName ?? this.roadSegmentName,
      approachDirection: approachDirection ?? this.approachDirection,
      routePhase: routePhase ?? this.routePhase,
      sequenceNumber: sequenceNumber ?? this.sequenceNumber,
      ambulanceCallSign: ambulanceCallSign ?? this.ambulanceCallSign,
      ambulanceEtaMinutes: ambulanceEtaMinutes ?? this.ambulanceEtaMinutes,
      blockageReason: blockageReason ?? this.blockageReason,
      blockageReasonLabel: blockageReasonLabel ?? this.blockageReasonLabel,
      blockageNotes: blockageNotes ?? this.blockageNotes,
      createdAt: createdAt ?? this.createdAt,
      notifiedAt: notifiedAt ?? this.notifiedAt,
      preparedAt: preparedAt ?? this.preparedAt,
      clearedAt: clearedAt ?? this.clearedAt,
      passedAt: passedAt ?? this.passedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      events: events ?? this.events,
    );
  }
}

@JsonSerializable()
class ClearanceTaskListResponse {
  final List<ClearanceTask> tasks;

  const ClearanceTaskListResponse({required this.tasks});

  factory ClearanceTaskListResponse.fromJson(Map<String, dynamic> json) =>
      _$ClearanceTaskListResponseFromJson(json);

  Map<String, dynamic> toJson() => _$ClearanceTaskListResponseToJson(this);
}

@JsonSerializable()
class ClearanceTaskDetailResponse {
  final ClearanceTask task;

  const ClearanceTaskDetailResponse({required this.task});

  factory ClearanceTaskDetailResponse.fromJson(Map<String, dynamic> json) =>
      _$ClearanceTaskDetailResponseFromJson(json);

  Map<String, dynamic> toJson() => _$ClearanceTaskDetailResponseToJson(this);
}

@JsonSerializable()
class UpdateClearanceTaskRequest {
  final String newState;
  final BlockageReason? blockageReason;
  final String? blockageNotes;

  const UpdateClearanceTaskRequest({
    required this.newState,
    this.blockageReason,
    this.blockageNotes,
  });

  Map<String, dynamic> toJson() => _$UpdateClearanceTaskRequestToJson(this);
}

@JsonSerializable()
class UpdateClearanceTaskResponse {
  final ClearanceTask task;

  const UpdateClearanceTaskResponse({required this.task});

  factory UpdateClearanceTaskResponse.fromJson(Map<String, dynamic> json) =>
      _$UpdateClearanceTaskResponseFromJson(json);

  Map<String, dynamic> toJson() => _$UpdateClearanceTaskResponseToJson(this);
}

@JsonSerializable()
class JunctionListResponse {
  final List<TrafficJunction> junctions;

  const JunctionListResponse({required this.junctions});

  factory JunctionListResponse.fromJson(Map<String, dynamic> json) =>
      _$JunctionListResponseFromJson(json);

  Map<String, dynamic> toJson() => _$JunctionListResponseToJson(this);
}

@JsonSerializable()
class RouteSegmentSummary {
  final String id;
  final int sequenceNumber;
  final String routePhase;
  final String clearanceState;
  /// How the officer was selected: CURRENT_LOCATION, BASE_LOCATION, MANUAL or
  /// UNASSIGNED.
  final AssignmentMethod? assignmentMethod;
  final TrafficJunction? junction;
  final String? roadSegmentName;
  final String? approachDirection;
  final String? assignedOfficerName;
  final int? ambulanceEtaMinutes;
  final String? clearedAt;
  final String? passedAt;

  const RouteSegmentSummary({
    required this.id,
    required this.sequenceNumber,
    required this.routePhase,
    required this.clearanceState,
    this.assignmentMethod,
    this.junction,
    this.roadSegmentName,
    this.approachDirection,
    this.assignedOfficerName,
    this.ambulanceEtaMinutes,
    this.clearedAt,
    this.passedAt,
  });

  factory RouteSegmentSummary.fromJson(Map<String, dynamic> json) =>
      _$RouteSegmentSummaryFromJson(json);

  Map<String, dynamic> toJson() => _$RouteSegmentSummaryToJson(this);

  String get displayName => junction?.name ?? roadSegmentName ?? 'Unnamed segment';

  RouteSegmentSummary copyWith({
    String? id,
    int? sequenceNumber,
    String? routePhase,
    String? clearanceState,
    AssignmentMethod? assignmentMethod,
    TrafficJunction? junction,
    String? roadSegmentName,
    String? approachDirection,
    String? assignedOfficerName,
    int? ambulanceEtaMinutes,
    String? clearedAt,
    String? passedAt,
  }) {
    return RouteSegmentSummary(
      id: id ?? this.id,
      sequenceNumber: sequenceNumber ?? this.sequenceNumber,
      routePhase: routePhase ?? this.routePhase,
      clearanceState: clearanceState ?? this.clearanceState,
      assignmentMethod: assignmentMethod ?? this.assignmentMethod,
      junction: junction ?? this.junction,
      roadSegmentName: roadSegmentName ?? this.roadSegmentName,
      approachDirection: approachDirection ?? this.approachDirection,
      assignedOfficerName: assignedOfficerName ?? this.assignedOfficerName,
      ambulanceEtaMinutes: ambulanceEtaMinutes ?? this.ambulanceEtaMinutes,
      clearedAt: clearedAt ?? this.clearedAt,
      passedAt: passedAt ?? this.passedAt,
    );
  }
}

@JsonSerializable()
class Corridor {
  final String id;
  final String emergencyId;
  final String currentRoutePhase;
  final String corridorStatus;
  final String? routeChangeReason;
  final String? previousCorridorId;
  final List<RouteSegmentSummary> segments;
  final String createdAt;
  final String updatedAt;
  final String? completedAt;

  const Corridor({
    required this.id,
    required this.emergencyId,
    required this.currentRoutePhase,
    required this.corridorStatus,
    this.routeChangeReason,
    this.previousCorridorId,
    required this.segments,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
  });

  factory Corridor.fromJson(Map<String, dynamic> json) =>
      _$CorridorFromJson(json);

  Map<String, dynamic> toJson() => _$CorridorToJson(this);
}

@JsonSerializable()
class CorridorResponse {
  final Corridor corridor;

  const CorridorResponse({required this.corridor});

  factory CorridorResponse.fromJson(Map<String, dynamic> json) =>
      _$CorridorResponseFromJson(json);

  Map<String, dynamic> toJson() => _$CorridorResponseToJson(this);
}

/// Operator view of the corridor for the active trip.
@JsonSerializable()
class OperatorCorridorStatus {
  final String? corridorStatus;
  final String? activePhase;
  final List<RouteSegmentSummary> segments;
  final RouteSegmentSummary? nextSegment;
  final List<RouteSegmentSummary> blockedSegments;

  const OperatorCorridorStatus({
    this.corridorStatus,
    this.activePhase,
    this.segments = const [],
    this.nextSegment,
    this.blockedSegments = const [],
  });

  factory OperatorCorridorStatus.fromJson(Map<String, dynamic> json) =>
      _$OperatorCorridorStatusFromJson(json);

  Map<String, dynamic> toJson() => _$OperatorCorridorStatusToJson(this);

  bool get hasCorridor => corridorStatus != null;

  bool get hasBlockedSegments => blockedSegments.isNotEmpty;

  RoutePhase? get phase {
    switch (activePhase) {
      case 'TO_PATIENT':
        return RoutePhase.toPatient;
      case 'TO_HOSPITAL':
        return RoutePhase.toHospital;
      default:
        return null;
    }
  }

  OperatorCorridorStatus copyWith({
    String? corridorStatus,
    String? activePhase,
    List<RouteSegmentSummary>? segments,
    RouteSegmentSummary? nextSegment,
    List<RouteSegmentSummary>? blockedSegments,
    bool clearCorridorStatus = false,
    bool clearNextSegment = false,
  }) {
    return OperatorCorridorStatus(
      corridorStatus: clearCorridorStatus ? null : (corridorStatus ?? this.corridorStatus),
      activePhase: activePhase ?? this.activePhase,
      segments: segments ?? this.segments,
      nextSegment: clearNextSegment ? null : (nextSegment ?? this.nextSegment),
      blockedSegments: blockedSegments ?? this.blockedSegments,
    );
  }
}
