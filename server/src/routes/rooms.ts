import type { IncomingMessage, ServerResponse } from 'node:http';
import { CreateRoomBodySchema } from '../protocol/schemas.js';
import type { RoomStore } from '../store/room_store.js';
import { env } from '../config/env.js';
import { getClientIp } from '../utils/client_ip.js';

function sendJson(
  res: ServerResponse,
  status: number,
  body: unknown,
): void {
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  });
  res.end(JSON.stringify(body));
}

async function readJsonBody(
  req: IncomingMessage,
  maxBytes: number = 16 * 1024,
): Promise<unknown> {
  const chunks: Buffer[] = [];
  let total = 0;
  for await (const chunk of req) {
    const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    total += buf.length;
    if (total > maxBytes) {
      throw new Error('BODY_TOO_LARGE');
    }
    chunks.push(buf);
  }
  const raw = Buffer.concat(chunks).toString('utf8').trim();
  if (!raw) return {};
  return JSON.parse(raw);
}

export class IpRateLimiter {
  private readonly hits = new Map<string, number[]>();

  constructor(
    private readonly maxRequests: number,
    private readonly windowMs: number,
  ) {}

  allow(ip: string): boolean {
    const now = Date.now();
    const cutoff = now - this.windowMs;
    const recent = (this.hits.get(ip) ?? []).filter((t) => t > cutoff);
    if (recent.length >= this.maxRequests) {
      this.hits.set(ip, recent);
      return false;
    }
    recent.push(now);
    this.hits.set(ip, recent);
    return true;
  }
}

export async function handleCreateRoom(
  req: IncomingMessage,
  res: ServerResponse,
  store: RoomStore,
  limiter: IpRateLimiter,
): Promise<void> {
  const ip = getClientIp(req);
  if (!limiter.allow(ip)) {
    return sendJson(res, 429, { error: 'RATE_LIMITED' });
  }

  let body: unknown;
  try {
    body = await readJsonBody(req);
  } catch (err) {
    const msg = err instanceof Error ? err.message : '';
    return sendJson(res, msg === 'BODY_TOO_LARGE' ? 413 : 400, {
      error: 'INVALID_BODY',
    });
  }

  const parsed = CreateRoomBodySchema.safeParse(body);
  if (!parsed.success) {
    return sendJson(res, 400, {
      error: 'VALIDATION_ERROR',
      details: parsed.error.issues,
    });
  }

  const room = await store.createRoom({
    ...(parsed.data.password !== undefined && {
      password: parsed.data.password,
    }),
    maxMembers: parsed.data.maxMembers ?? env.ROOM_MAX_MEMBERS,
    controlMode: parsed.data.controlMode ?? 'everyone',
    waitForEveryone: parsed.data.waitForEveryone ?? true,
  });

  // Schedule initial expiry in case creator never connects over WS
  store.scheduleExpiryIfEmpty(room, env.ROOM_EXPIRY_MS, () => {});

  return sendJson(res, 201, {
    code: room.code,
    passwordRequired: room.passwordHash !== null,
    maxMembers: room.maxMembers,
    controlMode: room.controlMode,
    waitForEveryone: room.waitForEveryone,
  });
}

export function handleGetRoom(
  req: IncomingMessage,
  res: ServerResponse,
  code: string,
  store: RoomStore,
  limiter: IpRateLimiter,
): void {
  const ip = getClientIp(req);
  if (!limiter.allow(ip)) {
    return sendJson(res, 429, { error: 'RATE_LIMITED' });
  }

  const room = store.getRoom(code);
  if (!room) {
    return sendJson(res, 404, { exists: false });
  }

  return sendJson(res, 200, {
    exists: true,
    code: room.code,
    passwordRequired: room.passwordHash !== null,
    memberCount: store.listPublicMembers(room).length,
    maxMembers: room.maxMembers,
    controlMode: room.controlMode,
    waitForEveryone: room.waitForEveryone,
  });
}
