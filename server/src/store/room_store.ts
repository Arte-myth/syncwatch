import crypto from 'node:crypto';
import type {
  ConnectionQuality,
  ControlMode,
  FileMatchStatus,
  MemberPublicInfo,
  PlaybackState,
  SourceType,
} from '../protocol/schemas.js';

const ROOM_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

const AVATAR_PALETTE = [
  '#6C63FF',
  '#E91E63',
  '#00BCD4',
  '#FF9800',
  '#4CAF50',
  '#9C27B0',
  '#03A9F4',
  '#FF5722',
];

export interface MemberRecord {
  id: string;
  displayName: string;
  color: string;
  role: 'host' | 'participant';
  resumeToken: string;
  joinedAt: number;
  connected: boolean;
  muted: boolean;
  speaking: boolean;
  buffering: boolean;
  bufferingStartedAt: number | null;
  fileStatus: FileMatchStatus;
  connectionQuality: ConnectionQuality;
  driftMs: number;
  lastSeenMs: number;
}

export interface RoomRecord {
  code: string;
  passwordHash: string | null;
  maxMembers: number;
  controlMode: ControlMode;
  waitForEveryone: boolean;
  createdAt: number;
  playback: PlaybackState;
  members: Map<string, MemberRecord>;
  expiryTimer: ReturnType<typeof setTimeout> | null;
}

export interface CreateRoomInput {
  password?: string;
  maxMembers: number;
  controlMode: ControlMode;
  waitForEveryone: boolean;
}

export interface RoomStore {
  createRoom(input: CreateRoomInput): Promise<RoomRecord>;
  getRoom(code: string): RoomRecord | undefined;
  verifyPassword(room: RoomRecord, password?: string): Promise<boolean>;
  deleteRoom(code: string): void;
  addOrResumeMember(
    room: RoomRecord,
    params: {
      displayName: string;
      color?: string;
      resumeToken?: string;
    },
  ): { member: MemberRecord; resumed: boolean } | { error: 'ROOM_FULL' };
  disconnectMember(room: RoomRecord, memberId: string): { newHostId?: string };
  leaveMember(room: RoomRecord, memberId: string): { newHostId?: string };
  transferHost(room: RoomRecord, targetMemberId: string): boolean;
  listPublicMembers(room: RoomRecord): MemberPublicInfo[];
  scheduleExpiryIfEmpty(
    room: RoomRecord,
    expiryMs: number,
    onExpired: (code: string) => void,
  ): void;
  dispose(): void;
}

async function hashPasswordScrypt(password: string): Promise<string> {
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = await new Promise<Buffer>((resolve, reject) => {
    crypto.scrypt(
      password,
      salt,
      32,
      { N: 16384, r: 8, p: 1 },
      (err, key) => (err ? reject(err) : resolve(key)),
    );
  });
  return `${salt}:${derived.toString('hex')}`;
}

async function verifyPasswordScrypt(
  password: string,
  stored: string,
): Promise<boolean> {
  const [salt, hashHex] = stored.split(':');
  if (!salt || !hashHex) return false;
  const expected = Buffer.from(hashHex, 'hex');
  const actual = await new Promise<Buffer>((resolve, reject) => {
    crypto.scrypt(
      password,
      salt,
      32,
      { N: 16384, r: 8, p: 1 },
      (err, key) => (err ? reject(err) : resolve(key)),
    );
  });
  if (expected.length !== actual.length) return false;
  return crypto.timingSafeEqual(expected, actual);
}

export class InMemoryRoomStore implements RoomStore {
  private readonly rooms = new Map<string, RoomRecord>();

  constructor(private readonly codeLength: number = 6) {}

  private generateCode(): string {
    let code = '';
    for (let i = 0; i < this.codeLength; i++) {
      code += ROOM_ALPHABET[crypto.randomInt(0, ROOM_ALPHABET.length)]!;
    }
    return code;
  }

