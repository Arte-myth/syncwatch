import type { IncomingMessage, ServerResponse } from 'node:http';

const startTime = Date.now();

export function healthRouter(
  _req: IncomingMessage,
  res: ServerResponse,
): void {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(
    JSON.stringify({
      status: 'ok',
      version: '0.1.0',
      uptimeMs: Date.now() - startTime,
    }),
  );
}
