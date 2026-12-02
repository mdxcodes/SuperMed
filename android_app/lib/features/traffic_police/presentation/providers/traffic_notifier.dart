import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/features/realtime/domain/realtime_event_applier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/traffic/usecases/traffic_usecases.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_providers.dart';

enum TrafficFlowState { idle, loading, loaded, submitting, error }

class TrafficTasksState {
  final TrafficFlowState flowState;
  final List<ClearanceTask> tasks;
  final String? error;
  final bool isRefreshing;
  final DateTime? lastUpdatedAt;

  const TrafficTasksState({
    this.flowState = TrafficFlowState.idle,
    this.tasks = const [],
    this.error,
    this.isRefreshing = false,
    this.lastUpdatedAt,
  });

  TrafficTasksState copyWith({
    TrafficFlowState? flowState,
    List<ClearanceTask>? tasks,
    String? error,
    bool? isRefreshing,
    DateTime? lastUpdatedAt,
    bool clearError = false,
  }) {
    return TrafficTasksState(
      flowState: flowState ?? this.flowState,
      tasks: tasks ?? this.tasks,
      error: clearError ? null : (error ?? this.error),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }

  bool get isLoading => flowState == TrafficFlowState.loading;
  bool get hasLoaded => flowState == TrafficFlowState.loaded;
  bool get isEmpty => tasks.isEmpty;

  /// Active tasks are those still actionable by the officer.
  List<ClearanceTask> get activeTasks =>
      tasks.where((t) => t.taskStatus.isActive || t.taskStatus.isBlocked).toList();

  List<ClearanceTask> get blockedTasks =>
      tasks.where((t) => t.taskStatus.isBlocked).toList();
}

class TrafficTasksNotifier extends StateNotifier<TrafficTasksState> {
  final GetTrafficTasksUseCase _getTasks;
  final UpdateClearanceTaskUseCase _updateTask;

  /// Guards against overlapping requests so rapid taps cannot double-submit.
  bool _busy = false;

  /// Event IDs already applied, so duplicate deliveries are ignored.
  final Set<String> _appliedEventIds = <String>{};

  /// Optional stream of realtime events. Injected so unit tests can drive the
  /// notifier deterministically without a socket.
  final Stream<RealtimeEvent>? _eventStream;

  StreamSubscription<RealtimeEvent>? _eventSub;

  TrafficTasksNotifier(
    this._getTasks,
    this._updateTask, [
    this._eventStream,
  ]) : super(const TrafficTasksState()) {
    if (_eventStream != null) {
      _eventSub = _eventStream.listen(_onRealtimeEvent);
    }
  }

  bool get isBusy => _busy;

  void _onRealtimeEvent(RealtimeEvent event) {
    // 3. Deduplicate on the stable event id.
    if (!_appliedEventIds.add(event.eventId)) return;

    // 4/5. Update local state, or invalidate and refetch when the payload only
    // names entities. Never blindly append.
    final outcome = ClearanceEventApplier.apply(
      event,
      state.tasks,
      (updated) => state = state.copyWith(tasks: updated, clearError: true),
    );

    if (outcome.terminal) {
      state = state.copyWith(
        tasks: const [],
        flowState: TrafficFlowState.loaded,
        clearError: true,
      );
      return;
    }

    if (outcome.refetch) {
      // Reconcile with the authoritative result rather than guessing.
      // ignore: unawaited_futures
      loadTasks(isRefresh: true);
    }
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }

  Future<void> loadTasks({bool isRefresh = false}) async {
    if (_busy) return;
    _busy = true;

    try {
      if (isRefresh) {
        state = state.copyWith(isRefreshing: true, clearError: true);
      } else {
        state = state.copyWith(flowState: TrafficFlowState.loading, clearError: true);
      }

      final response = await _getTasks();

      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        tasks: response.tasks,
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.error,
        isRefreshing: false,
        error: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.error,
        isRefreshing: false,
        error: AppErrors.unknown,
      );
    } finally {
      _busy = false;
    }
  }

  /// Alias for loadTasks for backward compatibility.
  Future<void> load({bool isRefresh = false}) => loadTasks(isRefresh: isRefresh);

  /// Refreshes tasks from the web socket event.
  ///
  /// Re-fetches the latest tasks from the backend, using the realtime event
  /// to reconcile state. This is called when a realtime event indicates
  /// that the task list may have changed.
  void refreshFromWebSocket(RealtimeEvent event) {
    // Handle the realtime event via the event applier, which may trigger a refetch
    final outcome = ClearanceEventApplier.apply(
      event,
      state.tasks,
      (updated) => state = state.copyWith(tasks: updated, clearError: true),
    );

    if (outcome.refetch) {
      // ignore: unawaited_futures
      loadTasks(isRefresh: true);
    }
  }

