# SyncWatch Free-Tier Hosting & Deployment Guide

> Everything in SyncWatch is designed to run for **$0/month** on free-tier infrastructure, supporting **Sync + Chat + Mode B/C + Voice (Microphone) + Mode A P2P (with TURN fallback)** for your watch-party group (2–8+ concurrent users).

---

## Which free hosting option should I pick?

| Option | Cost | Needs card? | What works | Trade-offs |
|---|---|---|---|---|
| **Option 1: Oracle Cloud Always Free VM** *(Recommended)* | **$0 forever** | Yes (free trial / $0 verification) | **Everything:** Sync, Chat, Voice (LiveKit), Mode A TURN (`coturn`), Auto-HTTPS (`Caddy`) | Manual 10-min setup (automated via `infra/setup.sh`) |
| **Option 2: Render Free + LiveKit Cloud Free** | **$0/mo** | No | Sync, Chat, Voice (`5,000` mins/mo free), Mode B/C, Mode A direct STUN | Render sleeps after 15m idle (~25s wake-up); no TURN relay unless adding free Metered TURN |
| **Option 3: Local PC + Cloudflare Quick Tunnel** | **$0** | No | Sync, Chat, Mode B/C, Mode A direct STUN while host PC is running | Only online when your PC runs; Mode A TURN & self-hosted LiveKit disabled unless on Linux/Docker |

---

## Option 1 — All-in-One Free Tier: Oracle Cloud Always Free (Sync + Voice + TURN + HTTPS)

Oracle Cloud's Always Free tier gives you up to **4 ARM OCPUs, 24 GB RAM, and 10 TB/month outbound bandwidth** for **$0 forever**. For 8 concurrent SyncWatch users (including LiveKit audio + occasional Mode A TURN relay), even a **1 OCPU / 6 GB RAM** Ubuntu VM is far more than enough.

### Step 1: Create the free Ubuntu VM
1. Sign up for Oracle Cloud Free Tier and create an instance:
   - **Image:** Ubuntu 22.04 or Ubuntu 24.04
   - **Shape:** `VM.Standard.A1.Flex` (`2` OCPUs, `12 GB` RAM — well within Always Free `4 OCPU / 24 GB` quota; or `1` OCPU / `6 GB`)
   - Note the instance's **Public IPv4 address**.

### Step 2: Open Oracle Cloud Ingress Rules (Security List)
In **Networking → Virtual Cloud Networks → Your VCN → Security Lists → Default Security List → Add Ingress Rules**:

