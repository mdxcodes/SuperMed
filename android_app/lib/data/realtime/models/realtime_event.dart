import 'package:json_annotation/json_annotation.dart';

part 'realtime_event.g.dart';

/// Mirrors `backend/src/realtime/eventCatalog.ts`.
///
/// Payloads intentionally carry identifiers plus only the fields a client needs
/// to decide whether to refetch authoritative state. Patient medical detail is
/// never included in traffic-scoped events.
enum RealtimeEventType {
  emergencyCreated,
  emergencyPriorityChanged,
  emergencyAmbulanceAssigned,
  emergencyOperatorAccepted,
  emergencyTripStateChanged,
  emergencyCompleted,
  emergencyCancelled,
  clearanceTaskCreated,
  clearanceTaskAssigned,
  clearanceTaskReassigned,
  clearanceTaskCancelled,
  clearanceTaskStateChanged,
  junctionPreparing,
  junctionCleared,
  junctionPassed,
  segmentBlocked,
  blockageResolved,
  corridorPhaseActivated,
  corridorCompleted,
  corridorCancelled,
  officerLocationAccepted,
  /// ADMIN-scoped live ambulance position.
  ambulanceLocationUpdated,
  assignmentReevaluationCompleted,
  taskRemainsUnassigned;

  /// Wire name, kept in sync with the backend catalog.
  String get wireName {
    switch (this) {
      case RealtimeEventType.emergencyCreated:
        return 'EMERGENCY_CREATED';
      case RealtimeEventType.emergencyPriorityChanged:
        return 'EMERGENCY_PRIORITY_CHANGED';
      case RealtimeEventType.emergencyAmbulanceAssigned:
        return 'EMERGENCY_AMBULANCE_ASSIGNED';
      case RealtimeEventType.emergencyOperatorAccepted:
        return 'EMERGENCY_OPERATOR_ACCEPTED';
      case RealtimeEventType.emergencyTripStateChanged:
        return 'EMERGENCY_TRIP_STATE_CHANGED';
      case RealtimeEventType.emergencyCompleted:
        return 'EMERGENCY_COMPLETED';
      case RealtimeEventType.emergencyCancelled:
        return 'EMERGENCY_CANCELLED';
      case RealtimeEventType.clearanceTaskCreated:
        return 'CLEARANCE_TASK_CREATED';
      case RealtimeEventType.clearanceTaskAssigned:
        return 'CLEARANCE_TASK_ASSIGNED';
      case RealtimeEventType.clearanceTaskReassigned:
        return 'CLEARANCE_TASK_REASSIGNED';
      case RealtimeEventType.clearanceTaskCancelled:
        return 'CLEARANCE_TASK_CANCELLED';
      case RealtimeEventType.clearanceTaskStateChanged:
        return 'CLEARANCE_TASK_STATE_CHANGED';
      case RealtimeEventType.junctionPreparing:
        return 'JUNCTION_PREPARING';
      case RealtimeEventType.junctionCleared:
        return 'JUNCTION_CLEARED';
      case RealtimeEventType.junctionPassed:
        return 'JUNCTION_PASSED';
      case RealtimeEventType.segmentBlocked:
        return 'SEGMENT_BLOCKED';
      case RealtimeEventType.blockageResolved:
        return 'BLOCKAGE_RESOLVED';
      case RealtimeEventType.corridorPhaseActivated:
        return 'CORRIDOR_PHASE_ACTIVATED';
      case RealtimeEventType.corridorCompleted:
        return 'CORRIDOR_COMPLETED';
      case RealtimeEventType.corridorCancelled:
        return 'CORRIDOR_CANCELLED';
      case RealtimeEventType.officerLocationAccepted:
        return 'OFFICER_LOCATION_ACCEPTED';
      case RealtimeEventType.ambulanceLocationUpdated:
        return 'AMBULANCE_LOCATION_UPDATED';
      case RealtimeEventType.assignmentReevaluationCompleted:
        return 'ASSIGNMENT_REEVALUATION_COMPLETED';
      case RealtimeEventType.taskRemainsUnassigned:
        return 'TASK_REMAINS_UNASSIGNED';
    }
  }

  /// True when the segment/clearance state named by the payload is authoritative
  /// and the UI may apply it without refetching.
  bool get isStateChanging =>
      this == RealtimeEventType.junctionPreparing ||
      this == RealtimeEventType.junctionCleared ||
      this == RealtimeEventType.junctionPassed ||
      this == RealtimeEventType.segmentBlocked ||
      this == RealtimeEventType.blockageResolved;
}

RealtimeEventType? realtimeEventTypeFromWireName(String? name) {
  for (final value in RealtimeEventType.values) {
    if (value.wireName == name) return value;
  }
  return null;
}

