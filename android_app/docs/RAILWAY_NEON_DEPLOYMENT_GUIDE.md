# Railway + Neon PostgreSQL deployment guide

This guide takes the backend from the current local SQLite setup to a deployed
Railway service backed by Neon PostgreSQL.

**Read Phase 2 (schema choice) before running any command.** The backend keeps
SQLite for local development; production uses a second Prisma schema file.

---

## Architecture summary

| Concern | Local development | Production |
| --- | --- | --- |
| Database | SQLite (`prisma/dev.db`) | Neon PostgreSQL |
| Prisma schema | `prisma/schema.prisma` | `prisma/schema.postgres.prisma` |
| Generated client | SQLite | PostgreSQL |
| Migrations | `prisma db push` | `prisma/migrations/` via `migrate deploy` |
| Migrations location | n/a | PostgreSQL only |
| Process | single instance | single instance (realtime is single-instance) |

**Why two schema files:** Prisma resolves a single `provider` per schema file,
so one file cannot serve both SQLite (local) and PostgreSQL (production). The
two files are near-identical and must be kept in sync manually — a schema
change means editing both.

> **Critical:** Prisma generates ONE client per `node_modules`. The generated
> client must match the provider of the URL it actually connects to, or every
> query fails with `Error validating datasource: the URL must start with the
> protocol file:` / `postgresql://`. Regenerating the client does **not** affect
> an already-running process, so always regenerate before starting.

---

## Phase 1 — Local preparation

```bash
cd backend

# 1. Confirm the baseline is green before changing anything
npx tsc --noEmit
npm test

# 2. Back up the local SQLite database (never reset or delete it)
cp prisma/dev.db prisma/dev.db.backup-$(date +%Y%m%d-%H%M%S)

# 3. Verify the backup is readable
sqlite3 prisma/dev.db.backup-* "PRAGMA integrity_check;"
```

The backup is gitignored (`backend/prisma/*.backup-*`), so it is never
committed.

---

## Phase 2 — Create the Neon project (owner action)

1. In the Neon console, create a project and a database.
2. Copy **both** connection strings from the connection dialog:
   - **Pooled** — used at runtime. Hostname contains `-pooler`.
   - **Direct** — used for migrations. Hostname contains no `-pooler`.
3. Note the database name and branch.

**Do not paste these into source, `docs/`, or Git.** They belong only in
Railway variables (Phase 4).

---

## Phase 3 — Verify the migration on a throwaway database (optional but recommended)

This is what was used during the migration handoff, and it is the only way to
confirm the migration works before touching the production database.

```bash
# Start a disposable PostgreSQL on port 55432
initdb -D /tmp/aer-pg -U postgres --auth=trust
pg_ctl -D /tmp/aer-pg -l /tmp/aer-pg.log -o "-p 55432 -k /tmp" start
psql -U postgres -p 55432 -h 127.0.0.1 -c "CREATE DATABASE aer_check;"

# Apply the version-controlled migration (the production path)
cd backend
DATABASE_URL="postgresql://postgres@127.0.0.1:55432/aer_check" \
DIRECT_URL="postgresql://postgres@127.0.0.1:55432/aer_check" \
npm run db:migrate:deploy:postgres

# Confirm there is no drift between schema and database
DATABASE_URL="postgresql://postgres@127.0.0.1:55432/aer_check" \
DIRECT_URL="postgresql://postgres@127.0.0.1:55432/aer_check" \
npx prisma migrate diff \
  --from-schema-datasource prisma/schema.postgres.prisma \
  --to-schema-datamodel prisma/schema.postgres.prisma \
  --script
```

Expected output for the diff is `-- This is an empty migration.`, meaning the
database matches the schema exactly.

Clean up when done:

```bash
pg_ctl -D /tmp/aer-pg stop
rm -rf /tmp/aer-pg
```

---

## Phase 4 — Configure Railway (owner action)

Create a service from the repository root. Set the following variables in
**Railway → Variables**. Values are placeholders; use the real Neon strings.

| Variable | Value |
| --- | --- |
| `NODE_ENV` | `production` |
| `DATABASE_URL` | Neon **pooled** connection string |
| `DIRECT_URL` | Neon **direct** connection string |
| `JWT_SECRET` | output of `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"` |
| `JWT_ACCESS_TOKEN_EXPIRY` | `15m` |
| `JWT_REFRESH_TOKEN_EXPIRY` | `7d` |
| `CORS_ORIGIN` | `https://<your-service>.up.railway.app` |

Optional but recommended (defaults are safe):

| Variable | Default |
| --- | --- |
| `REALTIME_QUEUE_MAX_MESSAGES` | 500 |
| `REALTIME_QUEUE_MAX_BYTES` | 4194304 |
| `REALTIME_HEARTBEAT_INTERVAL_MS` | 25000 |
| `REALTIME_HEARTBEAT_TIMEOUT_MS` | 90000 |
| `EVENT_OUTBOX_RETENTION_DAYS` | 7 |
| `TRAFFIC_MAX_ACTIVE_TASKS_PER_OFFICER` | 3 |

Do **not** set `PORT` — Railway injects it.

### Service commands

Set these in **Railway → Settings → Deploy**:

- **Root Directory:** `backend`
- **Build Command:**
  ```bash
  npm ci && npm run generate:postgres && npm run build
  ```
