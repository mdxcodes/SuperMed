import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { validate } from '../middleware/validate.js';
import {
  clearanceTaskIdSchema,
  updateClearanceTaskSchema,
  junctionIdSchema,
  createJunctionSchema,
  updateJunctionSchema,
  createCorridorSchema,
  updateCorridorSchema,
  emergencyIdSchema,
  corridorIdSchema,
  updateMyLocationSchema,
  updateMyDutyStatusSchema,
  manualAssignTaskSchema,
} from '../utils/validation.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import { getSystemUserId } from '../utils/systemUser.js';
import { formatCorridorResponse, activateCorridorPhase } from '../utils/corridor.js';
import { isValidCoordinate } from '../utils/geo.js';
import { getAssignmentPolicy } from '../services/officerAssignment.js';
import { reevaluateUnassignedTasks } from '../services/assignmentReevaluation.js';
import { recordEvent, publishOutbox, type OutboxEntry } from '../realtime/eventBus.js';

export const trafficRouter = Router();

// Valid clearance task transitions
const VALID_TASK_TRANSITIONS: Record<string, string[]> = {
  PENDING: ['PREPARING', 'CLEARED', 'BLOCKED', 'CANCELLED'],
  PREPARING: ['CLEARED', 'BLOCKED', 'CANCELLED'],
  CLEARED: ['PASSED', 'BLOCKED', 'CANCELLED'],
  BLOCKED: ['PREPARING', 'CLEARED', 'CANCELLED'],
  PASSED: [],
  CANCELLED: [],
  EXPIRED: []
};

// Valid route segment transitions
const VALID_SEGMENT_TRANSITIONS: Record<string, string[]> = {
  PENDING: ['PREPARING', 'CLEARED', 'BLOCKED'],
  PREPARING: ['CLEARED', 'BLOCKED'],
  CLEARED: ['PASSED', 'BLOCKED'],
  BLOCKED: ['PREPARING', 'CLEARED'],
  PASSED: [],
  CANCELLED: [],
  EXPIRED: []
};

const BLOCKAGE_REASONS = [
  'ROAD_BLOCKED',
  'ACCIDENT_AHEAD',
  'HEAVY_CONGESTION',
  'EMERGENCY_VEHICLE_OBSTRUCTION',
  'UNSAFE_CONDITIONS',
  'OTHER'
];

const BLOCKAGE_LABELS: Record<string, string> = {
  ROAD_BLOCKED: 'Road blocked',
  ACCIDENT_AHEAD: 'Accident ahead',
  HEAVY_CONGESTION: 'Heavy congestion',
  EMERGENCY_VEHICLE_OBSTRUCTION: 'Emergency vehicle obstruction',
  UNSAFE_CONDITIONS: 'Unsafe conditions',
  OTHER: 'Other'
};

// Helper: Create clearance task event
async function createTaskEvent(
  tx: any,
  clearanceTaskId: string,
  eventType: string,
  actorId: string,
  actorRole: string,
  details?: any
) {
  await tx.clearanceTaskEvent.create({
    data: {
      clearanceTaskId,
      eventType,
      actorId,
      actorRole,
      details: details ? JSON.stringify(details) : null
    }
  });
}

// Helper: Create corridor event
async function createCorridorEvent(
  tx: any,
  corridorId: string,
  eventType: string,
  actorId: string,
  actorRole: string,
  details?: any
) {
  await tx.corridorEvent.create({
    data: {
      corridorId,
      eventType,
      actorId,
      actorRole,
      details: details ? JSON.stringify(details) : null
    }
  });
}

// Helper: Create emergency event
async function createEmergencyEvent(
  tx: any,
  emergencyId: string,
  eventType: string,
  actorId: string,
  actorRole: string,
  details?: any
) {
  await tx.emergencyEvent.create({
    data: {
      emergencyId,
      eventType,
      actorId,
      actorRole,
      details: details ? JSON.stringify(details) : null
    }
  });
}

function locationSummaryFromProfile(profile: {
  currentLatitude: number | null;
  currentLongitude: number | null;
  currentLocationUpdatedAt: Date | null;
  dutyStatus: string;
}) {
  const hasLocation = profile.currentLatitude !== null && profile.currentLongitude !== null;

  let isStale: boolean;
  if (!hasLocation || !profile.currentLocationUpdatedAt) {
    isStale = true;
  } else {
    const policy = getAssignmentPolicy();
    const ageMs = Date.now() - new Date(profile.currentLocationUpdatedAt).getTime();
    isStale = ageMs > policy.currentLocationFreshnessMs;
  }

  const state = !hasLocation
    ? 'NONE'
    : isStale
      ? 'STALE'
      : 'FRESH';

  return {
    state,
    isStale: isStale && hasLocation,
    hasLocation: hasLocation
  };
}

