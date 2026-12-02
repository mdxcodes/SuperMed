import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/admin/usecases/admin_usecases.dart';
import 'package:supermed/features/admin/presentation/providers/admin_providers.dart';

enum AdminFlowState { idle, loading, loaded, submitting, error }

/// Snackbar-style confirmation for the last completed action, so a screen can
/// show one message instead of guessing from state changes.
class AdminActionFeedback {
  final String message;
  final bool success;

  const AdminActionFeedback({required this.message, required this.success});
}

class AdminState {
  final AdminFlowState flowState;

  /// Overview / command-center data.
  final AdminOverview? overview;

  /// Emergency operations.
  final List<AdminEmergency> emergencies;
  final AdminEmergency? selectedEmergency;

  /// Fleet and providers.
  final List<AdminAmbulance> fleet;
  final List<AdminProviderSummary> providers;

  /// Staff management.
  final List<AdminUser> users;

  /// Audit trail.
  final List<AdminAuditEntry> auditLogs;

  /// Filters.
  final String? statusFilter;
  final String? priorityFilter;
  final String? searchQuery;
  final String? userRoleFilter;

  final String? error;
  final bool isSubmitting;
  final AdminActionFeedback? feedback;

  const AdminState({
    this.flowState = AdminFlowState.idle,
    this.overview,
    this.emergencies = const [],
    this.selectedEmergency,
    this.fleet = const [],
    this.providers = const [],
    this.users = const [],
    this.auditLogs = const [],
    this.statusFilter,
    this.priorityFilter,
    this.searchQuery,
    this.userRoleFilter,
    this.error,
    this.isSubmitting = false,
    this.feedback,
  });

  AdminState copyWith({
    AdminFlowState? flowState,
    AdminOverview? overview,
    List<AdminEmergency>? emergencies,
    AdminEmergency? selectedEmergency,
    List<AdminAmbulance>? fleet,
    List<AdminProviderSummary>? providers,
    List<AdminUser>? users,
    List<AdminAuditEntry>? auditLogs,
    String? statusFilter,
    String? priorityFilter,
    String? searchQuery,
    String? userRoleFilter,
    String? error,
    bool? isSubmitting,
    AdminActionFeedback? feedback,
    bool clearError = false,
    bool clearFeedback = false,
    bool clearSelectedEmergency = false,
    bool clearStatusFilter = false,
    bool clearPriorityFilter = false,
  }) {
    return AdminState(
      flowState: flowState ?? this.flowState,
      overview: overview ?? this.overview,
      emergencies: emergencies ?? this.emergencies,
      selectedEmergency:
          clearSelectedEmergency ? null : (selectedEmergency ?? this.selectedEmergency),
      fleet: fleet ?? this.fleet,
      providers: providers ?? this.providers,
      users: users ?? this.users,
      auditLogs: auditLogs ?? this.auditLogs,
      statusFilter: clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
      priorityFilter:
          clearPriorityFilter ? null : (priorityFilter ?? this.priorityFilter),
      searchQuery: searchQuery ?? this.searchQuery,
      userRoleFilter: userRoleFilter ?? this.userRoleFilter,
      error: clearError ? null : (error ?? this.error),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      feedback: clearFeedback ? null : (feedback ?? this.feedback),
    );
  }

  bool get isLoading => flowState == AdminFlowState.loading;
  bool get hasOverview => overview != null;
  int get activeEmergencies => emergencies.where((e) => e.isActive).length;
}

class AdminNotifier extends StateNotifier<AdminState> {
  final AdminUseCases _useCases;

  AdminNotifier(this._useCases) : super(const AdminState());

  // --- Overview ---

