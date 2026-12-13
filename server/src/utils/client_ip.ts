import type { IncomingMessage } from 'node:http';

/**
 * Extracts client IP address, honoring `X-Forwarded-For` when SyncWatch runs
 * behind Caddy, Render, Koyeb, or Cloudflare Tunnel so multiple users behind
 * one reverse proxy do not share one rate-limit bucket.
 */
export function getClientIp(req: IncomingMessage): string {
  const xff = req.headers['x-forwarded-for'];
  if (typeof xff === 'string' && xff.trim().length > 0) {
    const first = xff.split(',')[0]?.trim();
    if (first) return first;
  } else if (Array.isArray(xff) && xff.length > 0) {
    const first = xff[0]?.split(',')[0]?.trim();
    if (first) return first;
  }
  return req.socket.remoteAddress ?? 'unknown';
}
