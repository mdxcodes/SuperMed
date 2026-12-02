import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/domain/traffic/usecases/traffic_usecases.dart';
import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_providers.dart';

enum OfficerSelfUiFlowState { idle, loading, loaded, submitting, error }

enum DutyLocationPermissionPhase { unknown, checking, prompt, granted, denied, deniedForever }

class OfficerSelfUiState {
  final OfficerSelfUiFlowState flowState;
  /// The officer's own state as returned by the backend.
  final OfficerSelfState? officer;
  final String? error;
  final bool isSubmittingLocation;
  final DutyLocationPermissionPhase permissionPhase;
  final DateTime? lastSuccessfulUpdate;

  const OfficerSelfUiState({
    this.flowState = OfficerSelfUiFlowState.idle,
    this.officer,
    this.error,
    this.isSubmittingLocation = false,
    this.permissionPhase = DutyLocationPermissionPhase.unknown,
    this.lastSuccessfulUpdate,
  });

  OfficerSelfUiState copyWith({
    OfficerSelfUiFlowState? flowState,
    Object? officer = _sentinel,
    String? error,
    bool? isSubmittingLocation,
    DutyLocationPermissionPhase? permissionPhase,
    DateTime? lastSuccessfulUpdate,
    bool clearError = false,
  }) {
    return OfficerSelfUiState(
      flowState: flowState ?? this.flowState,
      officer: officer is _Sentinel ? this.officer : officer as OfficerSelfState?,
      error: clearError ? null : (error ?? this.error),
      isSubmittingLocation: isSubmittingLocation ?? this.isSubmittingLocation,
      permissionPhase: permissionPhase ?? this.permissionPhase,
      lastSuccessfulUpdate: lastSuccessfulUpdate ?? this.lastSuccessfulUpdate,
    );
  }

  bool get isLoading => flowState == OfficerSelfUiFlowState.idle || flowState == OfficerSelfUiFlowState.loading;

  OfficerSelfState? get self => officer;
}

class _Sentinel {
  const _Sentinel();
}

const _sentinel = _Sentinel();

/// Manages the authenticated officer's duty status and reported location.
///
/// Location is only requested on demand (on duty / explicit refresh). There is
/// no background tracking and no continuous upload.
class OfficerSelfNotifier extends StateNotifier<OfficerSelfUiState> {
  final GetOfficerSelfUseCase _getMe;
  final UpdateOfficerLocationUseCase _updateLocation;
  final UpdateDutyStatusUseCase _updateDutyStatus;
  final LocationService _locationService;

  bool _busy = false;

  OfficerSelfNotifier(
    this._getMe,
    this._updateLocation,
    this._updateDutyStatus,
    this._locationService,
  ) : super(const OfficerSelfUiState());

  /// Throttle window so a reconnect loop cannot cause repeated GPS usage.
  static const _reconnectRefreshThrottle = Duration(seconds: 45);
  DateTime? _lastReconnectRefreshAt;

  /// Called by the realtime layer after a reconnect.
  ///
  /// Only refreshes: it never silently marks an officer ON_DUTY, so an officer
  /// who chose to go off duty keeps that decision.
  Future<void> handleReconnectLocationRefresh() async {
    final last = _lastReconnectRefreshAt;
    final now = DateTime.now();
    if (last != null && now.difference(last) < _reconnectRefreshThrottle) {
      return;
    }
    _lastReconnectRefreshAt = now;

    final current = state.officer;
    if (current != null && !current.isOnDuty) {
      // Off duty: refresh state only, do not request a location fix.
      await load();
      return;
    }

    await reportLocation(setOnDuty: false);
  }

  Future<void> load() async {
    if (_busy) return;
    _busy = true;
    state = state.copyWith(
      flowState: OfficerSelfUiFlowState.loading,
      clearError: true,
    );

    try {
      final response = await _getMe();
      state = state.copyWith(
        flowState: OfficerSelfUiFlowState.loaded,
        officer: response.officer,
        lastSuccessfulUpdate: response.officer.lastUpdateAt,
        clearError: true,
      );
    } on EmergencyException catch (e) {
      state = state.copyWith(
        flowState: OfficerSelfUiFlowState.error,
        error: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        flowState: OfficerSelfUiFlowState.error,
        error: AppErrors.unknown,
      );
    } finally {
      _busy = false;
    }
  }

