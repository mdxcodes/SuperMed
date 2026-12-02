// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'realtime_event.dart';

RealtimeEventPayload _$RealtimeEventPayloadFromJson(Map<String, dynamic> json) =>
    RealtimeEventPayload(
      emergencyId: json['emergencyId'] as String?,
      officerId: json['officerId'] as String?,
      operatorId: json['operatorId'] as String?,
      clearanceTaskId: json['clearanceTaskId'] as String?,
      routeSegmentId: json['routeSegmentId'] as String?,
      corridorId: json['corridorId'] as String?,
      junctionId: json['junctionId'] as String?,
      junctionName: json['junctionName'] as String?,
      taskStatus: json['taskStatus'] as String?,
      clearanceState: json['clearanceState'] as String?,
      assignmentMethod: json['assignmentMethod'] as String?,
      previousState: json['previousState'] as String?,
      newState: json['newState'] as String?,
      routePhase: json['routePhase'] as String?,
      segmentCount: (json['segmentCount'] as num?)?.toInt(),
      emergencyStatus: json['emergencyStatus'] as String?,
      dutyStatus: json['dutyStatus'] as String?,
      tripState: json['tripState'] as String?,
      priority: json['priority'] as String?,
      blockageReason: json['blockageReason'] as String?,
      blockageReasonLabel: json['blockageReasonLabel'] as String?,
      unassignedCount: (json['unassignedCount'] as num?)?.toInt(),
      assignedCount: (json['assignedCount'] as num?)?.toInt(),
      sequenceNumber: (json['sequenceNumber'] as num?)?.toInt(),
      noCandidateReason: json['noCandidateReason'] as String?,
      previousOfficerId: json['previousOfficerId'] as String?,
      accuracyM: (json['accuracyM'] as num?)?.toDouble(),
      ambulanceId: json['ambulanceId'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      locationUpdatedAt: json['locationUpdatedAt'] as String?,
      freshness: json['freshness'] as String?,
      requiresRefetch: json['requiresRefetch'] as bool?,
    );

Map<String, dynamic> _$RealtimeEventPayloadToJson(
        RealtimeEventPayload instance) =>
    <String, dynamic>{
      'emergencyId': instance.emergencyId,
      'officerId': instance.officerId,
      'operatorId': instance.operatorId,
      'clearanceTaskId': instance.clearanceTaskId,
      'routeSegmentId': instance.routeSegmentId,
      'corridorId': instance.corridorId,
      'junctionId': instance.junctionId,
      'junctionName': instance.junctionName,
      'taskStatus': instance.taskStatus,
      'clearanceState': instance.clearanceState,
      'assignmentMethod': instance.assignmentMethod,
      'previousState': instance.previousState,
      'newState': instance.newState,
      'routePhase': instance.routePhase,
      'segmentCount': instance.segmentCount,
      'emergencyStatus': instance.emergencyStatus,
      'dutyStatus': instance.dutyStatus,
      'tripState': instance.tripState,
      'priority': instance.priority,
      'blockageReason': instance.blockageReason,
      'blockageReasonLabel': instance.blockageReasonLabel,
      'unassignedCount': instance.unassignedCount,
      'assignedCount': instance.assignedCount,
      'sequenceNumber': instance.sequenceNumber,
      'noCandidateReason': instance.noCandidateReason,
      'previousOfficerId': instance.previousOfficerId,
      'accuracyM': instance.accuracyM,
      if (instance.ambulanceId != null) 'ambulanceId': instance.ambulanceId,
      if (instance.latitude != null) 'latitude': instance.latitude,
      if (instance.longitude != null) 'longitude': instance.longitude,
      if (instance.locationUpdatedAt != null) 'locationUpdatedAt': instance.locationUpdatedAt,
      if (instance.freshness != null) 'freshness': instance.freshness,
      'requiresRefetch': instance.requiresRefetch,
    };

RealtimeEvent _$RealtimeEventFromJson(Map<String, dynamic> json) => RealtimeEvent(
      eventId: json['eventId'] as String,
      eventType: realtimeEventTypeFromWireName(json['eventType'] as String?) ??
          RealtimeEventType.emergencyTripStateChanged,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      occurredAt: json['occurredAt'] as String,
      seq: (json['seq'] as num).toInt(),
      payload: RealtimeEventPayload.fromJson(
          (json['payload'] as Map<String, dynamic>?) ?? const {}),
    );

Map<String, dynamic> _$RealtimeEventToJson(RealtimeEvent instance) =>
    <String, dynamic>{
      'eventId': instance.eventId,
      'eventType': instance.eventType.wireName,
      'schemaVersion': instance.schemaVersion,
      'occurredAt': instance.occurredAt,
      'seq': instance.seq,
      'payload': instance.payload.toJson(),
    };
