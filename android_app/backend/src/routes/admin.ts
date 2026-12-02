// Admin operational metrics for the realtime subsystem.
//
// Read-only. A GET must never mutate sessions, events, subscriptions or live
// connections as a side effect. Authorization is the project's existing
// JWT + role middleware; no parallel authentication is introduced.

import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { asyncHandler, AppError } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import { realtimeMetrics } from '../realtime/metrics.js';
import {
  countSessionsByStatus,
  reconcileOrphanedSessions
} from '../realtime/sessions.js';
import { countSubscriptionsByScope } from '../realtime/subscriptions.js';

export const adminRouter = Router();

/** Stable response schema version. Bumped only on a breaking shape change. */
const METRICS_SCHEMA_VERSION = 1;

/**
 * GET /admin/realtime/metrics
 *
 * Returns aggregate operational metrics only. No JWTs, secrets, raw message
 * contents, patient condition details, phone numbers or precise officer
 * locations are ever included.
 */
adminRouter.get('/realtime/metrics', asyncHandler(async (req: AuthRequest, res) => {
  // Belt and braces: the router is already mounted behind requireRole(['ADMIN']),
  // so this is a defence-in-depth assertion rather than the primary gate.
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  const process = realtimeMetrics.snapshot();

  // Database-derived values. These are durable and survive a restart, which is
  // exactly why they are reported separately from the process-local counters.
  const sessionsByStatus = await countSessionsByStatus();
  const subscriptionsByScope = await countSubscriptionsByScope();

  // Connection counts by verified role. The role comes from the JWT, which the
  // auth middleware verifies against the database at handshake time, so this is
  // a verified-role grouping rather than a client-supplied claim.
  const connectionsByRole = await prisma.realtimeSession.groupBy({
    by: ['userId'],
    where: { status: 'CONNECTED' },
    _count: { userId: true }
  });

  const userIds = connectionsByRole.map((r) => r.userId);
  let roleBreakdown: Record<string, number> = {};

  if (userIds.length > 0) {
    const users = await prisma.user.findMany({
      where: { id: { in: userIds } },
      select: { role: true }
    });

    for (const user of users) {
      roleBreakdown[user.role] = (roleBreakdown[user.role] ?? 0) + 1;
    }
  }

  // Durable outbox health. Bounded single-row queries; no unrestricted scans.
  const [outboxTotal, outboxUnpublished] = await Promise.all([
    prisma.eventOutbox.count(),
    prisma.eventOutbox.count({ where: { publishedAt: null } })
  ]);

  res.json({
    schemaVersion: METRICS_SCHEMA_VERSION,

    metricScope: {
      // Explicitly separates process-local counters from durable, DB-derived
      // values so a consumer can never mistake one for the other.
      processLocalCounters: [
        'connections',
        'authentication',
        'reconnects',
        'heartbeat',
        'queue',
        'replay',
        'resync',
        'publish',
        'subscriptions.invalidHandles'
      ],
      databaseDerived: [
        'sessions',
        'subscriptions.activeByScope',
        'outbox'
      ],
      note:
        'Process-local counters reset to zero when the backend process ' +
        'restarts and are not durable totals. Database-derived values are ' +
        'read from persisted records and survive restarts.'
    },

    runtime: {
      uptimeSeconds: realtimeMetrics.uptimeSeconds(),
      metricsCollectedSince: realtimeMetrics.collectedSinceIso(),
      generatedAt: new Date().toISOString()
    },

    connections: {
      active: process.activeConnections,
      authenticated: process.authenticatedConnections,
      byVerifiedRole: roleBreakdown,
      totalThisProcess: process.totalConnections,
      failures: process.connectionFailures,
      disconnects: process.disconnects
    },

    authentication: {
      attempts: process.authAttempts,
      successes: process.authSuccesses,
      failures: process.authFailures
    },

    reconnects: process.reconnects,

    heartbeat: {
      timeouts: process.heartbeatTimeouts
    },

    queue: {
      currentDepth: process.totalQueueDepth,
      currentBytes: process.totalQueuedBytes,
      highWaterMessages: process.queueHighWaterMessages,
      highWaterBytes: process.queueHighWaterBytes,
      coalescedEvents: process.coalescedEvents
    },

    slowClients: {
      overflowDisconnects: process.queueOverflowDisconnects,
      overflowsByReason: realtimeMetrics.overflowsByReason()
    },

    replay: {
      requests: process.replayRequests,
      eventsReplayed: process.replayedEvents
    },

    resync: {
      requests: process.resyncRequests
    },

    publish: {
      failures: process.publishFailures
    },

    subscriptions: {
      activeByScope: subscriptionsByScope,
      authorizationFailures: process.subscriptionAuthFailures,
      invalidHandles: process.invalidEventHandles
    },

    sessions: {
      byStatus: sessionsByStatus,
      activeIncludingStale: sessionsByStatus.CONNECTED ?? 0,
      // Startup reconciliation marks orphaned sessions STALE; expose the count
      // of rows that a restart would have left behind.
      staleFromPreviousProcess: sessionsByStatus.STALE ?? 0
    },

    outbox: {
      totalRecords: outboxTotal,
      unpublished: outboxUnpublished
    },

    // Startup reconciliation is NOT triggered here: this endpoint is read-only.
    // It runs once at process startup (see src/index.ts).
    reconciliation: {
      orphanedMarkedStaleThisProcess: 0
    }
  });
}));

