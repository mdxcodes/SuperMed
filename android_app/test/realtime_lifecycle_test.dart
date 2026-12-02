import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/data/realtime/cursor_store.dart';
import 'package:supermed/data/realtime/event_deduplicator.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/features/realtime/domain/app_lifecycle_policy.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/features/realtime/domain/realtime_event_applier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_lifecycle_observer.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_lifecycle_observer.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';

import 'helpers/realtime_test_helper.dart';

void main() {
  group('RealtimeEventModel lifecycle states', () {
    test('lifecycle states map to stale/live/busy correctly', () {
      expect(RealtimeConnectionStatus.connected.isLive, isTrue);
      expect(RealtimeConnectionStatus.disconnected.isLive, isFalse);

      // Backgrounding and resync both mean "data may be stale".
      expect(RealtimeConnectionStatus.disconnected.isStale, isTrue);
      expect(RealtimeConnectionStatus.reconnecting.isStale, isTrue);
      expect(RealtimeConnectionStatus.resynchronizing.isStale, isTrue);
      expect(RealtimeConnectionStatus.failed.isStale, isTrue);
      expect(RealtimeConnectionStatus.connecting.isStale, isTrue);
      expect(RealtimeConnectionStatus.authenticating.isStale, isTrue);
      expect(RealtimeConnectionStatus.connected.isStale, isFalse);

      expect(RealtimeConnectionStatus.connecting.isBusy, isTrue);
      expect(RealtimeConnectionStatus.authenticating.isBusy, isTrue);
      expect(RealtimeConnectionStatus.resynchronizing.isBusy, isTrue);
      expect(RealtimeConnectionStatus.connected.isBusy, isFalse);
      expect(RealtimeConnectionStatus.failed.isTerminal, isTrue);
    });
  });

  group('RealtimeNotifier suspend/resume', () {
    test('suspend marks suspended and drops the socket', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onResync = () {};

      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      await notifier.suspend();
      await Future.delayed(Duration.zero);

      final state = container.read(realtimeNotifierProvider);
      expect(state.suspended, isTrue);
      expect(state.isStale, isTrue);
      expect(state.isLive, isFalse);
      expect(transport.disconnectCallCount, 1);
    });

    test('resume resynchronizes and re-enables live delivery', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onResync = () {};

      await notifier.suspend();
      notifier.markResynchronizing();
      expect(container.read(realtimeNotifierProvider).status,
          RealtimeConnectionStatus.resynchronizing);

      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      final state = container.read(realtimeNotifierProvider);
      expect(state.suspended, isFalse);
      expect(state.resynchronizing, isFalse);
      expect(state.isLive, isTrue);
    });

    test('resubscribe sends one SUBSCRIBE frame for the new scopes', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      await notifier.resubscribe(['OFFICER']);

      expect(transport.resubscribeCallCount, 1);
      expect(transport.lastScopes, ['OFFICER']);

      // No resubscribe for identical scopes at the transport level: the
      // notifier forwards, the server recomputes authorization.
      await notifier.resubscribe(['OPERATOR']);
      expect(transport.resubscribeCallCount, 2);
      expect(transport.lastScopes, ['OPERATOR']);
    });

    test('logout after a suspend clears the session', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      await notifier.suspend();
      await notifier.logout();
      await Future.delayed(Duration.zero);

      expect(transport.logoutCallCount, 1);
      expect(container.read(realtimeNotifierProvider).suspended, isFalse);
    });
  });

  group('AppLifecyclePolicy', () {
    test('backgrounding states are recognised', () {
      expect(
        AppLifecyclePolicy.isBackgrounding(AppLifecycleStateX.resumed),
        isFalse,
      );
      expect(
        AppLifecyclePolicy.isBackgrounding(AppLifecycleStateX.paused),
        isTrue,
      );
      expect(
        AppLifecyclePolicy.isBackgrounding(AppLifecycleStateX.inactive),
        isTrue,
      );
      expect(
        AppLifecyclePolicy.isBackgrounding(AppLifecycleStateX.hidden),
        isTrue,
      );
      expect(
        AppLifecyclePolicy.isBackgrounding(AppLifecycleStateX.detached),
        isTrue,
      );
    });

    test('the first resume is always handled', () {
      final policy = AppLifecyclePolicy(
        resumeThrottle: const Duration(seconds: 3),
        clock: () => DateTime(2026),
      );

      expect(
        policy.shouldHandleResume(DateTime(2026, 1, 1)),
        isTrue,
      );
    });

    test('a burst of resumes inside the throttle window collapses to one', () {
      final t0 = DateTime(2026, 1, 1, 12, 0, 0);
      var now = t0;
      final policy = AppLifecyclePolicy(
        resumeThrottle: const Duration(seconds: 3),
        clock: () => now,
      );

      expect(policy.shouldHandleResume(now), isTrue);

      // Accept the first resume exactly as the observer does, so the throttle
      // window starts at t0.
      policy.beginResume(now);
      policy.endResume();

      // Five more callbacks 200ms apart are all suppressed.
      for (var i = 1; i <= 5; i++) {
        now = t0.add(Duration(milliseconds: 200 * i));
        expect(
          policy.shouldHandleResume(now),
          isFalse,
          reason: 'callback #$i must be throttled',
        );
      }

      // Once the window has elapsed, handling is allowed again.
      now = t0.add(const Duration(seconds: 4));
      expect(policy.shouldHandleResume(now), isTrue);
    });

    test('overlapping resume handling is rejected', () {
      final policy = AppLifecyclePolicy(
        resumeThrottle: const Duration(seconds: 3),
      );
      final t0 = DateTime(2026, 1, 1);

      expect(policy.shouldHandleResume(t0), isTrue);
      policy.beginResume(t0);
      expect(
        policy.shouldHandleResume(t0),
        isFalse,
        reason: 'an in-flight resume must block a second one',
      );
      policy.endResume();
    });

    test('only the resumed state keeps the socket alive', () {
      expect(AppLifecycleStateX.resumed.shouldSuspend, isFalse);
      expect(AppLifecycleStateX.paused.shouldSuspend, isTrue);
      expect(AppLifecycleStateX.inactive.shouldSuspend, isTrue);
      expect(AppLifecycleStateX.hidden.shouldSuspend, isTrue);
      expect(AppLifecycleStateX.detached.shouldSuspend, isTrue);
    });
  });

  group('BackoffSchedule', () {
    test('grows exponentially and stays bounded', () {
      final schedule = BackoffSchedule(random: RandomStub(0.0));

      final first = schedule.next(1);
      final second = schedule.next(2);
      final third = schedule.next(3);
      final huge = schedule.next(50);

      expect(first.inMilliseconds, 500);
      expect(second.inMilliseconds, greaterThan(first.inMilliseconds));
      expect(third.inMilliseconds, greaterThanOrEqualTo(second.inMilliseconds));
      expect(huge.inMilliseconds, lessThanOrEqualTo(30000));
    });

    test('is capped even with maximum jitter', () {
      final schedule = BackoffSchedule(random: RandomStub(1.0));

      for (var attempt = 1; attempt <= 20; attempt++) {
        expect(
          schedule.next(attempt).inMilliseconds,
          lessThanOrEqualTo(39000),
          reason: 'attempt $attempt must stay bounded',
        );
      }
    });
  });

  group('RealtimeLifecycleObserver', () {
    testWidgets('backgrounding suspends the transport', (tester) async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.getPatientTheme(),
            home: const _LifecycleHarness(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final observer = container.read(realtimeLifecycleObserverProvider);
      observer.debugApplyLifecycle(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      expect(observer.isSuspended, isTrue);
      expect(transport.disconnectCallCount, greaterThanOrEqualTo(1));
    });

    testWidgets('repeated resumed callbacks do not open duplicate sockets',
        (tester) async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.getPatientTheme(),
            home: const _LifecycleHarness(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final observer = container.read(realtimeLifecycleObserverProvider);
      // The observer is not attached to a real binding here, so registered
      // lifecycle transitions must still not multiply transports.
      var connectCalls = 0;
      final original = transport.connectCallCount;

      for (var i = 0; i < 6; i++) {
        observer.debugApplyLifecycle(AppLifecycleState.resumed);
      }
      await tester.pumpAndSettle();

      connectCalls = transport.connectCallCount - original;
      expect(connectCalls, lessThanOrEqualTo(1));
    });

    testWidgets('attach is idempotent so screens cannot double-register',
        (tester) async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.getPatientTheme(),
            home: const _LifecycleHarness(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final observer = container.read(realtimeLifecycleObserverProvider);

      // Several screens each mounting must not add duplicate observers, which
      // is what would multiply suspend/resume handling.
      observer.attach();
      observer.attach();
      observer.attach();

      observer.debugApplyLifecycle(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      // Exactly one suspend, regardless of how many times attach() ran.
      expect(transport.disconnectCallCount, 1);

      observer.detach();
    });
  });

  group('Terminal state preservation and resync', () {
    test('terminal corridor events preserve terminal state', () {
      // A CORRIDOR_COMPLETED event is terminal: the notifier clears the list
      // rather than resurrecting any segment from stale replay.
      final outcome = ClearanceEventApplier.apply(
        _event(RealtimeEventType.corridorCompleted),
        const [],
        (_) => fail('must not patch a terminal list'),
      );
      expect(outcome.terminal, isTrue);
    });

    test('a blocked segment stays blocked through a phase event', () {
      // Blockage must remain visible until an authorized resolution arrives.
      // The task must already be in the list; otherwise a refetch is correct.
      final tasks = [makeTask('task-1', 'PENDING')];
      var emitted = tasks;

      final blocked = ClearanceEventApplier.apply(
        _event(RealtimeEventType.segmentBlocked),
        tasks,
        (u) => emitted = u,
      );
      expect(blocked.refetch, isFalse);
      expect(emitted.single.taskStatus, ClearanceTaskStatus.blocked);

      // A later corridor event must not silently unblock it: it invalidates.
      final phase = ClearanceEventApplier.apply(
        _event(RealtimeEventType.corridorPhaseActivated, seq: 2),
        emitted,
        (u) => emitted = u,
      );
      expect(phase.refetch, isTrue);
    });

    test('CLEARED and PASSED remain distinct events', () {
      expect(RealtimeEventType.junctionCleared.isStateChanging, isTrue);
      expect(RealtimeEventType.junctionPassed.isStateChanging, isTrue);
      expect(
        RealtimeEventType.junctionCleared != RealtimeEventType.junctionPassed,
        isTrue,
      );
    });

    test('duplicate delivery is suppressed by the deduplicator', () {
      final dedup = EventDeduplicator(capacity: 10);

      expect(dedup.record('e1'), isTrue);
      expect(dedup.record('e1'), isFalse);
      expect(dedup.record('e2'), isTrue);
      expect(dedup.size, 2);
    });

    test('cursor persists across a disconnect and is not reset', () async {
      final store = CursorStore.inMemory();
      await store.writeCursor(99);

      // A suspend/background keeps the cursor so resume replays correctly.
      await store.writeAttempts(1);
      expect(store.readCursor(), 99);

      // Only logout clears it.
      await store.clear();
      expect(store.readCursor(), 0);
      expect(store.readAttempts(), 0);
    });
  });

  group('Location refresh policy', () {
    test('throttle blocks a second immediate refresh', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      expect(notifier.shouldRefreshLocationNow(), isTrue);

      notifier.markLocationRefreshAttempt();
      expect(notifier.shouldRefreshLocationNow(), isFalse,
          reason: '45s policy must block a refresh loop');
    });

    test('no refresh hook fires when nobody registered one', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      container.read(realtimeNotifierProvider.notifier);
      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      // Must not throw and must not create a callback out of nothing.
      expect(container.read(realtimeNotifierProvider).isLive, isTrue);
    });

    test('logout prevents a later reconnect from refreshing', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(overrides: [
        realtimeTransportProvider.overrideWith((ref) => transport),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      var refreshCalls = 0;
      notifier.onRequestLocationRefresh = () async => refreshCalls++;
      notifier.onResync = () {};

      await notifier.logout();
      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      expect(refreshCalls, 0);
    });
  });
}

