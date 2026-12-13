import crypto from 'node:crypto';
import type { IncomingMessage } from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';
import { env } from '../config/env.js';
import {
  ClientMessageSchema,
  PROTOCOL_VERSION,
  type ClientMessage,
} from '../protocol/schemas.js';
import {
  applyPlaybackCommand,
  computeExpectedPositionMs,
  type MemberRecord,
  type RoomRecord,
  type RoomStore,
} from '../store/room_store.js';
import { logger } from '../utils/logger.js';
import { getClientIp } from '../utils/client_ip.js';
import { IpRateLimiter } from '../routes/rooms.js';

interface ConnectionContext {
  ws: WebSocket;
  remoteAddr: string;
  room: RoomRecord | null;
  member: MemberRecord | null;
  msgTimestamps: number[];
}

function sanitizeChatText(input: string): string {
  return input
    .replace(/[\u0000-\u001F\u007F]/g, '')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .trim();
}

export function createWsHandler(
  wss: WebSocketServer,
  store: RoomStore,
  joinLimiter: IpRateLimiter,
): { dispose: () => void } {
  const roomConnections = new Map<string, Set<ConnectionContext>>();
  const memberSockets = new Map<string, ConnectionContext>();

  function send(ws: WebSocket, payload: unknown): void {
    if (ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify(payload));
    }
  }

  function broadcastRoom(
    roomCode: string,
    payload: unknown,
    excludeMemberId?: string,
  ): void {
    const conns = roomConnections.get(roomCode);
    if (!conns) return;
    const encoded = JSON.stringify(payload);
    for (const c of conns) {
      if (excludeMemberId && c.member?.id === excludeMemberId) continue;
      if (c.ws.readyState === WebSocket.OPEN) {
        c.ws.send(encoded);
      }
    }
  }

  function broadcastSystemChat(roomCode: string, text: string): void {
    broadcastRoom(roomCode, {
      type: 'chat',
      v: PROTOCOL_VERSION,
      id: crypto.randomUUID(),
      system: true,
      senderId: null,
      senderName: 'System',
      senderColor: '#888888',
      text,
      reactionEmoji: null,
      sentAtMs: Date.now(),
    });
  }

  function broadcastMembers(room: RoomRecord): void {
    broadcastRoom(room.code, {
      type: 'members',
      v: PROTOCOL_VERSION,
      controlMode: room.controlMode,
      waitForEveryone: room.waitForEveryone,
      members: store.listPublicMembers(room),
    });
  }

  function broadcastState(room: RoomRecord): void {
    broadcastRoom(room.code, {
      type: 'state',
      v: PROTOCOL_VERSION,
      ...room.playback,
    });
  }

  function canControl(room: RoomRecord, member: MemberRecord): boolean {
    return room.controlMode === 'everyone' || member.role === 'host';
  }

  // 5-second state heartbeat + 1-second wait-for-everyone buffering monitor
  const heartbeatLoop = setInterval(() => {
    const now = Date.now();
    for (const [code, conns] of roomConnections.entries()) {
      if (conns.size === 0) continue;
      const room = store.getRoom(code);
      if (!room) continue;

      if (room.waitForEveryone && room.playback.playing) {
        for (const m of room.members.values()) {
          if (
            m.connected &&
            m.buffering &&
            m.bufferingStartedAt !== null &&
            now - m.bufferingStartedAt >= 1000
          ) {
            applyPlaybackCommand(room, {
              type: 'pause',
              systemBy: m.displayName,
            });
            broadcastState(room);
            broadcastSystemChat(
              room.code,
              `Auto-paused: waiting for ${m.displayName} to buffer`,
            );
            break;
          }
        }
      }

      if (Math.floor(now / 1000) % 5 === 0) {
        const expected = computeExpectedPositionMs(room.playback, now);
        broadcastRoom(room.code, {
          type: 'state',
          v: PROTOCOL_VERSION,
          ...room.playback,
          positionMs: expected,
          serverTimeMs: now,
        });
      }
    }
  }, 1000);
  heartbeatLoop.unref();

  async function handleHello(
    ctx: ConnectionContext,
    msg: Extract<ClientMessage, { type: 'hello' }>,
  ): Promise<void> {
    if (!joinLimiter.allow(ctx.remoteAddr)) {
      send(ctx.ws, {
        type: 'error',
        v: PROTOCOL_VERSION,
        code: 'RATE_LIMITED',
        message: 'Too many join attempts; please wait.',
      });
      ctx.ws.close();
      return;
    }

    const room = store.getRoom(msg.roomCode);
    if (!room) {
      send(ctx.ws, {
        type: 'error',
        v: PROTOCOL_VERSION,
        code: 'ROOM_NOT_FOUND',
        message: 'Room not found or expired.',
      });
      ctx.ws.close();
      return;
    }

    const ok = await store.verifyPassword(room, msg.password);
    if (!ok) {
      send(ctx.ws, {
        type: 'error',
        v: PROTOCOL_VERSION,
        code: 'WRONG_PASSWORD',
        message: 'Incorrect room password.',
      });
      ctx.ws.close();
      return;
    }

    const result = store.addOrResumeMember(room, {
      displayName: msg.displayName,
      ...(msg.color !== undefined && { color: msg.color }),
      ...(msg.resumeToken !== undefined && { resumeToken: msg.resumeToken }),
    });

    if ('error' in result) {
      send(ctx.ws, {
        type: 'error',
        v: PROTOCOL_VERSION,
        code: 'ROOM_FULL',
        message: 'Room has reached maximum capacity.',
      });
      ctx.ws.close();
      return;
    }

    ctx.room = room;
    ctx.member = result.member;

    let set = roomConnections.get(room.code);
    if (!set) {
      set = new Set();
      roomConnections.set(room.code, set);
    }
    set.add(ctx);
    memberSockets.set(result.member.id, ctx);

    const expectedPos = computeExpectedPositionMs(room.playback);
    send(ctx.ws, {
      type: 'welcome',
      v: PROTOCOL_VERSION,
      roomCode: room.code,
      memberId: result.member.id,
      resumeToken: result.member.resumeToken,
      role: result.member.role,
      controlMode: room.controlMode,
      waitForEveryone: room.waitForEveryone,
      state: {
        ...room.playback,
        positionMs: expectedPos,
        serverTimeMs: Date.now(),
      },
      members: store.listPublicMembers(room),
    });

    broadcastMembers(room);
    broadcastSystemChat(
      room.code,
      result.resumed
        ? `${result.member.displayName} reconnected`
        : `${result.member.displayName} joined`,
    );
  }

  function handleAuthorizedMessage(
    ctx: ConnectionContext,
    msg: ClientMessage,
  ): void {
    const room = ctx.room;
    const member = ctx.member;
    if (!room || !member) {
      send(ctx.ws, {
        type: 'error',
        v: PROTOCOL_VERSION,
        code: 'NOT_JOINED',
        message: 'Send hello before other messages.',
      });
      return;
    }

    member.lastSeenMs = Date.now();

    switch (msg.type) {
      case 'hello':
        return;

      case 'ping':
        send(ctx.ws, {
          type: 'pong',
          v: PROTOCOL_VERSION,
          clientSentMs: msg.clientSentMs,
          serverTimeMs: Date.now(),
        });
        return;

      case 'cmd.play':
        if (!canControl(room, member)) {
          send(ctx.ws, {
            type: 'error',
            v: PROTOCOL_VERSION,
            code: 'FORBIDDEN',
            message: 'Only the host can control playback.',
          });
          return;
        }
        applyPlaybackCommand(room, { type: 'play' });
        broadcastState(room);
        broadcastSystemChat(room.code, `${member.displayName} resumed playback`);
        return;

      case 'cmd.pause':
        if (!canControl(room, member)) {
          send(ctx.ws, {
            type: 'error',
            v: PROTOCOL_VERSION,
            code: 'FORBIDDEN',
            message: 'Only the host can control playback.',
          });
          return;
        }
        applyPlaybackCommand(room, { type: 'pause', systemBy: null });
        broadcastState(room);
        broadcastSystemChat(room.code, `${member.displayName} paused playback`);
        return;

      case 'cmd.seek':
        if (!canControl(room, member)) {
          send(ctx.ws, {
            type: 'error',
            v: PROTOCOL_VERSION,
            code: 'FORBIDDEN',
            message: 'Only the host can seek.',
          });
          return;
        }
        applyPlaybackCommand(room, {
          type: 'seek',
          positionMs: msg.positionMs,
        });
        broadcastState(room);
        {
          const secs = Math.round(msg.positionMs / 1000);
          const m = Math.floor(secs / 60);
          const s = String(secs % 60).padStart(2, '0');
          broadcastSystemChat(room.code, `${member.displayName} seeked to ${m}:${s}`);
        }
        return;

      case 'cmd.rate':
        if (!canControl(room, member)) {
          send(ctx.ws, {
            type: 'error',
            v: PROTOCOL_VERSION,
            code: 'FORBIDDEN',
            message: 'Only the host can change speed.',
          });
          return;
        }
        applyPlaybackCommand(room, { type: 'rate', rate: msg.rate });
        broadcastState(room);
        broadcastSystemChat(
          room.code,
          `${member.displayName} set speed to ${msg.rate}x`,
        );
        return;

      case 'cmd.setSource':
        if (!canControl(room, member)) {
          send(ctx.ws, {
            type: 'error',
            v: PROTOCOL_VERSION,
            code: 'FORBIDDEN',
            message: 'Only the host can change the video source.',
          });
          return;
        }
        applyPlaybackCommand(room, {
          type: 'setSource',
          sourceId: msg.sourceId,
          sourceType: msg.sourceType,
          meta: msg.meta,
        });
        broadcastState(room);
        broadcastMembers(room);
        broadcastSystemChat(
          room.code,
          `${member.displayName} changed media source (${msg.sourceType})`,
        );
        return;

      case 'buffering': {
        member.buffering = msg.isBuffering;
        member.bufferingStartedAt = msg.isBuffering ? Date.now() : null;
        broadcastMembers(room);

        if (
          !msg.isBuffering &&
          room.waitForEveryone &&
          !room.playback.playing &&
          room.playback.systemPausedByMember !== null
        ) {
          const anyoneBuffering = Array.from(room.members.values()).some(
            (m) => m.connected && m.buffering,
          );
          if (!anyoneBuffering) {
            applyPlaybackCommand(room, { type: 'play' });
            broadcastState(room);
            broadcastSystemChat(room.code, 'Everyone ready — resuming playback');
          }
        }
        return;
      }

      case 'fileStatus':
        member.fileStatus = msg.status;
        if (msg.driftMs !== undefined) member.driftMs = Math.round(msg.driftMs);
        broadcastMembers(room);
        return;

      case 'chat': {
        const cleanText = msg.text ? sanitizeChatText(msg.text) : null;
        const cleanReaction = msg.reactionEmoji ?? null;
        if (!cleanText && !cleanReaction) return;
        broadcastRoom(room.code, {
          type: 'chat',
          v: PROTOCOL_VERSION,
          id: crypto.randomUUID(),
          system: false,
          senderId: member.id,
          senderName: member.displayName,
          senderColor: member.color,
          text: cleanText,
          reactionEmoji: cleanReaction,
          sentAtMs: Date.now(),
        });
        return;
      }

      case 'typing':
        broadcastRoom(
          room.code,
          {
            type: 'typing',
            v: PROTOCOL_VERSION,
            memberId: member.id,
            displayName: member.displayName,
            isTyping: msg.isTyping,
          },
          member.id,
        );
        return;

      case 'settings': {
        let membersChanged = false;
        if (msg.driftMs !== undefined) {
          member.driftMs = Math.round(msg.driftMs);
          membersChanged = true;
        }
        if (msg.muted !== undefined) {
          member.muted = msg.muted;
          membersChanged = true;
        }
        if (msg.speaking !== undefined) {
          member.speaking = msg.speaking;
          membersChanged = true;
        }
        if (msg.connectionQuality !== undefined) {
          member.connectionQuality = msg.connectionQuality;
          membersChanged = true;
        }
        if (member.role === 'host') {
          if (msg.controlMode !== undefined) {
            room.controlMode = msg.controlMode;
            membersChanged = true;
          }
          if (msg.waitForEveryone !== undefined) {
            room.waitForEveryone = msg.waitForEveryone;
            membersChanged = true;
          }
          if (msg.transferHostToMemberId !== undefined) {
            if (store.transferHost(room, msg.transferHostToMemberId)) {
              const target = room.members.get(msg.transferHostToMemberId);
              membersChanged = true;
              if (target) {
                broadcastSystemChat(
                  room.code,
                  `${target.displayName} is now the host`,
                );
              }
            }
          }
        }
        if (membersChanged) broadcastMembers(room);
        return;
      }

      case 'webrtc.offer':
      case 'webrtc.answer':
      case 'webrtc.ice': {
        const target = memberSockets.get(msg.toMemberId);
        if (target && target.room?.code === room.code) {
          send(target.ws, {
            ...msg,
            fromMemberId: member.id,
          });
        }
        return;
      }

      case 'chunkMap':
        broadcastRoom(
          room.code,
          {
            ...msg,
            fromMemberId: member.id,
          },
          member.id,
        );
        return;
    }
  }

  wss.on('connection', (ws: WebSocket, req: IncomingMessage) => {
    const remoteAddr = getClientIp(req);
    const ctx: ConnectionContext = {
      ws,
      remoteAddr,
      room: null,
      member: null,
      msgTimestamps: [],
    };

    let alive = true;
    const pingTimer = setInterval(() => {
      if (!alive) {
        logger.debug('WS heartbeat timeout', { remoteAddr });
        ws.terminate();
        return;
      }
      alive = false;
      ws.ping();
    }, env.WS_HEARTBEAT_INTERVAL_MS);
    pingTimer.unref();

    ws.on('pong', () => {
      alive = true;
    });

    ws.on('message', (data) => {
      const raw = data.toString();
      if (Buffer.byteLength(raw, 'utf8') > env.WS_MAX_MSG_SIZE_BYTES) {
        send(ws, {
          type: 'error',
          v: PROTOCOL_VERSION,
          code: 'MSG_TOO_LARGE',
          message: 'Message exceeds maximum allowed size.',
        });
        return;
      }

      const now = Date.now();
      ctx.msgTimestamps = ctx.msgTimestamps.filter((t) => t > now - 1000);
      if (ctx.msgTimestamps.length >= env.WS_MSG_RATE_LIMIT) {
        send(ws, {
          type: 'error',
          v: PROTOCOL_VERSION,
          code: 'RATE_LIMITED',
          message: 'Message rate limit exceeded.',
        });
        return;
      }
      ctx.msgTimestamps.push(now);

      let json: unknown;
      try {
        json = JSON.parse(raw);
      } catch {
        send(ws, {
          type: 'error',
          v: PROTOCOL_VERSION,
          code: 'INVALID_JSON',
          message: 'Invalid JSON payload.',
        });
        return;
      }

      if (
        typeof json === 'object' &&
        json !== null &&
        'v' in json &&
        (json as { v?: unknown }).v !== PROTOCOL_VERSION
      ) {
        send(ws, {
          type: 'error',
          v: PROTOCOL_VERSION,
          code: 'VERSION_MISMATCH',
          message: `Unsupported protocol version; expected v=${PROTOCOL_VERSION}.`,
        });
        ws.close();
        return;
      }

      const parsed = ClientMessageSchema.safeParse(json);
      if (!parsed.success) {
        send(ws, {
          type: 'error',
          v: PROTOCOL_VERSION,
          code: 'INVALID_MESSAGE',
          message: parsed.error.issues[0]?.message ?? 'Invalid message schema.',
        });
        return;
      }

      if (parsed.data.type === 'hello') {
        void handleHello(ctx, parsed.data);
      } else {
        handleAuthorizedMessage(ctx, parsed.data);
      }
    });

    ws.on('close', () => {
      clearInterval(pingTimer);
      if (!ctx.room || !ctx.member) return;

      const room = ctx.room;
      const member = ctx.member;

      roomConnections.get(room.code)?.delete(ctx);
      if (memberSockets.get(member.id) === ctx) {
        memberSockets.delete(member.id);
      }

      const { newHostId } = store.disconnectMember(room, member.id);
      broadcastMembers(room);
      broadcastSystemChat(room.code, `${member.displayName} left`);

      if (newHostId) {
        const nextHost = room.members.get(newHostId);
        if (nextHost) {
          broadcastSystemChat(
            room.code,
            `${nextHost.displayName} is now the host`,
          );
        }
      }

      store.scheduleExpiryIfEmpty(room, env.ROOM_EXPIRY_MS, (expiredCode) => {
        roomConnections.delete(expiredCode);
        logger.info('Room expired after inactivity', { code: expiredCode });
      });
    });

    ws.on('error', (err) => {
      logger.warn('WS error', { remoteAddr, err: err.message });
    });
  });

  logger.info('WebSocket handler registered at /ws');

  return {
    dispose: () => {
      clearInterval(heartbeatLoop);
    },
  };
}