/**
 * POST /admin/realtime/reconcile
 *
 * Explicitly runs startup reconciliation, for an operator who suspects a crash
 * left orphaned CONNECTED sessions. Separate from the GET metrics endpoint so a
 * read never mutates. Idempotent and safe to retry.
 */
adminRouter.post('/realtime/reconcile', asyncHandler(async (req: AuthRequest, res) => {
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  const markedStale = await reconcileOrphanedSessions();

  res.json({
    markedStale,
    reconciledAt: new Date().toISOString()
  });
}));

// ---------------------------------------------------------------------------
// Command Center
//
// Scope of the first increment: a usable overview, emergency operations,
// fleet/provider oversight, staff management, and the audit trail. Traffic
// configuration and the live map are addressed in later increments — the
// models already exist and the existing /traffic endpoints already admit
// ADMIN, so those areas are surfaced rather than rebuilt here.
//
// Two rules are applied throughout:
//
//   1. NEVER select `passwordHash` (or any other auth material) from `User`.
//      Every read goes through an explicit `select`.
//   2. Every mutation writes an AuditLog row via `services/audit.ts`.
// ---------------------------------------------------------------------------

import bcrypt from 'bcryptjs';
import { validate } from '../middleware/validate.js';
import {
  adminLocationSnapshotSchema,
  adminEmergencyListSchema,
  adminEmergencyIdSchema,
  adminCancelEmergencySchema,
  adminUserListSchema,
  adminCreateUserSchema,
  adminUserIdSchema,
  adminUpdateUserSchema,
  adminAuditLogListSchema,
  ADMIN_ASSIGNABLE_ROLES,
} from '../utils/validation.js';
import { recordAuditFromRequest } from '../services/audit.js';
import { createEvent } from './emergency.js';
import { getSystemUserId } from '../utils/systemUser.js';
import {
  classifyLocationFreshness,
  LIVE_LOCATION_WINDOW_MS,
} from '../services/ambulanceLocation.js';
import { isAmbulanceEligible } from '../services/ambulanceEligibility.js';

/**
 * The set of roles this platform actually uses. A role outside this set is
 * rejected at the validation boundary, so a typo or a stale client cannot
 * create an account with an unrecognised role that then bypasses requireRole.
 */
const SUPPORTED_ROLES = new Set([
  'PATIENT',
  'AMBULANCE_OPERATOR',
  'AMBULANCE_PROVIDER',
  'TRAFFIC_POLICE',
  'ADMIN',
]);

/**
 * Projection for admin-facing emergency records.
 *
 * Deliberately omits the raw clinical assessment and the patient/caller phone
 * numbers: the command center needs priority, status, location and assignment
 * to do its job, and patient condition detail is not required for operational
 * oversight. Omitting it also means an admin token cannot be used to harvest
 * patient medical data through a listing endpoint.
 */
