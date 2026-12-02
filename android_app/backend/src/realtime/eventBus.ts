// Durable outbox + in-process real-time event bus.
//
// Publication guarantees:
//   * `recordEvent` is only ever called INSIDE the caller's database
//     transaction, so a domain change and its event commit atomically.
//   * `publishOutbox` is called AFTER the transaction resolves. If the
//     transaction throws, nothing is ever published - a failed transaction can
//     never emit a success event.
//   * Delivery failures are swallowed after the change is committed: a dead
//     socket never rolls back a persisted clearance.
//   * The outbox row also acts as the replay cursor for reconnecting clients.
//
// This is at-least-once delivery. Consumers must tolerate duplicates, which is
// why every envelope carries a stable `eventId` for deduplication.

import { EventEmitter } from 'node:events';
import { prisma } from '../lib/prisma.js';
import { randomUUID } from 'node:crypto';
import { REALTIME_EVENT_TYPES } from './eventTypes.js';
import type {
  EmitEventInput,
  RealtimeEventEnvelope,
  RealtimeEventType
} from './eventCatalog.js';

export interface OutboxEntry {
  id: string;
  seq: number;
}

/** Allocates the next cursor value inside the caller's transaction. */
async function nextSeq(tx: any): Promise<number> {
  const row = await tx.eventOutbox.findFirst({
    orderBy: { seq: 'desc' },
    select: { seq: true }
  });
  return (row?.seq ?? 0) + 1;
}

/**
 * Records an event inside an open transaction.
 *
 * MUST be called with the transaction client. The returned entry is later passed
 * to {@link publishOutbox} once the transaction has committed.
 */
export async function recordEvent(
  tx: any,
  input: EmitEventInput
): Promise<OutboxEntry> {
  if (!REALTIME_EVENT_TYPES.has(input.eventType)) {
    throw new Error(`Unknown realtime event type: ${input.eventType}`);
  }

  const id = randomUUID();
  const seq = await nextSeq(tx);

  await tx.eventOutbox.create({
    data: {
      id,
      seq,
      eventType: input.eventType,
      schemaVersion: 1,
      officerId: input.officerId ?? null,
      emergencyId: input.emergencyId ?? null,
      operatorId: input.operatorId ?? null,
      role: input.role ?? null,
      payload: JSON.stringify(input.payload),
      publishedAt: null
    }
  });

  return { id, seq };
}

/**
 * Publishes events that were recorded in a now-committed transaction.
 *
 * Marks the rows published and emits them onto the in-process bus. Safe to call
 * with an empty list. Never throws: delivery problems must not surface as
 * domain errors after the change is already durable.
 */
export async function publishOutbox(entries: OutboxEntry[]): Promise<void> {
  if (entries.length === 0) return;

  try {
    const now = new Date();

    await prisma.eventOutbox.updateMany({
      where: { id: { in: entries.map(e => e.id) } },
      data: { publishedAt: now }
    });

    const rows = await prisma.eventOutbox.findMany({
      where: { id: { in: entries.map(e => e.id) } },
      orderBy: { seq: 'asc' }
    });

    for (const row of rows) {
      const envelope = toEnvelope(row);
      realtimeBus.emit('event', envelope);
      realtimeBus.emit(row.eventType, envelope);
    }
  } catch (error) {
    // The domain change is already committed; a delivery failure must not
    // propagate to the caller as an operation failure.
    console.error('realtime: failed to publish outbox events', error);
  }
}

/** Converts a persisted outbox row into the wire envelope. Clamped, never throws. */
export function toEnvelope(row: any): RealtimeEventEnvelope {
  let payload: Record<string, unknown> = {};
  try {
    payload = JSON.parse(row.payload ?? '{}');
  } catch {
    payload = {};
  }

  return {
    eventId: row.id,
    eventType: row.eventType as RealtimeEventType,
    schemaVersion: row.schemaVersion ?? 1,
    occurredAt: row.occurredAt.toISOString(),
    seq: row.seq,
    payload: payload as RealtimeEventEnvelope['payload']
  };
}

