// Unit tests for the location-aware officer assignment algorithm.
//
// These tests use deterministic timestamps (`now`) so the freshness policy can
// be exercised without real clocks, and controlled coordinates so distances are
// reproducible.

import { describe, it, expect, beforeEach } from 'vitest';
import {
  prisma,
  createTestUser,
  createTestEmergency,
  createTestJunction,
  createTestCorridor,
  createTestTrafficPolice,
  generateTestToken
} from './setup.js';
import request from 'supertest';
import express from 'express';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { operatorRouter } from '../routes/operator.js';
import { trafficRouter } from '../routes/traffic.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import { selectOfficerForJunction, getAssignmentPolicy } from '../services/officerAssignment.js';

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
  app.use('/traffic', authMiddleware, requireRole(['TRAFFIC_POLICE', 'ADMIN']), trafficRouter);
  app.use(errorHandler);
  return app;
}

describe('Officer assignment policy', () => {
  const FRESH = new Date('2026-10-12T12:00:00.000Z');
  const STALE = new Date('2026-10-12T11:00:00.000Z'); // 1h old, older than default 5m

  let app: ReturnType<typeof createTestApp>;

  beforeEach(() => {
    app = createTestApp();
  });

  /// Creates a patient + emergency so corridors and segments satisfy FKs.
  const makeEmergency = async () => {
    const patient = await createTestUser({ role: 'PATIENT' });
    return prisma.$transaction(async (tx) => {
      const emergency = await tx.emergency.create({
        data: {
          type: 'CARDIAC',
          priority: 'P1',
          status: 'AMBULANCE_ASSIGNED',
          patientId: patient.id,
          assessment: JSON.stringify({
            consciousness: 'YES',
            breathing: 'NORMAL',
            bleeding: 'NONE',
            ageGroup: 'ADULT'
          }),
          location: JSON.stringify({
            latitude: 37.7749,
            longitude: -122.4194,
            address: 'Test Location'
          }),
          pickupLat: 37.7749,
          pickupLng: -122.4194
        }
      });
      const corridor = await tx.corridor.create({
        data: { emergencyId: emergency.id, currentRoutePhase: 'TO_PATIENT' }
      });
      return { emergencyId: emergency.id, corridorId: corridor.id };
    });
  };

  // 4. Nearest eligible officer selection
  it('4. selects the nearest eligible officer', async () => {
    const junction = await createTestJunction({
      name: 'Ranking Junction',
      latitude: 22.7196,
      longitude: 75.8577
    });

    const near = await createTestUser({ email: 'near@test.com', role: 'TRAFFIC_POLICE' });
    const far = await createTestUser({ email: 'far@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(near.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577, // same as junction
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(far.id, {
      currentLatitude: 23.2599,
      currentLongitude: 77.4126, // ~170 km away
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(near.id);
    expect(selection.selected?.locationSource).toBe('CURRENT_LOCATION');
    expect(selection.selected?.distanceMetres).toBe(0);
    expect(selection.candidates).toHaveLength(2);
  });

  it('4b. prefers a closer eligible officer over a farther one', async () => {
    const junction = await createTestJunction({
      latitude: 22.7196,
      longitude: 75.8577
    });

    const closer = await createTestUser({ email: 'closer@test.com', role: 'TRAFFIC_POLICE' });
    const farther = await createTestUser({ email: 'farther@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(closer.id, {
      currentLatitude: 22.72,
      currentLongitude: 75.86,
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(farther.id, {
      currentLatitude: 22.75,
      currentLongitude: 75.90,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(closer.id);
    expect(selection.selected!.distanceMetres).toBeLessThan(
      selection.candidates.find(c => c.officerId === farther.id)!.distanceMetres
    );
  });

  // 5. Exclusion of inactive/off-duty officers
  it('5. excludes off-duty officers', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const offDuty = await createTestUser({ email: 'offduty@test.com', role: 'TRAFFIC_POLICE' });
    const onDuty = await createTestUser({ email: 'onduty@test.com', role: 'TRAFFIC_POLICE' });

    // Off duty officer is the closer one, so it must not be picked.
    await createTestTrafficPolice(offDuty.id, {
      dutyStatus: 'OFF_DUTY',
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(onDuty.id, {
      dutyStatus: 'ON_DUTY',
      currentLatitude: 22.75,
      currentLongitude: 75.90,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(onDuty.id);
    expect(selection.candidates).toHaveLength(1);
  });

  it('5b. excludes officers with an inactive profile', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const inactive = await createTestUser({ email: 'inactive@test.com', role: 'TRAFFIC_POLICE' });
    const active = await createTestUser({ email: 'active@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(inactive.id, {
      isActive: false,
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(active.id, {
      currentLatitude: 22.80,
      currentLongitude: 75.90,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(active.id);
  });

  // 6. Stale location rejection
  it('6. rejects stale current locations', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const stale = await createTestUser({ email: 'stale@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(stale.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: STALE // 1h old vs 5m default
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_LOCATION');
    expect(selection.candidates).toHaveLength(0);
  });

  it('6b. rejects a future-dated location as untrusted', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const future = await createTestUser({ email: 'future@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(future.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: new Date('2026-10-12T13:00:00.000Z') // 1h in the future
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
  });

  // 7. Valid base-location fallback
  it('7. uses the approved base location when the current location is stale', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const officer = await createTestUser({ email: 'basefallback@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(officer.id, {
      currentLatitude: 23.25, // stale + far
      currentLongitude: 77.41,
      currentLocationUpdatedAt: STALE,
      baseLatitude: 22.7196, // at the junction
      baseLongitude: 75.8577,
      baseLabel: 'Posting'
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(officer.id);
    expect(selection.selected?.locationSource).toBe('BASE_LOCATION');
    expect(selection.selected?.distanceMetres).toBe(0);
  });

  it('7b. does not use a base location when fallback is disabled', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const officer = await createTestUser({ email: 'nofallback@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(officer.id, {
      currentLatitude: 23.25,
      currentLongitude: 77.41,
      currentLocationUpdatedAt: STALE,
      baseLatitude: 22.7196,
      baseLongitude: 75.8577
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      {
        now: FRESH,
        policy: { ...getAssignmentPolicy(), allowBaseLocationFallback: false }
      }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_LOCATION');
  });

  // 8. No-coordinate handling
  it('8. never treats a missing location as (0, 0)', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const officer = await createTestUser({ email: 'noloc@test.com', role: 'TRAFFIC_POLICE' });

    // No location fields at all.
    await createTestTrafficPolice(officer.id, {});

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_LOCATION');
  });

  it('8b. rejects an (0, 0) location rather than using it', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const officer = await createTestUser({ email: 'nullisland@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(officer.id, {
      currentLatitude: 0,
      currentLongitude: 0,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_LOCATION');
  });

  it('8c. reports a junction without coordinates as unassigned', async () => {
    const junction = await createTestJunction({ name: 'No Coords Junction' });
    // createTestJunction defaults to coordinates, so null them explicitly.
    await prisma.junction.update({
      where: { id: junction.id },
      data: { latitude: null, longitude: null }
    });

    const officer = await createTestUser({ email: 'coord@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: null, longitude: null },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_LOCATION');
    expect(selection.candidates).toHaveLength(0);
  });

  // 9. Workload limits
  it('9. excludes officers already at the active-task capacity', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });
    const { corridorId, emergencyId } = await makeEmergency();

    const busy = await createTestUser({ email: 'busy@test.com', role: 'TRAFFIC_POLICE' });
    const idle = await createTestUser({ email: 'idle@test.com', role: 'TRAFFIC_POLICE' });

    const policy = getAssignmentPolicy();

    // Busy officer sits at the junction and is already at capacity.
    await createTestTrafficPolice(busy.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    // Idle officer is farther away but has capacity.
    await createTestTrafficPolice(idle.id, {
      currentLatitude: 22.80,
      currentLongitude: 75.90,
      currentLocationUpdatedAt: FRESH
    });

    // Give the busy officer `maxActiveTasksPerOfficer` active tasks.
    for (let i = 0; i < policy.maxActiveTasksPerOfficer; i++) {
      await createTestJunction({ name: `Load Junction ${i}` });
      const segment = await prisma.routeSegment.create({
        data: {
          corridorId,
          emergencyId,
          routePhase: 'TO_PATIENT',
          sequenceOrder: i + 1,
          name: `Junction ${i + 1}`,
          startLat: 37.7749,
          startLng: -122.4194,
          endLat: 37.7749 + 0.01,
          endLng: -122.4194 + 0.01,
          status: 'PENDING'
        }
      });
      await prisma.clearanceTask.create({
        data: {
          routeSegmentId: segment.id,
          emergencyId,
          assignedOfficerId: busy.id,
          taskStatus: 'PENDING'
        }
      });
    }

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(idle.id);
    expect(selection.candidates.map(c => c.officerId)).toEqual([idle.id]);
  });

  it('9b. terminal tasks do not count toward workload', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });
    const { corridorId, emergencyId } = await makeEmergency();

    const officer = await createTestUser({ email: 'terminal@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    const policy = getAssignmentPolicy();

    // All tasks are terminal, so capacity is not consumed.
    for (let i = 0; i < policy.maxActiveTasksPerOfficer + 2; i++) {
      const segment = await prisma.routeSegment.create({
        data: {
          corridorId,
          emergencyId,
          routePhase: 'TO_PATIENT',
          sequenceOrder: i + 1,
          name: `Segment ${i + 1}`,
          startLat: 37.7749,
          startLng: -122.4194,
          endLat: 37.7750,
          endLng: -122.4195,
          status: 'PENDING'
        }
      });
      await prisma.clearanceTask.create({
        data: {
          routeSegmentId: segment.id,
          emergencyId,
          assignedOfficerId: officer.id,
          taskStatus: i % 2 === 0 ? 'PASSED' : 'CANCELLED'
        }
      });
    }

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(officer.id);
  });

  // 10. Stable tie-breaking
  it('10. breaks distance ties by workload then stable officer id', async () => {
    const junction = await createTestJunction({
      name: 'Tie Junction',
      latitude: 22.7196,
      longitude: 75.8577
    });

    const a = await createTestUser({ email: 'tie-a@test.com', role: 'TRAFFIC_POLICE' });
    const b = await createTestUser({ email: 'tie-b@test.com', role: 'TRAFFIC_POLICE' });
    const c = await createTestUser({ email: 'tie-c@test.com', role: 'TRAFFIC_POLICE' });

    // All three sit at exactly the same distance.
    for (const [index, user] of [a, b, c].entries()) {
      await createTestTrafficPolice(user.id, {
        currentLatitude: 22.7196,
        currentLongitude: 75.8577,
        currentLocationUpdatedAt: FRESH
      });
      void index;
    }

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    // Identical distance and workload, so the smallest officer id wins.
    const ids = selection.candidates.map(x => x.officerId).sort();
    expect(selection.selected?.officerId).toBe(ids[0]);
    expect(selection.candidates).toHaveLength(3);
  });

  it('10b. breaks a distance tie by lower workload', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });
    const { corridorId, emergencyId } = await makeEmergency();

    const loaded = await createTestUser({ email: 'tie-loaded@test.com', role: 'TRAFFIC_POLICE' });
    const free = await createTestUser({ email: 'tie-free@test.com', role: 'TRAFFIC_POLICE' });

    // Both are at the same distance.
    await createTestTrafficPolice(loaded.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(free.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    // Loaded officer already holds one active task.
    const segment = await prisma.routeSegment.create({
      data: {
        corridorId,
        emergencyId,
        routePhase: 'TO_PATIENT',
        sequenceOrder: 1,
        name: 'Segment 1',
        startLat: 37.7749,
        startLng: -122.4194,
        endLat: 37.7750,
        endLng: -122.4195,
        status: 'PENDING'
      }
    });
    await prisma.clearanceTask.create({
      data: {
        routeSegmentId: segment.id,
        emergencyId,
        assignedOfficerId: loaded.id,
        taskStatus: 'PENDING'
      }
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected?.officerId).toBe(free.id);
    expect(selection.selected?.workload).toBe(0);
  });

  it('10c. ranking is reproducible for identical inputs', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const one = await createTestUser({ email: 'repro1@test.com', role: 'TRAFFIC_POLICE' });
    const two = await createTestUser({ email: 'repro2@test.com', role: 'TRAFFIC_POLICE' });

    await createTestTrafficPolice(one.id, {
      currentLatitude: 22.72,
      currentLongitude: 75.86,
      currentLocationUpdatedAt: FRESH
    });
    await createTestTrafficPolice(two.id, {
      currentLatitude: 22.75,
      currentLongitude: 75.90,
      currentLocationUpdatedAt: FRESH
    });

    const args = { now: FRESH } as const;

    const first = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      args
    );
    const second = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      args
    );

    expect(second.selected?.officerId).toBe(first.selected?.officerId);
    expect(second.candidates.map(c => c.officerId)).toEqual(
      first.candidates.map(c => c.officerId)
    );
    expect(second.reason).toBe(first.reason);
  });

  // 12. No candidate produces an explicit unassigned outcome
  it('12. records an explicit unassigned outcome when no candidate exists', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const offDuty = await createTestUser({ email: 'alloff@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(offDuty.id, {
      dutyStatus: 'OFF_DUTY',
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('ALL_OFF_DUTY');
    expect(selection.reason).toContain('No on-duty officers');
  });

  it('12b. classifies workload-full as the no-candidate reason', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });
    const { corridorId, emergencyId } = await makeEmergency();

    const officer = await createTestUser({ email: 'full@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, {
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationUpdatedAt: FRESH
    });

    const policy = getAssignmentPolicy();

    for (let i = 0; i < policy.maxActiveTasksPerOfficer; i++) {
      const segment = await prisma.routeSegment.create({
        data: {
          corridorId,
          emergencyId,
          routePhase: 'TO_PATIENT',
          sequenceOrder: i + 1,
          name: `Segment ${i + 1}`,
          startLat: 37.7749,
          startLng: -122.4194,
          endLat: 37.7750,
          endLng: -122.4195,
          status: 'PENDING'
        }
      });
      await prisma.clearanceTask.create({
        data: {
          routeSegmentId: segment.id,
          emergencyId,
          assignedOfficerId: officer.id,
          taskStatus: 'PENDING'
        }
      });
    }

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('WORKLOAD_FULL');
  });

  it('12c. reports no officers when there are no profiles', async () => {
    const junction = await createTestJunction({ latitude: 22.7196, longitude: 75.8577 });

    const selection = await selectOfficerForJunction(
      { id: junction.id, latitude: junction.latitude, longitude: junction.longitude },
      { now: FRESH }
    );

    expect(selection.selected).toBeNull();
    expect(selection.noCandidateReason).toBe('NO_OFFICERS');
  });
});

describe('Officer location endpoint', () => {
  let app: ReturnType<typeof createTestApp>;
  let patientToken: string;
  let officerToken: string;
  let adminToken: string;
  let officerId: string;
  let otherOfficerId: string;

  beforeEach(async () => {
    app = createTestApp();

    const patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    const officer = await createTestUser({ email: 'officer1@test.com', role: 'TRAFFIC_POLICE' });
    const other = await createTestUser({ email: 'officer2@test.com', role: 'TRAFFIC_POLICE' });
    const admin = await createTestUser({ email: 'admin@test.com', role: 'ADMIN' });

    officerId = officer.id;
    otherOfficerId = other.id;

    await createTestTrafficPolice(officerId, { badgeNumber: 'TP-9001' });
    await createTestTrafficPolice(otherOfficerId, { badgeNumber: 'TP-9002' });

    patientToken = generateTestToken(patient.id, 'PATIENT');
    officerToken = generateTestToken(officerId, 'TRAFFIC_POLICE');
    adminToken = generateTestToken(admin.id, 'ADMIN');
  });

  it('updates the authenticated officer own location', async () => {
    const res = await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577, accuracyM: 8, dutyStatus: 'ON_DUTY' })
      .expect(200);

    expect(res.body.location.latitude).toBeCloseTo(22.7196, 5);
    expect(res.body.location.longitude).toBeCloseTo(75.8577, 5);
    expect(res.body.location.accuracyM).toBe(8);
    expect(res.body.location.updatedAt).toBeDefined();
    expect(res.body.dutyStatus).toBe('ON_DUTY');
    expect(res.body.lastUpdate.state).toBe('FRESH');
    // Precise coordinates are not exposed through the UI-facing summary.
    expect(res.body.lastUpdate.latitude).toBeUndefined();
  });

  it('rejects out-of-range coordinates', async () => {
    const res = await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ latitude: 120, longitude: 75.8577 })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects the ambiguous (0, 0) coordinate', async () => {
    const res = await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ latitude: 0, longitude: 0 })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects a non-traffic-police role', async () => {
    await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(403);
  });

  it('requires authentication', async () => {
    await request(app)
      .post('/traffic/me/location')
      .send({ latitude: 22.7196, longitude: 75.8577 })
      .expect(401);
  });

  it('cannot update another officer location via this endpoint', async () => {
    // The endpoint only accepts the caller's own identity, so a body officer
    // id is ignored rather than honoured.
    await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({
        latitude: 22.7196,
        longitude: 75.8577,
        officerId: otherOfficerId
      })
      .expect(200);

    const self = await prisma.trafficPoliceProfile.findUnique({
      where: { userId: officerId }
    });
    const other = await prisma.trafficPoliceProfile.findUnique({
      where: { userId: otherOfficerId }
    });

    expect(self?.currentLatitude).toBeCloseTo(22.7196, 5);
    // The other officer was untouched.
    expect(other?.currentLatitude).toBeNull();
  });

  it('reports the officer own state without exposing other officers', async () => {
    await request(app)
      .post('/traffic/me/location')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ latitude: 22.7196, longitude: 75.8577, dutyStatus: 'ON_DUTY' })
      .expect(200);

    const res = await request(app)
      .get('/traffic/me')
      .set('Authorization', `Bearer ${officerToken}`)
      .expect(200);

    expect(res.body.officer.dutyStatus).toBe('ON_DUTY');
    expect(res.body.officer.badgeNumber).toBe('TP-9001');
    expect(res.body.officer.location.latitude).toBeCloseTo(22.7196, 5);
    expect(res.body.officer.lastUpdate.state).toBe('FRESH');
    // The response must not leak other officers' data.
    expect(JSON.stringify(res.body)).not.toContain(otherOfficerId);
  });

  it('updates duty status independently', async () => {
    await request(app)
      .patch('/traffic/me/duty-status')
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ dutyStatus: 'OFF_DUTY' })
      .expect(200);

    const res = await request(app)
      .get('/traffic/me')
      .set('Authorization', `Bearer ${officerToken}`)
      .expect(200);

    expect(res.body.officer.dutyStatus).toBe('OFF_DUTY');
  });
});