  async createRoom(input: CreateRoomInput): Promise<RoomRecord> {
    let code = this.generateCode();
    while (this.rooms.has(code)) {
      code = this.generateCode();
    }

    const passwordHash =
      input.password && input.password.length > 0
        ? await hashPasswordScrypt(input.password)
        : null;

    const room: RoomRecord = {
      code,
      passwordHash,
      maxMembers: input.maxMembers,
      controlMode: input.controlMode,
      waitForEveryone: input.waitForEveryone,
      createdAt: Date.now(),
      playback: {
        seq: 0,
        sourceId: null,
        sourceType: null,
        sourceMeta: {},
        playing: false,
        positionMs: 0,
        rate: 1.0,
        serverTimeMs: Date.now(),
        systemPausedByMember: null,
      },
      members: new Map(),
      expiryTimer: null,
    };

    this.rooms.set(code, room);
    return room;
  }

  getRoom(code: string): RoomRecord | undefined {
    return this.rooms.get(code.trim().toUpperCase());
  }

  async verifyPassword(room: RoomRecord, password?: string): Promise<boolean> {
    if (!room.passwordHash) return true;
    if (!password) return false;
    return verifyPasswordScrypt(password, room.passwordHash);
  }

  deleteRoom(code: string): void {
    const normalized = code.trim().toUpperCase();
    const room = this.rooms.get(normalized);
    if (room?.expiryTimer) {
      clearTimeout(room.expiryTimer);
    }
    this.rooms.delete(normalized);
  }

  addOrResumeMember(
    room: RoomRecord,
    params: {
      displayName: string;
      color?: string;
      resumeToken?: string;
    },
  ): { member: MemberRecord; resumed: boolean } | { error: 'ROOM_FULL' } {
    if (room.expiryTimer) {
      clearTimeout(room.expiryTimer);
      room.expiryTimer = null;
    }

    if (params.resumeToken) {
      for (const existing of room.members.values()) {
        if (existing.resumeToken === params.resumeToken) {
          existing.connected = true;
          existing.displayName = params.displayName;
          if (params.color) existing.color = params.color;
          existing.lastSeenMs = Date.now();
          // If no connected host remains, restore host if needed
          if (!this.hasConnectedHost(room)) {
            existing.role = 'host';
          }
          return { member: existing, resumed: true };
        }
      }
    }

    const connectedCount = Array.from(room.members.values()).filter(
      (m) => m.connected,
    ).length;
    if (connectedCount >= room.maxMembers) {
      return { error: 'ROOM_FULL' };
    }

    const role: 'host' | 'participant' = this.hasConnectedHost(room)
      ? 'participant'
      : 'host';

    const member: MemberRecord = {
      id: crypto.randomUUID(),
      displayName: params.displayName,
      color:
        params.color ??
        AVATAR_PALETTE[crypto.randomInt(0, AVATAR_PALETTE.length)]!,
      role,
      resumeToken: crypto.randomUUID(),
      joinedAt: Date.now(),
      connected: true,
      muted: false,
      speaking: false,
      buffering: false,
      bufferingStartedAt: null,
      fileStatus: 'none',
      connectionQuality: 'good',
      driftMs: 0,
      lastSeenMs: Date.now(),
    };

    room.members.set(member.id, member);
    return { member, resumed: false };
  }

  private hasConnectedHost(room: RoomRecord): boolean {
    for (const m of room.members.values()) {
      if (m.connected && m.role === 'host') return true;
    }
    return false;
  }

  private promoteLongestConnectedHost(room: RoomRecord): string | undefined {
    const candidates = Array.from(room.members.values())
      .filter((m) => m.connected)
      .sort((a, b) => a.joinedAt - b.joinedAt);

    if (candidates.length === 0) return undefined;
    for (const m of room.members.values()) {
      m.role = 'participant';
    }
    const nextHost = candidates[0]!;
    nextHost.role = 'host';
    return nextHost.id;
  }

  disconnectMember(room: RoomRecord, memberId: string): { newHostId?: string } {
    const member = room.members.get(memberId);
    if (!member) return {};
    const wasHost = member.role === 'host';
    member.connected = false;
    member.buffering = false;
    member.bufferingStartedAt = null;
    member.speaking = false;

    if (wasHost) {
      const newHostId = this.promoteLongestConnectedHost(room);
      return newHostId ? { newHostId } : {};
    }
    return {};
  }