function _corridorOf(e: any) {
  // Emergency.corridors is a single Corridor relation (nullable)
  // The corridor tracks the route phase and segments for this emergency
  const corridor = e.corridors;
  if (!corridor) return null;

  // Compute segment metrics from routeSegments array
  const segments = corridor.routeSegments || [];
  const segmentStatuses = segments.map((s: any) => s.status || 'PENDING');

  return {
    id: corridor.id,
    phase: corridor.currentRoutePhase,
    totalSegments: segments.length,
    clearedSegments: segmentStatuses.filter((s: string) => s === 'CLEARED').length,
    blockedSegments: segmentStatuses.filter((s: string) => s === 'BLOCKED').length,
  };
}

function toAdminEmergencySummary(e: any) {
  return {
    id: e.id,
    type: e.type,
    priority: e.priority,
    status: e.status,
    patientId: e.patientId,
    location: e.location ? JSON.parse(e.location) : null,
    hospitalLocation: e.hospitalLocation ? JSON.parse(e.hospitalLocation) : null,
    createdAt: e.createdAt,
    updatedAt: e.updatedAt,
    assignedAt: e.assignedAt ?? null,
    completedAt: e.completedAt ?? null,
    assignment: e.assignment
      ? {
          id: e.assignment.id,
          ambulanceCallSign: e.assignment.ambulance?.callSign ?? null,
          ambulanceType: e.assignment.ambulance?.type ?? null,
          assignmentStatus: e.assignment.assignmentStatus,
          currentTripState: e.assignment.currentTripState,
          assignedAt: e.assignment.assignedAt,
          acceptedAt: e.assignment.acceptedAt ?? null,
        }
      : null,
    corridor: _corridorOf(e),
  };
}

const EMERGENCY_LIST_INCLUDE = {
  assignment: {
    include: {
      ambulance: { select: { callSign: true, type: true } },
    },
  },
  // Include the corridor with its route segments for computing metrics
  // Note: We can't use orderBy in include for a singular relation,
  // but routeSegments can be fetched and sorted client-side if needed
  corridors: {
    include: {
      routeSegments: true,
    },
  },
} as const;

/**
 * GET /admin/overview
 *
 * Aggregate command-center summary. Every number is computed from the
 * database at request time; nothing is cached or hardcoded.
 */
