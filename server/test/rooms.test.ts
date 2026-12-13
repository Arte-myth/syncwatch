import { describe, it, expect, beforeAll, afterAll } from 'vitest';
import { WebSocket } from 'ws';
import { createSyncWatchServer, type SyncWatchAppInstance } from '../src/app.js';

let app: SyncWatchAppInstance;
let baseUrl: string;
let wsUrl: string;

function connectWs(): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    ws.once('open', () => resolve(ws));
    ws.once('error', reject);
  });
}

function nextJson(ws: WebSocket): Promise<Record<string, unknown>> {
  return new Promise((resolve) => {
    ws.once('message', (data) => {
      resolve(JSON.parse(data.toString()) as Record<string, unknown>);
    });
  });
}

function waitForType(
  ws: WebSocket,
  type: string,
  timeoutMs: number = 3000,
): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(
      () => reject(new Error(`Timeout waiting for ${type}`)),
      timeoutMs,
    );
    const handler = (data: Buffer) => {
      const msg = JSON.parse(data.toString()) as Record<string, unknown>;
      if (msg['type'] === type) {
        clearTimeout(timer);
        ws.off('message', handler);
        resolve(msg);
      }
    };
    ws.on('message', handler);
  });
}

beforeAll(async () => {
  app = createSyncWatchServer();
  await new Promise<void>((resolve) => app.server.listen(0, '127.0.0.1', resolve));
  const addr = app.server.address() as { port: number };
  baseUrl = `http://127.0.0.1:${addr.port}`;
  wsUrl = `ws://127.0.0.1:${addr.port}/ws`;
});

afterAll(async () => {
  await app.close();
});

describe('Rooms, Auth, Reconnect, Host Transfer & Chat', () => {
  it('creates a password-protected room, verifies GET /rooms/:code, rejects bad password', async () => {
    const createRes = await fetch(`${baseUrl}/rooms`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password: 'secret', maxMembers: 4 }),
    });
    expect(createRes.status).toBe(201);
    const created = (await createRes.json()) as {
      code: string;
      passwordRequired: boolean;
    };
    expect(created.code).toMatch(/^[A-HJ-NP-Z2-9]{6}$/);
    expect(created.passwordRequired).toBe(true);

    const getRes = await fetch(`${baseUrl}/rooms/${created.code}`);
    expect(getRes.status).toBe(200);
    const info = (await getRes.json()) as { exists: boolean; maxMembers: number };
    expect(info.exists).toBe(true);
    expect(info.maxMembers).toBe(4);

    // Wrong password rejected
    const ws = await connectWs();
    const errPromise = nextJson(ws);
    ws.send(
      JSON.stringify({
        type: 'hello',
        v: 1,
        displayName: 'Bob',
        roomCode: created.code,
        password: 'wrong',
      }),
    );
    const errMsg = await errPromise;
    expect(errMsg['type']).toBe('error');
    expect(errMsg['code']).toBe('WRONG_PASSWORD');
    ws.close();
  });

  it('joins two members, exchanges sanitized chat, transfers host on leave, and reconnects with resumeToken', async () => {
    const createRes = await fetch(`${baseUrl}/rooms`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({}),
    });
    const { code } = (await createRes.json()) as { code: string };

    const hostWs = await connectWs();
    const hostWelcomeP = waitForType(hostWs, 'welcome');
    hostWs.send(
      JSON.stringify({
        type: 'hello',
        v: 1,
        displayName: 'Alice',
        roomCode: code,
      }),
    );
    const hostWelcome = await hostWelcomeP;
    expect(hostWelcome['role']).toBe('host');
    const aliceToken = hostWelcome['resumeToken'] as string;

    const guestWs = await connectWs();
    const guestWelcomeP = waitForType(guestWs, 'welcome');
    guestWs.send(
      JSON.stringify({
        type: 'hello',
        v: 1,
        displayName: 'Bob',
        roomCode: code,
      }),
    );
    const guestWelcome = await guestWelcomeP;
    expect(guestWelcome['role']).toBe('participant');

    // Chat exchange + XSS escaping
    const bobChatP = waitForType(guestWs, 'chat');
    hostWs.send(
      JSON.stringify({
        type: 'chat',
        v: 1,
        text: '<script>hi</script>',
      }),
    );
    const bobChat = await bobChatP;
    expect(bobChat['text']).toBe('&lt;script&gt;hi&lt;/script&gt;');
    expect(bobChat['senderName']).toBe('Alice');

    // Host leaves -> Bob promoted to host
    const bobMembersP = waitForType(guestWs, 'members');
    hostWs.close();
    const bobMembers = await bobMembersP;
    const list = bobMembers['members'] as Array<{ displayName: string; role: string }>;
    expect(list.length).toBe(1);
    expect(list[0]?.displayName).toBe('Bob');
    expect(list[0]?.role).toBe('host');

    // Alice reconnects with resumeToken -> same memberId preserved
    const aliceReWs = await connectWs();
    const aliceReWelcomeP = waitForType(aliceReWs, 'welcome');
    aliceReWs.send(
      JSON.stringify({
        type: 'hello',
        v: 1,
        displayName: 'Alice',
        roomCode: code,
        resumeToken: aliceToken,
      }),
    );
    const aliceReWelcome = await aliceReWelcomeP;
    expect(aliceReWelcome['memberId']).toBe(hostWelcome['memberId']);

    guestWs.close();
    aliceReWs.close();
  });

  it('enforces playback commands & controlMode=hostOnly', async () => {
    const createRes = await fetch(`${baseUrl}/rooms`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ controlMode: 'hostOnly' }),
    });
    const { code } = (await createRes.json()) as { code: string };

    const hostWs = await connectWs();
    const w1 = waitForType(hostWs, 'welcome');
    hostWs.send(JSON.stringify({ type: 'hello', v: 1, displayName: 'Host', roomCode: code }));
    await w1;

    const guestWs = await connectWs();
    const w2 = waitForType(guestWs, 'welcome');
    guestWs.send(JSON.stringify({ type: 'hello', v: 1, displayName: 'Guest', roomCode: code }));
    await w2;

    // Guest play rejected
    const errP = waitForType(guestWs, 'error');
    guestWs.send(JSON.stringify({ type: 'cmd.play', v: 1 }));
    const err = await errP;
    expect(err['code']).toBe('FORBIDDEN');

    // Host play accepted and broadcast
    const stateP = waitForType(guestWs, 'state');
    hostWs.send(JSON.stringify({ type: 'cmd.play', v: 1 }));
    const state = await stateP;
    expect(state['playing']).toBe(true);
    expect(state['seq']).toBe(1);

    hostWs.close();
    guestWs.close();
  });

  it('extracts X-Forwarded-For first IP for rate limiting behind reverse proxies', async () => {
    const { getClientIp } = await import('../src/utils/client_ip.js');
    const fakeReq = {
      headers: { 'x-forwarded-for': '203.0.113.9, 172.18.0.2' },
      socket: { remoteAddress: '172.18.0.2' },
    } as unknown as import('node:http').IncomingMessage;
    expect(getClientIp(fakeReq)).toBe('203.0.113.9');
  });
});