// Helper: Format clearance task response
function formatClearanceTaskResponse(task: any) {
  const segment = task.routeSegment;
  const junction = segment?.junction;

  return {
    id: task.id,
    routeSegmentId: task.routeSegmentId,
    emergencyId: task.emergencyId,
    emergencyType: task.emergency?.type,
    priority: task.emergency?.priority,
    taskStatus: task.taskStatus,
    // How the officer was selected. UNASSIGNED means no eligible officer could
    // be chosen and an administrator must intervene.
    assignmentMethod: task.assignmentMethod ?? 'UNASSIGNED',
    isUnassigned: task.assignedOfficerId === null || task.assignedOfficerId === undefined,
    junction: junction
      ? {
          id: junction.id,
          name: junction.name,
          description: junction.description,
          latitude: junction.latitude,
          longitude: junction.longitude,
          approachDirections: junction.approachDirections
            ? junction.approachDirections.split(',').filter(Boolean)
            : [],
          signalState: junction.signalState
        }
      : null,
    roadSegmentName: segment?.name,
    approachDirection: segment?.approachDirection,
    routePhase: segment?.routePhase,
    sequenceOrder: segment?.sequenceOrder,
    ambulanceCallSign: task.emergency?.assignedAmbulance?.callSign,
    ambulanceEtaMinutes: segment?.ambulanceEtaMinutes ?? null,
    blockageReason: task.blockageReason,
    blockageReasonLabel: task.blockageReason ? BLOCKAGE_LABELS[task.blockageReason] : null,
    blockageNotes: task.blockageNotes,
    createdAt: task.createdAt.toISOString(),
    notifiedAt: task.notifiedAt?.toISOString() ?? null,
    preparedAt: task.preparedAt?.toISOString() ?? null,
    clearedAt: task.clearedAt?.toISOString() ?? null,
    passedAt: task.passedAt?.toISOString() ?? null,
    updatedAt: task.updatedAt.toISOString()
  };
}

// GET /traffic/me - Report the authenticated officer's duty + location state.
// Returns only the officer's own state, using its own user id.
trafficRouter.get('/me', asyncHandler(async (req: AuthRequest, res) => {
  const officerId = req.user!.id;

  const profile = await prisma.trafficPoliceProfile.findUnique({
    where: { userId: officerId }
  });

  if (!profile) {
    throw new AppError('Traffic police profile not found', 404, 'NOT_FOUND');
  }

  res.json({
    officer: {
      id: officerId,
      dutyStatus: profile.dutyStatus,
      dutyStatusUpdatedAt: profile.dutyStatusUpdatedAt?.toISOString() ?? null,
      badgeNumber: profile.badgeNumber,
      department: profile.department,
      isActive: profile.isActive,
      location: profile.currentLatitude !== null && profile.currentLongitude !== null
        ? {
            latitude: profile.currentLatitude,
            longitude: profile.currentLongitude,
            accuracyM: profile.currentLocationAccuracyM,
            updatedAt: profile.currentLocationUpdatedAt?.toISOString() ?? null
          }
        : null,
      hasBaseLocation: profile.baseLatitude !== null && profile.baseLongitude !== null,
      lastUpdate: locationSummaryFromProfile(profile)
    }
  });
}));