  /// Loads the command-center summary plus the fleet and provider lists, so the
  /// overview screen renders from one call.
  Future<void> loadOverview() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final overview = await _useCases.getOverview();
      state = state.copyWith(
        flowState: AdminFlowState.loaded,
        overview: overview,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: AdminFlowState.error,
        error: _message(e),
      );
    }
  }

  // --- Emergency operations ---

  Future<void> loadEmergencies() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final emergencies = await _useCases.getEmergencies(
        status: state.statusFilter,
        priority: state.priorityFilter,
        search: state.searchQuery,
      );
      state = state.copyWith(
        flowState: AdminFlowState.loaded,
        emergencies: emergencies,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: AdminFlowState.error,
        error: _message(e),
      );
    }
  }

  Future<void> openEmergency(String emergencyId) async {
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearSelectedEmergency: true,
    );

    try {
      final emergency = await _useCases.getEmergency(emergencyId);
      state = state.copyWith(isSubmitting: false, selectedEmergency: emergency);
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
    }
  }

  Future<void> applyEmergencyFilters({
    String? statusFilter,
    String? priorityFilter,
    String? searchQuery,
    bool clearStatus = false,
    bool clearPriority = false,
  }) async {
    state = state.copyWith(
      statusFilter: clearStatus ? null : (statusFilter ?? state.statusFilter),
      priorityFilter: clearPriority ? null : (priorityFilter ?? state.priorityFilter),
      searchQuery: searchQuery ?? state.searchQuery,
    );
    await loadEmergencies();
  }

  Future<void> clearEmergencyFilters() async {
    state = state.copyWith(
      clearStatusFilter: true,
      clearPriorityFilter: true,
      searchQuery: null,
    );
    await loadEmergencies();
  }

  /// Administrative cancellation. Requires a reason; the backend records the
  /// override in the audit trail and still enforces the emergency state machine.
  Future<bool> cancelEmergency(String emergencyId, String reason) async {
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);

    try {
      await _useCases.cancelEmergency(emergencyId, reason);
      state = state.copyWith(
        isSubmitting: false,
        feedback: const AdminActionFeedback(
          message: 'Emergency cancelled and recorded in the audit trail',
          success: true,
        ),
      );
      await openEmergency(emergencyId);
      return true;
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        error: _message(e),
        feedback: AdminActionFeedback(message: _message(e), success: false),
      );
      return false;
    }
  }

  // --- Fleet and providers ---

  Future<void> loadFleet() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final fleet = await _useCases.getFleet();
      state = state.copyWith(flowState: AdminFlowState.loaded, fleet: fleet);
    } catch (e) {
      state = state.copyWith(flowState: AdminFlowState.error, error: _message(e));
    }
  }

  Future<void> loadProviders() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final providers = await _useCases.getProviders();
      state = state.copyWith(flowState: AdminFlowState.loaded, providers: providers);
    } catch (e) {
      state = state.copyWith(flowState: AdminFlowState.error, error: _message(e));
    }
  }

  // --- Staff management ---

  Future<void> loadUsers() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final users = await _useCases.getUsers(role: state.userRoleFilter);
      state = state.copyWith(flowState: AdminFlowState.loaded, users: users);
    } catch (e) {
      state = state.copyWith(flowState: AdminFlowState.error, error: _message(e));
    }
  }

  /// Creates a staff account. The role picker in the UI is already restricted to
  /// admin-assignable roles; the backend enforces the same rule independently.
  Future<AdminUser?> createStaff({
    required String email,
    required String password,
    required String name,
    required StaffRole role,
    String? phone,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);

    try {
      final user = await _useCases.createUser(
        email: email,
        password: password,
        name: name,
        role: role,
        phone: phone,
      );
      state = state.copyWith(
        isSubmitting: false,
        feedback: AdminActionFeedback(
          message: '${role.label} account created for $email',
          success: true,
        ),
      );
      await loadUsers();
      return user;
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        error: _message(e),
        feedback: AdminActionFeedback(message: _message(e), success: false),
      );
      return null;
    }
  }

  Future<AdminUser?> updateStaff({
    required String userId,
    StaffRole? role,
    bool? isActive,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);

    try {
      final user = await _useCases.updateUser(
        userId: userId,
        role: role,
        isActive: isActive,
      );
      state = state.copyWith(
        isSubmitting: false,
        feedback: const AdminActionFeedback(
          message: 'Account updated and recorded in the audit trail',
          success: true,
        ),
      );
      await loadUsers();
      return user;
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        error: _message(e),
        feedback: AdminActionFeedback(message: _message(e), success: false),
      );
      return null;
    }
  }

  void applyUserRoleFilter(String? role) async {
    state = state.copyWith(userRoleFilter: role);
    await loadUsers();
  }

  // --- Audit trail ---

  Future<void> loadAuditLogs() async {
    state = state.copyWith(flowState: AdminFlowState.loading, clearError: true);

    try {
      final logs = await _useCases.getAuditLogs();
      state = state.copyWith(flowState: AdminFlowState.loaded, auditLogs: logs);
    } catch (e) {
      state = state.copyWith(flowState: AdminFlowState.error, error: _message(e));
    }
  }

  // --- Shared ---

  void clearError() => state = state.copyWith(clearError: true);
  void clearFeedback() => state = state.copyWith(clearFeedback: true);

  /// Surfaces the server's message where there is one, so a rejected action
  /// explains itself ("last active administrator") rather than showing only a
  /// generic failure.
  String _message(Object e) {
    if (e is EmergencyException) return e.message;
    return AppErrors.unknown;
  }
}

final adminNotifierProvider =
    StateNotifierProvider<AdminNotifier, AdminState>((ref) {
  return AdminNotifier(ref.watch(adminUseCasesProvider));
});