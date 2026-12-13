$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$serverDir = Join-Path $scriptDir "..\server"

# Quick zero-cost local PC hosting via Cloudflare Quick Tunnel (no credit card / VM needed).
# Starts the local SyncWatch Node server on port 3000 and creates a temporary HTTPS/WSS URL.
# Covers: Room sync, Text chat, Mode B (local files), Mode C (URL/YouTube), Mode A direct STUN.
# Note: Mode A TURN relay & self-hosted LiveKit SFU voice require the Linux VM / Docker stack.

if (-not (Get-Command cloudflared -ErrorAction SilentlyContinue)) {
    Write-Host "cloudflared not found. Install via: winget install Cloudflare.cloudflared" -ForegroundColor Yellow
    exit 1
}

Push-Location $serverDir
try {
    if (-not (Test-Path "dist/index.js")) {
        npm run build
    }
    $serverProc = Start-Process -FilePath "node" -ArgumentList "dist/index.js" -WorkingDirectory $serverDir -PassThru -NoNewWindow
    Start-Sleep -Seconds 2
    Write-Host "SyncWatch server started (PID $($serverProc.Id)). Launching Cloudflare Quick Tunnel..." -ForegroundColor Green
    Write-Host "Copy the https://*.trycloudflare.com URL printed below and share it with friends." -ForegroundColor Cyan
    try {
        cloudflared tunnel --url http://127.0.0.1:3000
    } finally {
        if (-not $serverProc.HasExited) {
            Stop-Process -Id $serverProc.Id -Force
        }
    }
} finally {
    Pop-Location
}
