# Echo Descent

**An 8-player 3D first-person co-op roguelite horror descent built with Godot 4.3+ and GDScript.**

You are not human. You are an **autonomous recon unit** — an obsolete, ruggedized robot under Surface Command — lowered into a derelict Cold-War research bunker. Each unit is fully self-directed in the field (played by you) but receives its instructions straight from the people who sent it in, displayed on its own optic/HUD screen. Recover Power Cells, hold the two-person console sync, and transmit as much data as possible before your chassis or signal is lost. Along the way the Mimics learn your chassis, your callsign, your chest lamp and — if the host enables the AI features — the recorded voices of your destroyed squadmates.

> **Status:** complete playable loop (Hub → procedural floors → Airlock → endless next floor), 8-player ENet networking, proximity VOIP + Walkie-Talkie radio with power/equip rules, modular enemy/trap base classes, host-only AI Director with Cloudflare Whisper transcription, LLM decisions and hybrid spliced/TTS voice generation. Fully re-art-directed as a dark derelict Cold-War bunker with Blender-generated robots/creatures/props, old-metal analog consoles, CRT/old-camera UI, first-person robot body + hand viewmodel, chest lamp, chassis customization, a first-launch Recovery Uplink intro cutscene, and borderless green typewriter message/subtitle text. Verification is headless + real multi-process ENet probes (`tools/check.ps1`).

---

## Quick Start

1. Install **Godot 4.3 or newer** (standard build; .NET not required). The project was built and verified against Godot 4.3.stable.
2. Open `project.godot` in Godot, or run from this folder:
   ```powershell
   godot --path .
   ```
   Alternatively set `GODOT_BIN` to your Godot console executable and use the bundled script (which points at the local Godot 4.3 binary on this machine if present).
   - Use `-- --no-intro` to bypass the first-launch cutscene, or delete `intro_seen` from `user://profile.cfg` to replay it.
3. **First launch — Recovery Uplink:** the robots were left sealed inside Bunker 07; Surface Command has finally reached you. A short skippable cutscene plays (black CRT → typed boot commands → vision returns as your unit stands up → typed messages from the Recovery Team), then drops you into the Surface Hub (auto-hosts on UDP 8910). Later launches go straight to the main menu, which also has a **REPLAY INTRO** button.
4. On the main menu enter a **callsign**, then choose:
   - **Host Game** — starts an ENet server on the chosen UDP port (default `8910`, max 8 players total) and drops you into the Surface Hub. Solo play is just hosting and starting the descent yourself.
   - **Join Game** — enter the host's LAN IP (or public IP/forwarded port) and join. Clients do **not** need API keys, models, TTS, or any host configuration.
5. In the **Surface Hub**, walk to a terminal and press **E**:
   - **Voiceprint Calibration** — records a clean 10 s calibration clip for your persistent `player_uuid`.
   - **Chassis & Optic Locker** — choose your robot **body/chassis** (Recon Mk I, Bulwark Mk II, Searcher Mk III), **face/optic style** (standard, split, halo, veteran) and **paint job**; Mimics copy every choice.
   - **Core Data Archive / Meta-Progression** — spend Core Data on permanent Vitality / Battery / Stamina perks for future deployments.
   - **Field Manual** — browse every enemy/trap automatically discovered from `BaseEnemy` / `BaseTrap` subclasses.
   - **Recon Deployment Lift / Descent Elevator** (Host) — deploy to Floor 1, or load one of three saved Airlock runs.
   - **Surface Command Uplink / Host Console** (Host) — configure Cloudflare Whisper / LLM / voice cloning keys locally.
6. **Floor loop:** scavenge → collect and insert **Power Cells** at the Airlock Elevator → complete the **Co-op Console Sync** (Console A + Console B by two different players within 12 s; a lone survivor gets a 4 s bypass) → all living players gather at the elevator → ride to the Airlock.
7. **Airlock:** everyone receives Core Data, the Host auto-saves the run, and players spend Research Data at the Supply Fabricator (Vending Terminal). Toggle the Ready-Check switch (`E`). When every connected survivor is ready, a 3 s countdown takes the team to the next floor. The Host can use the Override console to descend immediately. Saved runs resume from this Airlock.

---

## Controls

