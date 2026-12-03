import 'dart:convert';
// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'traffic_models.dart';

T? _$trafficEnumByValue<T>(Map<T, String> map, String? value) {
  if (value == null) return null;
  for (final entry in map.entries) {
    if (entry.value == value) return entry.key;
  }
  return null;
}

const _$ClearanceTaskStatusEnumMap = {
  ClearanceTaskStatus.pending: 'PENDING',
  ClearanceTaskStatus.preparing: 'PREPARING',
  ClearanceTaskStatus.cleared: 'CLEARED',
  ClearanceTaskStatus.blocked: 'BLOCKED',
  ClearanceTaskStatus.cancelled: 'CANCELLED',
  ClearanceTaskStatus.expired: 'EXPIRED',
};

ClearanceTaskStatus? _$ClearanceTaskStatusFromJson(String? value) =>
    _$trafficEnumByValue(_$ClearanceTaskStatusEnumMap, value);

String? _$ClearanceTaskStatusToJson(ClearanceTaskStatus? value) =>
    _$ClearanceTaskStatusEnumMap[value];

const _$BlockageReasonEnumMap = {
  BlockageReason.roadBlocked: 'ROAD_BLOCKED',
  BlockageReason.accidentAhead: 'ACCIDENT_AHEAD',
  BlockageReason.heavyCongestion: 'HEAVY_CONGESTION',
  BlockageReason.emergencyVehicleObstruction: 'EMERGENCY_VEHICLE_OBSTRUCTION',
  BlockageReason.unsafeConditions: 'UNSAFE_CONDITIONS',
  BlockageReason.other: 'OTHER',
};

BlockageReason? _$BlockageReasonFromJson(String? value) =>
    _$trafficEnumByValue(_$BlockageReasonEnumMap, value);

String? _$BlockageReasonToJson(BlockageReason? value) =>
    _$BlockageReasonEnumMap[value];

const _$AssignmentMethodEnumMap = {
  AssignmentMethod.currentLocation: 'CURRENT_LOCATION',
  AssignmentMethod.baseLocation: 'BASE_LOCATION',
  AssignmentMethod.manual: 'MANUAL',
  AssignmentMethod.unassigned: 'UNASSIGNED',
};

AssignmentMethod? _$AssignmentMethodFromJson(String? value) =>
    _$trafficEnumByValue(_$AssignmentMethodEnumMap, value);

String? _$AssignmentMethodToJson(AssignmentMethod? value) =>
    _$AssignmentMethodEnumMap[value];

OfficerSelfState _$OfficerSelfStateFromJson(Map<String, dynamic> json) =>
    OfficerSelfState(
      dutyStatus: json['dutyStatus'] as String? ?? 'OFF_DUTY',
      dutyStatusUpdatedAt: json['dutyStatusUpdatedAt'] as String?,
      badgeNumber: json['badgeNumber'] as String?,
      department: json['department'] as String?,
      isActive: json['isActive'] as bool? ?? true,
      lastLatitude: json['location'] == null
          ? null
          : ((json['location'] as Map<String, dynamic>)['latitude'] as num?)
              ?.toDouble(),
      lastLongitude: json['location'] == null
          ? null
          : ((json['location'] as Map<String, dynamic>)['longitude'] as num?)
              ?.toDouble(),
      locationAccuracyM: json['location'] == null
          ? null
          : ((json['location'] as Map<String, dynamic>)['accuracyM'] as num?)
              ?.toDouble(),
      locationUpdatedAt: json['location'] == null
          ? null
          : (json['location'] as Map<String, dynamic>)['updatedAt'] as String?,
      hasBaseLocation: json['hasBaseLocation'] as bool? ?? false,
      locationState: (json['lastUpdate'] as Map<String, dynamic>?)?['state']
              as String? ??
          'NONE',
    );

