// Tests for the original roadmap's Phase 2 (Provider Fleet Management) and
// Phase 3 (Ambulance Inspection), plus public patient registration.
//
// These tests share the single SQLite test database with the other test files,
// so they must not run concurrently.

import { describe, it, expect, beforeEach } from 'vitest';
import {
  prisma,
  createTestUser,
  createTestAmbulance,
  createTestOperator,
  generateTestToken,
} from './setup.js';
import request from 'supertest';
import express from 'express';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { providerRouter } from '../routes/provider.js';
import { inspectionRouter } from '../routes/inspection.js';
import { operatorRouter } from '../routes/operator.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import { isAmbulanceEligible, isCapabilityMatched } from '../services/ambulanceEligibility.js';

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
  app.use('/provider', authMiddleware, requireRole(['AMBULANCE_PROVIDER', 'ADMIN']), providerRouter);
  app.use('/inspections', authMiddleware, requireRole(['AMBULANCE_PROVIDER', 'ADMIN']), inspectionRouter);
  app.use(errorHandler);
  return app;
}

/** Creates an AMBULANCE_PROVIDER user together with its provider profile. */
const createTestProvider = async (overrides: { email?: string; name?: string } = {}) => {
  const email = overrides.email || `provider-${Date.now()}-${Math.random().toString(36).slice(2, 6)}@test.com`;
  const user = await createTestUser({
    email,
    role: 'AMBULANCE_PROVIDER',
    name: overrides.name || 'Test Provider',
  });
  const provider = await prisma.ambulanceProvider.create({
    data: {
      userId: user.id,
      name: overrides.name || 'Test Provider',
      contactPhone: '+15550001111',
      contactEmail: email,
    },
  });
  return { user, provider };
};

describe('Public registration (Part B)', () => {
  let app: ReturnType<typeof createTestApp>;

  beforeEach(() => {
    app = createTestApp();
  });

  it('registers a new patient and returns tokens plus a role of PATIENT', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'newpatient@test.com', password: 'password123', name: 'New Patient' })
      .expect(201);

    expect(res.body.accessToken).toBeDefined();
    expect(res.body.refreshToken).toBeDefined();
    expect(res.body.user.role).toBe('PATIENT');
    expect(res.body.user.email).toBe('newpatient@test.com');

    // The password hash must never be returned.
    expect(JSON.stringify(res.body)).not.toContain('passwordHash');
    expect(JSON.stringify(res.body)).not.toContain('password123');

    const stored = await prisma.user.findUnique({ where: { email: 'newpatient@test.com' } });
    expect(stored?.role).toBe('PATIENT');
    expect(stored?.passwordHash).not.toBe('password123');
  });

  it('rejects an invalid email format', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'not-an-email', password: 'password123', name: 'Bad Email' })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects a password shorter than 6 characters', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'shortpw@test.com', password: '123', name: 'Short Password' })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects a missing name', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'noname@test.com', password: 'password123' })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('rejects a duplicate email with a clean 409 rather than a 500', async () => {
    await request(app)
      .post('/auth/register')
      .send({ email: 'dupe@test.com', password: 'password123', name: 'First Account' })
      .expect(201);

    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'dupe@test.com', password: 'password123', name: 'Second Account' })
      .expect(409);

    expect(res.body.code).toBe('EMAIL_EXISTS');
  });

  it('a registered patient can sign in with the same credentials', async () => {
    await request(app)
      .post('/auth/register')
      .send({ email: 'signin@test.com', password: 'password123', name: 'Sign In Test' })
      .expect(201);

    await request(app)
      .post('/auth/login')
      .send({ email: 'signin@test.com', password: 'password123' })
      .expect(200);
  });

  it('never allows a privileged role to be selected through public registration', async () => {
    // The body only accepts email/password/name/phone. A role is ignored rather
    // than honoured, so a forged privileged role cannot self-register.
    const res = await request(app)
      .post('/auth/register')
      .send({
        email: 'forged@test.com',
        password: 'password123',
        name: 'Forged Provider',
        role: 'AMBULANCE_PROVIDER',
      })
      .expect(201);

    expect(res.body.user.role).toBe('PATIENT');

    const stored = await prisma.user.findUnique({ where: { email: 'forged@test.com' } });
    expect(stored?.role).toBe('PATIENT');
  });

  it('a self-registered patient is not an AMBULANCE_PROVIDER or ADMIN', async () => {
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'nonstaff@test.com', password: 'password123', name: 'Normal Person' })
      .expect(201);

    expect(['ADMIN', 'AMBULANCE_PROVIDER', 'AMBULANCE_OPERATOR', 'TRAFFIC_POLICE'])
      .not.toContain(res.body.user.role);
  });
});

