import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';

/// Outcome of applying one realtime event to local state.
///
/// `refetch` means the payload did not carry authoritative state (it only named
/// entities), so the caller must pull from the backend. Absent `refetch` the
/// local state is now consistent with the server.
class ApplyOutcome {
  final bool refetch;
  final bool terminal;

  const ApplyOutcome({this.refetch = false, this.terminal = false});
}

const _refetch = ApplyOutcome(refetch: true);
const _handled = ApplyOutcome();
const _terminalHandled = ApplyOutcome(terminal: true);

/// Applies a realtime event to a clearance task list.
///
/// This is the single place the "validate → deduplicate → update or invalidate →
/// fetch authoritative details" sequence is implemented.
class ClearanceEventApplier {
  /// Applies `event` to the given task list, returning the new list.
  ///
  /// * State-changing events (JUNCTION_*, SEGMENT_BLOCKED, BLOCKAGE_RESOLVED)
  ///   carry authoritative state and update in place.
  /// * Assignment events change who owns a task, so the list is invalidated.
  /// * Corridor events are only terminal for the listed emergency.
  static ApplyOutcome apply(
    RealtimeEvent event,
    List<ClearanceTask> tasks,
    void Function(List<ClearanceTask> updated) emit,
  ) {
    final payload = event.payload;
    final taskId = payload.clearanceTaskId;

    if (event.eventType.isStateChanging) {
      if (taskId == null) return _refetch;

      final index = tasks.indexWhere((t) => t.id == taskId);
      if (index == -1) return _refetch;

      final existing = tasks[index];
      final nextStatus = payload.taskStatus != null
          ? _statusFromWire(payload.taskStatus!)
          : existing.taskStatus;

      final updated = List<ClearanceTask>.of(tasks);
      updated[index] = existing.copyWith(
        taskStatus: nextStatus,
        // A cleared segment is only reported as passed once the backend says so.
        isUnassigned: false,
      );
      emit(updated);
      return _handled;
    }

    if (event.eventType == RealtimeEventType.corridorCompleted ||
        event.eventType == RealtimeEventType.corridorCancelled ||
        event.eventType == RealtimeEventType.emergencyCompleted ||
        event.eventType == RealtimeEventType.emergencyCancelled) {
      return _terminalHandled;
    }

    if (event.eventType == RealtimeEventType.taskRemainsUnassigned ||
        event.eventType == RealtimeEventType.assignmentReevaluationCompleted ||
        event.eventType == RealtimeEventType.officerLocationAccepted) {
      // No task entity to patch: invalidate so counts and status are rebuilt.
      return _refetch;
    }

    if (event.eventType == RealtimeEventType.clearanceTaskCreated ||
        event.eventType == RealtimeEventType.clearanceTaskAssigned ||
        event.eventType == RealtimeEventType.clearanceTaskReassigned ||
        event.eventType == RealtimeEventType.clearanceTaskCancelled) {
      // A new/reassigned task is not in the local list, so the list must be
      // refetched rather than blindly appended.
      return _refetch;
    }

    // Corridor phase activation and anything unrecognised: refetch.
    return _refetch;
  }

  /// Applies an event to a single open task detail view.
  static ApplyOutcome applyDetail(
    RealtimeEvent event,
    ClearanceTask current,
    void Function(ClearanceTask updated) emit,
  ) {
    if (!event.eventType.isStateChanging) return _refetch;
    if (event.payload.clearanceTaskId != current.id) return _handled;

    final nextStatus = event.payload.taskStatus != null
        ? _statusFromWire(event.payload.taskStatus!)
        : current.taskStatus;

    emit(current.copyWith(taskStatus: nextStatus));
    return _handled;
  }

  static ClearanceTaskStatus _statusFromWire(String value) =>
      trafficStatusFromWire(value);
}

/// Mirrors the backend `formatClearanceTaskResponse` status vocabulary.
ClearanceTaskStatus trafficStatusFromWire(String value) {
  switch (value.toUpperCase()) {
    case 'PENDING':
      return ClearanceTaskStatus.pending;
    case 'PREPARING':
      return ClearanceTaskStatus.preparing;
    case 'CLEARED':
      return ClearanceTaskStatus.cleared;
    case 'BLOCKED':
      return ClearanceTaskStatus.blocked;
    case 'CANCELLED':
      return ClearanceTaskStatus.cancelled;
    case 'EXPIRED':
      return ClearanceTaskStatus.expired;
    default:
      return ClearanceTaskStatus.pending;
  }
}

/// Applies a corridor/clearance event to the operator's corridor panel.
///
/// Returns `true` when the panel must refetch authoritative state so the
/// next-segment display keeps agreeing with the backend.
bool applyCorridorEvent(RealtimeEvent event) {
  // State-changing payloads carry the authoritative segment state.
  if (event.eventType.isStateChanging) return false;

  // Corridor completion is terminal: the panel stops looking for updates.
  if (isTerminalCorridorEvent(event)) return false;

  return true;
}

/// Terminal events mean no further corridor updates are relevant.
bool isTerminalCorridorEvent(RealtimeEvent event) =>
    event.eventType == RealtimeEventType.corridorCompleted ||
    event.eventType == RealtimeEventType.corridorCancelled ||
    event.eventType == RealtimeEventType.emergencyCompleted ||
    event.eventType == RealtimeEventType.emergencyCancelled;

/// Emergency-scoped events a patient may act on.
bool isPatientStatusEvent(RealtimeEvent event) => switch (event.eventType) {
      RealtimeEventType.emergencyCreated ||
      RealtimeEventType.emergencyPriorityChanged ||
      RealtimeEventType.emergencyAmbulanceAssigned ||
      RealtimeEventType.emergencyOperatorAccepted ||
      RealtimeEventType.emergencyTripStateChanged ||
      RealtimeEventType.emergencyCompleted ||
      RealtimeEventType.emergencyCancelled =>
        true,
      _ => false
    };
