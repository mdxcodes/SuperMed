// Ambulance dispatch eligibility.
//
// A single source of truth for whether an ambulance may be selected by automatic
// matching. Both the matching engine and the inspection/provider workflows use
// it, so a rule cannot drift between "what the UI says" and "what dispatch uses".
//
// Rules are HARD, not preferences. An ambulance that fails any one of them is
// excluded even if it is the closest vehicle to the emergency: proximity never
// overrides an unmet mandatory eligibility check.

import { prisma } from '../lib/prisma.js';

export type EligibilityReason =
  | 'INACTIVE'
  | 'STATUS'
  | 'INSPECTION_FAILED'
  | 'INSPECTION_EXPIRED'
  | 'MANDATORY_EQUIPMENT'
  | 'NO_OPERATOR'
  | 'CAPABILITY'
  | null;

export interface EligibilityResult {
  eligible: boolean;
  /** Human-readable categories, for the provider UI and audit trail. */
  reasons: Exclude<EligibilityReason, null>[];
  /** When the ambulance last failed an inspection, if it did. */
  failedInspectionAt?: Date | null;
  /** Mandatory equipment that is non-functional or past expiry. */
  blockedEquipment?: { id: string; name: string; issue: string }[];
}

/**
 * Mandatory clinical capability check.
 *
 * A P1 emergency is a critical patient: not breathing, unconscious, or severe
 * bleeding. Only an ALS or ICU unit can deliver the required level of care, so
 * this is a hard requirement rather than a ranked preference. There is
 * deliberately NO fallback to a lower-capability unit — a nearby BLS vehicle
 * must not become selectable merely because it is closer.
 *
 * P2/P3 emergencies may be served by any ambulance type.
 */
export function isCapabilityMatched(ambulanceType: string, priority: string): boolean {
  if (priority === 'P1') {
    return ambulanceType === 'ALS' || ambulanceType === 'ICU';
  }
  return true;
}

/**
 * Evaluates whether an ambulance may be selected for a new emergency.
 *
 * @param ambulanceId the ambulance to evaluate
 * @param priority emergency priority (P1/P2/P3) — drives the capability rule
 * @param asOf reference time for expiry checks; defaults to now
 */
export async function isAmbulanceEligible(
  ambulanceId: string,
  priority: string,
  asOf: Date = new Date()
): Promise<EligibilityResult> {
  const ambulance = await prisma.ambulance.findUnique({
    where: { id: ambulanceId },
    include: {
      equipment: true,
      // The latest inspection decides current eligibility. History is retained
      // separately; only the most recent outcome is authoritative.
      inspections: {
        orderBy: { inspectedAt: 'desc' },
        take: 1,
      },
      operators: {
        where: {
          isActive: true,
          user: { isActive: true },
        },
        select: { id: true },
      },
    },
  });

  const reasons: Exclude<EligibilityReason, null>[] = [];

  if (!ambulance) {
    return {
      eligible: false,
      reasons: ['INACTIVE'],
      blockedEquipment: [],
    };
  }

  if (!ambulance.isActive) {
    reasons.push('INACTIVE');
  }

  // Vehicle status: MAINTENANCE and OUT_OF_SERVICE ambulances are unavailable.
  if (ambulance.status !== 'AVAILABLE') {
    reasons.push('STATUS');
  }

  // Inspection outcome.
  const latestInspection = ambulance.inspections[0];
  if (latestInspection) {
    if (latestInspection.outcome === 'FAIL') {
      reasons.push('INSPECTION_FAILED');
    } else if (
      latestInspection.outcome === 'CONDITIONAL_PASS' &&
      latestInspection.validUntil !== null &&
      latestInspection.validUntil < asOf
    ) {
      // A conditional pass is only valid until its stated date.
      reasons.push('INSPECTION_EXPIRED');
    }
  }

  // Mandatory equipment must be present, functional and unexpired.
  const blockedEquipment = ambulance.equipment
    .filter((item) => item.isMandatory)
    .filter((item) => {
      if (!item.isFunctional) return true;
      if (item.expiryDate !== null && item.expiryDate < asOf) return true;
      return false;
    })
    .map((item) => ({
      id: item.id,
      name: item.name,
      issue: !item.isFunctional
        ? 'NOT_FUNCTIONAL'
        : (item.expiryDate !== null && item.expiryDate < asOf ? 'EXPIRED' : 'UNKNOWN'),
    }));

  if (blockedEquipment.length > 0) {
    reasons.push('MANDATORY_EQUIPMENT');
  }

  // An ambulance with no active operator cannot respond.
  if (ambulance.operators.length === 0) {
    reasons.push('NO_OPERATOR');
  }

  // Mandatory clinical capability.
  if (!isCapabilityMatched(ambulance.type, priority)) {
    reasons.push('CAPABILITY');
  }

  const result: EligibilityResult = {
    eligible: reasons.length === 0,
    reasons,
    blockedEquipment,
  };

  if (reasons.includes('INSPECTION_FAILED') && latestInspection) {
    result.failedInspectionAt = latestInspection.inspectedAt;
  }

  return result;
}

/**
 * Returns the latest inspection outcome for display purposes, or null when the
 * ambulance has never been inspected.
 */
export async function getLatestInspectionOutcome(ambulanceId: string) {
  return prisma.ambulanceInspection.findFirst({
    where: { ambulanceId },
    orderBy: { inspectedAt: 'desc' },
    select: {
      id: true,
      outcome: true,
      validUntil: true,
      inspectedAt: true,
    },
  });
}
