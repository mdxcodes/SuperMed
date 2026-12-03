import { prisma } from '../lib/prisma.js';
import { getSystemUserId } from './systemUser.js';
import {
  selectOfficerForJunction,
  recordAssignmentDecision,
  getAssignmentPolicy,
  ACTIVE_TASK_STATUSES
} from '../services/officerAssignment.js';
import { recordEvent, type OutboxEntry } from '../realtime/eventBus.js';

// Simulated/demo route generator for corridor clearance.
// This is NOT a real routing engine and does not perform real navigation.
// It builds an ordered sequence of clearance tasks from seeded junctions
// so the prototype workflow can be demonstrated end to end.
//
// Officer selection is performed location-aware and idempotently by
// `activateCorridorPhase`, not by cycling through a fixed officer list.

export interface CorridorSegmentInput {
  sequenceOrder: number;
  junctionId?: string;
  roadSegmentName?: string;
  approachDirection?: string;
  /**
   * Optional explicit officer override. Only used for ADMIN-driven manual
   * assignment or seeded demo data; automatic activation ignores this and
   * assigns by proximity instead. `assignmentMethod: 'MANUAL'` marks it.
   */
  assignedOfficerId?: string;
  assignmentMethod?: 'MANUAL';
  ambulanceEtaMinutes?: number;
}

export async function getTrafficPoliceOfficers(): Promise<string[]> {
  const officers = await prisma.trafficPoliceProfile.findMany({
    where: {
      isActive: true,
      user: { isActive: true }
    },
    orderBy: { createdAt: 'asc' }
  });

  return officers.map(o => o.userId);
}

// Build a demo corridor from seeded active junctions.
// Officers are intentionally NOT assigned here: selection happens in
// activateCorridorPhase using the location-aware ranking so results stay
// reproducible and auditable.
export async function buildDemoCorridorSegments(
  routePhase: 'TO_PATIENT' | 'TO_HOSPITAL',
  junctionCount: number = 3
): Promise<CorridorSegmentInput[]> {
  const junctions = await prisma.junction.findMany({
    where: { isActive: true },
    orderBy: { name: 'asc' },
    take: junctionCount
  });

  if (junctions.length === 0) return [];

  // Officer assignment is deferred to activateCorridorPhase, which ranks
  // eligible on-duty officers by proximity to each junction.
  return junctions.map((junction, index) => {
    const directions = junction.approachDirections
      ? junction.approachDirections.split(',').filter(Boolean)
      : [];

    return {
      sequenceOrder: index + 1,
      junctionId: junction.id,
      roadSegmentName: `${junction.name} approach`,
      approachDirection: directions[0] ?? 'UNKNOWN',
      ambulanceEtaMinutes: 3 + index * 3
    };
  });
}

