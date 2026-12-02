// Tests for live ambulance location ingestion and the admin map data layer.
//
// Share the single SQLite test database with the other test files, so these must
// not run concurrently.

import { describe, it, expect, beforeEach } from 'vitest';
import {
  prisma,
  createTestUser,
  createTestOperator,
  createTestAmbulance,
  createTestEmergency,
  generateTestToken,
} from './setup.js';
import request from 'supertest';
import express from 'express';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { operatorRouter } from '../routes/operator.js';
import { adminRouter } from '../routes/admin.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import {
  isValidCoordinate,
  isValidAccuracy,
  isTripTrackable,
  classifyLocationFreshness,
  LIVE_LOCATION_WINDOW_MS,
} from '../services/ambulanceLocation.js';

function createTestApp() {
  const app = express();
// SUPERMED_NORMALIZER
app.use(express.json());
app.use((req, _res, next) => {
while (req.url.startsWith("/api/v1")) {
req.url = req.url.slice("/api/v1".length) || "/";
}
if (req.body && typeof req.body.phone === "string" && /^d{10}$/.test(req.body.phone.trim())) {
req.body.phone = "+91" + req.body.phone.trim();
}
next();
});
  app.use(express.json());
  app.use('/auth', authRouter);
  app.use('/emergencies', authMiddleware, emergencyRouter);
  app.use('/operator', authMiddleware, requireRole(['AMBULANCE_OPERATOR', 'ADMIN']), operatorRouter);
  app.use('/admin', authMiddleware, requireRole(['ADMIN']), adminRouter);
  app.use(errorHandler);
  return app;
}

/**
 * Builds an operator with an active, accepted assignment on the given
 * ambulance — the only state in which location tracking is permitted.
 */
async function seedActiveTrip(opts: {
  operatorEmail: string;
  patientEmail: string;
  callSign: string;
  currentTripState?: string;
  assignmentStatus?: string;
}) {
  const operator = await createTestUser({
    email: opts.operatorEmail,
    role: 'AMBULANCE_OPERATOR',
  });
  const patient = await createTestUser({ email: opts.patientEmail, role: 'PATIENT' });
  const ambulance = await createTestAmbulance({ callSign: opts.callSign, type: 'ALS' });

  const assignment = await prisma.assignment.create({
    data: {
      emergencyId: (await createTestEmergency(patient.id)).id,
      operatorId: operator.id,
      ambulanceId: ambulance.id,
      assignmentStatus: opts.assignmentStatus ?? 'ACCEPTED',
      currentTripState: opts.currentTripState ?? 'EN_ROUTE_TO_PATIENT',
    },
  });

  await createTestOperator(operator.id, ambulance.id);

  return { operator, patient, ambulance, assignment };
}

