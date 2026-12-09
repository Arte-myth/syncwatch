import http from 'node:http';
import { AddressInfo } from 'node:net';
import { WebSocketServer } from 'ws';
import { env } from './config/env.js';
import { logger } from './utils/logger.js';
import { healthRouter } from './routes/health.js';
import { createWsHandler } from './ws/handler.js';

// ── HTTP server ─────────────────────────────────────────────────────────────

const server = http.createServer((req, res) => {
  // Minimal HTTP router – will be replaced by express/fastify if routes grow.
  const url = new URL(req.url ?? '/', `http://${req.headers.host}`);

  if (url.pathname === '/health' && req.method === 'GET') {
    return healthRouter(req, res);
  }

  res.writeHead(404, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ error: 'Not found' }));
});

// ── WebSocket server ────────────────────────────────────────────────────────

const wss = new WebSocketServer({ server, path: '/ws' });
createWsHandler(wss);

// ── Startup ─────────────────────────────────────────────────────────────────

server.listen(env.PORT, () => {
  const addr = server.address() as AddressInfo;
  logger.info(`SyncWatch server listening on port ${addr.port}`);
});

// ── Graceful shutdown ───────────────────────────────────────────────────────

function shutdown(signal: string) {
  logger.info(`Received ${signal} – shutting down gracefully`);
  wss.close(() => {
    server.close(() => {
      logger.info('Server closed');
      process.exit(0);
    });
  });

  // Force exit after 10 s if connections don't close.
  setTimeout(() => {
    logger.warn('Forced exit after timeout');
    process.exit(1);
  }, 10_000).unref();
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT',  () => shutdown('SIGINT'));
