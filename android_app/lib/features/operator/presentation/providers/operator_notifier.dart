import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/features/operator/presentation/providers/operator_providers.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';

enum OperatorFlowState {
  idle,
  loading,
  loaded,
  accepting,
  updatingTrip,
  error,
}

class OperatorState {
  final OperatorFlowState flowState;
  final OperatorAssignment? currentAssignment;
  final List<OperatorAssignment> assignments;
  final String? error;
  final bool isRefreshing;

  const OperatorState({
    this.flowState = OperatorFlowState.idle,
    this.currentAssignment,
    this.assignments = const [],
    this.error,
    this.isRefreshing = false,
  });

  OperatorState copyWith({
    OperatorFlowState? flowState,
    OperatorAssignment? currentAssignment,
    List<OperatorAssignment>? assignments,
    String? error,
    bool? isRefreshing,
    bool clearError = false,
    bool clearAssignment = false,
  }) {
    return OperatorState(
      flowState: flowState ?? this.flowState,
      currentAssignment: clearAssignment ? null : (currentAssignment ?? this.currentAssignment),
      assignments: assignments ?? this.assignments,
      error: clearError ? null : (error ?? this.error),
      isRefreshing: isRefreshing ?? this.isRefreshing,
    );
  }

  bool get hasAssignment => currentAssignment != null;
  bool get isLoading => flowState == OperatorFlowState.loading || flowState == OperatorFlowState.accepting || flowState == OperatorFlowState.updatingTrip;
  bool get isAccepting => flowState == OperatorFlowState.accepting;
  bool get isUpdatingTrip => flowState == OperatorFlowState.updatingTrip;
}

class OperatorNotifier extends StateNotifier<OperatorState> {
  final GetOperatorAssignmentUseCase _getOperatorAssignmentUseCase;
  final GetOperatorAssignmentsUseCase _getOperatorAssignmentsUseCase;
  final AcceptAssignmentUseCase _acceptAssignmentUseCase;
  final UpdateTripStateUseCase _updateTripStateUseCase;

  OperatorNotifier(
    this._getOperatorAssignmentUseCase,
    this._getOperatorAssignmentsUseCase,
    this._acceptAssignmentUseCase,
    this._updateTripStateUseCase,
  ) : super(const OperatorState());

  Future<void> loadAssignment({bool isRefresh = false}) async {
    if (isRefresh) {
      state = state.copyWith(isRefreshing: true, clearError: true);
    } else {
      state = state.copyWith(flowState: OperatorFlowState.loading, clearError: true);
    }

    try {
      final response = await _getOperatorAssignmentUseCase();

      state = state.copyWith(
        flowState: OperatorFlowState.loaded,
        currentAssignment: response.assignment,
        isRefreshing: false,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        isRefreshing: false,
        error: e.message,
        clearAssignment: true,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        isRefreshing: false,
        error: AppErrors.unknown,
        clearAssignment: true,
      );
    }
  }

  Future<void> loadAssignments() async {
    state = state.copyWith(flowState: OperatorFlowState.loading, clearError: true);

    try {
      final response = await _getOperatorAssignmentsUseCase();

      state = state.copyWith(
        flowState: OperatorFlowState.loaded,
        assignments: response.assignments,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: AppErrors.unknown,
      );
    }
  }

  Future<void> acceptAssignment(String assignmentId) async {
    state = state.copyWith(flowState: OperatorFlowState.accepting, clearError: true);

    try {
      final response = await _acceptAssignmentUseCase(assignmentId);

      state = state.copyWith(
        flowState: OperatorFlowState.loaded,
        currentAssignment: response.assignment,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: e.message,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: AppErrors.unknown,
      );
      rethrow;
    }
  }

  Future<void> updateTripState(String assignmentId, TripState newState, {String? notes}) async {
    state = state.copyWith(flowState: OperatorFlowState.updatingTrip, clearError: true);

    try {
      final request = UpdateTripStateRequest(newState: newState, notes: notes);
      final response = await _updateTripStateUseCase(assignmentId, request);

      state = state.copyWith(
        flowState: OperatorFlowState.loaded,
        currentAssignment: response.assignment,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: e.message,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        flowState: OperatorFlowState.error,
        error: AppErrors.unknown,
      );
      rethrow;
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void reset() {
    state = const OperatorState();
  }
}

final operatorNotifierProvider = StateNotifierProvider<OperatorNotifier, OperatorState>((ref) {
  return OperatorNotifier(
    ref.watch(getOperatorAssignmentUseCaseProvider),
    ref.watch(getOperatorAssignmentsUseCaseProvider),
    ref.watch(acceptAssignmentUseCaseProvider),
    ref.watch(updateTripStateUseCaseProvider),
  );
});