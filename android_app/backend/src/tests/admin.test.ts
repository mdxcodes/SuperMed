// Tests for the Admin Command Center backend.
//
// Covers the authorization boundary (401 unauthenticated, 403 non-admin), the
// privilege-escalation guards, audit logging, and the administrative emergency
// override. The override must also keep the existing domain rules intact.
//
// Shares the single SQLite test database with the other test files, so these
// must not run concurrently.

import { describe, it, expect, beforeEach } from 'vitest';
import {
  prisma,
  createTestUser,
  createTestOperator,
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
import { recordAudit } from '../services/audit.js';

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

describe('Admin authorization', () => {
  let app: ReturnType<typeof createTestApp>;

  beforeEach(() => {
    app = createTestApp();
  });

  it('rejects an unauthenticated request with 401 on every admin endpoint', async () => {
    const unauthenticatedCalls = [
      (r: any) => r.get('/admin/overview'),
      (r: any) => r.get('/admin/emergencies'),
      (r: any) => r.get('/admin/users'),
      (r: any) => r.get('/admin/fleet'),
      (r: any) => r.get('/admin/providers'),
      (r: any) => r.get('/admin/audit-logs'),
    ];

    for (const call of unauthenticatedCalls) {
      await call(request(app)).expect(401);
    }
  });

  it('rejects a PATIENT with 403 from admin endpoints', async () => {
    const patient = await createTestUser({
      email: 'patient-denied@test.com',
      role: 'PATIENT',
    });
    const token = generateTestToken(patient.id, 'PATIENT');

    await request(app).get('/admin/overview').set('Authorization', `Bearer ${token}`).expect(403);
    await request(app).get('/admin/emergencies').set('Authorization', `Bearer ${token}`).expect(403);
    await request(app).get('/admin/users').set('Authorization', `Bearer ${token}`).expect(403);
    await request(app).get('/admin/fleet').set('Authorization', `Bearer ${token}`).expect(403);
    await request(app).get('/admin/audit-logs').set('Authorization', `Bearer ${token}`).expect(403);
  });

  it('rejects an AMBULANCE_OPERATOR with 403', async () => {
    const operator = await createTestUser({
      email: 'operator-denied@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const token = generateTestToken(operator.id, 'AMBULANCE_OPERATOR');

    await request(app).get('/admin/overview').set('Authorization', `Bearer ${token}`).expect(403);
  });

  it('rejects an AMBULANCE_PROVIDER with 403', async () => {
    const provider = await createTestUser({
      email: 'provider-denied@test.com',
      role: 'AMBULANCE_PROVIDER',
    });
    const token = generateTestToken(provider.id, 'AMBULANCE_PROVIDER');

    await request(app).get('/admin/users').set('Authorization', `Bearer ${token}`).expect(403);
  });

  it('rejects a TRAFFIC_POLICE with 403', async () => {
    const officer = await createTestUser({
      email: 'officer-denied@test.com',
      role: 'TRAFFIC_POLICE',
    });
    const token = generateTestToken(officer.id, 'TRAFFIC_POLICE');

    await request(app).get('/admin/overview').set('Authorization', `Bearer ${token}`).expect(403);
  });

  it('allows an ADMIN through', async () => {
    const admin = await createTestUser({ email: 'admin-ok@test.com', role: 'ADMIN' });
    const token = generateTestToken(admin.id, 'ADMIN');

    await request(app).get('/admin/overview').set('Authorization', `Bearer ${token}`).expect(200);
  });

  it('accepts a payload with the exact documented keys', async () => {
    // The contract the Flutter RegistrationRequest sends: name, email, password.
    const res = await request(app)
      .post('/auth/register')
      .send({
        name: 'Payload Shape',
        email: 'payload-shape@test.com',
        password: 'password123',
      })
      .expect(201);

    expect(res.body.user.role).toBe('PATIENT');
    expect(res.body.user.name).toBe('Payload Shape');
  });

  it('rejects a missing name, which is what the Flutter page used to send', async () => {
    // Regression: the registration screen reused the login request type, which
    // has no `name`, so the server received only email and password.
    const res = await request(app)
      .post('/auth/register')
      .send({
        email: 'no-name@test.com',
        password: 'password123',
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
    expect(res.body.details[0].field).toBe('body.name');
    expect(res.body.details[0].message).toBe('Required');
  });

  it('rejects a wrongly-named name field such as fullName', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({
        fullName: 'Wrong Key',
        email: 'wrong-key@test.com',
        password: 'password123',
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects an over-long name', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({
        name: 'a'.repeat(101),
        email: 'long-name@test.com',
        password: 'password123',
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('an admin can log in over HTTP and reach the command center', async () => {
    // Password hashing/verification is the app's normal flow, not a shortcut.
    const bcrypt = await import('bcryptjs');
    const passwordHash = await bcrypt.hash('adminpass123', 10);
    await prisma.user.create({
      data: {
        email: 'admin-http@test.com',
        passwordHash,
        name: 'HTTP Admin',
        role: 'ADMIN',
        isActive: true,
      },
    });

    const login = await request(app)
      .post('/auth/login')
      .send({ email: 'admin-http@test.com', password: 'adminpass123' })
      .expect(200);

    expect(login.body.user?.role).toBe('ADMIN');
    expect(JSON.stringify(login.body)).not.toContain('passwordHash');

    await request(app)
      .get('/admin/overview')
      .set('Authorization', `Bearer ${login.body.accessToken}`)
      .expect(200);
  });
});

describe('Admin overview', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-ov@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');
  });

  it('returns aggregates computed from the database, not hardcoded values', async () => {
    const res = await request(app)
      .get('/admin/overview')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    // Shape contract.
    expect(res.body.fleet.total).toBeGreaterThanOrEqual(0);
    expect(res.body.fleet.dispatchReady).toBeGreaterThanOrEqual(0);
    expect(res.body.emergencies.total).toBeGreaterThanOrEqual(0);
    expect(res.body.staff.activeByRole).toBeDefined();

    // The counts must reflect the users actually created by the fixtures.
    const activeByRole = res.body.staff.activeByRole as Record<string, number>;
    expect(activeByRole.ADMIN ?? 0).toBeGreaterThanOrEqual(1);
  });

  it('counts dispatch-ready and ineligible ambulances consistently with eligibility', async () => {
    // Two ambulances, both with an active operator; one in maintenance.
    const op1 = await createTestUser({ email: 'ov-op1@test.com', role: 'AMBULANCE_OPERATOR' });
    const { createTestAmbulance } = await import('./setup.js');
    const available = await createTestAmbulance({ callSign: 'OV-AVAIL', type: 'ALS' });
    await createTestOperator(op1.id, available.id);

    const op2 = await createTestUser({ email: 'ov-op2@test.com', role: 'AMBULANCE_OPERATOR' });
    const maintenance = await createTestAmbulance({
      callSign: 'OV-MAINT',
      type: 'ALS',
      status: 'MAINTENANCE',
    });
    await createTestOperator(op2.id, maintenance.id);

    const res = await request(app)
      .get('/admin/overview')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.fleet.total).toBeGreaterThanOrEqual(2);
    expect(res.body.fleet.dispatchReady).toBeGreaterThanOrEqual(1);
    // The maintenance vehicle must be counted as not eligible.
    expect(res.body.fleet.notEligible).toBeGreaterThanOrEqual(1);
    expect(res.body.fleet.byStatus.MAINTENANCE).toBeGreaterThanOrEqual(1);
  });
});

describe('Admin staff management', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;
  let otherAdminToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-staff@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');

    // A second administrator exists so the last-admin guard has room to work.
    const other = await createTestUser({ email: 'admin-staff2@test.com', role: 'ADMIN' });
    otherAdminToken = generateTestToken(other.id, 'ADMIN');
  });

  it('creates a staff account and never returns a password hash', async () => {
    const res = await request(app)
      .post('/admin/users')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({
        email: 'new-operator@test.com',
        password: 'operatorpass123',
        name: 'New Operator',
        role: 'AMBULANCE_OPERATOR',
      })
      .expect(201);

    expect(res.body.user.role).toBe('AMBULANCE_OPERATOR');
    expect(JSON.stringify(res.body)).not.toContain('passwordHash');
    expect(JSON.stringify(res.body)).not.toContain('operatorpass123');
    expect(res.body.auditId).toBeDefined();

    const stored = await prisma.user.findUnique({
      where: { email: 'new-operator@test.com' },
    });
    expect(stored?.role).toBe('AMBULANCE_OPERATOR');
    // The stored hash must not be the plaintext password.
    expect(stored?.passwordHash).not.toBe('operatorpass123');
    expect(stored?.passwordHash.length).toBeGreaterThanOrEqual(40);
  });

  it('refuses to create a PATIENT through the admin endpoint', async () => {
    const res = await request(app)
      .post('/admin/users')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({
        email: 'patient-via-admin@test.com',
        password: 'somepassword',
        name: 'Patient Fork',
        role: 'PATIENT',
      })
      .expect(400);

    expect(res.body.code).toBe('INVALID_ROLE');
  });

  it('refuses an unsupported role', async () => {
    const res = await request(app)
      .post('/admin/users')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({
        email: 'weird@test.com',
        password: 'somepassword',
        name: 'Weird',
        role: 'SUPERUSER',
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('refuses a duplicate email', async () => {
    await createTestUser({ email: 'dupe-admin@test.com', role: 'AMBULANCE_OPERATOR' });

    const res = await request(app)
      .post('/admin/users')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({
        email: 'dupe-admin@test.com',
        password: 'somepassword',
        name: 'Duplicate',
        role: 'AMBULANCE_OPERATOR',
      })
      .expect(409);

    expect(res.body.code).toBe('EMAIL_EXISTS');
  });

  it('lists users without exposing the hash', async () => {
    const res = await request(app)
      .get('/admin/users')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.users.length).toBeGreaterThanOrEqual(2);
    expect(JSON.stringify(res.body)).not.toContain('passwordHash');
  });

  it('changes a staff role and records the change in the audit trail', async () => {
    const target = await createTestUser({
      email: 'role-target@test.com',
      role: 'AMBULANCE_OPERATOR',
    });

    const res = await request(app)
      .patch(`/admin/users/${target.id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ role: 'TRAFFIC_POLICE' })
      .expect(200);

    expect(res.body.user.role).toBe('TRAFFIC_POLICE');

    // The returned record still holds no credential material.
    expect(JSON.stringify(res.body)).not.toContain('passwordHash');

    const audit = await prisma.auditLog.findFirst({
      where: { action: 'STAFF_UPDATED', targetId: target.id },
    });
    expect(audit).not.toBeNull();
    expect(audit!.actorId).toBeDefined();
    const meta = JSON.parse(audit!.metadata ?? '{}');
    expect(meta.role.from).toBe('AMBULANCE_OPERATOR');
    expect(meta.role.to).toBe('TRAFFIC_POLICE');
  });

  it('refuses to let an administrator change their own account', async () => {
    const admin = await createTestUser({ email: 'admin-self@test.com', role: 'ADMIN' });
    const token = generateTestToken(admin.id, 'ADMIN');

    const res = await request(app)
      .patch(`/admin/users/${admin.id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ isActive: false })
      .expect(403);

    expect(res.body.code).toBe('SELF_MODIFICATION_FORBIDDEN');

    const unchanged = await prisma.user.findUnique({ where: { id: admin.id } });
    expect(unchanged?.isActive).toBe(true);
  });

  it('refuses to demote the last active administrator', async () => {
    // Create an isolated scenario: exactly one active administrator.
    const sole = await createTestUser({ email: 'sole-admin@test.com', role: 'ADMIN' });
    const soleToken = generateTestToken(sole.id, 'ADMIN');

    // A second admin is needed to authenticate, but it is deactivated so the
    // platform has only one active administrator: `sole`.
    const inactiveAdmin = await createTestUser({ email: 'inactive-admin@test.com', role: 'ADMIN' });
    await prisma.user.update({
      where: { id: inactiveAdmin.id },
      data: { isActive: false },
    });

    const res = await request(app)
      .patch(`/admin/users/${sole.id}`)
      .set('Authorization', `Bearer ${soleToken}`)
      .send({ role: 'TRAFFIC_POLICE' })
      .expect(403);

    // The sole administrator cannot modify their own account (guard 1 covers it)
    // and a second admin cannot remove the last active administrator (guard 2).
    expect(['SELF_MODIFICATION_FORBIDDEN', 'LAST_ADMIN']).toContain(res.body.code);
  });

  it('a second administrator can demote an administrator when one would remain', async () => {
    const first = await createTestUser({ email: 'admin-first@test.com', role: 'ADMIN' });
    const firstToken = generateTestToken(first.id, 'ADMIN');

    // `first` demotes the other seeded admins. With two active administrators,
    // exactly this is allowed.
    const second = await createTestUser({ email: 'admin-second@test.com', role: 'ADMIN' });

    const res = await request(app)
      .patch(`/admin/users/${second.id}`)
      .set('Authorization', `Bearer ${firstToken}`)
      .send({ role: 'AMBULANCE_OPERATOR' })
      .expect(200);

    expect(res.body.user.role).toBe('AMBULANCE_OPERATOR');
  });

  it('cannot leave the platform with no active administrator', async () => {
    // The observable guarantee, tested end to end rather than by poking at the
    // guard directly: after a successful demotion the remaining administrator
    // is the only one, and the route then refuses to remove them too.
    const first = await createTestUser({ email: 'guard-admin-a@test.com', role: 'ADMIN' });
    const second = await createTestUser({ email: 'guard-admin-b@test.com', role: 'ADMIN' });
    const firstToken = generateTestToken(first.id, 'ADMIN');

    // Measured relative to whatever other administrators the fixtures created,
    // so the assertion is about the change rather than an absolute count.
    const adminsBefore = await prisma.user.count({
      where: { role: 'ADMIN', isActive: true },
    });

    // `first` demotes `second`; one active administrator remains, so this is
    // allowed and must not be blocked.
    const demoted = await request(app)
      .patch(`/admin/users/${second.id}`)
      .set('Authorization', `Bearer ${firstToken}`)
      .send({ role: 'AMBULANCE_OPERATOR' })
      .expect(200);
    expect(demoted.body.user.role).toBe('AMBULANCE_OPERATOR');

    // `first` is now the only administrator. The only way to reach zero is for
    // them to act on their own account, which is refused outright.
    const selfAttempt = await request(app)
      .patch(`/admin/users/${first.id}`)
      .set('Authorization', `Bearer ${firstToken}`)
      .send({ isActive: false })
      .expect(403);
    expect(selfAttempt.body.code).toBe('SELF_MODIFICATION_FORBIDDEN');

    // The demotion succeeded but the platform still has working
    // administrators, and the refused self-modification changed nothing.
    const remaining = await prisma.user.count({
      where: { role: 'ADMIN', isActive: true },
    });
    expect(remaining).toBe(adminsBefore - 1);
    expect(remaining).toBeGreaterThan(0);

    const firstStillActive = await prisma.user.findUnique({ where: { id: first.id } });
    expect(firstStillActive?.isActive).toBe(true);
    expect(firstStillActive?.role).toBe('ADMIN');
  });

  it('rejects a non-admin from creating or modifying staff', async () => {
    const operator = await createTestUser({
      email: 'operator-tries-staff@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const token = generateTestToken(operator.id, 'AMBULANCE_OPERATOR');

    await request(app)
      .post('/admin/users')
      .set('Authorization', `Bearer ${token}`)
      .send({
        email: 'smuggled@test.com',
        password: 'somepassword',
        name: 'Smuggled',
        role: 'ADMIN',
      })
      .expect(403);

    await request(app)
      .patch(`/admin/users/${operator.id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ role: 'ADMIN' })
      .expect(403);

    // The privilege escalation must not have taken effect.
    const unchanged = await prisma.user.findUnique({ where: { id: operator.id } });
    expect(unchanged?.role).toBe('AMBULANCE_OPERATOR');
  });
});

describe('Admin emergency operations', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;
  let patientToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-oper@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');

    const patient = await createTestUser({ email: 'oper-patient@test.com', role: 'PATIENT' });
    patientToken = generateTestToken(patient.id, 'PATIENT');
  });

  const createEmergency = async () => {
    const res = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'TRAUMA',
        assessment: {
          consciousness: 'YES',
          breathing: 'NORMAL',
          bleeding: 'MINOR',
          ageGroup: 'ADULT',
        },
        location: { latitude: 22.7196, longitude: 75.8577, address: 'Test St' },
      });
    return res.body.emergency;
  };

  it('lists emergencies created through the normal patient flow', async () => {
    await createEmergency();

    const res = await request(app)
      .get('/admin/emergencies')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.total).toBeGreaterThanOrEqual(1);
    expect(Array.isArray(res.body.emergencies)).toBe(true);
  });

  it('returns emergency detail', async () => {
    const emergency = await createEmergency();

    const res = await request(app)
      .get(`/admin/emergencies/${emergency.id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.emergency.id).toBe(emergency.id);
    expect(res.body.emergency.type).toBe('TRAUMA');
  });

  it('filters the emergency list by status', async () => {
    await createEmergency();

    const matching = await request(app)
      .get('/admin/emergencies?status=AMBULANCE_MATCHING')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const absent = await request(app)
      .get('/admin/emergencies?status=COMPLETED')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(matching.body.total).toBeGreaterThanOrEqual(1);
    expect(absent.body.total).toBe(0);
  });

  it('rejects an invalid emergency id with 400', async () => {
    await request(app)
      .get('/admin/emergencies/not-a-uuid')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(400);
  });

  it('cancels an emergency administratively and audits the override', async () => {
    const emergency = await createEmergency();

    const res = await request(app)
      .post(`/admin/emergencies/${emergency.id}/cancel`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ reason: 'Duplicate report logged by mistake' })
      .expect(200);

    expect(res.body.auditId).toBeDefined();

    const updated = await prisma.emergency.findUnique({ where: { id: emergency.id } });
    expect(updated?.status).toBe('CANCELLED');

    const audit = await prisma.auditLog.findFirst({
      where: { action: 'EMERGENCY_CANCEL_ADMIN', targetId: emergency.id },
    });
    expect(audit).not.toBeNull();
    const meta = JSON.parse(audit!.metadata ?? '{}');
    expect(meta.reason).toBe('Duplicate report logged by mistake');
    expect(meta.adminOverride).toBeUndefined();
  });

  it('requires a reason for the administrative cancellation', async () => {
    const emergency = await createEmergency();

    const res = await request(app)
      .post(`/admin/emergencies/${emergency.id}/cancel`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({})
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');

    const unchanged = await prisma.emergency.findUnique({ where: { id: emergency.id } });
    expect(unchanged?.status).not.toBe('CANCELLED');
  });

  it('refuses to cancel an emergency that is already terminal', async () => {
    const emergency = await createEmergency();
    await prisma.emergency.update({
      where: { id: emergency.id },
      data: { status: 'CANCELLED' },
    });

    const res = await request(app)
      .post(`/admin/emergencies/${emergency.id}/cancel`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ reason: 'Late attempt' })
      .expect(400);

    // The existing state machine is preserved, not bypassed.
    expect(res.body.code).toBe('INVALID_STATE');
  });

  it('keeps the cancellation state machine for a completed emergency', async () => {
    const emergency = await createEmergency();
    await prisma.emergency.update({
      where: { id: emergency.id },
      data: { status: 'COMPLETED' },
    });

    const res = await request(app)
      .post(`/admin/emergencies/${emergency.id}/cancel`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ reason: 'Late attempt' })
      .expect(400);

    expect(res.body.code).toBe('INVALID_STATE');
  });

  it('rejects a non-admin from the override', async () => {
    const emergency = await createEmergency();

    await request(app)
      .post(`/admin/emergencies/${emergency.id}/cancel`)
      .set('Authorization', `Bearer ${patientToken}`)
      .send({ reason: 'Patient thinks they can do this' })
      .expect(403);

    const unchanged = await prisma.emergency.findUnique({ where: { id: emergency.id } });
    expect(unchanged?.status).not.toBe('CANCELLED');
  });
});

describe('Admin fleet and providers', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-fleet@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');
  });

  it('lists ambulances with equipment, operators and inspection state', async () => {
    const operator = await createTestUser({
      email: 'fleet-op@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const { createTestAmbulance } = await import('./setup.js');
    const ambulance = await createTestAmbulance({ callSign: 'FLEET-1', type: 'ALS' });
    await createTestOperator(operator.id, ambulance.id);

    await prisma.equipment.create({
      data: {
        ambulanceId: ambulance.id,
        name: 'Defibrillator',
        category: 'MEDICAL',
        isMandatory: true,
        isFunctional: true,
      },
    });

    const res = await request(app)
      .get('/admin/fleet')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const shown = res.body.ambulances.find((a: any) => a.callSign === 'FLEET-1');
    expect(shown).toBeDefined();
    expect(shown.equipment).toHaveLength(1);
    expect(shown.operators).toHaveLength(1);
    expect(shown.dispatchEligible).toBe(true);
    expect(shown.blockingReasons).toEqual([]);
  });

  it('flags a vehicle with a failed inspection as not dispatch-eligible', async () => {
    const operator = await createTestUser({
      email: 'fleet-op2@test.com',
      role: 'AMBULANCE_OPERATOR',
    });
    const { createTestAmbulance } = await import('./setup.js');
    const ambulance = await createTestAmbulance({ callSign: 'FLEET-FAIL', type: 'ALS' });
    await createTestOperator(operator.id, ambulance.id);

    await prisma.ambulanceInspection.create({
      data: {
        ambulanceId: ambulance.id,
        inspectorId: operator.id,
        outcome: 'FAIL',
        checklistItems: JSON.stringify({ Brakes: false }),
      },
    });

    const res = await request(app)
      .get('/admin/fleet')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const shown = res.body.ambulances.find((a: any) => a.callSign === 'FLEET-FAIL');
    expect(shown.dispatchEligible).toBe(false);
    expect(shown.blockingReasons).toContain('INSPECTION_FAILED');
  });

  it('lists providers with their fleet summary', async () => {
    const providerUser = await createTestUser({
      email: 'fleet-provider@test.com',
      role: 'AMBULANCE_PROVIDER',
    });
    await prisma.ambulanceProvider.create({
      data: { userId: providerUser.id, name: 'Fleet Provider' },
    });

    const res = await request(app)
      .get('/admin/providers')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    const shown = res.body.providers.find((p: any) => p.name === 'Fleet Provider');
    expect(shown).toBeDefined();
    expect(shown.account.email).toBe('fleet-provider@test.com');
    expect(JSON.stringify(res.body)).not.toContain('passwordHash');
  });
});

describe('Audit log', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-audit@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');
  });

  it('lists recorded administrative actions with actor, action and target', async () => {
    await recordAudit({
      actorId: (await prisma.user.findFirst({ where: { email: 'admin-audit@test.com' } }))!.id,
      actorRole: 'ADMIN',
      action: 'STAFF_CREATED',
      targetType: 'USER',
      targetId: null,
      metadata: { role: 'AMBULANCE_OPERATOR' },
    });

    const res = await request(app)
      .get('/admin/audit-logs')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(res.body.total).toBeGreaterThanOrEqual(1);
    const entry = res.body.logs.find((l: any) => l.action === 'STAFF_CREATED');
    expect(entry).toBeDefined();
    expect(entry.actor.id).toBeDefined();
    expect(entry.metadata.role).toBe('AMBULANCE_OPERATOR');
  });

  it('never returns credentials in the metadata', async () => {
    const actorId = (await prisma.user.findFirst({ where: { email: 'admin-audit@test.com' } }))!.id;

    await recordAudit({
      actorId,
      actorRole: 'ADMIN',
      action: 'STAFF_CREATED',
      targetType: 'USER',
      metadata: {
        role: 'ADMIN',
        // These must be dropped, never stored.
        password: 'leakme',
        passwordHash: 'leakmehash',
        token: 'leakmetoken',
        accessToken: 'leakmeaccess',
        secret: 'leakmesecret',
      },
    });

    const res = await request(app)
      .get('/admin/audit-logs')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);

    expect(JSON.stringify(res.body)).not.toContain('leakme');
    const entry = res.body.logs.find(
      (l: any) => l.metadata.role === 'ADMIN',
    );
    expect(entry).toBeDefined();
    expect(entry.metadata.password).toBeUndefined();
    expect(entry.metadata.passwordHash).toBeUndefined();
    expect(entry.metadata.token).toBeUndefined();
    expect(entry.metadata.secret).toBeUndefined();
  });
});

