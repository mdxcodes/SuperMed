import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/data/realtime/cursor_store.dart';
import 'package:supermed/data/realtime/event_deduplicator.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';

/// Injectable clock so tests can drive backoff deterministically.
typedef Clock = DateTime Function();

/// Injectable sleep so tests never wait real time.
typedef Sleep = Future<void> Function(Duration);

/// Injectable random source so jitter is deterministic under test.
typedef RandomSource = double Function();

/// Transport contract for realtime delivery.
///
/// Implemented by [RealtimeClient] over a WebSocket, and by test doubles so
/// unit/widget tests never touch the network.
abstract class RealtimeTransport {
  RealtimeConnectionStatus get status;
  Stream<RealtimeConnectionStatus> get statusStream;
  Stream<RealtimeEvent> get eventStream;
  int get attempts;

  Future<void> connect({required String token, required List<String> scopes});

  /// Re-sends SUBSCRIBE for the given scopes, replaying from the cursor.
  Future<void> resubscribe({List<String>? scopes, int? cursor});

  Future<void> disconnect();
  Future<void> logout();
  void ping();
  void dispose();
}

/// Authenticated WebSocket client for corridor/emergency events.
///
/// Behaviour required by the milestone:
///   * The JWT is sent as the FIRST message after connect, never in the URL, so
///     it cannot leak into proxy or access logs.
///   * Delivery scope is derived server-side from the token. The `scopes` field
///     the client sends is a hint only.
///   * Every envelope carries a stable `eventId`; duplicates are dropped before
///     consumers see them (at-least-once delivery tolerance).
///   * A monotonic `cursor` is persisted so a reconnect replays what was missed
///     instead of relying on delivery during the gap.
///   * Reconnects use bounded exponential backoff with jitter; there is no
///     unbounded rapid loop.
///   * Logout terminates the socket immediately.
class RealtimeClient implements RealtimeTransport {
  final Clock clock;
  final Sleep sleep;
  final RandomSource random;

  CursorStore _cursorStore = CursorStore.inMemory();
  bool _storeReady = false;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  final _statusController = StreamController<RealtimeConnectionStatus>.broadcast();
  final _eventController = StreamController<RealtimeEvent>.broadcast();

  RealtimeConnectionStatus _status = RealtimeConnectionStatus.disconnected;
  bool _disposed = false;
  bool _connecting = false;
  bool _authenticated = false;

  String? _token;
  List<String> _scopes = const [];
  /// Resource hints appended to the SUBSCRIBE frame (e.g. an emergency id).
  /// The server re-derives authorization, so these are never trusted.
  final Set<String> _resources = <String>{};

  final EventDeduplicator _deduplicator = EventDeduplicator();
  int _attempts = 0;
  static const _minBackoffMs = 500;
  static const _maxBackoffMs = 30000;

  RealtimeClient({
    Clock? clock,
    Sleep? sleep,
    RandomSource? random,
    CursorStore? cursorStore,
  })  : clock = clock ?? DateTime.now,
        sleep = sleep ?? _defaultSleep,
        random = random ?? Random().nextDouble {
    if (cursorStore != null) {
      _cursorStore = cursorStore;
      _storeReady = true;
    }
  }

  @override
  RealtimeConnectionStatus get status => _status;
  @override
  Stream<RealtimeConnectionStatus> get statusStream => _statusController.stream;
  @override
  Stream<RealtimeEvent> get eventStream => _eventController.stream;
  @override
  int get attempts => _attempts;
  bool get isConnected => _status == RealtimeConnectionStatus.connected;

  static Future<void> _defaultSleep(Duration d) => Future.delayed(d);