@JsonSerializable()
class RealtimeEventPayload {
  final String? emergencyId;
  final String? officerId;
  final String? operatorId;
  final String? clearanceTaskId;
  final String? routeSegmentId;
  final String? corridorId;
  final String? junctionId;
  final String? junctionName;
  final String? taskStatus;
  final String? clearanceState;
  final String? assignmentMethod;
  final String? previousState;
  final String? newState;
  final String? routePhase;
  final int? segmentCount;
  final String? emergencyStatus;
  final String? dutyStatus;
  final String? tripState;
  final String? priority;
  final String? blockageReason;
  final String? blockageReasonLabel;
  final int? unassignedCount;
  final int? assignedCount;
  final int? sequenceNumber;
  final String? noCandidateReason;
  final String? previousOfficerId;
  final double? accuracyM;
  /// ADMIN-scoped live ambulance position, only present on
  /// AMBULANCE_LOCATION_UPDATED events.
  final String? ambulanceId;
  final double? latitude;
  final double? longitude;
  final String? locationUpdatedAt;
  final String? freshness;
  final bool? requiresRefetch;

  const RealtimeEventPayload({
    this.emergencyId,
    this.officerId,
    this.operatorId,
    this.clearanceTaskId,
    this.routeSegmentId,
    this.corridorId,
    this.junctionId,
    this.junctionName,
    this.taskStatus,
    this.clearanceState,
    this.assignmentMethod,
    this.previousState,
    this.newState,
    this.routePhase,
    this.segmentCount,
    this.emergencyStatus,
    this.dutyStatus,
    this.tripState,
    this.priority,
    this.blockageReason,
    this.blockageReasonLabel,
    this.unassignedCount,
    this.assignedCount,
    this.sequenceNumber,
    this.noCandidateReason,
    this.previousOfficerId,
    this.accuracyM,
    this.ambulanceId,
    this.latitude,
    this.longitude,
    this.locationUpdatedAt,
    this.freshness,
    this.requiresRefetch,
  });

  factory RealtimeEventPayload.fromJson(Map<String, dynamic> json) =>
      _$RealtimeEventPayloadFromJson(json);

  Map<String, dynamic> toJson() => _$RealtimeEventPayloadToJson(this);
}

/// The typed envelope. `eventId` is stable and used for deduplication, `seq` is
/// the monotonic cursor for gap-free replay.
@JsonSerializable()
class RealtimeEvent {
  final String eventId;
  final RealtimeEventType eventType;
  final int schemaVersion;
  final String occurredAt;
  final int seq;
  final RealtimeEventPayload payload;

  const RealtimeEvent({
    required this.eventId,
    required this.eventType,
    required this.schemaVersion,
    required this.occurredAt,
    required this.seq,
    required this.payload,
  });

  factory RealtimeEvent.fromJson(Map<String, dynamic> json) {
    final type = realtimeEventTypeFromWireName(json['eventType'] as String?);
    return RealtimeEvent(
      eventId: json['eventId'] as String,
      eventType: type ?? RealtimeEventType.emergencyTripStateChanged,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      occurredAt: json['occurredAt'] as String,
      seq: (json['seq'] as num).toInt(),
      payload: RealtimeEventPayload.fromJson(
          (json['payload'] as Map<String, dynamic>?) ?? const {})
    );
  }

  Map<String, dynamic> toJson() => _$RealtimeEventToJson(this);
}

/// Connection lifecycle exposed to the UI.
/// Connection lifecycle exposed to the UI.
///
/// The set is intentionally explicit so every phase of a mobile connection has
/// a distinct state: backgrounding, reconnecting, and the resync that must
/// always follow a reconnect are all separately observable.
enum RealtimeConnectionStatus {
  /// No socket; the client is idle or has been suspended by the lifecycle.
  disconnected,

  /// Opening the socket.
  connecting,

  /// Socket open, JWT sent, awaiting `AUTH_OK`.
  authenticating,

  /// Authenticated and subscribed; live event delivery is possible.
  connected,

  /// Socket lost, backoff timer running.
  reconnecting,

  /// Reconnected; authoritative state is being pulled from REST.
  resynchronizing,

  /// Authentication was rejected repeatedly; user action is required.
  failed
}

extension RealtimeConnectionStatusX on RealtimeConnectionStatus {
  bool get isLive => this == RealtimeConnectionStatus.connected;

  /// True whenever the stream is not live, so anything on screen may be behind
  /// the authoritative state. Callers combine this with `lastSeq` to decide
  /// whether a stale hint is meaningful at all.
  bool get isStale => this != RealtimeConnectionStatus.connected;

  /// True while a handshake or resync is in progress.
  bool get isBusy =>
      this == RealtimeConnectionStatus.connecting ||
      this == RealtimeConnectionStatus.authenticating ||
      this == RealtimeConnectionStatus.resynchronizing;

  bool get isTerminal => this == RealtimeConnectionStatus.failed;
}
