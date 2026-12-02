// Authenticated, role-scoped WebSocket server with a bounded outbound queue,
// protocol-level liveness, and non-sensitive metrics.
//
// Transport choice: WebSocket over SSE. The client fleet is Flutter, so
// EventSource's automatic reconnect adds nothing, and SSE cannot push
// heartbeats or cursor updates on the same channel. WebSocket lets the client
// authenticate with a first message (the JWT never enters the URL, so it cannot
// leak into proxy or access logs) and supports protocol-level PING/PONG.
//
// Authorization: the client sends `{type:'AUTH', token}` as its FIRST message.
// The server verifies the JWT, resolves the user from the database and derives
// the delivery scope itself. Client-supplied user IDs are never trusted.
//
// Backpressure: every connection owns a bounded OutboundQueue. A client that
// cannot keep up is closed cleanly with a documented reason and reconnects to
// resynchronize. Overflow never blocks healthy clients and never rolls back a
// committed domain transition.

import { WebSocketServer, WebSocket } from 'ws';
import type { Server } from 'node:http';
import jwt from 'jsonwebtoken';
import { prisma } from '../lib/prisma.js';
import { realtimeBus, replayForUser, latestSeq } from './eventBus.js';
import { OutboundQueue } from './outboundQueue.js';
import type { OverflowInfo, QueueLimits } from './outboundQueue.js';
import { realtimeMetrics } from './metrics.js';
import {
  createSession,
  markSessionDisconnected,
  touchSession,
  revokeSubscriptions,
  type SessionCloseReason
} from './sessions.js';
import { syncSubscriptions } from './subscriptions.js';
import type {
  ClientMessage,
  RealtimeEventEnvelope,
  ServerMessage,
  RealtimeEventType
} from './eventCatalog.js';

interface ConnectionState {
  socket: WebSocket;
  queue: OutboundQueue;
  authenticated: boolean;
  userId: string | null;
  role: string | null;
  officerId: string | null;
  operatorId: string | null;
  emergencyIds: string[];
  scopes: string[];
  cursor: number;
  /** Last observed inbound activity (any frame), for heartbeat timeouts. */
  lastSeenAt: number;
  /** True once a protocol ping has been sent and no pong has arrived yet. */
  awaitingPong: boolean;
  alive: boolean;
  /** Persistent session row id. The socket and its queue remain process-local. */
  sessionId: string | null;
  /** Opaque client-instance hint; never an authentication credential. */
  clientInstanceId: string | null;
  /** Guard so a duplicate close handler cannot double-count a disconnect. */
  closed: boolean;
}

/** Close codes used by this server (application-defined, in the private range). */
const CLOSE_AUTH_TIMEOUT = 4001;
const CLOSE_TOKEN_INVALID = 4002;
const CLOSE_USER_INACTIVE = 4003;
const CLOSE_QUEUE_OVERFLOW = 4029;
const CLOSE_HEARTBEAT_TIMEOUT = 4030;
const CLOSE_NORMAL = 1000;

const DEFAULT_LIMITS: QueueLimits = {
  maxMessages: 500,
  maxBytes: 4 * 1024 * 1024, // 4 MiB of serialized JSON per client
};

function parseQueueLimits(): QueueLimits {
  const messages = Number(process.env.REALTIME_QUEUE_MAX_MESSAGES);
  const bytes = Number(process.env.REALTIME_QUEUE_MAX_BYTES);
  return {
    maxMessages:
      Number.isFinite(messages) && messages > 0 ? messages : DEFAULT_LIMITS.maxMessages,
    maxBytes:
      Number.isFinite(bytes) && bytes > 0 ? bytes : DEFAULT_LIMITS.maxBytes,
  };
}

function getHeartbeatIntervalMs(): number {
  const value = Number(process.env.REALTIME_HEARTBEAT_INTERVAL_MS);
  return Number.isFinite(value) && value >= 1000 ? value : 25000;
}

function getHeartbeatTimeoutMs(): number {
  const value = Number(process.env.REALTIME_HEARTBEAT_TIMEOUT_MS);
  return Number.isFinite(value) && value >= 1000 ? value : 90000;
}

function getAuthTimeoutMs(): number {
  const value = Number(process.env.REALTIME_AUTH_TIMEOUT_MS);
  return Number.isFinite(value) && value > 0 ? value : 5000;
}

/**
 * Splits events into batches whose serialized envelope stays under `maxBytes`.
 *
 * A single oversized event is still emitted alone rather than being dropped:
 * dropping it would silently lose durably-persisted state.
 */