| Action | Binding |
|---|---|
| Move / look | `W A S D` / Mouse |
| Sprint (drains stamina, makes footstep noise) | `Shift` |
| Crouch (quieter, avoids laser beams) | `Ctrl` or `C` |
| Chest flashlight toggle (drains battery) | `F` (works from any hotbar slot; the beam comes from the caged lamp set flush into your robot's chest) |
| Interact / pick up | `E` |
| Use / attack with selected hotbar item | Left Mouse |
| Drop selected stack | `G` |
| Hotbar slots | `1` `2` `3` `4` |
| Walkie-Talkie push-to-talk (hold) | `V` — only transmits while the Walkie-Talkie is **equipped and powered ON** |
| Pause / release mouse | `Esc` (click the game window to recapture) |

### First-person view
- Looking down reveals your robot's **first-person torso, legs and flush caged chest lamp**; head/optics are hidden from your own camera but visible on teammates and the Mimic.
- Selecting a hotbar slot with an item brings up a camera-space **mechanical gripper hand** holding that item; empty slots show no hand. Using an item plays its animation (Flashlight wrist flick, Battery Pack raise/inject, Stun Baton wind-up swing, Motion Sensor press, Walkie-Talkie raise/switch, Power Cell/Keycard present). Holding `V` with the walkie equipped raises it toward your face.
- Remote operators and the Mimic wear the full third-person recon-robot model: worn hull, selected chassis, paint job, optic face, flush chest lamp and the field-recorder radio backpack with reels and whip antennas.

### Recon robots, chassis & story
- Players are **autonomous recon robots** built for a Cold-War bunker and left sealed inside for years. Surface Command has re-established an uplink and wakes you to gather Power Cells, map the facility and transmit everything you find before your chassis fails.
- Each robot keeps a **field recorder/radio backpack** (tape reels, gauges, data cartridge, whip antennas) — dead units' recorded voices remain in the host's voice pool, which is why the Mimic prefers them.
- **Chassis / Body:** `Recon Mk I` (balanced), `Bulwark Mk II` (wide heavy armor, reinforced twin-reel recorder pack), `Searcher Mk III` (tall scout frame, lightweight single-reel pack + long antenna). Choose in the Hub Locker; more bodies can be added as new model variants.
- **Face / Optics:** `standard` (single CRT lens), `split` (twin lenses), `halo` (sensor bar + ring), `veteran` (clustered optics, heavy brow).
- **Paint job:** 8 worn armor presets + custom color picker. All choices persist in `profile.cfg`, sync through the roster, apply live, and are copied by Mimics.

### Screen messages & subtitles
- Surface Command instructions, pickups/purchases notices, and Mimic/voice subtitles appear as **plain phosphor-green CRT letters with no boxes or panels** — subtle scanline/flicker on the glyphs, a dark text shadow for legibility, and a **one-by-one typewriter reveal** with a blinking cursor. Messages queue sequentially and fade after a readable hold.
- The HUD objective plate is labeled `SURFACE COMMAND // INSTRUCTION FEED` with the unit's callsign; entering a new floor/Airlock prints the next direct order to your screen.

### Recovery Uplink intro
- First normal launch: black screen → typed command lines (`SURFACE COMMAND // EMERGENCY RECOVERY UPLINK`, locating Bunker 07, chassis/recorder/chest lamp checks, optic feed offline → restoring) → CRT static and degauss as vision returns → low-angle first-person view rises as your robot stands up → typed live messages from the Recovery Team appear (no boxes) → HUD comes online in the Hub.
- Soundtrack of the boot is fully original: relay clunk, PSU hum, fan spin-up, drive seeks, tape rewind, POST beeps, CRT degauss, modem-like uplink chirp, and servo/hydraulic stand-up.
- Skip with `Space` / `Enter` / `Esc` / click. Auto-plays only on first windowed launch with an unseen profile; `--no-intro` bypasses it; `REPLAY INTRO` is in the main menu footer afterwards.

### Items
| Item | Use |
|---|---|
| Flashlight | Toggle with `F` (primary) or Left Mouse while selected; drains 0.5% flashlight battery/s. |
| Walkie-Talkie | **Left Mouse toggles power ON/OFF** while it is selected. Power state persists when you switch slots. While ON it drains 0.3% charge/s and you **hear** global radio traffic (and Mimic radio hijacks) from any slot; HUD shows `MONITORING` or `TRAFFIC · RECEIVING`. To **reply**, select the Walkie-Talkie (equip it) and hold `V`; HUD shows `READY` → `TRANSMITTING`. At 0% it dies and switches off. Battery Packs add +25% charge. |
| Battery Pack | Restores 60% flashlight battery **and +25% Walkie-Talkie charge**. Stacks up to 3. |
| Power Cell | Insert at the Airlock Elevator. Stacks up to 2. |
| Keycard | Consumed to open Supply Caches. |
| Stun Baton | Stuns the nearest enemy in a 2.4 m forward cone for 5 s (1 s cooldown). |
| Motion Sensor | Consumes one; HUD shows enemy pings within 16 m for 25 s. |
| Research Data | Auto-banked pickup (+15–35 Research Data). |
| Scrap | Auto-banked pickup (+5–12 Scrap); 5 Scrap converts to 12 Research Data at vending. |

Starting kit: Flashlight + Walkie-Talkie (initially OFF, 100% charge), two empty slots. The walkie state and charge persist through Airlock saves and restore with the run.

---

## Art & Atmosphere — Derelict Bunker

The visual direction is a **run-down, abandoned Cold-War-era underground research bunker**, not a clean sci-fi station:

- **Palette & materials:** dirty grey/blue-green concrete, wet floors, oxidized/rusted riveted steel, peeling olive-drab paint, faded hazard stripes, and moss/lichen creeping through damp corners and vents. Emissive lights are sparse, weak, failing practicals (dim amber/teal emergency lamps, dying CRT screens, a rare red beacon).
- **Darkness first:** near-black ambient light and fog with long pitch-dark stretches; the chest-mounted flashlight is the primary light source. Hero rooms are mostly silhouette with one weak pool/shaft on their landmark.
- **Layout:** a spine of tight **~2.3 m wide, ~2.8 m high corridors** built from ribbed concrete/steel with low pipes and cables, connecting compact rooms and **2–4 larger hero set-piece rooms per floor** (14–18 m wide, 5–6.5 m tall): reactor/turbine hall, flooded specimen chamber with a broken culture tank, collapsed storage bay, dead control archive, and the freight lift bay. All seeded deterministically per floor.
- **Art pack:** 44 low-poly `.glb` models generated reproducibly with Blender Python (`tools/art/`): three recon-robot chassis variants (`operator_body`, `operator_body_bulwark`, `operator_body_searcher` with flush caged chest lamps, four optic faces, recorder/radio backpacks), Listener, Lurker, Mimic tell, robot-gripper first-person viewmodels, 9 item models, old-metal analog terminals/console/cache/vending/override/racks/desk, bunker prop/trap/elevator/hub kit and hero-room landmarks. Plus 10 original procedural boot WAVs (`assets/audio/`), tileable textures, 22 SVG icons and OFL fonts. Runtime helpers live in `scripts/art/` (`ArtLibrary`, `ArtMaterials`, `ArtTheme`, `ArtAtmosphere`, `ArtAudio`) with automatic primitive fallbacks. See `ART_DIRECTION.md` for palette, lighting bible, asset inventory, previews (`assets/previews/`) and integration map. Milestone 6.5 expands this into the full sound/SFX pack and final placeholder sweep.
- **UI:** analog bunker-terminal theme using bundled OFL fonts (Chakra Petch + Share Tech Mono), 22 custom SVG icons, muted graphite/rust/moss/amber palette, subtle CRT scanline/vignette overlay and a shader-driven hallucination overlay. Harmless if the art pack is missing.

---

## Enemies & Traps

Enemies inherit `BaseEnemy` (`scripts/enemies/base_enemy.gd`); traps inherit `BaseTrap` (`scripts/traps/base_trap.gd`). New subclasses with `static func get_bestiary_entry()` are discovered automatically by the Field Manual — no UI edits required.

- **The Mimic** — copies a player's exact third-person model, suit, visor, callsign, flashlight and voice identity (voice pools of dead teammates are prioritized). It shadows and isolates prey, then speaks through proximity audio **or hijacks the Walkie-Talkie channel** with lines directed by the host's AI Director. It holds conversations to lure isolated players into traps or ambushes.
- **The Listener** — blind, fast. It homes on noise: sprint footsteps and loud microphone input (reported from each client's VAD) draw it across the floor.
- **The Lurker** — skittish. Looking straight at it or catching it in a flashlight beam makes it flee to vents and dark corners. It watches for lowered flashlights and players who turn away, then ambushes.
- **Lockdown Blast Door** — slams shut on a leaf room; the trapped player cannot use the outside override. Another player must hack the external console (2.5 s). A failsafe releases it after 18 s if nobody is outside.
- **Laser Tripwire Alarm** — crossing the beam hurts and triggers a loud alarm that attracts Listeners. Crouch under it. Resets after 6 s.
- **Hallucination Gas Vent** — distorts the victim's vision and audio for 8 s and plays phantom whispers. 12 s cooldown.

---

## Host-Only AI Director (optional, degrades gracefully)

**Rule:** 100% of external AI configuration and calls run on the Host. Clients only record local WAV clips, stream gated live snippets, and receive synced manifests/clips. Nothing breaks without keys — the Mimic still uses heuristic lures, subtitles, radio hijack business and movement directives.

Open **Host Settings** on the main menu or at the Hub Host Console. Settings are stored in `user://host_settings.cfg` on the host machine only.

| Setting | Purpose |
|---|---|
| Cloudflare Account ID / API Token | Host transcription via `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run/@cf/openai/whisper-large-v3-turbo` (segment timestamps). |
| LLM Endpoint URL / API Key / Model | OpenAI-compatible chat completions endpoint (default model `deepseek-v4.1-flash`). If the URL does not already contain `/chat/completions`, that path is appended. |
| Director enabled / Whisper enabled / LLM enabled | Independently toggle host features. |
| TTS Provider / URL / API Key / Model | `local_http` (default `http://127.0.0.1:8000`) or `openai`. Used only when audio splicing cannot cover enough of a line. |

### Contextual audio gating (anti-spam / rate-limit protection)
1. Each client resamples its microphone to 16 kHz mono and runs VAD.
2. A finished speech segment is sent to the host's Whisper queue **only if**:
   - the speaker is within an active Mimic's `mimic_hearing_range` (kept in sync with `VoiceService.voip_max_distance`, default 24 m), **or**
   - the speaker is holding radio PTT while a Mimic is actively hijacking the radio channel.
3. All other banter is saved locally under `user://voice_pool/<uuid>/pending/` and batch-uploaded when the team enters an Airlock, growing the voice pool without adding live latency or API load.
4. The host re-checks the gate before transcribing a live snippet.

### Hybrid voice engine
- **AudioSplicer** first tries to reuse a complete pooled clip or reconstructs the line word-by-word from timestamped transcript segments of the chosen voice UUID.
- If splicing covers too little of the line, **VoiceCloneProvider** asks the configured TTS service (default local F5-TTS/Chatterbox-compatible HTTP server).
- Newly generated/spliced audio becomes a permanent clip in the voice pool and is distributed to all clients in ≤ 16 KB reliable chunks.

#### Local TTS HTTP contract (`tts_provider = local_http`)
`POST <tts_url>/synthesize` with JSON:
```json
{ "text": "...", "voice_id": "<player_uuid>", "format": "wav", "reference_audio_base64": "<optional calibration.wav>" }
```
Respond with raw `audio/wav` bytes (`Content-Type: audio/wav`) **or** JSON `{ "audio_base64": "<wav bytes>" }`. Default URL is `http://127.0.0.1:8000`; point it at any local bridge that wraps F5-TTS, Chatterbox, XTTS, etc. `tts_provider = openai` posts `{model, input, voice, response_format:"wav"}` to `<tts_url>/audio/speech` with a Bearer token.

---

## Multiplayer & Networking

- **Transport:** ENet direct IP, host + up to 7 clients. `NetworkManager` depends only on a small `NetworkTransport` interface (`scripts/net/network_transport.gd`); `EnetTransport` is active and `SteamTransportStub` documents where to attach `SteamMultiplayerPeer` (App ID 480) later without touching game logic.
- **Persistent identity:** `user://profile.cfg` stores `player_uuid` (generated once), callsign, suit/visor, Core Data and meta perks. The UUID is your voice identity across lobbies and renames.
- **Ports:** default UDP `8910`. LAN works directly. For internet play the host must forward the UDP port (or use a virtual LAN such as ZeroTier/Radmin).
- **State ownership:** Host simulates and replicates enemies, traps, facility progress, world drops, vending, airlock readiness and AI. Each client simulates its own movement/camera and reports transforms, inventory/health/battery state, and noise.
- **Networking limits:** WAV transfers are chunked (`GameConfig.RPC_CHUNK_BYTES = 16384`), live voice uses 20 ms/640-byte unreliable ordered packets, all run saves and voice-pool data stay under `user://`.

### User data paths
| Path | Contents |
|---|---|
| `user://profile.cfg` | UUID, callsign, suit/visor, Core Data, meta perks. |
| `user://host_settings.cfg` | Host-only API keys / director & TTS settings. |
| `user://saves/run_slot_<1..3>.json` | Airlock run saves (seed, floor, economy, upgrades, player inventories/health/battery). |
| `user://voice_pool/<player_uuid>/manifest.json` | Clip metadata, transcripts and segment timestamps. |
| `user://voice_pool/<player_uuid>/<clip_id>.wav` | 16 kHz, 16-bit, mono clips (recorded, calibration, spliced, generated). |
| `user://voice_pool/<player_uuid>/pending/` | Locally harvested clips awaiting Airlock batch upload. |

---

## Architecture

```
project.godot                      Autoloads, InputMap, GL Compatibility renderer
scenes/*.tscn                      Minimal root+script scenes (no uid://; all content built in code)
assets/models/                     44 Blender-generated .glb models (3 robot chassis, creatures, old-metal kit, hero props, items, FP grippers)
assets/audio/                      Original procedural WAVs (boot/intro pack; expanded in Milestone 6.5)
assets/textures|icons|fonts|previews  Generated tileable textures, SVG icons, OFL fonts, dark previews + integration screenshots
scripts/art/                       ArtLibrary, ArtMaterials, ArtTheme, ArtAtmosphere, ArtAudio, bunker/CRT/hallucination shaders
scripts/core/
  game_config.gd                   Shared constants (layers, VOIP limits, chunk size)
  game_session.gd                  Lead-owned orchestrator: scene flow, run state, economy,
                                   airlock readiness, player spawning, RPC glue
scripts/autoload/
  network_manager.gd               ENet host/join, roster, profile, meta progression
  voice_service.gd                 Mic capture, VAD, 3D VOIP relay, radio, noise reporting
  voice_pool_manager.gd            Clip store, pending harvest, chunk upload/download, manifests
  ai_director.gd                   Host-only Whisper/LLM/TTS director + settings
  save_manager.gd                  JSON run slots
scripts/player/                    PlayerController (FP body, viewmodel, chest lamp, walkie power),
                                   PlayerAvatar, InventoryComponent
scripts/items/                     ItemDatabase, WorldItem, CoopConsole
scripts/level/                     Hub, FacilityGenerator (tight corridors + hero rooms), Facility, Airlock, SupplyCache
scripts/enemies/  scripts/traps/   BaseEnemy + Mimic/Listener/Lurker; BaseTrap + 3 traps
scripts/voice/                     WhisperClient, LLMClient, AudioSplicer, VoiceCloneProvider
scripts/ui/                        MainMenu, HUD, HubUI, AirlockUI, HostSettingsUI, Bestiary, FieldManual, PauseMenu, UIArt, IntroCutscene
tests/                             Headless test runner, solo/MP integration probes + domain/art helpers
tools/check.ps1  tools/mp_check.ps1  Verification pipelines (single-process + multi-process ENet)
tools/art/                         Reproducible Blender Python generators + preview renderer (no Blender binary committed)
ART_DIRECTION.md                   Art direction, lighting bible, asset inventory, integration map
ROADMAP.md                         Design spec, contracts, ownership matrix, milestone checklist
```

`assets/models/*.glb` are the only binary art assets (plus small fonts/textures/previews); `.tscn` files intentionally contain only a root node and script attachment, eliminating broken `.tscn` UIDs / `load_steps` corruption. Gameplay, level geometry, collision, UI and VFX are built in GDScript, with Blender models layered in through `ArtLibrary`/`ArtTheme` and automatic primitive fallbacks.

---

## Verification

Run the full suite from the repository root:
```powershell
powershell -ExecutionPolicy Bypass -File tools/check.ps1
```
Stages:
1. `godot --headless --path . --import --quit` — imports and parses the project.
2. `godot --headless --path . --check-only --script res://tests/check_project.gd` — standalone parse probe (`--check-only` mode does not register autoloads, so project-wide checks run in stage 3).
3. `godot --headless --path . res://tests/test_runner.tscn` — runs inside the real project tree with autoloads: loads every script, validates WAV utilities, inventory/items, AudioSplicer, deterministic facility generation/hero rooms/lighting plans, bestiary auto-discovery, the full Blender art + audio pack (`tests/test_art.gd`, 1442+ checks), save round-trips/corruption safety, autoload contracts, and domain tests.
4. `godot --headless --path . res://tests/solo_loop_probe.tscn` — real solo-host integration: opens every Hub terminal modal, descends to Floor 1, opens a Supply Cache with a Keycard, completes the solo console fallback, inserts Power Cells, departs to the Airlock, checks Core Data/autosave/vending, readies up through the 3 s countdown to Floor 2, exercises the Host override to Floor 3, returns to the menu, and reloads the saved Airlock run. The probe restores the local profile, host settings, and test save slot afterward.
5. `powershell -ExecutionPolicy Bypass -File tools/mp_check.ps1` — launches a real separate host process plus two client processes over ENet (each with isolated `APPDATA`): client join, roster/spawn/state sync, VOIP relay sanity (walkies powered on), shared descent, client-opened Supply Cache, two-peer console sync, Power Cell insertion, departure validation, Airlock Core Data/autosave, client vending purchase, Ready-Check countdown to Floor 2, client leave, late-join resync of unlocked Floor 2 progress, and cleanup.
6. `godot --headless --path . --quit-after 30` — boots the main menu and fails on script errors.

`tools/check.ps1` runs stages 1–3 plus the solo and multiplayer probes and the boot smoke; pass `-SkipMP` if you only want the single-process stages. Domain suites can be run standalone from their `tests/test_*.gd` helpers (gameplay 480+, UI/save 791+, net/walkie/chassis/radio gating, voice 452 standalone / 332 sync mock-HTTP, enemies 266+52, level 7756, art+audio 1442+).

For a shareable visual overview, open `screenshots/index.html` (captioned 1280×720 captures of the real game).

Headless environments have no audio device. Microphone/capture initialization detects headless/empty device lists and disables capture cleanly; all gameplay and tests remain functional.

---

## Design & Implementation Notes / Known Limitations

- **Voice activity + gating** relies on the host having the listed Mimics instantiated (`group "mimics"`). If no Mimic is nearby and radio is not hijacked, live speech is harvested only at the Airlock.
- **Whisper / LLM / TTS** require the host's own credentials and network access; without them, transcription is skipped, heuristic Mimic lines play with subtitles, and no audio clip may be attached to a line if there is no pooled audio or TTS. The game never blocks waiting for an external service.
- **Cloudflare Workers AI** endpoint availability/response schema is subject to Cloudflare's service; parsing supports `text` + `segments` and falls back to a single segment.
- **Steam transport** is intentionally a stub; ENet direct IP is the shipping transport for this version.
- **Walkie-Talkie power model:** the device starts OFF; Use/LMB toggles it while selected, it stays ON across slot changes, drains 0.3%/s and auto-shuts off at 0%. ON = hear radio traffic from any slot; equipped + ON + hold `V` = transmit. VoiceService enforces the same receive/transmit gating on clients, and AIDirector/Mimic radio hijack audio is skipped locally when your walkie is OFF. State/charge persist in run saves. Battery Packs restore +25% walkie charge.
- **Local UI** is built in code and styled by `scripts/art/ui_theme.gd` using bundled OFL fonts and custom SVG icons, with a built-in bunker fallback if the art pack is absent. There are no imported audio assets; voice uses microphone capture, the generated .wav voice pool and procedural tones/whispers.
- **First-person view** hides your own helmet/visors and replaces the body's right arm with the camera-space hand/item viewmodel; remote operators and the Mimic show the complete Blender character. Enemy models are rigid named parts (no skeletal rig); life comes from state-driven part rotations and emissive pulses.
- **Art pack regeneration** requires Blender 4.2 (not bundled); only the generated `.glb`/textures/icons/fonts/previews and Python generators are committed. See `ART_DIRECTION.md` §12 for commands.
- **Port forwarding / NAT traversal** is manual. For internet play use port forwarding or a virtual LAN.

---

*See `ROADMAP.md` for the full design specification, interface contracts, RPC table, and milestone history.*