  leaveMember(room: RoomRecord, memberId: string): { newHostId?: string } {
    const member = room.members.get(memberId);
    if (!member) return {};
    const wasHost = member.role === 'host';
    room.members.delete(memberId);

    if (wasHost) {
      const newHostId = this.promoteLongestConnectedHost(room);
      return newHostId ? { newHostId } : {};
    }
    return {};
  }

  transferHost(room: RoomRecord, targetMemberId: string): boolean {
    const target = room.members.get(targetMemberId);
    if (!target || !target.connected) return false;
    for (const m of room.members.values()) {
      m.role = 'participant';
    }
    target.role = 'host';
    return true;
  }

  listPublicMembers(room: RoomRecord): MemberPublicInfo[] {
    return Array.from(room.members.values())
      .filter((m) => m.connected)
      .sort((a, b) => a.joinedAt - b.joinedAt)
      .map((m) => ({
        id: m.id,
        displayName: m.displayName,
        color: m.color,
        role: m.role,
        connected: m.connected,
        muted: m.muted,
        speaking: m.speaking,
        buffering: m.buffering,
        fileStatus: m.fileStatus,
        connectionQuality: m.connectionQuality,
        driftMs: m.driftMs,
      }));
  }

  scheduleExpiryIfEmpty(
    room: RoomRecord,
    expiryMs: number,
    onExpired: (code: string) => void,
  ): void {
    const hasConnected = Array.from(room.members.values()).some(
      (m) => m.connected,
    );
    if (hasConnected) return;

    if (room.expiryTimer) clearTimeout(room.expiryTimer);
    room.expiryTimer = setTimeout(() => {
      this.rooms.delete(room.code);
      onExpired(room.code);
    }, expiryMs);
    room.expiryTimer.unref();
  }

  dispose(): void {
    for (const room of this.rooms.values()) {
      if (room.expiryTimer) clearTimeout(room.expiryTimer);
    }
    this.rooms.clear();
  }
}

export function computeExpectedPositionMs(
  playback: PlaybackState,
  nowMs: number = Date.now(),
): number {
  if (!playback.playing) return playback.positionMs;
  const elapsed = Math.max(0, nowMs - playback.serverTimeMs);
  return Math.max(0, Math.round(playback.positionMs + elapsed * playback.rate));
}

export function applyPlaybackCommand(
  room: RoomRecord,
  cmd:
    | { type: 'play' }
    | { type: 'pause'; systemBy?: string | null }
    | { type: 'seek'; positionMs: number }
    | { type: 'rate'; rate: number }
    | {
        type: 'setSource';
        sourceId: string;
        sourceType: SourceType;
        meta: Record<string, unknown>;
      },
): PlaybackState {
  const now = Date.now();
  const currentPos = computeExpectedPositionMs(room.playback, now);

  switch (cmd.type) {
    case 'play':
      room.playback = {
        ...room.playback,
        seq: room.playback.seq + 1,
        playing: true,
        positionMs: currentPos,
        serverTimeMs: now,
        systemPausedByMember: null,
      };
      break;
    case 'pause':
      room.playback = {
        ...room.playback,
        seq: room.playback.seq + 1,
        playing: false,
        positionMs: currentPos,
        serverTimeMs: now,
        systemPausedByMember: cmd.systemBy ?? null,
      };
      break;
    case 'seek':
      room.playback = {
        ...room.playback,
        seq: room.playback.seq + 1,
        positionMs: Math.max(0, Math.round(cmd.positionMs)),
        serverTimeMs: now,
      };
      break;
    case 'rate':
      room.playback = {
        ...room.playback,
        seq: room.playback.seq + 1,
        positionMs: currentPos,
        rate: cmd.rate,
        serverTimeMs: now,
      };
      break;
    case 'setSource':
      room.playback = {
        ...room.playback,
        seq: room.playback.seq + 1,
        sourceId: cmd.sourceId,
        sourceType: cmd.sourceType,
        sourceMeta: cmd.meta,
        playing: false,
        positionMs: 0,
        rate: 1.0,
        serverTimeMs: now,
        systemPausedByMember: null,
      };
      for (const m of room.members.values()) {
        m.fileStatus = 'unselected';
        m.buffering = false;
        m.bufferingStartedAt = null;
      }
      break;
  }

  return room.playback;
}
