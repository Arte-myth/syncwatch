import { describe, it, expect, beforeAll, afterAll } from 'vitest';
import http from 'node:http';

// Health endpoint integration test.
// Starts the server inline to avoid port conflicts with the main process.

let server: http.Server;
let baseUrl: string;

beforeAll(async () => {
  // Dynamically import to allow env to be set before module initialisation.
  process.env['PORT'] = '0'; // OS-assigned port
  process.env['NODE_ENV'] = 'test';

  const { healthRouter } = await import('../src/routes/health.js');
  server = http.createServer((req, res) => {
    if (req.url === '/health' && req.method === 'GET') {
      return healthRouter(req, res);
    }
    res.writeHead(404);
    res.end();
  });

  await new Promise<void>((resolve) => server.listen(0, resolve));
  const addr = server.address() as { port: number };
  baseUrl = `http://127.0.0.1:${addr.port}`;
});

afterAll(() => {
  return new Promise<void>((resolve, reject) =>
    server.close((err) => (err ? reject(err) : resolve())),
  );
});

describe('GET /health', () => {
  it('returns 200 with status ok', async () => {
    const res = await fetch(`${baseUrl}/health`);
    expect(res.status).toBe(200);

    const body = (await res.json()) as Record<string, unknown>;
    expect(body['status']).toBe('ok');
    expect(body['version']).toBe('0.1.0');
    expect(typeof body['uptimeMs']).toBe('number');
  });

  it('returns 404 for unknown routes', async () => {
    const res = await fetch(`${baseUrl}/unknown`);
    expect(res.status).toBe(404);
  });
});