  /// Prepare a route segment (mark as preparing for clearance)
  Future<ClearanceTask> prepareSegment(String segmentId) async {
    if (_busy) {
      throw EmergencyException.validation('An action is already in progress');
    }
    _busy = true;

    state = state.copyWith(
      flowState: TrafficFlowState.submitting,
      clearError: true,
    );

    try {
      final updatedTask = await _updateTask.prepareSegment(segmentId);

      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        tasks: state.tasks.map((t) => t.id == updatedTask.id ? updatedTask : t).toList(),
        lastUpdatedAt: DateTime.now(),
        clearError: true,
      );

      return updatedTask;
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: e.message,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: AppErrors.unknown,
      );
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Clear a route segment (mark as cleared)
  Future<ClearanceTask> clearSegment(String segmentId) async {
    if (_busy) {
      throw EmergencyException.validation('An action is already in progress');
    }
    _busy = true;

    state = state.copyWith(
      flowState: TrafficFlowState.submitting,
      clearError: true,
    );

    try {
      final updatedTask = await _updateTask.clearSegment(segmentId);

      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        tasks: state.tasks.map((t) => t.id == updatedTask.id ? updatedTask : t).toList(),
        lastUpdatedAt: DateTime.now(),
        clearError: true,
      );

      return updatedTask;
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: e.message,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: AppErrors.unknown,
      );
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Block a route segment (mark as blocked with reason and notes)
  Future<ClearanceTask> blockSegment(
    String segmentId, {
    String? reason,
    String? notes,
  }) async {
    if (_busy) {
      throw EmergencyException.validation('An action is already in progress');
    }
    _busy = true;

    state = state.copyWith(
      flowState: TrafficFlowState.submitting,
      clearError: true,
    );

    try {
      final updatedTask = await _updateTask.blockSegment(segmentId, reason: reason, notes: notes);

      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        tasks: state.tasks.map((t) => t.id == updatedTask.id ? updatedTask : t).toList(),
        lastUpdatedAt: DateTime.now(),
        clearError: true,
      );

      return updatedTask;
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: e.message,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        flowState: TrafficFlowState.loaded,
        error: AppErrors.unknown,
      );
      rethrow;
    } finally {
      _busy = false;
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void reset() {
    state = const TrafficTasksState();
  }
}

final trafficTasksNotifierProvider =
    StateNotifierProvider<TrafficTasksNotifier, TrafficTasksState>((ref) {
  return TrafficTasksNotifier(
    ref.watch(getTrafficTasksUseCaseProvider),
    ref.watch(updateClearanceTaskUseCaseProvider),
    ref.watch(realtimeRawEventStreamProvider),
  );
});

enum TaskDetailFlowState { idle, loading, loaded, submitting, error }

class TrafficTaskDetailState {
  final TaskDetailFlowState flowState;
  final ClearanceTask? task;
  final String? error;
  final bool isSubmitting;

  const TrafficTaskDetailState({
    this.flowState = TaskDetailFlowState.idle,
    this.task,
    this.error,
    this.isSubmitting = false,
  });

  TrafficTaskDetailState copyWith({
    TaskDetailFlowState? flowState,
    ClearanceTask? task,
    String? error,
    bool? isSubmitting,
    bool clearError = false,
    bool clearTask = false,
  }) {
    return TrafficTaskDetailState(
      flowState: flowState ?? this.flowState,
      task: clearTask ? null : (task ?? this.task),
      error: clearError ? null : (error ?? this.error),
      isSubmitting: isSubmitting ?? this.isSubmitting,
    );
  }

  bool get isLoading => flowState == TaskDetailFlowState.loading;
  bool get isSubmittingAny => isSubmitting;
}

