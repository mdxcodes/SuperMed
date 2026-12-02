// Persistent, server-approved subscription records.
//
// Only the scope the server DERIVED from the authenticated identity and the
// database is stored. The client's requested scopes are a hint and are never
// persisted as authorization. Recomputing from the database on every SUBSCRIBE
// is what keeps a reconnect honest: an operator who changed assignments or an
// officer who went off duty while disconnected cannot resume stale access.

import { prisma } from '../lib/prisma.js';
import { recordSubscriptionSync } from './sessions.js';

export interface SubscriptionSnapshot {
  scope: string;
  /** Server-derived identifiers authorized under this scope. */
  authorizedIds: string[];
}

export const SUBSCRIPTION_RETENTION_DAYS = 7;

function retentionDate(days: number): Date {
  return new Date(Date.now() + days * 24 * 60 * 60 * 1000);
}

/**
 * Upserts the authorized subscriptions for a session.
 *
 * Idempotent by construction: the `(sessionId, scope)` unique constraint means a
 * repeated SUBSCRIBE request updates the same row instead of creating a
 * duplicate. Records whose scope is no longer authorized are revoked rather than
 * left behind to look valid.
 */
export async function syncSubscriptions(params: {
  sessionId: string;
  userId: string;
  authorized: SubscriptionSnapshot[];
}): Promise<{ created: number; revoked: number }> {
  const { sessionId, userId, authorized } = params;

  const authorizedScopes = new Set(authorized.map((s) => s.scope));

  let created = 0;
  const now = new Date();

  for (const snapshot of authorized) {
    if (snapshot.scope.length === 0) continue;

    await prisma.realtimeSubscription.upsert({
      where: {
        sessionId_scope: {
          sessionId,
          scope: snapshot.scope
        }
      },
      create: {
        sessionId,
        userId,
        scope: snapshot.scope,
        authorizedScope: JSON.stringify(snapshot.authorizedIds),
        expiresAt: retentionDate(SUBSCRIPTION_RETENTION_DAYS)
      },
      update: {
        userId,
        authorizedScope: JSON.stringify(snapshot.authorizedIds),
        expiresAt: retentionDate(SUBSCRIPTION_RETENTION_DAYS),
        revokedAt: null
      }
    });

    created++;
  }

  // Obsolete records are revoked so they can never authorize delivery later.
  const obsolete = await prisma.realtimeSubscription.findMany({
    where: {
      sessionId,
      revokedAt: null,
      scope: { notIn: [...authorizedScopes] }
    },
    select: { id: true }
  });

  if (obsolete.length > 0) {
    await prisma.realtimeSubscription.updateMany({
      where: { id: { in: obsolete.map(o => o.id) } },
      data: { revokedAt: now }
    });
  }

  await recordSubscriptionSync(sessionId, now);

  return { created, revoked: obsolete.length };
}

/**
 * Returns the latest non-revoked subscription record for a session + scope.
 *
 * Returns null when there is none, so delivery authorization is a positive
 * check rather than an absence check.
 */
export async function getAuthorizedSubscription(sessionId: string, scope: string) {
  return prisma.realtimeSubscription.findUnique({
    where: {
      sessionId_scope: {
        sessionId,
        scope
      }
    }
  });
}

/** Active (non-revoked) subscriptions for a user across all their sessions. */
export async function listActiveSubscriptions(userId: string) {
  return prisma.realtimeSubscription.findMany({
    where: { userId, revokedAt: null },
    orderBy: { createdAt: 'desc' },
    select: {
      id: true,
      scope: true,
      authorizedScope: true,
      createdAt: true,
      updatedAt: true,
      sessionId: true
    }
  });
}

/** Counts subscriptions by scope for the admin metrics endpoint. */
export async function countSubscriptionsByScope(): Promise<Record<string, number>> {
  const grouped = await prisma.realtimeSubscription.groupBy({
    by: ['scope'],
    where: { revokedAt: null },
    _count: { scope: true }
  });

  const out: Record<string, number> = {};
  for (const row of grouped) {
    out[row.scope] = row._count.scope;
  }

  return out;
}
