#!/usr/bin/env bash
set -euo pipefail

# Turnkey SyncWatch Self-Host Bootstrap for Ubuntu 22.04/24.04 (Oracle Cloud Always Free / any Linux VPS)
# Sets up: Node Sync+Signaling Server, LiveKit SFU (Voice), coturn (Mode A TURN), and Caddy (Auto-HTTPS).
#
# Usage:
#   chmod +x infra/setup.sh
#   sudo ./infra/setup.sh [optional-domain]
#
# If no domain is supplied, setup.sh detects your VM's public IPv4 and configures
# <PUBLIC_IP_DASHES>.sslip.io with automatic Let's Encrypt HTTPS (zero domain purchase needed).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "==> SyncWatch Free-Tier Self-Host Setup"

# 1. Install Docker + Compose plugin if absent
if ! command -v docker >/dev/null 2>&1; then
  echo "==> Installing Docker Engine & Compose plugin..."
  apt-get update -y
  apt-get install -y ca-certificates curl openssl
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "${VERSION_CODENAME}") stable" | tee /etc/apt/sources.list.d/docker.list >/dev/null
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
fi

# 2. Detect public IP and choose domain
PUBLIC_IP="$(curl -fsS -4 https://api.ipify.org || curl -fsS -4 https://ifconfig.me)"
if [ -z "${PUBLIC_IP}" ]; then
  echo "ERROR: Could not detect public IPv4 address. Pass domain manually: sudo ./infra/setup.sh your.domain" >&2
  exit 1
fi

DEFAULT_DOMAIN="${PUBLIC_IP//./-}.sslip.io"
DOMAIN="${1:-$DEFAULT_DOMAIN}"
echo "==> Public IP: ${PUBLIC_IP}"
echo "==> Domain:    ${DOMAIN}"

# 3. Generate secrets
LK_KEY="sw_$(openssl rand -hex 6)"
LK_SECRET="$(openssl rand -hex 24)"
TURN_SECRET="$(openssl rand -hex 24)"

# 4. Write server/.env
cat > "${REPO_ROOT}/server/.env" <<EOF
PORT=3000
NODE_ENV=production
LOG_LEVEL=info

ROOM_MAX_MEMBERS=8
ROOM_EXPIRY_MS=600000
ROOM_CODE_LENGTH=6

WS_MAX_MSG_SIZE_BYTES=65536
WS_HEARTBEAT_INTERVAL_MS=30000
WS_HEARTBEAT_TIMEOUT_MS=60000
WS_MSG_RATE_LIMIT=60
WS_JOIN_RATE_LIMIT_WINDOW_MS=60000
WS_JOIN_RATE_LIMIT_MAX=10

LIVEKIT_API_KEY=${LK_KEY}
LIVEKIT_API_SECRET=${LK_SECRET}
LIVEKIT_URL=wss://${DOMAIN}/livekit

TURN_SECRET=${TURN_SECRET}
TURN_HOST=${DOMAIN}
TURN_PORT=3478
TURN_CREDENTIAL_TTL_S=86400
EOF
chmod 600 "${REPO_ROOT}/server/.env"

# 5. Configure Caddyfile
cat > "${SCRIPT_DIR}/Caddyfile" <<EOF
${DOMAIN} {
  reverse_proxy /ws     server:3000
  reverse_proxy /rooms* server:3000
  reverse_proxy /health server:3000

  handle_path /livekit* {
    reverse_proxy host.docker.internal:7880
  }

  encode gzip

  header {
    Strict-Transport-Security "max-age=31536000; includeSubDomains"
    X-Content-Type-Options nosniff
    X-Frame-Options DENY
    Referrer-Policy strict-origin-when-cross-origin
    -Server
  }
}
EOF

# 6. Configure LiveKit
cat > "${SCRIPT_DIR}/livekit.yaml" <<EOF
port: 7880
rtc:
  port_range_start: 50000
  port_range_end: 50500
  use_external_ip: true
  use_ice_lite: false
  stun_servers:
    - stun:stun.l.google.com:19302
    - stun:stun1.l.google.com:19302

keys:
  ${LK_KEY}: ${LK_SECRET}

room:
  auto_create_enabled: true
  max_participants: 8
  empty_timeout: 600

turn:
  enabled: false

logging:
  level: info
  sample: false
EOF

# 7. Configure coturn (first start without TLS certs so Caddy can issue port 80/443 cert cleanly)
cat > "${SCRIPT_DIR}/coturn.conf" <<EOF
listening-port=3478
tls-listening-port=5349
external-ip=${PUBLIC_IP}
realm=${DOMAIN}
use-auth-secret
static-auth-secret=${TURN_SECRET}
min-port=49152
max-port=49400
log-file=stdout
no-multicast-peers
denied-peer-ip=0.0.0.0-0.255.255.255
denied-peer-ip=100.64.0.0-100.127.255.255
denied-peer-ip=127.0.0.0-127.255.255.255
denied-peer-ip=169.254.0.0-169.254.255.255
denied-peer-ip=172.16.0.0-172.31.255.255
denied-peer-ip=192.168.0.0-192.168.255.255
denied-peer-ip=10.0.0.0-10.255.255.255
EOF

# 8. Open Oracle Ubuntu iptables rules idempotently (in addition to Oracle Cloud Security List!)
if command -v iptables >/dev/null 2>&1; then
  echo "==> Configuring OS firewall rules..."
  for rule in \
    "-p tcp --dport 80" \
    "-p tcp --dport 443" \
    "-p udp --dport 443" \
    "-p tcp --dport 7881" \
    "-p udp --dport 3478" \
    "-p tcp --dport 3478" \
    "-p tcp --dport 5349" \
    "-p udp --dport 5349" \
    "-p udp --dport 49152:49400" \
    "-p udp --dport 50000:50500"
  do
    # shellcheck disable=SC2086
    if ! iptables -C INPUT $rule -j ACCEPT 2>/dev/null; then
      iptables -I INPUT 1 $rule -j ACCEPT || true
    fi
  done
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save || true
  fi
fi

# 9. Start Docker Compose stack
echo "==> Starting SyncWatch stack..."
cd "$SCRIPT_DIR"
docker compose up -d --build

# 10. Wait for Caddy HTTPS certificate & health check, then wire coturn TLS certs
echo "==> Waiting for HTTPS certificate provisioning on https://${DOMAIN}/health ..."
for i in $(seq 1 30); do
  if curl -fsS "https://${DOMAIN}/health" >/dev/null 2>&1; then
    echo "==> HTTPS health check PASSED!"
    break
  fi
  sleep 2
done

CERT_CRT="/caddy_data/caddy/certificates/acme-v02.api.letsencrypt.org-directory/${DOMAIN}/${DOMAIN}.crt"
CERT_KEY="/caddy_data/caddy/certificates/acme-v02.api.letsencrypt.org-directory/${DOMAIN}/${DOMAIN}.key"
if docker compose exec -T coturn test -f "${CERT_CRT}" 2>/dev/null; then
  echo "==> Enabling TURN over TLS (5349) with Caddy certificate..."
  printf '\ncert=%s\npkey=%s\n' "${CERT_CRT}" "${CERT_KEY}" >> "${SCRIPT_DIR}/coturn.conf"
  docker compose restart coturn
fi

echo ""
echo "=========================================================="
echo "SyncWatch hosting is LIVE!"
echo "Paste this Server URL into Windows & Android SyncWatch:"
echo "  https://${DOMAIN}"
echo ""
echo "Health check:"
echo "  curl https://${DOMAIN}/health"
echo "=========================================================="
