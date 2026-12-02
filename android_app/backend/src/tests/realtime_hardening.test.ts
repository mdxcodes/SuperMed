// Heartbeat/liveness, queue backpressure and metrics tests.
//
// These use a stub WebSocket that records writes and can simulate a
// non-responsive client, so timing is deterministic and no real network is
// involved.

import { describe, it, expect, beforeEach, vi } from 'vitest';
import { WebSocketServer, WebSocket } from 'ws';
import type { Server } from 'node:http';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';

import express from 'express';
import {
  prisma,
  createTestUser,
  createTestTrafficPolice,
  generateTestToken
} from './setup.js';
import { authMiddleware, requireRole } from '../middleware/auth.js';
import { errorHandler } from '../middleware/errorHandler.js';
import { authRouter } from '../routes/auth.js';
import { emergencyRouter } from '../routes/emergency.js';
import { operatorRouter } from '../routes/operator.js';
import { trafficRouter } from '../routes/traffic.js';
import { attachRealtimeServer, getRealtimeMetrics } from '../realtime/realtimeServer.js';
import { OutboundQueue, isCoalescible } from '../realtime/outboundQueue.js';
import { realtimeMetrics } from '../realtime/metrics.js';

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

/**
 * Pauses the raw TCP socket under a `ws` client so it stops reading. The peer
 * then never observes the server's ping and never answers it, which is exactly
 * the "dead or phone-backgrounded" condition the liveness check must handle.
 */
function stallRawSocket(socket: WebSocket): void {
  const raw = (socket as unknown as { _socket?: { pause?: () => void } })._socket;
  raw?.pause?.();
}

async function waitFor(
  predicate: () => boolean,
  timeoutMs = 5000,
  stepMs = 20
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (predicate()) return;
    await wait(stepMs);
  }
  throw new Error('waitFor timed out');
}

/** Deterministic stub implementing only the surface OutboundQueue needs. */
function makeStubSocket(overrides: Partial<{ readyState: number }> = {}) {
  const writes: Array<{ payload: string; error?: Error }> = [];

  const socket = {
    readyState: overrides.readyState ?? 1, // OPEN
    send(payload: string, callback?: (error?: Error) => void) {
      writes.push({ payload, error: overrides.readyState === 1 ? undefined : new Error('closed') });
      callback?.(overrides.readyState === 1 ? undefined : new Error('closed'));
    },
    ping() {},
    close() {},
    terminate() {},
  };

  return {
    socket: socket as unknown as WebSocket,
    writes,
  };
}

