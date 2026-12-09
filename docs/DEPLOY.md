# SyncWatch Deployment Guide

> Target: Oracle Cloud Always Free (ARM, Ubuntu 22.04)  
> Local dev: `docker compose -f infra/docker-compose.dev.yml up` – no cloud needed

---

## Prerequisites

- A free-tier Oracle Cloud instance (VM.Standard.A1.Flex, 1–4 OCPU, 6–24 GB RAM)
- Ubuntu 22.04 (or 24.04) image
- A domain name with an A record pointing to the instance's public IP
- Docker + Docker Compose v2 installed on the instance

---

## 1. Oracle Cloud network setup

### Security list rules (Ingress)

| Protocol | Port range | Source | Purpose |
|----------|-----------|--------|---------|
| TCP | 22 | Your IP | SSH |
| TCP | 80 | 0.0.0.0/0 | HTTP (Caddy redirect) |
| TCP | 443 | 0.0.0.0/0 | HTTPS |
| TCP | 7880–7881 | 0.0.0.0/0 | LiveKit SFU |
| UDP | 3478 | 0.0.0.0/0 | TURN (plain) |
| TCP | 5349 | 0.0.0.0/0 | TURN over TLS |
| UDP | 5349 | 0.0.0.0/0 | TURN over TLS/DTLS |
| UDP | 49152–49400 | 0.0.0.0/0 | TURN relay (narrow range) |
| UDP | 50000–50500 | 0.0.0.0/0 | LiveKit ICE relay |

> **Important:** Oracle Ubuntu images have **local iptables/nftables rules** in
> addition to the cloud security list. Both must be opened, or traffic will
> still be blocked even after updating the security list.

### Local firewall rules (run on the instance)

```bash
# Ubuntu 22.04 uses iptables by default
sudo iptables -I INPUT -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 443 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 7880:7881 -j ACCEPT
sudo iptables -I INPUT -p udp --dport 3478 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 5349 -j ACCEPT
sudo iptables -I INPUT -p udp --dport 5349 -j ACCEPT
sudo iptables -I INPUT -p udp --dport 49152:49400 -j ACCEPT
sudo iptables -I INPUT -p udp --dport 50000:50500 -j ACCEPT

# Persist across reboots
sudo apt-get install -y iptables-persistent
sudo netfilter-persistent save
```

---

## 2. DNS

Add an A record for `syncwatch.example.com` → instance public IP. Wait for
propagation (TTL ≤ 300 s recommended during setup).

---

## 3. Clone and configure

```bash
git clone https://github.com/YOUR_ORG/syncwatch.git
cd syncwatch

# Copy and edit server env
cp server/.env.example server/.env
nano server/.env   # Set LIVEKIT_API_KEY, LIVEKIT_API_SECRET, TURN_SECRET, etc.

# Update Caddyfile with real domain
nano infra/Caddyfile   # Replace syncwatch.example.com

# Update livekit.yaml with real domain and keys
nano infra/livekit.yaml

# Update coturn.conf with TURN_SECRET and external-ip
nano infra/coturn.conf
```

---

## 4. TLS

Caddy provisions TLS automatically via Let's Encrypt when the domain resolves
to the server and ports 80/443 are open. No manual certificate steps needed.

For TURN over TLS (port 5349), coturn needs a certificate. Options:
1. **Caddy-managed cert symlink:** After Caddy has issued the cert, symlink it
   into coturn's config path:
   ```bash
   ln -s /var/lib/docker/volumes/syncwatch_caddy_data/_data/caddy/certificates/acme-v02.api.letsencrypt.org-directory/syncwatch.example.com/syncwatch.example.com.crt \
     /etc/coturn/cert.pem
   ```
2. **certbot standalone** (before starting Caddy): `certbot certonly --standalone -d syncwatch.example.com`

---

## 5. Start

```bash
cd infra
docker compose up -d

# Check logs
docker compose logs -f server
docker compose logs -f livekit
docker compose logs -f coturn
docker compose logs -f caddy
```

---

## 6. Health check

```bash
curl https://syncwatch.example.com/health
# Expected: {"status":"ok","version":"0.1.0","uptimeMs":...}
```

---

## 7. TURN relay port range note

The coturn config uses ports **49152–49400** (248 ports). This supports:
- 8 members × 2 WebRTC connections × ~15 ports each = ~240 ports needed
- Adjust `min-port` / `max-port` and the OCI security list together if you
  increase `ROOM_MAX_MEMBERS`.

---

## 8. Updating

```bash
git pull
docker compose build server
docker compose up -d --no-deps server
```

---

## 9. Free-tier VM spec guidance

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| OCPU | 1 (ARM) | 2 |
| RAM | 6 GB | 12 GB |
| Storage | 50 GB | 100 GB |
| Network | 480 Mbps (OCI limit) | — |

> **LiveKit RAM:** LiveKit SFU (audio-only) uses ~100–300 MB for 8 concurrent
> audio streams. The free ARM instance with 6 GB is sufficient.
