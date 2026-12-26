# Echo Descent multi-process ENet verification.
# Launches host + client, runs the shared coop flow, then launches a late-joining client.
# Each process gets an isolated APPDATA so profile/saves/settings never touch the user's data.
# Usage: powershell -ExecutionPolicy Bypass -File tools/mp_check.ps1[ -NoLate]
param(
    [switch]$NoLate,
    [string]$GodotBin = ""
)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

function Find-Godot {
    if ($GodotBin -and (Test-Path $GodotBin)) { return $GodotBin }
    if ($env:GODOT_BIN -and (Test-Path $env:GODOT_BIN)) { return $env:GODOT_BIN }
    $candidates = @(
        (Join-Path $root 'tools\godot\godot_console.exe'),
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

$port = Get-Random -Minimum 30100 -Maximum 49000
$lateEnabled = -not $NoLate
$stamp = [Guid]::NewGuid().ToString('N').Substring(0, 8)
$tempRoot = Join-Path $env:TEMP "echo_mp_$stamp"
New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
$allProcs = @()

function Start-ProbeProcess {
    param([string]$Label, [string]$Arguments, [string]$DataDir)
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $godot
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $root
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['APPDATA'] = $DataDir
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $obj = [pscustomobject]@{ Label = $Label; Process = $proc; OutTask = $outTask; ErrTask = $errTask; DataDir = $DataDir }
    $script:allProcs += $obj
    return $obj
}

function Stop-ProbeProcess {
    param($Obj)
    try {
        if ($Obj.Process -and -not $Obj.Process.HasExited) { $Obj.Process.Kill() }
    } catch {}
}

function Read-ProbeOutput {
    param($Obj)
    $text = ''
    try { $text += $Obj.OutTask.GetAwaiter().GetResult() } catch {}
    try {
        $err = $Obj.ErrTask.GetAwaiter().GetResult()
        # Drop Godot's harmless headless dummy-renderer teardown noise.
        $lines = $err -split "`r?`n" | Where-Object {
            $_ -notmatch 'Parameter "m" is null' -and
            $_ -notmatch 'mesh_get_surface_count' -and
            $_ -notmatch 'dummy/storage/mesh_storage' -and
            $_ -notmatch 'servers/rendering/dummy'
        }
        if ($lines) { $text += "`n" + ($lines -join "`n") }
    } catch {}
    return $text
}

$hostObj = $null
$client1 = $null
$client2 = $null
$passed = $true

try {
    Write-Host "Using Godot: $godot" -ForegroundColor Cyan
    Write-Host "MP probe port: $port (late join: $lateEnabled)" -ForegroundColor Cyan

    $lateArg = if ($lateEnabled) { ' --late=1' } else { '' }
    $hostObj = Start-ProbeProcess -Label 'HOST' -DataDir (Join-Path $tempRoot 'host') -Arguments "--headless --path `"$root`" res://tests/mp_probe.tscn -- --role=host --port=$port$lateArg"
    Start-Sleep -Milliseconds 2200
    $client1 = Start-ProbeProcess -Label 'CLIENT1' -DataDir (Join-Path $tempRoot 'client1') -Arguments "--headless --path `"$root`" res://tests/mp_probe.tscn -- --role=client --port=$port --host=127.0.0.1"

    $c1Done = $client1.Process.WaitForExit(65000)
    if (-not $c1Done) {
        Write-Host 'CLIENT1 timed out.' -ForegroundColor Red
        Stop-ProbeProcess $client1
        $passed = $false
    }
    Start-Sleep -Milliseconds 300
    $c1Text = Read-ProbeOutput $client1
    Write-Host "`n----- CLIENT1 -----" -ForegroundColor DarkCyan
    Write-Host $c1Text.Trim()
    $c1Exit = if ($c1Done) { $client1.Process.ExitCode } else { -1 }
    if ($c1Exit -ne 0 -or $c1Text -notmatch 'MP CLIENT PASSED') {
        Write-Host 'CLIENT1 failed.' -ForegroundColor Red
        $passed = $false
        Stop-ProbeProcess $hostObj
    }

    if ($passed -and $lateEnabled) {
        $client2 = Start-ProbeProcess -Label 'CLIENT2' -DataDir (Join-Path $tempRoot 'client2') -Arguments "--headless --path `"$root`" res://tests/mp_probe.tscn -- --role=client --port=$port --host=127.0.0.1"
        $c2Done = $client2.Process.WaitForExit(55000)
        if (-not $c2Done) {
            Write-Host 'CLIENT2 timed out.' -ForegroundColor Red
            Stop-ProbeProcess $client2
            $passed = $false
        }
        Start-Sleep -Milliseconds 300
        $c2Text = Read-ProbeOutput $client2
        Write-Host "`n----- CLIENT2 (LATE JOIN) -----" -ForegroundColor DarkCyan
        Write-Host $c2Text.Trim()
        $c2Exit = if ($c2Done) { $client2.Process.ExitCode } else { -1 }
        if ($c2Exit -ne 0 -or $c2Text -notmatch 'MP CLIENT PASSED') {
            Write-Host 'CLIENT2 failed.' -ForegroundColor Red
            $passed = $false
        }
    }

    $hDone = $hostObj.Process.WaitForExit(45000)
    if (-not $hDone) {
        Write-Host 'HOST timed out.' -ForegroundColor Red
        Stop-ProbeProcess $hostObj
        $passed = $false
    }
    Start-Sleep -Milliseconds 300
    $hText = Read-ProbeOutput $hostObj
    Write-Host "`n----- HOST -----" -ForegroundColor DarkCyan
    Write-Host $hText.Trim()
    $hExit = if ($hDone) { $hostObj.Process.ExitCode } else { -1 }
    if ($hExit -ne 0 -or $hText -notmatch 'MP HOST PASSED') {
        Write-Host 'HOST failed.' -ForegroundColor Red
        $passed = $false
    }
}
finally {
    foreach ($p in $allProcs) { Stop-ProbeProcess $p }
    Start-Sleep -Milliseconds 250
    try { Remove-Item -Recurse -Force -Path $tempRoot -ErrorAction SilentlyContinue } catch {}
}

if ($passed) {
    Write-Host "`nMP VERIFICATION PASSED" -ForegroundColor Green
    exit 0
} else {
    Write-Host "`nMP VERIFICATION FAILED" -ForegroundColor Red
    exit 1
}
