import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/features/realtime/domain/app_lifecycle_policy.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';

/// Bridges Flutter's application lifecycle to the realtime transport.
///
/// Responsibilities:
///   * On `inactive`/`paused`/`hidden`/`detached`: suspend the socket. Android
///     may freeze the process, so no delivery is promised while backgrounded.
///     Session, cursor and subscription intent are preserved.
///   * On `resumed`: re-authenticate, resubscribe, then ask the registered
///     screens to resynchronize authoritative state from REST.
///
/// Decision logic lives in [AppLifecyclePolicy] so it is unit testable without
/// a widget binding. Only one observer exists per app (see
/// [realtimeLifecycleObserverProvider]) so independent screens cannot open
/// duplicate sockets.
class RealtimeLifecycleObserver with WidgetsBindingObserver {
  RealtimeLifecycleObserver({
    required this.ref,
    Duration? resumeThrottle,
    DateTime Function()? clock,
  })  : policy = AppLifecyclePolicy(
          resumeThrottle: resumeThrottle ?? const Duration(seconds: 3),
          clock: clock,
        );

  final Ref ref;
  final AppLifecyclePolicy policy;

  bool _attached = false;
  bool _suspended = false;
  DateTime? _lastResumeHandled;

  /// Called once a throttled resume has completed, so screens can resync.
  Future<void> Function()? onResumeHandled;

  bool get isSuspended => _suspended;

  void attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final mapped = _map(state);

    if (mapped.shouldSuspend) {
      _suspend();
      return;
    }

    unawaited(_handleResume());
  }

  /// Exposed for tests: applies a transition directly.
  void debugApplyLifecycle(AppLifecycleState state) {
    didChangeAppLifecycleState(state);
  }

  void _suspend() {
    if (_suspended) return;
    _suspended = true;

    // Suspend without clearing the cursor, so the next resume replays from
    // where this session stopped. Duty status is deliberately untouched.
    // ignore: unawaited_futures
    ref.read(realtimeNotifierProvider.notifier).suspend();
  }

  Future<void> _handleResume() async {
    final now = DateTime.now();

    if (!policy.shouldHandleResume(now)) {
      return;
    }

    policy.beginResume(now);
    _lastResumeHandled = now;
    _suspended = false;

    try {
      final notifier = ref.read(realtimeNotifierProvider.notifier);

      // Flag that we are about to resync so screens show a stale hint.
      notifier.markResynchronizing();

      try {
        await notifier.connect();
      } catch (_) {
        // A failed reconnect must not skip resynchronization: REST remains the
        // authoritative source, so the screens still pull current state.
      }

      final handler = onResumeHandled;
      if (handler != null) {
        try {
          await handler();
        } catch (_) {
          // Handler failures must not loop the lifecycle back into itself.
        }
      }
    } finally {
      policy.endResume();
    }
  }

  AppLifecycleStateX _map(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        return AppLifecycleStateX.resumed;
      case AppLifecycleState.inactive:
        return AppLifecycleStateX.inactive;
      case AppLifecycleState.hidden:
        return AppLifecycleStateX.hidden;
      case AppLifecycleState.paused:
        return AppLifecycleStateX.paused;
      case AppLifecycleState.detached:
        return AppLifecycleStateX.detached;
    }
  }
}

/// The single app-wide lifecycle observer.
///
/// Kept as a provider so every screen shares one instance and cannot open
/// duplicate sockets from independent lifecycle callbacks.
final realtimeLifecycleObserverProvider = Provider<RealtimeLifecycleObserver>(
  (ref) {
    final observer = RealtimeLifecycleObserver(ref: ref);
    ref.onDispose(observer.detach);
    return observer;
  },
);
