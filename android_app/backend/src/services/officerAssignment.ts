// Location-aware traffic officer assignment policy.
//
// Replaces the previous deterministic officer-cycling heuristic with an
// auditable, reproducible proximity ranking. This is a proximity heuristic over
// simulated junction coordinates, not a routing engine: distances are
// straight-line and are never converted into travel time or ETA.

import { prisma } from '../lib/prisma.js';
import { haversineMetres, isValidCoordinate, InvalidCoordinateError } from '../utils/geo.js';

/** How an officer was selected for a clearance task. */
export type AssignmentMethod = 'CURRENT_LOCATION' | 'BASE_LOCATION' | 'MANUAL' | 'UNASSIGNED';

export interface AssignmentPolicy {
  /** Maximum number of simultaneously active tasks per officer. */
  maxActiveTasksPerOfficer: number;
  /** A current location older than this is considered stale (ms). */
  currentLocationFreshnessMs: number;
  /** Whether a designated base location may be used when current is stale. */
  allowBaseLocationFallback: boolean;
  /** Duty statuses considered eligible for automatic assignment. */
  eligibleDutyStatuses: string[];
}

const DEFAULT_POLICY: AssignmentPolicy = {
  // Configurable via environment; a hard cap of 10 keeps a typo from disabling
  // the workload limit entirely.
  maxActiveTasksPerOfficer: parsePositiveInt(
    process.env.TRAFFIC_MAX_ACTIVE_TASKS_PER_OFFICER,
    3,
    10
  ),
  // Default policy: five minutes for current-location assignment.
  currentLocationFreshnessMs: parsePositiveInt(
    process.env.TRAFFIC_LOCATION_FRESHNESS_MS,
    5 * 60 * 1000,
    24 * 60 * 60 * 1000
  ),
  allowBaseLocationFallback: process.env.TRAFFIC_ALLOW_BASE_FALLBACK !== 'false',
  eligibleDutyStatuses: (process.env.TRAFFIC_ELIGIBLE_DUTY_STATUSES || 'ON_DUTY')
    .split(',')
    .map(s => s.trim().toUpperCase())
    .filter(Boolean)
};

function parsePositiveInt(raw: string | undefined, fallback: number, max: number): number {
  if (raw === undefined || raw.trim() === '') return fallback;
  const parsed = Number(raw);
  if (!Number.isFinite(parsed)) return fallback;
  const asInt = Math.floor(parsed);
  if (asInt < 1) return 1;
  if (asInt > max) return max;
  return asInt;
}

export function getAssignmentPolicy(): AssignmentPolicy {
  return { ...DEFAULT_POLICY };
}

export interface OfficerCandidate {
  officerId: string;
  /** Latitude/longitude actually used for ranking. */
  latitude: number;
  longitude: number;
  /** Which measurement was used. */
  locationSource: 'CURRENT_LOCATION' | 'BASE_LOCATION';
  /** Freshness of the measurement used for ranking. */
  locationUpdatedAt: Date | null;
  /** Active task count at the moment of ranking. */
  workload: number;
  /** Distance in metres to the junction. */
  distanceMetres: number;
  stale: boolean;
}

export type NoCandidateReason =
  | 'NO_OFFICERS'
  | 'ALL_OFF_DUTY'
  | 'ALL_INACTIVE'
  | 'NO_LOCATION'
  | 'LOCATION_STALE'
  | 'WORKLOAD_FULL'
  | 'UNKNOWN';

export interface AssignmentSelection {
  selected: OfficerCandidate | null;
  candidates: OfficerCandidate[];
  /** Reasonable explanation for the decision, safe to store in audit records. */
  reason: string;
  noCandidateReason: NoCandidateReason | null;
}

/**
 * Task statuses that consume an officer's capacity.
 * Terminal states (PASSED, CANCELLED, EXPIRED) do not occupy an officer.
 */
const ACTIVE_TASK_STATUSES = ['PENDING', 'PREPARING', 'CLEARED', 'BLOCKED'];

function isFresh(
  updatedAt: Date | null,
  freshnessMs: number,
  now: Date
): boolean {
  if (!updatedAt) return false;
  const age = now.getTime() - updatedAt.getTime();
  if (!Number.isFinite(age)) return false;
  // A future timestamp is treated as stale rather than trusted blindly.
  if (age < 0) return false;
  return age <= freshnessMs;
}

/**
 * Finds the ideal officer for a junction.
 *
 * The ranking is fully deterministic for identical inputs:
 *   1. eligible officers only
 *   2. shortest distance to the junction
 *   3. lower active workload
 *   4. stable officer identifier as the final tie-breaker
 */