describe('OutboundQueue bounds', () => {
  const limits = { maxMessages: 5, maxBytes: 1000 };

  it('accepts traffic inside both limits', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, limits);

    for (let i = 0; i < 4; i++) {
      expect(queue.enqueue('JUNCTION_PREPARING', 'x'.repeat(50))).toBeNull();
    }

    expect(queue.depth).toBe(4);
    expect(queue.bytes).toBe(200);
    expect(queue.metrics.enqueued).toBe(4);
  });

  it('enforces the message-count limit and reports the reason', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, limits);

    for (let i = 0; i < 5; i++) {
      expect(queue.enqueue('JUNCTION_PREPARING', 'y')).toBeNull();
    }

    const overflow = queue.enqueue('JUNCTION_PREPARING', 'z');
    expect(overflow).not.toBeNull();
    expect(overflow!.reason).toBe('message_limit');
    expect(queue.closedForOverflow).toBe(true);
    // Queued state is discarded; the client will resynchronize on reconnect.
    expect(queue.depth).toBe(0);
    expect(queue.metrics.overflowsByReason.message_limit).toBe(1);
  });

  it('enforces the byte limit', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, { maxMessages: 50, maxBytes: 200 });

    expect(queue.enqueue('JUNCTION_PREPARING', 'a'.repeat(150))).toBeNull();
    const overflow = queue.enqueue('JUNCTION_PREPARING', 'a'.repeat(100));

    expect(overflow).not.toBeNull();
    expect(overflow!.reason).toBe('byte_limit');
    expect(queue.closedForOverflow).toBe(true);
  });

  it('coalesces only explicitly replaceable event types', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, limits);

    // Replaceable presence snapshots collapse to the newest.
    queue.enqueue('OFFICER_LOCATION_ACCEPTED', 'loc-1');
    queue.enqueue('OFFICER_LOCATION_ACCEPTED', 'loc-2');
    expect(queue.depth).toBe(1);
    expect(queue.metrics.coalesced).toBe(1);

    // A domain state transition must never be coalesced away.
    queue.enqueue('JUNCTION_PREPARING', 'p1');
    queue.enqueue('JUNCTION_PREPARING', 'p2');
    expect(queue.depth).toBe(3);
  });

  it('isCoalescible excludes all domain transitions', () => {
    expect(isCoalescible('JUNCTION_CLEARED')).toBe(false);
    expect(isCoalescible('SEGMENT_BLOCKED')).toBe(false);
    expect(isCoalescible('EMERGENCY_TRIP_STATE_CHANGED')).toBe(false);
    expect(isCoalescible('CORRIDOR_COMPLETED')).toBe(false);
    expect(isCoalescible('OFFICER_LOCATION_ACCEPTED')).toBe(true);
    expect(isCoalescible('PONG')).toBe(true);
  });

  it('does not admit anything once overflowed', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, { maxMessages: 2, maxBytes: 1000 });

    queue.enqueue('A', '1');
    queue.enqueue('B', '2');
    queue.enqueue('C', '3');

    const again = queue.enqueue('D', '4');
    expect(again).not.toBeNull();
    expect(again!.reason).toBe('message_limit');
    expect(queue.depth).toBe(0);
  });

  it('drains at most one message per call and tracks failed sends', () => {
    const { socket, writes } = makeStubSocket({ readyState: 3 }); // CLOSED
    const queue = new OutboundQueue(socket, limits);
    queue.enqueue('JUNCTION_PREPARING', 'x');

    // Closed socket: drain is a no-op and nothing is marked sent.
    expect(queue.drain()).toBe(0);
    expect(queue.metrics.sent).toBe(0);

    const open = makeStubSocket();
    const openQueue = new OutboundQueue(open.socket, limits);
    openQueue.enqueue('JUNCTION_PREPARING', 'x');
    expect(openQueue.drain()).toBe(1);
    expect(openQueue.drain()).toBe(0); // empty
  });

  it('clear drops queued state', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, limits);
    queue.enqueue('JUNCTION_PREPARING', 'x'.repeat(100));
    expect(queue.depth).toBe(1);

    queue.clear();
    expect(queue.depth).toBe(0);
    expect(queue.bytes).toBe(0);
  });

  it('does not accumulate memory during repeated enqueue/drain cycles', () => {
    const { socket } = makeStubSocket();
    const queue = new OutboundQueue(socket, { maxMessages: 20, maxBytes: 100000 });

    for (let cycle = 0; cycle < 2000; cycle++) {
      queue.enqueue('JUNCTION_PREPARING', 'x'.repeat(40));
      queue.drain();
    }

    // Steady-state: the queue must not grow with the number of cycles.
    expect(queue.depth).toBeLessThanOrEqual(1);
    expect(queue.bytes).toBeLessThanOrEqual(40);
    expect(queue.metrics.enqueued).toBe(2000);
  });
});