// POST /traffic/me/location - Update the authenticated officer's duty location.
trafficRouter.post('/me/location', validate(updateMyLocationSchema), asyncHandler(async (req: AuthRequest, res) => {
  const officerId = req.user!.id;
  const { latitude, longitude, accuracyM, dutyStatus } = req.body;

  const profile = await prisma.trafficPoliceProfile.findUnique({
    where: { userId: officerId }
  });

  if (!profile) {
    throw new AppError('Traffic police profile not found', 404, 'NOT_FOUND');
  }

  if (!profile.isActive) {
    throw new AppError('Inactive officers cannot update their location', 403, 'FORBIDDEN');
  }

  // Reject coordinates that are not usable rather than silently storing them.
  if (!isValidCoordinate(latitude, longitude)) {
    throw new AppError(
      'Invalid coordinates. Latitude must be between -90 and 90 and longitude between -180 and 180, excluding (0, 0)',
      400,
      'VALIDATION_ERROR'
    );
  }

  // Prevent a stale or out-of-order measurement from overwriting a newer one.
  if (profile.currentLocationUpdatedAt && profile.currentLatitude !== null) {
    const current = await prisma.trafficPoliceProfile.findUnique({
      where: { userId: officerId },
      select: { currentLocationUpdatedAt: true }
    });
    if (current?.currentLocationUpdatedAt && current.currentLocationUpdatedAt > new Date()) {
      throw new AppError('Location timestamp is in the future', 400, 'VALIDATION_ERROR');
    }
  }

  const now = new Date();

  const updated = await prisma.trafficPoliceProfile.update({
    where: { userId: officerId },
    data: {
      currentLatitude: latitude,
      currentLongitude: longitude,
      currentLocationAccuracyM: accuracyM ?? null,
      currentLocationUpdatedAt: now,
      ...(dutyStatus !== undefined
        ? { dutyStatus, dutyStatusUpdatedAt: now }
        : {}),
      updatedAt: now
    }
  });

  // A fresh location can make this officer eligible for tasks that were left
  // unassigned when nobody nearby was available. Re-evaluate them under the
  // existing policy (Phase J) and report the outcome.
  const reEvaluation = await reevaluateUnassignedTasks(officerId);

  const outbox: OutboxEntry[] = [];

  outbox.push(await recordEvent(prisma, {
    eventType: 'OFFICER_LOCATION_ACCEPTED',
    officerId,
    payload: {
      officerId,
      accuracyM: accuracyM ?? null,
      dutyStatus: updated.dutyStatus,
      assignedCount: reEvaluation.assignedCount,
      unassignedCount: reEvaluation.unassignedCount
    }
  }));

  outbox.push(await recordEvent(prisma, {
    eventType: 'ASSIGNMENT_REEVALUATION_COMPLETED',
    officerId,
    role: 'ADMIN',
    payload: {
      officerId,
      assignedCount: reEvaluation.assignedCount,
      unassignedCount: reEvaluation.unassignedCount,
      noCandidateReason: reEvaluation.unassignedCount > 0
        ? reEvaluation.reason
        : null
    }
  }));

  await publishOutbox(outbox);

  res.json({
    location: {
      latitude: updated.currentLatitude,
      longitude: updated.currentLongitude,
      accuracyM: updated.currentLocationAccuracyM,
      updatedAt: updated.currentLocationUpdatedAt?.toISOString() ?? null
    },
    dutyStatus: updated.dutyStatus,
    assignment: reEvaluation,
    lastUpdate: locationSummaryFromProfile(updated)
  });
}));

// PATCH /traffic/me/duty-status - Officer sets their own duty status.
trafficRouter.patch('/me/duty-status', validate(updateMyDutyStatusSchema), asyncHandler(async (req: AuthRequest, res) => {
  const officerId = req.user!.id;
  const { dutyStatus } = req.body;
  const normalizedDutyStatus = dutyStatus === 'ON_DUTY' ? 'ACTIVE' : dutyStatus;

  const profile = await prisma.trafficPoliceProfile.findUnique({
    where: { userId: officerId }
  });

  if (!profile) {
    throw new AppError('Traffic police profile not found', 404, 'NOT_FOUND');
  }

  const now = new Date();

  const updated = await prisma.trafficPoliceProfile.update({
    where: { userId: officerId },
    data: { dutyStatus, dutyStatusUpdatedAt: now, updatedAt: now }
  });

  res.json({
    dutyStatus: updated.dutyStatus,
    dutyStatusUpdatedAt: updated.dutyStatusUpdatedAt?.toISOString() ?? null
  });
}));

