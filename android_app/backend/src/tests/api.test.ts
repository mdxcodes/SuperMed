import { describe, it, expect, beforeEach } from 'vitest';
import { prisma, createTestUser, createTestAmbulance, createTestOperator, createTestEmergency, createTestAssignment, generateTestToken } from './setup.js';
import request from 'supertest';
import express from 'express';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { operatorRouter } from '../routes/operator.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';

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
  app.use(errorHandler);
  return app;
}

describe('Auth API', () => {
  let app: ReturnType<typeof createTestApp>;
  let patient: any, operator: any;

  beforeEach(async () => {
    app = createTestApp();
    patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    operator = await createTestUser({ email: 'operator@test.com', role: 'AMBULANCE_OPERATOR' });
  });

  it('POST /auth/login - should login patient', async () => {
    const res = await request(app)
      .post('/auth/login')
      .send({ email: 'patient@test.com', password: 'password123' })
      .expect(200);

    expect(res.body).toHaveProperty('accessToken');
    expect(res.body).toHaveProperty('refreshToken');
    expect(res.body.user).toHaveProperty('id', patient.id);
    expect(res.body.user).toHaveProperty('role', 'PATIENT');
  });

  it('POST /auth/login - should reject invalid credentials', async () => {
    await request(app)
      .post('/auth/login')
      .send({ email: 'patient@test.com', password: 'wrongpassword' })
      .expect(401);
  });

  it('POST /auth/refresh - should refresh token', async () => {
    const login = await request(app)
      .post('/auth/login')
      .send({ email: 'patient@test.com', password: 'password123' });

    const res = await request(app)
      .post('/auth/refresh')
      .send({ refreshToken: login.body.refreshToken })
      .expect(200);

    expect(res.body).toHaveProperty('accessToken');
    expect(res.body).toHaveProperty('refreshToken');
  });
});