  /// Reports the officer's current location and, optionally, duty status.
  ///
  /// Returns the human-readable failure message when the flow could not be
  /// completed, or null on success. Callers can surface [LocationFailureReason]
  /// through the returned message; the raw service result stays in this state.
  Future<String?> reportLocation({required bool setOnDuty}) async {
    if (state.isSubmittingLocation) {
      return 'A location update is already in progress.';
    }

    state = state.copyWith(isSubmittingLocation: true, clearError: true);

    // Check permission state first so the UI can explain the limitation.
    state = state.copyWith(
      permissionPhase: DutyLocationPermissionPhase.checking,
    );
    final permission = await _locationService.checkPermission();

    if (!permission.isGranted) {
      state = state.copyWith(permissionPhase: DutyLocationPermissionPhase.prompt);
      final requested = await _locationService.requestPermission();

      if (!requested.isGranted) {
        state = state.copyWith(
          isSubmittingLocation: false,
          permissionPhase: requested == LocationPermissionStatus.deniedForever
              ? DutyLocationPermissionPhase.deniedForever
              : DutyLocationPermissionPhase.denied,
          error: requested == LocationPermissionStatus.deniedForever
              ? 'Location permission is permanently denied. Enable it in system settings.'
              : 'Location permission denied. Grant it to report your duty location.',
        );
        return state.error;
      }
    }

    state = state.copyWith(permissionPhase: DutyLocationPermissionPhase.granted);

    final result = await _locationService.getCurrentLocation();

    if (result is LocationFailure) {
      state = state.copyWith(
        isSubmittingLocation: false,
        error: result.message,
        permissionPhase: result.reason == LocationFailureReason.permissionDeniedForever
            ? DutyLocationPermissionPhase.deniedForever
            : result.reason == LocationFailureReason.permissionDenied
                ? DutyLocationPermissionPhase.denied
                : state.permissionPhase,
      );
      return result.message;
    }

    final fix = (result as LocationSuccess).fix;

    try {
      final response = await _updateLocation(UpdateOfficerLocationRequest(
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracyM: fix.accuracyM,
        dutyStatus: setOnDuty ? 'ON_DUTY' : null,
      ));

      final serverState = OfficerSelfState(
        dutyStatus: response.dutyStatus,
        dutyStatusUpdatedAt: null,
        badgeNumber: state.officer?.badgeNumber,
        department: state.officer?.department,
        isActive: state.officer?.isActive ?? true,
        lastLatitude: response.latitude,
        lastLongitude: response.longitude,
        locationAccuracyM: response.accuracyM,
        locationUpdatedAt: response.updatedAt,
        hasBaseLocation: state.officer?.hasBaseLocation ?? false,
        locationState: 'FRESH',
      );

      final updatedAt = response.updatedAt == null
          ? DateTime.now()
          : DateTime.tryParse(response.updatedAt!) ?? DateTime.now();

      state = state.copyWith(
        flowState: OfficerSelfUiFlowState.loaded,
        officer: serverState,
        isSubmittingLocation: false,
        lastSuccessfulUpdate: updatedAt,
        clearError: true,
      );
      return null;
    } on EmergencyException catch (e) {
      state = state.copyWith(isSubmittingLocation: false, error: e.message);
      return e.message;
    } catch (e) {
      state = state.copyWith(
        isSubmittingLocation: false,
        error: AppErrors.unknown,
      );
      return AppErrors.unknown;
    }
  }

  Future<String?> setDutyStatus(String dutyStatus) async {
    if (state.isSubmittingLocation) {
      return 'An update is already in progress.';
    }

    try {
      final response = await _updateDutyStatus(
        UpdateDutyStatusRequest(dutyStatus: dutyStatus),
      );

      final current = state.officer;
      state = state.copyWith(
        officer: OfficerSelfState(
          dutyStatus: response.dutyStatus,
          dutyStatusUpdatedAt: response.dutyStatusUpdatedAt,
          badgeNumber: current?.badgeNumber,
          department: current?.department,
          isActive: current?.isActive ?? true,
          lastLatitude: current?.lastLatitude,
          lastLongitude: current?.lastLongitude,
          locationAccuracyM: current?.locationAccuracyM,
          locationUpdatedAt: current?.locationUpdatedAt,
          hasBaseLocation: current?.hasBaseLocation ?? false,
          locationState: current?.locationState ?? 'NONE',
        ),
        clearError: true,
      );
      return null;
    } on EmergencyException catch (e) {
      state = state.copyWith(error: e.message);
      return e.message;
    } catch (e) {
      state = state.copyWith(error: AppErrors.unknown);
      return AppErrors.unknown;
    }
  }

  Future<void> checkPermission() async {
    final permission = await _locationService.checkPermission();
    state = state.copyWith(
      permissionPhase: permission.isGranted
          ? DutyLocationPermissionPhase.granted
          : permission == LocationPermissionStatus.deniedForever
              ? DutyLocationPermissionPhase.deniedForever
              : DutyLocationPermissionPhase.denied,
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

/// Platform location service. Overridable so tests can inject deterministic
/// fixes without a real GPS sensor or permission prompt.
final locationServiceProvider = Provider<LocationService>((ref) {
  return const LocationService();
});

final officerSelfNotifierProvider =
    StateNotifierProvider<OfficerSelfNotifier, OfficerSelfUiState>((ref) {
  return OfficerSelfNotifier(
    ref.watch(getOfficerSelfUseCaseProvider),
    ref.watch(updateOfficerLocationUseCaseProvider),
    ref.watch(updateDutyStatusUseCaseProvider),
    ref.watch(locationServiceProvider),
  );
});
