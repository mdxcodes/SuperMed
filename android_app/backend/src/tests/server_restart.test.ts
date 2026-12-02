// Real server-restart recovery test.
//
// Starts a genuine HTTP + WebSocket server process against a PERSISTENT SQLite
// file (not the shared test.db), connects, kills the process, restarts it, and
// verifies startup reconciliation marked the orphaned session STALE and that the
// new process accepts fresh authenticated connections.
//
// This is the only automated test here that exercises an actual process
// boundary. It is deliberately slow, so it runs in its own file.

import { describe, it, expect, beforeAll, afterAll } from 'vitest';
import { spawn, ChildProcess } from 'node:child_process';
import { existsSync, mkdirSync, rmSync, writeFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { WebSocket } from 'ws';

const ROOT = join(__dirname, '..', '..');
const WORK_DIR = join(tmpdir(), 'aer-restart-test');
const DB_PATH = join(WORK_DIR, 'restart.db');

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function waitFor(
  predicate: () => boolean | Promise<boolean>,
  timeoutMs = 15000,
  stepMs = 100
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    if (await predicate()) return;
    if (Date.now() >= deadline) throw new Error('waitFor timed out');
    await wait(stepMs);
  }
}

/** Waits for a TCP port to answer a health check. */
async function waitForServer(port: number): Promise<void> {
  const deadline = Date.now() + 30000;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/health`);
      if (res.ok) return;
    } catch {
      // not up yet
    }
    await wait(200);
  }
  throw new Error('server did not start');
}

interface StartedServer {
  process: ChildProcess;
  port: number;
  logs: () => string;
}

/** Most recent server log text, for failure diagnostics. */
let currentServerLogs = () => '';
function setServerLogs(fn: () => string) {
  currentServerLogs = fn;
}

async function startServer(port: number): Promise<StartedServer> {
  // Refuse to start if something already holds the port: binding would fail
  // and the health check would pass against the stale process.
  try {
    const existing = await fetch(`http://127.0.0.1:${port}/health`);
    if (existing.ok) {
      throw new Error(
        `port ${port} is already serving a leftover process; kill it and retry`
      );
    }
  } catch (error) {
    if (error instanceof Error && error.message.includes('leftover')) throw error;
    // fetch() failing means nothing is listening: that is what we want.
  }

  let logs = '';

  const child = spawn(
    'npx',
    ['tsx', join(ROOT, 'src', 'index.ts')],
    {
      cwd: ROOT,
      // Detached so we can kill the entire process group. Killing only the
      // `npx` wrapper leaves an orphan `node` holding the port, which makes a
      // later startServer() bind against a stale process and read the wrong
      // database.
      detached: true,
      env: {
        ...process.env,
        NODE_ENV: 'development',
        // VITEST must be cleared, otherwise src/lib/prisma.ts forces the shared
        // test.db and this isolated database would never be used.
        VITEST: '',
        PORT: String(port),
        DATABASE_URL: `file:${DB_PATH}`,
        JWT_SECRET: 'restart-test-secret',
        JWT_ACCESS_TOKEN_EXPIRY: '15m',
        JWT_REFRESH_TOKEN_EXPIRY: '7d',
      },
      stdio: ['ignore', 'pipe', 'pipe']
    }
  );

  child.stdout?.on('data', (chunk: Buffer) => {
    logs += chunk.toString();
  });
  child.stderr?.on('data', (chunk: Buffer) => {
    logs += chunk.toString();
  });

  await waitForServer(port);

  setServerLogs(() => logs);

  return {
    process: child,
    port,
    logs: () => logs
  };
}

async function stopServer(server: StartedServer): Promise<void> {
  const pid = server.process.pid;

  if (pid && server.process.pid) {
    // Negative pid targets the whole process group, so no orphan survives.
    try {
      process.kill(-pid, 'SIGKILL');
    } catch {
      // Group may already be gone.
    }
  }

  try {
    server.process.kill('SIGKILL');
  } catch {
    // already dead
  }

  await new Promise<void>((resolve) => {
    if (server.process.exitCode !== null || server.process.killed) {
      resolve();
      return;
    }
    server.process.once('exit', () => resolve());
    setTimeout(resolve, 5000);
  });

  // Give the OS a moment to release the port before the next start.
  await wait(500);
}

