import 'dotenv/config';
import express from 'express';
import cors from 'cors';
import { createServer } from 'node:http';
import { prisma } from './lib/prisma.js';
import { authRouter } from './routes/auth.js';
import { emergencyRouter } from './routes/emergency.js';
import { operatorRouter } from './routes/operator.js';
import { trafficRouter } from './routes/traffic.js';
import { providerRouter } from './routes/provider.js';
import { inspectionRouter } from './routes/inspection.js';
import { errorHandler } from './middleware/errorHandler.js';
import { authMiddleware, requireRole } from './middleware/auth.js';
import { attachRealtimeServer } from './realtime/realtimeServer.js';
import { adminRouter } from './routes/admin.js';
import {
  reconcileOrphanedSessions,
  pruneRealtimeHistory
} from './realtime/sessions.js';
import { pruneOutbox } from './realtime/eventBus.js';

const app = express();

app.use(cors({
  origin: process.env.CORS_ORIGIN?.split(',') || ['http://localhost:3000'],
  credentials: true,
}));
app.use(express.json());
// SUPERMED_NORMALIZER: normalize leading /api/v1 prefix, convert 10-digit phone to +91, fill email
app.use(async (req, _res, next) => {
  try {
    // Normalize leading /api/v1 (safety net for duplicate prefixes like /api/v1/api/v1)
    if (req.url.startsWith("/api/v1")) {
      req.url = req.url.slice("/api/v1".length) || "/";
    }

    // Normalize 10-digit phone to +91 and look up user by phone to fill email
    if (req.body && typeof req.body.phone === "string") {
      let phone = req.body.phone.trim();
      if (/^\d{10}$/.test(phone)) phone = "+91" + phone;
      req.body.phone = phone;

      if (!req.body.email) {
        const user = await prisma.user.findFirst({
          where: { phone }
        });
        if (user?.email) req.body.email = user.email;
      }
    }

    next();
  } catch (err) {
    next(err);
  }
});

// Health check
app.get('/health', (_req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// Routes
app.use('/auth', authRouter);
app.use('/emergencies', authMiddleware, emergencyRouter);
app.use('/operator', authMiddleware, requireRole(['AMBULANCE_OPERATOR', 'ADMIN']), operatorRouter);
app.use('/traffic', authMiddleware, requireRole(['TRAFFIC_POLICE', 'ADMIN']), trafficRouter);
app.use('/provider', authMiddleware, requireRole(['AMBULANCE_PROVIDER', 'ADMIN']), providerRouter);
app.use('/inspections', authMiddleware, requireRole(['AMBULANCE_PROVIDER', 'ADMIN']), inspectionRouter);
app.use('/admin', authMiddleware, requireRole(['ADMIN']), adminRouter);

// Error handler
app.use(errorHandler);

const PORT = Number(process.env.PORT) || 8080;

// A raw HTTP server is required so the WebSocket upgrade can share the port.
const server = createServer(app);

// Realtime transport (see src/realtime/realtimeServer.ts for the rationale).
// Returned so shutdown can terminate every upgraded connection.
const wss = attachRealtimeServer(server);

// Bounded, repeatable retention cleanup.
reconcileOrphanedSessions()
  .then((markedStale) => {
    if (markedStale > 0) {
      console.log(
        `Realtime: marked ${markedStale} orphaned session(s) stale from a previous process`
      );
    }
  })
  .catch((error) => {
    console.error('Realtime: startup session reconciliation failed', error);
  });

pruneRealtimeHistory()
  .then(({ sessionsExpired, subscriptionsRevoked }) => {
    if (sessionsExpired > 0 || subscriptionsRevoked > 0) {
      console.log(
        `Realtime: expired ${sessionsExpired} session(s), revoked ${subscriptionsRevoked} obsolete subscription(s)`
      );
    }
  })
  .catch((error) => {
    console.error('Realtime: retention cleanup failed', error);
  });

server.listen(PORT, '0.0.0.0', () => {
  console.log(`Server running on port ${PORT}`);
  console.log(`Health check: http://localhost:${PORT}/health`);
  console.log(`Realtime endpoint: ${process.env.RAILWAY_ENVIRONMENT ? 'wss' : 'ws'}://localhost:${PORT}/realtime`);

  // Bound the replay window: outbox rows older than the retention policy are
  // pruned in the background. Reconnecting clients resynchronize authoritative
  // state, so they never depend on unbounded event history.
  pruneOutbox(
    Number(process.env.EVENT_OUTBOX_RETENTION_DAYS || 7),
    Number(process.env.EVENT_OUTBOX_MIN_RETAIN || 500)
  )
    .then((removed) => {
      if (removed > 0) console.log(`Pruned ${removed} expired outbox rows`);
    })
    .catch((error) => {
      console.error('Outbox prune failed', error);
    });
});

// Graceful shutdown.
//
// Platform orchestrators (Railway, Kubernetes, systemd) send SIGTERM to stop a
// process. Terminating upgraded WebSocket connections and closing the HTTP
// listener before disconnecting the database avoids truncated in-flight
// requests. A hard deadline is enforced so a hung connection cannot block the
// exit forever; platforms escalate to SIGKILL anyway.
let shuttingDown = false;

async function shutdown(signal: NodeJS.Signals): Promise<void> {
  if (shuttingDown) return;
  shuttingDown = true;

  console.log(`${signal} received; shutting down`);

  // Stop accepting new connections and terminate existing WebSocket clients.
  for (const client of wss.clients) {
    client.terminate();
  }

  // Node >= 18.2: drop keep-alive sockets so server.close() can complete.
  server.closeAllConnections?.();
  server.closeIdleConnections?.();

  const closed = new Promise<void>((resolve) => server.close(() => resolve()));

  await new Promise<void>((resolve) => {
    const timer = setTimeout(resolve, 10000);
    closed.then(() => {
      clearTimeout(timer);
      resolve();
    });
  });

  await wss.close();
  await prisma.$disconnect();

  console.log('Shutdown complete');
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

export default app;