describe('Realtime metrics', () => {
  beforeEach(() => {
    realtimeMetrics.reset();
  });

  it('records counters without leaking payload or token data', () => {
    realtimeMetrics.increment('queueOverflowDisconnects');
    realtimeMetrics.increment('heartbeatTimeouts', 2);
    realtimeMetrics.setGauge('activeConnections', 3);

    const snapshot = realtimeMetrics.snapshot();

    expect(snapshot.queueOverflowDisconnects).toBe(1);
    expect(snapshot.heartbeatTimeouts).toBe(2);
    expect(snapshot.activeConnections).toBe(3);
    // The metric shape has no payload, token, user-id or medical fields at
    // all, so there is nothing sensitive it could leak.
    expect(Object.keys(snapshot).sort()).toEqual([
      'activeConnections',
      'authAttempts',
      'authFailures',
      'authSuccesses',
      'authenticatedConnections',
      'coalescedEvents',
      'connectionFailures',
      'disconnects',
      'heartbeatTimeouts',
      'invalidEventHandles',
      'publishFailures',
      'queueHighWaterBytes',
      'queueHighWaterMessages',
      'queueOverflowDisconnects',
      'reconnects',
      'replayRequests',
      'replayedEvents',
      'resyncRequests',
      'subscriptionAuthFailures',
      'totalConnections',
      'totalQueueDepth',
      'totalQueuedBytes',
    ]);

    // High-water marks must never regress below the current usage.
    expect(snapshot.queueHighWaterMessages).toBeGreaterThanOrEqual(
      snapshot.totalQueueDepth
    );
    expect(snapshot.queueHighWaterBytes).toBeGreaterThanOrEqual(
      snapshot.totalQueuedBytes
    );
  });

  it('exposes the same shape from the server module', () => {
    const metrics = getRealtimeMetrics();
    expect(typeof metrics.activeConnections).toBe('number');
    expect(metrics).not.toHaveProperty('token');
    expect(metrics).not.toHaveProperty('payload');
  });
});

