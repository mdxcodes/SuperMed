# Configuration reference

Every variable the backend actually reads. Name, purpose, default and
visibility. Names are taken verbatim from `backend/src`.

Legend: **Req.** = the process will not work correctly without it.
**Secret** = never commit, never log, never echo.

---

## Runtime

| Name | Purpose | Default | Notes |
| --- | --- | --- | --- |
| `PORT` | HTTP + WebSocket listen port | `3000` locally | **Req.** on Railway, where the platform injects it. Do not set manually there. |
| `NODE_ENV` | Runtime mode | unset | `development` or `production`. Do **not** set `test`; that selects the local test database. |
| `VITEST` | Test-run marker | unset | Set by the test runner. Setting it outside tests forces the local `test.db`. |

## Database

| Name | Purpose | Notes |
| --- | --- | --- |
| `DATABASE_URL` | Application runtime connection | **Req.** Local SQLite: `file:./dev.db`. Production: Neon **pooled** URL. |
| `DIRECT_URL` | Migration/admin connection | Production only. Neon **direct** (non-pooled) URL. Only read by `prisma/schema.postgres.prisma`. |

Both database URLs are **Secret**. They contain credentials.

Use the **pooled** host for `DATABASE_URL` (the app holds a connection for its
lifetime) and the **direct** host for `DIRECT_URL` (migrations create advisory
locks and must not be behind PgBouncer in transaction-pooling mode).

## Authentication

| Name | Purpose | Default | Notes |
| --- | --- | --- | --- |
| `JWT_SECRET` | Signs access and refresh tokens | unset | **Req.** **Secret.** Changing it invalidates every outstanding token. Generate with `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"`. |
| `JWT_ACCESS_TOKEN_EXPIRY` | Access token lifetime | `15m` | Optional. Any `jsonwebtoken` timespan value. |
| `JWT_REFRESH_TOKEN_EXPIRY` | Refresh token lifetime | `7d` | Optional. |

**Never log `JWT_SECRET`, a token, or a database connection string.** The
backend does not print any of them in normal operation.

## CORS

| Name | Purpose | Default |
| --- | --- | --- |
| `CORS_ORIGIN` | Allowed HTTP origins, comma-separated | `http://localhost:3000` |

Mostly relevant to web clients. Native Flutter clients are not affected the
same way, but set it to the deployed origin for correctness.

## Realtime

All optional; each has a working default.

| Name | Purpose | Default | Unit |
| --- | --- | --- | --- |
| `REALTIME_QUEUE_MAX_MESSAGES` | Per-connection outbound queue depth | `500` | messages |
| `REALTIME_QUEUE_MAX_BYTES` | Per-connection outbound queue size | `4194304` | bytes |
| `REALTIME_HEARTBEAT_INTERVAL_MS` | Server ping cadence | `25000` | ms |
| `REALTIME_HEARTBEAT_TIMEOUT_MS` | Stale-connection deadline | `90000` | ms |
| `REALTIME_AUTH_TIMEOUT_MS` | Window to send the first `AUTH` | `5000` | ms |

Tuning note: `REALTIME_HEARTBEAT_TIMEOUT_MS` must be comfortably larger than
`REALTIME_HEARTBEAT_INTERVAL_MS`. A slow mobile network plus a backgrounded
process already suspend the socket deliberately, so do not shorten the timeout
to force liveness.

## Event outbox retention

| Name | Purpose | Default |
| --- | --- | --- |
| `EVENT_OUTBOX_RETENTION_DAYS` | Replay window age | `7` days |
| `EVENT_OUTBOX_MIN_RETAIN` | Minimum recent rows kept | `500` |

Replay is bounded by these two values. If a client is disconnected longer than
the window, recovery falls back to REST resynchronization, which is why neither
value affects correctness — only convenience.

## Traffic officer assignment

| Name | Purpose | Default |
| --- | --- | --- |
| `TRAFFIC_MAX_ACTIVE_TASKS_PER_OFFICER` | Workload cap per officer | `3` |
| `TRAFFIC_LOCATION_FRESHNESS_MS` | Current-location freshness window | `300000` (5 min) |
| `TRAFFIC_ALLOW_BASE_FALLBACK` | Allow the designated base location fallback | `true` |
| `TRAFFIC_ELIGIBLE_DUTY_STATUSES` | Duty statuses eligible for automatic assignment | `ON_DUTY` |

`TRAFFIC_LOCATION_FRESHNESS_MS` is the freshness policy from Milestone 4. A
measurement older than this is treated as stale, never as live, and the base
fallback is recorded distinctly as `BASE_LOCATION`.

## Verification without exposing values

| To check | Command |
| --- | --- |
| Server healthy | `curl -s https://<host>/health` |
| Auth works | `curl -s -o /dev/null -w '%{http_code}\n' -X POST .../auth/login -d '{...}'` → `200` or `401` |
| Variable is set but unknown | `railway variables --kv | grep '^JWT_SECRET'` prints the name only, not the value |
| Migration state | `railway run -- npm run db:migrate:status:postgres` |
| Client provider matches URL | Regenerate, then look for `Provider mismatch` in logs |
| Realtime metrics | `GET /admin/realtime/metrics` with an admin token — counts only, no payloads |

---

## Where each variable belongs

| Variable | Local `.env` | Railway |
| --- | --- | --- |
| `PORT` | optional | **no** — injected |
| `NODE_ENV` | `development` | `production` |
| `DATABASE_URL` | `file:./dev.db` | Neon pooled URL |
| `DIRECT_URL` | not needed | Neon direct URL |
| `JWT_SECRET` | dev value | strong random value |
| `JWT_ACCESS_TOKEN_EXPIRY` | `15m` | `15m` |
| `JWT_REFRESH_TOKEN_EXPIRY` | `7d` | `7d` |
| `CORS_ORIGIN` | `http://localhost:3000` | Railway origin |
| All `REALTIME_*` | optional | optional |
| All `EVENT_OUTBOX_*` | optional | optional |
| All `TRAFFIC_*` | optional | optional |

`backend/.env.example` documents the same list with example values and is safe
to commit; `backend/.env` is gitignored and must never be committed.
