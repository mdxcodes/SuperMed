import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/data/realtime/realtime_client.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

/// Owns the app-wide realtime session and drives reconnect-triggered location
/// refresh for Traffic Police.
///
/// Lifecycle:
///   * connect lazily using the stored access token (never a URL parameter)
///   * derive the delivery scope on the client only as a hint; the server
///     authorizes from the token itself
///   * on reconnect: resubscribe from the persisted cursor and resynchronize
///     authoritative state, rather than assuming missed events are replayed
///   * teardown on logout
/// Transport provider. Overridden in tests with a fake so no socket is opened.
final realtimeTransportProvider = Provider<RealtimeTransport>((ref) {
  return RealtimeClient();
});

class RealtimeNotifier extends StateNotifier<RealtimeSessionState> {
  final Ref _ref;
  final RealtimeTransport _transport;

  StreamSubscription<RealtimeEvent>? _eventSub;
  StreamSubscription<RealtimeConnectionStatus>? _statusSub;

  /// Invoked after a successful (re)connection + resubscribe. Screens use it to
  /// pull authoritative state.
  void Function()? onResync;

  /// Invoked after reconnect when a fresh foreground location may be submitted.
  /// Only the Traffic Police layer registers this.
  Future<void> Function()? onRequestLocationRefresh;

  DateTime? _lastLocationRefreshAttempt;
  static const _locationRefreshThrottle = Duration(seconds: 45);

  RealtimeNotifier(this._ref, this._transport)
      : super(const RealtimeSessionState()) {
    _eventSub = _transport.eventStream.listen(_onEvent, onError: (_) {});
    _statusSub = _transport.statusStream.listen(_onStatus, onError: (_) {});
  }

  RealtimeConnectionStatus get status => state.status;

  Future<void> connect() async {
    final token = await _ref.read(secureStorageProvider).getAccessToken();
    if (token == null || token.isEmpty) return;

    final role = await _ref.read(secureStorageProvider).getUserRole();

    await _transport.connect(
      token: token,
      scopes: _scopesForRole(role),
    );
  }

  /// Reconnects and resubscribes from the persisted cursor.
  Future<void> resync() async {
    final token = await _ref.read(secureStorageProvider).getAccessToken();
    if (token == null || token.isEmpty) return;

    final role = await _ref.read(secureStorageProvider).getUserRole();

    await _transport.disconnect();
    await _transport.connect(
      token: token,
      scopes: _scopesForRole(role),
    );
  }

  /// Terminates the socket and clears the persisted cursor/session.
  Future<void> logout() async {
    await _transport.logout();
    // Logout definitively ends any suspended session state.
    state = state.copyWith(suspended: false, resynchronizing: false);
    onResync = null;
    onRequestLocationRefresh = null;
  }

  /// Suspends the socket while preserving the cursor (used on backgrounding).
  Future<void> suspend() async {
    state = state.copyWith(suspended: true, clearError: true);
    await _transport.disconnect();
  }

  Future<void> disconnect() async => _transport.disconnect();

  /// Re-sends SUBSCRIBE so the server recomputes the authorized scope after the
  /// user's active emergency or assignment changes.
  Future<void> resubscribe(List<String> scopes) async {
    await _transport.resubscribe(scopes: scopes);
  }

  /// Flags that a resynchronization from REST is in progress after a resume.
  void markResynchronizing() {
    state = state.copyWith(
      status: RealtimeConnectionStatus.resynchronizing,
      resynchronizing: true,
      clearError: true,
    );
  }

  /// Whether a reconnect-triggered location refresh is currently allowed.
  bool shouldRefreshLocationNow() {
    final last = _lastLocationRefreshAttempt;
    if (last == null) return true;
    return DateTime.now().difference(last) > _locationRefreshThrottle;
  }

  void markLocationRefreshAttempt() {
    _lastLocationRefreshAttempt = DateTime.now();
  }