Map<String, dynamic> _$OfficerSelfStateToJson(OfficerSelfState instance) =>
    <String, dynamic>{
      'dutyStatus': instance.dutyStatus,
      'dutyStatusUpdatedAt': instance.dutyStatusUpdatedAt,
      'badgeNumber': instance.badgeNumber,
      'department': instance.department,
      'isActive': instance.isActive,
      'lastLatitude': instance.lastLatitude,
      'lastLongitude': instance.lastLongitude,
      'locationAccuracyM': instance.locationAccuracyM,
      'locationUpdatedAt': instance.locationUpdatedAt,
      'hasBaseLocation': instance.hasBaseLocation,
      'locationState': instance.locationState,
    };

UpdateOfficerLocationRequest _$UpdateOfficerLocationRequestFromJson(
        Map<String, dynamic> json) =>
    UpdateOfficerLocationRequest(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyM: (json['accuracyM'] as num?)?.toDouble(),
      dutyStatus: json['dutyStatus'] as String?,
    );

Map<String, dynamic> _$UpdateOfficerLocationRequestToJson(
        UpdateOfficerLocationRequest instance) =>
    <String, dynamic>{
      'latitude': instance.latitude,
      'longitude': instance.longitude,
      if (instance.accuracyM != null && instance.accuracyM! >= 0)
        'accuracyM': instance.accuracyM!.round(),
      if (instance.dutyStatus != null && instance.dutyStatus!.isNotEmpty)
        'dutyStatus': instance.dutyStatus,
    };

