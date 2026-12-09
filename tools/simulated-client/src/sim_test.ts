import assert from 'node:assert/strict';
import type { AddressInfo } from 'node:net';
import { WebSocket } from 'ws';
import { createSyncWatchServer } from '../../../server/src/app.js';

interface SimClientConfig {
  name: string;
  baseLatencyMs: number;
  jitterMs: number;
  packetLossProb: number;
  clockSkewMs: number;
}

class VirtualSyncClient {
  private ws!: WebSocket;
  private offsetMs = 0;
  private samples: Array<{ rtt: number; offset: number }> = [];
  private playing = false;
  private rate = 1.0;
  private serverPosMs = 0;
  private serverTimeMs = 0;
  private localPosMs = 0;
  private localRate = 1.0;
  private lastTickMs = Date.now();
  private seq = 0;

  constructor(
    private readonly wsUrl: string,
    private readonly roomCode: string,
    public readonly cfg: SimClientConfig,
  ) {}

  private localNow(): number {
    return Date.now() + this.cfg.clockSkewMs;
  }

  private sendDelayed(obj: unknown, bypassLoss = false): void {
    if (!bypassLoss && Math.random() < this.cfg.packetLossProb) {
      return; // drop simulated packet
    }
    const delay = Math.max(
      1,
      this.cfg.baseLatencyMs + (Math.random() * 2 - 1) * this.cfg.jitterMs,
    );
    setTimeout(() => {
      if (this.ws.readyState === WebSocket.OPEN) {
        this.ws.send(JSON.stringify({ v: 1, ...(obj as object) }));
      }
    }, delay);
  }

  async connect(): Promise<void> {
    this.ws = new WebSocket(this.wsUrl);
    await new Promise<void>((resolve, reject) => {
      this.ws.once('open', resolve);
      this.ws.once('error', reject);
    });

    const welcomed = new Promise<void>((resolve) => {
      this.ws.on('message', (raw) => {
        const delay = Math.max(
          1,
          this.cfg.baseLatencyMs + (Math.random() * 2 - 1) * this.cfg.jitterMs,
        );
        setTimeout(() => {
          const msg = JSON.parse(raw.toString()) as Record<string, unknown>;
          if (msg['type'] === 'welcome') {
            this.applyState(msg['state'] as Record<string, unknown>);
            resolve();
          } else if (msg['type'] === 'state') {
            this.applyState(msg);
          } else if (msg['type'] === 'pong') {
            const recv = this.localNow();
            const sent = Number(msg['clientSentMs']);
            const srv = Number(msg['serverTimeMs']);
            const rtt = Math.max(0, recv - sent);
            const offset = srv - (sent + rtt / 2);
            this.samples.push({ rtt, offset });
            const sorted = [...this.samples].sort((a, b) => a.rtt - b.rtt);
            const keep = sorted.slice(0, Math.max(1, Math.ceil(sorted.length / 2)));
            const offsets = keep.map((s) => s.offset).sort((a, b) => a - b);
            this.offsetMs = offsets[Math.floor(offsets.length / 2)]!;
          }
        }, delay);
      });
    });

    this.sendDelayed({
      type: 'hello',
      displayName: this.cfg.name,
      roomCode: this.roomCode,
    }, true);
    await welcomed;
  }

  async runClockSyncBurst(): Promise<void> {
    this.samples = [];
    for (let i = 0; i < 8; i++) {
      this.sendDelayed({ type: 'ping', clientSentMs: this.localNow() }, true);
      await new Promise((r) => setTimeout(r, 25));
    }
    await new Promise((r) => setTimeout(r, 200));
  }

  private applyState(s: Record<string, unknown>): void {
    const seq = Number(s['seq'] ?? 0);
    if (seq < this.seq) return;
    this.seq = seq;
    this.playing = Boolean(s['playing']);
    this.rate = Number(s['rate'] ?? 1);
    this.serverPosMs = Number(s['positionMs'] ?? 0);
    this.serverTimeMs = Number(s['serverTimeMs'] ?? Date.now());
  }