class TrafficTaskDetailNotifier
    extends StateNotifier<TrafficTaskDetailState> {
  final GetTrafficTaskDetailUseCase _getDetail;
  final UpdateClearanceTaskUseCase _updateTask;

  bool _busy = false;

  TrafficTaskDetailNotifier(this._getDetail, this._updateTask)
      : super(const TrafficTaskDetailState());

  Future<void> load(String taskId) async {
    if (_busy) return;
    _busy = true;
    state = state.copyWith(flowState: TaskDetailFlowState.loading, clearError: true);

    try {
      final response = await _getDetail(taskId);
      state = state.copyWith(
        flowState: TaskDetailFlowState.loaded,
        task: response.task,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: TaskDetailFlowState.error,
        error: e.message,
        clearTask: true,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: TaskDetailFlowState.error,
        error: AppErrors.unknown,
        clearTask: true,
      );
    } finally {
      _busy = false;
    }
  }

  /// Submits an action and replaces the task only with the server-confirmed state.
  Future<ClearanceTask> submitAction(
    String taskId,
    UpdateClearanceTaskRequest request,
  ) async {
    if (_busy) {
      throw EmergencyException.validation('An action is already in progress');
    }
    _busy = true;
    state = state.copyWith(isSubmitting: true, clearError: true);

    try {
      ClearanceTask updatedTask;
      switch (request.newState) {
        case 'PREPARING':
          updatedTask = await _updateTask.prepareSegment(taskId);
          break;
        case 'CLEARED':
          updatedTask = await _updateTask.clearSegment(taskId);
          break;
        case 'BLOCKED':
          updatedTask = await _updateTask.blockSegment(
            taskId,
            reason: request.blockageReason?.value,
            notes: request.blockageNotes,
          );
          break;
        default:
          throw EmergencyException.validation('Unknown task action: ${request.newState}');
      }
      state = state.copyWith(
        flowState: TaskDetailFlowState.loaded,
        task: updatedTask,
        isSubmitting: false,
        clearError: true,
      );
      return updatedTask;
    } on EmergencyException catch (e) {
      state = state.copyWith(isSubmitting: false, error: e.message);
      rethrow;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: AppErrors.unknown);
      rethrow;
    } finally {
      _busy = false;
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

/// Family provider keyed by task id so each detail screen has its own state.
final trafficTaskDetailNotifierProvider = StateNotifierProvider.family<
    TrafficTaskDetailNotifier, TrafficTaskDetailState, String>((ref, taskId) {
  return TrafficTaskDetailNotifier(
    ref.watch(getTrafficTaskDetailUseCaseProvider),
    ref.watch(updateClearanceTaskUseCaseProvider),
  );
});

enum CorridorFlowState { idle, loading, loaded, error }

class OperatorCorridorState {
  final CorridorFlowState flowState;
  final OperatorCorridorStatus? status;
  final String? error;
  final bool isRefreshing;
  final DateTime? lastUpdatedAt;

  const OperatorCorridorState({
    this.flowState = CorridorFlowState.idle,
    this.status,
    this.error,
    this.isRefreshing = false,
    this.lastUpdatedAt,
  });

  OperatorCorridorState copyWith({
    CorridorFlowState? flowState,
    OperatorCorridorStatus? status,
    String? error,
    bool? isRefreshing,
    DateTime? lastUpdatedAt,
    bool clearError = false,
    bool clearStatus = false,
  }) {
    return OperatorCorridorState(
      flowState: flowState ?? this.flowState,
      status: clearStatus ? null : (status ?? this.status),
      error: clearError ? null : (error ?? this.error),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }

  bool get isLoading => flowState == CorridorFlowState.loading;
}

class OperatorCorridorNotifier extends StateNotifier<OperatorCorridorState> {
  final GetOperatorCorridorStatusUseCase _getStatus;

  bool _busy = false;

  /// Event IDs already applied, so duplicate deliveries are ignored.
  final Set<String> _appliedEventIds = <String>{};

  /// Optional realtime stream, injected for deterministic tests.
  final Stream<RealtimeEvent>? _eventStream;
  StreamSubscription<RealtimeEvent>? _eventSub;

  /// Set once the corridor is terminal, so no further refreshes are issued.
  bool _terminal = false;

  OperatorCorridorNotifier(this._getStatus, [this._eventStream])
      : super(const OperatorCorridorState()) {
    if (_eventStream != null) {
      _eventSub = _eventStream.listen(_onRealtimeEvent);
    }
  }

  bool get isTerminal => _terminal;

  void _terminalReached() {
    _terminal = true;
    _eventSub?.cancel();
    _eventSub = null;
  }

  void _onRealtimeEvent(RealtimeEvent event) {
    if (!_appliedEventIds.add(event.eventId)) return;

    // A completed or cancelled corridor stops all further activity for this trip.
    if (isTerminalCorridorEvent(event)) {
      _terminalReached();
      state = state.copyWith(
        flowState: CorridorFlowState.loaded,
        clearError: true,
      );
      return;
    }

    if (_terminal) return;

    // State-changing events carry the authoritative segment state; everything
    // else invalidates the panel so it refetches and stays consistent.
    if (applyCorridorEvent(event)) {
      // ignore: unawaited_futures
      load(isRefresh: true);
    }
  }

  Future<void> load({bool isRefresh = false}) async {
    if (_busy) return;
    _busy = true;

    try {
      if (isRefresh) {
        state = state.copyWith(isRefreshing: true, clearError: true);
      } else {
        state = state.copyWith(flowState: CorridorFlowState.loading, clearError: true);
      }

      final status = await _getStatus();

      // Stop polling once the corridor reaches a terminal state.
      if (status.corridorStatus == 'COMPLETED' ||
          status.corridorStatus == 'CANCELLED' ||
          status.corridorStatus == 'REPLACED') {
        _terminalReached();
      }

      state = state.copyWith(
        flowState: CorridorFlowState.loaded,
        status: status,
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: CorridorFlowState.error,
        isRefreshing: false,
        error: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: CorridorFlowState.error,
        isRefreshing: false,
        error: AppErrors.unknown,
      );
    } finally {
      _busy = false;
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  @override
  void dispose() {
    _terminal = true;
    _eventSub?.cancel();
    _terminal = false;
    super.dispose();
  }
}

final operatorCorridorNotifierProvider =
    StateNotifierProvider<OperatorCorridorNotifier, OperatorCorridorState>(
        (ref) {
  return OperatorCorridorNotifier(
    ref.watch(getOperatorCorridorStatusUseCaseProvider),
    ref.watch(realtimeRawEventStreamProvider),
  );
});