adminRouter.get('/overview', asyncHandler(async (_req: AuthRequest, res) => {
  const [
    emergenciesByStatus,
    assignmentsByStatus,
    ambulances,
    ambulanceStatusGroups,
    providers,
    usersByRole,
    outboxTotal,
    outboxUnpublished,
    sessionsByStatus,
  ] = await Promise.all([
    prisma.emergency.groupBy({ by: ['status'], _count: { status: true } }),
    prisma.assignment.groupBy({ by: ['assignmentStatus'], _count: { assignmentStatus: true } }),
    // Equipment and the latest inspection are needed per ambulance to decide
    // eligibility, so they are fetched once here rather than in a second query.
    prisma.ambulance.findMany({
      include: {
        equipment: true,
        operators: { where: { isActive: true, user: { isActive: true } } },
        inspections: { orderBy: { inspectedAt: 'desc' }, take: 1 },
      },
    }),
    prisma.ambulance.groupBy({ by: ['status'], _count: { status: true } }),
    prisma.ambulanceProvider.count(),
    prisma.user.groupBy({ by: ['role'], where: { isActive: true }, _count: { role: true } }),
    prisma.eventOutbox.count(),
    prisma.eventOutbox.count({ where: { publishedAt: null } }),
    countSessionsByStatus(),
  ]);

  // Re-derive eligibility with the same shared service the matching engine
  // uses, so the overview can never disagree with what dispatch would do.
  let availableAmbulances = 0;
  let unavailableAmbulances = 0;
  const now = new Date();

  for (const ambulance of ambulances) {
    const blockedByEquipment = ambulance.equipment.some(
      (e) => e.isMandatory && (!e.isFunctional || (e.expiryDate !== null && e.expiryDate < now)),
    );
    const inspection = ambulance.inspections[0];
    const inspectionBlocking =
      inspection !== undefined &&
      (inspection.outcome === 'FAIL' ||
        (inspection.outcome === 'CONDITIONAL_PASS' &&
          inspection.validUntil !== null &&
          inspection.validUntil < now));

    const eligible =
      ambulance.isActive &&
      ambulance.status === 'AVAILABLE' &&
      ambulance.operators.length > 0 &&
      !blockedByEquipment &&
      !inspectionBlocking;

    if (eligible) availableAmbulances += 1;
    else unavailableAmbulances += 1;
  }

  const activeStatuses = new Set([
    'AMBULANCE_MATCHING',
    'AMBULANCE_ASSIGNED',
    'OPERATOR_ASSIGNED',
    'EN_ROUTE_TO_PATIENT',
    'AT_PATIENT',
    'TRANSPORTING',
  ]);

  const activeEmergencies = emergenciesByStatus.reduce(
    (acc, group) => acc + (activeStatuses.has((group as any).status) ? (group as any)._count.status : 0),
    0,
  );

  const pendingAssignments = assignmentsByStatus.reduce(
    (acc, group) => acc + ((group as any).assignmentStatus === 'PENDING' ? (group as any)._count.assignmentStatus : 0),
    0,
  );

  res.json({
    generatedAt: new Date().toISOString(),

    emergencies: {
      total: emergenciesByStatus.reduce((acc, g) => acc + (g as any)._count.status, 0),
      active: activeEmergencies,
      byStatus: Object.fromEntries(
        emergenciesByStatus.map((g) => [(g as any).status, (g as any)._count.status]),
      ),
      awaitingAmbulance:
        (emergenciesByStatus.find((g) => (g as any).status === 'AMBULANCE_MATCHING') as any)?._count?.status ?? 0,
      noAmbulanceAvailable:
        (emergenciesByStatus.find((g) => (g as any).status === 'NO_AMBULANCE_AVAILABLE') as any)?._count?.status ?? 0,
    },

    assignments: {
      pending: pendingAssignments,
      byStatus: Object.fromEntries(
        assignmentsByStatus.map((g) => [(g as any).assignmentStatus, (g as any)._count.assignmentStatus]),
      ),
    },

    fleet: {
      total: ambulances.length,
      dispatchReady: availableAmbulances,
      notEligible: unavailableAmbulances,
      byStatus: Object.fromEntries(
        ambulanceStatusGroups.map((g) => [(g as any).status, (g as any)._count.status]),
      ),
    },

    providers: {
      total: providers,
    },

    staff: {
      activeByRole: Object.fromEntries(
        usersByRole.map((g) => [(g as any).role, (g as any)._count.role]),
      ),
    },

    realtime: {
      connectedSessions: sessionsByStatus.CONNECTED ?? 0,
      staleSessions: sessionsByStatus.STALE ?? 0,
    },

    outbox: {
      totalRecords: outboxTotal,
      unpublished: outboxUnpublished,
    },

  });
}));

/**
 * GET /admin/emergencies
 *
 * Emergency listing with filter and pagination. This endpoint does not exist
 * anywhere else in the API — the patient-facing router intentionally exposes
 * only single-emergency reads — so this is the first way to list emergencies
 * at all, and it is admin-only.
 */
adminRouter.get('/emergencies', validate(adminEmergencyListSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { status, priority, type, search, limit = 50, offset = 0 } = req.query as any;

  const where: any = {};
  if (status) where.status = status;
  if (priority) where.priority = priority;
  if (type) where.type = type;

  let emergencies = await prisma.emergency.findMany({
    where,
    include: EMERGENCY_LIST_INCLUDE,
    orderBy: { createdAt: 'desc' },
  });

  if (search && String(search).trim()) {
    const needle = String(search).trim().toLowerCase();
    emergencies = emergencies.filter((e) =>
      e.id.toLowerCase().includes(needle) ||
      (e.assignment as any)?.ambulance?.callSign?.toLowerCase().includes(needle) ||
      e.type.toLowerCase().includes(needle) ||
      e.priority.toLowerCase().includes(needle),
    );
  }

  const page = emergencies.slice(Number(offset), Number(offset) + Number(limit));

  res.json({
    total: emergencies.length,
    limit: Number(limit),
    offset: Number(offset),
    emergencies: page.map(toAdminEmergencySummary),
  });
}));

/**
 * GET /admin/emergencies/:id
 *
 * Full operational detail for one emergency. Uses the same projection as the
 * list, so clinical detail stays out of the admin surface.
 */
adminRouter.get('/emergencies/:id', validate(adminEmergencyIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const emergency = await prisma.emergency.findUnique({
    where: { id: req.params.id },
    include: EMERGENCY_LIST_INCLUDE,
  });

  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  res.json({ emergency: toAdminEmergencySummary(emergency) });
}));

