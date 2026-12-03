import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/provider/usecases/provider_usecases.dart';
import 'package:supermed/features/provider/presentation/providers/provider_providers.dart';

enum ProviderFlowState { idle, loading, loaded, submitting, error }

/// Holds the whole provider fleet workflow so a single notifier owns the state.
class ProviderState {
  final ProviderFlowState flowState;
  final List<Ambulance> ambulances;
  final Ambulance? selectedAmbulance;
  final List<AmbulanceInspection> inspections;
  final EligibilityReport? eligibility;
  final String? searchQuery;
  final AmbulanceStatus? statusFilter;
  final AmbulanceType? typeFilter;
  final String? error;
  final bool isSubmitting;
  final String? lastAction;

  const ProviderState({
    this.flowState = ProviderFlowState.idle,
    this.ambulances = const [],
    this.selectedAmbulance,
    this.inspections = const [],
    this.eligibility,
    this.searchQuery,
    this.statusFilter,
    this.typeFilter,
    this.error,
    this.isSubmitting = false,
    this.lastAction,
  });

  ProviderState copyWith({
    ProviderFlowState? flowState,
    List<Ambulance>? ambulances,
    Ambulance? selectedAmbulance,
    List<AmbulanceInspection>? inspections,
    EligibilityReport? eligibility,
    bool clearEligibility = false,
    String? searchQuery,
    AmbulanceStatus? statusFilter,
    AmbulanceType? typeFilter,
    String? error,
    bool? isSubmitting,
    String? lastAction,
    bool clearError = false,
    bool clearLastAction = false,
  }) {
    return ProviderState(
      flowState: flowState ?? this.flowState,
      ambulances: ambulances ?? this.ambulances,
      selectedAmbulance: selectedAmbulance ?? this.selectedAmbulance,
      inspections: inspections ?? this.inspections,
      eligibility: clearEligibility ? null : (eligibility ?? this.eligibility),
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: statusFilter ?? this.statusFilter,
      typeFilter: typeFilter ?? this.typeFilter,
      error: clearError ? null : (error ?? this.error),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      lastAction: clearLastAction ? null : (lastAction ?? this.lastAction),
    );
  }

  bool get isLoading => flowState == ProviderFlowState.loading;
  bool get hasLoaded => flowState == ProviderFlowState.loaded;
  bool get isEmpty => ambulances.isEmpty;

  int get eligibleCount => ambulances
      .where((a) => a.isDispatchEligible(DateTime.now()))
      .length;
}

class ProviderNotifier extends StateNotifier<ProviderState> {
  final ProviderUseCases _useCases;

  ProviderNotifier(this._useCases) : super(const ProviderState());

  /// Loads the provider's fleet applying the current filters.
  Future<void> loadFleet() async {
    state = state.copyWith(flowState: ProviderFlowState.loading, clearError: true);

    try {
      final ambulances = await _useCases.getAmbulances(
        status: state.statusFilter?.wireValue,
        type: state.typeFilter?.wireValue,
        search: state.searchQuery,
      );
      state = state.copyWith(
        flowState: ProviderFlowState.loaded,
        ambulances: ambulances,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: ProviderFlowState.error,
        error: _message(e),
      );
    }
  }

  /// Applies a filter and reloads. Every filter is a server-side constraint, so
  /// a search never shows another provider's vehicle.
  Future<void> applyFilters({
    String? searchQuery,
    AmbulanceStatus? statusFilter,
    AmbulanceType? typeFilter,
    bool clearStatus = false,
    bool clearType = false,
  }) async {
    state = state.copyWith(
      searchQuery: searchQuery ?? state.searchQuery,
      statusFilter: clearStatus ? null : (statusFilter ?? state.statusFilter),
      typeFilter: clearType ? null : (typeFilter ?? state.typeFilter),
    );
    await loadFleet();
  }

  Future<void> clearFilters() async {
    state = state.copyWith(
      searchQuery: null,
      statusFilter: null,
      typeFilter: null,
    );
    await loadFleet();
  }

  Future<void> setSearch(String query) => applyFilters(searchQuery: query);

  /// Opens one ambulance and loads its inspection history and eligibility.
  Future<void> openAmbulance(String ambulanceId) async {
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearEligibility: true,
      inspections: const [],
    );

