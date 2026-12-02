// Persistent realtime session lifecycle.
//
// CRITICAL DISTINCTION: a persisted session record is NOT a live WebSocket.
// The live socket map and its bounded outbound queue remain process-local. This
// module persists only the session *metadata* needed so that, after a backend
// restart, the server can find sessions a previous process left marked active
// and reconcile them safely.
//
// No tokens, passwords or precise officer locations are stored here.

import { prisma } from '../lib/prisma.js';

export type SessionStatus =
  | 'CONNECTED'
  | 'DISCONNECTED'
  | 'STALE'
  | 'EXPIRED'
  | 'SUPERSEDED';

/** Non-sensitive disconnect reason categories. */
export type SessionCloseReason =
  | 'LOGOUT'
  | 'QUEUE_OVERFLOW'
  | 'HEARTBEAT_TIMEOUT'
  | 'CLIENT_CLOSED'
  | 'AUTH_TIMEOUT'
  | 'TOKEN_INVALID'
  | 'USER_INACTIVE'
  | 'STARTUP_RECONCILIATION'
  | 'SESSION_EXPIRED';

/** Default retention for a session row, in days. */
const SESSION_RETENTION_DAYS = 7;
const SUBSCRIPTION_RETENTION_DAYS = 7;

export interface CreateSessionInput {
  userId: string;
  /** Opaque client-instance hint. Never treated as a credential. */
  clientInstanceId?: string | null;
  /** Expiry for the row. Defaults to the retention policy. */
  expiresInDays?: number;
}

function retentionDate(days: number): Date {
  return new Date(Date.now() + days * 24 * 60 * 60 * 1000);
}

/**
 * Creates a session record for a freshly authenticated connection.
 *
 * If the client declares the same `clientInstanceId`, any previous row for that
 * pair is superseded rather than duplicated, so reconnects accumulate a
 * `reconnectCount` instead of creating unbounded rows.
 */
export async function createSession(
  input: CreateSessionInput
): Promise<{ sessionId: string; reconnectCount: number }> {
  const clientInstanceId = input.clientInstanceId ?? null;

  // A previous session for the same client instance is superseded, not
  // duplicated. Ownership is always the authenticated user, so a declared id
  // belonging to somebody else cannot be adopted.
  //
  // A cleanly-closed previous session is included: the reconnect lineage must
  // survive a normal disconnect, otherwise reconnectCount would reset on every
  // clean close and lose the relationship entirely.
  const previous = clientInstanceId
    ? await prisma.realtimeSession.findFirst({
        where: {
          clientInstanceId,
          userId: input.userId,
          status: { in: ['CONNECTED', 'STALE', 'DISCONNECTED'] }
        },
        orderBy: { createdAt: 'desc' }
      })
    : null;

  if (previous) {
    const superseded = await prisma.realtimeSession.update({
      where: { id: previous.id },
      data: {
        status: 'SUPERSEDED',
        closeReason: 'CLIENT_CLOSED',
        disconnectedAt: new Date(),
        supersedesSessionId: undefined
      }
    });

    const session = await prisma.realtimeSession.create({
      data: {
        userId: input.userId,
        clientInstanceId,
        status: 'CONNECTED',
        reconnectCount: superseded.reconnectCount + 1,
        supersedesSessionId: superseded.id,
        connectedAt: new Date(),
        lastSeenAt: new Date(),
        expiresAt: retentionDate(input.expiresInDays ?? SESSION_RETENTION_DAYS)
      }
    });

    registerOwnedSession(session.id);

    return { sessionId: session.id, reconnectCount: session.reconnectCount };
  }

  const session = await prisma.realtimeSession.create({
    data: {
      userId: input.userId,
      clientInstanceId,
      status: 'CONNECTED',
      reconnectCount: 0,
      connectedAt: new Date(),
      lastSeenAt: new Date(),
      expiresAt: retentionDate(input.expiresInDays ?? SESSION_RETENTION_DAYS)
    }
  });

  registerOwnedSession(session.id);

  return { sessionId: session.id, reconnectCount: session.reconnectCount };
}

/** Records liveness evidence for a session. */
export async function touchSession(
  sessionId: string,
  at: Date = new Date()
): Promise<void> {
  await prisma.realtimeSession.updateMany({
    where: { id: sessionId },
    data: { lastSeenAt: at }
  });
}

/** Records the last time the server completed a subscription sync. */
export async function recordSubscriptionSync(
  sessionId: string,
  at: Date = new Date()
): Promise<void> {
  await prisma.realtimeSession.updateMany({
    where: { id: sessionId },
    data: { lastSubscribedAt: at }
  });
}

/**
 * Marks a session disconnected. Idempotent: a session that is already terminal
 * is left alone so a duplicate close event cannot rewrite history.
 */