OfficerSelfResponse _$OfficerSelfResponseFromJson(Map<String, dynamic> json) =>
    OfficerSelfResponse(
      officer: _$OfficerSelfStateFromJson(
          json['officer'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$OfficerSelfResponseToJson(
        OfficerSelfResponse instance) =>
    <String, dynamic>{
      'officer': _$OfficerSelfStateToJson(instance.officer),
    };

UpdateOfficerLocationResponse _$UpdateOfficerLocationResponseFromJson(
        Map<String, dynamic> json) {
  final loc = (json['location'] as Map<String, dynamic>?) ??
      ((json['officer'] as Map<String, dynamic>?)?['location']
          as Map<String, dynamic>?) ??
      json;
  return UpdateOfficerLocationResponse(
    latitude: (loc['latitude'] as num?)?.toDouble() ?? 0.0,
    longitude: (loc['longitude'] as num?)?.toDouble() ?? 0.0,
    accuracyM: (loc['accuracyM'] as num?)?.toDouble(),
    updatedAt: loc['updatedAt'] as String?,
    dutyStatus: json['dutyStatus'] as String? ??
        (json['officer'] as Map<String, dynamic>?)?['dutyStatus'] as String? ??
        'ACTIVE',
  );
}

Map<String, dynamic> _$UpdateOfficerLocationResponseToJson(
        UpdateOfficerLocationResponse instance) =>
    <String, dynamic>{
      'latitude': instance.latitude,
      'longitude': instance.longitude,
      'accuracyM': instance.accuracyM,
      'updatedAt': instance.updatedAt,
      'dutyStatus': instance.dutyStatus,
    };

UpdateDutyStatusRequest _$UpdateDutyStatusRequestFromJson(
        Map<String, dynamic> json) =>
    UpdateDutyStatusRequest(
      dutyStatus: json['dutyStatus'] as String,
    );

Map<String, dynamic> _$UpdateDutyStatusRequestToJson(
        UpdateDutyStatusRequest instance) =>
    <String, dynamic>{
      'dutyStatus': instance.dutyStatus,
    };

UpdateDutyStatusResponse _$UpdateDutyStatusResponseFromJson(
        Map<String, dynamic> json) =>
    UpdateDutyStatusResponse(
      dutyStatus: json['dutyStatus'] as String,
      dutyStatusUpdatedAt: json['dutyStatusUpdatedAt'] as String?,
    );

Map<String, dynamic> _$UpdateDutyStatusResponseToJson(
        UpdateDutyStatusResponse instance) =>
    <String, dynamic>{
      'dutyStatus': instance.dutyStatus,
      'dutyStatusUpdatedAt': instance.dutyStatusUpdatedAt,
    };

UnassignedTaskSummary _$UnassignedTaskSummaryFromJson(
        Map<String, dynamic> json) =>
    UnassignedTaskSummary(
      id: json['id'] as String,
      emergencyId: json['emergencyId'] as String,
      routeSegmentId: json['routeSegmentId'] as String,
      taskStatus: json['taskStatus'] as String? ?? 'PENDING',
      assignmentMethod: json['assignmentMethod'] as String? ?? 'UNASSIGNED',
      junction: json['junction'] == null
          ? null
          : _$TrafficJunctionFromJson(json['junction'] as Map<String, dynamic>),
      createdAt: json['createdAt'] as String?,
    );

Map<String, dynamic> _$UnassignedTaskSummaryToJson(
        UnassignedTaskSummary instance) =>
    <String, dynamic>{
      'id': instance.id,
      'emergencyId': instance.emergencyId,
      'routeSegmentId': instance.routeSegmentId,
      'taskStatus': instance.taskStatus,
      'assignmentMethod': instance.assignmentMethod,
      'junction': instance.junction == null
          ? null
          : _$TrafficJunctionToJson(instance.junction!),
      'createdAt': instance.createdAt,
    };

UnassignedTasksResponse _$UnassignedTasksResponseFromJson(
        Map<String, dynamic> json) =>
    UnassignedTasksResponse(
      tasks: (json['tasks'] as List<dynamic>)
          .map((e) => _$UnassignedTaskSummaryFromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$UnassignedTasksResponseToJson(
        UnassignedTasksResponse instance) =>
    <String, dynamic>{
      'tasks': instance.tasks
          .map((e) => _$UnassignedTaskSummaryToJson(e))
          .toList(),
    };

ManualAssignRequest _$ManualAssignRequestFromJson(Map<String, dynamic> json) =>
    ManualAssignRequest(
      officerId: json['officerId'] as String,
      reason: json['reason'] as String,
    );

Map<String, dynamic> _$ManualAssignRequestToJson(
        ManualAssignRequest instance) =>
    <String, dynamic>{
      'officerId': instance.officerId,
      'reason': instance.reason,
    };

ManualAssignResponse _$ManualAssignResponseFromJson(
        Map<String, dynamic> json) =>
    ManualAssignResponse(
      task: _$ClearanceTaskFromJson(json['task'] as Map<String, dynamic>),
      assignmentMethod: json['assignmentMethod'] as String? ?? 'MANUAL',
      changed: json['changed'] as bool? ?? true,
    );

Map<String, dynamic> _$ManualAssignResponseToJson(
        ManualAssignResponse instance) =>
    <String, dynamic>{
      'task': _$ClearanceTaskToJson(instance.task),
      'assignmentMethod': instance.assignmentMethod,
      'changed': instance.changed,
    };

TrafficJunction _$TrafficJunctionFromJson(Map<String, dynamic> json) =>
    TrafficJunction(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      approachDirections: (json['approachDirections'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      signalState: json['signalState'] as String? ?? 'UNKNOWN',
    );

Map<String, dynamic> _$TrafficJunctionToJson(TrafficJunction instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'description': instance.description,
      'latitude': instance.latitude,
      'longitude': instance.longitude,
      'approachDirections': instance.approachDirections,
      'signalState': instance.signalState,
    };

ClearanceTaskEvent _$ClearanceTaskEventFromJson(Map<String, dynamic> json) {
  final rawDetails = json['details'];
  Map<String, dynamic>? parsedDetails;
  if (rawDetails is Map<String, dynamic>) {
    parsedDetails = rawDetails;
  } else if (rawDetails is String && rawDetails.isNotEmpty) {
    try {
      final decoded = jsonDecode(rawDetails);
      if (decoded is Map<String, dynamic>) parsedDetails = decoded;
    } catch (_) {}
  }
  return ClearanceTaskEvent(
    id: json['id'] as String,
    eventType: json['eventType'] as String,
    actorId: json['actorId'] as String? ?? '',
    actorName: json['actorName'] as String? ??
        (json['actor'] as Map<String, dynamic>?)?['name'] as String? ??
        'Officer',
    actorRole: json['actorRole'] as String? ?? 'TRAFFIC_POLICE',
    details: parsedDetails,
    createdAt: json['createdAt'] as String? ?? DateTime.now().toIso8601String(),
  );
}

Map<String, dynamic> _$ClearanceTaskEventToJson(
        ClearanceTaskEvent instance) =>
    <String, dynamic>{
      'id': instance.id,
      'eventType': instance.eventType,
      'actorId': instance.actorId,
      'actorName': instance.actorName,
      'actorRole': instance.actorRole,
      'details': instance.details,
      'createdAt': instance.createdAt,
    };

ClearanceTask _$ClearanceTaskFromJson(Map<String, dynamic> json) => ClearanceTask(
      id: json['id'] as String,
      routeSegmentId: json['routeSegmentId'] as String,
      emergencyId: json['emergencyId'] as String,
      emergencyType: json['emergencyType'] as String?,
      priority: json['priority'] as String?,
      taskStatus:
          _$ClearanceTaskStatusFromJson(json['taskStatus'] as String?) ??
              ClearanceTaskStatus.pending,
      assignmentMethod:
          _$AssignmentMethodFromJson(json['assignmentMethod'] as String?),
      isUnassigned: json['isUnassigned'] as bool? ?? false,
      junction: json['junction'] == null
          ? null
          : _$TrafficJunctionFromJson(json['junction'] as Map<String, dynamic>),
      roadSegmentName: json['roadSegmentName'] as String?,
      approachDirection: json['approachDirection'] as String?,
      routePhase: json['routePhase'] as String?,
      sequenceNumber: (json['sequenceNumber'] as num?)?.toInt(),
      ambulanceCallSign: json['ambulanceCallSign'] as String?,
      ambulanceEtaMinutes: (json['ambulanceEtaMinutes'] as num?)?.toInt(),
      blockageReason: json['blockageReason'] as String?,
      blockageReasonLabel: json['blockageReasonLabel'] as String?,
      blockageNotes: json['blockageNotes'] as String?,
      createdAt: json['createdAt'] as String,
      notifiedAt: json['notifiedAt'] as String?,
      preparedAt: json['preparedAt'] as String?,
      clearedAt: json['clearedAt'] as String?,
      passedAt: json['passedAt'] as String?,
      updatedAt: json['updatedAt'] as String,
      events: (json['events'] as List<dynamic>?)
          ?.map((e) => _$ClearanceTaskEventFromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$ClearanceTaskToJson(ClearanceTask instance) =>
    <String, dynamic>{
      'id': instance.id,
      'routeSegmentId': instance.routeSegmentId,
      'emergencyId': instance.emergencyId,
      'emergencyType': instance.emergencyType,
      'priority': instance.priority,
      'taskStatus': _$ClearanceTaskStatusToJson(instance.taskStatus),
      'assignmentMethod': _$AssignmentMethodToJson(instance.assignmentMethod),
      'isUnassigned': instance.isUnassigned,
      'junction': instance.junction == null
          ? null
          : _$TrafficJunctionToJson(instance.junction!),
      'roadSegmentName': instance.roadSegmentName,
      'approachDirection': instance.approachDirection,
      'routePhase': instance.routePhase,
      'sequenceNumber': instance.sequenceNumber,
      'ambulanceCallSign': instance.ambulanceCallSign,
      'ambulanceEtaMinutes': instance.ambulanceEtaMinutes,
      'blockageReason': instance.blockageReason,
      'blockageReasonLabel': instance.blockageReasonLabel,
      'blockageNotes': instance.blockageNotes,
      'createdAt': instance.createdAt,
      'notifiedAt': instance.notifiedAt,
      'preparedAt': instance.preparedAt,
      'clearedAt': instance.clearedAt,
      'passedAt': instance.passedAt,
      'updatedAt': instance.updatedAt,
      'events': instance.events
          ?.map((e) => _$ClearanceTaskEventToJson(e))
          .toList(),
    };

ClearanceTaskListResponse _$ClearanceTaskListResponseFromJson(
        Map<String, dynamic> json) =>
    ClearanceTaskListResponse(
      tasks: (json['tasks'] as List<dynamic>)
          .map((e) => _$ClearanceTaskFromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$ClearanceTaskListResponseToJson(
        ClearanceTaskListResponse instance) =>
    <String, dynamic>{
      'tasks': instance.tasks.map((e) => _$ClearanceTaskToJson(e)).toList(),
    };

ClearanceTaskDetailResponse _$ClearanceTaskDetailResponseFromJson(
        Map<String, dynamic> json) =>
    ClearanceTaskDetailResponse(
      task: _$ClearanceTaskFromJson(json['task'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$ClearanceTaskDetailResponseToJson(
        ClearanceTaskDetailResponse instance) =>
    <String, dynamic>{
      'task': _$ClearanceTaskToJson(instance.task),
    };

UpdateClearanceTaskRequest _$UpdateClearanceTaskRequestFromJson(
        Map<String, dynamic> json) =>
    UpdateClearanceTaskRequest(
      newState: json['newState'] as String,
      blockageReason:
          _$BlockageReasonFromJson(json['blockageReason'] as String?),
      blockageNotes: json['blockageNotes'] as String?,
    );

Map<String, dynamic> _$UpdateClearanceTaskRequestToJson(
        UpdateClearanceTaskRequest instance) =>
    <String, dynamic>{
      'newState': instance.newState,
      'blockageReason': _$BlockageReasonToJson(instance.blockageReason),
      'blockageNotes': instance.blockageNotes,
    };

UpdateClearanceTaskResponse _$UpdateClearanceTaskResponseFromJson(
        Map<String, dynamic> json) =>
    UpdateClearanceTaskResponse(
      task: _$ClearanceTaskFromJson(json['task'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$UpdateClearanceTaskResponseToJson(
        UpdateClearanceTaskResponse instance) =>
    <String, dynamic>{
      'task': _$ClearanceTaskToJson(instance.task),
    };

JunctionListResponse _$JunctionListResponseFromJson(
        Map<String, dynamic> json) =>
    JunctionListResponse(
      junctions: (json['junctions'] as List<dynamic>)
          .map((e) => _$TrafficJunctionFromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$JunctionListResponseToJson(
        JunctionListResponse instance) =>
    <String, dynamic>{
      'junctions': instance.junctions.map((e) => _$TrafficJunctionToJson(e)).toList(),
    };

RouteSegmentSummary _$RouteSegmentSummaryFromJson(Map<String, dynamic> json) =>
    RouteSegmentSummary(
      id: json['id'] as String,
      sequenceNumber: (json['sequenceNumber'] as num).toInt(),
      routePhase: json['routePhase'] as String,
      clearanceState: json['clearanceState'] as String,
      assignmentMethod:
          _$AssignmentMethodFromJson(json['assignmentMethod'] as String?),
      junction: json['junction'] == null
          ? null
          : _$TrafficJunctionFromJson(json['junction'] as Map<String, dynamic>),
      roadSegmentName: json['roadSegmentName'] as String?,
      approachDirection: json['approachDirection'] as String?,
      assignedOfficerName: json['assignedOfficer'] == null
          ? null
          : (json['assignedOfficer'] as Map<String, dynamic>)['name'] as String?,
      ambulanceEtaMinutes: (json['ambulanceEtaMinutes'] as num?)?.toInt(),
      clearedAt: json['clearedAt'] as String?,
      passedAt: json['passedAt'] as String?,
    );

Map<String, dynamic> _$RouteSegmentSummaryToJson(RouteSegmentSummary instance) =>
    <String, dynamic>{
      'id': instance.id,
      'sequenceNumber': instance.sequenceNumber,
      'routePhase': instance.routePhase,
      'clearanceState': instance.clearanceState,
      'assignmentMethod': _$AssignmentMethodToJson(instance.assignmentMethod),
      'junction': instance.junction == null
          ? null
          : _$TrafficJunctionToJson(instance.junction!),
      'roadSegmentName': instance.roadSegmentName,
      'approachDirection': instance.approachDirection,
      'assignedOfficerName': instance.assignedOfficerName,
      'ambulanceEtaMinutes': instance.ambulanceEtaMinutes,
      'clearedAt': instance.clearedAt,
      'passedAt': instance.passedAt,
    };

Corridor _$CorridorFromJson(Map<String, dynamic> json) => Corridor(
      id: json['id'] as String,
      emergencyId: json['emergencyId'] as String,
      currentRoutePhase: json['currentRoutePhase'] as String,
      corridorStatus: json['corridorStatus'] as String,
      routeChangeReason: json['routeChangeReason'] as String?,
      previousCorridorId: json['previousCorridorId'] as String?,
      segments: (json['segments'] as List<dynamic>)
          .map((e) => _$RouteSegmentSummaryFromJson(e as Map<String, dynamic>))
          .toList(),
      createdAt: json['createdAt'] as String,
      updatedAt: json['updatedAt'] as String,
      completedAt: json['completedAt'] as String?,
    );

Map<String, dynamic> _$CorridorToJson(Corridor instance) => <String, dynamic>{
      'id': instance.id,
      'emergencyId': instance.emergencyId,
      'currentRoutePhase': instance.currentRoutePhase,
      'corridorStatus': instance.corridorStatus,
      'routeChangeReason': instance.routeChangeReason,
      'previousCorridorId': instance.previousCorridorId,
      'segments': instance.segments
          .map((e) => _$RouteSegmentSummaryToJson(e))
          .toList(),
      'createdAt': instance.createdAt,
      'updatedAt': instance.updatedAt,
      'completedAt': instance.completedAt,
    };

CorridorResponse _$CorridorResponseFromJson(Map<String, dynamic> json) =>
    CorridorResponse(
      corridor: _$CorridorFromJson(json['corridor'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$CorridorResponseToJson(CorridorResponse instance) =>
    <String, dynamic>{
      'corridor': _$CorridorToJson(instance.corridor),
    };

OperatorCorridorStatus _$OperatorCorridorStatusFromJson(
        Map<String, dynamic> json) =>
    OperatorCorridorStatus(
      corridorStatus: json['corridorStatus'] as String?,
      activePhase: json['activePhase'] as String?,
      segments: (json['segments'] as List<dynamic>?)
              ?.map((e) => _$RouteSegmentSummaryFromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      nextSegment: json['nextSegment'] == null
          ? null
          : _$RouteSegmentSummaryFromJson(
              json['nextSegment'] as Map<String, dynamic>),
      blockedSegments: (json['blockedSegments'] as List<dynamic>?)
              ?.map((e) => _$RouteSegmentSummaryFromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );

Map<String, dynamic> _$OperatorCorridorStatusToJson(
        OperatorCorridorStatus instance) =>
    <String, dynamic>{
      'corridorStatus': instance.corridorStatus,
      'activePhase': instance.activePhase,
      'segments':
          instance.segments.map((e) => _$RouteSegmentSummaryToJson(e)).toList(),
      'nextSegment': instance.nextSegment == null
          ? null
          : _$RouteSegmentSummaryToJson(instance.nextSegment!),
      'blockedSegments':
          instance.blockedSegments.map((e) => _$RouteSegmentSummaryToJson(e)).toList(),
    };
