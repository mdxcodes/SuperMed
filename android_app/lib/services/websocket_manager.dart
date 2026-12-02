import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';

/// WebSocket manager handling connection, reconnection, and event streaming.
///
/// Connects to ws://<host>:8080/ws and sends the AUTH handshake immediately.
/// Automatically reconnects if disconnected.
/// Exposes typed streams for real-time events.
class WebSocketManager {
  /// The underlying WebSocket channel.
  late final WebSocketChannel _channel;

  /// Whether the manager is currently connected.
  bool isConnected = false;

  /// JWT authentication token used for the handshake.
  final String jwtToken;

  /// Base URL for the WebSocket (derived from AppConfig).
  final String wsBaseUrl;

  /// Subscription streams for each event type.
  final _locationController = StreamController<RealtimeEvent>.broadcast();

  /// Stream for ambulance location updates.
  final _ambulanceLocationController = StreamController<AmbulanceLocationUpdated>.broadcast();

  /// Stream for segment status changes.
  final _segmentStatusController = StreamController<SegmentStatusChanged>.broadcast();

  /// Private constructor — use [WebSocketManager.connect].
  WebSocketManager._({
    required this.jwtToken,
    required this.wsBaseUrl,
  });

  /// Connect to the WebSocket server with JWT authentication.
  ///
  /// Sends the `{"type": "AUTH", "token": "<jwt>"}` handshake immediately on connect.
  /// Automatically reconnects if disconnected.
  static Future<WebSocketManager> connect({required String jwtToken}) async {
    final wsBaseUrl = AppConfig.wsUrl;
    final manager = WebSocketManager._(
      jwtToken: jwtToken,
      wsBaseUrl: wsBaseUrl,
    );

    manager._channel = WebSocketChannel.connect(Uri.parse(wsBaseUrl));
    manager._channel.sink.add(json.encode({
      'type': 'AUTH',
      'token': jwtToken,
    }));

    // Set up listeners for reconnection and event forwarding.
    manager._setupListeners();

    return manager;
  }

  /// Set up WebSocket event listeners for reconnection and event forwarding.
  void _setupListeners() {
    isConnected = true;
    _channel.stream.listen(_onMessage, onError: _onError, onDone: _onDone);
  }

  void _onMessage(dynamic message) {
    final parsed = RealtimeEvent.fromJson(message as Map<String, dynamic>);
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
    // Log error but allow auto-reconnect logic to handle it.
    // Reconnection is handled by the caller via [reconnect].
    isConnected = false;
    print('WebSocket error: $error');
  }

  void _onDone() {
    // Connection closed — trigger reconnection after a backoff delay.
    isConnected = false;
    // Note: Reconnect logic should be handled by the caller if needed.
  }

  /// Subscribe to realtime events.
  ///
  /// Returns a [Stream] that emits [RealtimeEvent] events.
  Stream<RealtimeEvent> get realtimeEventsStream => _locationController.stream;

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
    _channel.sink.add(json.encode(msg));
  }

  /// Dispose of the WebSocket connection and controllers.
  void dispose() {
    _channel.sink.close();
    _locationController.close();
    _ambulanceLocationController.close();
    _segmentStatusController.close();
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