describe('Patient Emergency API', () => {
  let app: ReturnType<typeof createTestApp>;
  let patient: any, patientToken: string;

  beforeEach(async () => {
    app = createTestApp();
    patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    patientToken = generateTestToken(patient.id, 'PATIENT');
  });

  it('POST /emergencies - should create emergency', async () => {
    const res = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'CARDIAC',
        assessment: {
          consciousness: 'YES',
          breathing: 'DIFFICULTY',
          bleeding: 'NONE',
          ageGroup: 'ADULT'
        },
        location: {
          latitude: 37.7749,
          longitude: -122.4194,
          address: 'Test St'
        }
      })
      .expect(201);

    expect(res.body.emergency).toHaveProperty('id');
    expect(res.body.emergency.type).toBe('CARDIAC');
    expect(res.body.emergency.priority).toBe('P2'); // Difficulty breathing = P2
  });

  it('GET /emergencies/:id - should get emergency status', async () => {
    const createRes = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'TRAUMA',
        assessment: { consciousness: 'YES', breathing: 'NORMAL', bleeding: 'MINOR', ageGroup: 'ADULT' },
        location: { latitude: 37.7749, longitude: -122.4194 }
      });

    const emergencyId = createRes.body.emergency.id;

    const res = await request(app)
      .get(`/emergencies/${emergencyId}`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    expect(res.body.emergency.id).toBe(emergencyId);
  });

  it('GET /emergencies/:id - should reject other patient\'s emergency', async () => {
    const otherPatient = await createTestUser({ email: 'other@test.com', role: 'PATIENT' });
    const emergency = await createTestEmergency(otherPatient.id);

    await request(app)
      .get(`/emergencies/${emergency.id}`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(403);
  });

  it('POST /emergencies/:id/cancel - should cancel emergency', async () => {
    const createRes = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${patientToken}`)
      .send({
        type: 'OTHER',
        assessment: { consciousness: 'YES', breathing: 'NORMAL', bleeding: 'NONE', ageGroup: 'ADULT' },
        location: { latitude: 37.7749, longitude: -122.4194 }
      });

    const emergencyId = createRes.body.emergency.id;

    await request(app)
      .post(`/emergencies/${emergencyId}/cancel`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    const statusRes = await request(app)
      .get(`/emergencies/${emergencyId}`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    expect(statusRes.body.emergency.status).toBe('CANCELLED');
  });
});

describe('Operator API', () => {
  let app: ReturnType<typeof createTestApp>;
  let patient: any, operator: any, ambulance: any, operatorToken: string;

  beforeEach(async () => {
    app = createTestApp();
    patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    operator = await createTestUser({ email: 'operator@test.com', role: 'AMBULANCE_OPERATOR' });
    ambulance = await createTestAmbulance({ callSign: 'AMB-001' });
    await createTestOperator(operator.id, ambulance.id);
    operatorToken = generateTestToken(operator.id, 'AMBULANCE_OPERATOR');
  });

  it('GET /operator/assignment - should return null when no assignment', async () => {
    const res = await request(app)
      .get('/operator/assignment')
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    expect(res.body.assignment).toBeNull();
  });

  it('GET /operator/assignments - should return empty list when no assignments', async () => {
    const res = await request(app)
      .get('/operator/assignments')
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    expect(res.body.assignments).toEqual([]);
  });

  it('POST /operator/assignments/:id/accept - should accept pending assignment', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'PENDING', currentTripState: 'ASSIGNED' });

    const res = await request(app)
      .post(`/operator/assignments/${assignment.id}/accept`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    expect(res.body.assignment.assignmentStatus).toBe('ACCEPTED');
    expect(res.body.assignment.currentTripState).toBe('ACCEPTED');
    expect(res.body.assignment.acceptedAt).toBeDefined();
  });

  it('POST /operator/assignments/:id/accept - should reject duplicate acceptance', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'PENDING', currentTripState: 'ASSIGNED' });

    // First acceptance
    await request(app)
      .post(`/operator/assignments/${assignment.id}/accept`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    // Second acceptance should fail
    const res = await request(app)
      .post(`/operator/assignments/${assignment.id}/accept`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(409);

    expect(res.body.code).toBe('CONFLICT');
  });

  it('POST /operator/assignments/:id/accept - should reject other operator', async () => {
    const otherOperator = await createTestUser({ email: 'other-op@test.com', role: 'AMBULANCE_OPERATOR' });
    const otherAmbulance = await createTestAmbulance({ callSign: 'AMB-002' });
    await createTestOperator(otherOperator.id, otherAmbulance.id);

    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: otherOperator.id, assignedAmbulanceId: otherAmbulance.id });
    const assignment = await createTestAssignment(emergency.id, otherOperator.id, otherAmbulance.id, { assignmentStatus: 'PENDING', currentTripState: 'ASSIGNED' });

    const otherToken = generateTestToken(operator.id, 'AMBULANCE_OPERATOR'); // Wrong operator

    await request(app)
      .post(`/operator/assignments/${assignment.id}/accept`)
      .set('Authorization', `Bearer ${otherToken}`)
      .expect(403);
  });

  it('POST /operator/assignments/:id/trip-state - should advance trip state', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'ACCEPTED', currentTripState: 'ACCEPTED' });

    const res = await request(app)
      .post(`/operator/assignments/${assignment.id}/trip-state`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ newState: 'EN_ROUTE_TO_PATIENT' })
      .expect(200);

    expect(res.body.assignment.currentTripState).toBe('EN_ROUTE_TO_PATIENT');
  });

  it('POST /operator/assignments/:id/trip-state - should reject invalid transition', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'ACCEPTED', currentTripState: 'ACCEPTED' });

    // Try to skip to COMPLETED
    const res = await request(app)
      .post(`/operator/assignments/${assignment.id}/trip-state`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ newState: 'COMPLETED' })
      .expect(400);

    expect(res.body.code).toBe('INVALID_TRANSITION');
  });

  it('POST /operator/assignments/:id/trip-state - should complete trip', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'ACCEPTED', currentTripState: 'ARRIVED_AT_HOSPITAL' });

    const res = await request(app)
      .post(`/operator/assignments/${assignment.id}/trip-state`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ newState: 'COMPLETED' })
      .expect(200);

    expect(res.body.assignment.currentTripState).toBe('COMPLETED');
    expect(res.body.assignment.completedAt).toBeDefined();

    // Check emergency status
    const statusRes = await request(app)
      .get(`/emergencies/${emergency.id}`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    expect(statusRes.body.emergency.status).toBe('COMPLETED');
  });

  it('GET /operator/assignment - should return current assignment after acceptance', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'PENDING', currentTripState: 'ASSIGNED' });

    await request(app)
      .post(`/operator/assignments/${assignment.id}/accept`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    const res = await request(app)
      .get('/operator/assignment')
      .set('Authorization', `Bearer ${operatorToken}`)
      .expect(200);

    expect(res.body.assignment).not.toBeNull();
    expect(res.body.assignment.id).toBe(assignment.id);
    expect(res.body.assignment.assignmentStatus).toBe('ACCEPTED');
  });

  it('POST /operator/assignments/:id/trip-state - should update patient visible status', async () => {
    const emergency = await createTestEmergency(patient.id, { status: 'AMBULANCE_ASSIGNED', assignedOperatorId: operator.id, assignedAmbulanceId: ambulance.id });
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, { assignmentStatus: 'ACCEPTED', currentTripState: 'ACCEPTED' });

    // Operator advances to EN_ROUTE_TO_PATIENT
    await request(app)
      .post(`/operator/assignments/${assignment.id}/trip-state`)
      .set('Authorization', `Bearer ${operatorToken}`)
      .send({ newState: 'EN_ROUTE_TO_PATIENT' })
      .expect(200);

    // Patient polls status
    const patientToken = generateTestToken(patient.id, 'PATIENT');
    const res = await request(app)
      .get(`/emergencies/${emergency.id}/poll`)
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(200);

    // Emergency status should reflect operator action
    expect(res.body.emergency.status).toBe('AMBULANCE_ASSIGNED');
  });
});

describe('Authorization', () => {
  let app: ReturnType<typeof createTestApp>;

  beforeEach(async () => {
    app = createTestApp();
  });

  it('should reject unauthenticated requests', async () => {
    await request(app)
      .get('/operator/assignment')
      .expect(401);
  });

  it('should reject patient accessing operator endpoints', async () => {
    const patient = await createTestUser({ email: 'patient@test.com', role: 'PATIENT' });
    const patientToken = generateTestToken(patient.id, 'PATIENT');

    await request(app)
      .get('/operator/assignment')
      .set('Authorization', `Bearer ${patientToken}`)
      .expect(403);
  });
});

describe('Optional-field contract', () => {
  let app: any;

  beforeEach(() => {
    app = createTestApp();
  });


  it('accepts a payload where optional fields are absent entirely', async () => {
    const patient = await createTestUser({ email: 'opt-absent@test.com', role: 'PATIENT' });
    const token = generateTestToken(patient.id, 'PATIENT');

    // The Flutter client omits absent optionals; both must be accepted.
    const res = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${token}`)
      .send({
        type: 'TRAUMA',
        assessment: {
          consciousness: 'YES',
          breathing: 'NORMAL',
          bleeding: 'NONE',
          ageGroup: 'ADULT'
        },
        location: {
          latitude: 22.7196,
          longitude: 75.8577
        }
      })
      .expect(201);

    expect(res.body.emergency.id).toBeDefined();
    const stored = await prisma.emergency.findUnique({
      where: { id: res.body.emergency.id },
    });
    expect(stored?.patientPhone).toBeNull();
    expect(stored?.notes).toBeNull();
  });

  it('accepts null for every optional field', async () => {
    const patient = await createTestUser({ email: 'opt-null@test.com', role: 'PATIENT' });
    const token = generateTestToken(patient.id, 'PATIENT');

    // A JSON client may send an explicit null for an optional field, which is
    // not a validation failure.
    await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${token}`)
      .send({
        type: 'TRAUMA',
        assessment: {
          consciousness: 'YES',
          breathing: 'NORMAL',
          bleeding: 'NONE',
          ageGroup: 'ADULT',
          additionalNotes: null
        },
        location: {
          latitude: 22.7196,
          longitude: 75.8577,
          landmark: null,
          accuracy: null
        },
        patientPhone: null,
        callerPhone: null,
        notes: null
      })
      .expect(201);
  });

  it('still validates required fields and enums', async () => {
    const patient = await createTestUser({ email: 'opt-required@test.com', role: 'PATIENT' });
    const token = generateTestToken(patient.id, 'PATIENT');

    // A null where a value is genuinely required must still fail.
    const res = await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${token}`)
      .send({
        type: 'TRAUMA',
        assessment: null,
        location: {
          latitude: 22.7196,
          longitude: 75.8577
        }
      })
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('still rejects an out-of-range coordinate', async () => {
    const patient = await createTestUser({ email: 'opt-range@test.com', role: 'PATIENT' });
    const token = generateTestToken(patient.id, 'PATIENT');

    await request(app)
      .post('/emergencies')
      .set('Authorization', `Bearer ${token}`)
      .send({
        type: 'TRAUMA',
        assessment: {
          consciousness: 'YES',
          breathing: 'NORMAL',
          bleeding: 'NONE',
          ageGroup: 'ADULT'
        },
        location: { latitude: 999, longitude: 75.8577 }
      })
      .expect(400);
  });

  it('accepts registration with an explicit null phone', async () => {
    await request(app)
      .post('/auth/register')
      .send({
        email: 'nullphone@test.com',
        password: 'password123',
        name: 'Null Phone',
        phone: null
      })
      .expect(201);
  });

  it('still requires a name on registration', async () => {
    // Optional means optional; required stays required.
    const res = await request(app)
      .post('/auth/register')
      .send({ email: 'nonullname@test.com', password: 'password123' })
      .expect(400);

    expect(res.body.details[0].field).toBe('body.name');
  });
});
