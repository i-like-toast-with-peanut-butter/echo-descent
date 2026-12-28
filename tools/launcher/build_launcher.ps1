<#
.SYNOPSIS
  Builds EchoDescentLauncher.exe (a tiny .NET Framework WinForms auto-updater/launcher).

.DESCRIPTION
  Compiles tools/launcher/Launcher.cs with Windows' built-in C# compiler. The manifest URL
  is embedded into the EXE. If you omit -ManifestUrl the EXE is built with a placeholder that
  tells the publisher to rebuild it (or drop a launcher_config.txt next to it).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/launcher/build_launcher.ps1 `
    -ManifestUrl "https://raw.githubusercontent.com/YOURNAME/echo-descent/main/updates/manifest.json"
#>
param(
    [string]$ManifestUrl = "",
    [string]$Output = "",
    [string]$Csc = "",
    # Optional PRIVATE Tailscale host baked into a friend-only build (never commit that EXE):
    [string]$TailnetHost = "",
    [int]$TailnetPort = 8910
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ([string]::IsNullOrWhiteSpace($Output)) {
    $Output = Join-Path $root "launcher\EchoDescentLauncher.exe"
}
$outDir = Split-Path -Parent $Output
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }

if ([string]::IsNullOrWhiteSpace($Csc)) {
    $candidates = @(
        "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
        "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { $Csc = $c; break } }
}
if ([string]::IsNullOrWhiteSpace($Csc) -or -not (Test-Path $Csc)) {
    throw "C# compiler (csc.exe from .NET Framework 4.x) was not found. Pass -Csc <path>."
}

if ([string]::IsNullOrWhiteSpace($ManifestUrl)) {
    $ManifestUrl = "REPLACE_WITH_YOUR_MANIFEST_URL"
    Write-Warning "No -ManifestUrl given: building a template launcher with a placeholder URL. Rebuild with your real manifest URL before sending it to friends (or place launcher_config.txt next to the EXE)."
}
$ManifestUrl = $ManifestUrl.Trim()

$srcPath = Join-Path $root "tools\launcher\Launcher.cs"
$source = [System.IO.File]::ReadAllText($srcPath, [System.Text.Encoding]::UTF8)
if ($source.IndexOf("__DEFAULT_MANIFEST_URL__", [System.StringComparison]::Ordinal) -lt 0) {
    throw "Launcher.cs is missing the __DEFAULT_MANIFEST_URL__ placeholder."
}
# C# regular string literal escaping
$escaped = $ManifestUrl.Replace("\", "\\").Replace('"', '\"')
$source = $source.Replace("__DEFAULT_MANIFEST_URL__", $escaped)
if ($TailnetPort -lt 1 -or $TailnetPort -gt 65535) { throw "TailnetPort must be 1..65535." }
$TailnetHost = $TailnetHost.Trim()
if (-not [string]::IsNullOrWhiteSpace($TailnetHost) -and $TailnetHost -notmatch '^[A-Za-z0-9._:-]{1,128}$') {
    throw "TailnetHost may only contain letters, digits, '.', '-', '_' and ':'."
}
if ($source.IndexOf("__DEFAULT_TAILNET_HOST__", [System.StringComparison]::Ordinal) -lt 0 -or
    $source.IndexOf("__DEFAULT_TAILNET_PORT__", [System.StringComparison]::Ordinal) -lt 0) {
    throw "Launcher.cs is missing the __DEFAULT_TAILNET_* placeholders."
}
$source = $source.Replace("__DEFAULT_TAILNET_HOST__", $TailnetHost)
$source = $source.Replace("__DEFAULT_TAILNET_PORT__", [string]$TailnetPort)

$tmpDir = Join-Path $env:TEMP ("opencode\launcher_build_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
$tmpSrc = Join-Path $tmpDir "Launcher.cs"
[System.IO.File]::WriteAllText($tmpSrc, $source, (New-Object System.Text.UTF8Encoding($false)))

$fwDir = Split-Path -Parent $Csc
$refs = @(
    "System.dll", "System.Core.dll", "System.Drawing.dll", "System.Windows.Forms.dll",
    "System.Web.Extensions.dll", "System.IO.Compression.dll", "System.IO.Compression.FileSystem.dll"
)
$argList = @("/nologo", "/target:winexe", "/optimize+", "/platform:anycpu", "/codepage:65001")
foreach ($r in $refs) {
    $refPath = Join-Path $fwDir $r
    if (-not (Test-Path $refPath)) { throw "Missing reference assembly: $refPath" }
    $argList += "/r:`"$refPath`""
}
$argList += "/out:`"$Output`""
$argList += "`"$tmpSrc`""

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Csc
$psi.Arguments = ($argList -join " ")
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
$stdout = $p.StandardOutput.ReadToEnd()
$stderr = $p.StandardError.ReadToEnd()
$p.WaitForExit()
Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
if ($p.ExitCode -ne 0 -or -not (Test-Path $Output)) {
    Write-Host $stdout
    Write-Host $stderr
    throw "Launcher build failed (csc exit $($p.ExitCode))."
}
if (-not [string]::IsNullOrWhiteSpace($stdout)) { Write-Host $stdout.Trim() }
$size = (Get-Item $Output).Length
Write-Host ("Launcher built: {0} ({1:N0} bytes)" -f $Output, $size)
Write-Host ("Embedded manifest URL: {0}" -f $ManifestUrl)
if (-not [string]::IsNullOrWhiteSpace($TailnetHost)) {
    Write-Host ("Embedded PRIVATE Tailscale host: {0}:{1} (do not commit/share this EXE publicly)" -f $TailnetHost, $TailnetPort)
} else {
    Write-Host "No Tailscale host embedded (public/generic launcher)."
}
