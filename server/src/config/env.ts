import { z } from 'zod';

const envSchema = z.object({
  PORT:        z.coerce.number().int().positive().default(3000),
  NODE_ENV:    z.enum(['development', 'production', 'test']).default('development'),
  LOG_LEVEL:   z.enum(['debug', 'info', 'warn', 'error']).default('info'),

  // Room settings
  ROOM_MAX_MEMBERS:    z.coerce.number().int().positive().default(8),
  ROOM_EXPIRY_MS:      z.coerce.number().int().positive().default(10 * 60 * 1000), // 10 min
  ROOM_CODE_LENGTH:    z.coerce.number().int().positive().default(6),

  // Rate limiting
  WS_MAX_MSG_SIZE_BYTES: z.coerce.number().int().positive().default(64 * 1024), // 64 KB
  WS_HEARTBEAT_INTERVAL_MS: z.coerce.number().int().positive().default(30_000),
  WS_HEARTBEAT_TIMEOUT_MS:  z.coerce.number().int().positive().default(60_000),
  WS_MSG_RATE_LIMIT:        z.coerce.number().int().positive().default(60), // msgs/s
  WS_JOIN_RATE_LIMIT_WINDOW_MS: z.coerce.number().int().positive().default(60_000),
  WS_JOIN_RATE_LIMIT_MAX:       z.coerce.number().int().positive().default(10),

  // LiveKit (M4)
  LIVEKIT_API_KEY:    z.string().optional(),
  LIVEKIT_API_SECRET: z.string().optional(),
  LIVEKIT_URL:        z.string().url().optional(),

  // coturn (M6)
  TURN_SECRET: z.string().optional(),
  TURN_HOST:   z.string().optional(),
  TURN_PORT:   z.coerce.number().int().positive().default(3478),
  TURN_CREDENTIAL_TTL_S: z.coerce.number().int().positive().default(86_400),
});

function parseEnv() {
  const result = envSchema.safeParse(process.env);
  if (!result.success) {
    console.error('❌  Invalid environment configuration:');
    console.error(JSON.stringify(result.error.format(), null, 2));
    process.exit(1);
  }
  return result.data;
}

export const env = parseEnv();
export type Env = typeof env;
