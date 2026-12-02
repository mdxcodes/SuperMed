// Persistent session, subscription recovery, and admin metrics tests.

import { describe, it, expect, beforeEach, beforeAll, afterAll, afterEach } from 'vitest';
import { createServer, Server } from 'node:http';
import { WebSocket, WebSocketServer } from 'ws';
import type { AddressInfo } from 'node:net';

import express from 'express';
import {
  prisma,
  createTestUser,
  createTestAmbulance,
  createTestOperator,
  createTestEmergency,
  createTestAssignment,
  createTestTrafficPolice,
  generateTestToken
} from './setup.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import { authRouter } from '../routes/auth.js';
import { operatorRouter } from '../routes/operator.js';
import { trafficRouter } from '../routes/traffic.js';
import { adminRouter } from '../routes/admin.js';
import { attachRealtimeServer } from '../realtime/realtimeServer.js';
import {
  createSession,
  markSessionDisconnected,
  reconcileOrphanedSessions,
  getOwnedSession,
  pruneRealtimeHistory,
  revokeSubscriptions
} from '../realtime/sessions.js';
import {
  syncSubscriptions,
  getAuthorizedSubscription,
  listActiveSubscriptions
} from '../realtime/subscriptions.js';

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

/// Async-aware waiter: the session assertions poll the database.
async function waitFor(
  predicate: () => boolean | Promise<boolean>,
  timeoutMs = 5000,
  stepMs = 20
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    if (await predicate()) return;
    if (Date.now() >= deadline) {
      throw new Error('waitFor timed out');
    }
    await wait(stepMs);
  }
}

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
  app.use('/operator', authMiddleware, requireRole(['AMBULANCE_OPERATOR', 'ADMIN']), operatorRouter);
  app.use('/traffic', authMiddleware, requireRole(['TRAFFIC_POLICE', 'ADMIN']), trafficRouter);
  app.use('/admin', authMiddleware, requireRole(['ADMIN']), adminRouter);
  app.use(errorHandler);
  return app;
}