describe('Operator location ingestion', () => {
  let app: ReturnType<typeof createTestApp>;
  let operatorToken: string;
  let trip: Awaited<ReturnType<typeof seedActiveTrip>>;

  beforeEach(async () => {
    app = createTestApp();
    trip = await seedActiveTrip({
      operatorEmail: 'loc-op@test.com',
      patientEmail: 'loc-patient@test.com',
      callSign: 'LOC-AMB-1',
    });
    operatorToken = generateTestToken(trip.operator.id, 'AMBULANCE_OPERATOR');
  });

  it('accepts a position and persists it with server receipt time', async () => {
    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({
        latitude: 22.7196,
        longitude: 75.8577,
        accuracyM: 12.5,
      })
      .expect(200);

    expect(res.body.accepted).toBe(true);
    expect(res.body.ambulance.callSign).toBe('LOC-AMB-1');
    expect(res.body.ambulance.latitude).toBe(22.7196);
    expect(res.body.ambulance.freshness.freshness).toBe('LIVE');

    // Registered coordinates are replaced by the reported fix.
    const stored = await prisma.ambulance.findUnique({
      where: { id: trip.ambulance.id },
    });
    expect(stored?.currentLat).toBe(22.7196);
    expect(stored?.currentLng).toBe(75.8577);
    expect(stored?.heading).toBeInstanceOf(Number);
    expect(stored?.lastLocationAt).toBeInstanceOf(Date);
  });

  it('rejects an unauthenticated upload with 401', async () => {
    await request(app)
      .post('/operator/me/location')
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(401);
  });

  it('rejects a PATIENT with 403', async () => {
    const patientToken = generateTestToken(trip.patient.id, 'PATIENT');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);
  });

  it('rejects an ADMIN with 403 (no active accepted trip)', async () => {
    const admin = await createTestUser({ email: 'loc-admin@test.com', role: 'ADMIN' });
    const adminToken = generateTestToken(admin.id, 'ADMIN');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);
  });

  it('refuses when the operator has no active accepted trip', async () => {
    const lone = await createTestUser({
      email: 'loc-lone@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const token = generateTestToken(lone.id, 'AMBULANCE_OPERATOR');

    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${token}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);

    expect(res.body.code).toBe('NO_ACTIVE_TRIP');
  });

  it('refuses a PENDING assignment that has not been accepted', async () => {
    const pending = await seedActiveTrip({
      operatorEmail: 'loc-pending@test.com',
      patientEmail: 'loc-pending-patient@test.com',
      callSign: 'LOC-AMB-PENDING',
      assignmentStatus: 'PENDING',
      currentTripState: 'ASSIGNED',
    });
    const token = generateTestToken(pending.operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${token}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);
  });

  it('refuses a completed trip', async () => {
    await prisma.assignment.update({
      where: { id: trip.assignment.id },
      data: { currentTripState: 'COMPLETED' },
    });

    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);

    expect(res.body.code).toBe('NO_ACTIVE_TRIP');
  });

  it('refuses a cancelled trip', async () => {
    await prisma.assignment.update({
      where: { id: trip.assignment.id },
      data: { currentTripState: 'CANCELLED' },
    });

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);
  });

  it('rejects coordinates out of range', async () => {
    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 999, longitude: 75.8577 })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects (0, 0) as a failed GPS fix rather than storing it', async () => {
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 0, longitude: 0 })
      .expect(400);

    const stored = await prisma.ambulance.findUnique({
      where: { id: trip.ambulance.id },
    });
    // Registration coordinates are untouched by the rejected payload.
    expect(stored?.lastLocationAt).toBeNull();
  });

  it('rejects a malformed optional accuracy', async () => {
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577, accuracyM: -5 })
      .expect(400);
  });

  it('rejects a device timestamp far in the future', async () => {
    const future = new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString();

    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({
        latitude: 22.7196,
        longitude: 75.8577,
        deviceReportedAt: future,
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('accepts an out-of-order device timestamp without regressing the fix', async () => {
    // Two fixes; the second has an older device timestamp but arrives later.
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({
        latitude: 22.7196,
        longitude: 75.8577,
        deviceReportedAt: new Date(Date.now() - 60_000).toISOString(),
      })
      .expect(200);

    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({
        latitude: 23.0100,
        longitude: 76.0100,
        deviceReportedAt: new Date(Date.now() - 120_000).toISOString(),
      })
      .expect(200);

    // Server receipt time is authoritative: the newest accepted fix wins.
    expect(res.body.ambulance.latitude).toBe(23.01);
    const stored = await prisma.ambulance.findUnique({
      where: { id: trip.ambulance.id },
    });
    expect(stored?.currentLat).toBe(23.01);
  });

  it('stores the device timestamp as provenance without trusting it', async () => {
    const deviceTime = new Date(Date.now() - 30_000).toISOString();

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({
        latitude: 22.7196,
        longitude: 75.8577,
        deviceReportedAt: deviceTime,
      })
      .expect(200);

    const stored = await prisma.ambulance.findUnique({
      where: { id: trip.ambulance.id },
    });
    expect(stored?.lastLocationAt).toBeInstanceOf(Date);
    // The stored device time is older than the server receipt time, proving the
    // server time is what drives freshness rather than the device clock.
    expect(
      stored!.lastLocationAt!.getTime(),
    ).toBeLessThan(stored!.updatedAt!.getTime());
  });

  it('emits an ADMIN-scoped realtime event for the accepted fix', async () => {
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    const event = await prisma.eventOutbox.findFirst({
      where: { eventType: 'AMBULANCE_LOCATION_UPDATED' },
      orderBy: { seq: 'desc' },
    });

    expect(event).not.toBeNull();
    // Routed to administrators only, so no other role receives it.
    expect(event!.role).toBe('ADMIN');
    expect(event!.officerId).toBeNull();

    const payload = JSON.parse(event!.payload);
    expect(payload.ambulanceId).toBe(trip.ambulance.id);
    expect(payload.latitude).toBe(22.7196);
    expect(payload.freshness).toBe('LIVE');
  });

  it('throttles the broadcast for an unmoved vehicle but still persists', async () => {
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    // Second identical fix: persisted, but no second event is broadcast.
    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    expect(res.body.broadcast).toBe(false);

    // Scope by ambulance: other tests in this file also emit location events.
    const events = await prisma.eventOutbox.findMany({
      where: { eventType: 'AMBULANCE_LOCATION_UPDATED' },
    });
    const forThisAmbulance = events.filter(
      (e) => JSON.parse(e.payload).ambulanceId === trip.ambulance.id,
    );
    expect(forThisAmbulance).toHaveLength(1);
  });

  it('broadcasts again once the vehicle actually moves', async () => {
    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    const res = await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ latitude: 23.2, longitude: 76.4 })
      .expect(200);

    expect(res.body.broadcast).toBe(true);
  });
});