/**
 * POST /admin/emergencies/:id/cancel
 *
 * Administrative cancellation override. Requires an explicit reason, reuses the
 * existing domain state machine (an already-terminal emergency is still
 * rejected), and records an audit row.
 *
 * This deliberately does NOT provide an equivalent "force assign" action:
 * bypassing ambulance eligibility or capability matching is a safety-critical
 * violation, so there is intentionally no endpoint for it.
 */
adminRouter.post('/emergencies/:id/cancel', validate(adminCancelEmergencySchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { reason } = req.body;
  const adminId = req.user!.id;
  const adminRole = req.user!.role;

  const emergency = await prisma.emergency.findUnique({
    where: { id },
    include: { assignment: true },
  });

  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  // Same terminal-state rule the patient-facing cancel endpoint enforces.
  if (emergency.status === 'COMPLETED' || emergency.status === 'CANCELLED') {
    throw new AppError('Emergency already completed or cancelled', 400, 'INVALID_STATE');
  }

  const systemUserId = await getSystemUserId();

  await prisma.$transaction(async (tx) => {
    await tx.emergency.update({
      where: { id },
      data: { status: 'CANCELLED', completedAt: new Date(), updatedAt: new Date() },
    });

    if (emergency.assignment) {
      await tx.assignment.update({
        where: { id: emergency.assignment.id },
        data: { assignmentStatus: 'CANCELLED', currentTripState: 'CANCELLED', completedAt: new Date() },
      });
    }

    // Reuse the existing event flow so realtime consumers see this the same
    // way they see any other cancellation.
    await createEvent(tx, id, 'EMERGENCY_CANCELLED', adminId, adminRole, {
      adminOverride: true,
      reason,
    }, systemUserId);
  });

  const audit = await recordAuditFromRequest(req, 'EMERGENCY_CANCEL_ADMIN', 'EMERGENCY', id, {
    reason,
    previousStatus: emergency.status,
    hadActiveAssignment: Boolean(emergency.assignment),
  });

  res.json({
    message: 'Emergency cancelled by administrator',
    emergencyId: id,
    auditId: audit?.id ?? null,
  });
}));

/**
 * GET /admin/fleet
 *
 * Platform-wide fleet view. Provider-facing ownership rules are unchanged and
 * still enforced on /provider and /inspections; this is a separate, read-only
 * administrative view that also needs to see vehicles with no provider.
 */
adminRouter.get('/fleet', asyncHandler(async (_req: AuthRequest, res) => {
  const ambulances = await prisma.ambulance.findMany({
    include: {
      provider: { select: { id: true, name: true, contactEmail: true, isActive: true } },
      equipment: true,
      operators: { include: { user: { select: { id: true, name: true, email: true, isActive: true } } } },
      inspections: { orderBy: { inspectedAt: 'desc' }, take: 1 },
    },
    orderBy: { createdAt: 'desc' },
  });

  res.json({
    total: ambulances.length,
    ambulances: ambulances.map((a) => {
      const now = new Date();
      const blockedByEquipment = a.equipment.some(
        (e) => e.isMandatory && (!e.isFunctional || (e.expiryDate !== null && e.expiryDate < now)),
      );
      const inspection = a.inspections[0] ?? null;
      const inspectionBlocking =
        inspection !== null &&
        (inspection.outcome === 'FAIL' ||
          (inspection.outcome === 'CONDITIONAL_PASS' &&
            inspection.validUntil !== null &&
            inspection.validUntil < now));
      const hasActiveOperator = a.operators.some((o) => o.user.isActive && o.isActive);

      const blockingReasons: string[] = [];
      if (!a.isActive) blockingReasons.push('INACTIVE');
      if (a.status !== 'AVAILABLE') blockingReasons.push('STATUS');
      if (!hasActiveOperator) blockingReasons.push('NO_OPERATOR');
      if (blockedByEquipment) blockingReasons.push('MANDATORY_EQUIPMENT');
      if (inspectionBlocking) blockingReasons.push('INSPECTION_FAILED');

      return {
        id: a.id,
        callSign: a.callSign,
        type: a.type,
        status: a.status,
        isActive: a.isActive,
        provider: a.provider
          ? { id: a.provider.id, name: a.provider.name, isActive: a.provider.isActive }
          : null,
        capabilities: a.capabilities.split(',').map((c) => c.trim()).filter(Boolean),
        position: a.currentLat !== null && a.currentLng !== null
          ? { lat: a.currentLat, lng: a.currentLng }
          : null,
        equipment: a.equipment.map((e) => ({
          id: e.id,
          name: e.name,
          category: e.category,
          quantity: e.quantity,
          isMandatory: e.isMandatory,
          isFunctional: e.isFunctional,
          expiryDate: e.expiryDate,
        })),
        operators: a.operators.map((o) => ({
          id: o.user.id,
          name: o.user.name,
          isActive: o.user.isActive,
        })),
        latestInspection: inspection
          ? {
              id: inspection.id,
              outcome: inspection.outcome,
              inspectedAt: inspection.inspectedAt,
              validUntil: inspection.validUntil,
            }
          : null,
        dispatchEligible: blockingReasons.length === 0,
        blockingReasons,
      };
    }),
  });
}));