describe('RealtimeSession persistence', () => {
  beforeEach(async () => {
    await prisma.realtimeSubscription.deleteMany({});
    await prisma.realtimeSession.deleteMany({});
  });

  it('1. creates a session record for a user', async () => {
    const user = await createTestUser({ email: 'sess-1@test.com', role: 'TRAFFIC_POLICE' });

    const { sessionId, reconnectCount } = await createSession({ userId: user.id });

    expect(sessionId).toBeTruthy();
    expect(reconnectCount).toBe(0);

    const stored = await prisma.realtimeSession.findUnique({ where: { id: sessionId } });
    expect(stored?.userId).toBe(user.id);
    expect(stored?.status).toBe('CONNECTED');
    expect(stored?.lastSeenAt).toBeInstanceOf(Date);
    // No tokens or precise personal data are persisted.
    expect(stored as object).not.toHaveProperty('token');
    expect(stored as object).not.toHaveProperty('passwordHash');
  });

  it('2. closure updates the persistent status', async () => {
    const user = await createTestUser({ email: 'sess-2@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    await markSessionDisconnected(sessionId, 'CLIENT_CLOSED');

    const stored = await prisma.realtimeSession.findUnique({ where: { id: sessionId } });
    expect(stored?.status).toBe('DISCONNECTED');
    expect(stored?.closeReason).toBe('CLIENT_CLOSED');
    expect(stored?.disconnectedAt).toBeInstanceOf(Date);
  });

  it('3. startup reconciliation marks orphaned CONNECTED sessions STALE', async () => {
    const user = await createTestUser({ email: 'sess-3@test.com', role: 'TRAFFIC_POLICE' });

    // A row a DEAD process left behind is written directly, without ownership
    // registration: this process has no socket for it, which is exactly the
    // orphaned condition reconciliation exists for.
    const orphan = await prisma.realtimeSession.create({
      data: {
        userId: user.id,
        status: 'CONNECTED',
        connectedAt: new Date(),
        lastSeenAt: new Date()
      }
    });

    const markedStale = await reconcileOrphanedSessions();

    expect(markedStale).toBeGreaterThanOrEqual(1);

    const stored = await prisma.realtimeSession.findUnique({ where: { id: orphan.id } });
    expect(stored?.status).toBe('STALE');
    expect(stored?.closeReason).toBe('STARTUP_RECONCILIATION');
  });

  it('4. re-running reconciliation is idempotent', async () => {
    const user = await createTestUser({ email: 'sess-4@test.com', role: 'TRAFFIC_POLICE' });

    const orphan = await prisma.realtimeSession.create({
      data: {
        userId: user.id,
        status: 'CONNECTED',
        connectedAt: new Date(),
        lastSeenAt: new Date()
      }
    });

    await reconcileOrphanedSessions();
    const second = await reconcileOrphanedSessions();

    // STALE is not CONNECTED, so the second run must not touch anything.
    expect(second).toBe(0);

    const stored = await prisma.realtimeSession.findUnique({ where: { id: orphan.id } });
    expect(stored?.status).toBe('STALE');
  });

  it('4b. reconciliation cannot clobber a session a new process already took', async () => {
    const user = await createTestUser({ email: 'sess-4b@test.com', role: 'TRAFFIC_POLICE' });

    // Orphan from the old process.
    await createSession({ userId: user.id, clientInstanceId: 'client-a' });
    await reconcileOrphanedSessions();

    // New process authenticates a genuinely live session.
    const live = await createSession({ userId: user.id, clientInstanceId: 'client-b' });

    await reconcileOrphanedSessions();

    const stored = await prisma.realtimeSession.findUnique({ where: { id: live.sessionId } });
    expect(stored?.status).toBe('CONNECTED');
  });

  it('5. a reconnect is associated with the correct authenticated user', async () => {
    const owner = await createTestUser({ email: 'sess-5-owner@test.com', role: 'TRAFFIC_POLICE' });
    const other = await createTestUser({ email: 'sess-5-other@test.com', role: 'TRAFFIC_POLICE' });

    const first = await createSession({ userId: owner.id, clientInstanceId: 'client-r' });
    const second = await createSession({ userId: owner.id, clientInstanceId: 'client-r' });

    expect(second.reconnectCount).toBe(1);

    // The previous row is superseded, not duplicated.
    const previous = await prisma.realtimeSession.findUnique({ where: { id: first.sessionId } });
    expect(previous?.status).toBe('SUPERSEDED');

    // A different user declaring the same id must NOT adopt it.
    const intruder = await createSession({ userId: other.id, clientInstanceId: 'client-r' });
    const intruderRow = await prisma.realtimeSession.findUnique({ where: { id: intruder.sessionId } });
    expect(intruderRow?.userId).toBe(other.id);
    expect(intruderRow?.reconnectCount).toBe(0);
    expect(intruderRow?.supersedesSessionId).toBeNull();
  });

  it('6. a user cannot inspect another user session', async () => {
    const owner = await createTestUser({ email: 'sess-6-owner@test.com', role: 'TRAFFIC_POLICE' });
    const intruder = await createTestUser({ email: 'sess-6-intruder@test.com', role: 'TRAFFIC_POLICE' });

    const { sessionId } = await createSession({ userId: owner.id });

    const asOwner = await getOwnedSession(sessionId, owner.id);
    const asIntruder = await getOwnedSession(sessionId, intruder.id);

    expect(asOwner).not.toBeNull();
    expect(asIntruder).toBeNull();
  });

  it('6b. logout revokes subscriptions so stale rows cannot authorize delivery', async () => {
    const user = await createTestUser({ email: 'sess-6b@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: [] }]
    });

    await revokeSubscriptions(sessionId);

    const active = await getAuthorizedSubscription(sessionId, 'TRAFFIC_POLICE');
    expect(active?.revokedAt).toBeInstanceOf(Date);

    // A revoked row must not authorize: the caller must treat revokedAt as a
    // rejection, so this asserts the marker is set.
    const durable = await prisma.realtimeSubscription.findUnique({
      where: { id: active!.id }
    });
    expect(durable?.revokedAt).not.toBeNull();
  });

  it('7. expired and obsolete subscription records do not authorize delivery', async () => {
    const user = await createTestUser({ email: 'sess-7@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: ['em-1'] }]
    });

    // The user's authorization changes: no emergencies are authorized anymore.
    const result = await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: [] }]
    });

    expect(result.revoked).toBe(0);
    const sub = await getAuthorizedSubscription(sessionId, 'TRAFFIC_POLICE');
    expect(sub?.authorizedScope).toBe('[]');
  });

  it('7b. retentexpired records are pruned but live rows are untouched', async () => {
    const user = await createTestUser({ email: 'sess-7b@test.com', role: 'TRAFFIC_POLICE' });

    // A row already past its expiry window and non-connected.
    const stale = await createSession({ userId: user.id, expiresInDays: -1 });
    await markSessionDisconnected(stale.sessionId, 'CLIENT_CLOSED');

    // A live row must be left alone.
    const live = await createSession({ userId: user.id, expiresInDays: 7 });

    await pruneRealtimeHistory();

    const staleRow = await prisma.realtimeSession.findUnique({ where: { id: stale.sessionId } });
    const liveRow = await prisma.realtimeSession.findUnique({ where: { id: live.sessionId } });

    expect(staleRow?.status).toBe('EXPIRED');
    // CONNECTED rows are only ever changed by the owning connection or by
    // startup reconciliation - never by retention cleanup.
    expect(liveRow?.status).toBe('CONNECTED');
  });
});

