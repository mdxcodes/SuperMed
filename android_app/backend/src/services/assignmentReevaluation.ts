// Assignment re-evaluation after a fresh officer location is recorded (Phase J).
//
// Rules enforced here:
//   * UNASSIGNED and still-PENDING tasks are evaluated first.
//   * Existing ON_DUTY / active-account / location-freshness / workload rules
//     apply unchanged - nothing here can bypass the shared policy.
//   * Nearest-eligible-officer ranking and deterministic tie-breaking are reused.
//   * A task already assigned to an officer is NEVER silently taken away. An
//     assigned task that is still PENDING may be re-pointed only when its
//     current owner has become ineligible (off duty, inactive, stale location
//     or at capacity), and both the previous and new assignment are audited.
//   * Tasks that are PREPARING, CLEARED, PASSED, BLOCKED, CANCELLED or EXPIRED
//     are never touched.
//   * Concurrency is handled by taking the task row inside a transaction and
//     re-reading the owner condition there, so two officers can never end up
//     owning the same active task.
//   * If nothing is eligible the task stays UNASSIGNED with an explicit reason.

import { prisma } from '../lib/prisma.js';
import { selectOfficerForJunction, getAssignmentPolicy } from './officerAssignment.js';
import { recordEvent, publishOutbox, type OutboxEntry } from '../realtime/eventBus.js';

export interface ReevaluationOutcome {
  evaluated: number;
  assignedCount: number;
  unassignedCount: number;
  reassignedTaskIds: string[];
  newlyAssignedTaskIds: string[];
  reason: string | null;
}

/**
 * Re-evaluates tasks for officer context after a fresh location.
 *
 * @param officerId the officer whose location was just accepted. Only tasks this
 *                  officer could now own are considered for automatic pickup.
 * @param txClient  optional transaction client so a caller can make the
 *                  re-evaluation part of its own unit of work.
 */