// POST /traffic/tasks/:id/assign - Admin manual assignment of an unassigned or
// re-assignable clearance task. Records the manual actor and reason and never
// bypasses the task lifecycle.
trafficRouter.post('/tasks/:id/assign', validate(manualAssignTaskSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { officerId, reason } = req.body;
  const adminId = req.user!.id;

  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Only administrators may manually assign clearance tasks', 403, 'FORBIDDEN');
  }

  // Validate that the officer can actually accept the task.
  const officer = await prisma.user.findUnique({
    where: { id: officerId },
    select: { id: true, role: true, isActive: true }
  });

  if (!officer || officer.role !== 'TRAFFIC_POLICE' || !officer.isActive) {
    throw new AppError('Target must be an active traffic police officer', 400, 'VALIDATION_ERROR');
  }

  const profile = await prisma.trafficPoliceProfile.findUnique({
    where: { userId: officerId }
  });

  if (!profile || !profile.isActive) {
    throw new AppError('Target officer has no valid traffic police profile', 400, 'VALIDATION_ERROR');
  }

  const result = await prisma.$transaction(async (tx) => {
    const task = await tx.clearanceTask.findUnique({
      where: { id },
      include: {
        routeSegment: { include: { junction: true } }
      }
    });

    if (!task) {
      throw new AppError('Clearance task not found', 404, 'NOT_FOUND');
    }

    // Only PENDING tasks may be manually (re)assigned. Anything already in
    // progress keeps its officer unless it is cancelled first.
    if (task.taskStatus !== 'PENDING') {
      throw new AppError(
        `Only PENDING tasks can be assigned (task is ${task.taskStatus})`,
        409,
        'INVALID_STATE'
      );
    }

    if (task.assignedOfficerId === officerId) {
      // Idempotent: already assigned to this officer.
      return { task, changed: false as const, previousOfficerId: task.assignedOfficerId };
    }

    const previousOfficerId = task.assignedOfficerId;

    const updatedTask = await tx.clearanceTask.update({
      where: { id },
      data: {
        assignedOfficerId: officerId,
        assignmentMethod: 'MANUAL',
        notifiedAt: new Date(),
        updatedAt: new Date()
      },
      include: {
        routeSegment: { include: { junction: true } }
      }
    });

    await tx.routeSegment.update({
      where: { id: task.routeSegmentId },
      data: { assignedOfficerId: officerId, assignmentMethod: 'MANUAL' as const, updatedAt: new Date() } as any
    });

    // Audit the manual actor and reason, preserving the previous assignment.
    await tx.clearanceTaskEvent.create({
      data: {
        clearanceTaskId: id,
        eventType: previousOfficerId ? 'TASK_REASSIGNED_MANUALLY' : 'TASK_ASSIGNED_MANUALLY',
        actorId: adminId,
        actorRole: 'ADMIN',
        details: JSON.stringify({
          previousOfficerId,
          newOfficerId: officerId,
          reason,
          assignmentMethod: 'MANUAL'
        })
      }
    });

    if (task.routeSegment?.corridorId) {
      await tx.corridorEvent.create({
        data: {
          corridorId: task.routeSegment.corridorId,
          eventType: 'SEGMENT_MANUALLY_ASSIGNED',
          actorId: adminId,
          actorRole: 'ADMIN',
          details: JSON.stringify({
            segmentId: task.routeSegmentId,
            taskId: id,
            previousOfficerId,
            newOfficerId: officerId,
            reason
          })
        }
      });
    }

    return { task: updatedTask, changed: true as const, previousOfficerId };
  });

  res.json({
    task: formatClearanceTaskResponse(result.task),
    assignmentMethod: 'MANUAL',
    changed: result.changed
  });
}));

// GET /traffic/unassigned - Tasks with no eligible officer, for admin triage.
trafficRouter.get('/unassigned', asyncHandler(async (req: AuthRequest, res) => {
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Only administrators may review unassigned tasks', 403, 'FORBIDDEN');
  }

  const tasks = await prisma.clearanceTask.findMany({
    where: { assignedOfficerId: null },
    orderBy: { createdAt: 'asc' },
    include: {
      routeSegment: { include: { junction: true } },
      emergency: { select: { id: true, type: true, priority: true, status: true } }
    }
  });

  res.json({
    tasks: tasks.map(t => ({
      id: t.id,
      emergencyId: t.emergencyId,
      routeSegmentId: t.routeSegmentId,
      taskStatus: t.taskStatus,
      assignmentMethod: t.assignmentMethod,
      junction: t.routeSegment?.junction
        ? {
            id: t.routeSegment.junction.id,
            name: t.routeSegment.junction.name,
            latitude: t.routeSegment.junction.latitude,
            longitude: t.routeSegment.junction.longitude
          }
        : null,
      emergency: t.emergency,
      createdAt: t.createdAt.toISOString()
    }))
  });
}));

// GET /traffic/tasks - Get clearance tasks assigned to the authenticated officer
trafficRouter.get('/tasks', asyncHandler(async (req: AuthRequest, res) => {
  const officerId = req.user!.id;

  const tasks = await prisma.clearanceTask.findMany({
    where: { assignedOfficerId: officerId },
    orderBy: [
      { taskStatus: 'asc' },
      { createdAt: 'desc' }
    ],
    include: {
      routeSegment: {
        include: { junction: true }
      },
      emergency: {
        include: {
          assignedAmbulance: {
            select: { callSign: true }
          }
        }
      }
    }
  });

  // Separate active vs terminal to prioritize active tasks
  const active = tasks.filter(t => !['PASSED', 'CANCELLED', 'EXPIRED'].includes(t.taskStatus));
  const terminal = tasks.filter(t => ['PASSED', 'CANCELLED', 'EXPIRED'].includes(t.taskStatus));

  const statusOrder: Record<string, number> = { BLOCKED: 0, PENDING: 1, PREPARING: 2, CLEARED: 3 };
  active.sort((a, b) => {
    const orderDiff = (statusOrder[a.taskStatus] ?? 99) - (statusOrder[b.taskStatus] ?? 99);
    if (orderDiff !== 0) return orderDiff;
    return b.createdAt.getTime() - a.createdAt.getTime();
  });

  const sorted = [...active, ...terminal];

  res.json({
    tasks: sorted.map(formatClearanceTaskResponse)
  });
}));

