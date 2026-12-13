import crypto from 'node:crypto';
import { describe, it, expect, beforeAll, afterAll } from 'vitest';
import { WebSocket } from 'ws';
import { createSyncWatchServer, type SyncWatchAppInstance } from '../src/app.js';
import { mintCoturnCredentials, mintLiveKitJwt } from '../src/routes/tokens.js';

let app: SyncWatchAppInstance;
let baseUrl: string;
let wsUrl: string;

beforeAll(async () => {
  app = createSyncWatchServer();
  await new Promise<void>((r) => app.server.listen(0, '127.0.0.1', r));
  const addr = app.server.address() as { port: number };
  baseUrl = `http://127.0.0.1:${addr.port}`;
  wsUrl = `ws://127.0.0.1:${addr.port}/ws`;
});

afterAll(async () => {
  await app.close();
});

describe('LiveKit & coturn token minting', () => {
  it('mints valid HS256 LiveKit JWT and coturn HMAC credentials', () => {
    const jwt = mintLiveKitJwt({
      apiKey: 'testkey',
      apiSecret: 'testsecret',
      roomName: 'syncwatch_ABC234',
      identity: 'member-1',
      name: 'Alice',
    });
    const [hdr, payload, sig] = jwt.split('.');
    expect(hdr && payload && sig).toBeTruthy();

    const expectedSig = crypto
      .createHmac('sha256', 'testsecret')
      .update(`${hdr}.${payload}`)
      .digest('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
    expect(sig).toBe(expectedSig);

    const turn = mintCoturnCredentials({
      secret: 'turn-secret',
      host: 'turn.example.com',
      port: 3478,
      memberId: 'member-1',
      ttlSeconds: 3600,
    });
    expect(turn.username).toMatch(/^\d+:member-1$/);
    expect(turn.uris).toContain('turns:turn.example.com:5349?transport=tcp');
  });

  it('POST /rooms/:code/livekit-token authorizes active room members only', async () => {
    const res = await fetch(`${baseUrl}/rooms`, { method: 'POST', body: '{}' });
    const { code } = (await res.json()) as { code: string };

    // Non-member rejected
    const forbiddenRes = await fetch(`${baseUrl}/rooms/${code}/livekit-token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ memberId: 'fake', displayName: 'Nobody' }),
    });
    expect(forbiddenRes.status).toBe(403);

    // Join over WS
    const ws = new WebSocket(wsUrl);
    await new Promise<void>((r) => ws.once('open', r));
    const welcomeP = new Promise<Record<string, unknown>>((resolve) => {
      ws.once('message', (d) => resolve(JSON.parse(d.toString()) as Record<string, unknown>));
    });
    ws.send(JSON.stringify({ type: 'hello', v: 1, displayName: 'Alice', roomCode: code }));
    const welcome = await welcomeP;
    const memberId = welcome['memberId'] as string;

    const okRes = await fetch(`${baseUrl}/rooms/${code}/livekit-token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ memberId, displayName: 'Alice' }),
    });
    expect(okRes.status).toBe(200);
    const body = (await okRes.json()) as { token: string; roomName: string };
    expect(body.roomName).toBe(`syncwatch_${code}`);
    expect(body.token.split('.').length).toBe(3);

    const turnRes = await fetch(
      `${baseUrl}/rooms/${code}/turn-credentials?memberId=${memberId}`,
    );
    expect(turnRes.status).toBe(200);

    ws.close();
  });
});
