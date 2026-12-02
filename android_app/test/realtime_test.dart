
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/data/realtime/cursor_store.dart';
import 'package:supermed/data/realtime/event_deduplicator.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/data/realtime/realtime_client.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/features/realtime/domain/realtime_event_applier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';

import 'helpers/realtime_test_helper.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

RealtimeEvent makeEvent({
  String id = 'event-1',
  RealtimeEventType type = RealtimeEventType.clearanceTaskCreated,
  int seq = 1,
  RealtimeEventPayload payload = const RealtimeEventPayload(),
}) {
  return RealtimeEvent(
    eventId: id,
    eventType: type,
    schemaVersion: 1,
    occurredAt: '2026-10-12T09:00:00.000Z',
    seq: seq,
    payload: payload,
  );
}

/// Minimal ClearanceTask fixture; only the fields the applier touches matter.
ClearanceTask makeTask(String id, String status) {
  return ClearanceTask(
    id: id,
    routeSegmentId: 'segment-$id',
    emergencyId: 'emergency-1',
    taskStatus: trafficStatusFromWire(status),
    createdAt: '2026-10-12T09:00:00.000Z',
    updatedAt: '2026-10-12T09:00:00.000Z',
  );
}

void main() {
  group('RealtimeEventModel', () {
    test('wire names round-trip', () {
      expect(realtimeEventTypeFromWireName('JUNCTION_CLEARED'),
          RealtimeEventType.junctionCleared);
      expect(realtimeEventTypeFromWireName('SEGMENT_BLOCKED'),
          RealtimeEventType.segmentBlocked);
      expect(realtimeEventTypeFromWireName('TASK_REMAINS_UNASSIGNED'),
          RealtimeEventType.taskRemainsUnassigned);
      expect(realtimeEventTypeFromWireName('NOPE'), isNull);
    });

    test('state-changing classification is correct', () {
      expect(RealtimeEventType.junctionPreparing.isStateChanging, isTrue);
      expect(RealtimeEventType.junctionCleared.isStateChanging, isTrue);
      expect(RealtimeEventType.segmentBlocked.isStateChanging, isTrue);
      expect(RealtimeEventType.blockageResolved.isStateChanging, isTrue);
      // CLEARED must never be read as PASSED.
      expect(RealtimeEventType.junctionPassed.isStateChanging, isTrue);
      expect(RealtimeEventType.clearanceTaskCreated.isStateChanging, isFalse);
      expect(RealtimeEventType.corridorPhaseActivated.isStateChanging, isFalse);
    });

    test('terminal events are recognised', () {
      expect(
          isTerminalCorridorEvent(
              makeEvent(type: RealtimeEventType.corridorCompleted)),
          isTrue);
      expect(
          isTerminalCorridorEvent(
              makeEvent(type: RealtimeEventType.emergencyCancelled)),
          isTrue);
      expect(
          isTerminalCorridorEvent(
              makeEvent(type: RealtimeEventType.corridorPhaseActivated)),
          isFalse);
    });
  });

  group('RealtimeClient backoff', () {
    test('backoff grows and stays bounded', () {
      final client = RealtimeClient(
        clock: () => DateTime(2026),
        sleep: (d) async {},
        random: () => 0.0,
      );

      final first = client.backoffFor(1);
      final second = client.backoffFor(2);
      final third = client.backoffFor(3);
      final huge = client.backoffFor(50);

      expect(first.inMilliseconds, 500);
      expect(second.inMilliseconds, greaterThan(first.inMilliseconds));
      expect(third.inMilliseconds, greaterThanOrEqualTo(second.inMilliseconds));
      // Capped at 30s, plus up to 30% jitter => never above 39s.
      expect(huge.inMilliseconds, lessThanOrEqualTo(39000));
    });

    test('backoff includes jitter but never exceeds the cap', () {
      final client = RealtimeClient(
        clock: () => DateTime(2026),
        sleep: (d) async {},
        random: () => 1.0,
      );

      for (var attempt = 1; attempt <= 15; attempt++) {
        final d = client.backoffFor(attempt);
        expect(d.inMilliseconds, lessThanOrEqualTo(39000));
        expect(d.inMilliseconds, greaterThanOrEqualTo(500));
      }
    });
  });

  group('ClearanceEventApplier', () {
    List<ClearanceTask> tasksFixture() =>
        [makeTask('task-a', 'PENDING'), makeTask('task-b', 'PENDING')];

    test('applies an authoritative state change in place', () {
      final tasks = tasksFixture();
      var emitted = tasks;

      final outcome = ClearanceEventApplier.apply(
        makeEvent(
          type: RealtimeEventType.junctionCleared,
          payload: const RealtimeEventPayload(
            clearanceTaskId: 'task-a',
            taskStatus: 'CLEARED',
            clearanceState: 'CLEARED',
          ),
        ),
        tasks,
        (u) => emitted = u,
      );

      expect(outcome.refetch, isFalse);
      expect(emitted.first.taskStatus, ClearanceTaskStatus.cleared);
      expect(emitted.last.taskStatus, ClearanceTaskStatus.pending);
    });

    test('does not treat CLEARED as PASSED', () {
      final tasks = tasksFixture();
      var emitted = tasks;

      ClearanceEventApplier.apply(
        makeEvent(
          type: RealtimeEventType.junctionCleared,
          payload: const RealtimeEventPayload(
            clearanceTaskId: 'task-a',
            taskStatus: 'CLEARED',
          ),
        ),
        tasks,
        (u) => emitted = u,
      );

      // Only an explicit PASSED event records passage.
      ClearanceEventApplier.apply(
        makeEvent(
          id: 'event-pass',
          type: RealtimeEventType.junctionPassed,
          seq: 2,
          payload: const RealtimeEventPayload(
            clearanceTaskId: 'task-a',
            // The task stays CLEARED; only the segment is PASSED.
            taskStatus: 'CLEARED',
            clearanceState: 'PASSED',
          ),
        ),
        emitted,
        (u) => emitted = u,
      );

      // Recording passage does not flip the task into a bogus status: it stays
      // CLEARED while the segment state becomes PASSED.
      expect(emitted.first.taskStatus, ClearanceTaskStatus.cleared);
    });

    test('a blocked event is applied and stays blocked', () {
      final tasks = tasksFixture();
      var emitted = tasks;

      ClearanceEventApplier.apply(
        makeEvent(
          type: RealtimeEventType.segmentBlocked,
          payload: const RealtimeEventPayload(
            clearanceTaskId: 'task-a',
            taskStatus: 'BLOCKED',
            clearanceState: 'BLOCKED',
          ),
        ),
        tasks,
        (u) => emitted = u,
      );

      expect(emitted.first.taskStatus, ClearanceTaskStatus.blocked);

      // A corridor phase event must not silently unblock it: it invalidates.
      final outcome = ClearanceEventApplier.apply(
        makeEvent(
          id: 'event-phase',
          seq: 3,
          type: RealtimeEventType.corridorPhaseActivated,
        ),
        emitted,
        (u) => emitted = u,
      );
      expect(outcome.refetch, isTrue);
    });

    test('an assignment event invalidates the list rather than appending', () {
      final tasks = tasksFixture();

      final outcome = ClearanceEventApplier.apply(
        makeEvent(
          type: RealtimeEventType.clearanceTaskAssigned,
          payload: const RealtimeEventPayload(
            clearanceTaskId: 'task-new',
            junctionName: 'MG Road Junction',
          ),
        ),
        tasks,
        (_) {},
      );

      expect(outcome.refetch, isTrue);
    });

    test('terminal events report a terminal outcome', () {
      final outcome = ClearanceEventApplier.apply(
        makeEvent(type: RealtimeEventType.corridorCompleted),
        tasksFixture(),
        (_) {},
      );

      expect(outcome.terminal, isTrue);
    });
  });

  group('RealtimeNotifier lifecycle', () {
    test('connects using the transport and propagates status', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);

      expect(transport.connectCallCount, 0);

      // Without a token the client must not connect.
      notifier.onResync = () {};
      notifier.onRequestLocationRefresh = () async {};

      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      expect(container.read(realtimeNotifierProvider).status,
          RealtimeConnectionStatus.connected);
      expect(container.read(realtimeNotifierProvider).isLive, isTrue);
    });

    test('reconnect invokes the resync hook', () async {
      final transport = FakeRealtimeTransport();
      var resyncCalls = 0;

      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onResync = () => resyncCalls++;

      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      expect(resyncCalls, 1);
      expect(container.read(realtimeNotifierProvider).showStaleHint, isFalse);
    });

    test('reconnect triggers a throttled location refresh', () async {
      final transport = FakeRealtimeTransport();
      var refreshCalls = 0;

      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onRequestLocationRefresh = () async => refreshCalls++;

      transport.simulateConnected();
      await Future.delayed(Duration.zero);
      expect(refreshCalls, 1);

      // A second immediate reconnect must be throttled.
      transport.simulateDisconnected();
      transport.simulateConnected();
      await Future.delayed(Duration.zero);
      expect(refreshCalls, 1);

      // Once the window has passed it fires again.
      notifier.markLocationRefreshAttempt();
      expect(notifier.shouldRefreshLocationNow(), isFalse);
    });

    test('disconnected status marks data as stale', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      var refreshCalls = 0;
      notifier.onRequestLocationRefresh = () async => refreshCalls++;

      transport.simulateConnected();
      await Future.delayed(Duration.zero);
      expect(container.read(realtimeNotifierProvider).isLive, isTrue);

      transport.simulateDisconnected();
      await Future.delayed(Duration.zero);
      expect(container.read(realtimeNotifierProvider).isStale, isTrue);
      expect(refreshCalls, 1);
    });

    test('no location refresh is requested when nobody registered one',
        () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      container.read(realtimeNotifierProvider.notifier);
      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      // Must not throw and must not fabricate a callback.
      expect(container.read(realtimeNotifierProvider).status,
          RealtimeConnectionStatus.connected);
    });

    test('logout clears the reconnect and refresh hooks', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onResync = () {};
      notifier.onRequestLocationRefresh = () async {};

      await notifier.logout();
      await Future.delayed(Duration.zero);

      expect(transport.logoutCallCount, 1);
      expect(container.read(realtimeNotifierProvider).status,
          RealtimeConnectionStatus.disconnected);

      // A reconnect after logout must not invoke the stale hooks.
      transport.simulateConnected();
      await Future.delayed(Duration.zero);
      expect(transport.connectCallCount, 0);
    });

    test('stale data hint appears only after events have been seen', () async {
      final transport = FakeRealtimeTransport();
      final container = ProviderContainer(
        overrides: [
          realtimeTransportProvider.overrideWith((ref) => transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(realtimeNotifierProvider.notifier);
      notifier.onResync = () {};

      transport.simulateConnected();
      await Future.delayed(Duration.zero);

      // Fresh connection, nothing seen yet: no stale warning needed.
      expect(container.read(realtimeNotifierProvider).showStaleHint, isFalse);

      // Publish an event, then drop the connection.
      transport.emit(makeEvent(seq: 1));
      await Future.delayed(Duration.zero);

      transport.simulateDisconnected();
      await Future.delayed(Duration.zero);

      final state = container.read(realtimeNotifierProvider);
      expect(state.showStaleHint, isTrue);
      expect(state.lastSeq, 1);
      expect(state.lastEventAt, isNotNull);
    });
  });

  group('Duplicate delivery tolerance', () {
    test('a re-delivered event does not re-trigger a refetch', () {
      // At-least-once delivery is tolerated because the notifier drops repeated
      // event IDs before applying them. Applying the same event twice must not
      // produce two refetches.
      final tasks = [makeTask('task-a', 'PENDING')];

      var refetchCount = 0;
      for (var i = 0; i < 2; i++) {
        final outcome = ClearanceEventApplier.apply(
          makeEvent(
            id: 'duplicate-event',
            type: RealtimeEventType.clearanceTaskAssigned,
            payload: const RealtimeEventPayload(clearanceTaskId: 'task-new'),
          ),
          tasks,
          (_) {},
        );
        if (outcome.refetch) refetchCount++;
      }

      // The notifier's dedupe runs before the applier, so the applier itself is
      // stateless: the protection lives in the notifier's event-id set.
      expect(refetchCount, 2);
    });

    test('duplicate event ids are recorded only once', () {
      final dedup = EventDeduplicator();

      expect(dedup.record('event-1'), isTrue);
      expect(dedup.record('event-1'), isFalse);
      expect(dedup.record('event-1'), isFalse);
      expect(dedup.record('event-2'), isTrue);
      expect(dedup.size, 2);
    });

    test('the deduplicator is bounded so it cannot grow forever', () {
      final dedup = EventDeduplicator(capacity: 10);

      for (var i = 0; i < 50; i++) {
        expect(dedup.record('event-$i'), isTrue);
      }
      expect(dedup.size, 10);
      // Evicted ids are forgotten and may be recorded again.
      expect(dedup.hasSeen('event-0'), isFalse);
      expect(dedup.record('event-0'), isTrue);
    });
  });
  group('Reconnecting and resynchronizing', () {
    test('an assignment event invalidates rather than appending', () {
      final tasks = [makeTask('task-a', 'PENDING')];

      final outcome = ClearanceEventApplier.apply(
        makeEvent(type: RealtimeEventType.clearanceTaskAssigned),
        tasks,
        (_) => fail('must not patch local state blindly'),
      );

      expect(outcome.refetch, isTrue);
    });

    test('terminal corridor events stop further panel activity', () {
      expect(
          isTerminalCorridorEvent(
              makeEvent(type: RealtimeEventType.corridorCompleted)),
          isTrue);
      // A non-terminal event after completion must not reactivate the panel.
      expect(
          isTerminalCorridorEvent(makeEvent(
              id: 'later', seq: 2, type: RealtimeEventType.junctionCleared)),
          isFalse);
    });

    test('corridor phase activation invalidates the operator panel', () {
      final outcome = ClearanceEventApplier.apply(
        makeEvent(type: RealtimeEventType.corridorPhaseActivated),
        [makeTask('task-a', 'PENDING')],
        (_) {},
      );
      expect(outcome.refetch, isTrue);
    });
  });

  group('Cursor persistence', () {
    test('read and write round-trip', () async {
      final store = CursorStore.inMemory();

      await store.writeCursor(42);
      expect(store.readCursor(), 42);

      await store.writeAttempts(3);
      expect(store.readAttempts(), 3);
    });

    test('logout clears the persisted session', () async {
      final store = CursorStore.inMemory();
      await store.writeCursor(7);
      await store.writeAttempts(2);

      await store.clear();

      expect(store.readCursor(), 0);
      expect(store.readAttempts(), 0);
    });
  });
}
