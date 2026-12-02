import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/admin/data/datasources/admin_map_remote_data_source.dart';
import 'package:supermed/features/admin/data/models/map_models.dart';

/// Whether the realtime channel feeding the map is connected.
enum MapRealtimeLink { idle, connecting, connected, disconnected }

class AdminMapState {
  final MapSnapshot snapshot;
  final MapRealtimeLink link;

  /// Ambulance currently selected in the UI, if any.
  final String? selectedAmbulanceId;

  final bool isLoading;
  final String? errorMessage;

  /// Set while a resynchronisation is in flight, so the UI can show it rather
  /// than silently replacing the map contents.
  final bool isResyncing;

  /// Last time the map data changed, for the visible "updated" timestamp.
  final DateTime lastUpdatedAt;

  const AdminMapState({
    required this.snapshot,
    this.link = MapRealtimeLink.idle,
    this.selectedAmbulanceId,
    this.isLoading = false,
    this.errorMessage,
    this.isResyncing = false,
    required this.lastUpdatedAt,
  });

  AdminMapState copyWith({
    MapSnapshot? snapshot,
    MapRealtimeLink? link,
    String? selectedAmbulanceId,
    bool? isLoading,
    String? errorMessage,
    bool? isResyncing,
    DateTime? lastUpdatedAt,
    bool clearSelection = false,
    bool clearError = false,
  }) {
    return AdminMapState(
      snapshot: snapshot ?? this.snapshot,
      link: link ?? this.link,
      selectedAmbulanceId:
          clearSelection ? null : (selectedAmbulanceId ?? this.selectedAmbulanceId),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isResyncing: isResyncing ?? this.isResyncing,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }

  MapAmbulance? get selected {
    final id = selectedAmbulanceId;
    if (id == null) return null;
    for (final a in snapshot.ambulances) {
      if (a.ambulanceId == id) return a;
    }
    return null;
  }
}

/// Drives the operational map: REST snapshot for the initial view, realtime
/// events for live movement, and a REST resynchronisation on reconnect.
///
/// The notifier deliberately never invents a position: an event for an
/// ambulance it has never seen is ignored until a snapshot confirms it, so a
/// forged or stale event cannot place a marker that does not exist.
class AdminMapNotifier extends StateNotifier<AdminMapState> {
  final AdminMapRemoteDataSource _remote;

  /// Live event feed. Reused as-is: no second socket, no competing transport.
  final Stream<RealtimeEvent> _eventStream;

  StreamSubscription<RealtimeEvent>? _subscription;
  bool _disposed = false;

  AdminMapNotifier(this._remote, this._eventStream)
      : super(AdminMapState(
          snapshot: MapSnapshot(generatedAt: DateTime.now()),
          lastUpdatedAt: DateTime.now(),
        )) {
    _subscription = _eventStream.listen(_onEvent);
  }

  void _onEvent(RealtimeEvent event) {
    if (_disposed) return;
    if (event.eventType != RealtimeEventType.ambulanceLocationUpdated) return;

    final payload = event.payload;

    // The server's own receipt time and freshness classification are used
    // verbatim; nothing here is recomputed from the device clock.
    applyRealtimeLocation(<String, dynamic>{
      'ambulanceId': payload.ambulanceId,
      'latitude': payload.latitude,
      'longitude': payload.longitude,
      'accuracyM': payload.accuracyM,
      'locationUpdatedAt': payload.locationUpdatedAt,
      'freshness': payload.freshness,
    });
  }

