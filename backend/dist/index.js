"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const cors_1 = __importDefault(require("cors"));
const node_http_1 = require("node:http");
const ws_1 = require("ws");
const env_1 = require("./config/env");
const auth_routes_1 = __importDefault(require("./routes/auth.routes"));
const emergencies_routes_1 = __importDefault(require("./routes/emergencies.routes"));
const traffic_1 = __importDefault(require("./routes/traffic"));
const pool_1 = require("./db/pool");
const app = (0, express_1.default)();
// --- CORS: allow all origins with credentials (mobile apps & web dashboards) ---
app.use((0, cors_1.default)({ origin: true, credentials: true }));
app.use(express_1.default.json({ limit: '64kb' }));
// --- Mount ALL route groups under BOTH /api/v1/... AND root / ---
// This ensures /api/v1/auth/login and /auth/login resolve identically.
app.use('/api/v1/auth', auth_routes_1.default);
app.use('/api/v1/emergencies', emergencies_routes_1.default);
app.use('/api/v1/traffic', traffic_1.default);
app.use('/api/v1/route-segments', traffic_1.default); // route-segments endpoints
app.use('/api/v1/admin', (req, res, next) => next()); // admin routes placeholder
// Root-level routes (aliases for /api/v1/*)
app.use('/auth', auth_routes_1.default);
app.use('/emergencies', emergencies_routes_1.default);
app.use('/traffic', traffic_1.default);
app.use('/route-segments', traffic_1.default);
// --- Health endpoints (both /health and /api/v1/health) ---
app.get('/health', async (_req, res) => {
    try {
        await pool_1.pool.query('SELECT 1');
        res.json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'connected' });
    }
    catch {
        res.status(503).json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'down' });
    }
});
app.get('/api/v1/health', async (_req, res) => {
    try {
        await pool_1.pool.query('SELECT 1');
        res.json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'connected' });
    }
    catch {
        res.status(503).json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'down' });
    }
});
// --- Meta endpoint ---
app.get('/api/v1/meta', (_req, res) => res.json({ roles: ['PATIENT', 'OPERATOR', 'TRAFFIC_POLICE', 'PROVIDER', 'ADMIN'], apiVersion: 'v1' }));
// --- All other /api/v1/* routes ---
app.use('/api/v1/auth', auth_routes_1.default);
app.use('/api/v1/emergencies', emergencies_routes_1.default);
// --- Global Express error handler: structured JSON, never HTML error pages ---
app.use((err, _req, res, _next) => {
    const status = err?.status ?? 500;
    const code = err?.code ?? 'INTERNAL_ERROR';
    res.status(status).json({ error: { code, message: err.message || 'Internal server error' } });
});
const server = (0, node_http_1.createServer)(app);
const wss = new ws_1.WebSocketServer({ server, path: env_1.env.WS_PATH });
wss.on('connection', socket => socket.send(JSON.stringify({ type: 'connected', version: '1.0' })));
server.listen(env_1.env.PORT, '0.0.0.0', () => console.log(`API listening on 0.0.0.0:${env_1.env.PORT}`));
