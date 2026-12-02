// Pure unit tests for the geospatial helpers. These deliberately avoid the
// database so the distance maths can be checked against known reference values.

import { describe, expect, it } from 'vitest';
import {
  haversineMetres,
  haversineKilometres,
  isValidCoordinate,
  assertValidCoordinate,
  rankByDistance,
  InvalidCoordinateError
} from '../utils/geo.js';

describe('haversine distance', () => {
  it('1. computes distance between known coordinates', () => {
    // Mumbai CSMT -> Pune is a well known ~120 km great-circle hop.
    const mumbai = { latitude: 18.9398, longitude: 72.8355 };
    const pune = { latitude: 18.5246, longitude: 73.8786 };

    const metres = haversineMetres(mumbai, pune);
    expect(metres).toBeGreaterThan(110_000);
    expect(metres).toBeLessThan(125_000);
  });

  it('1b. matches the great-circle reference (Indore->Bhopal ~170 km, NOT road distance)', () => {
    // The commonly quoted ~183 km figure is road distance. The great-circle
    // distance is ~170 km, which is exactly why straight-line distance must
    // never be presented as travel distance or travel time.
    const indore = { latitude: 22.7196, longitude: 75.8577 };
    const bhopal = { latitude: 23.2599, longitude: 77.4126 };

    const km = haversineKilometres(indore, bhopal);
    expect(km).toBeGreaterThan(168);
    expect(km).toBeLessThan(173);
  });

  it('2. returns zero distance for identical coordinates', () => {
    const a = { latitude: 37.7749, longitude: -122.4194 };
    const b = { latitude: 37.7749, longitude: -122.4194 };

    expect(haversineMetres(a, b)).toBe(0);
    expect(haversineMetres(b, a)).toBe(0);
  });

  it('2b. is symmetric', () => {
    const a = { latitude: 22.7196, longitude: 75.8577 };
    const b = { latitude: 23.2599, longitude: 77.4126 };

    expect(haversineMetres(a, b)).toBeCloseTo(haversineMetres(b, a), 6);
  });

  it('3. rejects invalid coordinates', () => {
    const good = { latitude: 10, longitude: 10 };

    expect(() => haversineMetres(good, { latitude: 91, longitude: 0 }))
      .toThrow(InvalidCoordinateError);
    expect(() => haversineMetres(good, { latitude: 0, longitude: 181 }))
      .toThrow(InvalidCoordinateError);
    expect(() => haversineMetres(good, { latitude: NaN, longitude: 0 }))
      .toThrow(InvalidCoordinateError);
    expect(() => haversineMetres(good, { latitude: Infinity, longitude: 0 }))
      .toThrow(InvalidCoordinateError);
  });

  it('3b. isValidCoordinate rejects non-numeric and out-of-range values', () => {
    expect(isValidCoordinate('10' as unknown, 0)).toBe(false);
    expect(isValidCoordinate(-91, 0)).toBe(false);
    expect(isValidCoordinate(0, -181)).toBe(false);
    expect(isValidCoordinate(0, 0)).toBe(false);
    expect(isValidCoordinate(0, 0, true)).toBe(true);
    expect(isValidCoordinate(90, 180)).toBe(true);
    expect(isValidCoordinate(-90, -180)).toBe(true);
  });

  it('3c. handles antipodal and polar extremes without NaN', () => {
    const northPole = { latitude: 90, longitude: 0 };

    const d = haversineMetres(northPole, { latitude: -90, longitude: 180 });
    expect(Number.isFinite(d)).toBe(true);
    // Half the Earth's circumference.
    expect(d).toBeCloseTo(Math.PI * 6371008.8, 0);
  });

  it('3d. assertValidCoordinate throws a descriptive error', () => {
    expect(() => assertValidCoordinate(200, 10)).toThrow(/Invalid coordinates/);
  });

  it('3e. does not treat a missing location as (0,0)', () => {
    // Null Island is rejected by default, so a missing fix cannot masquerade
    // as a valid position.
    expect(isValidCoordinate(0, 0)).toBe(false);
  });
});

describe('rankByDistance', () => {
  it('orders candidates by ascending distance', () => {
    const origin = { latitude: 22.7196, longitude: 75.8577 };

    const ranked = rankByDistance(
      origin,
      [
        { id: 'a', latitude: 22.7196, longitude: 75.8577 },
        { id: 'b', latitude: 23.2599, longitude: 77.4126 },
        { id: 'c', latitude: 22.8, longitude: 75.9 }
      ],
      (c) => ({ latitude: c.latitude, longitude: c.longitude })
    );

    expect(ranked.map(r => r.id)).toEqual(['a', 'c', 'b']);
    expect(ranked[0].distanceMetres).toBe(0);
    expect(ranked[1].distanceMetres).toBeLessThan(ranked[2].distanceMetres);
  });

  it('breaks distance ties using a stable identifier', () => {
    const origin = { latitude: 0.5, longitude: 0.5 };

    const ranked = rankByDistance(
      origin,
      [
        { id: 'officer-z', latitude: 1, longitude: 1 },
        { id: 'officer-a', latitude: 1, longitude: 1 },
        { id: 'officer-m', latitude: 1, longitude: 1 }
      ],
      (c) => ({ latitude: c.latitude, longitude: c.longitude })
    );

    expect(ranked.map(r => r.id)).toEqual(['officer-a', 'officer-m', 'officer-z']);
  });
});