function chunkEvents<T>(events: T[], maxBytes: number): T[][] {
  const chunks: T[][] = [];
  let current: T[] = [];
  let currentBytes = 64; // envelope overhead

  for (const event of events) {
    const serialized = JSON.stringify(event);
    const size = serialized.length + 8;

    if (current.length > 0 && currentBytes + size > maxBytes) {
      chunks.push(current);
      current = [];
      currentBytes = 64;
    }

    current.push(event);
    currentBytes += size;
  }

  if (current.length > 0) chunks.push(current);
  return chunks;
}

/**
 * Returns true when a persisted event is visible to this connection's derived
 * scope. This is the single authoritative delivery check - the client's
 * `scopes` array is a hint, never authorization.
 */
function isVisibleTo(connection: ConnectionState, event: RealtimeEventEnvelope): boolean {
  if (!connection.authenticated) return false;

  switch (connection.role) {
    case 'TRAFFIC_POLICE':
      // Officer-scoped events for this officer, plus corridor events tied to an
      // emergency the officer currently has a task in.
      if (event.payload.officerId && event.payload.officerId === connection.officerId) {
        return true;
      }
      return connection.emergencyIds.includes(event.payload.emergencyId ?? '');

    case 'AMBULANCE_OPERATOR':
      if (event.payload.operatorId && event.payload.operatorId === connection.operatorId) {
        return true;
      }
      return connection.emergencyIds.includes(event.payload.emergencyId ?? '');

    case 'PATIENT':
      return connection.emergencyIds.includes(event.payload.emergencyId ?? '');

    case 'ADMIN':
      // Corridor and assignment coordination plus operator-reported live
      // ambulance positions. Nothing else is pushed to admins: patient-scoped
      // emergency detail and traffic-officer operational detail stay excluded,
      // so this is a single, narrow addition rather than a broadened scope.
      return (
        event.eventType.startsWith('CORRIDOR_') ||
        event.eventType.startsWith('ASSIGNMENT_') ||
        event.eventType === 'TASK_REMAINS_UNASSIGNED' ||
        event.eventType === 'AMBULANCE_LOCATION_UPDATED'
      );

    default:
      return false;
  }
}

async function resolveScope(userId: string, role: string) {
  const scope: {
    role: string;
    officerId: string | null;
    operatorId: string | null;
    emergencyIds: string[];
  } = { role, officerId: null, operatorId: null, emergencyIds: [] };

  if (role === 'TRAFFIC_POLICE') {
    const profile = await prisma.trafficPoliceProfile.findUnique({
      where: { userId },
      select: { userId: true }
    });
    scope.officerId = profile?.userId ?? null;

    // Emergencies this officer currently holds a task in.
    const tasks = await prisma.clearanceTask.findMany({
      where: { assignedOfficerId: userId },
      select: { emergencyId: true },
      distinct: ['emergencyId']
    });
    scope.emergencyIds = tasks.map(t => t.emergencyId);
  }

  if (role === 'AMBULANCE_OPERATOR') {
    const assignments = await prisma.assignment.findMany({
      where: {
        operatorId: userId,
        assignmentStatus: { in: ['PENDING', 'ACCEPTED'] },
        currentTripState: { notIn: ['COMPLETED', 'CANCELLED'] }
      },
      select: { emergencyId: true }
    });
    scope.operatorId = userId;
    scope.emergencyIds = assignments.map(a => a.emergencyId);
  }

  if (role === 'PATIENT') {
    const emergencies = await prisma.emergency.findMany({
      where: {
        patientId: userId,
        status: { notIn: ['COMPLETED', 'CANCELLED'] }
      },
      select: { id: true }
    });
    scope.emergencyIds = emergencies.map(e => e.id);
  }

  return scope;
}

