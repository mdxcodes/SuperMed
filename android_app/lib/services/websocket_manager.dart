import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';

/// WebSocket manager handling connection, reconnection, and event streaming.
///
/// Connects to the backend realtime WebSocket and sends the AUTH handshake
/// immediately. Automatically reconnects with exponential backoff if the
/// socket drops, and sends periodic PING heartbeats so dead connections are
/// detected (and the status pill reflects real connectivity).
class WebSocketManager {
  /// The underlying WebSocket channel.
  WebSocketChannel? _channel;

  /// Whether the manager is currently connected (handshake completed).
  bool isConnected = false;

  /// Whether [dispose] has been called — stops all reconnection attempts.
  bool _disposed = false;

  /// JWT authentication token used for the handshake.
  final String jwtToken;

  /// Base URL for the WebSocket (derived from AppConfig).
  final String wsBaseUrl;

  /// Current reconnect attempt count (resets on successful connect).
  int _reconnectAttempts = 0;

  /// Maximum reconnect attempts before giving up.
  static const int _maxReconnectAttempts = 12;

  /// Base delay for exponential backoff (2s, 4s, 8s ... capped at 60s).
  static const Duration _baseBackoff = Duration(seconds: 2);
  static const Duration _maxBackoff = Duration(seconds: 60);

  /// Heartbeat interval — a PING is sent every 25s and if nothing at all
  /// (pong or event) arrives within 10s after, the socket is torn down and
  /// reconnected.
  static const Duration _heartbeatInterval = Duration(seconds: 25);
  static const Duration _heartbeatTimeout = Duration(seconds: 10);

  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  Timer? _heartbeatTimeoutTimer;
  DateTime _lastMessageAt = DateTime.now();

  /// Subscription streams for each event type.
  final _locationController = StreamController<RealtimeEvent>.broadcast();

  /// Stream for ambulance location updates.
  final _ambulanceLocationController = StreamController<AmbulanceLocationUpdated>.broadcast();

  /// Stream for segment status changes.
  final _segmentStatusController = StreamController<SegmentStatusChanged>.broadcast();

  /// Stream of connection state changes — screens listen to this to update
  /// the status pill instead of polling [isConnected].
  final _connectionStateController = StreamController<bool>.broadcast();

  /// Private constructor — use [WebSocketManager.connect].
  WebSocketManager._({
    required this.jwtToken,
    required this.wsBaseUrl,
  });

  /// Connect to the WebSocket server with JWT authentication.
  ///
  /// Sends the `{"type": "AUTH", "token": "<jwt>"}` handshake immediately on
  /// connect. Automatically reconnects with exponential backoff on drop.
  static Future<WebSocketManager> connect({required String jwtToken}) async {
    final manager = WebSocketManager._(
      jwtToken: jwtToken,
      wsBaseUrl: AppConfig.wsUrl,
    );
    manager._openChannel();
    return manager;
  }

  /// Open a new WebSocket channel and wire up listeners + heartbeat.
  void _openChannel() {
    if (_disposed) return;
    try {
      _channel = WebSocketChannel.connect(Uri.parse(wsBaseUrl));
    } catch (_) {
      _scheduleReconnect();
      return;
    }

    // Send the AUTH handshake immediately — the backend drops unauthenticated
    // sockets after its handshake window.
    _channel!.sink.add(json.encode({
      'type': 'AUTH',
      'token': jwtToken,
    }));

    _channel!.stream.listen(
      _onMessage,
      onError: _onError,
      onDone: _onDone,
    );

    // Assume connected once the socket is open; the first server frame (AUTH_OK
    // or any event) confirms it. Status pill flips to Live here.
    isConnected = true;
    _reconnectAttempts = 0;
    _lastMessageAt = DateTime.now();
    _connectionStateController.add(true);
    _startHeartbeat();
  }