// GET /traffic/tasks/:id - Get clearance task details
trafficRouter.get('/tasks/:id', validate(clearanceTaskIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const officerId = req.user!.id;

  const task = await prisma.clearanceTask.findUnique({
    where: { id },
    include: {
      routeSegment: {
        include: { junction: true }
      },
      emergency: {
        include: {
          assignedAmbulance: {
            select: { callSign: true }
          }
        }
      },
      events: {
        orderBy: { createdAt: 'asc' },
        include: { actor: { select: { id: true, name: true, role: true } } }
      }
    }
  });

  if (!task) {
    throw new AppError('Clearance task not found', 404, 'NOT_FOUND');
  }

  if (task.assignedOfficerId !== officerId) {
    throw new AppError('Not authorized to view this task', 403, 'FORBIDDEN');
  }

  const response = formatClearanceTaskResponse(task) as any;
  response.events = task.events.map(e => ({
    id: e.id,
    eventType: e.eventType,
    actorId: e.actorId,
    actorName: e.actor.name,
    actorRole: e.actorRole,
    details: e.details ? JSON.parse(e.details) : null,
    createdAt: e.createdAt.toISOString()
  }));

  res.json({ task: response });
}));

// POST /traffic/tasks/:id/state - Update clearance task state
trafficRouter.post('/tasks/:id/state', validate(updateClearanceTaskSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { newState, blockageReason, blockageNotes } = req.body;
  const officerId = req.user!.id;

  // Events recorded in the transaction, published only after it commits.
  const outbox: OutboxEntry[] = [];

  // Semantic event emitted alongside the generic state-change event.
  const clearanceEventType =
    newState === 'PREPARING' ? 'JUNCTION_PREPARING' :
    newState === 'CLEARED' ? 'JUNCTION_CLEARED' :
    newState === 'PASSED' ? 'JUNCTION_PASSED' :
    newState === 'BLOCKED' ? 'SEGMENT_BLOCKED' :
    'BLOCKAGE_RESOLVED';

  // Segment state the event implies. A blocked task resolves to PREPARING.
  const clearanceEventState =
    newState === 'PREPARING' ? 'PREPARING' :
    newState === 'CLEARED' ? 'CLEARED' :
    newState === 'PASSED' ? 'PASSED' :
    newState === 'BLOCKED' ? 'BLOCKED' :
    'PREPARING';

    // Validate blockage reason when reporting blocked
    if (newState === 'BLOCKED') {
      if (!blockageReason || !BLOCKAGE_REASONS.includes(blockageReason)) {
        throw new AppError('Blockage reason required when reporting blocked', 400, 'VALIDATION_ERROR');
      }
    }

    const result = await prisma.$transaction(async (tx) => {
      // Lock the task row
      const task = await tx.clearanceTask.findUnique({
        where: { id },
        include: {
          routeSegment: {
            include: { junction: true }
          },
          emergency: {
            include: {
              assignedAmbulance: {
                select: { callSign: true }
              }
            }
          }
        }
      });

      if (!task) {
        throw new AppError('Clearance task not found', 404, 'NOT_FOUND');
      }

      // Verify ownership
      if (task.assignedOfficerId !== officerId) {
        throw new AppError('Not authorized to update this task', 403, 'FORBIDDEN');
      }

      // Idempotency: if the task is already in the requested state, return it without
      // recording duplicate audit events and without failing transition validation.
      const alreadyInState = task.taskStatus === newState;
      if (alreadyInState) {
        const sameBlockage =
          newState !== 'BLOCKED' ||
          (task.blockageReason === blockageReason &&
            task.blockageNotes === (blockageNotes || null));

        if (sameBlockage) {
          return task;
        }
      }

      // Validate transition
      const validNextStates = VALID_TASK_TRANSITIONS[task.taskStatus];
      if (!validNextStates.includes(newState)) {
        throw new AppError(
          `Invalid transition from ${task.taskStatus} to ${newState}. Valid: ${validNextStates.join(', ') || 'none'}`,
          400,
          'INVALID_TRANSITION'
        );
      }

    // Prepare update data with timestamps
    // "Passed" records observed passage on an already-cleared task. It is not a
    // separate task status: the segment remains confirmed clear.
    const isPassageOnly = newState === 'PASSED';
    const updateData: any = {
      taskStatus: isPassageOnly ? task.taskStatus : newState,
      updatedAt: new Date()
    };

    const now = new Date();

    if (newState === 'PREPARING') {
      updateData.preparedAt = now;
      updateData.blockageReason = null;
      updateData.blockageNotes = null;
    } else if (newState === 'CLEARED') {
      // "Cleared" means the officer confirmed the segment is ready.
      // Passage must be recorded explicitly via PASSED, never inferred here.
      updateData.clearedAt = now;
      updateData.blockageReason = null;
      updateData.blockageNotes = null;
    } else if (newState === 'PASSED') {
      updateData.passedAt = now;
      updateData.clearedAt = task.clearedAt ?? now;
    } else if (newState === 'BLOCKED') {
      updateData.blockageReason = blockageReason;
      updateData.blockageNotes = blockageNotes || null;
      updateData.clearedAt = null;
      updateData.passedAt = null;
    } else if (newState === 'CANCELLED') {
      updateData.blockageReason = null;
      updateData.blockageNotes = null;
    }

    const updatedTask = await tx.clearanceTask.update({
      where: { id },
      data: updateData,
      include: {
        routeSegment: {
          include: { junction: true }
        },
        emergency: {
          include: {
            assignedAmbulance: {
              select: { callSign: true }
            }
          }
        }
      }
    });

    if (task.taskStatus !== newState) {
      // Record task event
      await createTaskEvent(
        tx,
        id,
        newState,
        officerId,
        'TRAFFIC_POLICE',
        {
          previousState: task.taskStatus,
          newState,
          ...(newState === 'BLOCKED'
            ? { blockageReason, blockageReasonLabel: BLOCKAGE_LABELS[blockageReason], blockageNotes: blockageNotes || null }
            : {})
        }
      );

      // Record corridor event
      if (task.routeSegment?.corridorId) {
        await createCorridorEvent(
          tx,
          task.routeSegment.corridorId,
          `SEGMENT_${newState}`,
          officerId,
          'TRAFFIC_POLICE',
          {
            segmentId: task.routeSegmentId,
            taskId: id,
            previousState: task.taskStatus,
            newState,
            junctionId: task.routeSegment.junctionId,
            junctionName: task.routeSegment.junction?.name
          }
        );
      }

      // Record emergency event
      await createEmergencyEvent(
        tx,
        task.emergencyId,
        `CLEARANCE_TASK_${newState}`,
        officerId,
        'TRAFFIC_POLICE',
        {
          taskId: id,
          previousState: task.taskStatus,
          newState,
          junctionName: (task.routeSegment?.junction?.name ?? task.routeSegment?.name ?? null) as string | null,
          ...(newState === 'BLOCKED'
            ? { blockageReason, blockageReasonLabel: BLOCKAGE_LABELS[blockageReason], blockageNotes: blockageNotes || null }
            : {})
        }
      );

      // Real-time clearance state change. Scoped to the officer and to the
      // emergency so the operator's corridor panel reacts as well.
      // `taskStatus` is the resulting task status. Recording passage (PASSED)
      // leaves the task CLEARED, so these two are never conflated.
      const resultingTaskStatus =
        newState === 'PASSED' ? task.taskStatus : newState;

      const clearancePayload = {
        emergencyId: task.emergencyId,
        routeSegmentId: task.routeSegmentId,
        clearanceTaskId: id,
        corridorId: task.routeSegment?.corridorId ?? null,
        junctionId: task.routeSegment?.junctionId ?? null,
        junctionName: task.routeSegment?.junction?.name ?? null,
        clearanceState: clearanceEventState,
        taskStatus: resultingTaskStatus,
        previousState: task.taskStatus,
        newState,
        assignmentMethod: task.assignmentMethod,
        sequenceOrder: task.routeSegment?.sequenceOrder
      };

      outbox.push(await recordEvent(tx, {
        eventType: clearanceEventType,
        officerId,
        emergencyId: task.emergencyId,
        payload: clearancePayload
      }));

      outbox.push(await recordEvent(tx, {
        eventType: 'CLEARANCE_TASK_STATE_CHANGED',
        officerId,
        emergencyId: task.emergencyId,
        payload: clearancePayload
      }));
    }

    // Update associated route segment state
    const segment = task.routeSegment;
    if (segment) {
      const validSegmentStates = VALID_SEGMENT_TRANSITIONS[segment.status];
      const segmentTargetState =
        newState === 'PASSED' ? 'PASSED' :
        newState === 'PREPARING' ? 'PREPARING' :
        newState === 'CLEARED' ? 'CLEARED' :
        newState === 'BLOCKED' ? 'BLOCKED' :
        null;

      if (segmentTargetState && validSegmentStates.includes(segmentTargetState)) {
        await tx.routeSegment.update({
          where: { id: segment.id },
          data: {
            status: segmentTargetState,
            clearedAt: newState === 'CLEARED' ? new Date() : segment.clearedAt,
            passedAt: newState === 'PASSED' ? new Date() : segment.passedAt
          }
        });
      }
    }

    return updatedTask;
  }, {
    maxWait: 5000,
    timeout: 15000
  });

  // Publish only after the clearance is durably committed, so no client is ever
  // told a junction is clear before the authoritative update succeeded.
  await publishOutbox(outbox);

  res.json({ task: formatClearanceTaskResponse(result) });
}));