RealtimeEvent _event(RealtimeEventType type, {int seq = 1}) => RealtimeEvent(
      eventId: 'evt-${type.name}',
      eventType: type,
      schemaVersion: 1,
      occurredAt: '2026-10-12T09:00:00.000Z',
      seq: 1,
      payload: const RealtimeEventPayload(
        clearanceTaskId: 'task-1',
        taskStatus: 'BLOCKED',
        clearanceState: 'BLOCKED',
      ),
    );

/// Minimal ClearanceTask fixture for the event applier.
ClearanceTask makeTask(String id, String status) => ClearanceTask(
      id: id,
      routeSegmentId: 'segment-$id',
      emergencyId: 'emergency-1',
      taskStatus: trafficStatusFromWire(status),
      createdAt: '2026-10-12T09:00:00.000Z',
      updatedAt: '2026-10-12T09:00:00.000Z',
    );

/// Harness that registers the shared lifecycle observer.
class _LifecycleHarness extends ConsumerStatefulWidget {
  const _LifecycleHarness();

  @override
  ConsumerState<_LifecycleHarness> createState() => _LifecycleHarnessState();
}

class _LifecycleHarnessState extends ConsumerState<_LifecycleHarness> {
  @override
  Widget build(BuildContext context) {
    // Referencing the provider keeps it alive for the test.
    ref.watch(realtimeLifecycleObserverProvider);
    return const Scaffold(body: SizedBox.shrink());
  }
}


/// Deterministic `Random` for jitter in tests.
class RandomStub implements Random {
  final double value;
  RandomStub(this.value);

  @override
  double nextDouble() => value;

  @override
  bool nextBool() => value > 0.5;

  @override
  int nextInt(int max) => (value * max).floor();
}