// Activate a corridor phase idempotently for an emergency.
export async function activateCorridorPhase(
  emergencyId: string,
  routePhase: 'TO_PATIENT' | 'TO_HOSPITAL',
  segments: CorridorSegmentInput[],
  txClient?: any,
  outbox?: OutboxEntry[]
) {
  const db = txClient || prisma;

  if (segments.length === 0) {
    return null;
  }

  const systemUserId = await getSystemUserId();
  const policy = getAssignmentPolicy();
  const events: OutboxEntry[] = outbox ?? [];

  const existing = await db.corridor.findUnique({
    where: { emergencyId }
  });

  let corridorId: string;
  let corridorWasCreated = false;

  if (existing) {
    corridorId = existing.id;
    await db.corridor.update({
      where: { id: corridorId },
      data: {
        currentRoutePhase: routePhase,
        corridorStatus: 'ACTIVE',
        updatedAt: new Date()
      }
    });
  } else {
    const created = await db.corridor.create({
      data: {
        emergencyId,
        currentRoutePhase: routePhase,
        corridorStatus: 'ACTIVE'
      }
    });
    corridorId = created.id;
    corridorWasCreated = true;

    await db.corridorEvent.create({
      data: {
        corridorId,
        eventType: 'CORRIDOR_CREATED',
        actorId: systemUserId,
        actorRole: 'ADMIN',
        details: JSON.stringify({ emergencyId, routePhase, segmentCount: segments.length })
      }
    });
  }

  // Corridor phase activation is visible to every party on this emergency.
  events.push(await recordEvent(db, {
    eventType: 'CORRIDOR_PHASE_ACTIVATED',
    emergencyId,
    payload: {
      emergencyId,
      corridorId,
      routePhase,
      segmentCount: segments.length
    }
  }));
  void corridorWasCreated;

  // Officers already selected for an earlier segment in this same activation,
  // so one officer does not win several junctions at once except when capacity
  // genuinely allows it.
  const assignedThisRun = new Map<string, number>();
  const createdTaskIds: string[] = [];
  let lastNoCandidateReason: string | null = null;

  for (const segment of segments) {
    // The unique constraint (corridorId, routePhase, sequenceOrder) is the real
    // concurrency guard; findUnique is used so a retry resolves to one segment.
    const existingSegment = await db.routeSegment.findUnique({
      where: {
        corridorId_routePhase_sequenceOrder: {
          corridorId,
          routePhase,
          sequenceOrder: segment.sequenceOrder
        }
      }
    });

    let segmentId: string;

    if (existingSegment) {
      segmentId = existingSegment.id;
      await db.routeSegment.update({
        where: { id: segmentId },
        data: {
          junctionId: segment.junctionId ?? null,
          roadSegmentName: segment.roadSegmentName ?? null,
          approachDirection: segment.approachDirection ?? null,
          ambulanceEtaMinutes: segment.ambulanceEtaMinutes ?? null,
          updatedAt: new Date()
        }
      });
    } else {
      const created = await db.routeSegment.create({
        data: {
          corridorId,
          emergencyId,
          routePhase,
          sequenceOrder: segment.sequenceOrder,
          junctionId: segment.junctionId ?? null,
          name: segment.roadSegmentName ?? `Segment ${segment.sequenceOrder}`,
          status: 'PENDING',
          assignedOfficerId: null,
          ambulanceEtaMinutes: segment.ambulanceEtaMinutes ?? null,
          // Provide default coordinates based on junction location for seeding.
          // These are fictional placeholder coords so the segment is geometrically valid.
          startLat: Number(segment.junctionId) || 22.7196,
          startLng: Number(segment.junctionId) || 75.8577,
          endLat: (Number(segment.junctionId) || 22.7196) + 0.002,
          endLng: (Number(segment.junctionId) || 75.8577) + 0.002
        }
      });
      segmentId = created.id;
    }

    // Assignment only ever runs for tasks that are still PENDING and have no
    // officer. Anything already in progress, cleared, blocked or passed keeps
    // its officer, so a duplicate activation is a genuine no-op.
    const existingTask = await db.clearanceTask.findFirst({
      where: { routeSegmentId: segmentId }
    });

    const canAssign = !existingTask ||
        (existingTask.taskStatus === 'PENDING' && existingTask.assignedOfficerId === null);

    if (existingTask && !canAssign) {
      // Already assigned and not resettable: keep the segment's recorded
      // officer exactly as they are.
      await db.routeSegment.update({
        where: { id: segmentId },
        data: {
          assignedOfficerId: existingTask.assignedOfficerId ?? undefined,
          updatedAt: new Date()
        }
      });
      continue;
    }

    let taskId: string;
    let taskAssignee: string | null = null;

    {
      let assignmentMethod: 'CURRENT_LOCATION' | 'BASE_LOCATION' | 'MANUAL' | 'UNASSIGNED' = 'UNASSIGNED';
      let selectedOfficerId: string | null = null;
      let junctionName: string | null = null;

      if (segment.assignmentMethod === 'MANUAL' && segment.assignedOfficerId) {
        // Explicit admin-driven override, validated below.
        const officer = await db.user.findUnique({
          where: { id: segment.assignedOfficerId },
          select: { id: true, role: true, isActive: true }
        });
        if (!officer || officer.role !== 'TRAFFIC_POLICE' || !officer.isActive) {
          throw new Error('Manual assignment requires an active traffic police officer');
        }
        selectedOfficerId = officer.id;
        assignmentMethod = 'MANUAL';
      } else if (segment.junctionId) {
        // Location-aware automatic selection.
        const junction = await db.junction.findUnique({ where: { id: segment.junctionId } });
        if (junction) {
          junctionName = junction.name;
          const exclude: string[] = [];
          for (const [officerId, count] of assignedThisRun.entries()) {
            if (count >= policy.maxActiveTasksPerOfficer) exclude.push(officerId);
          }

          const selection = await selectOfficerForJunction(
            { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
            { policy, excludeOfficerIds: exclude }
          );

          if (selection.selected) {
            selectedOfficerId = selection.selected.officerId;
            assignmentMethod = selection.selected.locationSource;
            assignedThisRun.set(
              selectedOfficerId,
              (assignedThisRun.get(selectedOfficerId) ?? 0) + 1
            );
          } else {
            lastNoCandidateReason = selection.noCandidateReason ?? 'NO_OFFICERS';
          }

          await recordAssignmentDecision({
            clearanceTaskId: null,
            routeSegmentId: segmentId,
            emergencyId,
            corridorId,
            assignmentMethod: selection.selected ? selection.selected.locationSource : 'UNASSIGNED',
            selection,
            decidedByUserId: systemUserId,
            tx: db
          });
        }
      }

      if (existingTask) {
        taskId = existingTask.id;
        taskAssignee = selectedOfficerId;
        await db.clearanceTask.update({
          where: { id: existingTask.id },
          data: {
            assignedOfficerId: selectedOfficerId,
            assignmentMethod,
            // A PENDING task that now has an officer counts as notified.
            notifiedAt: selectedOfficerId ? new Date() : null,
            updatedAt: new Date()
          }
        });
      } else {
        // The task is always created, even with no officer, so an unassigned
        // segment stays visible and actionable by an administrator.
        const created = await db.clearanceTask.create({
          data: {
            routeSegmentId: segmentId,
            emergencyId,
            assignedOfficerId: selectedOfficerId,
            assignmentMethod,
            taskStatus: 'PENDING',
            notifiedAt: selectedOfficerId ? new Date() : null
          }
        });
        taskId = created.id;
        taskAssignee = selectedOfficerId;
        createdTaskIds.push(created.id);
      }

      await db.routeSegment.update({
        where: { id: segmentId },
        data: {
          assignedOfficerId: taskAssignee,
          updatedAt: new Date()
        }
      });

      await db.clearanceTaskEvent.create({
        data: {
          clearanceTaskId: taskId,
          eventType: existingTask ? 'TASK_UPDATED' : 'TASK_CREATED',
          actorId: systemUserId,
          actorRole: 'ADMIN',
          details: JSON.stringify({
            routePhase,
            sequenceOrder: segment.sequenceOrder,
            junctionId: segment.junctionId,
            assignedOfficerId: taskAssignee,
            assignmentMethod,
            unassigned: taskAssignee === null
          })
        }
      });

      // Real-time notifications for this task. Scoped so only the affected
      // officer (and the parties on this emergency) receive them.
      const taskPayload = {
        emergencyId,
        corridorId,
        routeSegmentId: segmentId,
        clearanceTaskId: taskId,
        junctionId: segment.junctionId ?? null,
        junctionName: junctionName,
        routePhase,
        taskStatus: 'PENDING',
        assignmentMethod,
        sequenceOrder: segment.sequenceOrder
      };

      events.push(await recordEvent(db, {
        eventType: 'CLEARANCE_TASK_CREATED',
        emergencyId,
        payload: taskPayload
      }));

      if (taskAssignee) {
        events.push(await recordEvent(db, {
          eventType: 'CLEARANCE_TASK_ASSIGNED',
          officerId: taskAssignee,
          emergencyId,
          payload: { ...taskPayload, officerId: taskAssignee }
        }));
      } else {
        events.push(await recordEvent(db, {
          eventType: 'TASK_REMAINS_UNASSIGNED',
          emergencyId,
          role: 'ADMIN',
          payload: {
            ...taskPayload,
            unassignedCount: 1,
            noCandidateReason: lastNoCandidateReason ?? 'NO_OFFICERS'
          }
        }));
      }
    }
  }

  await db.corridorEvent.create({
    data: {
      corridorId,
      eventType: 'PHASE_CHANGED',
      actorId: systemUserId,
      actorRole: 'ADMIN',
      details: JSON.stringify({ emergencyId, routePhase, segmentCount: segments.length })
    }
  });

  if (outbox) {
    void createdTaskIds;
  }

  return corridorId;
}

// Helper: Format corridor response
export function formatCorridorResponse(corridor: any) {
  const segments = (corridor.routeSegments || []).map((s: any) => ({
    id: s.id,
    sequenceOrder: s.sequenceOrder,
    routePhase: s.routePhase,
    clearanceState: s.clearanceState,
    // How the officer was selected: CURRENT_LOCATION, BASE_LOCATION, MANUAL or
    // UNASSIGNED when no eligible officer could be found.
    assignmentMethod: s.assignmentMethod ?? 'UNASSIGNED',
    junction: s.junction
      ? {
          id: s.junction.id,
          name: s.junction.name,
          description: s.junction.description,
          latitude: s.junction.latitude,
          longitude: s.junction.longitude,
          approachDirections: s.junction.approachDirections
            ? s.junction.approachDirections.split(',').filter(Boolean)
            : [],
          signalState: s.junction.signalState
        }
      : null,
    roadSegmentName: s.roadSegmentName,
    approachDirection: s.approachDirection,
    assignedOfficer: s.assignedOfficer
      ? {
          id: s.assignedOfficer.id,
          name: s.assignedOfficer.name,
          role: s.assignedOfficer.role
        }
      : null,
    ambulanceEtaMinutes: s.ambulanceEtaMinutes,
    ambulanceApproachTime: s.ambulanceApproachTime?.toISOString?.() ?? null,
    clearedAt: s.clearedAt?.toISOString?.() ?? null,
    passedAt: s.passedAt?.toISOString?.() ?? null,
    createdAt: s.createdAt?.toISOString?.() ?? null,
    updatedAt: s.updatedAt?.toISOString?.() ?? null
  }));

  return {
    id: corridor.id,
    emergencyId: corridor.emergencyId,
    currentRoutePhase: corridor.currentRoutePhase,
    corridorStatus: corridor.corridorStatus,
    routeChangeReason: corridor.routeChangeReason ?? null,
    previousCorridorId: corridor.previousCorridorId ?? null,
    segments,
    createdAt: corridor.createdAt.toISOString(),
    updatedAt: corridor.updatedAt.toISOString(),
    completedAt: corridor.completedAt?.toISOString?.() ?? null
  };
}