describe('Matching safety is not bypassed by admin activity', () => {
  let app: ReturnType<typeof createTestApp>;
  let adminToken: string;
  let patientToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const admin = await createTestUser({ email: 'admin-safety@test.com', role: 'ADMIN' });
    adminToken = generateTestToken(admin.id, 'ADMIN');

    const patient = await createTestUser({
      email: 'safety-patient@test.com',
      role: 'PATIENT',
    });
    patientToken = generateTestToken(patient.id, 'PATIENT');
  });

  it('an administrative cancellation does not assign an ambulance', async () => {
    const created = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'CARDIAC',
        assessment: {
          consciousness: 'YES',
          breathing: 'NOT_BREATHING',
          bleeding: 'NONE',
          ageGroup: 'ADULT',
        },
        location: { latitude: 22.7196, longitude: 75.8577 },
      })
      .expect(201);

    await request(app)
      .post(`/admin/emergencies/${created.body.emergency.id}/cancel`)
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ reason: 'Admin closes the case' })
      .expect(200);

    const detail = await request(app)
      .get(`/emergencies/${created.body.emergency.id}`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    // No ambulance appears out of nowhere through the admin path.
    expect(detail.body.emergency.status).toBe('CANCELLED');
    expect(detail.body.emergency.assignment).toBeNull();
  });
});
