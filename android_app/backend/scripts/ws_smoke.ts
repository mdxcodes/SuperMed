// Manual smoke test for the realtime WebSocket endpoint.
// Run: npx tsx scripts/ws_smoke.ts

import WebSocket from 'ws';

const BASE = 'ws://localhost:3000/realtime';

async function login(email: string): Promise<string> {
  const res = await fetch('http://localhost:3000/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'password123' })
  });
  const body = await res.json();
  return body.accessToken;
}

const wait = (ms: number) => new Promise(r => setTimeout(r, ms));

async function main() {
  console.log('--- 1. unauthenticated connection is rejected ---');
  await new Promise<void>((resolve) => {
    const ws = new WebSocket(BASE);
    let closed = false;
    ws.on('open', () => {
      ws.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: [] }));
    });
    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      console.log('   received:', JSON.stringify(msg));
      if (msg.type === 'AUTH_FAILED' || msg.type === 'ERROR') {
        if (!closed) {
          closed = true;
          ws.close();
          resolve();
        }
      }
    });
    ws.on('close', () => resolve());
    setTimeout(resolve, 4000);
  });

  console.log('--- 2. invalid token is rejected ---');
  await new Promise<void>((resolve) => {
    const ws = new WebSocket(BASE);
    ws.on('open', () => {
      ws.send(JSON.stringify({ type: 'AUTH', token: 'not-a-real-jwt', scopes: [] }));
    });
    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      console.log('   received:', JSON.stringify(msg));
    });
    ws.on('close', (code) => {
      console.log('   close code:', code);
      resolve();
    });
    setTimeout(resolve, 4000);
  });

  console.log('--- 3. authenticated officer connects, subscribes, gets cursor ---');
  const officerToken = await login('traffic1@test.com');

  const officerWs = await new Promise<WebSocket>((resolve, reject) => {
    const ws = new WebSocket(BASE);
    ws.on('open', () => {
      ws.send(JSON.stringify({
        type: 'AUTH',
        token: officerToken,
        scopes: ['OFFICER']
      }));
    });
    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      if (msg.type === 'AUTH_OK') {
        console.log('   AUTH_OK role:', msg.role, 'cursor:', msg.cursor);
        ws.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
      }
      if (msg.type === 'SUBSCRIBED') {
        console.log('   SUBSCRIBED cursor:', msg.cursor);
        resolve(ws);
      }
    });
    ws.on('error', reject);
    setTimeout(() => reject(new Error('auth timeout')), 6000);
  });

  console.log('--- 4. activity produces events for the officer ---');
  const received: any[] = [];
  officerWs.on('message', (raw) => {
    const msg = JSON.parse(raw.toString());
    if (msg.type === 'EVENT' || msg.type === 'EVENTS') {
      received.push(msg);
      console.log(
        '   event:',
        msg.event?.eventType ?? msg.events?.map((e: any) => e.eventType).join(',')
      );
    }
  });

  // Re-subscribe from cursor 0 to force a replay of everything visible.
  officerWs.send(JSON.stringify({ type: 'SUBSCRIBE', scopes: ['OFFICER'], cursor: 0 }));
  await wait(1500);
  console.log('   total events received:', received.length);

  console.log('--- 5. PING/PONG ---');
  await new Promise<void>((resolve) => {
    officerWs.once('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      console.log('   pong:', msg.type, msg.timestamp ? 'with timestamp' : '');
      resolve();
    });
    officerWs.send(JSON.stringify({ type: 'PING' }));
    setTimeout(resolve, 3000);
  });

  console.log('--- 6. LOGOUT closes the connection ---');
  await new Promise<void>((resolve) => {
    officerWs.once('close', (code) => {
      console.log('   close code:', code);
      resolve();
    });
    officerWs.send(JSON.stringify({ type: 'LOGOUT' }));
    setTimeout(resolve, 3000);
  });

  console.log('smoke test complete');
  process.exit(0);
}

main().catch((e) => {
  console.error('smoke test failed:', e);
  process.exit(1);
});
