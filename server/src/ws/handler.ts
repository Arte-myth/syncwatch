import { WebSocketServer, WebSocket } from 'ws';
import { logger } from '../utils/logger.js';
import { env } from '../config/env.js';

// M0 skeleton – full protocol implemented in M2.
// Accepts connections, echoes a welcome, and handles heartbeats.

export function createWsHandler(wss: WebSocketServer): void {
  wss.on('connection', (ws: WebSocket, req) => {
    const remoteAddr = req.socket.remoteAddress ?? 'unknown';
    logger.debug('WS connection opened', { remoteAddr });

    let heartbeatTimer: ReturnType<typeof setTimeout> | null = null;
    let alive = true;

    function resetHeartbeat() {
      if (heartbeatTimer) clearTimeout(heartbeatTimer);
      heartbeatTimer = setTimeout(() => {
        if (!alive) {
          logger.debug('WS connection timed out – terminating', { remoteAddr });
          ws.terminate();
          return;
        }
        alive = false;
        ws.ping();
        resetHeartbeat();
      }, env.WS_HEARTBEAT_INTERVAL_MS);
    }

    ws.on('pong', () => {
      alive = true;
    });

    ws.on('message', (data) => {
      // Guard max message size.
      const raw = data.toString();
      if (Buffer.byteLength(raw, 'utf8') > env.WS_MAX_MSG_SIZE_BYTES) {
        ws.send(JSON.stringify({ type: 'error', code: 'MSG_TOO_LARGE' }));
        return;
      }

      let parsed: unknown;
      try {
        parsed = JSON.parse(raw);
      } catch {
        ws.send(JSON.stringify({ type: 'error', code: 'INVALID_JSON' }));
        return;
      }

      // M0: echo back (full dispatch table added in M2).
      logger.debug('WS message received', { remoteAddr, parsed });
    });

    ws.on('close', () => {
      if (heartbeatTimer) clearTimeout(heartbeatTimer);
      logger.debug('WS connection closed', { remoteAddr });
    });

    ws.on('error', (err) => {
      logger.warn('WS error', { remoteAddr, err: err.message });
    });

    // Send skeleton welcome message (M2 replaces with real welcome).
    ws.send(
      JSON.stringify({
        type: 'welcome',
        v: 1,
        message: 'SyncWatch M0 skeleton – full protocol at M2',
      }),
    );

    resetHeartbeat();
  });

  logger.info('WebSocket handler registered at /ws');
}
