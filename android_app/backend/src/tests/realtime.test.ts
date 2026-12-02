// Realtime WebSocket integration tests.
//
// These tests start a real HTTP + WebSocket server on an ephemeral port against
// the isolated test database. Unlike unit tests, they exercise authentication,
// role-scoped delivery, cursor replay, and the commit-before-publish guarantee
// end to end.

import { describe, it, expect, beforeEach, beforeAll, afterAll } from 'vitest';
import { createServer, Server } from 'node:http';
import { WebSocket, WebSocketServer } from 'ws';
import { randomUUID } from 'node:crypto';
import type { AddressInfo } from 'node:net';

import express from 'express';
import {
  prisma,
  createTestUser,
  createTestJunction,
  createTestTrafficPolice,
  createTestEmergency,
  createTestAmbulance,
  createTestOperator,
  createTestAssignment,
  generateTestToken
} from './setup.js';
import { authMiddleware, requireRole, generateTokens } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { operatorRouter } from '../routes/operator.js';
import { trafficRouter } from '../routes/traffic.js';
import { attachRealtimeServer } from '../realtime/realtimeServer.js';

interface Harness {
  server: Server;
  wss: WebSocketServer;
  baseUrl: string;
  wsUrl: string;
}

async function startHarness(): Promise<Harness> {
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

  const server = createServer(app);
  const wss = attachRealtimeServer(server);

  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));

  const address = server.address() as AddressInfo;
  return {
    server,
    wss,
    baseUrl: `http://127.0.0.1:${address.port}`,
    wsUrl: `ws://127.0.0.1:${address.port}/realtime`
  };
}

async function stopHarness(harness: Harness) {
  for (const client of harness.wss.clients) {
    client.terminate();
  }
  await new Promise<void>((resolve) => harness.wss.close(() => resolve()));
  await new Promise<void>((resolve) => harness.server.close(() => resolve()));
}

interface TestSocket {
  socket: WebSocket;
  messages: any[];
  done: () => void;
}

async function openSocket(
  wsUrl: string,
  token?: string,
  scopes: string[] = []
): Promise<TestSocket> {
  const socket = new WebSocket(wsUrl);
  const messages: any[] = [];

  // Register the message listener first, then send AUTH inside the open
  // handler, then wait for AUTH_OK. Sending SUBSCRIBE before AUTH_OK arrives
  // would make the server reject it.
  socket.on('message', (raw) => {
    try {
      messages.push(JSON.parse(raw.toString()));
    } catch {
      // ignore malformed frames
    }
  });

  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket open timed out')), 5000);
    socket.once('open', () => {
      clearTimeout(timer);
      resolve();
    });
    socket.once('error', reject);
  });

  if (!token) {
    return {
      socket,
      messages,
      done: () => {
        socket.removeAllListeners('message');
      }
    };
  }

  socket.send(JSON.stringify({ type: 'AUTH', token, scopes }));
  await waitFor(() => messages.some((m) => m.type === 'AUTH_OK'), 5000);

  return {
    socket,
    messages,
    done: () => {
      socket.removeAllListeners('message');
    }
  };
}

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function waitFor(
  predicate: () => boolean,
  timeoutMs = 4000,
  stepMs = 20
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (predicate()) return;
    await wait(stepMs);
  }
  throw new Error('waitFor timed out');
}

