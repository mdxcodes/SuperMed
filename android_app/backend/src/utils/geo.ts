// Geospatial helpers for proximity-based traffic officer assignment.
//
// IMPORTANT: `haversineMetres` returns a straight-line (great-circle) distance.
// It is NOT road travel distance and NOT an estimated travel time. It is used
// only as a proximity heuristic over simulated junction coordinates. No ETA is
// derived from it.

const EARTH_RADIUS_METRES = 6371008.8; // IUGG mean Earth radius

export interface LatLng {
  latitude: number;
  longitude: number;
}

export class InvalidCoordinateError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'InvalidCoordinateError';
  }
}

const MIN_LATITUDE = -90;
const MAX_LATITUDE = 90;
const MIN_LONGITUDE = -180;
const MAX_LONGITUDE = 180;

/**
 * Validates a latitude/longitude pair.
 *
 * Rejects non-finite values, out-of-range coordinates and, optionally, the
 * ambiguous (0, 0) value that often signals "no fix" rather than the Gulf of
 * Guinea. A missing location must never be treated as coordinates (0, 0).
 */
export function isValidCoordinate(
  latitude: unknown,
  longitude: unknown,
  allowNullIsland = false
): boolean {
  if (typeof latitude !== 'number' || typeof longitude !== 'number') return false;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return false;
  if (latitude < MIN_LATITUDE || latitude > MAX_LATITUDE) return false;
  if (longitude < MIN_LONGITUDE || longitude > MAX_LONGITUDE) return false;
  if (!allowNullIsland && latitude === 0 && longitude === 0) return false;
  return true;
}

/** Throws {@link InvalidCoordinateError} when the pair is not usable. */
export function assertValidCoordinate(
  latitude: unknown,
  longitude: unknown,
  allowNullIsland = false
): asserts latitude is number {
  if (!isValidCoordinate(latitude, longitude, allowNullIsland)) {
    throw new InvalidCoordinateError(
      `Invalid coordinates: lat=${String(latitude)}, lng=${String(longitude)}`
    );
  }
}

const toRadians = (degrees: number): number => degrees * (Math.PI / 180);

/**
 * Great-circle distance in metres between two coordinates.
 *
 * Uses the haversine formula and guards against floating-point rounding that
 * can push the argument slightly outside [-1, 1], which would otherwise make
 * `Math.acos` return NaN.
 */
export function haversineMetres(from: LatLng, to: LatLng): number {
  assertValidCoordinate(from.latitude, from.longitude, true);
  assertValidCoordinate(to.latitude, to.longitude, true);

  const lat1 = toRadians(from.latitude);
  const lat2 = toRadians(to.latitude);
  const deltaLat = toRadians(to.latitude - from.latitude);
  const deltaLng = toRadians(to.longitude - from.longitude);

  const a =
    Math.sin(deltaLat / 2) * Math.sin(deltaLat / 2) +
    Math.cos(lat1) * Math.cos(lat2) *
      Math.sin(deltaLng / 2) * Math.sin(deltaLng / 2);

  // Clamp to [0, 1] to protect against floating-point drift before asin.
  const clamped = Math.min(1, Math.max(0, a));

  const c = 2 * Math.asin(Math.sqrt(clamped));

  return EARTH_RADIUS_METRES * c;
}

/** Convenience wrapper returning kilometres. */
export function haversineKilometres(from: LatLng, to: LatLng): number {
  return haversineMetres(from, to) / 1000;
}

/**
 * Ranks coordinates by ascending distance to an origin, then by a stable
 * tie-breaker so results are reproducible for identical inputs.
 */
export function rankByDistance<T extends { id: string }>(
  origin: LatLng,
  candidates: T[],
  getCoordinates: (candidate: T) => { latitude: number; longitude: number }
): Array<T & { distanceMetres: number }> {
  return candidates
    .map((candidate) => {
      const coordinates = getCoordinates(candidate);
      return {
        ...candidate,
        distanceMetres: haversineMetres(origin, coordinates)
      };
    })
    .sort((a, b) => {
      if (a.distanceMetres !== b.distanceMetres) {
        return a.distanceMetres - b.distanceMetres;
      }
      // Stable deterministic fallback.
      return a.id.localeCompare(b.id);
    });
}
