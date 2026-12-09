import { z } from 'zod';

export const PROTOCOL_VERSION = 1 as const;

export const SourceTypeSchema = z.enum([
  'hostStream',
  'localFile',
  'url',
  'youtube',
]);
export type SourceType = z.infer<typeof SourceTypeSchema>;

export const ControlModeSchema = z.enum(['everyone', 'hostOnly']);
export type ControlMode = z.infer<typeof ControlModeSchema>;

export const FileMatchStatusSchema = z.enum([
  'none',
  'matched',
  'mismatch',
  'unselected',
]);
export type FileMatchStatus = z.infer<typeof FileMatchStatusSchema>;

export const ConnectionQualitySchema = z.enum(['good', 'fair', 'poor']);
export type ConnectionQuality = z.infer<typeof ConnectionQualitySchema>;

export const HelloMessageSchema = z.object({
  type: z.literal('hello'),
  v: z.literal(PROTOCOL_VERSION),
  displayName: z.string().trim().min(1).max(32),
  color: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
  roomCode: z.string().trim().min(4).max(12),
  password: z.string().max(128).optional(),
  resumeToken: z.string().uuid().optional(),
});

export const PingMessageSchema = z.object({
  type: z.literal('ping'),
  v: z.literal(PROTOCOL_VERSION),
  clientSentMs: z.number().finite(),
});

export const CmdPlayMessageSchema = z.object({
  type: z.literal('cmd.play'),
  v: z.literal(PROTOCOL_VERSION),
});

export const CmdPauseMessageSchema = z.object({
  type: z.literal('cmd.pause'),
  v: z.literal(PROTOCOL_VERSION),
});

export const CmdSeekMessageSchema = z.object({
  type: z.literal('cmd.seek'),
  v: z.literal(PROTOCOL_VERSION),
  positionMs: z.number().finite().min(0),
});

export const CmdRateMessageSchema = z.object({
  type: z.literal('cmd.rate'),
  v: z.literal(PROTOCOL_VERSION),
  rate: z.number().finite().min(0.25).max(4.0),
});

export const CmdSetSourceMessageSchema = z.object({
  type: z.literal('cmd.setSource'),
  v: z.literal(PROTOCOL_VERSION),
  sourceId: z.string().min(1).max(128),
  sourceType: SourceTypeSchema,
  meta: z.record(z.string(), z.unknown()).default({}),
});

export const BufferingMessageSchema = z.object({
  type: z.literal('buffering'),
  v: z.literal(PROTOCOL_VERSION),
  isBuffering: z.boolean(),
});

export const FileStatusMessageSchema = z.object({
  type: z.literal('fileStatus'),
  v: z.literal(PROTOCOL_VERSION),
  status: FileMatchStatusSchema,
  driftMs: z.number().finite().optional(),
});

export const ChatMessageSchema = z.object({
  type: z.literal('chat'),
  v: z.literal(PROTOCOL_VERSION),
  text: z.string().trim().min(1).max(500).optional(),
  reactionEmoji: z.string().trim().min(1).max(16).nullable().optional(),
});

export const TypingMessageSchema = z.object({
  type: z.literal('typing'),
  v: z.literal(PROTOCOL_VERSION),
  isTyping: z.boolean(),
});

export const SettingsMessageSchema = z.object({
  type: z.literal('settings'),
  v: z.literal(PROTOCOL_VERSION),
  controlMode: ControlModeSchema.optional(),
  waitForEveryone: z.boolean().optional(),
  transferHostToMemberId: z.string().uuid().optional(),
  driftMs: z.number().finite().optional(),
  muted: z.boolean().optional(),
  speaking: z.boolean().optional(),
  connectionQuality: ConnectionQualitySchema.optional(),
});

export const WebRtcOfferMessageSchema = z.object({
  type: z.literal('webrtc.offer'),
  v: z.literal(PROTOCOL_VERSION),
  toMemberId: z.string().uuid(),
  sdp: z.string().min(1).max(65536),
});

export const WebRtcAnswerMessageSchema = z.object({
  type: z.literal('webrtc.answer'),
  v: z.literal(PROTOCOL_VERSION),
  toMemberId: z.string().uuid(),
  sdp: z.string().min(1).max(65536),
});

export const WebRtcIceMessageSchema = z.object({
  type: z.literal('webrtc.ice'),
  v: z.literal(PROTOCOL_VERSION),
  toMemberId: z.string().uuid(),
  candidate: z.record(z.string(), z.unknown()),
});

export const ChunkMapMessageSchema = z.object({
  type: z.literal('chunkMap'),
  v: z.literal(PROTOCOL_VERSION),
  sourceId: z.string().min(1).max(128),
  availableChunks: z.array(z.number().int().nonnegative()).max(4096),
});

export const ClientMessageSchema = z.discriminatedUnion('type', [
  HelloMessageSchema,
  PingMessageSchema,
  CmdPlayMessageSchema,
  CmdPauseMessageSchema,
  CmdSeekMessageSchema,
  CmdRateMessageSchema,
  CmdSetSourceMessageSchema,
  BufferingMessageSchema,
  FileStatusMessageSchema,
  ChatMessageSchema,
  TypingMessageSchema,
  SettingsMessageSchema,
  WebRtcOfferMessageSchema,
  WebRtcAnswerMessageSchema,
  WebRtcIceMessageSchema,
  ChunkMapMessageSchema,
]);

export type ClientMessage = z.infer<typeof ClientMessageSchema>;

export const CreateRoomBodySchema = z.object({
  password: z.string().max(128).optional(),
  maxMembers: z.number().int().min(2).max(32).optional(),
  controlMode: ControlModeSchema.optional(),
  waitForEveryone: z.boolean().optional(),
});

export interface PlaybackState {
  seq: number;
  sourceId: string | null;
  sourceType: SourceType | null;
  sourceMeta: Record<string, unknown>;
  playing: boolean;
  positionMs: number;
  rate: number;
  serverTimeMs: number;
  systemPausedByMember?: string | null;
}

export interface MemberPublicInfo {
  id: string;
  displayName: string;
  color: string;
  role: 'host' | 'participant';
  connected: boolean;
  muted: boolean;
  speaking: boolean;
  buffering: boolean;
  fileStatus: FileMatchStatus;
  connectionQuality: ConnectionQuality;
  driftMs: number;
}
