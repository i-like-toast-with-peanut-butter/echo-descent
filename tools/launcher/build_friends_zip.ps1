<#
.SYNOPSIS
  Builds the PRIVATE friends pack: preconfigured Tailscale launcher + official Tailscale
  installer + START-HERE instructions, all in one ZIP. Output goes to dist\friends\ (gitignored);
  the Tailscale IP is baked only into that private launcher and is never committed/pushed.

.DESCRIPTION
  Reads private values from parameters or from an ignored local file `friends_config.local.json`
  in the repo root:
    { "tailnet_host": "100.x.y.z", "tailnet_port": 8910,
      "manifest_url": "https://raw.githubusercontent.com/.../updates/manifest.json",
      "tailscale_version": "1.106.6" }

  The friend launcher passes `-- --tailnet-host=<host> --tailnet-port=<port>` to the game on
  every launch, so the Join IP/port are prefilled and the Hub HUD shows the Tailnet address.
  Friends must be invited to the host's tailnet (Tailscale Admin -> Users -> Invite) and install
  Tailscale + sign in once.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/launcher/build_friends_zip.ps1
#>
param(
    [string]$TailnetHost = "",
    [int]$TailnetPort = 0,
    [string]$ManifestUrl = "",
    [string]$TailscaleVersion = "",
    [string]$TailscaleInstaller = "",
    [string]$OutDir = "",
    [switch]$SkipInstallerDownload
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$cfg = @{}
$cfgPath = Join-Path $root "friends_config.local.json"
if (Test-Path $cfgPath) {
    $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
}
if ([string]::IsNullOrWhiteSpace($TailnetHost) -and $cfg.PSObject.Properties.Name -contains "tailnet_host") { $TailnetHost = [string]$cfg.tailnet_host }
if ($TailnetPort -le 0 -and $cfg.PSObject.Properties.Name -contains "tailnet_port") { $TailnetPort = [int]$cfg.tailnet_port }
if ([string]::IsNullOrWhiteSpace($ManifestUrl) -and $cfg.PSObject.Properties.Name -contains "manifest_url") { $ManifestUrl = [string]$cfg.manifest_url }
if ([string]::IsNullOrWhiteSpace($TailscaleVersion) -and $cfg.PSObject.Properties.Name -contains "tailscale_version") { $TailscaleVersion = [string]$cfg.tailscale_version }

if ([string]::IsNullOrWhiteSpace($ManifestUrl)) {
    $ManifestUrl = "https://raw.githubusercontent.com/i-like-toast-with-peanut-butter/echo-descent/main/updates/manifest.json"
}
if ($TailnetPort -le 0) { $TailnetPort = 8910 }
if ([string]::IsNullOrWhiteSpace($TailscaleVersion)) { $TailscaleVersion = "1.106.6" }
$TailnetHost = $TailnetHost.Trim()
if ([string]::IsNullOrWhiteSpace($TailnetHost)) {
    throw "No Tailscale host configured. Pass -TailnetHost 100.x.y.z or create friends_config.local.json (gitignored)."
}
if ($TailnetHost -notmatch '^[A-Za-z0-9._:-]{1,128}$') { throw "TailnetHost may only contain letters, digits, '.', '-', '_' and ':'." }

if ([string]::IsNullOrWhiteSpace($OutDir)) { $OutDir = Join-Path $root "dist\friends" }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$OutDir = (Resolve-Path $OutDir).Path
$cacheDir = Join-Path $OutDir "cache"
if (-not (Test-Path $cacheDir)) { New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null }

# 1) Official Tailscale installer
if ([string]::IsNullOrWhiteSpace($TailscaleInstaller)) {
    $installerName = "tailscale-setup-$TailscaleVersion.exe"
    $TailscaleInstaller = Join-Path $cacheDir $installerName
    if (-not (Test-Path $TailscaleInstaller)) {
        if ($SkipInstallerDownload) { throw "Tailscale installer not cached and -SkipInstallerDownload set: $TailscaleInstaller" }
        $url = "https://pkgs.tailscale.com/stable/$installerName"
        Write-Host "Downloading official Tailscale installer: $url"
        Invoke-WebRequest -Uri $url -OutFile $TailscaleInstaller -UseBasicParsing -TimeoutSec 300
    }
}
if (-not (Test-Path $TailscaleInstaller)) { throw "Tailscale installer missing: $TailscaleInstaller" }
$TailscaleInstaller = (Resolve-Path $TailscaleInstaller).Path
$tsInfo = Get-Item $TailscaleInstaller
if ($tsInfo.Length -lt 500KB) { throw "Tailscale installer looks too small ($($tsInfo.Length) bytes): $TailscaleInstaller" }
Write-Host ("Tailscale installer: {0} ({1:N1} MB)" -f $tsInfo.Name, ($tsInfo.Length / 1MB))
try {
    $sig = Get-AuthenticodeSignature $TailscaleInstaller
    if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate -and $sig.SignerCertificate.Subject -match 'Tailscale') {
        Write-Host "       Authenticode signature: Valid (Tailscale Inc.)"
    } else {
        Write-Warning "Tailscale installer signature status: $($sig.Status) - expected Valid Tailscale Inc. signature."
    }
} catch { Write-Warning "Could not verify Tailscale installer signature: $($_.Exception.Message)" }