export function attachRealtimeServer(server: Server): WebSocketServer {
  const wss = new WebSocketServer({ server, path: '/realtime' });

  const connections = new Set<ConnectionState>();
  const limits = parseQueueLimits();
  const heartbeatIntervalMs = getHeartbeatIntervalMs();
  const heartbeatTimeoutMs = getHeartbeatTimeoutMs();
  const authTimeoutMs = getAuthTimeoutMs();

  /**
   * Sends a control message straight through the socket. Control frames bypass
   * the bounded queue because they are the mechanism that prevents unbounded
   * queuing in the first place.
   */
  function sendControl(socket: WebSocket, message: ServerMessage): void {
    if (socket.readyState !== WebSocket.OPEN) return;
    socket.send(JSON.stringify(message));
  }

  /** Queues a domain event, applying the slow-client policy on overflow. */
  function sendEvent(
    connection: ConnectionState,
    eventType: RealtimeEventType,
    serialized: string
  ): void {
    if (connection.socket.readyState !== WebSocket.OPEN) return;
    if (connection.queue.closedForOverflow) return;

    const overflow: OverflowInfo | null = connection.queue.enqueue(
      eventType,
      serialized
    );

    if (overflow) {
      // Recovery policy close the slow client with a documented reason so it
      // can reconnect and resynchronize. Never silently drop, never mark sent.
      realtimeMetrics.increment('queueOverflowDisconnects');
      realtimeMetrics.recordOverflow(overflow.reason);
      console.warn(
        `realtime: queue overflow (${overflow.reason}) depth=${overflow.queueDepth} bytes=${overflow.queueBytes}; closing client`
      );

      connection.queue.clear();
      try {
        connection.socket.close(
          CLOSE_QUEUE_OVERFLOW,
          `QUEUE_OVERFLOW:${overflow.reason}`
        );
      } catch {
        // ignored: the socket may already be closing
      }
      return;
    }

    // Drain one message per tick; a slow socket's backpressure is respected
    // between writes so a single client never monopolizes the loop.
    connection.queue.drain();
  }

  function updateGauges(): void {
    let authenticated = 0;
    let depth = 0;
    let bytes = 0;
    for (const connection of connections) {
      if (connection.authenticated) authenticated++;
      depth += connection.queue.depth;
      bytes += connection.queue.bytes;
    }
    realtimeMetrics.setGauge('activeConnections', connections.size);
    realtimeMetrics.setGauge('authenticatedConnections', authenticated);
    realtimeMetrics.setGauge('totalQueueDepth', depth);
    realtimeMetrics.setGauge('totalQueuedBytes', bytes);
  }

  wss.on('connection', (socket: WebSocket) => {
    const state: ConnectionState = {
      socket,
      queue: new OutboundQueue(socket, limits),
      authenticated: false,
      userId: null,
      role: null,
      officerId: null,
      operatorId: null,
      emergencyIds: [],
      scopes: [],
      cursor: 0,
      lastSeenAt: Date.now(),
      awaitingPong: false,
      alive: true,
      sessionId: null,
      clientInstanceId: null,
      closed: false
    };

    connections.add(state);
    realtimeMetrics.increment('totalConnections');
    updateGauges();

    // Connections must authenticate promptly or are dropped.
    const authTimer = setTimeout(() => {
      if (!state.authenticated) {
        realtimeMetrics.increment('authFailures');
        try {
          socket.close(CLOSE_AUTH_TIMEOUT, 'AUTH_TIMEOUT');
        } catch {
          // ignored
        }
      }
    }, authTimeoutMs);

    /**
     * Teardown for the process-local connection: unsubscribes from the bus,
     * drops the bounded queue, removes the socket from the live set, and
     * records the persistent session's disconnect.
     *
     * The `closed` guard makes this idempotent so a socket that fires both
     * `close` and `error` does not double-count a disconnect or write two
     * history rows.
     */
    const cleanup = (reason: SessionCloseReason = 'CLIENT_CLOSED') => {
      clearTimeout(authTimer);

      if (!state.closed) {
        state.closed = true;
        realtimeMetrics.increment('disconnects');
        if (state.sessionId) {
          markSessionDisconnected(state.sessionId, reason).catch((error) => {
            // Metadata only: never let this break the live teardown.
            console.error('realtime: failed to record session disconnect', error);
          });
        }
      }

      realtimeBus.off('event', onEvent);
      state.queue.clear();
      connections.delete(state);
      state.alive = false;
      updateGauges();
    };

    function onEvent(envelope: RealtimeEventEnvelope): void {
      if (!state.authenticated) return;
      if (socket.readyState !== WebSocket.OPEN) return;
      if (!isVisibleTo(state, envelope)) return;

      state.cursor = Math.max(state.cursor, envelope.seq);

      // Always deliver as an EVENT frame: the event ID is the client's dedupe
      // key, and collapsing domain transitions would lose information.
      sendEvent(state, envelope.eventType, JSON.stringify({
        type: 'EVENT',
        event: envelope
      }));
    }

    // Any inbound frame (including PONG) counts as liveness evidence.
    socket.on('pong', () => {
      state.awaitingPong = false;
      state.lastSeenAt = Date.now();
    });

    socket.on('message', async (raw: Buffer) => {
      state.lastSeenAt = Date.now();
      state.awaitingPong = false;

      let message: ClientMessage;
      try {
        message = JSON.parse(raw.toString()) as ClientMessage;
      } catch {
        realtimeMetrics.increment('invalidEventHandles');
        sendControl(socket, { type: 'ERROR', code: 'BAD_MESSAGE', message: 'Malformed message' });
        return;
      }

      // Any inbound frame is liveness evidence, and keeps the persistent
      // session's lastSeenAt fresh so cleanup never treats it as abandoned.
      if (state.sessionId) {
        touchSession(state.sessionId).catch(() => undefined);
      }

      try {
        if (message.type === 'AUTH') {
          if (state.authenticated) return;

          realtimeMetrics.increment('authAttempts');

          // An opaque client-instance hint lets a reconnect reuse the same
          // persistent session lineage. It is never a credential.
          if (typeof (message as any).clientInstanceId === 'string') {
            state.clientInstanceId = (message as any).clientInstanceId as string;
          }

          let decoded: any;
          try {
            decoded = jwt.verify(message.token, getSecret());
          } catch {
            realtimeMetrics.increment('authFailures');
            sendControl(socket, { type: 'AUTH_FAILED', reason: 'TOKEN_INVALID' });
            socket.close(CLOSE_TOKEN_INVALID, 'TOKEN_INVALID');
            return;
          }

          // The token's own userId is verified against the database; the client
          // cannot assert who it is.
          const user = await prisma.user.findUnique({
            where: { id: decoded.userId },
            select: { id: true, role: true, isActive: true }
          });

          if (!user || !user.isActive) {
            realtimeMetrics.increment('authFailures');
            sendControl(socket, { type: 'AUTH_FAILED', reason: 'USER_INACTIVE' });
            socket.close(CLOSE_USER_INACTIVE, 'USER_INACTIVE');
            return;
          }

          // Persist the session. A declared client-instance id can only reuse a
          // previous row owned by the SAME authenticated user, so it can never
          // adopt somebody else's session.
          try {
            const created = await createSession({
              userId: user.id,
              clientInstanceId: state.clientInstanceId
            });
            state.sessionId = created.sessionId;
            if (created.reconnectCount > 0) {
              realtimeMetrics.increment('reconnects');
            }
          } catch (error) {
            // Session persistence is metadata: a failure here must not break a
            // working authenticated connection.
            console.error('realtime: failed to persist session', error);
          }

          const scope = await resolveScope(user.id, user.role);

          state.authenticated = true;
          state.userId = user.id;
          state.role = user.role;
          state.officerId = scope.officerId;
          state.operatorId = scope.operatorId;
          state.emergencyIds = scope.emergencyIds;
          state.scopes = Array.isArray(message.scopes) ? message.scopes : [];

          clearTimeout(authTimer);
          realtimeBus.on('event', onEvent);
          realtimeMetrics.increment('authSuccesses');
          updateGauges();

          const current = await latestSeq();
          state.cursor = current;

          sendControl(socket, { type: 'AUTH_OK', role: user.role, cursor: current });
          return;
        }

        if (!state.authenticated) {
          sendControl(socket, { type: 'AUTH_FAILED', reason: 'TOKEN_INVALID' });
          return;
        }

        if (message.type === 'SUBSCRIBE') {
          // The server derives scope; the client's requested scopes are recorded
          // for diagnostics only. They are never persisted as authorization.
          state.scopes = Array.isArray(message.scopes) ? message.scopes : [];
          const requestedCursor =
            typeof message.cursor === 'number' && message.cursor >= 0
              ? message.cursor
              : 0;

          if (!state.userId || !state.role) {
            realtimeMetrics.increment('subscriptionAuthFailures');
            sendControl(socket, { type: 'ERROR', code: 'NO_SESSION', message: 'No session' });
            return;
          }

          // Rescope from the authenticated session and the CURRENT database
          // state, so an emergency or assignment change takes effect without a
          // new socket. Stale scopes from before a disconnect are not restored:
          // they are recomputed, and anything no longer authorized is revoked.
          const scope = await resolveScope(state.userId, state.role);
          state.officerId = scope.officerId;
          state.operatorId = scope.operatorId;
          state.emergencyIds = scope.emergencyIds;

          // Persist only what the server actually authorized. Repeated
          // SUBSCRIBE messages upsert the same rows, so no duplicates are
          // created, and revoked rows can never authorize delivery.
          if (state.sessionId) {
            try {
              await syncSubscriptions({
                sessionId: state.sessionId,
                userId: state.userId,
                authorized: [
                  {
                    scope: state.role,
                    authorizedIds: [...scope.emergencyIds]
                  }
                ]
              });
            } catch (error) {
              console.error('realtime: failed to persist subscriptions', error);
            }
          }

          const replay = await replayForUser(
            state.userId,
            {
              role: state.role as any,
              officerId: state.officerId,
              operatorId: state.operatorId,
              emergencyIds: state.emergencyIds
            },
            requestedCursor
          );

          realtimeMetrics.increment('resyncRequests');
          realtimeMetrics.increment('replayRequests');
          if (replay.events.length > 0) {
            realtimeMetrics.increment('replayedEvents', replay.events.length);
          }

          state.cursor = Math.max(state.cursor, replay.latestSeq);

          sendControl(socket, {
            type: 'SUBSCRIBED',
            scopes: state.scopes,
            cursor: replay.latestSeq
          });

          // Replay is chunked so a large backlog cannot exceed the byte limit
          // and disconnect a client that is legitimately resynchronizing. A
          // chunk that still does not fit would trip the same overflow policy
          // as any other message, so this stays within it.
          for (const chunk of chunkEvents(replay.events, limits.maxBytes)) {
            sendEvent(state, 'CORRIDOR_PHASE_ACTIVATED' as RealtimeEventType,
              JSON.stringify({ type: 'EVENTS', events: chunk }));
          }
          return;
        }

        if (message.type === 'PING') {
          sendControl(socket, { type: 'PONG', timestamp: new Date().toISOString() });
          return;
        }

        if (message.type === 'LOGOUT') {
          sendControl(socket, { type: 'CLOSING', reason: 'LOGOUT' });
          // Revoke the persisted subscriptions before closing so nothing
          // stale can authorize delivery for this session lineage.
          if (state.sessionId) {
            revokeSubscriptions(state.sessionId).catch(() => undefined);
          }
          cleanup('LOGOUT');
          socket.close(CLOSE_NORMAL, 'LOGOUT');
          return;
        }
      } catch (error) {
        console.error('realtime: message handling error', error);
        sendControl(socket, { type: 'ERROR', code: 'INTERNAL', message: 'Handler failed' });
      }
    });

    socket.on('close', () => cleanup('CLIENT_CLOSED'));
    socket.on('error', () => {
      realtimeMetrics.increment('connectionFailures');
      cleanup('CLIENT_CLOSED');
    });

    realtimeBus.on('event', onEvent);
  });

  // Heartbeat and stale-connection reaping.
  //
  // Uses the WebSocket protocol's own PING/PONG: the server pings, the browser
  // or ws client answers automatically at the protocol level, and any inbound
  // frame (including our application PONG) also counts as liveness. A client
  // that does not answer a ping is closed deterministically rather than being
  // left to consume resources.
  const heartbeat = setInterval(() => {
    const now = Date.now();

    for (const state of connections) {
      // A connection that never authenticated is handled by its auth timer.
      if (!state.authenticated) continue;

      if (socketIsOpen(state.socket)) {
        try {
          state.socket.ping();
          state.awaitingPong = true;
        } catch {
          // ignored: close handling will clean up
        }
      }

      // No liveness evidence within the timeout window: close deterministically.
      if (state.awaitingPong && now - state.lastSeenAt > heartbeatTimeoutMs) {
        realtimeMetrics.increment('heartbeatTimeouts');
        console.warn(
          `realtime: heartbeat timeout after ${heartbeatTimeoutMs}ms; closing stale connection`
        );
        try {
          state.socket.terminate();
        } catch {
          // ignored
        }
      }
    }

    // Top up any queues that drained.
    for (const state of connections) {
      state.queue.drain();
    }

    updateGauges();
  }, heartbeatIntervalMs);

  heartbeat.unref();

  server.on('close', () => {
    clearInterval(heartbeat);
    for (const state of connections) {
      state.queue.clear();
      try {
        state.socket.terminate();
      } catch {
        // ignored
      }
    }
    connections.clear();
    realtimeMetrics.setGauge('activeConnections', 0);
    realtimeMetrics.setGauge('authenticatedConnections', 0);
  });

  return wss;

  function socketIsOpen(socket: WebSocket): boolean {
    return socket.readyState === WebSocket.OPEN;
  }
}

function getSecret(): string {
  return process.env.JWT_SECRET || 'default-secret-change-me';
}

/** Exposed for diagnostics tests; no payload or token data included. */
export function getRealtimeMetrics() {
  return realtimeMetrics.snapshot();
}