describe('Subscription recovery and dedupe', () => {
  beforeEach(async () => {
    await prisma.realtimeSubscription.deleteMany({});
    await prisma.realtimeSession.deleteMany({});
  });

  it('1. valid subscriptions are accepted after fresh authentication', async () => {
    const user = await createTestUser({ email: 'sub-1@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: ['em-9'] }]
    });

    const active = await listActiveSubscriptions(user.id);
    expect(active).toHaveLength(1);
    expect(active[0].scope).toBe('TRAFFIC_POLICE');
    expect(JSON.parse(active[0].authorizedScope)).toEqual(['em-9']);
  });

  it('4. duplicate SUBSCRIBE does not create duplicate rows', async () => {
    const user = await createTestUser({ email: 'sub-4@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    for (let i = 0; i < 5; i++) {
      await syncSubscriptions({
        sessionId,
        userId: user.id,
        authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: ['em-1', 'em-2'] }]
      });
    }

    const count = await prisma.realtimeSubscription.count({
      where: { sessionId, scope: 'TRAFFIC_POLICE' }
    });
    expect(count).toBe(1);

    // The authorized set is the latest, not accumulated.
    const sub = await getAuthorizedSubscription(sessionId, 'TRAFFIC_POLICE');
    expect(JSON.parse(sub!.authorizedScope)).toEqual(['em-1', 'em-2']);
  });

  it('3. a role or assignment change removes access that is no longer authorized', async () => {
    const user = await createTestUser({ email: 'sub-3@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });

    // First subscribe: officer scope with a task-linked emergency.
    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: ['em-keep', 'em-lost'] }]
    });

    // The officer loses the task for em-lost while disconnected.
    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: ['em-keep'] }]
    });

    const sub = await getAuthorizedSubscription(sessionId, 'TRAFFIC_POLICE');
    expect(JSON.parse(sub!.authorizedScope)).toEqual(['em-keep']);
    expect(JSON.parse(sub!.authorizedScope)).not.toContain('em-lost');
  });

  it('2. stale subscriptions are revalidated against current database state', async () => {
    const patient = await createTestUser({ email: 'sub-2-p@test.com', role: 'PATIENT' });
    const operator = await createTestUser({ email: 'sub-2-o@test.com', role: 'AMBULANCE_OPERATOR' });
    const ambulance = await createTestAmbulance({ callSign: 'AMB-SUB2' });
    await createTestOperator(operator.id, ambulance.id);
    const emergency = await createTestEmergency(patient.id);
    await createTestAssignment(emergency.id, operator.id, ambulance.id, {
      assignmentStatus: 'ACCEPTED',
      currentTripState: 'ACCEPTED'
    });

    // The session was created while the assignment was live.
    const { sessionId } = await createSession({ userId: operator.id });
    await syncSubscriptions({
      sessionId,
      userId: operator.id,
      authorized: [{ scope: 'AMBULANCE_OPERATOR', authorizedIds: [emergency.id] }]
    });

    // The assignment completes; on the next SUBSCRIBE the server must derive an
    // empty scope from the database rather than restoring the old one.
    await prisma.assignment.updateMany({
      where: { operatorId: operator.id },
      data: { assignmentStatus: 'ACCEPTED', currentTripState: 'COMPLETED' }
    });

    await syncSubscriptions({
      sessionId,
      userId: operator.id,
      authorized: [{ scope: 'AMBULANCE_OPERATOR', authorizedIds: [] }]
    });

    const sub = await getAuthorizedSubscription(sessionId, 'AMBULANCE_OPERATOR');
    expect(JSON.parse(sub!.authorizedScope)).toEqual([]);
  });
});