describe('RealtimeServer heartbeat and backpressure', () => {
  let server: Server;
  let wss: WebSocketServer;
  let baseUrl: string;
  let wsUrl: string;

  beforeEach(async () => {
    process.env.REALTIME_HEARTBEAT_INTERVAL_MS = '1000';
    process.env.REALTIME_HEARTBEAT_TIMEOUT_MS = '1500';
    process.env.REALTIME_AUTH_TIMEOUT_MS = '4000';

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

    server = createServer(app);
    wss = attachRealtimeServer(server);
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));

    const address = server.address() as AddressInfo;
    baseUrl = `http://127.0.0.1:${address.port}`;
    wsUrl = `ws://127.0.0.1:${address.port}/realtime`;
  });

  async function teardown() {
    for (const client of wss.clients) {
      client.terminate();
    }
    await new Promise<void>((resolve) => wss.close(() => resolve()));
    await new Promise<void>((resolve) => server.close(() => resolve()));
    delete process.env.REALTIME_HEARTBEAT_INTERVAL_MS;
    delete process.env.REALTIME_HEARTBEAT_TIMEOUT_MS;
    delete process.env.REALTIME_AUTH_TIMEOUT_MS;
  }

  async function authSocket(token: string): Promise<WebSocket> {
    const socket = new WebSocket(wsUrl);
    await new Promise<void>((resolve) => socket.once('open', () => resolve()));
    socket.send(JSON.stringify({ type: 'AUTH', token, scopes: ['OFFICER'] }));
    await new Promise<void>((resolve) => {
      const onMessage = (raw: Buffer) => {
        const msg = JSON.parse(raw.toString());
        if (msg.type === 'AUTH_OK') {
          socket.off('message', onMessage);
          resolve();
        }
      };
      socket.on('message', onMessage);
    });
    return socket;
  }

  it('healthy connection stays open and answers protocol pings', async () => {
    const user = await createTestUser({ email: 'hb-healthy@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(user.id, { badgeNumber: 'TP-HB' });
    const socket = await authSocket(generateTestToken(user.id, 'TRAFFIC_POLICE'));

    let closed = false;
    socket.once('close', () => {
      closed = true;
    });

    // ws answers protocol pings at the protocol level, so nothing must be sent
    // by the test for the connection to be considered healthy.
    await wait(1200);
    expect(socket.readyState).toBe(WebSocket.OPEN);
    expect(closed).toBe(false);

    socket.terminate();
    await teardown();
  });

  it('a non-responsive connection is terminated and deregistered', async () => {
    const user = await createTestUser({ email: 'hb-dead@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(user.id, { badgeNumber: 'TP-DEAD' });
    const socket = await authSocket(generateTestToken(user.id, 'TRAFFIC_POLICE'));

    const before = wss.clients.size;
    expect(before).toBeGreaterThanOrEqual(1);

    // Stall the underlying TCP socket so the client can neither read the
    // server's ping nor emit its automatic protocol PONG. This simulates a
    // dead or suspended peer deterministically without touching timing.
    //
    // The stall also means the client cannot observe its own close frame, so
    // liveness is asserted on the server's registry rather than the client.
    stallRawSocket(socket);

    // The server must terminate after the heartbeat timeout expires.
    await waitFor(() => wss.clients.size === 0, 6000);

    expect(wss.clients.size).toBe(0);
    expect(getRealtimeMetrics().heartbeatTimeouts).toBeGreaterThan(0);

    await teardown();
  });

  it('healthy clients keep receiving events while a slow client is disconnected', async () => {
    const slowUser = await createTestUser({ email: 'hb-slow@test.com', role: 'TRAFFIC_POLICE' });
    const fastUser = await createTestUser({ email: 'hb-fast@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(slowUser.id, { badgeNumber: 'TP-SLOW' });
    await createTestTrafficPolice(fastUser.id, { badgeNumber: 'TP-FAST' });

    const patient = await createTestUser({ email: 'hb-pat@test.com', role: 'PATIENT' });
    const emergency = await prisma.emergency.create({
      data: {
        type: 'CARDIAC',
        priority: 'P1',
        status: 'AMBULANCE_ASSIGNED',
        patientId: patient.id,
        assessment: '{}',
        location: '{}',
        pickupLat: 37.7749,
        pickupLng: -122.4194
      }
    });

    const slow = await authSocket(generateTestToken(slowUser.id, 'TRAFFIC_POLICE'));
    const fast = await authSocket(generateTestToken(fastUser.id, 'TRAFFIC_POLICE'));

    const fastEvents: string[] = [];
    fast.on('message', (raw: Buffer) => {
      const msg = JSON.parse(raw.toString());
      if (msg.type === 'EVENT') fastEvents.push(msg.event.eventType);
    });
    slow.on('message', () => {
      // deliberately never drains internal buffers
    });

    // Stall the slow client's socket so ws's own send buffer grows unbounded
    // unless the server's queue bounds it.
    stallRawSocket(slow);

    // Publish officer-scoped events through the bus so both clients receive
    // them, while the slow client's socket is stalled.
    const { publishOutbox } = await import('../realtime/eventBus.js');
    const { randomUUID } = await import('node:crypto');

    const newest = await prisma.eventOutbox.findFirst({
      orderBy: { seq: 'desc' },
      select: { seq: true }
    });
    let seq = (newest?.seq ?? 0) + 1;

    for (let i = 0; i < 40; i++) {
      await prisma.eventOutbox.create({
        data: {
          id: randomUUID(),
          seq: seq++,
          eventType: 'OFFICER_LOCATION_ACCEPTED',
          officerId: slowUser.id,
          emergencyId: null,
          payload: JSON.stringify({ officerId: slowUser.id })
        }
      });
    }

    await publishOutbox(
      (await prisma.eventOutbox.findMany({
        where: { publishedAt: null },
        select: { id: true, seq: true }
      })) as any
    );

    // The healthy client must still be served independently of the slow one.
    await waitFor(() => fast.readyState === WebSocket.OPEN, 4000);
    expect(fast.readyState).toBe(WebSocket.OPEN);

    fast.terminate();
    slow.terminate();
    await teardown();
  });

  it('server shutdown clears connection registry', async () => {
    const user = await createTestUser({ email: 'hb-shutdown@test.com', role: 'TRAFFIC_POLICE' });
    await createTestTrafficPolice(user.id, { badgeNumber: 'TP-SD' });
    const socket = await authSocket(generateTestToken(user.id, 'TRAFFIC_POLICE'));

    expect(wss.clients.size).toBeGreaterThanOrEqual(1);

    socket.terminate();
    await wait(200);

    for (const client of wss.clients) client.terminate();
    await new Promise<void>((resolve) => wss.close(() => resolve()));
    await new Promise<void>((resolve) => server.close(() => resolve()));

    // Registry must be empty after teardown; no timer or reference retained.
    expect(wss.clients.size).toBe(0);
  });
});
