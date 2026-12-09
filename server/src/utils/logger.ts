import { env } from '../config/env.js';

type Level = 'debug' | 'info' | 'warn' | 'error';

const levels: Record<Level, number> = { debug: 0, info: 1, warn: 2, error: 3 };
const currentLevel = levels[env.LOG_LEVEL];

function log(level: Level, message: string, meta?: unknown) {
  if (levels[level] < currentLevel) return;

  const entry = {
    ts: new Date().toISOString(),
    level,
    message,
    ...(meta !== undefined && { meta }),
  };

  const output = JSON.stringify(entry);

  if (level === 'error' || level === 'warn') {
    process.stderr.write(output + '\n');
  } else {
    process.stdout.write(output + '\n');
  }
}

export const logger = {
  debug: (msg: string, meta?: unknown) => log('debug', msg, meta),
  info:  (msg: string, meta?: unknown) => log('info',  msg, meta),
  warn:  (msg: string, meta?: unknown) => log('warn',  msg, meta),
  error: (msg: string, meta?: unknown) => log('error', msg, meta),
};