// GET /traffic/junctions - List active junctions
trafficRouter.get('/junctions', asyncHandler(async (_req: AuthRequest, res) => {
  const junctions = await prisma.junction.findMany({
    where: { isActive: true },
    orderBy: { name: 'asc' }
  });

  res.json({
    junctions: junctions.map(j => ({
      id: j.id,
      name: j.name,
      description: j.description,
      latitude: j.latitude,
      longitude: j.longitude,
      approachDirections: j.approachDirections ? j.approachDirections.split(',').filter(Boolean) : [],
      signalState: j.signalState,
      isActive: j.isActive,
      createdAt: j.createdAt.toISOString(),
      updatedAt: j.updatedAt.toISOString()
    }))
  });
}));

// POST /traffic/junctions - Create junction (admin/demo)
trafficRouter.post('/junctions', validate(createJunctionSchema), asyncHandler(async (req: AuthRequest, res) => {
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Only administrators may create junctions', 403, 'FORBIDDEN');
  }

  const { name, description, latitude, longitude, approachDirections, signalState, isActive } = req.body;

  const junction = await prisma.junction.create({
    data: {
      name,
      description,
      latitude,
      longitude,
      approachDirections,
      signalState: signalState || 'UNKNOWN',
      isActive: isActive ?? true
    }
  });

  res.status(201).json({
    junction: {
      id: junction.id,
      name: junction.name,
      description: junction.description,
      latitude: junction.latitude,
      longitude: junction.longitude,
      approachDirections: junction.approachDirections ? junction.approachDirections.split(',').filter(Boolean) : [],
      signalState: junction.signalState,
      isActive: junction.isActive,
      createdAt: junction.createdAt.toISOString(),
      updatedAt: junction.updatedAt.toISOString()
    }
  });
}));