/**
 * Replays every event the given user is authorized to see, newer than `cursor`.
 * Used to resynchronize a reconnecting client instead of relying on delivery
 * during the gap.
 */
export async function replayForUser(
  userId: string,
  scope: {
    role: 'TRAFFIC_POLICE' | 'AMBULANCE_OPERATOR' | 'PATIENT' | 'ADMIN';
    officerId?: string | null;
    operatorId?: string | null;
    emergencyIds?: string[];
  },
  cursor: number,
  limit = 200
): Promise<{ events: RealtimeEventEnvelope[]; latestSeq: number }> {
  // ADMIN is a support role: it may replay corridor-scoped events only, and the
  // REST layer still enforces per-entity authorization. Traffic/patient detail
  // is not broadcast to admins.
  const visibility: any[] = [];

  // Only active emergencies participate. Replay must not drag in the history of
  // emergencies that are already completed or cancelled, which would resurrect
  // stale state for a client that has moved on.
  const activeEmergencyIds =
    (scope.emergencyIds ?? []).length > 0
      ? (
          await prisma.emergency.findMany({
            where: {
              id: { in: scope.emergencyIds },
              status: { notIn: ['COMPLETED', 'CANCELLED'] }
            },
            select: { id: true }
          })
        ).map((e) => e.id)
      : [];

  if (scope.role === 'TRAFFIC_POLICE' && scope.officerId) {
    visibility.push({ officerId: scope.officerId });
  }

  if (scope.role === 'ADMIN') {
    // Support role: coordination and authorized location records only. The
    // per-event check in `isVisibleTo` still decides which of these reach a
    // given connection, and traffic/patient detail is excluded there.
    visibility.push({ role: 'ADMIN' });
  }

  if (
    (scope.role === 'AMBULANCE_OPERATOR' || scope.role === 'PATIENT') &&
    activeEmergencyIds.length > 0
  ) {
    // EventOutbox has no relation to Emergency, so filtering by the derived
    // active-emergency set is both the authorization check and the way stale
    // history is excluded.
    visibility.push({ emergencyId: { in: activeEmergencyIds } });
  }

  if (visibility.length === 0) {
    return { events: [], latestSeq: cursor };
  }

  const rows = await prisma.eventOutbox.findMany({
    where: {
      seq: { gt: cursor },
      OR: visibility
    },
    orderBy: { seq: 'asc' },
    take: limit
  });

  const latest = await prisma.eventOutbox.findFirst({
    orderBy: { seq: 'desc' },
    select: { seq: true }
  });

  return {
    events: rows.map(toEnvelope),
    latestSeq: latest?.seq ?? cursor
  };
}

/** Highest persisted cursor across all events. */
export async function latestSeq(): Promise<number> {
  const row = await prisma.eventOutbox.findFirst({
    orderBy: { seq: 'desc' },
    select: { seq: true }
  });
  return row?.seq ?? 0;
}

/**
 * Deletes outbox rows older than `maxAgeDays`, keeping at least
 * `keepMinimum` recent rows so a briefly-disconnected client still has a
 * replay window. Basis of the documented retention policy.
 */
export async function pruneOutbox(
  maxAgeDays = 7,
  keepMinimum = 500
): Promise<number> {
  const cutoff = new Date(Date.now() - maxAgeDays * 24 * 60 * 60 * 1000);

  const newest = await prisma.eventOutbox.findFirst({
    orderBy: { seq: 'desc' },
    select: { seq: true }
  });

  const floor = (newest?.seq ?? 0) - keepMinimum;

  if (floor <= 0) return 0;

  const result = await prisma.eventOutbox.deleteMany({
    where: {
      occurredAt: { lt: cutoff },
      seq: { lt: floor }
    }
  });

  return result.count;
}

export const realtimeBus = new EventEmitter();

// A busy corridor can emit many events; keep the listener list unbounded but
// guard against a runaway synchronous fan-out warning.
realtimeBus.setMaxListeners(0);