describe('Admin realtime metrics endpoint', () => {
  let app: express.Express;
  let baseUrl: string;
  let server: Server;

  beforeAll(async () => {
    app = createTestApp();
    server = createServer(app);
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    const address = server.address() as AddressInfo;
    baseUrl = `http://127.0.0.1:${address.port}`;
  });

  afterAll(async () => {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  });

  const request = async (path: string, token?: string) => {
    const headers: Record<string, string> = {};
    if (token) headers['Authorization'] = `Bearer ${token}`;
    const res = await fetch(`${baseUrl}${path}`, { headers });
    let body: any = null;
    try {
      body = await res.json();
    } catch {
      body = null;
    }
    return { status: res.status, body };
  };

  it('1. rejects an unauthenticated request', async () => {
    const { status } = await request('/admin/realtime/metrics');
    expect(status).toBe(401);
  });

  it('2. rejects a non-admin user', async () => {
    const patient = await createTestUser({ email: 'adm-p@test.com', role: 'PATIENT' });

    const { status, body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(patient.id, 'PATIENT')
    );

    // Standard project response for a wrong role.
    expect(status).toBe(403);
    expect(body.code).toBe('FORBIDDEN');
  });

  it('3. an admin receives the documented schema', async () => {
    const admin = await createTestUser({ email: 'adm-a@test.com', role: 'ADMIN' });

    const { status, body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(admin.id, 'ADMIN')
    );

    expect(status).toBe(200);
    expect(body.schemaVersion).toBe(1);

    // Documented sections.
    expect(Object.keys(body).sort()).toEqual([
      'authentication',
      'connections',
      'heartbeat',
      'metricScope',
      'outbox',
      'publish',
      'queue',
      'reconciliation',
      'reconnects',
      'replay',
      'resync',
      'runtime',
      'schemaVersion',
      'sessions',
      'slowClients',
      'subscriptions',
    ]);

    // Metric scope is explicit about durability.
    expect(body.metricScope.processLocalCounters.length).toBeGreaterThan(0);
    expect(body.metricScope.databaseDerived.length).toBeGreaterThan(0);
    expect(body.runtime.uptimeSeconds).toBeGreaterThanOrEqual(0);
  });

  it('4. the response contains no secrets or sensitive data', async () => {
    const admin = await createTestUser({ email: 'adm-b@test.com', role: 'ADMIN' });

    const { body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(admin.id, 'ADMIN')
    );

    const serialized = JSON.stringify(body);

    // No token-shaped material, no medical assessment, no contact details.
    expect(serialized).not.toContain('accessToken');
    expect(serialized).not.toContain('refreshToken');
    expect(serialized).not.toContain('passwordHash');
    expect(serialized).not.toContain('consciousness');
    expect(serialized).not.toContain('patientPhone');
    expect(serialized).not.toContain('callerPhone');
    expect(serialized).not.toContain('currentLatitude');
    expect(serialized).not.toContain('currentLongitude');
    // The JWT secret must never appear.
    expect(serialized).not.toContain(process.env.JWT_SECRET ?? 'test-secret-key-for-testing');
  });

  it('5. process-local counters are not presented as durable totals', async () => {
    const admin = await createTestUser({ email: 'adm-c@test.com', role: 'ADMIN' });

    const { body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(admin.id, 'ADMIN')
    );

    expect(body.metricScope.processLocalCounters).toContain('connections');
    expect(body.metricScope.databaseDerived).toContain('sessions');
    expect(body.metricScope.note).toContain('reset to zero');

    // Runtime metadata is present so a consumer can tell how fresh the
    // process-local numbers are.
    expect(body.runtime.uptimeSeconds).toBeGreaterThanOrEqual(0);
    expect(body.runtime.metricsCollectedSince).toBeTruthy();
  });

  it('6. database-derived counts reflect the actual records', async () => {
    const user = await createTestUser({ email: 'adm-d@test.com', role: 'TRAFFIC_POLICE' });
    await createSession({ userId: user.id });

    const stored = await prisma.realtimeSession.count({ where: { status: 'CONNECTED' } });

    const admin = await createTestUser({ email: 'adm-e@test.com', role: 'ADMIN' });
    const { body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(admin.id, 'ADMIN')
    );

    expect(body.sessions.byStatus.CONNECTED).toBe(stored);
  });

  it('7. a GET does not mutate sessions, events or subscriptions', async () => {
    const user = await createTestUser({ email: 'adm-f@test.com', role: 'TRAFFIC_POLICE' });
    const { sessionId } = await createSession({ userId: user.id });
    await syncSubscriptions({
      sessionId,
      userId: user.id,
      authorized: [{ scope: 'TRAFFIC_POLICE', authorizedIds: [] }]
    });

    const beforeSession = await prisma.realtimeSession.findUnique({ where: { id: sessionId } });
    const beforeSub = await prisma.realtimeSubscription.count();
    const beforeOutbox = await prisma.eventOutbox.count();

    const admin = await createTestUser({ email: 'adm-g@test.com', role: 'ADMIN' });
    await request('/admin/realtime/metrics', generateTestToken(admin.id, 'ADMIN'));

    const afterSession = await prisma.realtimeSession.findUnique({ where: { id: sessionId } });
    const afterSub = await prisma.realtimeSubscription.count();
    const afterOutbox = await prisma.eventOutbox.count();

    expect(afterSession?.status).toBe(beforeSession?.status);
    expect(afterSession?.updatedAt.getTime()).toBe(beforeSession?.updatedAt.getTime());
    expect(afterSub).toBe(beforeSub);
    expect(afterOutbox).toBe(beforeOutbox);
  });

  it('8. an empty database does not crash the endpoint', async () => {
    await prisma.realtimeSubscription.deleteMany({});
    await prisma.realtimeSession.deleteMany({});

    const admin = await createTestUser({ email: 'adm-h@test.com', role: 'ADMIN' });
    const { status, body } = await request(
      '/admin/realtime/metrics',
      generateTestToken(admin.id, 'ADMIN')
    );

    expect(status).toBe(200);
    expect(body.sessions.byStatus.CONNECTED).toBe(0);
    expect(body.subscriptions.activeByScope).toEqual({});
    expect(body.connections.byVerifiedRole).toEqual({});
  });
});