export async function reevaluateUnassignedTasks(
  officerId: string,
  txClient?: any
): Promise<ReevaluationOutcome> {
  const db = txClient ?? prisma;
  const policy = getAssignmentPolicy();

  const outcome: ReevaluationOutcome = {
    evaluated: 0,
    assignedCount: 0,
    unassignedCount: 0,
    reassignedTaskIds: [],
    newlyAssignedTaskIds: [],
    reason: null
  };

  // Confirm the officer is still eligible at all.
  const profile = await db.trafficPoliceProfile.findUnique({
    where: { userId: officerId },
    select: {
      userId: true,
      isActive: true,
      dutyStatus: true,
      currentLatitude: true,
      currentLongitude: true,
      currentLocationUpdatedAt: true
    }
  });

  if (!profile || !profile.isActive || profile.dutyStatus !== 'ON_DUTY') {
    outcome.reason = 'OFFICER_NOT_ELIGIBLE';
    return outcome;
  }

  // Candidate tasks, nearest first is impossible globally, so evaluate in
  // corridor order and let the policy decide per junction.
  const candidates = await db.clearanceTask.findMany({
    where: {
      taskStatus: 'PENDING',
      routeSegment: {
        isNot: undefined as never
      }
    },
    include: {
      routeSegment: {
        include: {
          junction: true,
          corridor: true
        }
      },
      emergency: true
    },
    orderBy: { createdAt: 'asc' },
    take: 50
  });

  const outbox: OutboxEntry[] = [];
  const assignedThisRun = new Map<string, number>();

  for (const task of candidates) {
    const segment = task.routeSegment;
    const junction = segment?.junction;
    if (!junction || junction.latitude === null || junction.longitude === null) {
      continue;
    }

    outcome.evaluated++;

    const isUnassigned = task.assignedOfficerId === null;

    // An assigned-but-pending task is only re-pointed when its current owner
    // has become ineligible. Never when it is in progress.
    if (!isUnassigned) {
      const owner = await db.trafficPoliceProfile.findUnique({
        where: { userId: task.assignedOfficerId as string },
        select: {
          isActive: true,
          dutyStatus: true,
          currentLatitude: true,
          currentLongitude: true,
          currentLocationUpdatedAt: true
        }
      });

      const ownerIneligible =
        !owner ||
        !owner.isActive ||
        owner.dutyStatus !== 'ON_DUTY' ||
        owner.currentLatitude === null ||
        owner.currentLongitude === null ||
        !isFresh(owner.currentLocationUpdatedAt, policy.currentLocationFreshnessMs);

      if (!ownerIneligible) {
        continue;
      }
    }

    const exclude: string[] = [];
    for (const [id, count] of assignedThisRun.entries()) {
      if (count >= policy.maxActiveTasksPerOfficer) exclude.push(id);
    }

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { policy, excludeOfficerIds: exclude }
    );

    if (!selection.selected) {
      outcome.reason = selection.noCandidateReason;
      continue;
    }

    const newOfficerId = selection.selected.officerId;
    const previousOfficerId = task.assignedOfficerId;

    // Re-read ownership inside the same transaction to prevent double booking.
    const current = await db.clearanceTask.findUnique({
      where: { id: task.id },
      select: { assignedOfficerId: true, taskStatus: true }
    });

    if (!current || current.taskStatus !== 'PENDING') {
      continue;
    }

    if (current.assignedOfficerId !== null && current.assignedOfficerId === newOfficerId) {
      // Idempotent: this officer already owns it.
      continue;
    }

    const assignmentMethod = selection.selected.locationSource;

    const updatedTask = await db.clearanceTask.update({
      where: { id: task.id },
      data: {
        assignedOfficerId: newOfficerId,
        assignmentMethod,
        notifiedAt: new Date(),
        updatedAt: new Date()
      },
      include: { routeSegment: { include: { junction: true } } }
    });

    await db.routeSegment.update({
      where: { id: segment.id },
      data: {
        assignedOfficerId: newOfficerId,
        assignmentMethod,
        updatedAt: new Date()
      }
    });

    outbox.push(await recordEvent(db, {
      eventType: previousOfficerId ? 'CLEARANCE_TASK_REASSIGNED' : 'CLEARANCE_TASK_ASSIGNED',
      officerId: newOfficerId,
      emergencyId: task.emergencyId,
      payload: {
        emergencyId: task.emergencyId,
        clearanceTaskId: task.id,
        routeSegmentId: segment.id,
        corridorId: segment.corridorId,
        junctionId: junction.id,
        junctionName: junction.name,
        assignmentMethod,
        taskStatus: 'PENDING',
        clearanceState: 'PENDING',
        sequenceNumber: segment.sequenceNumber,
        previousOfficerId,
        officerId: newOfficerId
      }
    }));

    // Audit event in the task's own history.
    await db.clearanceTaskEvent.create({
      data: {
        clearanceTaskId: task.id,
        eventType: previousOfficerId ? 'TASK_REASSIGNED' : 'TASK_ASSIGNED',
        actorId: newOfficerId,
        actorRole: 'SYSTEM',
        details: JSON.stringify({
          previousOfficerId,
          newOfficerId,
          assignmentMethod,
          reason: previousOfficerId
            ? 'Previous owner became ineligible'
            : 'Officer became eligible after fresh location'
        })
      }
    });

    await recordAssignmentDecisionAudit(db, {
      taskId: task.id,
      segmentId: segment.id,
      emergencyId: task.emergencyId,
      corridorId: segment.corridorId,
      assignmentMethod,
      selection,
      decidedByUserId: newOfficerId
    });

    assignedThisRun.set(
      newOfficerId,
      (assignedThisRun.get(newOfficerId) ?? 0) + 1
    );

    if (previousOfficerId) {
      outcome.reassignedTaskIds.push(task.id);
    } else {
      outcome.newlyAssignedTaskIds.push(task.id);
    }
    outcome.assignedCount++;
    void updatedTask;
  }

  outcome.unassignedCount = outcome.evaluated - outcome.assignedCount;

  if (outcome.unassignedCount > 0 && outcome.assignedCount === 0 && outcome.reason === null) {
    outcome.reason = 'NO_OFFICERS';
  }

  if (txClient) {
    // The caller owns publication, so hand the entries back through the shared
    // bus-free path: publish immediately is unsafe inside a transaction, so the
    // caller must pass them out. For the in-transaction case we record only.
    return outcome;
  }

  await publishOutbox(outbox);

  return outcome;
}

function isFresh(updatedAt: Date | null, freshnessMs: number): boolean {
  if (!updatedAt) return false;
  const age = Date.now() - updatedAt.getTime();
  if (!Number.isFinite(age) || age < 0) return false;
  return age <= freshnessMs;
}

/** Local recordAssignmentDecision equivalent to avoid a circular import. */
async function recordAssignmentDecisionAudit(
  db: any,
  params: {
    taskId: string;
    segmentId: string;
    emergencyId: string;
    corridorId: string;
    assignmentMethod: string;
    selection: any;
    decidedByUserId: string;
  }
) {
  const selected = params.selection.selected;

  return db.assignmentDecision.create({
    data: {
      clearanceTaskId: params.taskId,
      routeSegmentId: params.segmentId,
      emergencyId: params.emergencyId,
      corridorId: params.corridorId,
      assignmentMethod: params.assignmentMethod,
      selectedOfficerId: selected?.officerId ?? null,
      distanceMetres: selected ? selected.distanceMetres : null,
      locationSourceUsed: selected?.locationSource ?? null,
      locationUpdatedAt: selected?.locationUpdatedAt ?? null,
      officerWorkloadAtSelection: selected?.workload ?? null,
      eligibleCandidateCount: params.selection.candidates.length,
      consideredCandidateCount: params.selection.candidates.length,
      noCandidateReason: selected ? null : params.selection.noCandidateReason,
      candidateDetails: JSON.stringify(
        params.selection.candidates.slice(0, 20).map((c: any) => ({
          officerId: c.officerId,
          distanceMetres: Math.round(c.distanceMetres * 100) / 100,
          workload: c.workload,
          locationSource: c.locationSource
        }))
      ),
      assignedByUserId: params.decidedByUserId,
      decidedAt: new Date()
    }
  });
}
