import express from 'express';
import cors from 'cors';
import { createServer } from 'node:http';
import { WebSocketServer } from 'ws';
import { env } from './config/env';
import authRoutes from './routes/auth.routes';
import emergencyRoutes from './routes/emergencies.routes';
import trafficRoutes from './routes/traffic';
import { pool } from './db/pool';

const app=express();

// --- CORS: allow all origins with credentials (mobile apps & web dashboards) ---
app.use(cors({ origin: true, credentials: true }));
app.use(express.json({limit:'64kb'}));

// --- Mount ALL route groups under BOTH /api/v1/... AND root / ---
// This ensures /api/v1/auth/login and /auth/login resolve identically.
app.use('/api/v1/auth', authRoutes);
app.use('/api/v1/emergencies', emergencyRoutes);
app.use('/api/v1/traffic', trafficRoutes);
app.use('/api/v1/route-segments', trafficRoutes); // route-segments endpoints
app.use('/api/v1/admin', (req,res,next)=>next()); // admin routes placeholder

// Root-level routes (aliases for /api/v1/*)
app.use('/auth', authRoutes);
app.use('/emergencies', emergencyRoutes);
app.use('/traffic', trafficRoutes);
app.use('/route-segments', trafficRoutes);

// --- Health endpoints (both /health and /api/v1/health) ---
app.get('/health', async (_req,res)=>{
  try { await pool.query('SELECT 1'); res.json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'connected' }); }
  catch { res.status(503).json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'down' }); }
});
app.get('/api/v1/health', async (_req,res)=>{
  try { await pool.query('SELECT 1'); res.json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'connected' }); }
  catch { res.status(503).json({ status: 'ok', timestamp: new Date().toISOString(), uptime: process.uptime(), db: 'down' }); }
});

// --- Meta endpoint ---
app.get('/api/v1/meta',(_req,res)=>res.json({roles:['PATIENT','OPERATOR','TRAFFIC_POLICE','PROVIDER','ADMIN'],apiVersion:'v1'}));

// --- All other /api/v1/* routes ---
app.use('/api/v1/auth', authRoutes);
app.use('/api/v1/emergencies', emergencyRoutes);

// --- Global Express error handler: structured JSON, never HTML error pages ---
app.use((err:any,_req:any,res:any,_next:any)=>{
  const status=err?.status ?? 500;
  const code=err?.code ?? 'INTERNAL_ERROR';
  res.status(status).json({ error: { code, message: err.message || 'Internal server error' } });
});

const server=createServer(app);
const wss=new WebSocketServer({server,path:env.WS_PATH});
wss.on('connection',socket=>socket.send(JSON.stringify({type:'connected',version:'1.0'})));

server.listen(env.PORT, '0.0.0.0',()=>console.log(`API listening on 0.0.0.0:${env.PORT}`));