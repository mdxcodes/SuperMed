import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/data/realtime/realtime_client.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';

/// In-memory [RealtimeTransport] for unit/widget tests.
///
/// Emits nothing until the test calls [emit], so no socket is opened and no
/// timers are left pending.
class FakeRealtimeTransport implements RealtimeTransport {
  final _statusController =
      StreamController<RealtimeConnectionStatus>.broadcast();
  final _eventController = StreamController<RealtimeEvent>.broadcast();

  RealtimeConnectionStatus _status = RealtimeConnectionStatus.disconnected;

  int connectCallCount = 0;
  int disconnectCallCount = 0;
  int logoutCallCount = 0;
  int pingCallCount = 0;
  int resubscribeCallCount = 0;
  bool disposed = false;

  /// Tokens/scopes recorded from the most recent [connect] call.
  String? lastToken;
  List<String>? lastScopes;

  @override
  RealtimeConnectionStatus get status => _status;

  @override
  Stream<RealtimeConnectionStatus> get statusStream => _statusController.stream;

  @override
  Stream<RealtimeEvent> get eventStream => _eventController.stream;

  @override
  int get attempts => 0;

  @override
  Future<void> connect({
    required String token,
    required List<String> scopes,
  }) async {
    connectCallCount++;
    lastToken = token;
    lastScopes = scopes;
  }

  @override
  Future<void> resubscribe({List<String>? scopes, int? cursor}) async {
    resubscribeCallCount++;
    if (scopes != null) lastScopes = scopes;
  }

  @override
  Future<void> disconnect() async {
    disconnectCallCount++;
  }

  @override
  Future<void> logout() async {
    logoutCallCount++;
  }

  @override
  void ping() {
    pingCallCount++;
  }

  @override
  void dispose() {
    disposed = true;
  }

  /// Simulates the transport reaching the connected state.
  void simulateConnected() {
    _status = RealtimeConnectionStatus.connected;
    _statusController.add(_status);
  }

  /// Simulates a transport failure that triggers reconnect logic.
  void simulateDisconnected() {
    _status = RealtimeConnectionStatus.disconnected;
    _statusController.add(_status);
  }

  /// Pushes an event to subscribers.
  void emit(RealtimeEvent event) {
    if (!_eventController.isClosed) _eventController.add(event);
  }
}

/// Test override that installs a [FakeRealtimeTransport].
Override realtimeTransportOverride(FakeRealtimeTransport transport) =>
    realtimeTransportProvider.overrideWith((ref) => transport);
