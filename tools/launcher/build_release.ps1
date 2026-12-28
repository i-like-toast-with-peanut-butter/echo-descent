<#
.SYNOPSIS
  Packages Echo Descent into a portable Windows release zip + update manifest.json.

.DESCRIPTION
  Uses Godot's --export-pack (no export templates needed) to build EchoDescent.pck, copies the
  Godot 4.3 runtime as EchoDescent.exe (it auto-loads EchoDescent.pck from its own folder), zips
  both into EchoDescent-<Version>.zip and writes manifest.json for EchoDescentLauncher.exe.

  Host the zip + manifest on any static HTTPS server (GitHub Releases, Cloudflare R2/S3, your
  own web server), then build the launcher with -ManifestUrl pointing at manifest.json. For
  GitHub Releases pass -AssetBaseUrl "https://github.com/USER/REPO/releases/download/TAG/".

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/launcher/build_release.ps1 `
    -Version "2026.12.28.1" `
    -AssetBaseUrl "https://github.com/YOURNAME/echo-descent/releases/download/v2026.12.28.1/" `
    -Notes "HUD declutter, Gloam, metal footsteps"
#>
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$AssetBaseUrl = "",
    [string]$Notes = "",
    [string]$OutDir = "",
    [string]$GodotConsole = "",
    [string]$GodotRuntime = "",
    [switch]$KeepStage
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ($Version -notmatch '^[A-Za-z0-9._-]+$') { throw "Version may only contain letters, digits, '.', '_' and '-'." }
if ([string]::IsNullOrWhiteSpace($OutDir)) { $OutDir = Join-Path $root "dist\release" }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$OutDir = (Resolve-Path $OutDir).Path

if ([string]::IsNullOrWhiteSpace($GodotConsole)) {
    if (-not [string]::IsNullOrWhiteSpace($env:GODOT_BIN) -and (Test-Path $env:GODOT_BIN)) {
        $GodotConsole = $env:GODOT_BIN
    } else {
        $guess = "C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe"
        if (Test-Path $guess) { $GodotConsole = $guess }
    }
}
if ([string]::IsNullOrWhiteSpace($GodotConsole) -or -not (Test-Path $GodotConsole)) {
    throw "Godot 4.3 console executable not found. Pass -GodotConsole <path> or set GODOT_BIN."
}
if ([string]::IsNullOrWhiteSpace($GodotRuntime)) {
    $sibling = Join-Path (Split-Path -Parent $GodotConsole) ((Split-Path -Leaf $GodotConsole) -replace '_console\.exe$', '.exe')
    if (Test-Path $sibling) { $GodotRuntime = $sibling }
}
if ([string]::IsNullOrWhiteSpace($GodotRuntime) -or -not (Test-Path $GodotRuntime)) {
    throw "Godot 4.3 runtime (non-console) executable not found. Pass -GodotRuntime <path>."
}
if (-not (Test-Path (Join-Path $root "export_presets.cfg"))) {
    throw "export_presets.cfg is missing from the repository root."
}

$zipName = "EchoDescent-$Version.zip"
$zipPath = Join-Path $OutDir $zipName
$manifestPath = Join-Path $OutDir "manifest.json"
$stage = Join-Path $OutDir "stage_$Version"
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

Write-Host "[1/4] Exporting game pack (Godot --export-pack Windows Desktop)..."
$log = Join-Path $stage "export.log"
& $GodotConsole --headless --path $root --export-pack "Windows Desktop" (Join-Path $stage "EchoDescent.pck") *> $log
if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $stage "EchoDescent.pck"))) {
    Get-Content $log -Tail 25 | ForEach-Object { Write-Host $_ }
    throw "Godot pack export failed (exit $LASTEXITCODE)."
}
Remove-Item $log -ErrorAction SilentlyContinue
$pckSize = (Get-Item (Join-Path $stage "EchoDescent.pck")).Length
Write-Host ("       EchoDescent.pck = {0:N1} MB" -f ($pckSize / 1MB))

Write-Host "[2/4] Copying portable Godot runtime as EchoDescent.exe..."
Copy-Item $GodotRuntime (Join-Path $stage "EchoDescent.exe") -Force

Write-Host "[3/4] Creating $zipName ..."
if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
if (-not (Test-Path $zipPath)) { throw "Zip creation failed." }
$zipSize = (Get-Item $zipPath).Length
$hash = (Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host ("       {0} = {1:N1} MB  sha256={2}" -f $zipName, ($zipSize / 1MB), $hash)

Write-Host "[4/4] Writing manifest.json ..."
$url = $zipName
if (-not [string]::IsNullOrWhiteSpace($AssetBaseUrl)) { $url = $AssetBaseUrl.TrimEnd('/') + '/' + $zipName }
$manifest = [ordered]@{
    version  = $Version
    build_id = $Version
    url      = $url
    sha256   = $hash
    size     = [int64]$zipSize
    exe      = "EchoDescent.exe"
    args     = @()
    notes    = $Notes
}
$json = $manifest | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($manifestPath, $json, (New-Object System.Text.UTF8Encoding($false)))

if (-not $KeepStage) { Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue }

Write-Host ""
Write-Host "Release ready:"
Write-Host ("  ZIP:      {0}" -f $zipPath)
Write-Host ("  Manifest: {0}" -f $manifestPath)
Write-Host ("  Manifest URL value: {0}" -f $url)
Write-Host ""
Write-Host "Next steps:"
Write-Host "  1. Upload the ZIP (and manifest.json) to your HTTPS host / GitHub Releases."
Write-Host "  2. Build the launcher with your hosted manifest.json URL:"
Write-Host ("     powershell -ExecutionPolicy Bypass -File tools/launcher/build_launcher.ps1 -ManifestUrl `"https://YOUR-HOST/manifest.json`"")
Write-Host "  3. Send launcher\EchoDescentLauncher.exe to your friends once."