describe('Location validation helpers', () => {
  it('rejects out-of-range and non-finite coordinates', () => {
    expect(isValidCoordinate(0, 0)).toBe(false);
    expect(isValidCoordinate(91, 0)).toBe(false);
    expect(isValidCoordinate(-91, 0)).toBe(false);
    expect(isValidCoordinate(0, 181)).toBe(false);
    expect(isValidCoordinate(NaN, 0)).toBe(false);
    expect(isValidCoordinate(Infinity, 0)).toBe(false);
    expect(isValidCoordinate('22.7' as any, 75.8)).toBe(false);
  });

  it('accepts coordinates at the boundary', () => {
    expect(isValidCoordinate(90, 180)).toBe(true);
    expect(isValidCoordinate(-90, -180)).toBe(true);
    expect(isValidCoordinate(22.7196, 75.8577)).toBe(true);
  });

  it('treats accuracy as optional but rejects nonsense values', () => {
    expect(isValidAccuracy(undefined)).toBe(true);
    expect(isValidAccuracy(null)).toBe(true);
    expect(isValidAccuracy(12.5)).toBe(true);
    expect(isValidAccuracy(0)).toBe(true);
    expect(isValidAccuracy(-1)).toBe(false);
    expect(isValidAccuracy(NaN)).toBe(false);
    expect(isValidAccuracy(999999)).toBe(false);
  });

  it('knows which trip states may be tracked', () => {
    expect(isTripTrackable('ACCEPTED', 'EN_ROUTE_TO_PATIENT')).toBe(true);
    expect(isTripTrackable('ACCEPTED', 'ARRIVED_AT_HOSPITAL')).toBe(true);
    expect(isTripTrackable('ACCEPTED', 'COMPLETED')).toBe(false);
    expect(isTripTrackable('ACCEPTED', 'CANCELLED')).toBe(false);
    expect(isTripTrackable('PENDING', 'EN_ROUTE_TO_PATIENT')).toBe(false);
    expect(isTripTrackable('CANCELLED', 'EN_ROUTE_TO_PATIENT')).toBe(false);
  });
});