  /// Opaque per-installation identifier. No device identifiers or user data.
  static String _generateInstanceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'cli-$hex';
  }

  /// Wires the persisted cursor store. Called once during app bootstrap.
  Future<void> primeStore() async {
    if (_storeReady) return;
    _cursorStore = await CursorStore.create();
    _attempts = _cursorStore.readAttempts();
    _storeReady = true;
  }

  int get resumeCursor => _storeReady ? _cursorStore.readCursor() : 0;

  /// Opens (or reuses) an authenticated connection.
  @override
  Future<void> connect({
    required String token,
    required List<String> scopes,
    int? cursor,
  }) async {
    if (_disposed) return;

    _token = token;
    _scopes = scopes;

    if (_connecting) return;
    if (_status == RealtimeConnectionStatus.connected) return;

    _connecting = true;
    _setStatus(_attempts > 0
        ? RealtimeConnectionStatus.reconnecting
        : RealtimeConnectionStatus.connecting);

    final resumeFrom = cursor ?? resumeCursor;

    try {
      await primeStore();

      final uri = Uri.parse(_realtimeUrl());

      _channel = WebSocketChannel.connect(uri);
      await _channel!.ready;

      _subscription = _channel!.stream.listen(
        _onMessage,
        onError: (Object error) => _onFailure(),
        onDone: _onFailure,
        cancelOnError: true,
      );

      // Authenticate first; the token never appears in the URL. The opaque
      // client-instance id lets the server link a reconnect to the previous
      // session row; it is never treated as a credential.
      final clientInstanceId =
          await _cursorStore.ensureClientInstanceId(_generateInstanceId);

      _channel!.sink.add(jsonEncode({
        'type': 'AUTH',
        'token': token,
        'scopes': scopes,
        'clientInstanceId': clientInstanceId,
      }));
    } catch (_) {
      _connecting = false;
      _onFailure();
    }
  }

  /// Re-subscribes to the authorized scopes and replays from `cursor`.
  ///
  /// Optional [scopes] replaces the current scope list so a caller can
  /// rescope (for example when the user opens a different emergency) without
  /// opening a second socket.
  @override
  Future<void> resubscribe({
    List<String>? scopes,
    int? cursor,
  }) async {
    if (_disposed || !_authenticated) return;

    if (scopes != null) {
      _scopes = List.unmodifiable(scopes);
    }

    try {
      _channel?.sink.add(jsonEncode({
        'type': 'SUBSCRIBE',
        'scopes': _scopes,
        'cursor': cursor ?? resumeCursor,
      }));
    } catch (_) {
      _onFailure();
    }
  }

  /// Declares the resource the caller is currently viewing.
  ///
  /// Adding or removing a resource re-sends SUBSCRIBE so the server can
  /// recompute the authorized scope from the authenticated session. The server
  /// never treats the value itself as authorization.
  Future<void> setActiveResource(String resourceId) async {
    if (_resources.add(resourceId)) {
      await resubscribe();
    }
  }

  Future<void> clearActiveResource(String resourceId) async {
    if (_resources.remove(resourceId)) {
      await resubscribe();
    }
  }

  /// Sends an application heartbeat.
  @override
  void ping() {
    try {
      _channel?.sink.add(jsonEncode({'type': 'PING'}));
    } catch (_) {
      _onFailure();
    }
  }

  /// Closes the socket and clears the persisted session.
  @override
  Future<void> logout() async {
    try {
      _channel?.sink.add(jsonEncode({'type': 'LOGOUT'}));
    } catch (_) {
      // ignored
    }
    await _teardown(resetCursor: true);
  }

  /// Closes the socket without clearing the replay cursor, so the next launch
  /// can resume where it left off.
  @override
  Future<void> disconnect({bool resetCursor = false}) async {
    await _teardown(resetCursor: resetCursor);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _teardown(resetCursor: false);
    await _statusController.close();
    await _eventController.close();
  }

  Future<void> _teardown({required bool resetCursor}) async {
    await _subscription?.cancel();
    _subscription = null;

    try {
      await _channel?.sink.close();
    } catch (_) {
      // ignored
    }
    _channel = null;

    _authenticated = false;
    _connecting = false;

    if (resetCursor) {
      _deduplicator.clear();
      _attempts = 0;
      // A logout also drops the client-instance id so a subsequent sign-in
      // starts a fresh session lineage.
      await _cursorStore.clear();
    }

    _setStatus(RealtimeConnectionStatus.disconnected);
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;

    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      message = decoded;
    } catch (_) {
      return;
    }

    switch (message['type'] as String?) {
      case 'AUTH_OK':
        _authenticated = true;
        _attempts = 0;
        _cursorStore.writeAttempts(0);
        _connecting = false;
        _setStatus(RealtimeConnectionStatus.connected);
        // Subscribe immediately so missed events are replayed.
        _channel?.sink.add(jsonEncode({
          'type': 'SUBSCRIBE',
          'scopes': _scopes,
          'cursor': resumeCursor,
        }));
        return;

      case 'SUBSCRIBED':
        final cursor = (message['cursor'] as num?)?.toInt();
        if (cursor != null) _persistCursor(cursor);
        return;

      case 'EVENTS':
        final events = message['events'];
        if (events is List) {
          for (final item in events) {
            if (item is Map<String, dynamic>) {
              _handleEnvelope(item);
            }
          }
        }
        return;

      case 'EVENT':
        final event = message['event'];
        if (event is Map<String, dynamic>) _handleEnvelope(event);
        return;

      case 'PONG':
        return;

      case 'AUTH_FAILED':
        _onFailure(resetCursor: true);
        return;

      case 'CLOSING':
        _teardown(resetCursor: false);
        return;

      case 'ERROR':
        return;
    }
  }

  void _handleEnvelope(Map<String, dynamic> envelope) {
    // Duplicates are tolerated: drop them before consumers see them.
    final eventId = envelope['eventId'] as String?;
    if (eventId == null) return;
    if (!_deduplicator.record(eventId)) return;

    final seq = (envelope['seq'] as num?)?.toInt();
    if (seq != null) _persistCursor(seq);

    if (!_eventController.isClosed) {
      _eventController.add(RealtimeEvent.fromJson(envelope));
    }
  }

  void _persistCursor(int cursor) {
    if (!_storeReady) return;
    _cursorStore.writeCursor(cursor);
  }

  void _onFailure({bool resetCursor = false}) {
    _authenticated = false;
    _connecting = false;

    _subscription?.cancel();
    _subscription = null;

    try {
      _channel?.sink.close();
    } catch (_) {
      // ignored
    }
    _channel = null;

    if (resetCursor) {
      _deduplicator.clear();
    }

    if (_disposed) {
      _setStatus(RealtimeConnectionStatus.disconnected);
      return;
    }

    unawaited(_scheduleReconnect());
  }

  Future<void> _scheduleReconnect() async {
    final token = _token;
    if (token == null) {
      _setStatus(RealtimeConnectionStatus.disconnected);
      return;
    }

    _setStatus(RealtimeConnectionStatus.reconnecting);

    _attempts = min(_attempts + 1, 10);
    _cursorStore.writeAttempts(_attempts);

    final backoff = _backoffFor(_attempts);
    await sleep(backoff);

    if (_disposed) return;

    await connect(token: token, scopes: _scopes);
  }

  /// Bounded exponential backoff with full jitter, capped at `_maxBackoffMs`.
  /// Exposed for deterministic tests.
  Duration backoffFor(int attempt) => _backoffFor(attempt);

  Duration _backoffFor(int attempt) {
    // 500ms, 1s, 2s, 4s ... capped at 30s.
    final exponential = _minBackoffMs * (1 << min(attempt - 1, 12));
    final capped = min(exponential, _maxBackoffMs);
    final jitter = random() * capped * 0.3;
    return Duration(milliseconds: (capped + jitter).round());
  }

  void _setStatus(RealtimeConnectionStatus status) {
    if (_disposed) return;
    if (status == _status && status != RealtimeConnectionStatus.reconnecting) {
      return;
    }
    _status = status;
    if (!_statusController.isClosed) {
      _statusController.add(status);
    }
  }

  /// Derives the realtime endpoint from the configured API base.
  ///
  /// `https://` upgrades to `wss://`, so a single API_BASE_URL is enough in
  /// production. An explicitly configured `WS_BASE_URL` still wins for local
  /// setups that need a non-derived host.
  String _realtimeUrl() {
    if (AppConfig.wsUrl.isNotEmpty) {
      final configured = Uri.tryParse(AppConfig.wsUrl);
      final derived = Uri.parse(AppConfig.apiBaseUrl);
      // Ignore a WS base that points at a different host than the API base when
      // the API base is secure: that would silently downgrade or misroute.
      if (configured != null && configured.path.endsWith('/realtime')) {
        final sameHost = configured.host == derived.host && configured.port == derived.port;
        if (sameHost) return AppConfig.wsUrl;
      }
    }

    final base = Uri.parse(AppConfig.apiBaseUrl);
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    return base.replace(scheme: scheme, path: '/realtime', query: null).toString();
  }
}
