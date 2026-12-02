// Ambulance location tracking: freshness classification and trip eligibility.
//
// Two concerns live here, deliberately in one place so the ingestion endpoint,
// the admin snapshot and the realtime event can never disagree about them:
//
//   1. Which trips may be tracked at all.
//   2. Whether a persisted coordinate counts as live, stale, or unusable.
//
// The server receipt time (`locationUpdatedAt`) is the authoritative freshness
// reference. A device-supplied timestamp is provenance only: a skewed phone
// clock must never make an old fix look current, so it is recorded but never
// trusted for the live/stale decision.

/** Trip states in which an operator may report the ambulance's position. */
const TRACKABLE_TRIP_STATES = new Set([
  'ACCEPTED',
  'EN_ROUTE_TO_PATIENT',
  'PATIENT_REACHED',
  'PATIENT_ONBOARD',
  'EN_ROUTE_TO_HOSPITAL',
  'ARRIVED_AT_HOSPITAL',
]);

/**
 * A coordinate is considered LIVE within this window of the server receipt
 * time. Beyond it the position is still shown but labelled STALE, so an
 * operator who lost connectivity is never presented as if they were moving.
 *
 * 60s assumes roughly a 10-15s upload cadence during an active trip; a fix
 * that is older than this means the uploads have stopped, not that the
 * ambulance has stopped.
 */
export const LIVE_LOCATION_WINDOW_MS = 60 * 1000;

/** How far ahead of the server a device timestamp may lie before rejection. */
export const MAX_DEVICE_CLOCK_SKEW_MS = 5 * 60 * 1000;

/**
 * Minimum accepted payload, independent of transport, so both the REST
 * endpoint and any future caller validate identically.
 */
export function isValidCoordinate(latitude: unknown, longitude: unknown): boolean {
  if (typeof latitude !== 'number' || typeof longitude !== 'number') return false;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return false;
  if (latitude < -90 || latitude > 90) return false;
  if (longitude < -180 || longitude > 180) return false;
  // (0, 0) is null-island: a failed GPS fix, not a location.
  if (latitude === 0 && longitude === 0) return false;
  return true;
}

/**
 * Optional accuracy in metres. Rejected when present but unusable: a negative
 * or non-finite value would make a marker look precise when it is not.
 */
export function isValidAccuracy(accuracyM: unknown): boolean {
  if (accuracyM === undefined || accuracyM === null) return true;
  if (typeof accuracyM !== 'number') return false;
  if (!Number.isFinite(accuracyM) || accuracyM < 0) return false;
  // Anything beyond a few kilometres is not a usable GPS fix for a moving
  // ambulance, and silently accepting it would hide a broken receiver.
  if (accuracyM > 50000) return false;
  return true;
}

export type LocationFreshness = 'LIVE' | 'STALE' | 'UNAVAILABLE';

export interface FreshnessVerdict {
  /** How this coordinate should be presented to an operator or admin. */
  freshness: LocationFreshness;
  /** Seconds since the server accepted the fix; null when never reported. */
  ageSeconds: number | null;
  /** Human-readable reason, safe to show in the UI. */
  reason: string;
}

/**
 * Classifies a persisted location.
 *
 * `neverReported` distinguishes a vehicle that has registration coordinates
 * from one that has never been tracked, which the UI labels differently: an
 * old registration position is not a last-known position.
 */
export function classifyLocationFreshness(
  locationUpdatedAt: Date | null | undefined,
  hasCoordinates: boolean,
  now: Date = new Date(),
): FreshnessVerdict {
  if (!locationUpdatedAt) {
    return {
      freshness: 'UNAVAILABLE',
      ageSeconds: null,
      reason: hasCoordinates
        ? 'Registration position only — no live GPS has been reported yet'
        : 'No position reported',
    };
  }

  const updatedAt = locationUpdatedAt instanceof Date ? locationUpdatedAt : new Date(locationUpdatedAt);
  const ageMs = now.getTime() - updatedAt.getTime();

  // A negative age means the stored timestamp is in the future relative to the
  // caller's clock. That is a clock-skew artefact, not a fresher fix, so it is
  // treated as stale rather than live.
  if (ageMs < 0) {
    return {
      freshness: 'STALE',
      ageSeconds: null,
      reason: 'Location timestamp is ahead of the server clock',
    };
  }

  const ageSeconds = Math.floor(ageMs / 1000);

  return {
    freshness: ageMs <= LIVE_LOCATION_WINDOW_MS ? 'LIVE' : 'STALE',
    ageSeconds,
    reason:
      ageMs <= LIVE_LOCATION_WINDOW_MS
        ? `Reported ${ageSeconds}s ago`
        : `Last reported ${formatAge(ageSeconds)} ago`,
  };
}

/** Compact age string for display, e.g. "3m 20s". */
export function formatAge(ageSeconds: number): string {
  if (ageSeconds < 60) return `${ageSeconds}s`;
  const minutes = Math.floor(ageSeconds / 60);
  if (minutes < 60) return `${minutes}m ${ageSeconds % 60}s`;
  const hours = Math.floor(minutes / 60);
  return `${hours}h ${minutes % 60}m`;
}

/**
 * True when an assignment/trip may accept location updates.
 *
 * Both conditions must hold: the operator must have committed to the trip
 * (`ACCEPTED`), and the trip must not have reached a terminal state. An
 * assignment still in `PENDING` has been offered but not accepted, so the
 * operator has no active trip to track.
 */
export function isTripTrackable(
  assignmentStatus: string | null | undefined,
  currentTripState: string | null | undefined,
): boolean {
  if (assignmentStatus !== 'ACCEPTED') return false;
  if (!currentTripState) return false;
  return TRACKABLE_TRIP_STATES.has(currentTripState);
}