describe('Provider fleet management (Phase 2)', () => {
  let app: ReturnType<typeof createTestApp>;
  let providerUser: any;
  let providerToken: string;
  let otherProviderUser: any;
  let otherProviderToken: string;
  let operatorUser: any;
  let patientToken: string;

  beforeEach(async () => {
    app = createTestApp();

    const created = await createTestProvider({ email: 'provider@test.com', name: 'City Provider' });
    providerUser = created.user;
    providerToken = generateTestToken(providerUser.id, 'AMBULANCE_PROVIDER');

    const other = await createTestProvider({ email: 'other@test.com', name: 'Rival Provider' });
    otherProviderUser = other.user;
    otherProviderToken = generateTestToken(otherProviderUser.id, 'AMBULANCE_PROVIDER');

    operatorUser = await createTestUser({ email: 'operator@test.com', role: 'AMBULANCE_OPERATOR' });
    const patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    patientToken = generateTestToken(patient.id, 'PATIENT');
  });

  it('returns the provider profile with its fleet', async () => {
    const res = await request(app)
      .get('/provider/profile')
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    expect(res.body.provider.name).toBe('City Provider');
    expect(res.body.provider.userId).toBe(providerUser.id);
    expect(res.body.provider.ambulances).toEqual([]);
  });

  it('registers an ambulance owned by the provider', async () => {
    const res = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-100', type: 'ALS', capabilities: 'CARDIAC,TRAUMA' })
      .expect(201);

    expect(res.body.ambulance.callSign).toBe('AMB-100');
    expect(res.body.ambulance.status).toBe('AVAILABLE');

    // The ambulance is linked to the provider, not just free-text.
    const stored = await prisma.ambulance.findUnique({ where: { callSign: 'AMB-100' } });
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: providerUser.id },
    });
    expect(stored?.providerId).toBe(provider!.id);
  });

  it('rejects a duplicate call sign', async () => {
    await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-DUPE', type: 'BLS' })
      .expect(201);

    const res = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-DUPE', type: 'BLS' })
      .expect(409);

    expect(res.body.code).toBe('CALLSIGN_EXISTS');
  });

  it('rejects an invalid ambulance type', async () => {
    const res = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-BAD', type: 'SPACESHIP' })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('lists only the provider own fleet', async () => {
    await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-MINE', type: 'ALS' })
      .expect(201);

    await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-THEIRS', type: 'BLS' })
      .expect(201);

    const res = await request(app)
      .get('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    expect(res.body.ambulances).toHaveLength(1);
    expect(res.body.ambulances[0].callSign).toBe('AMB-MINE');
  });

  it('supports fleet filtering by status and by call sign search', async () => {
    await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-AVAILABLE', type: 'ALS' })
      .expect(201);

    await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-WORKSHOP', type: 'ALS', status: 'MAINTENANCE' })
      .expect(201);

    const byStatus = await request(app)
      .get('/provider/ambulances?status=MAINTENANCE')
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);
    expect(byStatus.body.ambulances).toHaveLength(1);
    expect(byStatus.body.ambulances[0].callSign).toBe('AMB-WORKSHOP');

    const bySearch = await request(app)
      .get('/provider/ambulances?search=AVAILABLE')
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);
    expect(bySearch.body.ambulances).toHaveLength(1);
    expect(bySearch.body.ambulances[0].callSign).toBe('AMB-AVAILABLE');
  });

  it('updates the provider own ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-EDIT', type: 'BLS' })
      .expect(201);

    const res = await request(app)
      .patch(`/provider/ambulances/${created.body.ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ status: 'OUT_OF_SERVICE', capabilities: 'BLS,TRAUMA' })
      .expect(200);

    expect(res.body.ambulance.status).toBe('OUT_OF_SERVICE');
    expect(res.body.ambulance.capabilities).toBe('BLS,TRAUMA');
  });

  it('blocks a provider from reading another provider ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-PRIVATE', type: 'ALS' })
      .expect(201);

    const res = await request(app)
      .get(`/provider/ambulances/${created.body.ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(404);

    // The refusal must not leak the other provider's record.
    expect(JSON.stringify(res.body)).not.toContain('AMB-PRIVATE');
  });

  it('blocks a provider from updating another provider ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-OTHEREDIT', type: 'ALS' })
      .expect(201);

    await request(app)
      .patch(`/provider/ambulances/${created.body.ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'HIJACKED' })
      .expect(404);

    const unchanged = await prisma.ambulance.findUnique({
      where: { id: created.body.ambulance.id },
    });
    expect(unchanged?.callSign).toBe('AMB-OTHEREDIT');
  });

  it('blocks a provider from deactivating another provider ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-OTHERDEACT', type: 'ALS' })
      .expect(201);

    await request(app)
      .delete(`/provider/ambulances/${created.body.ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(404);

    const unchanged = await prisma.ambulance.findUnique({
      where: { id: created.body.ambulance.id },
    });
    expect(unchanged?.isActive).toBe(true);
  });

  it('rejects a patient or operator from provider endpoints', async () => {
    await request(app)
      .get('/provider/profile')
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(403);

    const operatorToken = generateTestToken(operatorUser.id, 'AMBULANCE_OPERATOR');
    await request(app)
      .get('/provider/profile')
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(403);
  });

  it('requires authentication', async () => {
    await request(app).get('/provider/profile').expect(401);
  });

  it('persists equipment against the provider own ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-EQUIP', type: 'ALS' })
      .expect(201);

    const res = await request(app)
      .post(`/provider/ambulances/${created.body.ambulance.id}/equipment`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ name: 'Defibrillator', category: 'MEDICAL', isMandatory: true, quantity: 1 })
      .expect(201);

    expect(res.body.equipment.name).toBe('Defibrillator');
    expect(res.body.equipment.isMandatory).toBe(true);
    expect(res.body.equipment.isFunctional).toBe(true);

    const listed = await request(app)
      .get(`/provider/ambulances/${created.body.ambulance.id}/equipment`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);
    expect(listed.body.equipment).toHaveLength(1);
  });

  it('blocks a provider from adding equipment to another provider ambulance', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-EQUIPTHEIRS', type: 'ALS' })
      .expect(201);

    await request(app)
      .post(`/provider/ambulances/${created.body.ambulance.id}/equipment`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ name: 'Stethoscope', category: 'MEDICAL' })
      .expect(404);

    const count = await prisma.equipment.count({
      where: { ambulanceId: created.body.ambulance.id },
    });
    expect(count).toBe(0);
  });

  it('assigns an eligible operator and refuses a double assignment', async () => {
    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-OPASSIGN', type: 'ALS' })
      .expect(201);

    await createTestOperator(operatorUser.id, created.body.ambulance.id);

    const duplicateAmbulance = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-OPASSIGN2', type: 'ALS' })
      .expect(201);

    // The operator already belongs to AMB-OPASSIGN, so a second assignment
    // must be refused rather than silently rebinding a working crew.
    const res = await request(app)
      .post(`/provider/ambulances/${duplicateAmbulance.body.ambulance.id}/operators`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ operatorId: operatorUser.id })
      .expect(409);

    expect(res.body.code).toBe('OPERATOR_ASSIGNED');

    const profile = await prisma.operatorProfile.findUnique({
      where: { userId: operatorUser.id },
    });
    expect(profile?.ambulanceId).toBe(created.body.ambulance.id);
  });

  it('refuses to assign an operator to another provider ambulance', async () => {
    // The operator already holds a valid assignment on THIS provider's own
    // fleet, so the profile is legitimate and only ownership is at stake.
    const ownAmbulance = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ callSign: 'AMB-OWN-BASE', type: 'ALS' })
      .expect(201);
    await createTestOperator(operatorUser.id, ownAmbulance.body.ambulance.id);

    const created = await request(app)
      .post('/provider/ambulances')
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({ callSign: 'AMB-OPASSIGNTHEIRS', type: 'ALS' })
      .expect(201);

    await request(app)
      .post(`/provider/ambulances/${created.body.ambulance.id}/operators`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({ operatorId: operatorUser.id })
      .expect(404);

    const profile = await prisma.operatorProfile.findUnique({
      where: { userId: operatorUser.id },
    });
    expect(profile?.ambulanceId).toBe(ownAmbulance.body.ambulance.id);
  });
});

