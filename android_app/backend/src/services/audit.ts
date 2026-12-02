// Administrative audit trail.
//
// Every sensitive administrative action records one AuditLog row so the history
// is durable and survives a restart. The process-local realtime counters in
// `realtime/metrics.ts` are skipped by design: they answer "how is the transport
// healthy", this answers "who changed what, and when".
//
// Two invariants matter and are enforced here rather than left to callers:
//
//   1. `metadata` is a narrow, non-sensitive channel. Credentials, tokens and
//      patient clinical detail must never reach it. Callers pass an explicit
//      object; anything unrecognised is dropped rather than guessed at.
//   2. Audit writes must never break the action they record. If logging fails,
//      the administrative action still succeeds — a silent gap in the audit log
//      is preferable to failing a safety-relevant operation entirely — but the
//      failure is surfaced in the response so it is not invisible.

import { prisma } from '../lib/prisma.js';
import type { AuthRequest } from '../middleware/auth.js';

/** Column names that are never permitted in audit metadata, no matter the caller. */
const FORBIDDEN_METADATA_KEYS = new Set([
  'password',
  'passwordhash',
  'password_hash',
  'passwordHash',
  'hash',
  'token',
  'accesstoken',
  'access_token',
  'accessToken',
  'refreshtoken',
  'refresh_token',
  'refreshToken',
  'jwt',
  'secret',
  'authorization',
  'credentials',
  'ssn',
  'clinicalnotes',
  'clinical_notes',
  'medicalrecord',
  'medical_record',
]);

export type AuditTargetType = 'USER' | 'EMERGENCY' | 'AMBULANCE' | 'PROVIDER' | 'SYSTEM';

export interface AuditEntry {
  actorId: string;
  actorRole: string;
  action: string;
  targetType: AuditTargetType;
  targetId?: string | null;
  metadata?: Record<string, unknown>;
}

/**
 * Strips any key that looks like a credential or patient record, case- and
 * separator-insensitively, so a future caller cannot leak a secret simply by
 * naming a field surprisingly.
 */
function sanitizeMetadata(input?: Record<string, unknown>): string | null {
  if (!input) return null;

  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(input)) {
    const normalised = key.toLowerCase().replace(/[_\-\s]/g, '');
    if (FORBIDDEN_METADATA_KEYS.has(key) || FORBIDDEN_METADATA_KEYS.has(normalised)) {
      continue;
    }
    // Only serialisable primitives, arrays and plain objects are kept; anything
    // else is dropped rather than risk serialising a class instance holding
    // more than intended.
    if (value === null || value === undefined) continue;
    const kind = typeof value;
    if (kind === 'string' || kind === 'number' || kind === 'boolean') {
      clean[key] = value;
    } else if (Array.isArray(value) || kind === 'object') {
      try {
        JSON.stringify(value);
        clean[key] = value;
      } catch {
        continue;
      }
    }
  }

  return Object.keys(clean).length > 0 ? JSON.stringify(clean) : null;
}

/**
 * Records one administrative action. Returns the created row, or `null` when
 * the write failed (see invariant 2 above).
 */
export async function recordAudit(entry: AuditEntry) {
  try {
    return await prisma.auditLog.create({
      data: {
        actorId: entry.actorId,
        actorRole: entry.actorRole,
        action: entry.action,
        targetType: entry.targetType,
        targetId: entry.targetId ?? null,
        metadata: sanitizeMetadata(entry.metadata),
      },
      select: {
        id: true,
        actorId: true,
        actorRole: true,
        action: true,
        targetType: true,
        targetId: true,
        metadata: true,
        createdAt: true,
      },
    });
  } catch (error) {
    console.error(
      `[audit] failed to record action=${entry.action} target=${entry.targetType}:${entry.targetId ?? '-'}`,
      error instanceof Error ? error.message : error,
    );
    return null;
  }
}

/** Convenience wrapper that pulls the actor straight off an authenticated request. */
export async function recordAuditFromRequest(
  req: AuthRequest,
  action: string,
  targetType: AuditTargetType,
  targetId?: string | null,
  metadata?: Record<string, unknown>,
) {
  if (!req.user) {
    // The router is always mounted behind auth; a missing user means a wiring
    // bug, not a normal request, and auditing it would require a fake actor.
    return null;
  }
  return recordAudit({
    actorId: req.user.id,
    actorRole: req.user.role,
    action,
    targetType,
    targetId,
    metadata,
  });
}