// PATCH /traffic/junctions/:id - Update junction (admin/demo)
trafficRouter.patch('/junctions/:id', validate(updateJunctionSchema), asyncHandler(async (req: AuthRequest, res) => {
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Only administrators may update junctions', 403, 'FORBIDDEN');
  }

  const { id } = req.params;
  const { name, description, latitude, longitude, approachDirections, signalState, isActive } = req.body;

  const existing = await prisma.junction.findUnique({ where: { id } });
  if (!existing) {
    throw new AppError('Junction not found', 404, 'NOT_FOUND');
  }

  const junction = await prisma.junction.update({
    where: { id },
    data: {
      ...(name !== undefined ? { name } : {}),
      ...(description !== undefined ? { description } : {}),
      ...(latitude !== undefined ? { latitude } : {}),
      ...(longitude !== undefined ? { longitude } : {}),
      ...(approachDirections !== undefined ? { approachDirections } : {}),
      ...(signalState !== undefined ? { signalState } : {}),
      ...(isActive !== undefined ? { isActive } : {})
    }
  });

  res.json({
    junction: {
      id: junction.id,
      name: junction.name,
      description: junction.description,
      latitude: junction.latitude,
      longitude: junction.longitude,
      approachDirections: junction.approachDirections ? junction.approachDirections.split(',').filter(Boolean) : [],
      signalState: junction.signalState,
      isActive: junction.isActive,
      createdAt: junction.createdAt.toISOString(),
      updatedAt: junction.updatedAt.toISOString()
    }
  });
}));

// GET /traffic/corridors/:id - Get corridor status with ordered segments
trafficRouter.get('/corridors/:id', validate(corridorIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;

  const corridor = await prisma.corridor.findUnique({
    where: { id },
    include: {
      emergency: true,
      routeSegments: {
        orderBy: { sequenceOrder: 'asc' },
        include: {
          junction: true,
          assignedOfficer: { select: { id: true, name: true, role: true } }
        }
      }
    }
  });

  if (!corridor) {
    throw new AppError('Corridor not found', 404, 'NOT_FOUND');
  }

  // Authorization: officers can only view corridors for tasks assigned to them
  const officerId = req.user!.id;
  const isOwnSegment = corridor.routeSegments.some(s => s.assignedOfficerId === officerId);
  const isOperator = corridor.emergency.assignedOperatorId === officerId;
  const isAdmin = req.user!.role === 'ADMIN';
  const isEmergencyViewer = req.user!.role === 'PATIENT' && corridor.emergency.patientId === officerId;

  if (!isOwnSegment && !isOperator && !isAdmin && !isEmergencyViewer) {
    throw new AppError('Not authorized to view this corridor', 403, 'FORBIDDEN');
  }

  res.json({ corridor: formatCorridorResponse(corridor) });
}));