export async function selectOfficerForJunction(
  junction: { id: string; latitude: number | null; longitude: number | null },
  options: {
    policy?: AssignmentPolicy;
    now?: Date;
    /** Officers to exclude, e.g. one already assigned to a nearby segment. */
    excludeOfficerIds?: string[];
  } = {}
): Promise<AssignmentSelection> {
  const policy = options.policy ?? getAssignmentPolicy();
  const now = options.now ?? new Date();

  // A junction without usable coordinates cannot be ranked at all. Explicitly
  // reporting the task as unassigned is safer than silently cycling officers.
  if (junction.latitude === null || junction.longitude === null) {
    return {
      selected: null,
      candidates: [],
      reason: 'Junction has no usable coordinates; location-aware assignment not possible',
      noCandidateReason: 'NO_LOCATION'
    };
  }
  if (!isValidCoordinate(junction.latitude, junction.longitude)) {
    return {
      selected: null,
      candidates: [],
      reason: 'Junction coordinates are out of range; location-aware assignment not possible',
      noCandidateReason: 'NO_LOCATION'
    };
  }

  const exclude = new Set(options.excludeOfficerIds ?? []);

  const profiles = await prisma.trafficPoliceProfile.findMany({
    where: {
      isActive: true,
      user: { isActive: true, role: 'TRAFFIC_POLICE' }
    },
    include: {
      user: { select: { id: true, isActive: true } }
    },
    orderBy: { userId: 'asc' }
  });

  if (profiles.length === 0) {
    return {
      selected: null,
      candidates: [],
      reason: 'No traffic police profiles exist',
      noCandidateReason: 'NO_OFFICERS'
    };
  }

  // Gather workload for all candidate officers in a single grouped query.
  const officerIds = profiles.map(p => p.userId);
  const workloadCounts = await prisma.clearanceTask.groupBy({
    by: ['assignedOfficerId'],
    where: {
      assignedOfficerId: { in: officerIds },
      taskStatus: { in: ACTIVE_TASK_STATUSES }
    },
    _count: { assignedOfficerId: true }
  });

  const workloadById = new Map<string, number>(
    workloadCounts.map((w: any) => [w.assignedOfficerId, w._count.assignedOfficerId])
  );

  const candidates: OfficerCandidate[] = [];
  const rejectionReasons: string[] = [];

  let sawOnDuty = false;
  // A location usable for ranking (fresh current, or an approved base fallback).
  let sawAssignableLocation = false;

  for (const profile of profiles) {
    const officerId = profile.userId;

    if (!profile.isActive || !profile.user.isActive) continue;
    if (exclude.has(officerId)) {
      rejectionReasons.push(`${officerId}: already assigned nearby`);
      continue;
    }
    if (!policy.eligibleDutyStatuses.includes(profile.dutyStatus)) {
      rejectionReasons.push(`${officerId}: dutyStatus=${profile.dutyStatus}`);
      continue;
    }
    sawOnDuty = true;

    const workload = workloadById.get(officerId) ?? 0;
    const atCapacity = workload >= policy.maxActiveTasksPerOfficer;

    // Determine which location to use for ranking before applying the capacity
    // rule, so the reported no-candidate reason stays accurate.
    let latitude: number | null = null;
    let longitude: number | null = null;
    let locationSource: 'CURRENT_LOCATION' | 'BASE_LOCATION' | null = null;
    let locationUpdatedAt: Date | null = null;
    let stale = false;

    const hasCurrent = profile.currentLatitude !== null && profile.currentLongitude !== null;
    if (hasCurrent && isValidCoordinate(profile.currentLatitude, profile.currentLongitude)) {
      const updatedAt = profile.currentLocationUpdatedAt ?? null;
      if (isFresh(updatedAt, policy.currentLocationFreshnessMs, now)) {
        latitude = profile.currentLatitude;
        longitude = profile.currentLongitude;
        locationSource = 'CURRENT_LOCATION';
        locationUpdatedAt = updatedAt;
        sawAssignableLocation = true;
      } else {
        stale = true;
      }
    }

    // Approved base-location fallback when the current fix is absent or stale.
    if (!locationSource && policy.allowBaseLocationFallback) {
      const hasBase = profile.baseLatitude !== null && profile.baseLongitude !== null;
      if (hasBase && isValidCoordinate(profile.baseLatitude, profile.baseLongitude)) {
        latitude = profile.baseLatitude;
        longitude = profile.baseLongitude;
        locationSource = 'BASE_LOCATION';
        locationUpdatedAt = null;
        sawAssignableLocation = true;
      }
    }

    if (!locationSource) {
      rejectionReasons.push(
        `${officerId}: ${stale ? 'stale location' : 'no usable location'}`
      );
      continue;
    }

    if (atCapacity) {
      rejectionReasons.push(`${officerId}: workload ${workload} at capacity`);
      continue;
    }

    // `locationSource` being set guarantees latitude/longitude are non-null and
    // in range (validated above), so the non-null assertions are safe.
    const officerLatitude = latitude as number;
    const officerLongitude = longitude as number;

    let distanceMetres: number;
    try {
      distanceMetres = haversineMetres(
        { latitude: officerLatitude, longitude: officerLongitude },
        { latitude: junction.latitude, longitude: junction.longitude }
      );
    } catch (error) {
      if (error instanceof InvalidCoordinateError) {
        rejectionReasons.push(`${officerId}: invalid location`);
        continue;
      }
      throw error;
    }

    candidates.push({
      officerId,
      latitude: officerLatitude,
      longitude: officerLongitude,
      locationSource: locationSource as 'CURRENT_LOCATION' | 'BASE_LOCATION',
      locationUpdatedAt,
      workload,
      distanceMetres,
      stale
    });
  }

  if (candidates.length === 0) {
    const reason = describeNoCandidates(sawOnDuty, sawAssignableLocation, rejectionReasons, policy);
    return {
      selected: null,
      candidates: [],
      reason,
      noCandidateReason: classifyNoCandidates(sawOnDuty, sawAssignableLocation)
    };
  }

  // Deterministic ranking: distance, then workload, then stable officer id.
  candidates.sort((a, b) => {
    if (a.distanceMetres !== b.distanceMetres) return a.distanceMetres - b.distanceMetres;
    if (a.workload !== b.workload) return a.workload - b.workload;
    return a.officerId.localeCompare(b.officerId);
  });

  const selected = candidates[0];

  return {
    selected,
    candidates,
    reason:
      `nearest eligible officer at ${Math.round(selected.distanceMetres)} m ` +
      `via ${selected.locationSource}` +
      (selected.stale ? ' (base fallback)' : '') +
      `; workload ${selected.workload}/${policy.maxActiveTasksPerOfficer}; ` +
      `${candidates.length} eligible candidate(s)`,
    noCandidateReason: null
  };
}