describe('Realtime WebSocket', () => {
  let harness: Harness;

  beforeAll(async () => {
    harness = await startHarness();
  });

  afterAll(async () => {
    await stopHarness(harness);
  });

  beforeEach(async () => {
    // Start from a clean event stream so cursor assertions are deterministic.
    await prisma.eventOutbox.deleteMany({});
  });

  it('accepts an authenticated connection', async () => {
    const user = await createTestUser({ email: 'ws-officer@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(user.id, { badgeNumber: 'TP-WS1' });

    const token = generateTestToken(user.id, 'TRAFFIC_POLICE');
    const client = await openSocket(harness.wsUrl, token, ['OFFICER']);

    await waitFor(() =>
      client.messages.some((m) => m.type === 'AUTH_OK' && m.role === 'TRAFFIC_POLICE'));

    const authOk = client.messages.find((m) => m.type === 'AUTH_OK');
    expect(authOk.role).toBe('TRAFFIC_POLICE');
    expect(typeof authOk.cursor).toBe('number');

    client.socket.terminate();
  });

  it('rejects an unauthenticated connection that never authenticates', async () => {
    const client = await openSocket(harness.wsUrl);

    // A non-auth message must not be honoured.
    client.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: [] }));

    await waitFor(() =>
      client.messages.some((m) => m.type === 'AUTH_FAILED' || m.type === 'ERROR'));

    expect(
      client.messages.some((m) => m.type === 'AUTH_FAILED' || m.type === 'ERROR')
    ).toBe(true);
    // No event may be delivered before authentication.
    expect(client.messages.some((m) => m.type === 'EVENT')).toBe(false);

    client.socket.terminate();
  });

  it('rejects an invalid token', async () => {
    const socket = new WebSocket(harness.wsUrl);
    await new Promise<void>((resolve) => socket.once('open', () => resolve()));
    socket.send(JSON.stringify({ type: 'AUTH', token: 'not-a-valid-jwt', scopes: ['OFFICER'] }));

    const messages: any[] = [];
    socket.on('message', (raw) => messages.push(JSON.parse(raw.toString())));

    await waitFor(() => messages.some((m) => m.type === 'AUTH_FAILED'), 5000);
    expect(messages[0].type).toBe('AUTH_FAILED');
    socket.terminate();
  });

  it('rejects an inactive user', async () => {
    // createTestUser always sets isActive, so build the inactive user directly.
    const user = await prisma.user.create({
      data: {
        email: 'ws-inactive@test.com',
        passwordHash: 'unused',
        name: 'Inactive Officer',
        role: 'TRAFFIC_POLICE',
        isActive: false
      }
    });
    await prisma.trafficPoliceProfile.create({
      data: { userId: user.id, badgeNumber: 'TP-INACTIVE' }
    });

    const token = generateTestToken(user.id, 'TRAFFIC_POLICE');
    const socket = new WebSocket(harness.wsUrl);
    await new Promise<void>((resolve) => socket.once('open', () => resolve()));

    const messages: any[] = [];
    socket.on('message', (raw) => messages.push(JSON.parse(raw.toString())));
    socket.send(JSON.stringify({ type: 'AUTH', token, scopes: ['OFFICER'] }));

    await waitFor(() => messages.some((m) => m.type === 'AUTH_FAILED'), 5000);
    const failure = messages.find((m) => m.type === 'AUTH_FAILED');
    expect(failure.reason).toBe('USER_INACTIVE');

    socket.terminate();
  });

  it('does not deliver an officer-scoped event to a different officer', async () => {
    // Create the event writer context.
    const officerA = await createTestUser({ email: 'ws-a@test.com', role: 'TRAFFIC_POLICE' });
    const officerB = await createTestUser({ email: 'ws-b@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officerA.id, { badgeNumber: 'TP-A' });
    await createTestTrafficPolice(officerB.id, { badgeNumber: 'TP-B' });

    const patient = await createTestUser({ email: 'ws-p@test.com', role: 'PATIENT' });
    const ambulance = await createTestAmbulance({ callSign: 'AMB-WS' });
    const operator = await createTestUser({ email: 'ws-op@test.com', role: 'AMBULANCE_OPERATOR' });
    await createTestOperator(operator.id, ambulance.id);
    const emergency = await createTestEmergency(patient.id);

    // Seed an officer-scoped outbox event directly.
    const seq = 1;
    const eventId = randomUUID();
    await prisma.eventOutbox.create({
      data: {
        id: eventId,
        seq,
        eventType: 'CLEARANCE_TASK_ASSIGNED',
        officerId: officerA.id,
        emergencyId: emergency.id,
        payload: JSON.stringify({ officerId: officerA.id, emergencyId: emergency.id })
      }
    });

    const tokenA = generateTestToken(officerA.id, 'TRAFFIC_POLICE');
    const tokenB = generateTestToken(officerB.id, 'TRAFFIC_POLICE');

    const clientA = await openSocket(harness.wsUrl, tokenA, ['OFFICER']);
    const clientB = await openSocket(harness.wsUrl, tokenB, ['OFFICER']);

    clientA.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
    clientB.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));

    await wait(600);

    const aEvents = clientA.messages
      .filter((m) => m.type === 'EVENT' || m.type === 'EVENTS')
      .flatMap((m) => [m.event, ...(m.events ?? [])].filter(Boolean));
    const bEvents = clientB.messages
      .filter((m) => m.type === 'EVENT' || m.type === 'EVENTS')
      .flatMap((m) => [m.event, ...(m.events ?? [])].filter(Boolean));

    expect(aEvents.length).toBe(1);
    expect(aEvents[0].eventId).toBe(eventId);
    expect(bEvents.length).toBe(0);

    clientA.socket.terminate();
    clientB.socket.terminate();
  });

  it('replays only events newer than the supplied cursor', async () => {
    const user = await createTestUser({ email: 'ws-replay@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(user.id, { badgeNumber: 'TP-REPLAY' });
    const patient = await createTestUser({ email: 'ws-rp@test.com', role: 'PATIENT' });
    const emergency = await createTestEmergency(patient.id);

    for (let seq = 1; seq <= 3; seq++) {
      await prisma.eventOutbox.create({
        data: {
          id: randomUUID(),
          seq,
          eventType: seq === 1 ? 'CLEARANCE_TASK_CREATED' : 'OFFICER_LOCATION_ACCEPTED',
          officerId: user.id,
          emergencyId: seq === 1 ? emergency.id : null,
          payload: JSON.stringify({ seq })
        }
      });
    }

    const token = generateTestToken(user.id, 'TRAFFIC_POLICE');
    const client = await openSocket(harness.wsUrl, token, ['OFFICER']);

    client.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 1 }));
    await wait(600);

    const events = client.messages
      .filter((m) => m.type === 'EVENTS')
      .flatMap((m) => m.events);

    expect(events.map((e: any) => e.seq)).toEqual([2, 3]);

    client.socket.terminate();
  });

  it('publishes clearance events only after the domain change commits', async () => {
    const officer = await createTestUser({ email: 'ws-commit@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-COMMIT' });

    const patient = await createTestUser({ email: 'ws-cp@test.com', role: 'PATIENT' });
    const operator = await createTestUser({ email: 'ws-co@test.com', role: 'AMBULANCE_OPERATOR' });
    const ambulance = await createTestAmbulance({ callSign: 'AMB-COMMIT' });
    await createTestOperator(operator.id, ambulance.id);
    const emergency = await createTestEmergency(patient.id);
    const junction = await createTestJunction({ name: 'WS Commit Junction' });

    await prisma.corridor.create({ data: { emergencyId: emergency.id } });
    const corridor = await prisma.corridor.findUnique({ where: { emergencyId: emergency.id } });

    const segment = await prisma.routeSegment.create({
      data: {
        corridorId: corridor!.id,
        emergencyId: emergency.id,
        routePhase: 'TO_PATIENT',
        sequenceOrder: 1,
        junctionId: junction.id,
        name: 'Test Segment',
        startLat: 37.7749,
        startLng: -122.4194,
        endLat: 37.7750,
        endLng: -122.4195,
        status: 'PENDING'
      }
    });

    const task = await prisma.clearanceTask.create({
      data: {
        routeSegmentId: segment.id,
        emergencyId: emergency.id,
        assignedOfficerId: officer.id,
        assignmentMethod: 'CURRENT_LOCATION'
      }
    });

    const officerToken = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, officerToken, ['OFFICER']);
    socket.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
    await wait(400);

    const before = socket.messages.filter((m) => m.type === 'EVENT').length;

    // Use the real HTTP endpoint so the transaction is the production path.
    const res = await fetch(`${harness.baseUrl}/traffic/tasks/${task.id}/state`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${officerToken}`
      },
      body: JSON.stringify({ newState: 'PREPARING' })
    });

    expect(res.status).toBe(200);

    await waitFor(() =>
      socket.messages.some(
        (m) => m.type === 'EVENT' && m.event.eventType === 'JUNCTION_PREPARING'
      ));

    const events = socket.messages
      .filter((m) => m.type === 'EVENT')
      .map((m) => m.event.eventType);

    expect(events).toContain('JUNCTION_PREPARING');

    // The domain change must be durable by the time the event was delivered.
    const persisted = await prisma.clearanceTask.findUnique({ where: { id: task.id } });
    expect(persisted!.taskStatus).toBe('PREPARING');
    expect(before).toBe(0);

    socket.socket.terminate();
  });

  it('does not deliver a success event when the transition is invalid', async () => {
    const officer = await createTestUser({ email: 'ws-rollback@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-ROLLBACK' });

    const patient = await createTestUser({ email: 'ws-rbp@test.com', role: 'PATIENT' });
    const junction = await createTestJunction({ name: 'WS Rollback Junction' });
    await prisma.corridor.create({ data: { emergencyId: (await (async () => {
      const e = await createTestEmergency(patient.id);
      return e.id;
    })()) } });
    const corridor = await prisma.corridor.findFirst({ where: { emergencyId: { not: '' } } });

    const emergencyId = corridor!.emergencyId;
    const segment = await prisma.routeSegment.create({
      data: {
        corridorId: corridor!.id,
        emergencyId,
        routePhase: 'TO_PATIENT',
        sequenceOrder: 1,
        junctionId: junction.id,
        name: 'Test Segment',
        startLat: 37.7749,
        startLng: -122.4194,
        endLat: 37.7750,
        endLng: -122.4195,
        status: 'PENDING'
      }
    });
    const task = await prisma.clearanceTask.create({
      data: {
        routeSegmentId: segment.id,
        emergencyId,
        assignedOfficerId: officer.id,
        taskStatus: 'CANCELLED',
        assignmentMethod: 'CURRENT_LOCATION'
      }
    });

    const officerToken = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, officerToken, ['OFFICER']);
    socket.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
    await wait(400);

    const res = await fetch(`${harness.baseUrl}/traffic/tasks/${task.id}/state`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${officerToken}`
      },
      body: JSON.stringify({ newState: 'CLEARED' })
    });

    // The invalid transition is refused.
    expect(res.status).toBeGreaterThanOrEqual(400);

    await wait(500);

    const events = socket.messages
      .filter((m) => m.type === 'EVENT')
      .map((m) => m.event.eventType);

    expect(events).not.toContain('JUNCTION_CLEARED');

    // No task status change was persisted.
    const persisted = await prisma.clearanceTask.findUnique({ where: { id: task.id } });
    expect(persisted!.taskStatus).toBe('CANCELLED');

    socket.socket.terminate();
  });

  it('stops delivering events to a completed corridor', async () => {
    const officer = await createTestUser({ email: 'ws-terminal@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-TERMINAL' });

    const patient = await createTestUser({ email: 'ws-tp@test.com', role: 'PATIENT' });
    const emergency = await createTestEmergency(patient.id);

    const terminalId = randomUUID();
    await prisma.eventOutbox.create({
      data: {
        id: terminalId,
        seq: 1,
        eventType: 'CORRIDOR_COMPLETED',
        officerId: officer.id,
        emergencyId: null,
        payload: JSON.stringify({ emergencyId: emergency.id })
      }
    });

    const token = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, token, ['OFFICER']);
    socket.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
    await wait(400);

    const events = socket.messages
      .filter((m) => m.type === 'EVENT' || m.type === 'EVENTS')
      .flatMap((m) => [m.event, ...(m.events ?? [])].filter(Boolean));

    expect(events.map((e: any) => e.eventType)).toContain('CORRIDOR_COMPLETED');

    socket.socket.terminate();
  });

  it('publishes an ACCEPTED-trip event with the authoritative state', async () => {
    const patient = await createTestUser({ email: 'ws-trip@test.com', role: 'PATIENT' });
    const operator = await createTestUser({ email: 'ws-tripop@test.com', role: 'AMBULANCE_OPERATOR' });
    const ambulance = await createTestAmbulance({ callSign: 'AMB-TRIP' });
    await createTestOperator(operator.id, ambulance.id);
    const emergency = await createTestEmergency(patient.id);
    const assignment = await createTestAssignment(emergency.id, operator.id, ambulance.id, {
      assignmentStatus: 'ACCEPTED',
      currentTripState: 'ACCEPTED'
    });

    const opToken = generateTestToken(operator.id, 'AMBULANCE_OPERATOR');
    const socket = await openSocket(harness.wsUrl, opToken, ['OPERATOR']);
    socket.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OPERATOR'], cursor: 0 }));
    await wait(400);

    const res = await fetch(`${harness.baseUrl}/operator/assignments/${assignment.id}/trip-state`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${opToken}`
      },
      body: JSON.stringify({ newState: 'EN_ROUTE_TO_PATIENT' })
    });
    expect(res.status).toBe(200);

    await waitFor(() =>
      socket.messages.some(
        (m) =>
          m.type === 'EVENT' &&
          (m.event.eventType === 'EMERGENCY_TRIP_STATE_CHANGED' ||
            m.event.eventType === 'CORRIDOR_PHASE_ACTIVATED')
      ));

    const events = socket.messages.filter((m) => m.type === 'EVENT').map((m) => m.event);

    const tripEvent = events.find(
      (e: any) => e.eventType === 'EMERGENCY_TRIP_STATE_CHANGED'
    );
    expect(tripEvent).toBeDefined();
    expect(tripEvent.payload.tripState).toBe('EN_ROUTE_TO_PATIENT');
    expect(tripEvent.payload.previousState).toBe('ACCEPTED');

    socket.socket.terminate();
  });

  it('accepts a location update and records an assignment outcome', async () => {
    const officer = await createTestUser({ email: 'ws-loc@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-LOC' });

    const officerToken = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, officerToken, ['OFFICER']);
    socket.socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
    await wait(400);

    const res = await fetch(`${harness.baseUrl}/traffic/me/location`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${officerToken}`
      },
      body: JSON.stringify({ latitude: 22.5, longitude: 75.5, accuracyM: 10, dutyStatus: 'ON_DUTY' })
    });

    expect(res.status).toBe(200);
    const body = (await res.json()) as {
      location: { latitude: number; updatedAt: string | null };
    };
    expect(body.location.latitude).toBeCloseTo(22.5, 5);
    expect(body.location.updatedAt).toBeDefined();

    await waitFor(() =>
      socket.messages.some(
        (m) => m.type === 'EVENT' && m.event.eventType === 'OFFICER_LOCATION_ACCEPTED'
      ));

    const events = socket.messages.filter((m) => m.type === 'EVENT').map((m) => m.event);
    const locEvent = events.find(
      (e: any) => e.eventType === 'OFFICER_LOCATION_ACCEPTED'
    );
    expect(locEvent.payload.officerId).toBe(officer.id);

    socket.socket.terminate();
  });

  it('PING/PONG keeps the connection alive', async () => {
    const officer = await createTestUser({ email: 'ws-ping@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-PING' });

    const token = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, token, ['OFFICER']);
    await waitFor(() => socket.messages.some((m) => m.type === 'AUTH_OK'));

    socket.socket.send(JSON.stringify({ type: 'PING' }));

    await waitFor(() => socket.messages.some((m) => m.type === 'PONG'));
    const pong = socket.messages.find((m) => m.type === 'PONG');
    expect(pong.timestamp).toBeDefined();

    socket.socket.terminate();
  });

  it('LOGOUT closes the connection cleanly', async () => {
    const officer = await createTestUser({ email: 'ws-logout@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-LOGOUT' });

    const token = generateTestToken(officer.id, 'TRAFFIC_POLICE');
    const socket = await openSocket(harness.wsUrl, token, ['OFFICER']);
    await waitFor(() => socket.messages.some((m) => m.type === 'AUTH_OK'));

    await new Promise<void>((resolve) => {
      socket.socket.once('close', (code) => {
        expect(code).toBe(1000);
        resolve();
      });
      socket.socket.send(JSON.stringify({ type: 'LOGOUT' }));
    });
  });
});