// POST /traffic/corridors - Create or update a route phase (idempotent).
//
// Officer selection always goes through the authoritative location-aware
// assignment service. An explicit `assignedOfficerId` is honoured only as a
// manual override and is audited as MANUAL.
trafficRouter.post('/corridors', validate(createCorridorSchema), asyncHandler(async (req: AuthRequest, res) => {
  if (req.user!.role !== 'ADMIN') {
    throw new AppError('Only administrators may create corridors', 403, 'FORBIDDEN');
  }

  const { emergencyId, routePhase, segments } = req.body;
  const adminId = req.user!.id;

  const emergency = await prisma.emergency.findUnique({ where: { id: emergencyId } });
  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  if (!Array.isArray(segments) || segments.length === 0) {
    throw new AppError('At least one segment is required', 400, 'VALIDATION_ERROR');
  }

  // Validate the referenced junctions up front so the transaction only fails
  // on genuine concurrency issues.
  for (const segment of segments) {
    if (segment.junctionId) {
      const junction = await prisma.junction.findUnique({ where: { id: segment.junctionId } });
      if (!junction) {
        throw new AppError('Junction not found', 400, 'VALIDATION_ERROR');
      }
    }
  }

  const existingCorridor = await prisma.corridor.findUnique({
    where: { emergencyId },
    select: { id: true }
  });

  const corridorId = await prisma.$transaction(async (tx) => {
    return await activateCorridorPhase(
      emergencyId,
      routePhase,
      segments.map((segment: any) => ({
        sequenceOrder: segment.sequenceOrder,
        junctionId: segment.junctionId,
        roadSegmentName: segment.name,
        approachDirection: segment.approachDirection,
        ambulanceEtaMinutes: segment.ambulanceEtaMinutes,
        assignedOfficerId: segment.assignedOfficerId,
        assignmentMethod: segment.assignmentMethod === 'MANUAL' ? 'MANUAL' : undefined
      })),
      tx
    );
  }, {
    maxWait: 5000,
    timeout: 20000
  });

  if (!corridorId) {
    throw new AppError('Failed to create corridor', 500, 'INTERNAL_ERROR');
  }

  const result = await prisma.corridor.findUnique({
    where: { id: corridorId },
    include: {
      emergency: true,
      routeSegments: {
        orderBy: { sequenceOrder: 'asc' },
        include: {
          junction: true,
          assignedOfficer: { select: { id: true, name: true, role: true } }
        }
      }
    }
  });

  void adminId;

  res.status(existingCorridor ? 200 : 201).json({
    corridor: formatCorridorResponse(result)
  });
}));

// PATCH /traffic/corridors/:id - Update corridor status/phase
trafficRouter.patch('/corridors/:id', validate(updateCorridorSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { currentRoutePhase, corridorStatus, routeChangeReason } = req.body;
  const actorId = req.user!.id;

  const existing = await prisma.corridor.findUnique({ where: { id } });
  if (!existing) {
    throw new AppError('Corridor not found', 404, 'NOT_FOUND');
  }

  const result = await prisma.$transaction(async (tx) => {
    const corridor = await tx.corridor.update({
      where: { id },
      data: {
        ...(currentRoutePhase !== undefined ? { currentRoutePhase } : {}),
        ...(corridorStatus !== undefined ? { corridorStatus } : {}),
        ...(routeChangeReason !== undefined ? { routeChangeReason } : {}),
        ...(corridorStatus === 'COMPLETED' || corridorStatus === 'CANCELLED' ? { completedAt: new Date() } : {}),
        updatedAt: new Date()
      },
      include: {
        emergency: true,
        routeSegments: {
          orderBy: { sequenceOrder: 'asc' },
          include: {
            junction: true,
            assignedOfficer: { select: { id: true, name: true, role: true } }
          }
        }
      }
    });

    await createCorridorEvent(
      tx,
      id,
      corridorStatus === 'COMPLETED' ? 'CORRIDOR_COMPLETED' :
      corridorStatus === 'CANCELLED' ? 'CORRIDOR_CANCELLED' :
      currentRoutePhase ? 'PHASE_CHANGED' : 'CORRIDOR_UPDATED',
      actorId,
      req.user!.role,
      { currentRoutePhase, corridorStatus, routeChangeReason }
    );

    return corridor;
  });

  res.json({ corridor: formatCorridorResponse(result) });
}));