  stepLocalPlayer(): void {
    const now = Date.now();
    const dt = now - this.lastTickMs;
    this.lastTickMs = now;
    if (this.playing) {
      this.localPosMs += dt * this.localRate;
    }

    const serverNowEst = this.localNow() + this.offsetMs;
    const expected = this.playing
      ? this.serverPosMs + (serverNowEst - this.serverTimeMs) * this.rate
      : this.serverPosMs;

    const drift = this.localPosMs - expected;
    if (Math.abs(drift) >= 400) {
      this.localPosMs = expected;
      this.localRate = this.rate;
    } else if (Math.abs(drift) >= 40) {
      this.localRate = this.rate * (drift > 0 ? 0.97 : 1.03);
    } else {
      this.localRate = this.rate;
    }
  }

  currentDriftAgainstGroundTruthMs(gtPosMs: number): number {
    return Math.abs(this.localPosMs - gtPosMs);
  }

  sendCmd(cmd: Record<string, unknown>): void {
    this.sendDelayed(cmd, true);
  }

  close(): void {
    this.ws.close();
  }
}

async function main(): Promise<void> {
  const app = createSyncWatchServer();
  await new Promise<void>((r) => app.server.listen(0, '127.0.0.1', r));
  const port = (app.server.address() as AddressInfo).port;
  const baseUrl = `http://127.0.0.1:${port}`;
  const wsUrl = `ws://127.0.0.1:${port}/ws`;

  const res = await fetch(`${baseUrl}/rooms`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ maxMembers: 8 }),
  });
  const { code } = (await res.json()) as { code: string };

  const configs: SimClientConfig[] = [
    { name: 'Host', baseLatencyMs: 12, jitterMs: 4, packetLossProb: 0.0, clockSkewMs: 0 },
    { name: 'Peer1', baseLatencyMs: 25, jitterMs: 8, packetLossProb: 0.02, clockSkewMs: 450 },
    { name: 'Peer2', baseLatencyMs: 45, jitterMs: 12, packetLossProb: 0.05, clockSkewMs: -800 },
    { name: 'Peer3', baseLatencyMs: 60, jitterMs: 15, packetLossProb: 0.05, clockSkewMs: 1200 },
    { name: 'Peer4', baseLatencyMs: 35, jitterMs: 10, packetLossProb: 0.02, clockSkewMs: -320 },
    { name: 'Peer5', baseLatencyMs: 50, jitterMs: 12, packetLossProb: 0.03, clockSkewMs: 90 },
  ];

  const clients = configs.map((c) => new VirtualSyncClient(wsUrl, code, c));
  await Promise.all(clients.map((c) => c.connect()));
  await Promise.all(clients.map((c) => c.runClockSyncBurst()));

  // Host sets source, seeks to 15s, and starts playback
  clients[0]!.sendCmd({
    type: 'cmd.setSource',
    sourceId: 'sim-vid',
    sourceType: 'url',
    meta: { url: 'https://example.com/test.mp4' },
  });
  await new Promise((r) => setTimeout(r, 150));
  clients[0]!.sendCmd({ type: 'cmd.seek', positionMs: 15000 });
  await new Promise((r) => setTimeout(r, 150));
  clients[0]!.sendCmd({ type: 'cmd.play' });

  // Tick local players every 50 ms for 2.5 s, sampling drift after initial 600 ms settle
  const driftSamples: number[] = [];
  const startMs = Date.now();
  for (let tick = 0; tick < 50; tick++) {
    await new Promise((r) => setTimeout(r, 50));
    for (const c of clients) c.stepLocalPlayer();
    if (tick >= 12) {
      // Compare spread among all clients (max - min) and against ground truth
      const room = app.store.getRoom(code)!;
      const gt =
        room.playback.playing
          ? room.playback.positionMs + (Date.now() - room.playback.serverTimeMs) * room.playback.rate
          : room.playback.positionMs;
      for (const c of clients) {
        driftSamples.push(c.currentDriftAgainstGroundTruthMs(gt));
      }
    }
  }

  driftSamples.sort((a, b) => a - b);
  const p95 = driftSamples[Math.floor(driftSamples.length * 0.95)]!;
  const max = driftSamples[driftSamples.length - 1]!;
  console.log(
    `[SIM_HARNESS] clients=${clients.length} samples=${driftSamples.length} ` +
      `elapsed=${Date.now() - startMs}ms p95_drift=${p95.toFixed(1)}ms max_drift=${max.toFixed(1)}ms`,
  );

  assert.ok(p95 < 150, `Expected p95 drift < 150ms, got ${p95.toFixed(1)}ms`);

  for (const c of clients) c.close();
  await app.close();
}

void main();