    try {
      final ambulance = await _useCases.getAmbulance(ambulanceId);
      final inspections = await _useCases.getInspections(ambulanceId);
      final eligibility = await _useCases.getEligibility(ambulanceId);
      state = state.copyWith(
        isSubmitting: false,
        selectedAmbulance: ambulance,
        inspections: inspections,
        eligibility: eligibility,
      );
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
    }
  }

  Future<Ambulance?> createAmbulance({
    required String callSign,
    required AmbulanceType type,
    List<String> capabilities = const [],
    String? providerName,
    AmbulanceStatus status = AmbulanceStatus.available,
    double? currentLat,
    double? currentLng,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      final created = await _useCases.createAmbulance(
        callSign: callSign,
        type: type,
        capabilities: capabilities,
        providerName: providerName,
        status: status,
        currentLat: currentLat,
        currentLng: currentLng,
      );
      state = state.copyWith(
        isSubmitting: false,
        lastAction: 'registered',
      );
      // Refresh the list so the new vehicle is visible without a manual reload.
      await loadFleet();
      return created;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return null;
    }
  }

  Future<Ambulance?> updateAmbulance({
    required String ambulanceId,
    String? callSign,
    AmbulanceType? type,
    List<String>? capabilities,
    AmbulanceStatus? status,
    String? providerName,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      final updated = await _useCases.updateAmbulance(
        ambulanceId: ambulanceId,
        callSign: callSign,
        type: type,
        capabilities: capabilities,
        status: status,
        providerName: providerName,
      );
      state = state.copyWith(
        isSubmitting: false,
        selectedAmbulance: updated,
        lastAction: 'updated',
      );
      await loadFleet();
      return updated;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return null;
    }
  }

  Future<bool> deactivateAmbulance(String ambulanceId) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      await _useCases.deactivateAmbulance(ambulanceId);
      state = state.copyWith(isSubmitting: false, lastAction: 'deactivated');
      await loadFleet();
      return true;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return false;
    }
  }

  // --- Equipment ---

  Future<Equipment?> addEquipment({
    required String ambulanceId,
    required String name,
    required EquipmentCategory category,
    int quantity = 1,
    bool isMandatory = false,
    bool isFunctional = true,
    DateTime? expiryDate,
    String? notes,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      final equipment = await _useCases.addEquipment(
        ambulanceId: ambulanceId,
        name: name,
        category: category,
        quantity: quantity,
        isMandatory: isMandatory,
        isFunctional: isFunctional,
        expiryDate: expiryDate,
        notes: notes,
      );
      state = state.copyWith(isSubmitting: false, lastAction: 'equipment-added');
      await openAmbulance(ambulanceId);
      return equipment;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return null;
    }
  }

  Future<Equipment?> updateEquipment({
    required String equipmentId,
    required String ambulanceId,
    String? name,
    EquipmentCategory? category,
    int? quantity,
    bool? isMandatory,
    bool? isFunctional,
    DateTime? expiryDate,
    String? notes,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      final equipment = await _useCases.updateEquipment(
        equipmentId: equipmentId,
        name: name,
        category: category,
        quantity: quantity,
        isMandatory: isMandatory,
        isFunctional: isFunctional,
        expiryDate: expiryDate,
        notes: notes,
      );
      state = state.copyWith(isSubmitting: false, lastAction: 'equipment-updated');
      await openAmbulance(ambulanceId);
      return equipment;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return null;
    }
  }

  Future<bool> removeEquipment({
    required String equipmentId,
    required String ambulanceId,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      await _useCases.removeEquipment(equipmentId);
      state = state.copyWith(isSubmitting: false, lastAction: 'equipment-removed');
      await openAmbulance(ambulanceId);
      return true;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return false;
    }
  }

  // --- Operator assignment ---

  Future<bool> assignOperator({
    required String ambulanceId,
    required String operatorId,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      await _useCases.assignOperator(
        ambulanceId: ambulanceId,
        operatorId: operatorId,
      );
      state = state.copyWith(isSubmitting: false, lastAction: 'operator-assigned');
      await openAmbulance(ambulanceId);
      return true;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return false;
    }
  }

  Future<bool> removeOperatorFromAmbulance(String ambulanceId) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      await _useCases.removeOperator(ambulanceId);
      state = state.copyWith(isSubmitting: false, lastAction: 'operator-removed');
      await openAmbulance(ambulanceId);
      return true;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return false;
    }
  }

  // --- Inspection ---

  Future<AmbulanceInspection?> submitInspection({
    required String ambulanceId,
    required InspectionOutcome outcome,
    required Map<String, bool> checklistItems,
    Map<String, bool>? mandatoryEquipmentChecks,
    Map<String, bool>? documentChecks,
    List<String> failedItems = const [],
    String? notes,
    DateTime? validUntil,
  }) async {
    state = state.copyWith(isSubmitting: true, error: null);

    try {
      final inspection = await _useCases.createInspection(
        ambulanceId: ambulanceId,
        outcome: outcome,
        checklistItems: checklistItems,
        mandatoryEquipmentChecks: mandatoryEquipmentChecks,
        documentChecks: documentChecks,
        failedItems: failedItems,
        notes: notes,
        validUntil: validUntil,
      );
      state = state.copyWith(isSubmitting: false, lastAction: 'inspected');
      await openAmbulance(ambulanceId);
      await refreshEligibility(ambulanceId);
      return inspection;
    } catch (e) {
      state = state.copyWith(isSubmitting: false, error: _message(e));
      return null;
    }
  }

  /// Refreshes the server-reported dispatch eligibility for the open ambulance.
  Future<void> refreshEligibility(String ambulanceId) async {
    try {
      final eligibility = await _useCases.getEligibility(ambulanceId);
      state = state.copyWith(eligibility: eligibility);
    } catch (e) {
      // A failed eligibility read must not invalidate the inspection the user
      // just recorded, so this only surfaces as a non-blocking error.
      state = state.copyWith(error: _message(e));
    }
  }

  void consumeLastAction() {
    state = state.copyWith(clearLastAction: true);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Surfaces the server's own message where it provides one, so a rejected
  /// write explains itself (e.g. "Call sign already in use") instead of only
  /// showing a generic failure.
  String _message(Object e) {
    if (e is EmergencyException) return e.message;
    return AppErrors.unknown;
  }
}

final providerNotifierProvider =
    StateNotifierProvider<ProviderNotifier, ProviderState>((ref) {
  final useCases = ref.watch(providerUseCasesProvider);
  return ProviderNotifier(useCases);
});