function classifyNoCandidates(sawOnDuty: boolean, sawAssignableLocation: boolean): NoCandidateReason {
  if (!sawOnDuty) return 'ALL_OFF_DUTY';
  if (!sawAssignableLocation) return 'NO_LOCATION';
  return 'WORKLOAD_FULL';
}

function describeNoCandidates(
  sawOnDuty: boolean,
  sawAssignableLocation: boolean,
  rejections: string[],
  policy: AssignmentPolicy
): string {
  const hints = rejections.slice(0, 8).join('; ');
  if (!sawOnDuty) {
    return `No on-duty officers (dutyStatus must be ${policy.eligibleDutyStatuses.join('/')})`;
  }
  if (!sawAssignableLocation) {
    return `No on-duty officer has an assignable location (fresh within ${policy.currentLocationFreshnessMs}ms, or an approved base fallback)`;
  }
  return `No eligible officer: on-duty candidates all at capacity (${policy.maxActiveTasksPerOfficer}) [${hints}]`;
}

/**
 * Records an assignment decision so the choice can be reconstructed and audited.
 * Location data is reduced to what the decision actually needs - precise
 * coordinates are not persisted here beyond the distance used for ranking.
 */
export async function recordAssignmentDecision(params: {
  clearanceTaskId?: string | null;
  routeSegmentId: string;
  emergencyId: string;
  corridorId: string;
  assignmentMethod: AssignmentMethod;
  selection: AssignmentSelection;
  decidedByUserId: string;
  tx?: any;
}) {
  const db = params.tx ?? prisma;
  const { selection } = params;
  const selected = selection.selected;

  return db.assignmentDecision.create({
    data: {
      clearanceTaskId: params.clearanceTaskId ?? null,
      routeSegmentId: params.routeSegmentId,
      emergencyId: params.emergencyId,
      corridorId: params.corridorId,
      assignmentMethod: params.assignmentMethod,
      selectedOfficerId: selected?.officerId ?? null,
      junctionId: null, // filled by caller where available
      distanceMetres: selected ? selected.distanceMetres : null,
      locationSourceUsed: selected?.locationSource ?? null,
      locationUpdatedAt: selected?.locationUpdatedAt ?? null,
      officerWorkloadAtSelection: selected?.workload ?? null,
      eligibleCandidateCount: selection.candidates.length,
      consideredCandidateCount: selection.candidates.length,
      noCandidateReason: selected ? null : selection.noCandidateReason,
      candidateDetails: JSON.stringify(
        selection.candidates.slice(0, 20).map(c => ({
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

export { ACTIVE_TASK_STATUSES };