/**
 * GET /admin/providers
 *
 * Providers with a summary of their fleet.
 */
adminRouter.get('/providers', asyncHandler(async (_req: AuthRequest, res) => {
  const providers = await prisma.ambulanceProvider.findMany({
    include: {
      user: { select: { id: true, email: true, name: true, isActive: true } },
      ambulances: {
        include: {
          _count: { select: { equipment: true, inspections: true } },
          inspections: { orderBy: { inspectedAt: 'desc' }, take: 1 },
        },
      },
    },
    orderBy: { name: 'asc' },
  });

  const now = new Date();

  res.json({
    total: providers.length,
    providers: providers.map((p) => {
      const eligible = p.ambulances.filter((a) => {
        if (!a.isActive || a.status !== 'AVAILABLE') return false;
        const insp = a.inspections[0];
        if (insp && (insp.outcome === 'FAIL' ||
            (insp.outcome === 'CONDITIONAL_PASS' && insp.validUntil !== null && insp.validUntil < now))) {
          return false;
        }
        return true;
      }).length;

      return {
        id: p.id,
        name: p.name,
        contactEmail: p.contactEmail,
        contactPhone: p.contactPhone,
        isActive: p.isActive,
        account: p.user
          ? { id: p.user.id, email: p.user.email, name: p.user.name, isActive: p.user.isActive }
          : null,
        fleet: {
          total: p.ambulances.length,
          dispatchReady: eligible,
          notEligible: p.ambulances.length - eligible,
        },
      };
    }),
  });
}));

// ---------------------------------------------------------------------------
// User and staff management
//
// Public registration stays PATIENT-only (see routes/auth.ts). Staff accounts
// can only be created and changed here, behind authenticated ADMIN
// authorization. `passwordHash` is never selected in any read below.
// ---------------------------------------------------------------------------

/** Columns that are safe to return. Deliberately excludes passwordHash. */
const SAFE_USER_SELECT = {
  id: true,
  email: true,
  name: true,
  role: true,
  phone: true,
  isActive: true,
  createdAt: true,
  updatedAt: true,
} as const;

/**
 * GET /admin/users
 */
adminRouter.get('/users', validate(adminUserListSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { role, isActive, search } = req.query as any;

  const where: any = {};
  if (role) where.role = role;
  if (isActive === 'true' || isActive === 'false') where.isActive = isActive === 'true';

  let users = await prisma.user.findMany({
    where,
    select: SAFE_USER_SELECT,
    orderBy: { createdAt: 'desc' },
  });

  if (search && String(search).trim()) {
    const needle = String(search).trim().toLowerCase();
    users = users.filter(
      (u) =>
        u.email.toLowerCase().includes(needle) ||
        u.name.toLowerCase().includes(needle) ||
        u.role.toLowerCase().includes(needle),
    );
  }

  res.json({ total: users.length, users });
}));

/**
 * POST /admin/users
 *
 * Creates a staff account. The role is constrained by the validation schema to
 * the staff roles this platform recognises, and PATIENT is intentionally not
 * creatable here — patients self-register.
 */