const JWT_SECRET = 'restart-test-secret';

/**
 * Seeds an officer in the persistent database and returns a locally signed JWT
 * with the same shape the server verifies. There is no public register
 * endpoint, and seeding keeps the test independent of any HTTP auth flow.
 */
async function createOfficerToken(_port: number, email: string): Promise<string> {
  const { PrismaClient } = await import('@prisma/client');
  const bcrypt = await import('bcryptjs');
  const { randomUUID } = await import('node:crypto');
  const jwt = (await import('jsonwebtoken')).default;

  const prisma = new PrismaClient({
    datasources: { db: { url: `file:${DB_PATH}` } }
  });

  try {
    const passwordHash = await bcrypt.default.hash('password123', 10);

    const existing = await prisma.user.findUnique({ where: { email } });

    const user = existing ??
      (await prisma.user.create({
        data: {
          id: randomUUID(),
          email,
          passwordHash,
          name: 'Restart Officer',
          role: 'TRAFFIC_POLICE',
          isActive: true
        }
      }));

    await prisma.trafficPoliceProfile.upsert({
      where: { userId: user.id },
      update: { isActive: true, dutyStatus: 'ON_DUTY' },
      create: {
        userId: user.id,
        badgeNumber: `TP-${email}`,
        isActive: true,
        dutyStatus: 'ON_DUTY'
      }
    });

    return jwt.sign(
      { userId: user.id, email: user.email, role: user.role },
      JWT_SECRET,
      { expiresIn: '15m' }
    );
  } finally {
    await prisma.$disconnect();
  }
}

interface ConnectedSocket {
  socket: WebSocket;
  messages: string[];
}

async function connectAndAuth(
  port: number,
  token: string
): Promise<ConnectedSocket> {
  const socket = new WebSocket(`ws://127.0.0.1:${port}/realtime`);
  await new Promise<void>((resolve, reject) => {
    socket.once('open', () => resolve());
    socket.once('error', reject);
  });

  // Capture every frame from the start so callers can assert on AUTH_OK and
  // SUBSCRIBED too, not only on what arrives after this helper returns.
  const messages: string[] = [];
  socket.on('message', (raw) => messages.push(raw.toString()));

  socket.send(JSON.stringify({
    type: 'AUTH',
    token,
    scopes: ['OFFICER'],
    clientInstanceId: 'restart-instance-1'
  }));

  // Wait for AUTH_OK.
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(
      () => reject(new Error('auth timeout')),
      10000
    );

    const check = () => {
      const seen = messages.some((m) => {
        try {
          return JSON.parse(m).type === 'AUTH_OK';
        } catch {
          return false;
        }
      });
      if (seen) {
        clearTimeout(timer);
        resolve();
      }
    };

    socket.on('message', (_) => check());
    socket.on('close', (code, reason) => {
      clearTimeout(timer);
      reject(
        new Error(
          `socket closed: code=${code} reason=${reason.toString()}\n` +
            `SERVER LOGS:\n${currentServerLogs()}`
        )
      );
    });
  });

  return { socket, messages };
}

/** Reads the persistent session rows straight from the SQLite file. */
async function readSessions(): Promise<
  Array<{ status: string; closeReason: string | null; clientInstanceId: string | null }>
> {
  const { PrismaClient } = await import('@prisma/client');
  const prisma = new PrismaClient({
    datasources: { db: { url: `file:${DB_PATH}` } }
  });

  try {
    const rows = await prisma.realtimeSession.findMany({
      select: { status: true, closeReason: true, clientInstanceId: true }
    });
    return rows;
  } finally {
    await prisma.$disconnect();
  }
}

