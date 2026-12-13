import http from 'node:http';
import { WebSocketServer } from 'ws';
import { env } from './config/env.js';
import { healthRouter } from './routes/health.js';
import {
  handleCreateRoom,
  handleGetRoom,
  IpRateLimiter,
} from './routes/rooms.js';
import {
  handleLiveKitToken,
  handleTurnCredentials,
} from './routes/tokens.js';
import { InMemoryRoomStore, type RoomStore } from './store/room_store.js';
import { createWsHandler } from './ws/handler.js';

export interface SyncWatchAppInstance {
  server: http.Server;
  wss: WebSocketServer;
  store: RoomStore;
  close: () => Promise<void>;
}

export function createSyncWatchServer(
  customStore?: RoomStore,
): SyncWatchAppInstance {
  const store = customStore ?? new InMemoryRoomStore(env.ROOM_CODE_LENGTH);
  const joinLimiter = new IpRateLimiter(
    env.WS_JOIN_RATE_LIMIT_MAX,
    env.WS_JOIN_RATE_LIMIT_WINDOW_MS,
  );

  const server = http.createServer((req, res) => {
    const url = new URL(req.url ?? '/', `http://${req.headers.host ?? 'localhost'}`);

    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
      });
      res.end();
      return;
    }

    if (url.pathname === '/health' && req.method === 'GET') {
      healthRouter(req, res);
      return;
    }

    if (url.pathname === '/rooms' && req.method === 'POST') {
      void handleCreateRoom(req, res, store, joinLimiter);
      return;
    }

    const roomMatch = /^\/rooms\/([A-Za-z0-9]+)$/.exec(url.pathname);
    if (roomMatch && req.method === 'GET') {
      handleGetRoom(req, res, roomMatch[1]!, store, joinLimiter);
      return;
    }

    const lkMatch = /^\/rooms\/([A-Za-z0-9]+)\/livekit-token$/.exec(url.pathname);
    if (lkMatch && req.method === 'POST') {
      void handleLiveKitToken(req, res, lkMatch[1]!, store);
      return;
    }

    const turnMatch = /^\/rooms\/([A-Za-z0-9]+)\/turn-credentials$/.exec(
      url.pathname,
    );
    if (turnMatch && req.method === 'GET') {
      handleTurnCredentials(req, res, turnMatch[1]!, store);
      return;
    }

    res.writeHead(404, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  const wss = new WebSocketServer({ server, path: '/ws' });
  const wsHandle = createWsHandler(wss, store, joinLimiter);

  return {
    server,
    wss,
    store,
    close: async () => {
      wsHandle.dispose();
      store.dispose();
      for (const client of wss.clients) {
        client.terminate();
      }
      await new Promise<void>((resolve) => wss.close(() => resolve()));
      await new Promise<void>((resolve, reject) =>
        server.close((err) => (err ? reject(err) : resolve())),
      );
    },
  };
}