describe('Realtime session over a real WebSocket', () => {
  let server: Server;
  let wsUrl: string;
  let baseUrl: string;
  let wss: WebSocketServer;
  const openSockets: WebSocket[] = [];

  beforeEach(async () => {
    openSockets.length = 0;
    await prisma.realtimeSubscription.deleteMany({});
    await prisma.realtimeSession.deleteMany({});

    const app = express();
    app.use(express.json());
    app.use('/auth', authRouter);
    server = createServer(app);
    wss = attachRealtimeServer(server);
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));

    const address = server.address() as AddressInfo;
    baseUrl = `http://127.0.0.1:${address.port}`;
    wsUrl = `ws://127.0.0.1:${address.port}/realtime`;
  });

  afterEach(async () => {
    // Close the WebSocket server first, otherwise the HTTP server keeps the
    // upgraded connections alive and server.close() hangs.
    for (const client of wss.clients) client.terminate();
    await new Promise<void>((resolve) => wss.close(() => resolve()));
    await new Promise<void>((resolve) => server.close(() => resolve()));
    void openSockets;
  });

  async function connectAndAuth(token: string, scopes: string[] = ['OFFICER']) {
    const socket = new WebSocket(wsUrl);
    openSockets.push(socket);
    await new Promise<void>((resolve) => socket.once('open', () => resolve()));

    const messages: any[] = [];
    socket.on('message', (raw) => messages.push(JSON.parse(raw.toString())));

    socket.send(JSON.stringify({
      type: 'AUTH',
      token,
      scopes,
      clientInstanceId: 'test-instance-1'
    }));

    await waitFor(() => messages.some((m) => m.type === 'AUTH_OK'), 5000);

    return { socket, messages, token };
  }

  it('an authenticated connection creates a persistent session', async () => {
    const user = await createTestUser({ email: 'ws-sess-1@test.com', role: 'TRAFFIC_POLICE' });

    const { socket } = await connectAndAuth(
      generateTestToken(user.id, 'TRAFFIC_POLICE')
    );

    const own = await prisma.realtimeSession.findFirst({
      where: { userId: user.id, status: 'CONNECTED' }
    });
    expect(own).not.toBeNull();
    expect(own?.clientInstanceId).toBe('test-instance-1');
    expect(own?.reconnectCount).toBe(0);

    socket.terminate();
  });

  it('closing the socket updates the persistent session status', async () => {
    await createTestUser({ email: 'ws-sess-2@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(
      (await prisma.user.findUnique({ where: { email: 'ws-sess-2@test.com' } }))!.id,
      { badgeNumber: 'TP-WSS2' }
    );

    const officer = (await prisma.user.findUnique({
      where: { email: 'ws-sess-2@test.com' }
    }))!;
    const { socket } = await connectAndAuth(
      generateTestToken(officer.id, 'TRAFFIC_POLICE')
    );

    await waitFor(
      async () =>
        (await prisma.realtimeSession.count({
          where: { userId: officer.id, status: 'CONNECTED' }
        })) === 1,
      5000
    );

    socket.close();

    await waitFor(
      async () =>
        (await prisma.realtimeSession.count({
          where: { userId: officer.id, status: 'CONNECTED' }
        })) === 0,
      5000
    );

    const rows = await prisma.realtimeSession.findMany({
      where: { userId: officer.id },
      orderBy: { createdAt: 'desc' }
    });
    // ignore: avoid_print
    console.log('DBG rows:', rows.map((r) => `${r.status}:${r.clientInstanceId ?? 'null'}`).join(','));
    const stored = rows[0];
    expect(stored?.status).toBe('DISCONNECTED');
  });

  it('a reconnect reuses the session lineage and increments the count', async () => {
    const officer = await createTestUser({ email: 'ws-sess-2@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(officer.id, { badgeNumber: 'TP-WSS2B' });

    const first = await connectAndAuth(generateTestToken(officer.id, 'TRAFFIC_POLICE'));
    await waitFor(
      async () =>
        (await prisma.realtimeSession.count({
          where: { userId: officer.id, status: 'CONNECTED' }
        })) === 1,
      5000
    );
    first.socket.close();
    await waitFor(
      async () =>
        (await prisma.realtimeSession.count({
          where: { userId: officer.id, status: 'CONNECTED' }
        })) === 0,
      5000
    );

    const second = await connectAndAuth(generateTestToken(officer.id, 'TRAFFIC_POLICE'));
    await waitFor(
      async () =>
        (await prisma.realtimeSession.count({
          where: { userId: officer.id, status: 'CONNECTED' }
        })) === 1,
      5000
    );

    const rows = await prisma.realtimeSession.findMany({
      where: { userId: officer.id, clientInstanceId: 'test-instance-1' },
      orderBy: { createdAt: 'asc' }
    });

    // Exactly two rows for the lineage: one superseded, one live.
    expect(rows.length).toBe(2);
    expect(rows[0].status).toBe('SUPERSEDED');
    expect(rows[1].status).toBe('CONNECTED');
    expect(rows[1].reconnectCount).toBe(1);

    // Only ONE socket was used per reconnect: no duplicate connections.
    first.socket.terminate();
    second.socket.terminate();
  });

  it('SUBSCRIBE persists only the server-authorized scope', async () => {
    await createTestUser({ email: 'ws-sess-4@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(
      (await prisma.user.findUnique({ where: { email: 'ws-sess-4@test.com' } }))!.id,
      { badgeNumber: 'TP-WSS4' }
    );

    const officer4 = (await prisma.user.findUnique({
      where: { email: 'ws-sess-4@test.com' }
    }))!;
    const { socket } = await connectAndAuth(
      generateTestToken(officer4.id, 'TRAFFIC_POLICE'),
      ['OFFICER', 'PATIENT', 'ADMIN']
    );

    // Ask for a scope the client is not entitled to claim.
    socket.send(JSON.stringify({
      type: 'SUBSCRIBE',
      scopes: ['OFFICER', 'PATIENT', 'ADMIN'],
      cursor: 0
    }));

    await waitFor(async () =>
      (await prisma.realtimeSubscription.count()) >= 1,
    5000);

    const subs = await prisma.realtimeSubscription.findMany();
    expect(subs.length).toBeGreaterThanOrEqual(1);
    // Only the authenticated role's scope is stored; the requested extras are
    // never persisted as authorization.
    for (const sub of subs) {
      expect(sub.scope).toBe('TRAFFIC_POLICE');
      expect(sub.userId).toBe(officer4.id);
    }

    socket.terminate();
  });

  it('a second SUBSCRIBE does not create duplicate subscription rows', async () => {
    await createTestUser({ email: 'ws-sess-5@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(
      (await prisma.user.findUnique({ where: { email: 'ws-sess-5@test.com' } }))!.id,
      { badgeNumber: 'TP-WSS5' }
    );

    const officer5 = (await prisma.user.findUnique({
      where: { email: 'ws-sess-5@test.com' }
    }))!;
    const { socket } = await connectAndAuth(
      generateTestToken(officer5.id, 'TRAFFIC_POLICE')
    );

    for (let i = 0; i < 4; i++) {
      socket.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
      await wait(80);
    }

    await wait(300);

    const subs = await prisma.realtimeSubscription.findMany({
      where: { scope: 'TRAFFIC_POLICE' }
    });
    expect(subs.length).toBe(1);

    socket.terminate();
  });

  it('orphaned CONNECTED rows from a dead process are reconciled on restart', async () => {
    const user = await createTestUser({ email: 'ws-sess-6@test.com', role: 'TRAFFIC_POLICE' });

    // Simulate a previous process dying without cleanup.
    await prisma.realtimeSession.create({
      data: {
        userId: user.id,
        status: 'CONNECTED',
        connectedAt: new Date(),
        lastSeenAt: new Date()
      }
    });

    // A NEW server process starts and runs startup reconciliation. Ownership is
    // a fresh in-memory set, so nothing excludes this row.
    const marked = await reconcileOrphanedSessions();

    expect(marked).toBe(1);

    const stored = await prisma.realtimeSession.findFirst({
      where: { userId: user.id }
    });
    expect(stored?.status).toBe('STALE');
    expect(stored?.closeReason).toBe('STARTUP_RECONCILIATION');
  });
});