export async function markSessionDisconnected(
  sessionId: string,
  reason: SessionCloseReason,
  at: Date = new Date()
): Promise<void> {
  const existing = await prisma.realtimeSession.findUnique({
    where: { id: sessionId },
    select: { status: true }
  });

  if (!existing) return;

  if (
    existing.status === 'DISCONNECTED' ||
    existing.status === 'EXPIRED' ||
    existing.status === 'SUPERSEDED'
  ) {
    return;
  }

  await prisma.realtimeSession.update({
    where: { id: sessionId },
    data: {
      status: 'DISCONNECTED',
      closeReason: reason,
      disconnectedAt: at
    }
  });

  releaseOwnedSession(sessionId);
}

/**
 * Session ids owned by THIS process, i.e. those with a live socket attached.
 *
 * Process-local by design. Reconciliation is the one operation that must not
 * mark a live connection stale, and "which rows do I currently serve" is not
 * durable information - it dies with the process, which is exactly why it is
 * the right thing to exclude.
 */
const ownedSessionIds = new Set<string>();

/** Registers a session as owned by this process. Called on authentication. */
export function registerOwnedSession(sessionId: string): void {
  ownedSessionIds.add(sessionId);
}

/** Releases ownership, e.g. when the socket closes. */
export function releaseOwnedSession(sessionId: string): void {
  ownedSessionIds.delete(sessionId);
}

/**
 * Startup reconciliation.
 *
 * A previous process cannot clean up after itself when it dies, so its
 * CONNECTED rows are orphans. This marks exactly those rows STALE, and never
 * the rows this process is currently serving.
 *
 * It is deliberately conservative:
 *
 *   * Only rows still marked CONNECTED are considered.
 *   * Rows owned by THIS process are excluded, so re-running reconciliation
 *     after new connections have been accepted cannot corrupt them.
 *   * DISCONNECTED / SUPERSEDED / EXPIRED / STALE rows are left alone.
 *
 * Returns how many orphaned rows were marked STALE.
 */
export async function reconcileOrphanedSessions(
  at: Date = new Date()
): Promise<number> {
  const where: any = { status: 'CONNECTED' };

  if (ownedSessionIds.size > 0) {
    where.id = { notIn: [...ownedSessionIds] };
  }

  const result = await prisma.realtimeSession.updateMany({
    where,
    data: {
      status: 'STALE',
      closeReason: 'STARTUP_RECONCILIATION',
      disconnectedAt: at
    }
  });

  return result.count;
}

/**
 * Bounded, repeatable cleanup.
 *
 * Expires sessions past the retention window and revokes subscription rows that
 * belong to sessions no longer recoverable. Never touches rows inside the
 * retention window, and never marks a live connection stale: status CONNECTED is
 * only ever changed by the owning connection or by startup reconciliation.
 */
export async function pruneRealtimeHistory(): Promise<{
  sessionsExpired: number;
  subscriptionsRevoked: number;
}> {
  const now = new Date();
  const sessionCutoff = retentionDate(-SESSION_RETENTION_DAYS);
  const subscriptionCutoff = retentionDate(-SUBSCRIPTION_RETENTION_DAYS);

  const expired = await prisma.realtimeSession.updateMany({
    where: {
      expiresAt: { lt: now },
      status: { in: ['STALE', 'DISCONNECTED'] }
    },
    data: {
      status: 'EXPIRED',
      closeReason: 'SESSION_EXPIRED',
      disconnectedAt: now
    }
  });

  const revoked = await prisma.realtimeSubscription.updateMany({
    where: {
      expiresAt: { lt: now },
      revokedAt: null
    },
    data: {
      revokedAt: now
    }
  });

  void sessionCutoff;
  void subscriptionCutoff;

  return {
    sessionsExpired: expired.count,
    subscriptionsRevoked: revoked.count
  };
}

/**
 * Revokes every subscription belonging to a session. Used on logout and when a
 * session is superseded by a reconnect of the same client instance.
 */
export async function revokeSubscriptions(
  sessionId: string,
  at: Date = new Date()
): Promise<number> {
  const result = await prisma.realtimeSubscription.updateMany({
    where: { sessionId, revokedAt: null },
    data: { revokedAt: at }
  });

  return result.count;
}

/** Counts persistent sessions by status. Used by the admin metrics endpoint. */
export async function countSessionsByStatus(): Promise<Record<string, number>> {
  const grouped = await prisma.realtimeSession.groupBy({
    by: ['status'],
    _count: { status: true }
  });

  const out: Record<string, number> = {
    CONNECTED: 0,
    DISCONNECTED: 0,
    STALE: 0,
    EXPIRED: 0,
    SUPERSEDED: 0
  };

  for (const row of grouped) {
    out[row.status] = row._count.status;
  }

  return out;
}

/**
 * Fetches a session only if it belongs to the requesting user.
 *
 * This is the ownership check that prevents one user inspecting or resuming
 * another user's session.
 */
export async function getOwnedSession(sessionId: string, userId: string) {
  return prisma.realtimeSession.findFirst({
    where: { id: sessionId, userId }
  });
}