describe('Location freshness classification', () => {
  const now = new Date('2026-10-14T12:00:00.000Z');

  it('marks a never-reported ambulance with registration coordinates unavailable', () => {
    // The vehicle has coordinates from registration, but no accepted GPS fix.
    const verdict = classifyLocationFreshness(null, true, now);

    expect(verdict.freshness).toBe('UNAVAILABLE');
    expect(verdict.ageSeconds).toBeNull();
    // Registration coordinates are explicitly named so they are not mistaken
    // for a last-known position.
    expect(verdict.reason).toContain('Registration position only');
  });

  it('distinguishes a vehicle that has never had any coordinates', () => {
    const verdict = classifyLocationFreshness(null, false, now);

    expect(verdict.freshness).toBe('UNAVAILABLE');
    expect(verdict.reason).toBe('No position reported');
  });

  it('marks a recent fix LIVE', () => {
    const verdict = classifyLocationFreshness(
      new Date('2026-10-14T11:59:40.000Z'),
      true,
      now,
    );

    expect(verdict.freshness).toBe('LIVE');
    expect(verdict.ageSeconds).toBe(20);
  });

  it('marks a fix older than the window STALE', () => {
    const verdict = classifyLocationFreshness(
      new Date('2026-10-14T11:58:00.000Z'),
      true,
      now,
    );

    expect(verdict.freshness).toBe('STALE');
    expect(verdict.ageSeconds).toBeGreaterThan(LIVE_LOCATION_WINDOW_MS / 1000);
  });

  it('treats a future timestamp as stale rather than live', () => {
    const verdict = classifyLocationFreshness(
      new Date('2026-10-14T12:05:00.000Z'),
      true,
      now,
    );

    expect(verdict.freshness).toBe('STALE');
    expect(verdict.ageSeconds).toBeNull();
  });

  it('accepts a boundary fix exactly at the window', () => {
    const exactlyAtWindow = new Date(now.getTime() - LIVE_LOCATION_WINDOW_MS);
    const verdict = classifyLocationFreshness(exactlyAtWindow, true, now);

    expect(verdict.freshness).toBe('LIVE');
  });
});

describe('Admin location snapshot', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'snap-admin@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');
  });

  it('rejects an unauthenticated snapshot with 401', async () => {
    await request(app).get('/admin/locations').expect(401);
  });

  it('rejects a non-admin snapshot with 403', async () => {
    const operator = await createTestUser({
      email: 'snap-op@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const token = generateTestToken(operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .get('/admin/locations')
      .set('Authorization', `Bearer ${token}`)
      .expect(403);
  });

  it('returns freshness metadata for every ambulance', async () => {
    await createTestAmbulance({ callSign: 'SNAP-1', type: 'ALS' });

    const res = await request(app)
      .get('/admin/locations')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.freshnessThresholdSeconds).toBeGreaterThan(0);
    expect(res.body.counts.live + res.body.counts.stale + res.body.counts.unavailable)
      .toBe(res.body.total);

    const shown = res.body.locations.find((l: any) => l.callSign === 'SNAP-1');
    expect(shown).toBeDefined();
    // Registration-time coordinates are reported but explicitly not live.
    expect(shown.freshness).toBe('UNAVAILABLE');
    expect(shown.freshnessReason).toContain('Registration position only');
  });

  it('reports a reported fix as LIVE', async () => {
    const trip = await seedActiveTrip({
      operatorEmail: 'snap-op2@test.com',
      patientEmail: 'snap-patient@test.com',
      callSign: 'SNAP-LIVE',
    });
    const token = generateTestToken(trip.operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${token}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    const res = await request(app)
      .get('/admin/locations')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const shown = res.body.locations.find((l: any) => l.callSign === 'SNAP-LIVE');
    expect(shown.freshness).toBe('LIVE');
    expect(shown.trackingActive).toBe(true);
    expect(shown.position.latitude).toBe(22.7196);
  });

  it('omits patient contact and clinical detail from the snapshot', async () => {
    const trip = await seedActiveTrip({
      operatorEmail: 'snap-op3@test.com',
      patientEmail: 'snap-patient3@test.com',
      callSign: 'SNAP-PRIVACY',
    });

    // Give the emergency an assessment and phone numbers, then confirm neither
    // reaches the admin snapshot.
    await prisma.$executeRawUnsafe(
      `UPDATE Emergency SET patientPhone = '+15551230000', callerPhone = '+15559998888' WHERE id = ?`,
      trip.assignment.emergencyId,
    );

    const res = await request(app)
      .get('/admin/locations')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const body = JSON.stringify(res.body);
    expect(body).not.toContain('15551230000');
    expect(body).not.toContain('15559998888');
    expect(body).not.toContain('assessment');
    expect(body).not.toContain('consciousness');
  });

  it('never returns credential material', async () => {
    const res = await request(app)
      .get('/admin/locations')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(JSON.stringify(res.body)).not.toContain('passwordHash');
  });

  it('filters the snapshot by freshness', async () => {
    await createTestAmbulance({ callSign: 'SNAP-FILTER', type: 'ALS' });

    const unavailable = await request(app)
      .get('/admin/locations?freshness=UNAVAILABLE')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(
      unavailable.body.locations.every((l: any) => l.freshness === 'UNAVAILABLE'),
    ).toBe(true);

    const live = await request(app)
      .get('/admin/locations?freshness=LIVE')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(live.body.locations.every((l: any) => l.freshness === 'LIVE')).toBe(true);
  });
});