  /// Loads the initial snapshot.
  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final snapshot = await _remote.getLocations();
      state = state.copyWith(
        snapshot: snapshot,
        isLoading: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _message(e),
      );
    }
  }

  /// Refreshes the snapshot, used for the pull-to-refresh gesture.
  Future<void> refresh() async {
    await load();
  }

  /// Re-fetches after a realtime reconnect so gaps are filled.
  ///
  /// Only the snapshot is replaced; the current selection is preserved.
  Future<void> resynchronize() async {
    state = state.copyWith(isResyncing: true, clearError: true);

    try {
      final snapshot = await _remote.getLocations();
      state = state.copyWith(
        snapshot: snapshot,
        isResyncing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(
        isResyncing: false,
        errorMessage: _message(e),
      );
    }
  }

  /// Applies one realtime AMBULANCE_LOCATION_UPDATED event.
  ///
  /// The authoritative record stays the one the server sent: the event's own
  /// server receipt time and freshness classification are used verbatim, never
  /// recomputed from the device clock.
  void applyRealtimeLocation(Map<String, dynamic> payload) {
    final ambulanceId = payload['ambulanceId'] as String?;
    if (ambulanceId == null) return;

    final existing = state.snapshot.ambulances;
    final index = existing.indexWhere((a) => a.ambulanceId == ambulanceId);

    // Unknown ambulance: an out-of-order or replayed event must not create a
    // marker. It is dropped until a snapshot confirms the vehicle.
    if (index < 0) return;

    final latitude = (payload['latitude'] as num?)?.toDouble();
    final longitude = (payload['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return;

    final current = existing[index];
    final freshness = payload['freshness'] as String? ?? current.freshness;
    final locationUpdatedAt = payload['locationUpdatedAt'] as String?;

    final updated = MapAmbulance(
      ambulanceId: current.ambulanceId,
      callSign: current.callSign,
      vehicleType: current.vehicleType,
      vehicleStatus: current.vehicleStatus,
      dispatchEligible: current.dispatchEligible,
      latitude: latitude,
      longitude: longitude,
      accuracyM: (payload['accuracyM'] as num?)?.toDouble() ?? current.accuracyM,
      locationUpdatedAt: locationUpdatedAt ?? current.locationUpdatedAt,
      deviceReportedAt: current.deviceReportedAt,
      freshness: freshness,
      // The server sends the age, so an out-of-order event cannot make the
      // position look fresher than the server believes it is.
      freshnessAgeSeconds:
          (payload['ageSeconds'] as num?)?.toInt() ?? current.freshnessAgeSeconds,
      freshnessReason: current.freshnessReason,
      trackingActive: current.trackingActive,
      activeTrip: current.activeTrip,
    );

    final next = [...existing];
    next[index] = updated;

    // Recounts so the header never disagrees with the markers on screen.
    state = state.copyWith(
      snapshot: MapSnapshot(
        state: MapLoadState.ready,
        ambulances: next,
        liveCount: next.where((a) => a.freshness == 'LIVE').length,
        staleCount: next.where((a) => a.freshness == 'STALE').length,
        unavailableCount:
            next.where((a) => a.freshness == 'UNAVAILABLE').length,
        totalCount: next.length,
        freshnessThresholdSeconds: state.snapshot.freshnessThresholdSeconds,
        generatedAt: DateTime.now(),
      ),
      lastUpdatedAt: DateTime.now(),
    );
  }

  void selectAmbulance(String? ambulanceId) {
    if (ambulanceId == null) {
      state = state.copyWith(clearSelection: true);
    } else {
      state = state.copyWith(selectedAmbulanceId: ambulanceId);
    }
  }

  void clearError() => state = state.copyWith(clearError: true);

  void setLink(MapRealtimeLink link) {
    if (state.link == link) return;
    state = state.copyWith(link: link);
  }

  String _message(Object e) {
    if (e is EmergencyException) return e.message;
    return AppErrors.serverError;
  }
}

final adminMapRemoteDataSourceProvider =
    Provider<AdminMapRemoteDataSource>((ref) {
  return AdminMapRemoteDataSource(ref.watch(apiClientProvider));
});

final adminMapNotifierProvider =
    StateNotifierProvider<AdminMapNotifier, AdminMapState>((ref) {
  final notifier = AdminMapNotifier(
    ref.watch(adminMapRemoteDataSourceProvider),
    ref.watch(realtimeRawEventStreamProvider),
  );

  // Reflect connection state so the map can warn honestly about staleness, and
  // resynchronise on reconnect rather than assuming the gap was replayed.
  ref.listen(realtimeConnectionStatusProvider, (previous, next) {
    if (next == RealtimeConnectionStatus.connected &&
        previous != RealtimeConnectionStatus.connected) {
      notifier.setLink(MapRealtimeLink.connected);
      notifier.resynchronize();
    } else if (next == RealtimeConnectionStatus.disconnected) {
      notifier.setLink(MapRealtimeLink.disconnected);
    } else if (next == RealtimeConnectionStatus.connected) {
      notifier.setLink(MapRealtimeLink.connected);
    }
  });

  return notifier;
});
