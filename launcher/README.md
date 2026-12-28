# Echo Descent Launcher / Auto-Updater

Friends only need **one small EXE**: `EchoDescentLauncher.exe`.

On every start it:

1. Fetches a tiny `manifest.json` from your HTTPS host.
2. If the game is already installed and its `build_id` matches, starts it immediately.
3. Otherwise downloads the release ZIP, verifies its SHA-256, extracts it to a staging folder, swaps it into place and starts the game.
4. If the update server is unreachable but the game is already installed, it starts the installed version.
5. No Godot installation is needed on your friends' PCs — each release bundles the portable Godot runtime as `EchoDescent.exe` with the game pack `EchoDescent.pck` (loaded automatically).

State lives in `%LOCALAPPDATA%\EchoDescent\`:

| Path | Purpose |
|---|---|
| `game\` | Installed game (`EchoDescent.exe`, `EchoDescent.pck`) |
| `state.json` | Installed version/build, hash, install time |
| `launcher.log` | Latest checks, downloads, installs, launches |
| `downloads\` | Temporary download folder (emptied after install) |

---

## 1. Build a release (ZIP + manifest)

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File tools/launcher/build_release.ps1 `
  -Version "2026.12.28.1" `
  -AssetBaseUrl "https://github.com/YOURNAME/echo-descent/releases/download/v2026.12.28.1/" `
  -Notes "HUD declutter, The Gloam, metal footsteps"
```

- `-Version` must be unique per release (date-based is easiest). **Any change to this string makes launchers update.**
- If you host the ZIP and `manifest.json` in the **same folder**, omit `-AssetBaseUrl`; the manifest uses a relative ZIP filename.
- Godot path: auto-detected from `GODOT_BIN` or the local temp Godot 4.3 console EXE; pass `-GodotConsole "C:\path\Godot_v4.3-stable_win64_console.exe"` / `-GodotRuntime "...\Godot_v4.3-stable_win64.exe"` if needed. Export templates are **not** required — the script uses `godot --export-pack "Windows Desktop"`.
- Output in `dist/release/` (ignored by git):
  - `EchoDescent-<Version>.zip` — `EchoDescent.exe` (portable Godot runtime) + `EchoDescent.pck` (~28 MB pack, ~60–75 MB zip)
  - `manifest.json` — `{ version, build_id, url, sha256, size, exe, args, notes }`

## 2. Host the files

### Option A — GitHub Releases + raw manifest (recommended, free)

1. Create a GitHub repository for the game and push it.
2. Run `build_release.ps1` with `-AssetBaseUrl "https://github.com/USER/REPO/releases/download/v<VERSION>/"`.
3. Create a GitHub Release tagged `v<VERSION>` and upload `EchoDescent-<VERSION>.zip`.
4. Put the generated `manifest.json` in the repo at `updates/manifest.json` and push (or upload it to the release as well).
5. Your manifest URL is then either:
   - `https://raw.githubusercontent.com/USER/REPO/main/updates/manifest.json` (easy to update), or
   - `https://github.com/USER/REPO/releases/download/v<VERSION>/manifest.json` (must stay at one fixed URL if you re-upload a release asset).

For the next game update: bump `-Version`, run `build_release.ps1`, upload the new ZIP to a new release, replace `updates/manifest.json`, push. Existing launchers pick it up on next start.

### Option B — Any static HTTPS host

Put the ZIP and `manifest.json` in the same folder on any static host (Cloudflare R2, S3, nginx, etc.). Build the release with no `-AssetBaseUrl` (relative URL) or with the folder URL + `/`. Use `https://your-host/path/manifest.json` as the manifest URL.

> Keep it on **HTTPS** (GitHub, Cloudflare R2, etc.). The launcher supports plain HTTP mainly for LAN/local testing.

## 3. Build the launcher EXE

```powershell
powershell -ExecutionPolicy Bypass -File tools/launcher/build_launcher.ps1 `
  -ManifestUrl "https://raw.githubusercontent.com/USER/REPO/main/updates/manifest.json"