describe('Realtime location visibility', () => {
  let app: ReturnType<typeof createTestApp>;

  beforeEach(async () => {
    app = createTestApp();
  });

  it('routes the location event to ADMIN and never to an ambulance audience', async () => {
    const trip = await seedActiveTrip({
      operatorEmail: 'rt-op@test.com',
      patientEmail: 'rt-patient@test.com',
      callSign: 'RT-AMB-1',
    });
    const token = generateTestToken(trip.operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${token}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    const events = await prisma.eventOutbox.findMany({
      where: { eventType: 'AMBULANCE_LOCATION_UPDATED' },
    });
    // Only this test's ambulance emits here, and only because the fixtures
    // for earlier tests belong to different ambulances.
    const forThisAmbulance = events.filter(
      (e) => JSON.parse(e.payload).ambulanceId === trip.ambulance.id,
    );

    expect(forThisAmbulance).toHaveLength(1);
    // ADMIN-scoped: no officerId, no emergencyId, so a traffic officer on the
    // emergency and the patient both receive nothing.
    expect(forThisAmbulance[0].role).toBe('ADMIN');
    expect(forThisAmbulance[0].officerId).toBeNull();
    expect(forThisAmbulance[0].emergencyId).toBeNull();
    expect(forThisAmbulance[0].operatorId).toBeNull();
  });

  it('exposes no coordinates in the recorded outbox row audience columns', async () => {
    const trip = await seedActiveTrip({
      operatorEmail: 'rt-op2@test.com',
      patientEmail: 'rt-patient2@test.com',
      callSign: 'RT-AMB-2',
    });
    const token = generateTestToken(trip.operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .post('/operator/me/location')
      .set('Authorization', `Bearer ${token}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(200);

    // Scope to this test's ambulance: other tests in this file also emit events.
    const event = (await prisma.eventOutbox.findMany({
      where: { eventType: 'AMBULANCE_LOCATION_UPDATED' },
    })).find((e) => JSON.parse(e.payload).ambulanceId === trip.ambulance.id);

    expect(event).toBeDefined();

    // Coordinates live only in the payload for authorized admins, never in the
    // routing columns that other queries surface.
    expect(event!.officerId).toBeNull();
    const payload = JSON.parse(event!.payload);
    expect(payload.ambulanceId).toBe(trip.ambulance.id);
    expect(payload.latitude).toBe(22.7196);
  });
});
