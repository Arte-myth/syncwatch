$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDir = Join-Path $scriptDir "..\..\app"

$env:PATH = "$env:LOCALAPPDATA\Microsoft\WinGet\Links;$env:USERPROFILE\flutter\bin;$env:PATH"

# 1. Build release Windows application
Push-Location $appDir
try {
    flutter build windows --release
} finally {
    Pop-Location
}

# 2. Fetch official Microsoft WebView2 Evergreen Bootstrapper (~1.7 MB) if absent
$wv2 = Join-Path $scriptDir "MicrosoftEdgeWebview2Setup.exe"
if (-not (Test-Path $wv2)) {
    Write-Host "Downloading official WebView2 Runtime Bootstrapper..."
    Invoke-WebRequest -Uri "https://go.microsoft.com/fwlink/p/?LinkId=2124703" -OutFile $wv2 -UseBasicParsing
}

# 3. Compile Inno Setup installer
$iscc = Get-Command iscc -ErrorAction SilentlyContinue
if (-not $iscc) {
    $candidates = @(
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    )
    $found = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $found) { throw "ISCC.exe (Inno Setup 6) not found." }
    & $found (Join-Path $scriptDir "syncwatch.iss")
} else {
    & $iscc.Source (Join-Path $scriptDir "syncwatch.iss")
}