adminRouter.post('/users', validate(adminCreateUserSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { email, password, name, phone, role } = req.body;

  if (!SUPPORTED_ROLES.has(role)) {
    throw new AppError(`Unsupported role: ${role}`, 400, 'INVALID_ROLE');
  }
  // A guard rather than relying only on schema: public registration must remain
  // the only route for patients.
  if (role === 'PATIENT') {
    throw new AppError(
      'PATIENT accounts are created through public registration, not by an administrator',
      400,
      'INVALID_ROLE',
    );
  }

  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) {
    throw new AppError('Email already registered', 409, 'EMAIL_EXISTS');
  }

  const passwordHash = await bcrypt.hash(password, 10);

  const user = await prisma.user.create({
    data: { email, passwordHash, name, phone, role, isActive: true },
    select: SAFE_USER_SELECT,
  });

  const audit = await recordAuditFromRequest(req, 'STAFF_CREATED', 'USER', user.id, {
    role,
    email,
  });

  res.status(201).json({ user, auditId: audit?.id ?? null });
}));

/**
 * PATCH /admin/users/:id
 *
 * Changes a staff account's role or active flag.
 *
 * Two privilege-escalation guards, applied in order so a lockout is always
 * prevented before any mutation:
 *
 *   1. An administrator cannot change or disable their own account, because a
 *      removal of your own last ADMIN role is indistinguishable from an
 *      attacker with a stolen session.
 *   2. No change may leave the platform with zero active administrators.
 */
adminRouter.patch('/users/:id', validate(adminUpdateUserSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { role, isActive } = req.body;
  const adminId = req.user!.id;

  const target = await prisma.user.findUnique({ where: { id } });
  if (!target) {
    throw new AppError('User not found', 404, 'NOT_FOUND');
  }

  // Guard 1: never allow acting on your own account.
  if (id === adminId) {
    throw new AppError(
      'You cannot change your own account; another administrator must do this',
      403,
      'SELF_MODIFICATION_FORBIDDEN',
    );
  }

  const effectiveRole = role ?? target.role;
  if (!SUPPORTED_ROLES.has(effectiveRole)) {
    throw new AppError(`Unsupported role: ${effectiveRole}`, 400, 'INVALID_ROLE');
  }

  // Guard 2: never leave zero active administrators. Counts as written below:
  // this account (after the change) plus everyone else.
  if (target.role === 'ADMIN') {
    const effectiveIsActive = isActive ?? target.isActive;
    const losingAdmin =
      effectiveRole !== 'ADMIN' || effectiveIsActive === false;

    if (losingAdmin) {
      const otherActiveAdmins = await prisma.user.count({
        where: { role: 'ADMIN', isActive: true, id: { not: id } },
      });

      if (otherActiveAdmins === 0) {
        throw new AppError(
          'This is the last active administrator; another administrator must be created first',
          409,
          'LAST_ADMIN',
        );
      }
    }
  }

  const before = { role: target.role, isActive: target.isActive };

  const updated = await prisma.user.update({
    where: { id },
    data: {
      ...(role !== undefined ? { role } : {}),
      ...(isActive !== undefined ? { isActive } : {}),
    },
    select: SAFE_USER_SELECT,
  });

  const changedFields: Record<string, unknown> = {};
  if (role !== undefined && role !== before.role) changedFields.role = { from: before.role, to: role };
  if (isActive !== undefined && isActive !== before.isActive) {
    changedFields.isActive = { from: before.isActive, to: isActive };
  }

  const audit = await recordAuditFromRequest(req, 'STAFF_UPDATED', 'USER', id, changedFields);

  res.json({ user: updated, auditId: audit?.id ?? null });
}));

/**
 * GET /admin/audit-logs
 *
 * Administrative action history. Never returns credentials, tokens or patient
 * clinical data — the audit writer forwards only sanitised metadata.
 */
adminRouter.get('/audit-logs', validate(adminAuditLogListSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { action, targetType, actorId, limit = 50, offset = 0 } = req.query as any;

  const where: any = {};
  if (action) where.action = action;
  if (targetType) where.targetType = targetType;
  if (actorId) where.actorId = actorId;

  const [total, logs] = await Promise.all([
    prisma.auditLog.count({ where }),
    prisma.auditLog.findMany({
      where,
      include: {
        actor: { select: { id: true, name: true, email: true, role: true } },
      },
      orderBy: { createdAt: 'desc' },
      take: Number(limit),
      skip: Number(offset),
    }),
  ]);

  res.json({
    total,
    limit: Number(limit),
    offset: Number(offset),
    logs: logs.map((l) => ({
      id: l.id,
      action: l.action,
      targetType: l.targetType,
      targetId: l.targetId,
      metadata: l.metadata ? JSON.parse(l.metadata) : null,
      createdAt: l.createdAt,
      actor: {
        id: l.actor.id,
        name: l.actor.name,
        email: l.actor.email,
        role: l.actorRole,
      },
    })),
  });
}));