| Source CIDR | Protocol | Destination Port Range | Purpose |
|---|---|---|---|
| `0.0.0.0/0` | TCP | `80` | HTTP (Let's Encrypt / redirect) |
| `0.0.0.0/0` | TCP | `443` | HTTPS + WSS (Sync API, WS, LiveKit signaling) |
| `0.0.0.0/0` | UDP | `443` | HTTP/3 |
| `0.0.0.0/0` | TCP | `7881` | LiveKit WebRTC ICE/TCP fallback |
| `0.0.0.0/0` | UDP | `3478` | STUN / TURN |
| `0.0.0.0/0` | TCP | `3478` | TURN/TCP |
| `0.0.0.0/0` | TCP | `5349` | TURN over TLS (`turns:`) |
| `0.0.0.0/0` | UDP | `5349` | TURN over DTLS |
| `0.0.0.0/0` | UDP | `49152-49400` | coturn Mode A P2P media relay |
| `0.0.0.0/0` | UDP | `50000-50500` | LiveKit Voice WebRTC UDP media |

> **Important:** Oracle Ubuntu images ALSO enforce local OS `iptables` rules by default. `infra/setup.sh` opens these OS ports automatically.

### Step 3: Optional Domain (Zero-Domain works too!)
- **Zero-config default:** You do **not** need to buy a domain. `infra/setup.sh` automatically uses `<YOUR-PUBLIC-IP-DASHES>.sslip.io` (e.g., `132-145-10-20.sslip.io`), which Caddy automatically signs with a trusted Let's Encrypt TLS certificate!
- **Free custom subdomain (optional):** Create a free subdomain at [DuckDNS](https://www.duckdns.org/) pointing to your VM's Public IPv4 and pass it to `setup.sh`.

### Step 4: One-Command Setup on the VM
SSH into your Ubuntu VM and run:

```bash
git clone <YOUR_REPO_URL> syncwatch
cd syncwatch
chmod +x infra/setup.sh

# Auto-uses <IP>.sslip.io:
sudo ./infra/setup.sh

# OR with your DuckDNS / custom domain:
# sudo ./infra/setup.sh myparty.duckdns.org
```

`setup.sh` will automatically:
1. Install Docker Engine & Docker Compose v2 if missing.
2. Generate random `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, and `TURN_SECRET`.
3. Write `server/.env`, `infra/Caddyfile`, `infra/livekit.yaml`, and `infra/coturn.conf`.
4. Open the required Ubuntu `iptables` rules cleanly.
5. Build & start `server`, `livekit`, `coturn`, and `caddy`.
6. Verify `https://<DOMAIN>/health` and wire Caddy's TLS certificate into `coturn` port `5349`.

### Step 5: Connect Clients
Open SyncWatch on Windows & Android and set **Server URL** to:
```
https://<YOUR_DOMAIN_FROM_SETUP_OUTPUT>
```
Create a room, share the 6-character code (or `syncwatch://join/CODE`), and test Sync + Chat + Voice (`Join Voice`) + Mode A/B/C!

---

## Option 2 — Zero Credit Card Cloud Split (Render Free + LiveKit Cloud Free)

If you don't have a card for Oracle Cloud:
1. **Sync/Chat/Signaling Server (`$0/mo`):**
   - Push this repo to GitHub and deploy using the root [`render.yaml`](../render.yaml) Blueprint on **Render Free Tier** (or deploy [`server/Dockerfile`](../server/Dockerfile) on **Koyeb Free**).
   - *Limitation:* Render free instances sleep after 15 minutes of inactivity and take ~20–30 s to cold-boot the first request when starting a session.
2. **Voice (`$0/mo`):**
   - Create a free account on **LiveKit Cloud** (`Build` plan: **5,000 free participant-minutes/month**, no card required).
   - Copy its **WebSocket URL** (`wss://...livekit.cloud`), **API Key**, and **API Secret** into Render's Environment Variables as `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`.
3. **Mode A P2P:**
   - Direct STUN works out of the box on most home Wi-Fi networks (`stun:stun.l.google.com:19302`). For strict NAT/mobile data fallback without a VM, set `TURN_HOST`, `TURN_PORT`, and `TURN_SECRET` from a coturn instance or free STUN/TURN provider.

---

## Option 3 — Quick Friend-Night Hosting from Windows PC ($0, No Server/Cloud)

If you just want friends to join your PC right now for movie night:
```powershell
# Prerequisite: winget install Cloudflare.cloudflared
.\infra\tunnel_host.ps1
```
Share the printed `https://<random>.trycloudflare.com` URL. Sync, text chat, Mode B (matching files), Mode C (URL/YouTube), and direct P2P Mode A work immediately while your PC runs. *(Voice/LiveKit & coturn require Docker Linux VM or Option 2 LiveKit Cloud.)*

---

## Operations & Troubleshooting

```bash
# Inspect running containers and health (Oracle VM)
cd infra && docker compose ps

# Follow logs
docker compose logs -f server caddy livekit coturn

# Update server after git pull
docker compose build server && docker compose up -d --no-deps server
```

- **`Voice connection failed`:** Ensure UDP `50000–50500` and TCP `7881` are open in BOTH Oracle Cloud Security List and `sudo iptables -L INPUT -n`, and confirm `server/.env` has `LIVEKIT_URL=wss://<DOMAIN>/livekit`.
- **Mode A stuck on `Connecting...`:** One peer has strict symmetric NAT; confirm `coturn` is running (`docker compose logs coturn`) and UDP `3478` + `49152-49400` are open.
- **Local Development (no cloud, Windows/Linux):**
  ```bash
  docker compose -f infra/docker-compose.dev.yml up
  ```