  List<String> _scopesForRole(String? role) {
    switch (role) {
      case 'TRAFFIC_POLICE':
        return const ['OFFICER'];
      case 'AMBULANCE_OPERATOR':
        return const ['OPERATOR'];
      case 'PATIENT':
        return const ['PATIENT'];
      case 'ADMIN':
        return const ['ADMIN'];
      default:
        return const [];
    }
  }

  void _onEvent(RealtimeEvent event) {
    state = state.withEvent(event);
  }

  void _onStatus(RealtimeConnectionStatus status) {
    if (status == RealtimeConnectionStatus.connected) {
      state = state.copyWith(
        status: status,
        reconnecting: false,
        suspended: false,
        resynchronizing: false,
        clearError: true,
      );

      // The next-segment/next-task state must agree with the backend, so pull
      // authoritative state rather than trusting what was missed. REST stays
      // the source of truth even when replay succeeds.
      onResync?.call();

      final refresh = onRequestLocationRefresh;
      if (refresh != null && shouldRefreshLocationNow()) {
        markLocationRefreshAttempt();
        // ignore: unawaited_futures
        refresh();
      }
      return;
    }

    if (status == RealtimeConnectionStatus.reconnecting) {
      state = state.copyWith(status: status, reconnecting: true, clearError: true);
      return;
    }

    state = state.copyWith(status: status, reconnecting: false);
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _statusSub?.cancel();
    _transport.dispose();
    super.dispose();
  }
}

class RealtimeSessionState {
  final RealtimeConnectionStatus status;
  final bool reconnecting;
  /// True while the socket is intentionally suspended by app backgrounding.
  final bool suspended;
  /// True while authoritative REST state is being pulled after a resume.
  final bool resynchronizing;
  final String? error;
  final int lastSeq;
  final DateTime? lastEventAt;

  const RealtimeSessionState({
    this.status = RealtimeConnectionStatus.disconnected,
    this.reconnecting = false,
    this.suspended = false,
    this.resynchronizing = false,
    this.error,
    this.lastSeq = 0,
    this.lastEventAt,
  });

  bool get isStale => status.isStale || suspended;
  bool get isLive => status.isLive && !suspended;

  /// True when the UI should warn that shown data may be out of date.
  bool get showStaleHint => isStale && lastSeq > 0;

  RealtimeSessionState copyWith({
    RealtimeConnectionStatus? status,
    bool? reconnecting,
    bool? suspended,
    bool? resynchronizing,
    String? error,
    int? lastSeq,
    DateTime? lastEventAt,
    bool clearError = false,
  }) {
    return RealtimeSessionState(
      status: status ?? this.status,
      reconnecting: reconnecting ?? this.reconnecting,
      suspended: suspended ?? this.suspended,
      resynchronizing: resynchronizing ?? this.resynchronizing,
      error: clearError ? null : (error ?? this.error),
      lastSeq: lastSeq ?? this.lastSeq,
      lastEventAt: lastEventAt ?? this.lastEventAt,
    );
  }

  RealtimeSessionState withEvent(RealtimeEvent event) {
    return RealtimeSessionState(
      status: status,
      reconnecting: reconnecting,
      error: error,
      lastSeq: event.seq > lastSeq ? event.seq : lastSeq,
      lastEventAt: DateTime.now(),
    );
  }
}

final realtimeNotifierProvider =
    StateNotifierProvider<RealtimeNotifier, RealtimeSessionState>((ref) {
  return RealtimeNotifier(ref, ref.watch(realtimeTransportProvider));
});

/// Raw event stream. Deliberately a plain `Provider` rather than a
/// `StreamProvider`: consumers subscribe imperatively, so receiving an event
/// must not rebuild the provider that owns the subscription.
final realtimeRawEventStreamProvider = Provider<Stream<RealtimeEvent>>((ref) {
  return ref.watch(realtimeTransportProvider).eventStream;
});

final realtimeConnectionStatusProvider = Provider<RealtimeConnectionStatus>((ref) {
  return ref.watch(realtimeNotifierProvider).status;
});

/// True while the displayed data may be stale because the stream is down.
final realtimeIsStaleProvider = Provider<bool>((ref) {
  final state = ref.watch(realtimeNotifierProvider);
  return state.isStale;
});