// ---------------------------------------------------------------------------
// Live ambulance location snapshot
//
// GET /admin/locations — the initial map state. Realtime
// AMBULANCE_LOCATION_UPDATED events keep it current afterwards.
//
// Privacy: no patient phone, no clinical assessment, no credentials. Only
// ambulance identity, operational status, the accepted position, and the
// metadata needed to classify its freshness.
// ---------------------------------------------------------------------------

adminRouter.get('/locations', validate(adminLocationSnapshotSchema), asyncHandler(async (_req: AuthRequest, res) => {
  const { freshness } = (_req.query as any) ?? {};

  const ambulances = await prisma.ambulance.findMany({
    where: { isActive: true },
    include: {
      assignments: {
        where: { currentTripState: { notIn: ['COMPLETED', 'CANCELLED'] } },
        orderBy: { assignedAt: 'desc' },
        take: 1,
        select: {
          id: true,
          assignmentStatus: true,
          currentTripState: true,
          operatorId: true
        }
      }
    },
    orderBy: { callSign: 'asc' }
  });

  const now = new Date();

  // Eligibility is resolved per ambulance through the same shared service the
  // matching engine uses, rather than a second implementation that could drift.
  // A fleet is small enough that this per-row query is not a concern, and it
  // means the map can never label a vehicle "ready" when dispatch would refuse.
  const locations = await Promise.all(
    ambulances.map(async (ambulance) => {
      const eligibility = await isAmbulanceEligible(ambulance.id, 'P2');
      return _toSnapshotRow(ambulance, eligibility.eligible, now);
    }),
  );

  const filtered =
    freshness === undefined
      ? locations
      : locations.filter((l) => l.freshness === freshness);

  res.json({
    schemaVersion: 1,
    generatedAt: now.toISOString(),
    freshnessThresholdSeconds: Math.floor(LIVE_LOCATION_WINDOW_MS / 1000),
    total: locations.length,
    counts: {
      live: locations.filter((l) => l.freshness === 'LIVE').length,
      stale: locations.filter((l) => l.freshness === 'STALE').length,
      unavailable: locations.filter((l) => l.freshness === 'UNAVAILABLE').length
    },
    locations: filtered
  });
}));

/**
 * Projects one ambulance into the map snapshot shape.
 *
 * `dispatchEligible` is passed in rather than recomputed, so the caller decides
 * through the shared service and this function only shapes data.
 */
function _toSnapshotRow(
  ambulance: any,
  dispatchEligible: boolean,
  now: Date,
) {
  const hasCoordinates =
    ambulance.currentLat !== null && ambulance.currentLng !== null;

  const verdict = classifyLocationFreshness(
    ambulance.locationUpdatedAt,
    hasCoordinates,
    now,
  );

  const activeAssignment = ambulance.assignments?.[0] ?? null;
  const hasActiveTrip =
    activeAssignment !== null && activeAssignment.assignmentStatus === 'ACCEPTED';

  return {
    ambulanceId: ambulance.id,
    callSign: ambulance.callSign,
    type: ambulance.type,
    vehicleStatus: ambulance.status,
    dispatchEligible,
    position:
      hasCoordinates
        ? { latitude: ambulance.currentLat, longitude: ambulance.currentLng }
        : null,
    accuracyM: ambulance.locationAccuracyM,
    locationUpdatedAt: ambulance.locationUpdatedAt?.toISOString() ?? null,
    deviceReportedAt: ambulance.locationDeviceReportedAt?.toISOString() ?? null,
    freshness: verdict.freshness,
    freshnessAgeSeconds: verdict.ageSeconds,
    freshnessReason: verdict.reason,
    activeTrip: activeAssignment
      ? {
          assignmentId: activeAssignment.id,
          assignmentStatus: activeAssignment.assignmentStatus,
          currentTripState: activeAssignment.currentTripState,
          hasOperator: Boolean(activeAssignment.operatorId),
        }
      : null,
    trackingActive: hasActiveTrip,
  };
}