- **Release Command:**
  ```bash
  npm run db:migrate:deploy:postgres
  ```
- **Start Command:**
  ```bash
  npm start
  ```

### Why this exact order

`npm ci` runs `postinstall` → `prisma generate`, which builds a **SQLite**
client because that is the repository default. Without the explicit
`generate:postgres` step the deployed process would connect to Neon with a
SQLite client and fail on every query.

The release command runs migrations **once per deploy, before the new instance
serves traffic**. Realtime session reconciliation is deliberately
single-instance: run one replica, or the in-memory session map and bounded
outbound queue become inconsistent.

---

## Phase 5 — Deploy and verify

```bash
# From the repo, or let Railway deploy on push:
git push origin main

# Health check (no auth required)
curl https://<your-service>.up.railway.app/health

# Expected
# {"status":"ok","timestamp":"..."}
```

Then verify authentication:

```bash
# 200 with demo accounts (see Phase 6), or 401 if none exist yet
curl -X POST https://<your-service>.up.railway.app/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"admin@example.com","password":"REDACTED"}'
```

Check migration status if unsure:

```bash
railway run --service <name> -- npm run db:migrate:status:postgres
```

---

## Phase 6 — Accounts in the deployed database

**Accounts in local SQLite are not present in Neon.** There is no automatic
production seeding, by design: no demo passwords are committed, and no insecure
accounts are created for you.

Create accounts explicitly against the production database, through Railway's
connect shell:

```bash
railway run --service <name> -- shell
```

Then use the project's own hashing so password handling matches authentication:

```bash
node -e "
const bcrypt = require('bcryptjs');
const { PrismaClient } = require('@prisma/client');
const p = new PrismaClient();
(async () => {
  const email = 'admin@your-org.example';
  const password = process.env.INITIAL_ADMIN_PASSWORD;
  if (!password) { console.error('INITIAL_ADMIN_PASSWORD is required'); process.exit(1); }
  const exists = await p.user.findUnique({ where: { email } });
  if (exists) { console.log('already exists:', email); process.exit(0); }
  await p.user.create({
    data: { email, passwordHash: await bcrypt.hash(password, 10), name: 'Administrator', role: 'ADMIN' }
  });
  console.log('created admin:', email);
  await p.$disconnect();
})();
"
```

Set `INITIAL_ADMIN_PASSWORD` in your shell for that one command only. It is
never logged, never written to a variable in Railway, and never committed.

For the Traffic Police demo, also seed officer locations and junctions, because
assignment is location-aware:

- `GET /traffic/me/location` writes an officer's duty location, and
- junctions carry the coordinates that ranking uses.

Add these through the API once an admin exists, then confirm ranking:

```bash
curl https://<your-service>.up.railway.app/admin/realtime/metrics \
  -H "Authorization: Bearer $ADMIN_TOKEN"
```

---

## Phase 7 — Connect the Flutter app

The app reads `--dart-define=API_BASE_URL=...` at build time. The WebSocket URL
is derived from it (`https://` → `wss://`), so one flag is enough.

| Target | Command |
| --- | --- |
| Android emulator | `flutter run` (defaults to `http://10.0.2.2:3000`) |
| Physical phone, local backend | `flutter run --dart-define=API_BASE_URL=http://192.168.1.x:3000` |
| Production | `flutter run --release --dart-define=API_BASE_URL=https://<your-service>.up.railway.app` |

Do not leave a developer LAN address as the default in
`lib/core/config/app_config.dart`; the checked-in default is the emulator
address, and every other target passes the flag.

The Flutter client preserves the existing contract:
JWT in the first WebSocket message, cursor-based replay with dedupe, bounded
reconnect backoff, foreground-only on-duty location refresh, and logout
tearing the socket down.

---

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `URL must start with the protocol file:` | SQLite client generated, Postgres URL supplied | `npm run generate:postgres`, then restart |
| `URL must start with the protocol postgresql://` | PostgreSQL client generated, SQLite URL supplied | `npx prisma generate --schema prisma/schema.prisma` |
| `PERMISSION DENIED in DATABASE` | Wrong database role or branch | Check the `DATABASE_URL` role and branch |
| `Error: P1001: Can't reach database server` | Pooled URL used for a migration | Use `DIRECT_URL` for migrate commands |
| Migrations run but the app cannot connect | `postinstall` overwrote the client | Confirm build order is `generate:postgres && build` |
| WebSocket fails on `403`/`400` | Proxy terminating the upgrade | Ensure Railway exposes the service on HTTP/1.1 with upgrade allowed |

---

## What was verified and what was not

Verified locally during handoff:

- The migration applies cleanly to an empty PostgreSQL database.
- `migrate deploy` is idempotent.
- No schema drift after deployment.
- The full emergency lifecycle runs end to end on PostgreSQL, including
  matching, corridor activation, realtime task delivery, clearance
  propagation, blockage, reconnect replay and session persistence.
- `/health`, login, wrong-password rejection, protected-route auth and
  `/admin/realtime/metrices` role restriction all behave correctly on
  PostgreSQL.

**Not verified:** anything requiring account access — the actual Neon
provision, the Railway deploy, public connectivity, and phone login. Those are
owner steps.
