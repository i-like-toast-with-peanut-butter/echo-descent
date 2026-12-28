# Echo Descent verification pipeline.
# Usage: powershell -ExecutionPolicy Bypass -File tools/check.ps1 [-SkipMP]
# Set GODOT_BIN to override the Godot 4.3+ console executable.
param(
    [switch]$SkipMP
)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

function Find-Godot {
    if ($env:GODOT_BIN -and (Test-Path $env:GODOT_BIN)) { return $env:GODOT_BIN }
    $candidates = @(
        (Join-Path $root 'tools\godot\godot_console.exe'),
        (Join-Path $root 'tools\godot\Godot_v4.3-stable_win64_console.exe'),
        'C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe'
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    foreach ($name in @('godot', 'godot4', 'godot.exe')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    return $null
}

$godot = Find-Godot
if (-not $godot) {
    Write-Host 'ERROR: Godot 4.3+ executable not found. Set GODOT_BIN.' -ForegroundColor Red
    exit 2
}

Push-Location $root
$failed = $false
$errorPattern = 'SCRIPT ERROR|Parse Error|ERROR: Failed to load script|ERROR: Failed to instantiate|Failed to load script'
try {
    Write-Host "Using Godot: $godot" -ForegroundColor Cyan
    & $godot --version

    Write-Host "`n[1/5] Import / project parse" -ForegroundColor Cyan
    $importOut = & $godot --headless --path $root --import --quit 2>&1 | Out-String
    Write-Host $importOut.Trim()
    if ($LASTEXITCODE -ne 0) { Write-Host 'Import stage failed.' -ForegroundColor Red; $failed = $true }

    Write-Host "`n[2/5] Standalone --check-only probe" -ForegroundColor Cyan
    $checkOut = & $godot --headless --path $root --check-only --script res://tests/check_project.gd 2>&1 | Out-String
    Write-Host $checkOut.Trim()
    if ($LASTEXITCODE -ne 0) { Write-Host '--check-only stage failed.' -ForegroundColor Red; $failed = $true }

    Write-Host "`n[3/5] Test runner (autoloads + logic suites)" -ForegroundColor Cyan
    $testOut = & $godot --headless --path $root res://tests/test_runner.tscn 2>&1 | Out-String
    Write-Host $testOut.Trim()
    if ($LASTEXITCODE -ne 0 -or $testOut -notmatch 'ALL TESTS PASSED') { Write-Host 'Test runner failed.' -ForegroundColor Red; $failed = $true }

    Write-Host "`n[3b/6] AI call log diagnostics (tests/test_ai_log.tscn)" -ForegroundColor Cyan
    $aiLogOut = & $godot --headless --path $root res://tests/test_ai_log.tscn 2>&1 | Out-String
    Write-Host $aiLogOut.Trim()
    if ($LASTEXITCODE -ne 0 -or $aiLogOut -notmatch 'AI LOG TESTS PASSED') { Write-Host 'AI log diagnostics test failed.' -ForegroundColor Red; $failed = $true }

    Write-Host "`n[4/5] Solo integration probe (Hub -> Facility -> Airlock -> save/load)" -ForegroundColor Cyan
    $probeOut = & $godot --headless --path $root res://tests/solo_loop_probe.tscn 2>&1 | Out-String
    Write-Host $probeOut.Trim()
    if ($LASTEXITCODE -ne 0 -or $probeOut -notmatch 'SOLO PROBE PASSED') { Write-Host 'Solo integration probe failed.' -ForegroundColor Red; $failed = $true }

    Write-Host "`n[5/5] Headless boot smoke (main menu)" -ForegroundColor Cyan
    $bootOut = & $godot --headless --path $root --quit-after 30 2>&1 | Out-String
    Write-Host $bootOut.Trim()
    if ($LASTEXITCODE -ne 0 -or $bootOut -match $errorPattern) { Write-Host 'Boot smoke failed.' -ForegroundColor Red; $failed = $true }

    if (-not $SkipMP) {
        Write-Host "`n[+MP] Multi-process ENet integration probe" -ForegroundColor Cyan
        $mpScript = Join-Path $root 'tools\mp_check.ps1'
        $mpOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $mpScript 2>&1 | Out-String
        Write-Host $mpOut.Trim()
        if ($LASTEXITCODE -ne 0 -or $mpOut -notmatch 'MP VERIFICATION PASSED') { Write-Host 'Multi-process probe failed.' -ForegroundColor Red; $failed = $true }
    } else {
        Write-Host "`n[+MP] Multi-process ENet integration probe skipped (-SkipMP)" -ForegroundColor Yellow
    }
}
finally {
    Pop-Location
}
if ($failed) {
    Write-Host "`nVERIFICATION FAILED" -ForegroundColor Red
    exit 1
}
Write-Host "`nVERIFICATION PASSED" -ForegroundColor Green
exit 0