  /// Start the periodic heartbeat: send PING, and if no message of any kind
  /// arrives within [_heartbeatTimeout], force-close and reconnect.
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      if (_disposed || !isConnected || _channel == null) return;
      try {
        _channel!.sink.add(json.encode({'type': 'PING'}));
      } catch (_) {
        _teardownAndReconnect();
        return;
      }
      _heartbeatTimeoutTimer?.cancel();
      _heartbeatTimeoutTimer = Timer(_heartbeatTimeout, () {
        // No pong / event since the ping — the link is dead.
        _teardownAndReconnect();
      });
    });
  }

  /// Tear down the current channel and schedule a reconnect with backoff.
  void _teardownAndReconnect() {
    isConnected = false;
    _connectionStateController.add(false);
    _heartbeatTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _scheduleReconnect();
  }

  /// Schedule a reconnect with exponential backoff (2s → 60s cap).
  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      // Give up — pill stays Offline; a screen refresh or new login retriggers.
      return;
    }
    final delay = _baseBackoff * (1 << _reconnectAttempts);
    final effective = delay > _maxBackoff ? _maxBackoff : delay;
    _reconnectAttempts++;
    _reconnectTimer = Timer(effective, () {
      if (!_disposed) _openChannel();
    });
  }

  void _onMessage(dynamic message) {
    _lastMessageAt = DateTime.now();
    _heartbeatTimeoutTimer?.cancel(); // any traffic proves the link is alive

    Map<String, dynamic> jsonMap;
    try {
      if (message is String) {
        jsonMap = json.decode(message) as Map<String, dynamic>;
      } else if (message is Map<String, dynamic>) {
        jsonMap = message;
      } else {
        return;
      }
    } catch (_) {
      return;
    }

    // PONG frames (heartbeat acks) are not app events.
    final type = jsonMap['type'];
    if (type == 'PONG' || type == 'AUTH_OK') return;

    final parsed = RealtimeEvent.fromJson(jsonMap);
    _locationController.add(parsed);

    // Forward to specific streams based on event type
    if (parsed.eventType == RealtimeEventType.ambulanceLocationUpdated) {
      _ambulanceLocationController.add(AmbulanceLocationUpdated.fromRealtimeEvent(parsed));
    }

    if (parsed.eventType == RealtimeEventType.clearanceTaskStateChanged ||
        parsed.eventType == RealtimeEventType.segmentBlocked ||
        parsed.eventType == RealtimeEventType.blockageResolved ||
        parsed.eventType == RealtimeEventType.junctionPreparing ||
        parsed.eventType == RealtimeEventType.junctionCleared) {
      _segmentStatusController.add(SegmentStatusChanged.fromRealtimeEvent(parsed));
    }
  }

  void _onError(Object error) {
    isConnected = false;
    _connectionStateController.add(false);
    _teardownAndReconnect();
  }

  void _onDone() {
    isConnected = false;
    _connectionStateController.add(false);
    _teardownAndReconnect();
  }

  /// Subscribe to realtime events.
  ///
  /// Returns a [Stream] that emits [RealtimeEvent] events.
  Stream<RealtimeEvent> get realtimeEventsStream => _locationController.stream;

  /// Stream of connection state changes (true = connected, false = dropped).
  ///
  /// Screens feed this into the status pill so it reflects live connectivity
  /// including reconnection transitions.
  Stream<bool> get connectionStateStream => _connectionStateController.stream;

  /// Whether a reconnect attempt is pending (pill can show "Reconnecting…").
  bool get isReconnecting => !isConnected && !_disposed && _reconnectTimer?.isActive == true;

  /// Subscribe an external listener to realtime events.
  ///
  /// Adds a single-subscription stream that emits [RealtimeEvent] events.
  StreamSubscription<RealtimeEvent> subscribeRealtimeEvents(
    Function(RealtimeEvent) onEvent,
  ) =>
      _locationController.stream.listen(onEvent);

  /// Send an ambulance location update over the WebSocket.
  ///
  /// Sends a [LOCATION_UPDATE] message with the given parameters.
  Future<void> sendLocationUpdate({
    required String ambulanceId,
    required String emergencyId,
    required double lat,
    required double lng,
    required double heading,
    required double speed,
  }) async {
    if (!isConnected) {
      throw StateError('WebSocket is not connected');
    }
    final msg = {
      'type': 'LOCATION_UPDATE',
      'ambulanceId': ambulanceId,
      'emergencyId': emergencyId,
      'lat': lat,
      'lng': lng,
      'heading': heading,
      'speed': speed,
    };
    _channel?.sink.add(json.encode(msg));
  }

  /// Dispose of the WebSocket connection and controllers. Cancels all timers
  /// so no reconnect attempt fires after the manager is gone.
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _locationController.close();
    _ambulanceLocationController.close();
    _segmentStatusController.close();
    _connectionStateController.close();
  }

  /// Stream of ambulance location updates from the server.
  Stream<AmbulanceLocationUpdated> get ambulanceLocationStream =>
      _ambulanceLocationController.stream;

  /// Stream of segment status changes from the server.
  Stream<SegmentStatusChanged> get segmentStatusStream =>
      _segmentStatusController.stream;
}

/// Represents an ambulance location update from the backend.
class AmbulanceLocationUpdated {
  final String ambulanceId;
  final String emergencyId;
  final double latitude;
  final double longitude;
  final double heading;
  final double speed;
  final DateTime timestamp;

  const AmbulanceLocationUpdated({
    required this.ambulanceId,
    required this.emergencyId,
    required this.latitude,
    required this.longitude,
    required this.heading,
    required this.speed,
    required this.timestamp,
  });

  factory AmbulanceLocationUpdated.fromRealtimeEvent(RealtimeEvent event) {
    return AmbulanceLocationUpdated(
      ambulanceId: event.payload.ambulanceId ?? 'unknown',
      emergencyId: event.payload.emergencyId ?? 'unknown',
      latitude: event.payload.latitude ?? 0.0,
      longitude: event.payload.longitude ?? 0.0,
      heading: 0.0, // Backend doesn't send heading, default to 0
      speed: event.payload.accuracyM?.toDouble() ?? 0.0,
      timestamp: DateTime.parse(event.payload.locationUpdatedAt ?? DateTime.now().toIso8601String()),
    );
  }
}

/// Represents a segment status change event from the backend.
class SegmentStatusChanged {
  final String segmentId;
  final String status;
  final String? junctionId;
  final String? junctionName;
  final DateTime occurredAt;

  const SegmentStatusChanged({
    required this.segmentId,
    required this.status,
    this.junctionId,
    this.junctionName,
    required this.occurredAt,
  });

  factory SegmentStatusChanged.fromRealtimeEvent(RealtimeEvent event) {
    return SegmentStatusChanged(
      segmentId: event.payload.routeSegmentId ?? event.payload.clearanceTaskId ?? 'unknown',
      status: event.payload.taskStatus ?? event.payload.clearanceState ?? 'UNKNOWN',
      junctionId: event.payload.junctionId,
      junctionName: event.payload.junctionName,
      occurredAt: DateTime.parse(event.occurredAt),
    );
  }
}