describe('Ambulance inspection (Phase 3)', () => {
  let app: ReturnType<typeof createTestApp>;
  let providerToken: string;
  let otherProviderToken: string;
  let ambulance: any;

  beforeEach(async () => {
    app = createTestApp();

    const created = await createTestProvider({ email: 'insp-provider@test.com' });
    providerToken = generateTestToken(created.user.id, 'AMBULANCE_PROVIDER');

    const other = await createTestProvider({ email: 'insp-other@test.com' });
    otherProviderToken = generateTestToken(other.user.id, 'AMBULANCE_PROVIDER');

    ambulance = await createTestAmbulance({ callSign: 'AMB-INSPECT', type: 'ALS' });

    // Give the ambulance an active operator so only the inspection outcome can
    // make it ineligible, keeping each assertion about one rule at a time.
    const operator = await createTestUser({
      email: `insp-crew-${Date.now()}@test.com`,
      role: 'AMBULANCE_OPERATOR',
    });
    await createTestOperator(operator.id, ambulance.id);

    // Attach the ambulance to this provider so ownership checks pass.
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: created.user.id },
    });
    await prisma.ambulance.update({
      where: { id: ambulance.id },
      data: { providerId: provider!.id },
    });
  });

  const recordInspection = async (
    ambulanceId: string,
    outcome: string,
    token: string,
    extra: { notes?: string; validUntil?: string; failedItems?: string[] } = {}
  ) => {
    const res = await request(app)
      .post(`/inspections/ambulance/${ambulanceId}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        outcome,
        checklistItems: { Brakes: true, Lights: true, Siren: true },
        mandatoryEquipmentChecks: { Defibrillator: true },
        documentChecks: { Insurance: true, Registration: true },
        notes: extra.notes || 'Routine inspection',
        validUntil: extra.validUntil,
        failedItems: extra.failedItems,
      })
      .expect(201);
    return res;
  };

  it('records a passing inspection with inspector identity and notes', async () => {
    const res = await recordInspection(ambulance.id, 'PASS', providerToken);

    expect(res.body.inspection.outcome).toBe('PASS');
    expect(res.body.inspection.notes).toBe('Routine inspection');
    expect(res.body.inspection.inspector).toBeDefined();
    expect(res.body.inspection.inspector.id).toBeDefined();
    expect(res.body.inspection.inspectedAt).toBeDefined();
    expect(res.body.inspection.ambulance.callSign).toBe('AMB-INSPECT');
  });

  it('keeps the full inspection history newest-first', async () => {
    await recordInspection(ambulance.id, 'PASS', providerToken);
    await recordInspection(ambulance.id, 'FAIL', providerToken, {
      notes: 'Brake failure found',
      failedItems: ['Brakes'],
    });
    const third = await recordInspection(ambulance.id, 'PASS', providerToken);

    const res = await request(app)
      .get(`/inspections/ambulance/${ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    expect(res.body.inspections).toHaveLength(3);
    expect(res.body.inspections[0].id).toBe(third.body.inspection.id);
    expect(res.body.inspections[0].outcome).toBe('PASS');
    expect(res.body.inspections[1].outcome).toBe('FAIL');
    expect(res.body.inspections[2].outcome).toBe('PASS');
  });

  it('a FAIL inspection makes the ambulance ineligible for matching', async () => {
    const before = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(before.eligible).toBe(true);

    await recordInspection(ambulance.id, 'FAIL', providerToken, {
      notes: 'Brake failure found',
      failedItems: ['Brakes'],
    });

    const after = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(after.eligible).toBe(false);
    expect(after.reasons).toContain('INSPECTION_FAILED');
  });

  it('a subsequent passing inspection restores eligibility', async () => {
    await recordInspection(ambulance.id, 'FAIL', providerToken);
    const failed = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(failed.eligible).toBe(false);

    await recordInspection(ambulance.id, 'PASS', providerToken);
    const restored = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(restored.eligible).toBe(true);
  });

  it('an expired conditional pass is treated as ineligible', async () => {
    await recordInspection(ambulance.id, 'CONDITIONAL_PASS', providerToken, {
      validUntil: '2020-01-01T00:00:00.000Z',
      notes: 'Tyre replacement pending',
    });

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.reasons).toContain('INSPECTION_EXPIRED');
  });

  it('an unexpired conditional pass keeps the ambulance eligible', async () => {
    await recordInspection(ambulance.id, 'CONDITIONAL_PASS', providerToken, {
      validUntil: '2099-01-01T00:00:00.000Z',
      notes: 'Minor cosmetic issue only',
    });

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(true);
  });

  it('blocks a provider from inspecting another provider ambulance', async () => {
    const res = await request(app)
      .post(`/inspections/ambulance/${ambulance.id}`)
      .set('Authorization', `Bearer ${otherProviderToken}`)
      .send({
        outcome: 'FAIL',
        checklistItems: { Brakes: true },
      })
      .expect(403);

    expect(res.body.code).toBe('FORBIDDEN');

    const count = await prisma.ambulanceInspection.count({
      where: { ambulanceId: ambulance.id },
    });
    expect(count).toBe(0);
  });

  it('rejects an invalid outcome value', async () => {
    const res = await request(app)
      .post(`/inspections/ambulance/${ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .send({
        outcome: 'MAYBE',
        checklistItems: { Brakes: true },
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('reports eligibility including the failed inspection date', async () => {
    await recordInspection(ambulance.id, 'FAIL', providerToken);

    const res = await request(app)
      .get(`/inspections/ambulance/${ambulance.id}/eligibility`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    expect(res.body.eligible).toBe(false);
    expect(res.body.reasons).toContain('INSPECTION_FAILED');
    expect(res.body.latestInspection.outcome).toBe('FAIL');
    expect(res.body.failedInspectionAt).toBeDefined();
  });

  it('a failed inspection is traceable through the history with its inspector', async () => {
    await recordInspection(ambulance.id, 'FAIL', providerToken, {
      notes: 'Brake failure found',
      failedItems: ['Brakes'],
    });

    const res = await request(app)
      .get(`/inspections/ambulance/${ambulance.id}`)
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    const latest = res.body.inspections[0];
    expect(latest.outcome).toBe('FAIL');
    expect(latest.notes).toBe('Brake failure found');
    expect(latest.inspector.id).toBeDefined();
    expect(latest.failedItems).toBeDefined();
  });

  it('lists the provider whole inspection history', async () => {
    await recordInspection(ambulance.id, 'PASS', providerToken);
    await recordInspection(ambulance.id, 'FAIL', providerToken);

    const res = await request(app)
      .get('/inspections/provider/all')
      .set('Authorization', `Bearer ${providerToken}`)
      .expect(200);

    expect(res.body.inspections).toHaveLength(2);
  });

  it('rejects an unauthenticated inspection submission', async () => {
    await request(app)
      .post(`/inspections/ambulance/${ambulance.id}`)
      .send({ outcome: 'PASS', checklistItems: { Brakes: true } })
      .expect(401);
  });
});

describe('Mandatory eligibility rules', () => {
  it('P1 requires an ALS or ICU unit — a BLS unit is never eligible', () => {
    expect(isCapabilityMatched('ALS', 'P1')).toBe(true);
    expect(isCapabilityMatched('ICU', 'P1')).toBe(true);
    expect(isCapabilityMatched('BLS', 'P1')).toBe(false);
    expect(isCapabilityMatched('NEONATAL', 'P1')).toBe(false);
  });

  it('P2 and P3 may be served by any unit type', () => {
    expect(isCapabilityMatched('BLS', 'P2')).toBe(true);
    expect(isCapabilityMatched('BLS', 'P3')).toBe(true);
  });

  it('MAINTENANCE and OUT_OF_SERVICE ambulances are ineligible', async () => {
    const user = await createTestUser({ email: 'elig-op@test.com', role: 'AMBULANCE_OPERATOR' });

    const outOfService = await createTestAmbulance({
      callSign: 'ELIG-OOS',
      status: 'OUT_OF_SERVICE',
    });
    await createTestOperator(user.id, outOfService.id);

    const result = await isAmbulanceEligible(outOfService.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.reasons).toContain('STATUS');
  });

  it('an ambulance with non-functional mandatory equipment is ineligible', async () => {
    const user = await createTestUser({ email: 'elig-op2@test.com', role: 'AMBULANCE_OPERATOR' });

    const ambulance = await createTestAmbulance({ callSign: 'ELIG-EQUIP' });
    await prisma.equipment.create({
      data: {
        ambulanceId: ambulance.id,
        name: 'Defibrillator',
        category: 'MEDICAL',
        isMandatory: true,
        isFunctional: false,
      },
    });
    await createTestOperator(user.id, ambulance.id);

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.reasons).toContain('MANDATORY_EQUIPMENT');
    expect(result.blockedEquipment?.[0].issue).toBe('NOT_FUNCTIONAL');
  });

  it('an ambulance with expired mandatory equipment is ineligible', async () => {
    const user = await createTestUser({ email: 'elig-op3@test.com', role: 'AMBULANCE_OPERATOR' });

    const ambulance = await createTestAmbulance({ callSign: 'ELIG-EXPIRY' });
    await prisma.equipment.create({
      data: {
        ambulanceId: ambulance.id,
        name: 'Epinephrine',
        category: 'MEDICAL',
        isMandatory: true,
        isFunctional: true,
        expiryDate: new Date('2020-01-01T00:00:00.000Z'),
      },
    });
    await createTestOperator(user.id, ambulance.id);

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.blockedEquipment?.[0].issue).toBe('EXPIRED');
  });

  it('non-mandatory equipment never blocks eligibility', async () => {
    const user = await createTestUser({ email: 'elig-op4@test.com', role: 'AMBULANCE_OPERATOR' });

    const ambulance = await createTestAmbulance({ callSign: 'ELIG-OPTIONAL' });
    await prisma.equipment.create({
      data: {
        ambulanceId: ambulance.id,
        name: 'Premium blanket',
        category: 'COMFORT',
        isMandatory: false,
        isFunctional: false,
      },
    });
    await createTestOperator(user.id, ambulance.id);

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(true);
  });

  it('an ambulance with no active operator is ineligible', async () => {
    const ambulance = await createTestAmbulance({ callSign: 'ELIG-NOOP' });
    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.reasons).toContain('NO_OPERATOR');
  });

  it('an inactive ambulance is ineligible', async () => {
    const user = await createTestUser({ email: 'elig-op5@test.com', role: 'AMBULANCE_OPERATOR' });
    const ambulance = await createTestAmbulance({ callSign: 'ELIG-INACTIVE' });
    await prisma.ambulance.update({
      where: { id: ambulance.id },
      data: { isActive: false },
    });
    await createTestOperator(user.id, ambulance.id);

    const result = await isAmbulanceEligible(ambulance.id, 'P2');
    expect(result.eligible).toBe(false);
    expect(result.reasons).toContain('INACTIVE');
  });
});

describe('Matching exclusion for ineligible ambulances', () => {
  let app: ReturnType<typeof createTestApp>;
  let patientToken: string;

  beforeEach(async () => {
    app = createTestApp();
    const patient = await createTestUser({ email: 'match-patient@test.com', role: 'PATIENT' });
    patientToken = generateTestToken(patient.id, 'PATIENT');
  });

  /** Creates an ambulance with an active operator at the given coordinates. */
  const seedAmbulance = async (opts: {
    callSign: string;
    type?: string;
    status?: string;
    inspection?: 'PASS' | 'FAIL' | 'CONDITIONAL_PASS';
  }) => {
    const operator = await createTestUser({
      email: `${opts.callSign}-op@test.com`,
      role: 'AMBULANCE_OPERATOR',
    });
    const ambulance = await createTestAmbulance({
      callSign: opts.callSign,
      type: opts.type,
      status: opts.status,
    });
    // Placeholders are refreshed per call below by the caller's coordinates.
    await createTestOperator(operator.id, ambulance.id);
    if (opts.inspection) {
      await prisma.ambulanceInspection.create({
        data: {
          ambulanceId: ambulance.id,
          inspectorId: operator.id,
          outcome: opts.inspection,
          checklistItems: JSON.stringify({ Brakes: opts.inspection === 'PASS' }),
        },
      });
    }
    return ambulance;
  };

  const createEmergency = async (assessment: any) =>
    request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'CARDIAC',
        assessment,
        location: { latitude: 22.7196, longitude: 75.8577, address: 'Indore' },
      })
      .expect(201);

  const readEmergency = async (id: string) => {
    const detail = await request(app)
      .get(`/emergencies/${id}`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    const emergency = detail.body.emergency;
    return {
      status: emergency.status,
      // The API exposes the assigned ambulance through the assignment block,
      // not as a flat assignedAmbulanceId column.
      assignedAmbulanceId: emergency.assignment?.ambulance?.id ?? null,
    };
  };

  it('a P1 emergency is not assigned to a nearby but failed-inspection ambulance when a distant passing one exists', async () => {
    // Nearest vehicle has a FAILED inspection.
    const nearFailed = await seedAmbulance({
      callSign: 'MATCH-FAILED-NEAR',
      type: 'ALS',
      inspection: 'FAIL',
    });
    await prisma.ambulance.update({
      where: { id: nearFailed.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    // Farther vehicle has passed inspection.
    const farPassed = await seedAmbulance({
      callSign: 'MATCH-PASS-FAR',
      type: 'ALS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: farPassed.id },
      data: { currentLat: 23.0, currentLng: 76.0 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING', // -> P1
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    // Matching runs in the background, so wait for it to settle.
    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.status).toBe('AMBULANCE_ASSIGNED');
    expect(emergency.assignedAmbulanceId).toBe(farPassed.id);
    expect(emergency.assignedAmbulanceId).not.toBe(nearFailed.id);
  });

  it('a P1 emergency is not assigned to a nearer BLS unit', async () => {
    const nearBls = await seedAmbulance({
      callSign: 'MATCH-BLS-NEAR',
      type: 'BLS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: nearBls.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    const farAls = await seedAmbulance({
      callSign: 'MATCH-ALS-FAR',
      type: 'ALS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: farAls.id },
      data: { currentLat: 23.2, currentLng: 76.4 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING', // -> P1
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.assignedAmbulanceId).toBe(farAls.id);
    expect(emergency.assignedAmbulanceId).not.toBe(nearBls.id);
  });

  it('a P1 emergency with only an ineligible ALS unit reports NO_AMBULANCE_AVAILABLE', async () => {
    const blsOnly = await seedAmbulance({
      callSign: 'MATCH-BLS-ONLY',
      type: 'BLS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: blsOnly.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING', // -> P1
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.status).toBe('NO_AMBULANCE_AVAILABLE');
    expect(emergency.assignedAmbulanceId).toBeNull();
  });

  it('an out-of-service ambulance is excluded even when nearest and passing', async () => {
    const outOfService = await seedAmbulance({
      callSign: 'MATCH-OOS-NEAR',
      type: 'ALS',
      status: 'OUT_OF_SERVICE',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: outOfService.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    const available = await seedAmbulance({
      callSign: 'MATCH-AVAIL-FAR',
      type: 'ALS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: available.id },
      data: { currentLat: 23.0, currentLng: 76.0 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING',
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.assignedAmbulanceId).toBe(available.id);
    expect(emergency.assignedAmbulanceId).not.toBe(outOfService.id);
  });

  it('a P3 emergency may be served by a BLS unit', async () => {
    const bls = await seedAmbulance({
      callSign: 'MATCH-BLS-P3',
      type: 'BLS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: bls.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NORMAL',
      bleeding: 'NONE',
      ageGroup: 'ADULT', // -> P3
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.assignedAmbulanceId).toBe(bls.id);
  });

  it('an unexpired conditional pass keeps the ambulance selectable', async () => {
    const conditional = await seedAmbulance({
      callSign: 'MATCH-COND-PASS',
      type: 'ALS',
      inspection: 'CONDITIONAL_PASS',
    });
    await prisma.ambulance.update({
      where: { id: conditional.id },
      data: {
        currentLat: 22.72,
        currentLng: 75.858,
      },
    });
    await prisma.ambulanceInspection.updateMany({
      where: { ambulanceId: conditional.id },
      data: { validUntil: new Date('2099-01-01T00:00:00.000Z') },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING',
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.assignedAmbulanceId).toBe(conditional.id);
  });

  it('chooses the nearer of two fully eligible ambulances', async () => {
    const near = await seedAmbulance({
      callSign: 'MATCH-NEAR',
      type: 'ALS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: near.id },
      data: { currentLat: 22.72, currentLng: 75.858 },
    });

    const far = await seedAmbulance({
      callSign: 'MATCH-FAR',
      type: 'ALS',
      inspection: 'PASS',
    });
    await prisma.ambulance.update({
      where: { id: far.id },
      data: { currentLat: 23.2, currentLng: 76.4 },
    });

    const created = await createEmergency({
      consciousness: 'YES',
      breathing: 'NOT_BREATHING',
      bleeding: 'NONE',
      ageGroup: 'ADULT',
    });

    await new Promise((r) => setTimeout(r, 3500));
    const emergency = await readEmergency(created.body.emergency.id);

    expect(emergency.assignedAmbulanceId).toBe(near.id);
    expect(emergency.assignedAmbulanceId).not.toBe(far.id);
  });
});