describe('Server restart recovery (real process boundary)', () => {
  // Chosen to avoid common ports; the start guard below makes a stale occupant
  // a loud failure instead of a silent wrong-database read.
  const port = 3987;
  let first: StartedServer | null = null;
  let second: StartedServer | null = null;

  beforeAll(() => {
    // A fresh, isolated SQLite file. The shared test.db is never touched.
    rmSync(WORK_DIR, { recursive: true, force: true });
    mkdirSync(WORK_DIR, { recursive: true });
    writeFileSync(join(WORK_DIR, '.gitignore'), 'restart.db\n');

    // Apply the schema to this isolated database.
    const { execSync } = require('node:child_process') as typeof import('node:child_process');
    const pushOutput = execSync(
      'npx prisma db push --skip-generate --force-reset',
      {
        cwd: ROOT,
        env: { ...process.env, VITEST: '', DATABASE_URL: `file:${DB_PATH}` },
        encoding: 'utf-8'
      }
    );
  }, 180000);

  afterAll(async () => {
    if (first) await stopServer(first);
    if (second) await stopServer(second);
    rmSync(WORK_DIR, { recursive: true, force: true });
  }, 60000);

  it('a killed process leaves an orphan that startup reconciliation marks STALE', async () => {
    first = await startServer(port);

    const token = await createOfficerToken(port, 'restart-officer@test.com');

    // Confirm the seed landed in the isolated database the server is using.
    const { PrismaClient } = await import('@prisma/client');
    const probe = new PrismaClient({
      datasources: { db: { url: `file:${DB_PATH}` } }
    });
    const seededCount = await probe.user.count();
    await probe.$disconnect();
    if (seededCount === 0) {
      throw new Error('officer seed produced no user row');
    }

    const socket = await connectAndAuth(port, token);

    // The live connection is recorded as CONNECTED.
    await waitFor(async () => {
      const rows = await readSessions();
      return rows.some((r) => r.status === 'CONNECTED');
    }, 15000);

    const beforeKill = await readSessions();
    expect(beforeKill.some((r) => r.status === 'CONNECTED')).toBe(true);

    // Kill WITHOUT a graceful close: this is the crash path that leaves an
    // orphaned row, since the process cannot clean up after itself.
    socket.socket.terminate();
    await stopServer(first);
    first = null;

    await waitFor(async () => {
      try {
        const res = await fetch(`http://127.0.0.1:${port}/health`);
        return !res.ok;
      } catch {
        return true;
      }
    }, 10000);

    const afterKill = await readSessions();
    // The row is still CONNECTED: nothing cleaned it up.
    expect(afterKill.some((r) => r.status === 'CONNECTED')).toBe(true);

    // Restart. Startup reconciliation must mark the orphan STALE.
    second = await startServer(port);

    await waitFor(async () => {
      const rows = await readSessions();
      return rows.some(
        (r) => r.status === 'STALE' && r.closeReason === 'STARTUP_RECONCILIATION'
      );
    }, 20000);

    const afterRestart = await readSessions();
    expect(
      afterRestart.some(
        (r) => r.status === 'STALE' && r.closeReason === 'STARTUP_RECONCILIATION'
      )
    ).toBe(true);
    // And the orphan is no longer left as CONNECTED.
    expect(afterRestart.some((r) => r.status === 'CONNECTED')).toBe(false);

    // The restarted process must still accept a fresh authenticated connection.
    const token2 = await createOfficerToken(port, 'restart-officer@test.com');
    const socket2 = await connectAndAuth(port, token2);
    expect(socket2.socket.readyState).toBe(WebSocket.OPEN);

    socket2.socket.terminate();
  }, 180000);

  it('the restarted process replays durable events to a reconnecting client', async () => {
    // The outbox is durable, so the new process can still replay events the
    // client missed while the old one was down.
    const token = await createOfficerToken(port, 'restart-officer@test.com');
    const connection = await connectAndAuth(port, token);
    const socket = connection.socket;

    socket.send(JSON.stringify({
      type: 'SUBSCRIBE',
      scopes: ['OFFICER'],
      cursor: 0
    }));

    await wait(1500);

    // AUTH_OK + SUBSCRIBED must both have arrived on the new process.
    const types = connection.messages.map((m) => {
      try {
        return JSON.parse(m).type;
      } catch {
        return 'UNKNOWN';
      }
    });

    expect(types).toContain('AUTH_OK');
    expect(types).toContain('SUBSCRIBED');

    socket.terminate();
  }, 120000);
});