```

Output: `launcher/EchoDescentLauncher.exe` (~25 KB, .NET Framework 4.x WinForms — already present on Windows 10/11).

Send that EXE to your friends once. Their first run downloads the full game; later runs auto-update and launch it. Rebuild the launcher only if you change the manifest URL.

The checked-in `launcher/EchoDescentLauncher.exe` is a **template with a placeholder URL** (it shows a message explaining how to configure it). Always rebuild it with your real manifest URL before sending it out.

### Quick override without rebuilding

Place a text file `launcher_config.txt` next to `EchoDescentLauncher.exe`:

```
manifest=https://your-host/manifest.json
```

Useful for testing or private groups. Command-line overrides also exist: `--manifest <url>`, `--state-dir <dir>`, `--game-dir <dir>`, `--force`, `--check`, `--no-launch`, `--silent`.

## 4. Test locally before publishing

```powershell
# Build a test release
powershell -ExecutionPolicy Bypass -File tools/launcher/build_release.ps1 -Version "2026.12.28.1"

# Serve dist/release over HTTP
python -m http.server 8765 --directory dist/release

# Build a test launcher (or use --manifest / launcher_config.txt)
powershell -ExecutionPolicy Bypass -File tools/launcher/build_launcher.ps1 -ManifestUrl "http://127.0.0.1:8765/manifest.json" -Output "dist\TestLauncher.exe"
dist\TestLauncher.exe
```

Verify `%LOCALAPPDATA%\EchoDescent\launcher.log`, `state.json`, and that `game\EchoDescent.exe` starts. To test an update, build a second release with a new `-Version`, replace `manifest.json` and the ZIP on the server, and run the launcher again.

## How updates stay safe

- Release ZIP is checked against the manifest `sha256` before extraction; mismatches are rejected.
- New files go to a staging folder, then swap atomically with the old `game` folder; on failure the old folder is restored. Close the game before updating (files are locked while it runs).
- `build_id` (`-Version`) controls update detection; installed state is stored in `state.json`.
- If the manifest server is down and a game is installed, the launcher still starts the installed version.
- Launcher updates are not self-installed; if you change the EXE/manifest URL, send the new ~25 KB launcher once.
---

## Private Tailscale friends pack (no port forwarding / UPnP)

If UPnP/CGNAT blocks direct hosting, send friends a single **private** ZIP containing the official Tailscale installer and a launcher preconfigured with your tailnet host.

1. Install Tailscale on the host PC and note its tailnet IPv4 (e.g. `tailscale ip -4`, usually `100.x.y.z`) or MagicDNS name. Invite each friend to your tailnet (Tailscale admin console ? **Users ? Invite** by email, or share the host machine). Friends install Tailscale and sign in with that invited account.
2. Create an **ignored** `friends_config.local.json` in the repo root (never committed; listed in `.gitignore`):
   ```json
   {
     "tailnet_host": "100.x.y.z",
     "tailnet_port": 8910,
     "manifest_url": "https://raw.githubusercontent.com/i-like-toast-with-peanut-butter/echo-descent/main/updates/manifest.json",
     "tailscale_version": "1.106.6"
   }
   ```
3. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/launcher/build_friends_zip.ps1
   ```
   Output (gitignored): `dist/friends/EchoDescent-Tailscale-Friends.zip` with:
   - `tailscale-setup-<version>.exe` (official installer downloaded from `pkgs.tailscale.com`, Authenticode-signed by Tailscale Inc.)
   - `EchoDescentLauncher.exe` ? built with `-TailnetHost <your tailnet host> -TailnetPort 8910` so it launches the game with `-- --tailnet-host=<host> --tailnet-port=<port>` on every start (and after every auto-update). Join IP/port are prefilled; the Hub HUD shows `TAILNET <host>:<port>` with `COPY TAILNET IP` / F9.
   - `START-HERE.txt` ? friend instructions.
4. Send that ZIP privately to your friends. The tailnet address is never written into tracked files or GitHub releases; the generic `launcher/EchoDescentLauncher.exe` in the repo stays IP-free. The friend launcher still downloads/updates the game from the public GitHub manifest, so updates keep working automatically.
5. Host clicks **Host Game** (UPnP is optional on a tailnet; if UPnP fails the HUD shows the tailnet address). Friends click **Join Game** with the prefilled host/port.

Security notes: the installer is official Tailscale; the tailnet host is private but the ZIP also carries your host address in the launcher, so share it only with your friends. Anyone you invite to the tailnet can reach the host address; remove devices/users from Tailscale when done testing.

