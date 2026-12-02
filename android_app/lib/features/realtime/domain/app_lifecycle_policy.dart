import 'dart:async';
import 'dart:math';

/// Pure decision logic for mobile app lifecycle transitions.
///
/// Kept free of Flutter and Riverpod so the suspend/resume rules are unit
/// testable without a widget binding or a live socket.
class AppLifecyclePolicy {
  /// Minimum interval between resume handlings.
  final Duration resumeThrottle;

  /// Injectable clock so tests drive the throttle deterministically.
  final DateTime Function() clock;

  /// Timestamp of the last handled resume. Owned here so the policy, not the
  /// caller, is responsible for throttling.
  DateTime? _lastHandledAt;

  AppLifecyclePolicy({
    required this.resumeThrottle,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  bool _handlingResume = false;

  /// True while a resume is being processed; blocks overlapping work.
  bool get isHandlingResume => _handlingResume;

  DateTime? get lastHandledAt => _lastHandledAt;

  /// True when the app should be treated as backgrounded.
  static bool isBackgrounding(AppLifecycleStateX state) =>
      state != AppLifecycleStateX.resumed;

  /// Whether a resume should be handled now, or suppressed by the throttle.
  ///
  /// Returns false when a resume is already in progress or when one was handled
  /// within [resumeThrottle]. This is what prevents a burst of `resumed`
  /// callbacks from opening more than one socket.
  bool shouldHandleResume(DateTime now) {
    if (_handlingResume) return false;
    final last = _lastHandledAt;
    if (last != null && now.difference(last) < resumeThrottle) return false;
    return true;
  }

  /// Marks the beginning/end of resume handling.
  void beginResume(DateTime now) {
    _lastHandledAt = now;
    _handlingResume = true;
  }

  void endResume() => _handlingResume = false;
}

/// Local mirror of [AppLifecycleState] so the policy has no Flutter dependency.
enum AppLifecycleStateX {
  resumed,
  inactive,
  hidden,
  paused,
  detached,
}

extension AppLifecycleStateXMapper on AppLifecycleStateX {
  /// True when the socket should be suspended.
  bool get shouldSuspend => this != AppLifecycleStateX.resumed;
}

/// Bounded exponential backoff with jitter for reconnect attempts.
///
/// Shared with the earlier implementation policy: 500 ms doubling to a 30 s
/// cap, plus up to 30% jitter.
class BackoffSchedule {
  final int minMs;
  final int maxMs;
  final Random random;

  BackoffSchedule({
    this.minMs = 500,
    this.maxMs = 30000,
    Random? random,
  }) : random = random ?? Random();

  Duration next(int attempt) {
    if (attempt < 1) attempt = 1;
    final exponential = minMs * (1 << (attempt - 1).clamp(0, 12));
    final capped = exponential.clamp(minMs, maxMs);
    final jitter = random.nextDouble() * capped * 0.3;
    return Duration(milliseconds: (capped + jitter).round());
  }
}