# 2) Private launcher with embedded Tailscale host
$launcherOut = Join-Path $OutDir "EchoDescentLauncher.exe"
& (Join-Path $root "tools\launcher\build_launcher.ps1") -ManifestUrl $ManifestUrl -TailnetHost $TailnetHost -TailnetPort $TailnetPort -Output $launcherOut | ForEach-Object { Write-Host $_ }
if (-not (Test-Path $launcherOut)) { throw "Friend launcher build failed." }

# 3) Staging folder + instructions
$stageName = "EchoDescent-Tailscale"
$stage = Join-Path $OutDir $stageName
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item $launcherOut (Join-Path $stage "EchoDescentLauncher.exe") -Force
Copy-Item $TailscaleInstaller (Join-Path $stage $tsInfo.Name) -Force
$guide = @"
ECHO DESCENT - FRIENDS PACK (TAILSCALE)
======================================

This folder is PRIVATE - it contains the host's tailnet configuration. Do not post it publicly.

WHAT IS IN THIS PACK
  - $(Split-Path $launcherOut -Leaf)   : Echo Descent launcher/updater (already configured for the host's Tailscale address)
  - $($tsInfo.Name) : official Tailscale installer for Windows
  - START-HERE.txt : this file

STEP 1 - JOIN THE HOST'S TAILSCALE NETWORK (one-time)
  Ask the host to invite your email to their Tailscale tailnet
  (host: Tailscale admin console -> Users -> Invite). Accept the invite email.
  Then run $($tsInfo.Name) from this folder, open Tailscale, and sign in
  with the SAME invited email. Make sure Tailscale shows "Connected".

STEP 2 - START ECHO DESCENT
  Double-click EchoDescentLauncher.exe.
  It downloads/installs the latest Echo Descent and starts it. Future runs auto-update.
  The game is preconfigured for the host's Tailscale address - the Join IP and port
  are already filled in, and the Hub HUD shows the tailnet address for the host.

STEP 3 - PLAY
  Host: Host Game -> start the descent from the Hub terminal.
  Friend: Join Game (IP/port prefilled) -> enter callsign -> wait for host to start.

NOTES
  - No port forwarding or UPnP is needed over Tailscale.
  - Keep Tailscale running while playing.
  - Host's tailnet address baked into this pack: $TailnetHost : $TailnetPort
"@
[System.IO.File]::WriteAllText((Join-Path $stage "START-HERE.txt"), $guide, (New-Object System.Text.UTF8Encoding($false)))

# 4) ZIP
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipName = "EchoDescent-Tailscale-Friends.zip"
$zipPath = Join-Path $OutDir $zipName
if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $true)
$size = (Get-Item $zipPath).Length
$hash = (Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()

Write-Host ""
Write-Host "Friends pack ready (PRIVATE - do not upload to GitHub):"
Write-Host ("  {0}  ({1:N1} MB)" -f $zipPath, ($size / 1MB))
Write-Host ("  sha256 {0}" -f $hash)
Write-Host ("  Embedded Tailscale host: {0}:{1}" -f $TailnetHost, $TailnetPort)
Write-Host "  Send this ZIP privately to friends (Discord/email/direct). Host must invite their email to the tailnet."
