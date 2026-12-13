import crypto from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { z } from 'zod';
import { env } from '../config/env.js';
import type { RoomStore } from '../store/room_store.js';

const LiveKitTokenBodySchema = z.object({
  memberId: z.string().min(1).max(128),
  displayName: z.string().trim().min(1).max(32),
});

function base64Url(input: Buffer | string): string {
  const buf = typeof input === 'string' ? Buffer.from(input, 'utf8') : input;
  return buf
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

export function mintLiveKitJwt(params: {
  apiKey: string;
  apiSecret: string;
  roomName: string;
  identity: string;
  name: string;
  ttlSeconds?: number;
}): string {
  const now = Math.floor(Date.now() / 1000);
  const exp = now + (params.ttlSeconds ?? 900);

  const header = base64Url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = base64Url(
    JSON.stringify({
      iss: params.apiKey,
      sub: params.identity,
      nbf: now - 10,
      exp,
      name: params.name,
      video: {
        room: params.roomName,
        roomJoin: true,
        canPublish: true,
        canSubscribe: true,
        canPublishData: false,
      },
    }),
  );

  const sig = crypto
    .createHmac('sha256', params.apiSecret)
    .update(`${header}.${payload}`)
    .digest();

  return `${header}.${payload}.${base64Url(sig)}`;
}

export function mintCoturnCredentials(params: {
  secret: string;
  host: string;
  port: number;
  memberId: string;
  ttlSeconds: number;
}): {
  username: string;
  credential: string;
  ttlSeconds: number;
  uris: string[];
} {
  const expiry = Math.floor(Date.now() / 1000) + params.ttlSeconds;
  const username = `${expiry}:${params.memberId}`;
  const credential = crypto
    .createHmac('sha1', params.secret)
    .update(username)
    .digest('base64');

  return {
    username,
    credential,
    ttlSeconds: params.ttlSeconds,
    uris: [
      `stun:${params.host}:${params.port}`,
      `turn:${params.host}:${params.port}?transport=udp`,
      `turn:${params.host}:${params.port}?transport=tcp`,
      `turns:${params.host}:5349?transport=tcp`,
    ],
  };
}

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  });
  res.end(JSON.stringify(body));
}

export async function handleLiveKitToken(
  req: IncomingMessage,
  res: ServerResponse,
  code: string,
  store: RoomStore,
): Promise<void> {
  const room = store.getRoom(code);
  if (!room) {
    return sendJson(res, 404, { error: 'ROOM_NOT_FOUND' });
  }

  const chunks: Buffer[] = [];
  for await (const chunk of req) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  let body: unknown = {};
  try {
    const raw = Buffer.concat(chunks).toString('utf8').trim();
    if (raw) body = JSON.parse(raw);
  } catch {
    return sendJson(res, 400, { error: 'INVALID_JSON' });
  }

  const parsed = LiveKitTokenBodySchema.safeParse(body);
  if (!parsed.success) {
    return sendJson(res, 400, { error: 'VALIDATION_ERROR' });
  }

  const member = room.members.get(parsed.data.memberId);
  if (!member || !member.connected) {
    return sendJson(res, 403, { error: 'NOT_A_ROOM_MEMBER' });
  }

  const apiKey = env.LIVEKIT_API_KEY ?? 'devkey';
  const apiSecret = env.LIVEKIT_API_SECRET ?? 'devsecret';
  const url = env.LIVEKIT_URL ?? 'ws://127.0.0.1:7880';
  const roomName = `syncwatch_${room.code}`;

  const token = mintLiveKitJwt({
    apiKey,
    apiSecret,
    roomName,
    identity: member.id,
    name: parsed.data.displayName,
  });

  return sendJson(res, 200, { token, url, roomName });
}

export function handleTurnCredentials(
  req: IncomingMessage,
  res: ServerResponse,
  code: string,
  store: RoomStore,
): void {
  const room = store.getRoom(code);
  if (!room) {
    return sendJson(res, 404, { error: 'ROOM_NOT_FOUND' });
  }

  const urlObj = new URL(req.url ?? '/', `http://${req.headers.host ?? 'localhost'}`);
  const memberId = urlObj.searchParams.get('memberId') ?? 'guest';

  if (!env.TURN_SECRET || !env.TURN_HOST) {
    return sendJson(res, 200, {
      configured: false,
      uris: ['stun:stun.l.google.com:19302'],
    });
  }

  const creds = mintCoturnCredentials({
    secret: env.TURN_SECRET,
    host: env.TURN_HOST,
    port: env.TURN_PORT,
    memberId,
    ttlSeconds: env.TURN_CREDENTIAL_TTL_S,
  });

  return sendJson(res, 200, {
    configured: true,
    ...creds,
  });
}
