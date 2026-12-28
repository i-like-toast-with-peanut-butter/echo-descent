# Echo Descent â€” Architectural Roadmap & Single Source of Truth

> **Project:** Echo Descent â€” an 8-player 3D first-person co-op roguelite horror game.
> **Engine:** Godot 4.3+ (GDScript, Forward+ not required; project uses Compatibility renderer for broad hardware support).
> **Root:** `res://` = this repository. All runtime-generated data lives under `user://`.
> **Baseline binary for verification:** Godot 4.3.stable (path noted in `tools/check.ps1`; override with `GODOT_BIN`).

This roadmap is the contract between the Lead Orchestrator, six parallel subagents, and the verification pipeline. If code and this document disagree, fix the code (or explicitly change this document in the same commit). Every subagent must read its ownership and interface sections before writing code.

---

## 1. Game Design Specification (authoritative summary)

### 1.1 Core loop
1. **Surface Command Staging Hub** (safe, outside runs)
   - Mic Calibration Terminal: records a clean 10 s `calibration.wav` (16 kHz, 16-bit, mono) for the local `player_uuid` and syncs voice manifests.
   - Suit & Visor Locker: edits suit color and visor style (`standard`, `split`, `halo`, `veteran`), saved in profile. Mimics copy these exactly.
   - Meta-Progression Terminal: spends permanent **Core Data** on persistent starting perks (Vitality, Battery, Stamina; 3 levels each).
   - Field Manual (Bestiary): auto-discovers lore + survival tips from every `BaseEnemy` / `BaseTrap` subclass in the project.
   - Descent Elevator: starts Floor 1 or loads a saved Airlock run from one of three slots.
2. **Endless Procedural Descent**
   - Each floor is a deterministic, seed-based facility (room count, hazard density, and AI aggression rise with depth).
   - Scavenge loot, collect/insert **Power Cells**, and solve the two-person **Co-op Console Sync** (solo fallback exists) to unlock the Airlock Elevator.
3. **Airlock Intermission & Savepoint**
   - Sealed room; doors stay locked until every surviving connected player triggers Ready-Check **or** the Host uses Override.
   - Vending Terminal spends **Research Data** on run-wide upgrades. Scrap converts to Research Data.
   - Host auto-saves `user://saves/run_slot_<1..3>.json` at the Airlock with seed, floor depth, inventories, upgrades, economy, and player states. A saved run resumes from the Airlock.
   - On reaching the Airlock from a floor, every client receives Core Data (`20 + 10 * floor`).

### 1.2 Controls (InputMap, owned by Lead)
| Action | Default binding | Notes |
|---|---|---|
| Move | `W A S D` | `move_forward/back/left/right` |
| Look | Mouse | Captured while playing |
| Sprint | `Shift` | Drains stamina; emits sprint footstep noise |
| Crouch | `Ctrl` or `C` | Lowers camera/collider, avoids laser beams |
| Flashlight | `F` | Toggles light, drains battery |
| Interact / pickup | `E` | Raycast within 2.8 m |
| Use / attack | Left Mouse | Uses selected hotbar slot |
| Drop | `G` | Drops selected stack as a networked `WorldItem` |
| Hotbar 1â€“4 | `1 2 3 4` | `slot_1` â€¦ `slot_4` |
| Radio PTT | `V` (hold) | Requires Walkie-Talkie; sends global radio |
| Pause / UI release | `Esc` | Pause menu / close top UI |

### 1.3 Inventory, items, world items
- 4-slot hotbar (`InventoryComponent`), starting kit: `walkie_talkie` only + three empty slots (the handheld flashlight item was removed in Expansion M1).
- Item IDs (8): `walkie_talkie`, `battery_pack`, `power_cell`, `keycard`, `stun_baton`, `motion_sensor`, `research_data`, `scrap`.
- Stackables: `battery_pack` (max 3), `power_cell` (max 2); `research_data`/`scrap` are auto-banked currency pickups and never occupy a slot.
- Item uses:
  - `walkie_talkie`: starts **OFF**, 100% charge. Use/LMB while selected toggles power. Power persists across slots/pickups. While ON it drains 0.3%/s (auto-off at 0%), and the player **hears** radio traffic/hijacks from any slot. Transmitting requires the Walkie-Talkie to be the active/selected slot, powered ON, and holding `V` (PTT). Battery Pack adds +25% charge. Walkie on/off + charge persist in run saves.
  - `battery_pack`: restores 60% chest-lamp battery **and +25% walkie-talkie charge**, consumes one (refused only if both are full; walkie ON/OFF state is unchanged). Stacks up to 3.
  - Chest lamp: flush caged lens is the sole personal light, toggled by `F` from any hotbar slot. Drains 0.5% battery/s. Base range 14 m, 22? spot, 4.1 energy; additive soft cone (`ArtFx`), damped/swayed aim, pitch clamp -35?..+42?.
  - Local first-person view shows the suited body (torso/pelvis/legs/left arm, chest lamp; helmet/visors hidden) and a camera-space right-hand + held-item viewmodel for non-empty selected slots, with per-item hold poses and use animations (walkie, battery pack, stun baton, motion sensor, power cell, keycard). Mimic/remote players show the complete third-person operator model with chassis/paint/visor/chest lamp/cone/recorder pack.
  - `stun_baton`: stuns nearest enemy in a 2.4 m forward cone for 5 s; 1.4 s swing recovery and 8 s per-enemy stun lockout. Interrupts Listener feeding. Weapon is not consumed.
  - `motion_sensor`: consumes one; HUD shows enemy pings within 16 m for 25 s.
  - `keycard`: consumed to open a `SupplyCache` (guaranteed loot).
  - `power_cell`: consumed at the elevator to power it. Stacks up to 2.
  - `research_data` pickup adds 15-35 Research Data; `scrap` pickup adds 5-12 Scrap.
- World items rest flat on the floor (fixed rest pose, no bob/spin/halo/glow/light, low collider, ground settle raycast) and have **no floating label**; HUD prompt `(E) Pick up ...` appears when looked at. Floating world tags exist only on Hub/Airlock consoles plus environmental wall signage.

### 1.4 Roster & roles (all balance values live in owning scripts)
- **Mimic** (`MimicEnemy`): copies a roster player's exact 3D avatar, chassis, paint, visor, recorder pack, chest lamp/cone, callsign data and voice UUID (dead players' voice pools preferred). Speaks via 3D proximity or hijacks the radio. Receives directives from `AIDirector`. `mimic_hearing_range` follows `VoiceService.voip_max_distance` (24 m). Claw 40 dmg / 2.1 s cooldown / 0.55 s wind-up. Isolated-target execution: lethal 9999 when committed from stalk/ambush and target isolated >9.5 m at wind-up start and resolution; nearby teammate or damage/stun during wind-up reduces to normal 40 and disarms execution. Chest-lamp parity mirrors copied living target's lamp on/off/range (dead/0 battery -> off); lamp-lit visible targets within 13 m get `LAMP_ALERT_BONUS=12` prey score.
- **Listener** (`ListenerEnemy`, art = original non-humanoid eyeless **Tympanum**): blind, strictly noise-only (no sight/lamp detection). Hears noise events (`apply_noise`) from sprint footsteps and loud microphones; lose-target 6 s, search 4 s following floor paths. Lethal strike 9999 (nominal 40), 1.8 s cooldown, first-contact wind-up 0.85 s, follow-up 0.55 s. On landed lethal hit calls `target.begin_dismembered_from_host("Listener", 8.0)` and enters `STATE_FEEDING = 8` for 8 s (anchored, ignores noise/targets/attacks, deterministic tearing pose; `"listener_feed"`/`"listener_feed_end"` events). Stun Baton or damage cancels feeding and it never resumes, then it returns to patrol/search.
- **Watcher** (`WatcherEnemy`, art = old eyed `enemy_watcher.glb`): sighted stalker drawn to chest lamp. Health 90, speed 4.0 (chase >=4.9), claw **52 dmg** / 2.2 s cooldown / 0.6 s wind-up / 1.9 m range, stun 5 s, spawn grace 7 s, ignores `apply_noise`. Sight scan 0.13 s, FOV +/-37.5?, LOS ray world layer from head 1.7 m; detect range 8.5 m (crouch+dark 4.8 m), +8.5 m when target chest lamp active (17 m), lamp seen outside FOV up to 11.5 m, proximity 2.4 m; loses target 3.8 s, search 4 s.
- **Lurker** (`LurkerEnemy`): skittish ambush crawler. Flees/hides when directly observed (gaze cone 32?/16 m) or caught by the chest-lamp beam (28?); hidden emerge radius 5.5 m. Hidden-emerge ambush is lethal 9999 (0.8 s wind-up, aborts to FLEE if target gazes/beam catches/out of reach/damaged); revealed claw 35 dmg / 2.1 s cooldown / 0.65 s wind-up. Watches for lowered lamps / turning away.
- **Gloam** (`GloamEnemy`, art = original gaunt near-black `enemy_gloam.glb`, 15,610 tris): slow darkness-dwelling stalker. Health 80; wander 1.0 m/s, stalk 2.35 m/s; claw **55 dmg** / 2.4 s cooldown / 0.65 s wind-up / 1.9 m range; stun 5 s; spawn grace 7 s. Perceives living players by LOS/proximity within 8.5 m, noise (`apply_noise`) within 14 m, or chest-lamp beam within 11 m (cos>=0.92 cone + LOS). Wanders to random floor points via floor paths (1.5-3.5 s pauses); once a target is chosen it relentlessly stalks/follows via floor paths even without LOS (repath ~0.4 s; gives up only if no progress for 28 s or target dies), then attacks and returns to wander. **Darkness blend:** always a solid rendered/collidable mesh (never invisible); per-instance materials stay authored near-black with `E_Gloam` eyes at 0.04 emission when unlit. Host checks chest-lamp illumination every 0.1 s and replicates `FLAG_GLOAM_LIT = 32`; while lit all peers damp lit albedo x2.9, roughness x0.82 and `E_Gloam` emission to 2.8 so hide/rags/claws/eyes resolve, then fade back to dark.
- **Enemy roster per floor:** 5 kinds guaranteed (Mimic/Listener/Lurker/Watcher/Gloam); total `clampi(5 + floor_num / 2, 5, 10)` (5/6/7/8/9/10 by floor; at cap 10 = exactly 2 of each); extras deterministic 5-kind rotation; spawns at BFS distance >=2 from start and never in blast-door rooms. Spawn grace 7 s.
- **Floating tags:** none over enemies/players/Mimic/traps; Hub and Airlock keep their console/mainframe/sign tags. HUD prompts, bestiary and notifications remain.
- **Lockdown Blast Door** (`LockdownBlastDoorTrap`): seals a leaf room's only doorway; outside override console (2.5 s hack / E) reopens it; inside override rejected; failsafe auto-release after 18 s if no other living player is outside; 8 s retrigger cooldown.
- **Laser Tripwire** (`LaserTripwireTrap`): crossing the beam triggers an alarm noise (attracts Listeners), deals `45 + 5*floor` damage (50 on Floor 1, cap 85), resets after 7 s cooldown. Crouching passes under.
- **Hallucination Gas Vent** (`HallucinationVentTrap`): triggers in radius 2 m, applies 8 s of visual/audio distortion plus phantom whispers on that player, 12 s cooldown. Traps animate: blast-door bolts/slab bounce, tripwire rotor sweep/kick/sag/re-arm, vent louvers open/rattle/close.

### 1.5 Multiplayer / audio / AI rules (hard requirements)
- 8 players max: host + 7 clients over ENet direct IP. Transport is isolated behind `NetworkTransport` so `SteamMultiplayerPeer` (App ID 480) can be swapped in later.
- Persistent `player_uuid` generated once in `user://profile.cfg`.
- Proximity VOIP: 3D audio, 16 kHz mono 16-bit PCM, 20 ms packets, distance shared with `mimic_hearing_range` via `VoiceService.voip_max_distance`.
- Radio: global channel, static/noise polish, PTT requires a carried Walkie-Talkie.
- **Host-only AI:** clients never load API keys, models, transcription, LLM, or TTS code paths. Only the host stores keys in `user://host_settings.cfg`, transcribes with Cloudflare Workers AI Whisper, reasons with an OpenAI-compatible LLM, splices cached audio, and optionally calls a pluggable TTS clone provider.
- **Contextual audio gating:** a live speech segment reaches the host transcription queue only if VAD passes **and** (a) the speaker is within an active Mimic's `mimic_hearing_range`, **or** (b) the speaker is transmitting on radio while a Mimic is hijacking radio. Everything else is stored locally as pending harvest clips and uploaded/transcribed in a batch at the Airlock.
- **Chunked transfers:** every `.wav`/manifest binary payload is sent in `PackedByteArray` chunks â‰¤ 16 KB over reliable RPCs.
- **Headless:** all audio/device code fails gracefully when `AudioServer.get_device_list()` is empty or no capture effect exists.

---

## 2. Technical Guardrails (strict)

1. **No subagent edits `project.godot`.** Only the Lead updates autoloads/InputMap/renderer settings.
2. **No file collisions.** Subagents only edit files listed as theirs in Â§4. Never edit another owner's `.gd`/`.tscn`. Cross-system signals are wired by the Lead in `GameSession.gd` and scripts owned by the Lead.
3. **Minimal `.tscn` files** (Lead-owned): `format=3`, `load_steps=2`, one root node + script. No `uid://`, no imported resources, no external meshes/audio. Everything else (meshes, materials, lights, collision shapes, `Area3D`, `AudioStreamPlayer3D`, `RayCast3D`, UI) is built in GDScript.
4. **Art assets are optional imported resources under `assets/`** (Blender-generated low-poly `.glb` models, SVG icons, OFL fonts, generated textures) loaded at runtime through `scripts/art/asset_library.gd`. `.tscn` files stay minimal; scripts must fall back gracefully to procedural primitives if an asset is missing. No Blender binaries, caches, or other large/generated editor artifacts go in the repo; committed generation scripts live under `tools/art/`. All foundational gameplay/level/UI systems remain fully functional without the art pack.
5. **WAV format:** PCM 16-bit, 16 kHz, mono. Use `WavUtils.encode_wav_16k_mono`, `decode_wav`, `write_wav_file`, `read_wav_file`.
6. **RPC payload cap:** data RPCs â‰¤ 16,384 bytes; chunk large payloads. No arrays of clips in one RPC. Voice chunks are 640-byte payloads (unreliable_ordered); control/UI/manifest/transfers are reliable.
7. **Host authority:** game state mutations that change run economy, facility progress, airlock flow, enemy/trap state, or drops happen on the host (`multiplayer.is_server()`), then replicate. Input-driven local player state (transform, use of own items) is owner-authoritative and reported to the host.
8. **Parsing:** avoid Godot >4.3 APIs. Do not rely on static typing of autoload singletons before `project.godot` registers them. Guard tree lookups with `has_node` / `is_instance_valid`.
9. **Headless safety:** check `DisplayServer.get_name() == "headless"` or empty device list before creating microphones/capture. Do not call `get_stream_playback()` before playback exists. Never crash in `_ready` when audio hardware is absent.
10. **Verification commands** (run from repo root; `tools/check.ps1` locates Godot 4.3 via `GODOT_BIN`):
    - `godot --headless --path . --import --quit` (import + project autoload/scene parse)
    - `godot --headless --path . --check-only --script res://tests/check_project.gd` (standalone parse probe; note: Godot's standalone script mode does not register autoloads, so project-wide script loading is validated by the test runner)
    - `godot --headless --path . res://tests/test_runner.tscn` (runs inside the project tree with autoloads: loads every script, logic suites, contract checks)
    - `godot --headless --path . res://tests/solo_loop_probe.tscn` (real solo host integration: Hub terminals → Facility console/cache/elevator → Airlock autosave/vending/ready → floor 2 → host override floor 3 → return menu → load saved run; restores profile/settings/test slot)
    - `powershell -ExecutionPolicy Bypass -File tools/mp_check.ps1` (two-process ENet integration: host + client Hub → shared descent → co-op consoles/cells/cache → Airlock purchases/ready → Floor 2 → client leave → late-join client with synced progress; isolated APPDATA per process)
    - `godot --headless --path . --quit-after 30` (boot smoke of the main menu)
    - `powershell -ExecutionPolicy Bypass -File tools/check.ps1` runs the single-process stages plus the multi-process ENet probe (use `-SkipMP` to omit the latter), with the bundled Godot 4.3 binary; fails on script errors.
11. **Commits:** at every milestone end the Lead marks the milestone checkboxes, runs verification, and commits `git add -A && git commit -m "Milestone X: <Summary>"`.

---

## 3. Project Layout, Autoloads, Scenes, Layers

### 3.1 Directory layout
```
project.godot                     (Lead)
default_bus_layout.tres           (Lead) Master limiter -> Music/Ambience/SFX/UI, Voice -> VOIP/Radio buses
icon.svg                          (Lead)
ROADMAP.md  README.md  .gitignore
scenes/
  main_menu.tscn hub.tscn facility.tscn airlock.tscn player.tscn   (Lead)
scripts/
  core/game_config.gd game_session.gd                              (Lead)
  autoload/network_manager.gd voice_service.gd                     (Net)
  autoload/voice_pool_manager.gd ai_director.gd                    (VoiceAI)
  autoload/save_manager.gd                                         (UI)
  net/network_transport.gd enet_transport.gd steam_transport_stub.gd (Net)
  util/wav_utils.gd                                                (Net)
  player/player_controller.gd player_avatar.gd inventory_component.gd (Gameplay)
  items/item_database.gd world_item.gd coop_console.gd             (Gameplay)
  level/hub.gd hub_terminal.gd facility.gd facility_generator.gd airlock.gd supply_cache.gd (Level)
  enemies/base_enemy.gd mimic_enemy.gd listener_enemy.gd lurker_enemy.gd (Enemies)
  traps/base_trap.gd lockdown_blast_door.gd laser_tripwire.gd hallucination_vent.gd (Enemies)
  voice/whisper_client.gd llm_client.gd audio_splicer.gd voice_clone_provider.gd (VoiceAI)
  ui/main_menu.gd hud.gd hub_ui.gd airlock_ui.gd host_settings_ui.gd field_manual.gd bestiary.gd pause_menu.gd (UI)
tests/
  check_project.gd test_runner.gd test_runner.tscn solo_loop_probe.gd solo_loop_probe.tscn mp_probe.gd mp_probe.tscn (Lead)
  test_net.gd test_gameplay.gd test_level.gd test_enemies.gd test_voice.gd test_ui_save.gd test_art.gd (respective owners)
tools/check.ps1                                                   (Lead)
```

### 3.2 Autoloads (order matters)
| # | Name | Script | Owner | Purpose |
|---|---|---|---|---|
| 1 | `NetworkManager` | `res://scripts/autoload/network_manager.gd` | Net | ENet host/join, roster, profile, transport abstraction |
| 2 | `VoiceService` | `res://scripts/autoload/voice_service.gd` | Net | Mic capture, VAD, proximity/radio VOIP, noise events, audio gating |
| 3 | `VoicePool` | `res://scripts/autoload/voice_pool_manager.gd` | VoiceAI | Persistent voice clips/manifests, pending harvest, chunk RPC sync |
| 4 | `AIDirector` | `res://scripts/autoload/ai_director.gd` | VoiceAI | Host-only Whisper/LLM/TTS/splice director + host settings store |
| 5 | `SaveManager` | `res://scripts/autoload/save_manager.gd` | UI | JSON run slots 1â€“3 |
| 6 | `GameSession` | `res://scripts/core/game_session.gd` | Lead | Scene flow, run state, economy, player spawning, airlock flow, UI/glue |

### 3.3 Minimal scenes (node trees)
All scenes are tiny; scripts build children in `_ready()`.
```
main_menu.tscn : Control "MainMenu"  [script main_menu.gd; full-rect anchors]
hub.tscn       : Node3D  "Hub"       [script hub.gd]
facility.tscn  : Node3D  "Facility"  [script facility.gd]
airlock.tscn   : Node3D  "Airlock"   [script airlock.gd]
player.tscn    : CharacterBody3D "Player" [script player_controller.gd]
```
Runtime layout inside playable scenes (created by Lead in `GameSession.register_scene`):
```
<SceneRoot>/
  Players/Player_<peer_id>      (instances of player.tscn)
  WorldItems/                   (extra dropped items, created by Lead on demand)
```
`register_scene(scene_root, spawn_points: Array[Transform3D])` must be called by `hub.gd`, `facility.gd`, `airlock.gd` at the end of `_ready()`.

### 3.4 Collision layers / masks (`GameConfig`)
| Layer | Value | Used by |
|---|---|---|
| world | 1 (bit 0) | walls, floors, ceilings, props |
| interact | 2 (bit 1) | Area3D pickups, terminals, consoles, elevator panels, caches, override panels |
| player | 4 (bit 2) | local player `CharacterBody3D` |
| enemy | 8 (bit 3) | enemy `CharacterBody3D` |
| door | 16 (bit 4) | lockdown blast door blocker, unlocked elevator/door blockers |
- Local player body: layer 4, mask 1|16 (world + doors). Remote player proxies: layer 0, mask 0, `collision_layer = 0`, no physics movement.
- Player interact `RayCast3D`: mask 1|2, `collide_with_areas = true`, distance 2.8 m. First hit must be on layer 2; resolve interactable via `collider.has_method("interact")` or climb up to 2 parents.
- Enemies: layer 8, mask 1 (steer around world; attack by distance). Traps/doors add layer 16 blockers.
- Interactables: Area3D layer 2, mask 0, `monitoring = false`, `monitorable = true`, `input_ray_pickable = false`, `add_to_group("interactables")`.

### 3.5 Groups
`players` (all player nodes), `local_player` (only local), `enemies`, `mimics`, `traps`, `interactables`, `facility_map` (facility root), `hud` (HUD node), `hub_ui`, `airlock_ui`, `director_speech` (optional).

### 3.6 Shared constants (`scripts/core/game_config.gd`, Lead)
```gdscript
class_name GameConfig
const GAME_NAME := "Echo Descent"
const VERSION := "1.0.0"
const MAX_PLAYERS := 8
const DEFAULT_PORT := 8910
const VOIP_SAMPLE_RATE := 16000
const VOIP_FRAME_SAMPLES := 320          # 20 ms @ 16 kHz
const RPC_CHUNK_BYTES := 16384
const VOIP_MAX_DISTANCE := 24.0
const MIMIC_HEARING_RANGE := 24.0
const SAVE_SLOTS: Array[int] = [1, 2, 3]
const COLLISION_WORLD := 1
const COLLISION_INTERACT := 2
const COLLISION_PLAYER := 4
const COLLISION_ENEMY := 8
const COLLISION_DOOR := 16
const LAYER_MASK_WORLD := 1
const LAYER_MASK_INTERACT := 2
const LAYER_MASK_PLAYER := 4
const LAYER_MASK_ENEMY := 8
const LAYER_MASK_DOOR := 16
```
Layer values are the bit weights used directly in `collision_layer`/`collision_mask` (e.g. player layer = 4, mask = 1|16 = 17).

---

## 4. File Ownership Matrix (strict, collision-free)

| Owner | Files (only these may be edited by that owner) |
|---|---|
| **Lead / Orchestrator** | `project.godot`, `icon.svg`, `.gitignore`, `ROADMAP.md`, `README.md`, `scenes/*.tscn`, `scripts/core/game_config.gd`, `scripts/core/game_session.gd`, `tests/check_project.gd`, `tests/test_runner.gd`, `tests/test_runner.tscn`, `tests/solo_loop_probe.gd`, `tests/solo_loop_probe.tscn`, `tests/mp_probe.gd`, `tests/mp_probe.tscn`, `tools/check.ps1`, `tools/mp_check.ps1` |
| **NetworkAndVOIPAgent** | `scripts/autoload/network_manager.gd`, `scripts/autoload/voice_service.gd`, `scripts/net/network_transport.gd`, `scripts/net/enet_transport.gd`, `scripts/net/steam_transport_stub.gd`, `scripts/util/wav_utils.gd`, `tests/test_net.gd` |
| **GameplayAndInventoryAgent** | `scripts/player/player_controller.gd`, `scripts/player/player_avatar.gd`, `scripts/player/inventory_component.gd`, `scripts/items/item_database.gd`, `scripts/items/world_item.gd`, `scripts/items/coop_console.gd`, `tests/test_gameplay.gd` |
| **LevelAndHubAgent** | `scripts/level/hub.gd`, `scripts/level/hub_terminal.gd`, `scripts/level/facility.gd`, `scripts/level/facility_generator.gd`, `scripts/level/airlock.gd`, `scripts/level/supply_cache.gd`, `tests/test_level.gd` |
| **EnemiesAndTrapsAgent** | `scripts/enemies/base_enemy.gd`, `mimic_enemy.gd`, `listener_enemy.gd`, `lurker_enemy.gd`, `scripts/traps/base_trap.gd`, `lockdown_blast_door.gd`, `laser_tripwire.gd`, `hallucination_vent.gd`, `tests/test_enemies.gd` |
| **VoicePoolAndDirectorAgent** | `scripts/autoload/voice_pool_manager.gd`, `scripts/autoload/ai_director.gd`, `scripts/voice/whisper_client.gd`, `llm_client.gd`, `audio_splicer.gd`, `voice_clone_provider.gd`, `tests/test_voice.gd` |
| **ArtAndAssetsAgent** | `assets/**`, `scripts/art/**`, `tools/art/**`, `ART_DIRECTION.md`, `tests/test_art.gd` (first phase); visual-polish edits inside existing domain files only during a Lead-coordinated art milestone with explicit handoff |
| **UIAndSaveSystemAgent** | `scripts/autoload/save_manager.gd`, `scripts/ui/main_menu.gd`, `hud.gd`, `hub_ui.gd`, `airlock_ui.gd`, `host_settings_ui.gd`, `field_manual.gd`, `bestiary.gd`, `pause_menu.gd`, `tests/test_ui_save.gd` |

Subagents may create no other files. Temporary scratch scripts go under the OS temp dir, never the repo.

---

## 5. Cross-System Interface Contracts

These signatures are binding. Extra helpers are welcome; do not rename/remove these.

### 5.1 `NetworkManager` (autoload, Net)
```gdscript
signal host_started
signal host_failed(reason: String)
signal join_succeeded
signal join_failed(reason: String)
signal connection_closed
signal roster_updated(roster: Dictionary)
signal profile_updated(profile: Dictionary)
signal player_registered(peer_id: int)

var profile: Dictionary            # {uuid, name, suit_color: Color, visor: String, core_data: int, meta_upgrades: Dictionary}
func host_game(port: int = GameConfig.DEFAULT_PORT, max_clients: int = 7) -> bool
func join_game(ip: String, port: int = GameConfig.DEFAULT_PORT) -> bool
func leave_game() -> void
func is_host() -> bool              # true only when server peer active
func is_online() -> bool            # server or connected client
func get_local_peer_id() -> int
func get_local_info() -> Dictionary # {peer_id, uuid, name, suit_color, visor, alive}
func get_players() -> Dictionary    # deep copy: peer_id(int) -> {peer_id, uuid, name, suit_color, visor, alive}
func get_player(peer_id: int) -> Dictionary
func update_profile(patch: Dictionary) -> void   # name/suit_color/visor; persists & broadcasts
func set_player_alive(peer_id: int, alive: bool) -> void  # host only; broadcasts roster
# Meta progression (local profile, persisted in user://profile.cfg):
func get_core_data() -> int
func add_core_data(amount: int) -> void            # local reward; never negative
func spend_core_data(cost: int) -> bool
func get_meta_upgrades() -> Dictionary              # id -> level
func get_meta_upgrade_def(id: String) -> Dictionary # {id,name,desc,max_level,costs:Array[int],per_level:float/â€¦}
func get_meta_upgrade_defs() -> Array[Dictionary]
func purchase_meta_upgrade(id: String) -> bool      # uses core_data; persists; emits profile_updated
func get_meta_bonuses() -> Dictionary               # {max_health_add, battery_mult, stamina_add}
```
- Profile file: `user://profile.cfg` `[profile]` keys `uuid, name, suit_color (html rgba string), visor, core_data, meta_vitality, meta_battery, meta_stamina`.
- Meta upgrade ids: `vitality` (+10 max health / level), `battery` (+15% battery capacity / level), `stamina` (+10 max stamina / level). 3 levels each; costs `[40, 80, 140]`.
- Transport abstraction: `NetworkTransport` (`scripts/net/network_transport.gd`) defines `create_server(port,max_clients)`, `create_client(ip,port)`, `close()`, `get_peer()`, `is_server()`. `EnetTransport` uses `ENetMultiplayerPeer`. `SteamTransportStub` documents the future `SteamMultiplayerPeer` swap (App ID 480) and returns false with a clear message.
- Host sets own roster entry at peer id 1, calls `multiplayer.multiplayer_peer = transport.get_peer()`. On client `connected_to_server`, client sends `_register_player(get_local_info())`, then emits `join_succeeded`; host updates roster and emits `player_registered(peer_id)`.
- RPCs:
  - `@rpc("any_peer","call_remote","reliable") func _register_player(info: Dictionary)` (validate types/limits, sanitize name â‰¤ 20 chars, uuid `[A-Za-z0-9_-]{1,64}`, force `alive = true`).
  - `@rpc("any_peer","call_remote","reliable") func _request_profile_update(patch: Dictionary)` (host applies to sender roster entry and re-broadcasts; sender also updates local profile).
  - `@rpc("authority","call_remote","reliable") func _sync_roster(roster: Dictionary)`.
- Disconnect handling: remove peer entry; emit `roster_updated`, `connection_closed` (clients) / `host_started` false situations via reasons. `leave_game()` resets state to OfflineMultiplayerPeer cleanly.

### 5.2 `VoiceService` (autoload, Net)
```gdscript
signal mic_status_changed(available: bool, message: String)
signal calibration_progress(elapsed: float, total: float, rms_db: float)
signal calibration_finished(ok: bool, path: String, message: String)
signal audio_tuning_changed(max_distance: float)
signal radio_state_changed(is_transmitting: bool)
signal speech_segment_captured(gating: String)   # "live:earshot" | "live:radio" | "harvest"

@export var voip_max_distance: float = GameConfig.VOIP_MAX_DISTANCE
@export var vad_threshold_db: float = -38.0
@export var mic_enabled: bool = true
var mic_available: bool = false
var input_device_name: String = "Default"

func refresh_input_devices() -> Array[String]
func set_input_device(device_name: String) -> void
func is_radio_transmitting() -> bool
func set_local_player_context(peer_id: int, world_pos: Vector3, alive: bool, has_walkie: bool) -> void
func set_walkie_state(powered_on: bool, equipped: bool) -> void   # equipped = selected/active slot holds Walkie-Talkie; defaults ON+equipped until a context is set (compat)
func get_walkie_state() -> Dictionary
# Gating: radio receive/playback requires local alive + has_walkie + powered_on (or no context set); effective PTT requires requested + alive + has_walkie + powered_on + equipped. simulate_capture_16k(as_radio=true) bypasses for tests.
# PlayerController calls the above each frame (position/state).
func start_calibration(seconds: float = 10.0) -> bool
func cancel_calibration() -> void
func report_calibration_finished(...)  # internal
func report_noise(loudness: float, world_pos: Vector3, kind: String = "footstep") -> void
# Noise kinds: "footstep" (sprint), "voice" (mic dB), "alarm" (trap), "combat".
func request_radio_transmit(enabled: bool) -> void   # PlayerController sets from PTT + has walkie + alive
func play_radio_clip(wav_bytes: PackedByteArray, speaker_id: int = -1) -> void  # local non-spatial playback (Mimic/AIDirector)
func play_spatial_clip_from_node(anchor: Node3D, wav_bytes: PackedByteArray) -> void # local 3D playback for Mimic speech
```
- Audio buses created lazily: `VoiceCapture` (AudioEffectCapture), `VOIP` (dry), `Radio` (`AudioEffectHighPassFilter` + `AudioEffectDistortion` + `AudioEffectLowPassFilter` approximation of static). Headless guard: if `AudioServer.get_device_list().is_empty()` â†’ `mic_available=false`, emit `mic_status_changed`, never instantiate microphone.
- Capture pipeline: 20 ms chunks at 16 kHz mono. Proximity chunks sent only when VAD passes. Radio PTT chunks sent while transmitting. Sender â†’ server relay via unreliable_ordered; server rebroadcasts to other peers. Each remote peer keeps a 3D `AudioStreamPlayer3D` (AudioStreamGenerator, `mix_rate=16000`, generated on demand under the current scene root, positioned each frame at the speaker's player node + 1.5 m) with `max_distance = voip_max_distance`, `unit_size = 5.0`, `attenuation_model = ATTENUATION_INVERSE_DISTANCE`; a non-spatial radio `AudioStreamPlayer` on the Radio bus mixes static. Radio audio only plays locally if the local player has a Walkie-Talkie (context flag).
- `@export` tuning values are the single source of truth; `voip_max_distance` change emits `audio_tuning_changed(value)`. Mimics keep `mimic_hearing_range = VoiceService.voip_max_distance`.
- VAD speech segmentation: pre-roll 0.2 s, ends after 0.45 s below threshold, max 8 s. At segment end:
  1. Compute gate: any active node in group `mimics` where (`mimic.is_radio_hijacking()` and radio PTT active) â†’ `"live:radio"`; else any active Mimic with distance(mimic, local player) â‰¤ `mimic.mimic_hearing_range` â†’ `"live:earshot"`; else `"harvest"`.
  2. Live â†’ `VoicePool.submit_live_snippet(wav_bytes, meta)` with meta `{speaker_uuid, speaker_name, radio: bool, position: Vector3, purpose:"live"}`.
  3. Harvest â†’ `VoicePool.stage_harvest_clip(samples, meta)` (local pending).
- Live speech noise for Listeners: while VAD active and every 0.25 s, call `report_noise(loudness 0.35..1.0, pos, "voice")`.
- Calibration: records exactly `seconds` at 16 kHz mono; saves `user://voice_pool/<uuid>/calibration.wav`; calls `VoicePool.register_calibration_clip(samples)`. Fails cleanly without mic.
- RPCs (on `VoiceService` autoload):
  - `@rpc("any_peer","call_remote","unreliable_ordered") func _rpc_voice_chunk(channel: int, data: PackedByteArray)` (server validates sender; rebroadcast via `rpc("_rpc_voice_delivery", sender, channel, data)`).
  - `@rpc("authority","call_remote","unreliable_ordered") func _rpc_voice_delivery(sender_peer: int, channel: int, data: PackedByteArray)` (channel 0 proximity, 1 radio).
  - `@rpc("any_peer","call_remote","reliable") func _rpc_report_noise(loudness: float, world_pos: Vector3, kind: String)` (server dispatches to all group `enemies` via `apply_noise(world_pos, loudness, sender, kind)`; also triggers `AIDirector` if needed).

### 5.3 `WavUtils` (class_name, Net; `scripts/util/wav_utils.gd`)
```gdscript
class_name WavUtils
static func encode_wav_16k_mono(samples: PackedFloat32Array, sample_rate: int = 16000) -> PackedByteArray
static func decode_wav(bytes: PackedByteArray) -> Dictionary
# returns {ok, error, sample_rate, channels, bits, samples: PackedFloat32Array (mono, resampled? NO: raw first-channel at file rate), duration}
static func decode_wav_to_16k_mono(bytes: PackedByteArray) -> PackedFloat32Array
static func read_wav_file(path: String) -> PackedByteArray
static func write_wav_file(path: String, samples: PackedFloat32Array, sample_rate: int = 16000) -> bool
static func resample_mono(samples: PackedFloat32Array, from_rate: int, to_rate: int) -> PackedFloat32Array
static func float_to_s16(samples: PackedFloat32Array) -> PackedByteArray   # little-endian PCM16
static func s16_to_float(data: PackedByteArray) -> PackedFloat32Array
```
- Standard RIFF/WAVE PCM header (44 bytes), clamped floats. Decoder accepts PCM16 mono/stereo at any rate; `decode_wav_to_16k_mono` converts. Must not crash on malformed input (returns `{ok=false,error=â€¦}`).

### 5.4 `VoicePool` (autoload, VoiceAI)
```gdscript
signal manifests_updated(manifests: Dictionary)
signal clip_added(clip: Dictionary)
signal clip_transcribed(clip_id: String, text: String, segments: Array)
signal live_snippet_ready(clip: Dictionary, wav_bytes: PackedByteArray, meta: Dictionary)
signal harvest_progress(done: int, total: int)

# Storage
func get_local_uuid() -> String
func get_manifests() -> Dictionary                 # uuid -> {uuid, clips:[clip,...]}
func get_all_clips() -> Array                      # clip dicts
func get_clips_for_uuid(uuid: String) -> Array
func get_clip_meta(clip_id: String) -> Dictionary
func get_clip_path(clip_id: String) -> String
func get_clip_bytes(clip_id: String) -> PackedByteArray
func get_clip_samples(clip_id: String) -> PackedFloat32Array
func get_decoded_clips_for_uuid(uuid: String) -> Array  # [{clip_id,samples,sample_rate,text,segments}]
func is_host() -> bool

# Recording / harvesting / calibration
func add_local_clip(samples: PackedFloat32Array, meta: Dictionary = {}, mode: String = "immediate") -> Dictionary
# mode "immediate": host registers+transcribes; client uploads immediately to host.
# mode "harvest": saved under pending/ and uploaded by flush_pending_harvest() at Airlock.
func register_calibration_clip(samples: PackedFloat32Array) -> Dictionary   # use add_local_clip(..., {"purpose":"calibration","source":"calibration"})
func submit_live_snippet(wav_bytes: PackedByteArray, meta: Dictionary) -> void
func stage_harvest_clip(samples: PackedFloat32Array, meta: Dictionary = {}) -> Dictionary
func flush_pending_harvest() -> int
func begin_airlock_harvest() -> void               # all peers: flush pending, host advances own pending + transcription queue
func get_pending_count() -> int
func host_add_generated_clip(samples: PackedFloat32Array, meta: Dictionary) -> Dictionary # host only, broadcasts clip
func apply_transcript(clip_id: String, text: String, segments: Array) -> void             # host only, updates + broadcasts
```
- Clip metadata (JSON-safe): `{clip_id, uuid, file, text, segments:[{start,end,text}], duration: float, source: "recorded"|"calibration"|"spliced"|"generated", purpose: "calibration"|"live"|"harvest"|"generated"|"manual", created_at: int, transcribed: bool}`. `file` is always `<clip_id>.wav` relative to `user://voice_pool/<uuid>/` (sanitize IDs; never trust paths).
- Local pending harvest: `user://voice_pool/<uuid>/pending/index.json` + `<clip_id>.wav`.
- Upload/Download chunk RPCs on `VoicePool`:
  - Anyâ†’server: `@rpc("any_peer","call_remote","reliable") _upload_begin(xfer_id: String, uuid: String, clip_id: String, meta: Dictionary, total_bytes: int, purpose: String)`, `_upload_chunk(xfer_id: String, offset: int, data: PackedByteArray)`, `_upload_end(xfer_id: String)`.
  - Serverâ†’clients: `@rpc("authority","call_remote","reliable") _download_begin(xfer_id: String, meta: Dictionary, total_bytes: int)`, `_download_chunk(xfer_id: String, offset: int, data: PackedByteArray)`, `_download_end(xfer_id: String)`, `_manifest_sync(manifest: Dictionary)`, `_clip_transcript(clip_id: String, text: String, segments: Array)`.
  - `_request_clip(clip_id)` anyâ†’server: host streams missing clip to requester via download RPCs.
- Limits: uploads accepted only from registered peers; clip UUID matches sender's roster uuid (host-generated clips excepted); max 1,000,000 bytes/clip; chunk â‰¤ `GameConfig.RPC_CHUNK_BYTES`; one active transfer per xfer_id. Validate WAV header before saving.
- On host upload end: save to `user://voice_pool/<uuid>/<clip_id>.wav`, update manifest, `_manifest_sync` to clients, stream file to all clients (chunked; skip host), emit `clip_added`; transcribe via `AIDirector.queue_transcription(clip_id)` (only if `purpose` âˆˆ calibration/live/harvest/manual, not already transcribed); for `purpose == "live"` also emit `live_snippet_ready(clip, wav_bytes, runtime_meta)`.
- On new peer registration (`NetworkManager.player_registered`): host sends all manifests (`_manifest_sync`) and streams clips the peer does not have (best effort, skip files > 1 MB). Clients persist `manifest.json` and wavs locally under `user://voice_pool/`.
- Live transcription gating is re-checked by `AIDirector.ingest_live_snippet`.

### 5.5 `AIDirector` (autoload, VoiceAI)
```gdscript
signal settings_changed(settings: Dictionary)
signal director_action(action: Dictionary)
signal transcription_done(clip_id: String, ok: bool)

const SETTINGS_PATH := "user://host_settings.cfg"
const DEFAULT_SETTINGS := {
  "cloudflare_account_id": "", "cloudflare_api_token": "",
  "llm_endpoint_url": "", "llm_api_key": "", "llm_model": "deepseek-v4.1-flash",
  "director_enabled": true, "llm_enabled": true, "whisper_enabled": true,
  "tts_provider": "local_http", "tts_url": "http://127.0.0.1:8000",
  "tts_api_key": "", "tts_model": "f5-tts", "tts_timeout_sec": 12.0,
  "director_interval_sec": 11.0
}
func load_settings() -> Dictionary
func get_settings() -> Dictionary
func save_settings(patch: Dictionary) -> bool      # merges + writes cfg + emits
func reset_settings() -> void
func is_whisper_configured() -> bool
func is_llm_configured() -> bool
func queue_transcription(clip_id: String) -> void  # host only; serial queue (max 2 in flight)
func ingest_live_snippet(clip: Dictionary, wav_bytes: PackedByteArray, meta: Dictionary) -> void
func request_director_action(trigger: String = "timer", context: Dictionary = {}) -> void
func get_last_action() -> Dictionary
```
- **Host-only:** guard every external call (Whisper/LLM/TTS) with `NetworkManager.is_host()`; clients only read settings in UI when editing before hosting. `_process` returns immediately if not host or `not GameSession.run_active` or `GameSession.phase != "facility"`.
- Live snippet flow: save clip (done by VoicePool) â†’ re-check gating using meta (`radio` + any active Mimic `is_radio_hijacking()`, OR distance(meta.position, active Mimic) â‰¤ mimic.mimic_hearing_range) â†’ if fails, queue as harvest (no live response); if passes, `queue_transcription(clip_id)` and set a pending live event. When transcript arrives (or immediately with `""` if Whisper is not configured/fails), call `_handle_live_speech(text, clip, meta)`.
- **Whisper** (`WhisperClient.transcribe(wav_bytes, settings)`): POST multipart to `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run/@cf/openai/whisper-large-v3-turbo`, header `Authorization: Bearer <token>`, multipart field `file` (`clip.wav`, `audio/wav`), fields `task=transcribe`, `vad_filter=true`. Parse `result.text` and `result.segments` (`start`, `end`, `text`); fall back to single segment; on failure return `{ok:false,error}`. Never called on clients.
- **LLM** (`LLMClient.complete(settings, messages, max_tokens)`): OpenAI-compatible chat completions. Normalize endpoint: if URL already contains `/chat/completions` use as-is; else trim trailing `/` and append `/chat/completions`. POST JSON `{model, messages, temperature: 0.8, max_tokens}` with `Authorization: Bearer <key>`. Return `{ok, content, error}`.
- **Decision loop:** triggers on live transcript and on a host timer (`director_interval_sec`) only when at least one Mimic exists and at least one living player; prefer isolated targets (nearest living teammate > 8 m or no teammate). Build compact state: floor, alive/dead players (peer, name, uuid, position, isolated, health, battery, has_walkie), mimics (index, radio_hijack, copied uuid, position), recent speech text. Ask LLM for strict JSON (if configured and enabled) or use heuristic fallback. Action schema:
```json
{"type":"speak|lure|ambush|radio_hijack|silent","target_peer":1,"mode":"proximity|radio","line":"...","voice_uuid":"...","duration":3.5}
```
Validate/clamp; heuristic fallback chooses a target and line from a hardcoded set when LLM unavailable. Prefer `voice_uuid` of a dead player (most recent first) if any, else target's uuid. Without any usable voice audio the Mimic still gets the action and shows subtitle + static stage business.
- **Hybrid voice:** `_voice_line(line, voice_uuid)`:
  1. `AudioSplicer.compose(line, VoicePool.get_decoded_clips_for_uuid(voice_uuid))`. If `full_clip_id` is returned, reuse that clip. If spliced with coverage â‰¥ 0.6, persist via `VoicePool.host_add_generated_clip(samples, {uuid, text:line, segments:synthetic_segments, source:"spliced", purpose:"generated", transcribed:true})`.
  2. Else call `VoiceCloneProvider.synthesize(settings, line, voice_uuid, calibration_wav_path)`; on success persist via `host_add_generated_clip(..., source:"generated")`.
  3. Else no audio; action proceeds with subtitle only (`clip_id=""`).
  After generating a new clip, allow 0.35 s for VoicePool download RPCs before calling the Mimic. Then pick a living Mimic (prefer one that can reach target radio if mode radio), call `mimic.receive_director_action(action + {clip_id, display_name})`. Emit `director_action(action)`.
- **VoiceCloneProvider** (`class_name`, `scripts/voice/voice_clone_provider.gd`): `static func synthesize(settings, text, voice_uuid, reference_wav_path = "") -> Dictionary` â†’ `{ok, samples, wav_bytes, error}`. Providers: `local_http` â†’ POST `<tts_url>/synthesize` JSON `{text, voice_id: voice_uuid, format:"wav", reference_audio_base64: <optional ref wav>}`; `openai` â†’ POST `<tts_url>/audio/speech` JSON `{model, input:text, voice, response_format:"wav"}` with Bearer key. Accept response as raw RIFF WAV or JSON containing `audio_base64`/`audio`/`wav_base64`. Timeout from settings. Pluggable: adding a provider = new branch in `synthesize`.
- **AudioSplicer** (`class_name`, `scripts/voice/audio_splicer.gd`): `static func compose(line: String, voice_clips: Array) -> Dictionary` (16 kHz). Exact/substring match of a clip transcript â†’ `{ok:true, full_clip_id:clip_id, samples:PackedFloat32Array(), coverage:1.0, missing_words:[]}`. Otherwise word-by-word: normalize alphanumeric lowercase, for each word find a segment containing it, estimate word time slice proportionally by character index within segment, copy samples with 8 ms fades and 40 ms gaps, peak-normalize; return `{ok, full_clip_id:"", samples, coverage, missing_words}`. Must never error on empty clips/bad segments.

### 5.6 `GameSession` (autoload, Lead) â€” public API used by other systems
```gdscript
signal scene_changed(scene_id: String, payload: Dictionary)
signal local_player_spawned(player: Node)
signal players_changed()
signal terminal_requested(terminal_type: String, player: Node)
signal subtitle_shown(speaker_name: String, text: String, duration: float)
signal notification_posted(text: String)
signal economy_changed(research: int, scrap: int)
signal run_upgrades_changed(upgrades: Dictionary)
signal phase_changed(phase: String)
signal airlock_state_changed(state: Dictionary)

var scene_id: String = "main_menu"      # "main_menu" | "hub" | "facility" | "airlock"
var phase: String = "menu"              # "menu" | "hub" | "facility" | "airlock"
var run_active: bool = false
var run_seed: int = 0
var floor_depth: int = 0
var active_slot: int = 1
var research_total: int = 0
var scrap_total: int = 0
var run_upgrades: Dictionary = {}       # id -> level
var core_awarded_floor: int = 0
var current_scene_root: Node = null
var local_player: Node = null
var player_nodes: Dictionary = {}       # peer_id -> node (local instances on this peer)

# Host-only run flow
func host_fresh_lobby(port: int = GameConfig.DEFAULT_PORT) -> bool
func host_start_descent(seed_override: int = 0) -> bool
func host_load_saved_run(slot: int) -> bool
func host_return_to_menu() -> void
func client_return_to_menu() -> void
func facility_request_airlock() -> void          # host only, called by Facility elevator
func host_next_floor() -> void                   # host only (airlock -> next facility)
func host_force_descent() -> void                # host override from Airlock
# Airlock ready-check
func request_ready_toggle() -> void
func request_host_override() -> void
func get_airlock_status() -> Dictionary           # {ready: {peer:bool}, ready_count, total, countdown, override, all_ready}
func is_local_ready() -> bool
# Economy / vending (usable by any peer; host validates)
func add_run_currency(kind: String, amount: int) -> void   # "research"|"scrap" (routes to host)
func get_vending_offerings() -> Array[Dictionary]           # [{id,name,desc,cost,level,max_level,is_heal,is_convert}]
func request_purchase(offer_id: String) -> void            # routes to host
func get_upgrade_bonuses() -> Dictionary          # {max_health_add, max_stamina_add, battery_mult, flashlight_range_mult}
# Player state plumbing
func register_scene(scene_root: Node, spawn_points: Array) -> void
func grant_item_to_peer(peer_id: int, item_id: String, count: int = 1) -> void  # host only
func report_player_state(inv: Array, health: float, battery: float) -> void     # local -> host cache
func report_walkie_state(walkie_on: bool, walkie_charge: float) -> void        # local -> host cache (persisted with saved players)
func report_local_alive(alive: bool) -> void                                   # local -> host cache + roster alive flag
func request_drop_item(item_id: String, count: int, drop_position: Vector3) -> void  # routes to host; calls host_spawn_world_item
func host_spawn_world_item(item_id: String, count: int, position: Vector3, initial_velocity: Vector3 = Vector3.ZERO, drop_id: String = "") -> void
func get_cached_state(peer_id: int) -> Dictionary
func notify_all(text: String) -> void             # host: local + rpc
func net_show_subtitle(speaker_name: String, text: String, duration: float = 3.5) -> void  # host only
# UI helpers
func push_ui_block() -> void
func pop_ui_block() -> void
func is_ui_blocked() -> bool
func post_notification(text: String) -> void
```
- Scenes call `GameSession.register_scene(self, spawn_points)` at the end of `_ready()`.
- `GameSession` spawns `players.tscn` for every roster peer, names `Player_<peer_id>`, adds to `<root>/Players`, sets up local/remote, applies saved state to local player (`player.apply_restore_state(state)` before/after add is PlayerController's contract), instantiates HUD (`res://scripts/ui/hud.gd`) for all playable scenes plus `HubUI` (`hub_ui.gd`) in the Hub and `AirlockUI` (`airlock_ui.gd`) in the Airlock; removes them when returning to main menu. UI scripts must not be added anywhere else.
- `GameSession` owns HUD instantiation. HUD/AirlockUI/HubUI read/write GameSession and autoloads.
- Subtitle broadcast: host `net_show_subtitle` â†’ local emit + RPC to clients (`_rpc_subtitle`, authority reliable).
- `grant_item_to_peer`: host calls target player's `grant_item_from_host(item_id, count)` (PlayerController handles local vs RPC); currency pickups are handled through `add_run_currency`.
- `host_spawn_world_item(item_id, count, position, initial_velocity, drop_id="")` (host only) is implemented by Lead in `GameSession._spawn_world_item` and exposed for PlayerController drops; replicated to clients with reliable RPC creating `WorldItems/<drop_id>`.
- `report_player_state` caches inventory/health/battery into `peer_states` on host for saves and restore.

### 5.7 `SaveManager` (autoload, UI)
```gdscript
const SAVE_VERSION := 1
func slot_path(slot: int) -> String                 # user://saves/run_slot_<slot>.json
func save_run(slot: int, state: Dictionary) -> bool
func load_run(slot: int) -> Dictionary              # {} if missing/corrupt
func list_saves() -> Array[Dictionary]              # [{slot, exists, floor_depth, seed, saved_at, players, research}]
func delete_save(slot: int) -> bool
func has_save(slot: int) -> bool
```
- Atomic-ish write: temp file + rename. JSON pretty, sorted keys optional. Slots 1â€“3 only. Never crashes on corrupt JSON (returns `{}` / metadata with exists=false+error). Run-state schema (Lead builds, SaveManager stores verbatim):
```json
{"version":1,"seed":123,"floor_depth":2,"active_slot":1,"research":140,"scrap":22,
 "upgrades":{"suit_plating":1},"core_awarded_floor":2,"saved_at":"ISO",
 "players":{"<uuid>":{"peer_id":1,"name":"...","inventory":[{"id":"flashlight","count":1},null,{"id":"battery_pack","count":2},null],"health":100.0,"battery":80.0}}}
```

### 5.8 `ItemDatabase` (class_name, Gameplay)
```gdscript
class_name ItemDatabase
static func get_item(id: String) -> Dictionary
# {id,name,description,color:Color,stackable:bool,max_stack:int,usable:bool,auto_bank:bool,use_kind:String,slot_priority:int}
static func all_items() -> Array[Dictionary]
static func item_ids() -> PackedStringArray
```
Use kinds consumed by PlayerController: `toggle_flashlight`, `battery`, `stun`, `motion_sensor`, `none_currency`, `none_power_cell`, `none_keycard`, `none_walkie`.

### 5.9 `InventoryComponent` (class_name Node, Gameplay)
```gdscript
signal changed
signal slot_changed(index: int, item: Dictionary)
var slots: Array = [null, null, null, null]   # entries: {id:String, count:int} or null
func add_item(item_id: String, count: int = 1) -> int      # returns leftover count (0 = all added)
func can_add(item_id: String, count: int = 1) -> bool
func remove_item(item_id: String, count: int = 1) -> int   # returns removed count
func remove_from_slot(index: int, count: int = -1) -> Dictionary # returns removed entry or {}
func get_slot(index: int) -> Dictionary                    # copy or {}
func has_item(item_id: String) -> bool
func count_item(item_id: String) -> int
func first_slot_of(item_id: String) -> int
func to_array() -> Array                                    # JSON-safe copies
func from_array(data: Array) -> void
```

### 5.10 `PlayerController` (`player_controller.gd`) + `PlayerAvatar` (Gameplay)
- Scene root `CharacterBody3D`, built runtime: collision capsule (height 1.8 crouch 1.1, radius 0.35), `Head` Node3D, local-only `Camera3D`, `AudioListener3D`, interact `RayCast3D`, flashlight `SpotLight3D` (local camera-mounted) or `PlayerAvatar` (remote/Mimic).
- `setup(peer_id: int, info: Dictionary, is_local: bool) -> void` called by GameSession before `add_child`. `_ready()` builds runtime parts. Local: adds to group `local_player`, captures mouse only if no UI block, owns camera/listener/inventory component (`inventory: InventoryComponent`). Remote: builds `PlayerAvatar` only, no input/camera/collision, interpolates network state, joins group `players` too.
- Public properties: `peer_id`, `player_uuid`, `callsign`, `alive`, `health`, `max_health`, `flashlight_on`, `flashlight_battery`, `max_battery`, `stamina`, `max_stamina`, `walkie_on`, `walkie_charge` (0..100), `walkie_equipped`, `is_local_player`, `inventory`, `selected_slot`, `radio_active`, `victim`.
- Public API:
  - `apply_restore_state(state: Dictionary) -> void` (local: inventory/health/battery; called once by GameSession after spawn; before or after add_child supported).
  - `interact_with(world_item_or_interactable: Node) -> void` or simply calls target's `interact(self)` from interact handling.
  - `apply_damage_from_host(amount: float, source_name: String = "Unknown") -> void` (host only; routes RPC to owner, owner applies locally, death handling).
  - `heal_from_host(amount: float) -> void` (host only).
  - `apply_hallucination_from_host(duration: float) -> void` (host only; routes to owner).
  - `heal_local(amount: float) -> void` (owner only; adds health up to max; called by GameSession `_heal_local_player` for med-gel/upgrade heals).
  - `apply_hallucination_local(duration: float) -> void` (owner: camera/audio distortion via HUD `apply_hallucination(duration)` + VoiceService phantom whispers).
  - `grant_item_from_host(item_id: String, count: int = 1) -> void` (host only; routes to owner; owner adds to inventory, posts "Inventory full" if leftover).
  - `request_stun_attack() -> void` (local use of stun baton; finds enemies group and calls `enemy.request_stun(peer_id, global_position, look_dir, 2.4)`).
  - `request_drop_selected() -> void` (local G / drop flow via `GameSession`).
  - `get_look_direction() -> Vector3`; `get_look_origin() -> Vector3`; `is_flashlight_active() -> bool` (true only when on and battery > 0); `get_light_range() -> float`; `get_max_health()`, `get_max_stamina()`, `get_max_battery()` (meta + run upgrades).
  - Walkie: `has_walkie() -> bool`, `is_walkie_on() -> bool` (on + carried + charge>0 + alive), `is_walkie_equipped() -> bool` (selected slot holds walkie), `get_walkie_charge_ratio() -> float`, `toggle_walkie_power()`, `set_walkie_power(on: bool)`. `radio_active` requires PTT + alive + carried + ON + equipped + not UI-blocked. Calls `VoiceService.set_local_player_context(...)`, `VoiceService.set_walkie_state(walkie_on, equipped)`, `VoiceService.request_radio_transmit(radio_active)` each frame and `GameSession.report_walkie_state(...)` on changes/throttled while draining. `apply_restore_state` restores `walkie_on`/`walkie_charge`.
  - Visuals: local chest-mounted `SpotLight3D` at the avatar chest lamp aimed with camera; first-person body via `PlayerAvatar.set_first_person_view(true)` (helmet/visors/nameplate hidden, right body arm hidden while viewmodel hand active); camera-space `ViewmodelRoot` with `fp_hand_r` + item GLB, use animations and ghost exit for consumed items. `F` toggles chest light from any slot.
- State sync RPCs on player node (`set_multiplayer_authority(1)` always; trust via sender checks):
  - Ownerâ†’server: `@rpc("any_peer","call_remote","unreliable_ordered") func _rpc_submit_state(pos: Vector3, yaw: float, pitch: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float)`; host validates sender and relays.
  - Serverâ†’clients: `@rpc("authority","call_remote","unreliable_ordered") func _rpc_apply_remote_state(peer_id: int, pos: Vector3, yaw: float, pitch: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float)`. Host's own state is sent to clients with `peer_id=1`; host applies client states to its proxy nodes.
  - Flags bits: 1 crouch, 2 sprint, 4 flashlight_on, 8 alive, 16 radio_active, 32 speaking (unused/reserved).
  - `@rpc("authority","call_remote","reliable") func _rpc_host_damage(amount: float, source_name: String)`
  - `@rpc("authority","call_remote","reliable") func _rpc_host_heal(amount: float)`
  - `@rpc("authority","call_remote","reliable") func _rpc_host_hallucinate(duration: float)`
  - `@rpc("authority","call_remote","reliable") func _rpc_grant_item(item_id: String, count: int)`
- Local player reports inventory/health/battery to `GameSession.report_player_state(...)` on inventory change, death, heal, battery threshold changes, and at most once per second otherwise. On death: `alive=false`, drops inventory as world items, reports alive false via `GameSession.report_local_alive(false)` (Lead API), spectates (character stays, input disabled, HUD overlay). Revival happens at next scene via restore (health = at least 50%).
- Input/camera: ignore movement/look/use when `GameSession.is_ui_blocked()` or mouse not captured; mouse capture toggle on click in gameplay. Footstep noise: sprint every ~0.42 s â†’ `VoiceService.report_noise(0.6, global_position, "footstep")`; walk/crouch no Listener noise. Flashlight battery drain 0.5%/s (max 100; 200 s). Stamina 100: sprint âˆ’14/s (requires >1), regen +12/s after 1 s delay. Fall gravity. No jump.
- HUD binding: HUD reads `GameSession.local_player`; PlayerController must emit `signal stats_changed` / inventory signals; HUD can poll in `_process` at 10 Hz.
- `PlayerAvatar` (`scripts/player/player_avatar.gd`, `class_name PlayerAvatar extends Node3D`):
  - Runtime primitives: torso/arms/legs/helmet/visor/backpack boxes/capsules, suit material from color, visor glow style, `Label3D` billboard callsign nameplate, attached `SpotLight3D` flashlight (spot_range, spot_angle, energy) and indicator. `configure(info: Dictionary) -> void` (info keys `name`, `suit_color`, `visor`), `set_callsign(text)`, `set_suit_color(color, visor_style)`, `set_flashlight(on: bool, range: float = 12.0)`, `set_crouched(crouched: bool)`, `set_first_person(hidden: bool)` (local player: hide body meshes but keep node; local flashlight is owned by PlayerController), `set_alive(alive: bool)`, `set_radio_indicator(on: bool)`. Mimic uses a full (non-first-person) avatar to copy appearance.
- `WorldItem` (`scripts/items/world_item.gd`, `class_name WorldItem extends Area3D`):
  - Setup: `func setup(item_id: String, count: int = 1) -> void` before add_child; `_ready()` builds layer-2 Area3D visuals (colored box/mesh + rotating icon + Label3D). Groups `world_items`, `interactables`. `interact(player)` â†’ check local inventory/currency needs; route pickup request to host; host validates distance (â‰¤ 3.5 m) and alive, then consumes: currency via `GameSession.add_run_currency`, normal items via `GameSession.grant_item_to_peer`; then remove on all peers. RPCs on the item: `@rpc("any_peer","call_remote","reliable") _rpc_req_pickup(player_pos: Vector3)`, `@rpc("authority","call_local","reliable") _rpc_remove(picked_by: int)` (note: `call_local` already includes the host and is mutually exclusive with `call_remote` in Godot 4.3; RPC authority on dynamically spawned nodes requires host authority; set `set_multiplayer_authority(1)` after creation on all peers). Since item nodes are created locally at identical paths on host/clients during scene build, RPC node paths resolve only if names match. Facility generator and GameSession drop spawner must use identical names (`Item_<id>` deterministic; drops `drop_<drop_id>`). `interact` must show `(E) Pick up ...` via `get_interact_prompt(player)`.
- `CoopConsole` (`scripts/items/coop_console.gd`, `class_name CoopConsole extends Area3D`): visual terminal built runtime, configured with `console_id: int` (0/1) and holder reference; `interact(player)` forwards to `GameSession.current_scene_root.console_interact(console_id, player)`; prompt "Activate Console A/B". Kept in `interactables`.

### 5.11 Level scripts (Level)
- `hub.gd` (Node3D root): builds Surface Command Staging Hub geometry, lighting, spawn points (`Array[Transform3D]` â‰¥ 8), and `HubTerminal` interactables with `terminal_type` values: `"mic_calibration"`, `"locker"`, `"meta_progression"`, `"field_manual"`, `"descent_elevator"`, `"host_settings"`. Calls `GameSession.register_scene(self, spawn_points)`. `HubTerminal.interact(player)` â†’ `GameSession.request_terminal(terminal_type, player)`. `HubTerminal` exposes `get_interact_prompt(player)`.
- `airlock.gd` (Node3D root): sealed airlock room, 8 player pods/spawn points, displays showing floor/ready count, and `HubTerminal` interactables: `"vending"`, `"ready_check"`, `"host_override"`. Calls `GameSession.register_scene(self, spawn_points)`.
- `facility_generator.gd` (`class_name FacilityGenerator extends RefCounted`): pure deterministic planner + geometry helper. Public:
  - `func generate(seed_value: int, floor_num: int) -> Dictionary` returns plan:
    ```gdscript
    {"seed": int, "floor": int, "rooms": [Room...], "edges": [{a:int,b:int,door_a:Vector3,door_b:Vector3}],
     "room_count": int, "power_cells_required": int, "start_room": int, "exit_room": int,
     "console_rooms": [int,int], "loot": [{item_id, count, room, position, name}],
     "enemies": [{kind:"mimic"|"listener"|"lurker"|"watcher", room, position, name}],
     "traps": [{kind:"blast_door"|"tripwire"|"vent", room:int, config:Dictionary, name}],
     "caches": [{room, position, name, contents:[{item_id,count}]}],
     "hide_spots": [Vector3...], "lights": [{pos, color, energy, room}], "props": [{pos, size, room}]}
    ```
    Room dict: `{id, cell:Vector2i, center:Vector3, size:Vector2, type:"start"|"exit"|"console_a"|"console_b"|"normal", edges:[{to, door_self:Vector3, door_other:Vector3}]}`. Grid spacing 23 m, standard room footprint 8-12 m (hero rooms 14-18 m), corridor width 2.3 m x 2.8 m high; item loot spawns at y=0.05 then settles to the floorâ€“14 m, wall height 3.2 m, corridor width 3 m. Tree growth from start cell, farthest room = exit, two distinct console rooms, leaf rooms for blast doors. Scales: rooms = `clampi(6 + floor_num * 2, 6, 20)`; power cells required = `clampi(2 + floor_num / 2, 2, 4)`; hazards scale with floor but every floor contains at least 1 Mimic, 1 Listener, 1 Lurker and 1 Watcher (total enemies = `clampi(4 + floor_num / 2, 4, 10)`), spawned at BFS room distance >= 2 from start and never in blast-door rooms, at least 1 blast door, tripwire, vent (caps: blast â‰¤ 2, tripwire â‰¤ 4, vent â‰¤ 4). Exactly `power_cells_required` Power Cell loot entries, plus batteries, 1â€“2 keycards, stun batons, motion sensors, research/scrap, a guaranteed walkie pickable near the start if desired. All random choices use one `RandomNumberGenerator` seeded from `seed_value` + `floor_num`.
  - `func build_geometry(parent: Node3D, plan: Dictionary) -> Dictionary` builds static floors/walls/ceilings/corridors, lights, props, spawn points array (start room, â‰¥ 8). Material palette dark concrete/steel with emissive emergency strips. Adds static bodies on layer 1. No `.tscn` editing.
- `facility.gd` (Node3D root, group `facility_map`): in `_ready()` reads `GameSession.run_seed` / `GameSession.floor_depth` (payload from scene transition sets them before load), generates plan, builds geometry, spawns ground-rest `WorldItem`s, `MimicEnemy/ListenerEnemy/LurkerEnemy/WatcherEnemy`, traps (`LockdownBlastDoorTrap`, `LaserTripwireTrap`, `HallucinationVentTrap`), `CoopConsole`s, `SupplyCache`s, and the airlock elevator (interactable built runtime, named `AirlockElevator`). All deterministic nodes must have identical names/paths on host and clients. Calls `GameSession.register_scene(self, spawn_points)`.
  - API: `get_floor_path(from: Vector3, to: Vector3) -> PackedVector3Array` (also aliased as `find_path`; deliberately NOT named `get_path`, which collides with native `Node.get_path`) â€” room-center + doorway waypoints from plan graph. Static helper `FacilityGenerator.compute_path(plan, from, to)` is also available. `get_room_center_for_position(pos) -> Vector3`, `get_random_floor_point() -> Vector3`, `get_hiding_spots() -> Array`, `get_objective_text() -> String`, `get_elevator_position() -> Vector3`, `get_player_spawn_points() -> Array[Transform3D]`.
  - Progress (host authoritative): `power_cells_required`, `power_cells_inserted`, `console_online`, `elevator_unlocked`. Interact API: `elevator_interact(player)`, `console_interact(console_id, player)`, `cache_interact(cache_id, player)`. Consoles: host handles; two different peers press Console A and B within 12 s â†’ `console_online`; if only 1 living peer, holding via single press arms a 4 s completion timer. Elevator: players insert carried Power Cells (owner consumes locally, requests host); when required cells inserted AND console online â†’ `elevator_unlocked=true`; once unlocked, `elevator_interact` requests departure; host verifies every living connected player is within 6.5 m of elevator, then calls `GameSession.facility_request_airlock()`, else notifies who is missing. RPCs on facility root: `_rpc_req_insert_cell()`, `_rpc_req_console(console_id)`, `_rpc_req_elevator_use()`, `_rpc_req_cache(cache_id)`, `_rpc_facility_progress(data)`, `_rpc_cache_opened(cache_id)` (all reliable; server-side handlers validate sender).
  - Facility API (optional but recommended for late join): `sync_progress_to_peer(peer_id: int)` re-sends current facility progress/economy state to one peer; GameSession calls it ~0.9 s after sending a late joiner to the facility if present.
  - Supply cache: local player must carry `keycard` (consumed locally + report); host marks opened, grants listed contents to opener and adds research/scrap via `GameSession.add_run_currency`, syncs.
  - Trap configs from plan: blast door `{room_id, room_center, door_center, outside_dir, corridor_axis, width}`; tripwire `{a, b, damage}`; vent `{position, radius: 2.0, duration: 8.0}`.
- `hub_terminal.gd` (`class_name HubTerminal extends Area3D`): generic terminal visual + prompt; fields `terminal_type`, `display_name`; `setup(terminal_type, display_name)`; `interact(player)` â†’ `GameSession.request_terminal(terminal_type, player)`; group `interactables`.
- `supply_cache.gd` (`class_name SupplyCache extends Area3D`): visual crate with keycard light; `setup(cache_id, contents)`; `interact(player)` forwards to facility root `cache_interact`; `get_interact_prompt(player)`; group `interactables`; `set_opened()`.

### 5.12 Enemies (Enemies)
- `base_enemy.gd` (`class_name BaseEnemy extends CharacterBody3D`): base AI + networking + bestiary. Set `collision_layer = 8`, `collision_mask = 1`, group `enemies`; host simulates, clients interpolate. Exports: `display_name`, `max_health`, `move_speed`, `attack_damage`, `attack_range`, `attack_cooldown`, `stun_duration`. Virtuals: `_setup_enemy()`, `_ai_tick(delta)`, `_on_stunned(duration)`, `_get_bestiary_entry()`. Public: `setup_enemy(enemy_id: String, spawn_floor: int)`, `apply_noise(world_pos: Vector3, loudness: float, source_peer: int = 0, kind: String = "noise")` (host), `request_stun(source_peer: int, origin: Vector3, direction: Vector3, reach: float)`, `apply_damage_from_host(amount, source_peer)`, `get_state_info()`, `get_interact_target()` not needed. Static: `static func get_bestiary_entry() -> Dictionary` returns `{name, category:"enemy", lore, survival_tips:Array[String]}`. Network RPCs (authorityâ†’clients): `_rpc_enemy_state(pos, yaw, state_id, flags)` unreliable_ordered; `_rpc_enemy_event(kind, data)` reliable; `_rpc_request_stun(source_peer, origin, direction, reach)` is anyâ†’server (name `_rpc_req_stun`). Visuals built at runtime (primitive mesh, glowing eyes, lights optional). `state_id` ints defined in base: 0 idle/spawn, 1 patrol, 2 investigate, 3 chase, 4 attack, 5 flee/hide, 6 stunned, 7 special. Flags bit 1 visible, 2 radio_hijack, 4 aggressive, 8 speaking, 16 lamp_on. State 8 = Listener feeding. `set_net_visibility(bool)` helper RPC.
- `mimic_enemy.gd` (`class_name MimicEnemy extends BaseEnemy`, group `mimics`): exported `mimic_hearing_range: float = GameConfig.MIMIC_HEARING_RANGE`; `_ready` syncs from `VoiceService.voip_max_distance` and `VoiceService.audio_tuning_changed`. Copies target using `PlayerAvatar`; callsign, uuid, suit, visor, flashlight; voice pool preference: dead roster players first (NetworkManager roster `alive == false`), else living isolated target. Behavior states: shadow target, close distance, lure, ambush when target isolated; attack with claw when in range. Host selects disguise; RPC `_rpc_mimic_disguise(info)` on change. Implements `is_active() -> bool` (alive & host run active), `is_radio_hijacking() -> bool` (replicated flag), `receive_director_action(action: Dictionary) -> void` (host only): sets target/mode/directive; if `clip_id` non-empty fetches WAV via `VoicePool.get_clip_bytes(clip_id)`, calls local playback + `_rpc_mimic_voice(clip_id, line, mode, display_name, target_peer, duration)`; on clients fetch same bytes and call `VoiceService.play_spatial_clip_from_node(self, bytes)` (preferred anchor: a child Marker3D at head) or `VoiceService.play_radio_clip(bytes, 900+index)` for radio; calls `GameSession.net_show_subtitle(display_name, line, max(2.5, duration))` when line non-empty; radio hijack holds `_radio_hijack=true` for duration+2 s (replicated via state flags). Even with empty clip_id the action controls behavior/subtitles. Must not call AIDirector directly for external APIs on clients.
- `listener_enemy.gd` (`class_name ListenerEnemy extends BaseEnemy`): eyeless Tympanum, blind; ignores vision and chest lamps; `apply_noise` sets investigate target when loudness Ã— distance score qualifies; fast chase to last noise; attacks players within attack_range; loses target after ~4 s without noise, patrols.
- `watcher_enemy.gd` (`class_name WatcherEnemy extends BaseEnemy`): sighted amber-eyed stalker; FOV +/-37.5 deg / 8.5 m (+8.5 m when target chest lamp is on, lamp visible outside FOV up to 11.5 m), LOS ray from head 1.7 m, loses after 3.8 s, searches 4 s; claw 52 dmg / 2.2 s cooldown / 0.6 s wind-up; 5 s stun, 7 s spawn grace; ignores noise. Art nodes `Watcher_Body`, `Watcher_Claws`, `Watcher_Eyes`.
- `lurker_enemy.gd` (`class_name LurkerEnemy extends BaseEnemy`): host checks every living player's look direction/chest lamp (`player.get_look_direction()`, `player.global_position`, `player.is_flashlight_active()`, `player.flashlight_battery`, `player.get_light_range()`): observed if angle < 32Â° and unobstructed (raycast world layer 1) within 16 m, or flashlight cone/range hits it. If observed â†’ FLEE/HIDE (fast) to `facility.get_hiding_spots()`, hidden flag via network (visual hidden + collision disabled); while hidden waits; emerges/ambushes when no observer or target battery < 20%; attacks isolated/low-battery players. Bestiary explains.
- `base_trap.gd` (`class_name BaseTrap extends Node3D`): exports `display_name`, `trigger_radius`; `func configure(config: Dictionary) -> void` (subclass extends); `_ready()` builds runtime geometry/collision; group `traps`; host runs logic, state replicated with `@rpc("authority","call_remote","reliable") func _rpc_trap_event(kind: String, data: Dictionary)`; `static func get_bestiary_entry() -> Dictionary` `{name, category:"trap", lore, survival_tips}`. Helper for proximity to players.
- `lockdown_blast_door.gd` (`class_name LockdownBlastDoorTrap extends BaseTrap`): door blocker on layer 16, red emissive strips, external override console Area3D on layer 2 with `interact(player)`. Triggers when a player (other than the one who just left) is inside room (within room half extents) and door open; closes blocker on all peers via RPC state; inside player's interact on override is rejected ("Override is on the outside"). Outside player uses override: E starts/counts 2.5 s hack (host-validated) then opens. Failsafe: if no other living peer is outside the room for 18 s, opens automatically. Do not retrigger for 8 s.
- `laser_tripwire.gd` (`class_name LaserTripwireTrap extends BaseTrap`): builds emitter posts + red beam box at y=1.0; trigger when living non-crouched player's capsule center is within 0.4 m of segment aâ€“b; host calls `player.apply_damage_from_host(damage, "Laser Tripwire")`, `VoiceService._host_dispatch_alarm(pos)` (use `VoiceService.report_noise(1.0, pos, "alarm")` host local helper / direct enemy apply_noise on host), sets cooldown 7 s, plays alarm local/networked. Bestiary warns crouch.
- `hallucination_vent.gd` (`class_name HallucinationVentTrap`): gas vent Area/visual + CPUParticles3D (guarded); triggers living player within radius; calls `player.apply_hallucination_from_host(duration)`; cooldown 12 s; noise/visual sync RPC.

### 5.13 UI & bestiary (UI)
- `main_menu.gd`: full menu built in code: title, callsign, host port + Host button (calls `GameSession.host_fresh_lobby(port)`), join IP/port + Join button (calls `NetworkManager.join_game`), Host Settings button (opens `HostSettingsUI`), controls summary, status label. Updates profile callsign before hosting/joining. Reacts to `NetworkManager.join_succeeded` ("Connected â€” waiting for hostâ€¦"), `join_failed`, `connection_closed`, `host_failed`. Must not reference any host API keys except via HostSettingsUI.
- `host_settings_ui.gd` (`class_name HostSettingsUI extends Control`): modal panel with fields for Cloudflare Account ID / API Token (secret), LLM Endpoint URL / API Key (secret) / model, Director enabled, Whisper enabled, LLM enabled, TTS provider (`local_http`/`openai`), TTS URL (default `http://127.0.0.1:8000`), TTS API key, TTS model, Save button (`AIDirector.save_settings`), Reset, Close, status labels ("Stored locally on this host only; clients never receive keys"). Methods `open_panel()`, `close_panel()`, signal `closed`. Calls `GameSession.push_ui_block()`/`pop_ui_block()` when used inside a run (guard if GameSession exists).
- `hub_ui.gd` (`extends CanvasLayer`, group `hub_ui`): listens to `GameSession.terminal_requested`; opens modal panels:
  - `mic_calibration`: device dropdown (`VoiceService.refresh_input_devices`), VAD threshold slider (`VoiceService.vad_threshold_db`), Record/Cancel button, 10 s progress bar + dB label, result message. Calls `VoiceService.start_calibration(10.0)`, `cancel_calibration`.
  - `locker`: ColorPickerButton / preset palette + visor style OptionButton; Apply calls `NetworkManager.update_profile({...})`.
  - `meta_progression`: Core Data balance, three upgrade rows from `NetworkManager.get_meta_upgrade_defs()` with level/cost and Buy buttons â†’ `NetworkManager.purchase_meta_upgrade(id)`.
  - `field_manual`: uses `FieldManual`/`Bestiary` helper to show enemy + trap tabs/columns.
  - `descent_elevator`: host-only controls: slot selector 1â€“3, Start New Descent (`GameSession.host_start_descent()`), Load Saved Slot (`GameSession.host_load_saved_run(slot)` using `SaveManager.list_saves()`), plus disable/explain for clients. Also a `host_settings` panel embedding `HostSettingsUI`.
  - Modal management uses `push_ui_block`/`pop_ui_block` and releases mouse.
- `airlock_ui.gd` (`extends CanvasLayer`, group `airlock_ui`): listens for `terminal_requested`:
  - `vending`: Research/Scrap balance, offerings from `GameSession.get_vending_offerings()`, Buy buttons â†’ `GameSession.request_purchase(id)`, Convert Scrap button (`offer_id == "convert_scrap"`). Refresh on `economy_changed` / `run_upgrades_changed`.
  - `ready_check`: local Ready toggle button (`GameSession.request_ready_toggle()`), per-player ready list, countdown; "All survivors must ready up â€” Host override available."
  - `host_override`: host-only confirm panel â†’ `GameSession.request_host_override()`; non-host sees "Host only".
- `hud.gd` (`extends CanvasLayer`, group `hud`): built in code; binds to `GameSession.local_player` via signals/polling. Shows crosshair, health/stamina/battery bars, 4-slot hotbar (name, count, selected highlight; listens inventory `changed` or polls), interaction prompt (from local player raycast prompt signal), Research/Scrap, floor and objective (`facility.get_objective_text()`), alive team list with Ready markers in airlock, radio indicator/static icon, motion sensor pings, hallucination overlay (pulsing purple/dark vignette + camera sway request handled by PlayerController; HUD just draws overlay), damage vignette, death/spectator overlay, notifications, subtitle queue (bottom center, duration), airlock countdown banner, control hints. Methods: `apply_hallucination(duration: float)`, `show_subtitle(speaker, text, duration)`, `post_notification(text)`. Handles `Esc` â†’ `PauseMenu` (resume, host return to hub/menu via `GameSession.host_return_to_menu()`, client leave via `GameSession.client_return_to_menu()`, controls). Never pauses the SceneTree in multiplayer.
- `pause_menu.gd` (`extends Control` or CanvasLayer): resume, controls, leave/return; manages UI block and mouse. 
- `bestiary.gd` (`class_name Bestiary extends RefCounted`): `static func scan_entries() -> Array[Dictionary]`: uses `ProjectSettings.get_global_class_list()` to find every class whose base chain includes `BaseEnemy` or `BaseTrap`; loads script, instantiates or calls static `get_bestiary_entry()`, returns sorted entries (enemies then traps, alphabetical). Must include newly added subclasses with no edits to the UI. `field_manual.gd` (`class_name FieldManualPanel extends Control` or similar) renders entries in scrollable cards/tabs; HubUI uses it.

### 5.14 Vending offer catalog (GameSession)
| offer_id | Name | Effect | Cost (Research) | Max level |
|---|---|---|---|---|
| `flashlight_overcharge` | Halide Overcharge | +20% battery capacity & +15% light range per level | 55, 90 | 2 |
| `suit_plating` | Suit Plating | +30 max health per level (heals 30 on purchase) | 50, 85 | 2 |
| `runner_serum` | Runner's Serum | +25 max stamina & +20% regen per level | 45, 75 | 2 |
| `med_gel` | Med-Gel Infusion | Heals all survivors to full (repeatable) | 25 | â€” |
| `convert_scrap` | Recycle Scrap | 5 Scrap â†’ 12 Research | â€” | â€” |
`get_upgrade_bonuses()` (run upgrades only) = `{max_health_add: 30*lvl, max_stamina_add: 25*lvl, stamina_regen_mult: 1.0+0.2*lvl, battery_mult: 1.0+0.2*lvl, flashlight_range_mult: 1.0+0.15*lvl}`.

---

## 6. Milestones (sequential, each ends with verification + commit)

> Subagents work in parallel on their own milestone bullets. Lead integrates, runs verification, marks checkboxes, and commits. Do not start milestone N+1 until milestone N's commit exists.

### Milestone 0 â€” Repo & Architectural Roadmap
- [x] `git init`, Godot `.gitignore`.
- [x] Author `ROADMAP.md` with design, guardrails, ownership, contracts, milestones.
- [x] Commit: `Milestone 0: Initialize repo and detailed architectural roadmap`.

### Milestone 1 â€” Core Runtime Foundation & Domain Primitives
**Goal:** project boots headless, all autoloads exist and parse, core classes/primitives compile, single-player shell constructs.
- **Lead**
  - [x] Create `icon.svg`, `project.godot` (autoloads in order, InputMap, 1280Ã—720 window, Compatibility renderer, main scene `res://scenes/main_menu.tscn`).
  - [x] Create minimal `scenes/*.tscn` per Â§3.3; `scripts/core/game_config.gd`; initial full `GameSession.gd` (state, RPC shell, scene flow, player spawning, notifications/subtitles, economy/airlock base).
  - [x] Create `tests/check_project.gd`, `tests/test_runner.gd`, `tools/check.ps1`.
- **NetworkAndVOIPAgent**
  - [x] `scripts/util/wav_utils.gd` (encode/decode/read/write/resample/PCM helpers, malformed-input safe).
  - [x] `scripts/net/network_transport.gd`, `enet_transport.gd`, `steam_transport_stub.gd`.
  - [x] `scripts/autoload/network_manager.gd`: profile load/save (`user://profile.cfg`), UUID, host/join/leave, roster registration/sync, profile updates, meta-progression API, signals.
  - [x] `scripts/autoload/voice_service.gd` foundation: signals, tuning exports, headless-safe init, device list stub; full VOIP implementation lands in M3.
- **GameplayAndInventoryAgent**
  - [x] `scripts/player/inventory_component.gd` (4 slots, stacking, serialization, signals).
  - [x] `scripts/items/item_database.gd` (all 9 item IDs, descriptions, colors, stack rules, use kinds).
  - [x] `scripts/player/player_avatar.gd` (procedural third-person avatar, visor styles, nameplate, flashlight; first-person hiding).
  - [x] `scripts/items/world_item.gd` (runtime visual + `interact` pickup skeleton; full network in M2).
  - [x] `scripts/player/player_controller.gd` core: runtime body/camera, movement/sprint/crouch/stamina, flashlight/battery, mouse look, interact ray + prompt signal, inventory integration, item use, drop; network state/RPC scaffolding.
- **LevelAndHubAgent**
  - [x] `scripts/level/hub_terminal.gd`; `scripts/level/hub.gd` (full hub room geometry, lighting, 6 terminals, â‰¥8 spawn points, register_scene).
  - [x] `scripts/level/facility_generator.gd` (deterministic plan + geometry builder + loot/enemy/trap/caches/hide-spot placement; API per Â§5.11).
  - [x] `scripts/level/facility.gd` (builds plan, items, enemies, traps, consoles, elevator, progress skeleton, path API, register_scene).
  - [x] `scripts/level/airlock.gd` (sealed room, terminals vending/ready_check/host_override, 8 spawn pods, register_scene); `supply_cache.gd`.
- **EnemiesAndTrapsAgent**
  - [x] `scripts/enemies/base_enemy.gd` + `mimic_enemy.gd`, `listener_enemy.gd`, `lurker_enemy.gd` functional host AI and RPC scaffolding; bestiary entries.
  - [x] `scripts/traps/base_trap.gd` + `lockdown_blast_door.gd`, `laser_tripwire.gd`, `hallucination_vent.gd`; bestiary entries.
- **VoicePoolAndDirectorAgent**
  - [x] `scripts/voice/audio_splicer.gd`; `scripts/voice/voice_clone_provider.gd`; `scripts/voice/whisper_client.gd`; `scripts/voice/llm_client.gd`.
  - [x] `scripts/autoload/ai_director.gd` foundation: host settings load/save, defaults, helper queries, transcription queue skeleton; full director loop lands in M4.
  - [x] `scripts/autoload/voice_pool_manager.gd` foundation: local dirs/manifests, clip metadata helpers, WAV save/read, chunk transfer scaffolding, pending harvest storage API.
- **UIAndSaveSystemAgent**
  - [x] `scripts/autoload/save_manager.gd` (slots 1â€“3, JSON read/write/list/delete, corrupt-file safe).
  - [x] `scripts/ui/bestiary.gd` (global class scan); `scripts/ui/field_manual.gd`; `scripts/ui/main_menu.gd` (complete primary flow, Host Settings button placeholder wired).
  - [x] `scripts/ui/hud.gd` functional baseline (bars, hotbar, prompts, subtitles, notifications).
- **Verification**
  - [x] `tools/check.ps1` passes: import + check-only + tests + headless boot.

### Milestone 2 â€” Playable Solo Core Loop (Hub â†’ Facility â†’ Airlock â†’ Hub)
**Goal:** one player can host, use all Hub terminals, descend, loot, solve consoles/elevator, reach Airlock, use vending, ready up, and go deeper.
- **Lead**
  - [x] Finish GameSession transitions, elevatorâ†’airlock, airlockâ†’next floor, floor reset, autosave hooks, HUD/UI instantiation, player spawn/restore, remote/console RPC routing; verify solo loop headlessly via test harness (simulate calls).
- **NetworkAndVOIPAgent**
  - [x] Harden NetworkManager roster/profile/meta APIs under solo host; add `tests/test_net.gd`; ensure leave/join errors are surfaced.
- **GameplayAndInventoryAgent**
  - [x] Complete item use (battery, stun baton, motion sensor, keycard, power cell), drop flow, `WorldItem` networked pickup, coop console node, upgrade-aware stats/restore, death/spectator and revive state.
- **LevelAndHubAgent**
  - [x] Complete hub visuals/prompts; facility interactions (elevator insertion/departure, co-op sync + solo fallback, supply caches, objective text, lock/door blockers), airlock terminals geometry.
- **EnemiesAndTrapsAgent**
  - [x] Complete solo-host enemy behaviors (Mimic stalking/attacking, Listener noise chase, Lurker observe/flee/hide/ambush) and all three traps; state sync RPCs; test via `tests/test_enemies.gd`.
- **VoicePoolAndDirectorAgent**
  - [x] Local clip store + calibration clip registration + pending harvest capture; settings UI backend; no live network needed yet. Unit tests in `tests/test_voice.gd`.
- **UIAndSaveSystemAgent**
  - [x] Complete `hub_ui.gd` (mic, locker, meta, manual, descent), `airlock_ui.gd` (vending, ready, override), `field_manual.gd`, `pause_menu.gd`; HUD objective/team/airlock updates; test save manager.
- **Verification**
  - [x] Full check suite passes; scripted solo loop test passes headless; commit.

### Milestone 3 â€” Multiplayer, Proximity VOIP, Radio & Chunked Voice Sync
**Goal:** up to 8 peers share the run; position/state/enemy/trap/facility/airlock state replicates; proximity VOIP + radio work and gate speech correctly.
- **Lead**
  - [x] Host relay/spawn for all roster peers, late join scene sync, restore-on-airlock local states, RPC validation helpers, player leave/disconnect cleanup, run-flow tests.
- **NetworkAndVOIPAgent**
  - [x] Full VoiceService: microphone capture with headless guards, 16 k/16-bit/mono pipeline, VAD, proximity chunks, host relay, 3D receivers, radio PTT/static, calibration recording, speech segmentation/gating + live submit + pending harvest, noise reporting; tests.
- **GameplayAndInventoryAgent**
  - [x] Full PlayerController network sync (submit/relay/apply, interpolation, flags), host damage/heal/hallucinate/grant RPCs, inventory reports, remote proxies, drop/pickup network; ensure no local/remote input leaks.
- **LevelAndHubAgent**
  - [x] Facility RPC handlers + progress sync for consoles/elevator/caches/cells, multi-peer elevator departure check, deterministic node names verified; Airlock UI pacing.
- **EnemiesAndTrapsAgent**
  - [x] Finish enemy/trap network replication, Mimic radio-hijack flag + voice playback RPC + subtitle, Lurker visibility sync, trap event sync; ensure clients never run host AI.
- **VoicePoolAndDirectorAgent**
  - [x] Complete VoicePool chunk upload/download, manifests sync, new-peer sync, pending harvest flush; debug commands; tests.
- **UIAndSaveSystemAgent**
  - [x] Complete `host_settings_ui.gd`, HUD radio/motion/team/subtitle/notification indicators, host override/ready UI, connection error handling.
- **Verification**
  - [x] Check suite passes; two-instance manual/headless protocol test script in `tests/test_net.gd` (where feasible) or simulated RPC unit tests; commit.

### Milestone 3.5 — Art & Atmosphere Overhaul (derelict bunker, darkness, corridors + hero rooms)
**Goal:** replace programmer-art primitives with the Blender-generated art pack and re-art-direct the game as a dark, abandoned underground bunker. User direction: run-down, grey concrete/moss/rusted steel, far less light, small claustrophobic corridors, with a few bigger interesting hero rooms connected to them.
- **ArtAndAssetsAgent**
  - [x] Finalize Blender low-poly `.glb` pack (operator/Mimic, Listener, Lurker, hero props `hero_reactor_turbine` / `hero_culture_tank_broken`, terminals, vending, co-op console, supply cache, elevator arch, blast door/frame, override panel, crates, barrels, lab tank, server rack, lockers, bunk, desk, lights, pipes, vent, tripwire emitter, item models), all integrated with derelict-bunker palette (grey, moss, rusted steel, sparse dying practical lights).
  - [x] `scripts/art/asset_library.gd`, `material_library.gd`, shaders, `ui_theme.gd`, OFL fonts, SVG icons; `tests/test_art.gd`; low-key dark previews judged by image review.
  - [x] `ART_DIRECTION.md` with asset inventory, interface snippets and integration/lighting/corridor guidance.
- **GameplayAndInventoryAgent**
  - [x] `PlayerAvatar` rebuilt from `operator_body.glb` parts (fallback primitives kept): suit tint, four visor styles, crouch/pose, chest-mounted flashlight/lamp, nameplate, backpack/radio indicator; Mimic copies it exactly.
  - [x] `WorldItem` pickups render the `item_<id>.glb` models with glow/bob/label and fallback.
  - [x] First-person body view for the local player (torso/pelvis/legs visible, helmet/visors hidden), **F** toggles the chest-mounted flashlight, and a camera-space right-hand viewmodel (`fp_hand_r.glb`) appears only when the selected slot holds an item, with per-item hold poses and visible use animations (flashlight flick, battery inject, stun baton swing, motion-sensor press, walkie raise/PTT, present for cell/keycard) plus graceful fallbacks.
- **ArtAndAssetsAgent (FP/chest additions)**
  - [x] Move operator lamp to chest (`operator_chest_lamp` + lens) and generate `fp_hand_r.glb` (+ optional `fp_hand_l`), update `ArtLibrary`, manifest, previews, tests and integration notes.
- **EnemiesAndTrapsAgent**
  - [x] Listener/Lurker visuals use `enemy_listener.glb` / `enemy_lurker.glb` with animation/flags preserved; trap visuals use `blast_door`, `override_panel`, `tripwire_emitter`, `vent_grate`; fallback primitives kept.
- **LevelAndHubAgent**
  - [x] Facility: narrow corridors **~2.2–2.4 m wide** with low ~2.8 m ceilings; rooms compact by default, with **2–4 seeded bigger hero rooms per floor** (~14–18 m, some 5–6.5 m tall) featuring hero props/landmarks (reactor hall, broken culture tank chamber, collapsed storage bay, dead control room, freight elevator bay); still deterministic from seed/floor.
  - [x] Lighting: near-black ambient (~0.03–0.07), fog, sparse weak failing fixtures/emergency lights, flashlight-primary; hero rooms get isolated dim pools on landmarks with deep unlit space.
  - [x] Surface Hub / Airlock: dim derelict staging bunker / tight steel hold using bunker materials and kit props; no bright clean sci-fi look. Collision layers/paths/prompts/tests preserved.
- **UIAndSaveSystemAgent**
  - [x] Apply `ArtTheme` (bunker analog theme, fonts, icons, StyleBoxes) to MainMenu, HUD, HubUI, AirlockUI, HostSettingsUI, FieldManualPanel, PauseMenu; improved logo/title art. Keep readability/tests.
- **Lead**
  - [x] Environment/post-process pass (fog, tonemapping, vignette/film grain, low-key lighting), integrate and validate all domain swaps; rerun test_runner, solo probe, MP probe and headless checks.
  - [x] Windowed screenshot review of Main Menu, Hub, Facility corridor + hero room, Airlock, combat/mimic moment; iterate on darkness/readability.
- **Verification**
  - [x] Art assets load (`tests/test_art.gd`), existing 278 runner checks + solo 102 + MP 57 stay green; preview/screenshot review; commit `Milestone 3.5: ...`.

### Milestone 4 â€” Host-Only AI Director, Transcription & Hybrid Voice Engine
**Goal:** contextual gating, Cloudflare Whisper, LLM director, splicing, TTS cloning, Mimic directives work end-to-end when configured and degrade gracefully offline.
- **Lead**
  - [x] Wire AIDirector/Mimic/GameSession subtitles, verify clients never access host settings or external HTTP; integration debug output.
- **NetworkAndVOIPAgent**
  - [x] Finalize earshot/radio gating using live Mimic nodes, VAD noise events, radio playback hooks for Mimic clips, calibration manifest sync; tuning docs.
- **GameplayAndInventoryAgent**
  - [x] Stun/motion sensor/hallucination polish, full heal RPC handling, stat refresh on upgrade changes, avatar flashlight/crouch/dead visual sync.
- **LevelAndHubAgent**
  - [x] Hiding spot quality, lighting darkness balance, hazard scaling verified across floors 1â€“10, generator stress test.
- **EnemiesAndTrapsAgent**
  - [x] Complete Mimic `receive_director_action`, radio hijack window, voice playback via VoicePool clips, proximity/radio selection, targeting; Traps feel/fairness and telegraphs.
- **VoicePoolAndDirectorAgent**
  - [x] Complete AIDirector: gating recheck, Whisper queue/parsing, LLM prompt/validation, heuristic fallback, hybrid spliceâ†’TTS pipeline, generated clip persistence/distribution, host-only guards; tests with mocked responses.
- **UIAndSaveSystemAgent**
  - [x] Subtitles, bestiary entries, host settings test/status helpers, no-key degraded mode messaging, radio/HUD cues.
- **Verification**
  - [x] Check suite passes; mocked director/whisper/splice unit tests pass; commit.

### Milestone 4.5 — Recon Robot Story, Chassis Customization, Recovery Intro & CRT Message Stream
**Goal:** deliver the user's robot story and customization requests in the same derelict-bunker / old-TV theme: players are autonomous recon robots left sealed in Bunker 07 and woken by Surface Command; instructions appear on their screen; first launch plays a Recovery Uplink cutscene; players customize chassis, optic face and paint; all transient messages are borderless green CRT letters typing one-by-one.
- **ArtAndAssetsAgent**
  - [x] Robot redesign of `operator_body` (old military recon robot, exposed servos, flush caged chest lamp, recorder/radio backpack with reels + whip antennas, four CRT optic styles) and robot gripper FP hands.
  - [x] Chassis variants `operator_body_bulwark.glb` / `operator_body_searcher.glb` sharing part names, pivots, 13 parts and identical chest-lamp pivot/lens; `ArtLibrary` variant mapping; `preview_chassis_variants.png`.
- **NetworkAndVOIPAgent**
  - [x] `chassis` profile + roster field (recon/bulwark/searcher), migration/validation/catalog `get_chassis_styles`, host/client sync.
  - [x] Persistent `intro_seen` profile flag with `has_seen_intro()` / `mark_intro_seen()`.
- **GameplayAndInventoryAgent**
  - [x] PlayerAvatar/Mimic/roster live chassis switching + appearance sync; robot FP body/hand/flush chest-lamp integration & tests.
  - [x] `PlayerController.begin_boot_standup()` / `end_boot_standup()` / `is_boot_sequence_active()` camera stand-up hook, locked controls/viewmodel hidden, tests.
  - [x] M4 edge-case fixes (leftover grants dropped, team heal/stats/walkie restore, gameplay suite 357+).
- **UIAndSaveSystemAgent**
  - [x] Story framing: Main Menu "RECON UNIT" / Surface Command text, HUD "SURFACE COMMAND // INSTRUCTION FEED" + unit OSD + command notification plates, death text, Locker "Chassis & Optic Locker" (Chassis / Face-Optics / Paint Job with 3 body previews), modal copy updates.
  - [x] `scripts/ui/intro_cutscene.gd` autoload: first-launch Recovery Uplink cutscene (black → typed command lines → vision returns + stand-up hook → typed Recovery Team messages → Hub), skip, replay button in main menu, `--no-intro`/headless guards, tests/screenshots.
  - [x] Borderless green CRT message stream: HUD notifications/Surface Command directives and subtitles as plain phosphor-green mono letters (no boxes/plates), subtle old-TV scanline/flicker on letters, one-by-one typewriter reveal with blinking cursor, sequential queue, hold/fade; intro cutscene lines use same raw style; tests/screenshots.
- **LevelAndHubAgent**
  - [x] Hub banner/stencils/airlock status copy for Surface Command / recon units / recorder systems / chassis locker; no clipping.
- **Lead**
  - [x] Register `IntroCutscene` autoload in `project.godot`; wire any GameSession callbacks; documentation/story/controls/README refresh; refreshes screenshot gallery; full verification & commit `Milestone 4.5: ...`.

### Milestone 5 â€” Meta-Progression, Save/Load Resume & Endless Scaling
**Goal:** full roguelite loop: Core Data, meta perks, Research upgrades, scrap conversion, save slots, resume at Airlock, next floor, scaling.
- **Lead**
  - [x] Implement Core Data award at airlock, meta/run upgrade bonus consumption, save/load restore flow, active slot selection, autosave, floor progression, max-8 validations, solo/8-player state invariants.
- **NetworkAndVOIPAgent**
  - [x] Meta-progression profile API verified, core data updates UI, profile persists across launches/lobbies; disconnect cleanup tests.
- **GameplayAndInventoryAgent**
  - [x] Apply meta + run bonuses to stats, upgrade refresh, power cell/keycard flows, death/revive/drop edge cases, inventory persistence.
- **LevelAndHubAgent**
  - [x] Multi-floor scaling and deterministic seeds verified across floors 1â€“12, loot distribution, solo/co-op console edge cases, airlock/hub slot displays.
- **EnemiesAndTrapsAgent**
  - [x] Floor scaling per enemy/trap, Mimic dead-voice priority, trap failsafes, balance pass.
- **VoicePoolAndDirectorAgent**
  - [x] Airlock batch harvest + transcription, manifests/transcripts persist across lobbies, generated clips added permanently, storage cleanup/caps.
- **UIAndSaveSystemAgent**
  - [x] Complete meta terminal UI, descent slot list/load UI, vending UI polish, Core Data reward feedback, saved-run display.
- **Verification**
  - [x] Simulated saveâ†’quitâ†’reloadâ†’airlockâ†’next-floor test; check suite; commit.


**Status (landed / verified):** Milestone 5 meta economy, save/resume slots, endless scaling, 8-player cap and retention caps are implemented; balance values were superseded by the lethality retune in Expansion M1 (see below).

### Milestone 6 â€” Experience Polish, Audio/Visual Feedback & UX
- **ArtAndAssetsAgent**
  - [ ] Blender-generated low-poly asset pack under `assets/` (operator/Mimic character, Listener, Lurker, props, terminal/cache/trap/item models, environment kit) with reproducible generation scripts in `tools/art/`.
  - [ ] `scripts/art/asset_library.gd` + `material_library.gd` + `ui_theme.gd` + bundled OFL fonts and SVG icons; graceful fallback to existing primitives when assets are absent.
  - [ ] `ART_DIRECTION.md` (palette, lighting, asset inventory, integration map) and `tests/test_art.gd`; rendered preview contact sheets inspected for quality.
- **Lead**
  - [ ] Coordinate art integration across domain owners (characters, level kit, traps/items, UI theme) after M3/M4/M5 commits; keep all tests green and repo lean.
  - [ ] Menu visual polish (art-directed background, typography, theme), README controls/features, run/manual test notes, version metadata.
- **NetworkAndVOIPAgent**
  - [ ] Network error messaging, reconnect-safe cleanup, transport swap documentation, audio tuning UI hooks (device, VAD threshold).
- **GameplayAndInventoryAgent**
  - [ ] Head bob, footstep audio cues, visor styles, flashlight flicker at low battery, hotbar/swap UX, spectator polish.
- **LevelAndHubAgent**
  - [ ] Lighting/signage/props pass, hub identity, airlock countdown display, emergency lights, visual polish for traps/elevator states.
- **EnemiesAndTrapsAgent**
  - [ ] Procedural audio cues for enemies/traps, attack telegraphs, death/stun feedback, hiding visuals.
- **VoicePoolAndDirectorAgent**
  - [ ] Radio static/verb filters, phantom whisper generation, volume caps, graceful no-key/no-mic messaging, richer heuristic lines.
- **UIAndSaveSystemAgent**
  - [ ] Full layout polish, control help overlay, tooltips, error toasts, menu backgrounds, consistent panel styling, pause menu.
- **Verification**
  - [ ] Check suite + boot smoke + visual sanity via windowed run if available; commit.

### Milestone 6.5 — Complete Sound Design & Final Asset Completion Pass (No Placeholders Left)
**Goal:** finish the game's presentation to a complete, cohesive standard: replace every remaining procedural/placeholder sound and visual asset with purpose-made assets, wire a full audio bed and SFX feedback layer, and remove leftover primitive fillers from normal play. All assets remain procedurally generated/source-controlled in-repo (no external downloads beyond already-bundled OFL fonts), headless-safe, and true to the derelict Cold-War bunker + old-TV/analog theme. A **placeholder audit** is part of the milestone exit criteria.
- **Floating-tag cleanup (user-directed; DONE in M5/M1 commit ? kept here as final-pass verification):** remove all world-space floating text labels/tags — enemy/player/Mimic nameplates, item labels, co-op console labels/hints, supply-cache text, facility elevator/override/hint labels — keeping floating console tags only for the Hub and Airlock terminals/mainframe, environmental wall signage, and all HUD prompts/subtitles/notifications. (Gameplay/Enemies/Level may land this earlier if already in flight; verify in the final polish pass.)
- **Animation Pass (user-directed; no more gliding — grounded locomotion & moving-world polish)**
  - **ArtAndAssetsAgent:** split creature/robot model parts into animation-friendly named nodes with proper joint pivots (operator already has torso/pelvis/legs/arms/helmet/backpack; Watcher → separate leg/arm/claw/head nodes; new Tympanum Listener → articulated hind legs, folded forelimb sets, ear-dish petals/barbels, tail; Lurker → separate multi-jointed legs + body/eye cluster). Export movable parts for traps too (blast-door bolts/slab guides, tripwire emitter rotors/caps, vent louvers). Add `scripts/art/rig_animator.gd` (or equivalent) deterministic procedural gait helpers (phase-driven sine joint swing, foot-plant IK-like weight shift, bob, turn lean, idle sway) usable by Gameplay and Enemies; tests/previews for part hierarchies + pivots.
  - **GameplayAndInventoryAgent:** replace sliding robot bodies with full locomotion animation — walk/sprint/crouch stride cycles with alternating leg swing, arm swing, pelvis bob and torso lean, speed/acceleration/turn lean, idle servo breathing, crouch posture transitions, footstep sync to foot-plant phase (noise already exists), first-person body bob/crouch lean matching, boot stand-up/death/dismember transitions, remote proxies driven by replicated speed/state so they do not slide; Mimic mirrors the copied player's robot gait + lamp/radio/idle behaviour exactly.
  - **EnemiesAndTrapsAgent:** eliminate gliding for every monster: speed-driven procedural gait cycles/limb swings/body bob/foot-plant steps using the new pivots (Listener Tympanum hunched lurching taloned gait + ear-dish quiver + claw unfurl; Watcher stalking stride with head/eye tracking + lunges; Lurker skittering multi-leg gait with eye-cluster lead; Mimic exact copied humanoid gait while disguised, distinct broken/splayed motion in special states); full state animations for idle, patrol, investigate, wind-up, attack, recover, stun, lose-target, feeding/dismemberment, death/despawn; sync phase/speed/state in enemy state RPC so clients do not slide under interpolation; animation-event hooks for future SFX (footstep, claw swipe, latch). Traps: animated lockdown bolts/door slide/slam/vibration, laser emitter arm/beam pulse/alarm flash, vent louvers opening + gas burst/close. Everything deterministic/headless-safe/tests.
  - **LevelAndHubAgent:** animate interactables/ambience where visible: elevator arch rings/doors/hatch movement, CoopConsole button presses/screen activity, supply cache lid/spring settle, hub mainframe tape reels spinning + tiny LED chaser + dish/generator idle motion, ceiling lamp flicker patterns, subtle drifting dust/moss/puddle ripples/steam — all cheap, deterministic, headless-safe.
  - **UIAndSaveSystemAgent:** reinforce motion/feedback consistency — item use/equip micro-animations, cutscene/static transitions, typewriter cursor blink, modal open/close CRT power on/off, hotbar pulse on pickup/use (subtle); no heavy screen effects.
  - **Network / VoiceAI / Lead:** ensure replicated enemy speed/state/anim-phase bits fit existing RPCs/payload budgets (no per-frame oversize packets), interpolation suppresses foot-skate, pause/UI/scene transitions reset animation phases, tests + windowed video/screenshot checks confirm monsters never glide (motion only advances with stride/foot plant).

- **ArtAndAssetsAgent**
  - [x] Expand `tools/art/build_audio.py` (or new generators) into a complete original sound pack under `assets/audio/`: footsteps (walk/sprint/crouch/metal/concrete, 4+ variations), land/jump-less gear shift, robot servo whirr, pickup/pop, item equip/switch, chest-lamp toggle click, flashlight hum, battery pack inject, stun baton swing/zap, motion sensor arm/ping, walkie power-on/off + PTT click/squelch, radio static loop, keycard swipe/read beep, power cell insert, console sync confirm/error, supply cache latch/open, elevator motor/arrival/door, blast-door slam/hydraulic open/hack progress/override, laser tripwire hum/alarm/cooldown, ghostly hallucination whisper bed, Mimic chassis creak/lunge, Listener sonar clicks/ear twitch/attack, Lurker skitter/hiss/attack, enemy hit/stun/death/power-down, robot chassis death/reboot, UI hover/click/confirm/error/typing tick/Open-Close CRT power.
  - [x] Zone ambience + sparse tension beds: Hub bunker hum (recorder/lift), Facility corridor ventilation/drips/distant metal groans/electrical buzz, hero-room low drones, Airlock pressurised hold hum/beacon ticks, chase/tension stinger and airlock relief bed; all subtle loops with clean loop points and sensible low volumes.
  - [x] `scripts/art/audio_library.gd` extended into the single audio registry (`stream(id)`, `play_one_shot(...)`, `play_loop(...)`, categories/volumes, loop-safe flags); update manifest/docs/previews. Optional final Blender polish where visible primitive/filler geometry remains (e.g., remaining placeholder props, improved VFX meshes for gas/sparks/dust, optional idle limb animation frames or procedural secondary motion guidance).
  - [x] `tests/test_art.gd`: every sound id exists, valid PCM WAV, duration/peak/RMS sanity, loops flagged, registry resolves all ids, docs match inventory.
- **NetworkAndVOIPAgent**
  - [x] Hook radio/walkie SFX cues to VoiceService events: PTT key/unkey click, radio static burst on channel open, squelch on receive, walkie power toggle/dead-battery beep, radio hijack static swells; keep VOIP playback untouched, headless-safe; tests.
- **GameplayAndInventoryAgent**
  - [x] Replace remaining procedural/absent player & item feedback with AudioLibrary cues: footsteps by surface/speed/crouch, viewmodel equip/swing/use per item, chest lamp toggle + low-battery flicker, battery pack inject, motion sensor arm/ping, keycard/power cell handling, robot hurt/stun/death/reboot, footstep-noise sync unchanged; ensure audio only local/owner-side (no duplicate remote sounds), add audio-event tests.
- **LevelAndHubAgent**
  - [x] Wire zone ambience loops + positional SFX: Hub hum/terminal beeps/lift ready, corridor ambience and flickering lamp buzz, hero-room drones, Airlock hum/beacon/hatch; console/elevator/cache/security sounds; add/position AudioStreamPlayer3D/loop nodes with low volumes; dispose cleanly on scene change. Final visual polish for any remaining placeholder/filler geometry in Hub/Airlock/facility rooms.
- **EnemiesAndTrapsAgent**
  - [x] Give Listener, Lurker, Mimic and all traps their own AudioLibrary cues (vocal/attack/hurt/stun/death, skitter/ear/sonar, blast door/laser/vent), positionally attenuated where appropriate and gated for host vs all peers as designed; remove old generic beeps. Replace any primitive fallback geometry that shows in normal play; verify bestiary text stays current.
- **VoicePoolAndDirectorAgent**
  - [x] Ensure Director/Mimic speech events layer cleanly with the new SFX/ambience (no clipping/overpowering), optional radio-hijack squelch/click cue hooks (through VoiceService), keep voice pool playback unchanged; verify no client-side AI/external calls remain.
- **UIAndSaveSystemAgent**
  - [x] Add subtle UI SFX via AudioLibrary: button hover/click, confirm/error, modal open/close CRT power chirp, typewriter tick for green messages/cutscene (rate-limited, quiet), ready-check confirm; volume balanced below gameplay; skip/finish stops cues. Replace any remaining drawn filler icons/previews with final assets; refresh styled windows/screens.
- **Lead**
  - [x] Establish audio bus layout (`Master → Music/Ambience → SFX → Voice/Radio → UI`, limiter on Master) in `project.godot`/runtime setup; single AudioLibrary source of truth; avoid duplicate playback; headless-safe guards; volume defaults/settings if simple; update README/ART_DIRECTION audio matrix.
  - [x] **Placeholder audit:** scan levels/hub/airlock/enemies/traps/player/UI for remaining primitive fallback-only visuals or generic procedural beeps in normal play, log each and replace or explicitly accept with reason in `ART_DIRECTION.md`; refresh `assets/previews/` + `screenshots/index.html`; run full `tools/check.ps1` (test runner, art/audio tests, solo 102, MP 59/5, boot) and commit `Milestone 6.5: ...`.
- **Verification**
  - [x] All art/audio tests green; full pipeline green; no missing SoundID calls in logs; audible sanity in windowed run (boot cutscene, hub, corridor, facility, airlock, combat); final screenshots/README reflect the completed presentation.

### Milestone 6.5 - Playtest-driven extensions (landed with M6.5, verified)
- **True darkness (user playtest feedback):** facility ambient 0.0035, fog light 0.012 / density 0.072, dark background, glow 0.18/0.45/0.02 threshold 1.15, corridor ceiling lenses 0.014/0.028 emissive, **zero corridor live lights** (`CorrDyingLight` removed), special-room doorway glow strips replaced with non-emissive paint; every floor has at least one ordinary unlit room. Lamp-off corridor captures: mean luminance <= 0.0004, p99 0, no readable doorway/wall/ceiling outlines; lamp-on keeps the tight 22 degree beam. Tests in `test_level.gd`/`test_facility_generator` enforce it.
- **The Gloam (user-requested fifth monster):** Art `enemy_gloam.glb` (15,610 tris, 14-node rig, dark matte palette, E_Gloam eyes 0.15 base, previews `preview_gloam.png` + 4-monster lineup) + 6 Gloam WAVs; Enemies `scripts/enemies/gloam_enemy.gd` (wander -> relentless stalk -> 55 dmg claw, dark blend + replicated lamp reveal flag 32, gait/attack/stun/death animations, bestiary, SFX via ActorSfx); Level dynamic spawn + 5-kind roster `clampi(5 + floor/2, 5, 10)`; UI bestiary auto-discovers; Lead test_runner updated.
- **Animation pass:** Art Phase A articulated rigs for Listener/Watcher/Lurker/operators/traps/hub mechanisms + `RigAnimator`; Gameplay robot locomotion (walk/sprint/crouch/idle, remote + Mimic auto-gait, dismemberment nested limbs); Enemies distance-driven gait + synced gait RPC + state poses for all monsters + trap animations; Level hub/facility/airlock mechanisms (`world_anim.gd`); UI CRT motion polish. No gliding.
- **Audio pass:** 129 WAVs/15 loop-safe (5.8 MB) + ArtAudio registry with category/bus routing; buses `Master` limiter <- Music/Ambience/SFX/UI/Voice <- VOIP/Radio; cues wired for player/items (PlayerAudio), network PTT/static/squelch/hijack, UI, Level ambience/spatial events, Enemies monsters/traps (ActorSfx); VoicePool/Director layering audit. Voice cloning + emotion/intent labeling deferred to Expansion M2 (user request).

### Post-6.5 - HUD Declutter, In-World Info Screens, Lamp Battery Dimming & Console Physics (user-directed; COMPLETE)
- [x] **HUD declutter (UI):** removed top-left instruction plate (`ZonePanel`), top-right resources (`ResourcesPanel`) and bottom-left vitals/controls (`VitalsPanel`/`ControlsHint`); top-left vector chassis damage diagram (`HUDRoot/BodyStatus`, `CHASSIS nn%`, intact/light/heavy/critical/dead, pure visual from health); slim contextual stamina bar above hotbar (hidden when full/unused, stays while below full, fades 3 s after full/inactive, pause freezes, death hides); no HUD battery display/flash. Kept hotbar/walkie charge chip, prompts, subtitles, notifications (moved up to y=74), squad panel, motion radar, airlock banner/autosave, damage/hallucination/death overlays. UI suite 1,017; runner 317.
- [x] **In-world screens replacing moved HUD info (Level):** `HubBriefingScreen` 7.0x1.84 m CRT with full controls + `DESCENT PROTOCOL` mission, `HubResourceBoard` 3.4x1.84 m CRT (Research/Scrap/Core Data), `AirlockResourceScreen` 2.15x1.60 m CRT; live updates via `InfoScreenLink` on `economy_changed`/`profile_updated` + 0.35 s poll fallback; wall-mounted, no lights/colliders added; label policy Hub 33 / facility 0 / Airlock 13. Level suite 8,113.
- [x] **Chest-lamp battery dimming (Gameplay):** `PlayerController.lamp_power_for_ratio(ratio)=pow(clamp(ratio,0,1),0.85)`; local SpotLight energy 4.1*power, beam cone strength, lens/warm/fp emissives scale monotonically; 0% -> off/dark; Battery Pack restores instantly; light range/angle/AI detection unchanged; remote proxies dim from synced `battery_ratio` via `PlayerAvatar.set_lamp_power`; Mimic dimming parity via copied target's battery ratio in disguise payload + reliable `"lamp"` event `power`; Gameplay suite 851, Enemies 550 unit + 63 facility.
- [x] **Console physics (user bug "consolses have no physics"):** `SolidBody` StaticBody3D layer `WORLD|INTERACT` (3), mask 0, child of each interactable so movement is blocked while the interaction ray resolves to the console/prompt. Boxes: `terminal_hub` 1.14x1.92x0.80, `terminal_vending` 1.12x1.98x0.82, `override_panel`-on-post 0.78x1.94x0.50, `SupplyCache` 1.12x0.88x0.94, `CoopConsole` 1.10x1.48x0.86, blast-door `OverridePanel` 0.54x1.92x0.80 (ConsoleRig-local axes). Shared helper `scripts/level/interact_solid.gd`; spawn-ring/pod/cache clearance verified; real player movement + ray prompt/hack tests added.
- [x] **Footstep rework (user feedback "walking makes a super loud noise... mechanical sound like feet hitting the metal below, changing depending on the ground"):** Art rebuilt all 16 footstep WAVs as tight quiet mechanical taps + added `footstep_water_1..4` (pack 129 -> **133 ids**, footsteps **16 -> 20**, 15 loop-safe; other 113 WAVs byte-identical); `Level`: `scripts/level/surface_query.gd` + `Facility.get_surface_at(world_pos)` / `get_surface_zones()` recorded from actual generated puddles (radius x0.9, 2/room + 2/hero + 1-2/corridor), corridor centre drain strips (half-width 0.19 m) -> metal, hero rooms `reactor_hall`/`lift_bay` -> metal, `specimen_chamber`/`collapsed_storage`/`control_archive`/standard -> concrete; precedence water > metal > concrete, determinism unchanged; `Gameplay`: `PlayerAudio` water surface + trims concrete -18/-13/-25, metal -15.5/-12/-23, water -15/-11.5/-23 dB, servo -34/-30 dB, gear shift -18 dB, `STEP_MIN_INTERVAL=0.10 s` rate guard, `PlayerController._footstep_surface()` queries facility provider per footstep; hub/airlock always metal. Tests: Art **4,308** (+172 footstep checks incl. no-boom energy/timbral uniqueness), Level **8,147** (+34 surface checks), Gameplay **865** (+14), runner **318**, solo 103, MP 59+5, full check.ps1 green.
- [x] **One-file auto-updating launcher (user request):** `tools/launcher/Launcher.cs` (C# WinForms, compiled with .NET Framework csc to `launcher/EchoDescentLauncher.exe` ~25 KB): reads hosted `manifest.json`, compares `build_id` with `%LOCALAPPDATA%\EchoDescent\state.json`, downloads ZIP with progress, verifies SHA-256, extracts staging, atomic folder swap with restore-on-failure, writes state, launches installed/updated `EchoDescent.exe`; offline fallback starts installed build; `--manifest/--state-dir/--game-dir/--force/--check/--no-launch/--silent` + `launcher_config.txt`. `tools/launcher/build_release.ps1` uses `godot --export-pack "Windows Desktop"` (`export_presets.cfg`; no templates) to build `EchoDescent.pck` (~28 MB), copies portable Godot runtime as `EchoDescent.exe`, zips `EchoDescent-<Version>.zip` + writes `manifest.json` (version/build_id/url/sha256/size/exe/args/notes). `build_launcher.ps1 -ManifestUrl` embeds the manifest URL. Repo `i-like-toast-with-peanut-butter/echo-descent` (public) hosts source + `updates/manifest.json` + release ZIP; manifest URL `https://raw.githubusercontent.com/i-like-toast-with-peanut-butter/echo-descent/main/updates/manifest.json`. End-to-end dummy v1 install -> up-to-date -> v2 update+launch tested; real release package tested with launcher. Docs `launcher/README.md`.
- [x] **UPnP automatic internet hosting + host join-address HUD (user priority):** `scripts/net/upnp_mapper.gd` (`UpnpMapper.discover_and_map(port, timeout_ms=1500)` / `remove_mapping` / `classify_external_ip`, Godot built-in `UPNP`, CGNAT/private detection, gateway fallback, safe no-UPnP/headless); `NetworkManager` auto-starts mapping in a worker thread after `host_game` (non-blocking), state `idle/pending/ready/failed` (`get_upnp_status()`/`get_host_join_info()`, `upnp_status_changed`, `get_lan_ip()`, test hooks fake mapper), maps external=internal=port UDP with description "Echo Descent", cleanup on leave/new host/exit, handles CGNAT/no-external-IP/errors. HUD `HostJoinPanel` top-right while hosting: pending `HOSTING UDP n / REQUESTING ROUTER PORT (UPnP)? / LAN ip:port`; ready **`FRIEND JOINS / PUBLIC ip:port / UPnP PORT MAPPED`** + `COPY IP` button/F9 + LAN; failed `UPnP UNAVAILABLE` (+ `ISP NAT DETECTED` for CGNAT, LAN + COPY LAN IP). One green toast per transition (not repeated on scene change). MainMenu host hint/status updated. Tests: test_net fake-mapper tests all pass, UI **1,045** (+28), runner **319**, solo 103, MP 59+5.
- [x] **First-person crouch clearance fix:** FP body crouch drop deepened (`FP_CROUCH_EXTRA_DROP=0.38` -> total 0.80 m, lean -8 deg) and body blend synchronized with camera eye progress via `PlayerAvatar.set_fp_crouch_blend()` so no snapping/clipping during crouch/stand-up; tests assert >=14 cm vertex clearance and no AABB containment every frame; windowed captures confirm clean crouch view + chest lamp framed when looking down. Remote/Mimic full-body crouch unchanged. Gameplay **877**.
- [x] **Dead-ventilation ambience + even quieter footsteps:** 5 in-game ambience loops (`amb_hub_hum_loop`, `amb_corridor_loop`, `amb_hero_drone_loop`, `amb_airlock_hum_loop`, `amb_airlock_relief_loop`) rebuilt with no air/hiss/fan/noise layers (pure tonal/electrical/ticks; high-band noise at numeric floor); `boot_fan_spinup` boot-only and the only fan sound. Footstep trims lowered again: concrete walk -24 / sprint -18 / crouch -31 dB; metal -21/-16.5/-29; water -20.5/-16/-29; servo -40/-36; gear shift -24. Art **4,449** (incl. 57 dead-ventilation checks), Gameplay **877**.
- [x] **Verification (post-6.5 HUD/console pass):** full `tools/check.ps1` green (runner 317, solo 103, MP 59+5, boot); art 4,077, level 8,113, gameplay 851, UI 1,017, enemies 550+63, voice 570/441; gallery 43 images.
- [x] **Private Tailscale friends pack (user request):** `NetworkManager` parses private launcher user args `--tailnet-host/--tailnet-port` (validated, last-wins; `get_tailnet_host/port/address`, `is_tailnet_configured`, `set_tailnet_for_tests`; nothing persisted/committed, test_net tailnet tests pass). MainMenu prefills Join IP/port + host port and shows `Tailnet host preconfigured (...) - just click JOIN GAME.`; HUD `HostJoinPanel` shows `TAILNET <host>:<port>` in pending/ready/failed, copies tailnet host via `COPY TAILNET IP`/F9, and calm UpnP-unavailable wording when tailnet is configured. Lead: `tools/launcher/Launcher.cs`/`build_launcher.ps1` accept private `-TailnetHost/-TailnetPort` and pass `-- --tailnet-host=... --tailnet-port=...` on every game launch; `tools/launcher/build_friends_zip.ps1` + ignored `friends_config.local.json` bundle official Tailscale installer + friend-only launcher + START-HERE into gitignored `dist/friends/EchoDescent-Tailscale-Friends.zip`; generic public launcher stays IP-free; actual tailnet IP never in tracked files/GitHub. UI suite **1,065**, runner **319**, solo 103, MP 59+5, full check.ps1 green.
- [x] **Release v2026.12.28.3:** published update with tailnet support/UI; friend-only Tailscale ZIP built and tested; existing launchers auto-update.
- [x] **Dead spectating + dead-only voice channel + emergency squad reboot (user request):** when the local chassis dies it leaves the body camera and follows a living squadmate with a top-level `SpectatorCamera` + `AudioListener3D` in a collision-safe third-person orbit (`SPECTATE_DISTANCE 3.4`, pivot height 1.45, wall raycast pulls in with 0.22 margin, pitch clamp -1.15..1.05); `A`/`D`, Left/Right or Mouse Wheel cycle living targets, Mouse orbits, Esc opens the pause/settings menu; target death auto-switches to the next living unit and no living unit restores the body camera (`NO LIVING UNITS ? AWAITING EMERGENCY REBOOT`). HUD `DeathOverlay` redesigned as a light tint + top `UNIT LOST` header + bottom `DeathInfoPanel` (spectate name/unit index, controls, `DEAD CHANNEL` line, reboot countdown, unit-lost notes; drawn above all HUD plates). `VoiceService` adds `CHANNEL_DEAD = 2`: dead local context routes VAD/PTT frames to a dry non-spatial dead-only channel (dead PTT via `set_dead_ptt`/hold `V`), suppresses proximity/radio/noise/segmenter/Mimic harvesting, living receivers drop dead chunks (`dead_chunks_unheard`), dead receivers play them, host relays; `_rx_dead` cleaned on revive/scene exit. Host `GameSession` squad reboot: when every roster entry is dead during a run, 5 s synced countdown (`squad_respawn_pending/remaining`, `_rpc_squad_respawn_state`) then `_host_squad_respawn` revives everyone at their spawn ring with 50 HP / 50 battery / default walkie kit, dropped items stay in world, roster broadcasts alive once via `NetworkManager.set_all_players_alive`; cancelled if anyone revives/joins. Tests: gameplay +11 (888), solo probe +5 (108), MP +7 host / 66 + client 5, UI +10 (1,075).
- [x] **Audio & input settings menu (user request):** new `SettingsManager` autoload (after VoiceService): Master/Music/Ambience/SFX/Voice/UI linear volumes (AudioServer dB, 0 -> -80 dB), mic input gain `-24..+24 dB` (VoiceService `mic_input_gain_db`, applied pre-RMS/VAD in every 16 kHz frame, clamped), mic VAD sensitivity `-70..-20 dB` (VoiceService `vad_threshold_db`), mouse look sensitivity `0.25..3.0x` (PlayerController `_look_sensitivity`); persisted to `user://settings.cfg`, defaults/clamps/corrupt safety, `reset_defaults`, snapshot API. New reusable `SettingsMenu` (`scripts/ui/settings_menu.gd`) with sliders/value labels/Reset/Close; PauseMenu gets `SETTINGS` button + `SettingsPanel` (mutually exclusive with Controls, 660x592 fits 720p); MainMenu gets `AUDIO & INPUT SETTINGS` button + modal `SettingsOverlay` (Esc closes). Tests `tests/test_settings.gd` 229 pass (wired into test_runner -> 323).
- [x] **Dead-voice channel + mic gain in VoiceService (tests `tests/test_voice.gd`):** `mic_input_gain_db` setter/getter, gain before VAD/chunking/segmentation, dead-channel routing/validation/relay/dead-only playback, `get_dead_voice_state()`, stats keys `mic_input_gain_db`, `dead_chunks_sent/played/unheard`, `dead_ptt`, `dead_channel_active`; voice standalone 622 / sync 493 pass.
- [x] **Mimic voice-only (user: "mimic talks via chat and not voice ... remove the chat because we only use voice"):** removed Mimic `_host_show_subtitle` + subtitle_shown/net_show_subtitle emission from `receive_director_action` (Mimic director lines are voice-only; no chat/subtitle fallback; HUD subtitle system remains for system captions/tests). Added Cloudflare Workers AI TTS provider `tts_provider = cloudflare` in `VoiceCloneProvider` (Deepgram Aura-2 `@cf/deepgram/aura-2-en`, linear16 WAV 16 kHz, deterministic speaker per `voice_uuid`, raw WAV / JSON envelope / Cloudflare errors array support; no preflight) + `AIDirector.sanitize_settings` accepts cloudflare; Host Settings TTS dropdown adds "Cloudflare Workers AI (Aura-2 TTS)" and voice-only copy. Host resolved config switched to Cloudflare LLM (OpenAI-compatible `.../accounts/<acct>/ai/v1`, model `@cf/meta/llama-3.3-70b-instruct-fp8-fast`, token = Cloudflare token; previous opencode endpoint returned HTTP 402) + Cloudflare TTS; live headless host run confirmed LLM ok -> TTS ok -> generated clip -> Mimic `voice clip dispatched` (bytes 69162 / 35882). Tests: `test_enemies` expectations updated to voice-only (unit 564 / facility 63), test_voice +8 Cloudflare checks (622 standalone / 493 sync).
- [x] **AI call diagnostic logger + live Host Settings viewer (user request):** `AIDirector` logs every pipeline step to `user://ai_director_log.txt` (ring 240, file rotation >384 KiB, line cap 320, `[AI]` stdout), `log_ai_event/get_recent_log/get_ai_log_path/clear_ai_log/get_ai_diagnostics/get_config_summary/ai_log_appended`; secret redaction for API keys/tokens/Bearer/Authorization/query secrets + sanitized URLs + masked account id (`<acct>`). Instruments SESSION/SETTINGS summaries, floor_enter, trigger/skip, decide/heuristic/llm_fallback/action, LLM_CALL/RESULT/REJECT, splice hit/miss/generated, TTS_CALL/RESULT, VOICE_READY/no_audio, MIMIC_PICK/deliver_fail/deliver_ok, Whisper queue/call/result/retry/live gating/airlock harvest; Mimic logs accepted/rejected actions + clip dispatch bytes. `HostSettingsUI` adds live `AiLogPanel` (`AiLogText`, `AiLogRefreshButton`, `AiLogClearButton`, `AiLogPathLabel`, 0.5 s poll, last 14 lines); modal still fits 720p. Tests `tests/test_ai_log.gd/.tscn` **73 pass** (also added to `tools/check.ps1` stage 3b).
- [x] **Airlock Elevator hide room (user: "airlock vent/elevator is now just a doorframe and not a room where you can hide"):** facility `LiftHideRoom` built around the elevator arch (5.6 m wide x 4.4 m deep x 3.5 m high interior; 2.8 half width, front z -2.0, back z 2.4, 3.3 m x 2.95 m open front facing the approach; 7 world-layer box colliders on one `LiftRoomBody` StaticBody3D for left/right/back walls, roof, front pillars + header; dirty concrete/rust steel visuals, threshold strip, no new lights). API `has_lift_hide_room()`, `get_lift_room_bounds()`, `is_point_in_lift_room(world_pos)`. `BaseEnemy._is_player_in_lift_hide_room` + `_is_player_alive` hides players inside from all enemy perception/targeting/attacks (Watcher/Gloam/Lurker/Mimic/Listener noise), stepping out re-enables targeting; player alive/roster/AIDirector state unchanged. Tests: level 8,232 (+85) + lift physics probe 16 pass; enemies unit 564 (+14)/facility 63; solo/MP elevator flow still pass.
- [x] **Docs/tests final for this batch:** README updated (settings, dead spectate/dead channel/reboot, lift hide room, Cloudflare TTS/LLM, voice-only Mimic, AI call log, user data paths, counts). Suite counts: runner **323**, AI log **73**, gameplay **888**, UI **1,075**, voice **622 standalone / 493 sync**, enemies **564 unit / 63 facility**, level **8,232 + 16**, settings **229**, art **4,449**, net standalone all pass, solo probe **108**, MP host **66** + client **5**, full `tools/check.ps1` **VERIFICATION PASSED**.
- [x] **OpenCode Go LLM support (user: "input the opencode api key i saved inside to fix it so we can use it"):** OpenCode desktop stores an OAuth login token (not an API key) in `%USERPROFILE%\.local\share\opencode\opencode.db` (`credential` table, integration `opencode`, active). `LLMClient` now detects `opencode.ai`/subdomain endpoints (`is_opencode_endpoint`), builds headers via `build_headers` and adds `x-opencode-session: ses_<random>` (stable per process, or settings `llm_session_id` sanitized) because `opencode-go/*` subscription models return `400 MissingSessionID` without it. Host `host_settings.cfg` LLM switched to endpoint `https://opencode.ai/inference/openai/v1`, model `opencode-go/deepseek-v4.1-flash`, Bearer = saved OpenCode access token; Cloudflare TTS/Whisper left untouched. Findings: plain OpenCode API `deepseek-v4.1-flash` returns HTTP 402 (balance empty; billed separately from Go), free models return HTTP 429 FreeUsageLimitError; `opencode-go/*` models with the session header work. Verified: direct `LLMClient.complete` -> `llm_ok=true` (~1.1 s, JSON action) and live headless host run -> `[LLM_RESULT] ok=true` -> `[TTS_RESULT] ok=true` (Cloudflare Aura-2, 4.08 s WAV, 130,602 B clip) -> Mimic `voice_plays=1`, `subtitles=0`, `RESULT=PASS`. Tests: voice **627 standalone / 498 sync** (+5 LLM header/OpenCode endpoint checks), full `tools/check.ps1` **VERIFICATION PASSED** (runner 323, AI log 73, solo 108, MP 66+5). Docs README updated.
- [x] **Release v2026.12.28.5:** code commit `e18833c`; release id 501567051 at https://github.com/i-like-toast-with-peanut-butter/echo-descent/releases/tag/v2026.12.28.5 with `EchoDescent-2026.12.28.5.zip` (85,573,767 B, sha256 `09a4574ffa78cb271d49f22cbfaa694a577d3bb0e44fe771600fb5e960e8d1d0`) + manifest; `updates/manifest.json` on main serves `.5`.


### Mimic Ascendant Expansion (post-6.5, user-directed; builds on existing Mimic/Director/VoicePool)

**Confirmed design calls:** keep the hand viewmodel for active tools (Walkie-Talkie, Stun Baton, Battery Pack, Motion Sensor, Power Cell, Keycard) and remove only the handheld Flashlight item/pose; keep the Listener strictly acoustic/noise-only and apply chest-lamp visual detection only to sighted enemies (Lurker and Mimic). Map prompt names to our architecture: extend `mimic_enemy.gd`, `ai_director.gd` + `voice_pool_manager.gd`, load True Form via `ArtLibrary`/GLB (no extra `.tscn`/`.blend` committed), index voice cache by persistent `player_uuid`.

#### Expansion M1 — Flashlight Removal & Chest-Lamp Cone / Sway
- **ArtAndAssetsAgent**
  - [x] Remove `item_flashlight.glb` from the active item pack/manifest/previews/tests (items become 8: walkie, battery, power cell, keycard, stun baton, motion sensor, research data, scrap).
  - [x] Add `scripts/art/fx_library.gd` (`ArtFx`) + soft additive `chest_lamp_cone` shader/helper: subtle warm cone/beam mesh following the lamp `-Z`, adjustable length/angle/energy, depth-softened, no shadows, graceful fallback; tests for cone construction/toggle.
- **GameplayAndInventoryAgent**
  - [x] Delete handheld `flashlight` item from `ItemDatabase`, starter/default kit (`[walkie_talkie, null, null, null]`), inventory use logic, hotbar pose & use animation (`VM_*` flashlight case); legacy saves with `flashlight` entries sanitize/drop cleanly. Keep `F` as the sole chest-lamp toggle; keep hand viewmodel/poses/animations for all remaining items.
  - [x] Chest lamp becomes the sole personal light: `PlayerAvatar`/local `PlayerController` attach the additive cone to the chest lamp, toggle with lamp on/off/battery, sync on remote proxies and Mimic; local beam driven by a smoothed/swayed aim with pitch clamping (subtle body sway/lag, crouch/movement influence) instead of rigid camera attachment. Lens/bezel stays flush; FP body/glove/textures unchanged.
  - [x] Tests: item DB 8 items, default kit, no flashlight pose/use, legacy inventory cleanup, cone on/off with lamp/battery, pitch clamp/sway smoothing deterministic, remote/Mimic cone sync; update gameplay suite counts green.
- **EnemiesAndTrapsAgent**
  - [x] Mimic chest-lamp parity: disguised Mimic uses the chest lamp + cone (no handheld light), toggles it by AI state, drains its own lamp battery like a player, and copies/tracks target lamp behavior for disguise parity where appropriate; Lurker remains chest-lamp-light reactive; Mimic shows increased awareness of lamp-lit players (sighted-enemy detection only); **Listener stays noise-only** (no lamp detection).
  - [x] Tests for Mimic lamp state/cone/drain/awareness and unchanged Listener noise-only behavior.
- **UIAndSaveSystemAgent**
  - [x] Remove flashlight from hotbar/item icon mapping, starter-kit text, controls copy if any, and tests; update item-related UI/screenshot references; ensure "F Toggle chest lamp" labels remain.
- **Lead**
  - [x] Update `GameSession.DEFAULT_INVENTORY` + emergency kit (walkie only + empties), legacy save cleanup, solo/MP probes starting-kit/restore assertions, test_runner item checks/README/ROADMAP; full pipeline + refreshed screenshots; commit `Expansion M1: ...`.

**Landed with M5 + Expansion M1 (extensions beyond the checklist):**
- The eyeless humanoid Listener draft was rejected and replaced by the original non-humanoid **Tympanum** acoustic predator (`tools/art/assets_listener.py`, `enemy_listener.glb`, 14,864 tris; nodes `Listener_Body`, `Listener_Claws`, `Listener_Ears`, `Listener_SonarGlow`; ear/sonar pivot `(0, 1.24, -0.44)`; zero eyes/materials).
- **Watcher** enemy added (new `scripts/enemies/watcher_enemy.gd`, recycled old eyed asset as `enemy_watcher.glb`); enemy roster expanded to 4 kinds with count `clampi(4 + floor/2, 4, 10)`.
- **Lethality retune:** Mimic 40 dmg + isolated execution, Watcher 52 dmg, Lurker 35 dmg + hidden ambush execution, Listener lethal strike + 8 s feeding with player robot dismemberment, tripwire 50 + 5/floor cap 85 and 7 s cooldown, spawn grace 7 s.
- **Hub rework:** 5 m round old mainframe/server centerpiece (`hub_round_computer.glb`) replacing the pedestal/beacon/neon rings; ceiling junction, cable trunks, hazard paint, colliders and 8 spawns at radius 5.2 m.
- **Corridor near-black lighting** + focused 22? chest-lamp beam; **ground-resting loot** with no float/glow; **floating-tag cleanup** (only Hub/Airlock console tags + environmental signage remain; all facility/enemy/player/Mimic/item/co-op-console/cache/trap labels removed).
- New website captures in `screenshots/` (Hub mainframe, Tympanum/Watcher/Lurker/Mimic dark/lit pairs, chest-lamp corridor, ground loot) and refreshed previews.

#### Expansion M2 — Intent-Tagged Voice Cache, Pre-Generation & Live Backpack Telemetry
- **VoicePoolAndDirectorAgent / NetworkAndVoiceAI**
  - [ ] Host-only intent index `(player_uuid, intent_tag)` over permanent VoicePool clips (`greeting`, `lure`, `warning`, `console`, `item_found`, `panic`); clip metadata gains intent tags while staying JSON/back-compat.
  - [ ] Playback priority: real recorded/spliced matching clip → cached generated clip for tag (zero token cost) → local TTS cloner fallback.
  - [ ] While Mimic stalks out of sight, host pre-generates 2–3 contextual lines for current floor/room into cache; floor-depth scaling of Director context window/limits and pre-generation count; host-only guards preserved, no-key subtitle fallback intact. Tests/mock-HTTP probes.
- **ArtAndAssetsAgent / GameplayAndInventoryAgent**
  - [ ] Recorder-pack live telemetry: tape reels spin while moving/recording, signal meter/LEDs respond to walkie/radio/voice, subtle diagnostic bars; Mimic mirrors or freezes details for disguise parity (with subtle tells), per-instance material safety, art/runtime tests.
- **UIAndSaveSystemAgent**
  - [ ] Any HUD/recorder cues surfaced through existing non-boxed green CRT style; tests/previews; commit `Expansion M2: ...`.

#### Expansion M3 — Mimic True Form & Identity-Hopping (`RE_DISGUISE`)
- **ArtAndAssetsAgent**
  - [ ] `mimic_true_form.glb` via Blender generator: hunched elongated hydraulic limbs bursting from splayed robot shell, cracked operator helmet/visor mounted asymmetrically, chest lamp housing split into ribbed acoustic maw/grille with red/amber sensor core, scorched/electrical details; previews/tests/manifest.
- **EnemiesAndTrapsAgent**
  - [ ] `TRUE_FORM` state triggers: Stun Baton hit (transforms + resists stun-lock where appropriate), failed lure/cornered, executing lone target; transformation audio (metallic latch release + voice-bus pitch-drop/distortion + lamp cut-out), outer plates splay/jagged ribs visual; chest maw emits warped cached voice fragments; host authority + replication; True Form attack/profile/counterplay.
  - [ ] `RE_DISGUISE`: exit True Form after a kill or after 15–20 s out of all player chest-lamp cones with line-of-sight broken; 3 s server-synced re-disguise servo-clatter; assimilate newly killed unit or another living squad member present in voice cache (chassis/paint/optic/backpack/chest lamp/callsign/voice); carry scorch/electrical flicker marks on chest lamp after Stun Baton damage; return to INFILTRATE. Tests + two-process probes.
- **Lead**
  - [ ] Integration probes/tests, docs/screenshots, commit `Expansion M3: ...`.

#### Expansion M4 — Embodied Sabotage States & Airlock Encounter (`AIRLOCK_SABOTAGE`)
- **EnemiesAndTrapsAgent / LevelAndHubAgent / UIAndSaveSystemAgent / Lead**
  - [ ] `INFILTRATE`: follow squad pacing, crouch, manage chest lamp near Listeners/doors, physically look/gesture at terminals/pickups when matching lines play; `LURE`: lead isolated players to tripwires/dead ends/Lurker ambush via cached contextual lines; `DISTRACT`: loud cached proximity audio/radio clicks near a Listener, then lamp off + duck into cover.
  - [ ] `AIRLOCK_SABOTAGE`: undetected Mimic boards Airlock with squad; lures a player back toward the hatch before seal or ambushes once locked; carry Mimic state across facility→Airlock, Airlock ready/override/autosave interplay, HUD auto-hide/encounter prompts, counterplay; safe-hold behavior superseded only when a Mimic successfully boards.
  - [ ] Dedicated HUD/encounter prompts, tests, two-process/airlock probes, docs/screenshots; commit `Expansion M4: ...`.

### Milestone 7 â€” Automated Verification, Hardening & Balance QA
- **Lead**
  - [ ] Expand `tests/test_runner.gd` to cover generator determinism (floors 1â€“12), inventory, WAV roundtrip, splicer, bestiary count, save/load, economy, ready/override flow, 8-peer roster simulation, static guardrail scan (no `.tscn` uid, no oversized RPC chunk constants, no client API paths).
  - [ ] Run stress/logic checks, fix integration defects, audit host-only guards, payload limits, headless safety.
- **All agents**
  - [ ] Add/finish domain tests in owned `tests/test_<domain>.gd`; fix defects only in owned files; report pass/fail evidence.
- **Verification**
  - [ ] All `tools/check.ps1` stages pass; 8-player simulated logic checks; commit.

### Milestone 8 â€” Release Candidate, Documentation & Final Sign-off
- **Lead**
  - [ ] Final README (setup, Godot 4.3+, host/join, controls, host API key setup, local TTS endpoint contract, LAN/port forwarding, save/voice pool paths, test commands, architecture summary, known limitations).
  - [ ] Run full verification, tag `v1.0.0` candidate state, ensure clean `git status`.
- **All agents**
  - [ ] Final audit of owned files against ROADMAP contracts; fix any remaining issues; confirm check suite green.
- **Verification**
  - [ ] Final suite passes; commit `Milestone 8: Release candidate, documentation and final verification`.

---

## 7. Start / Join / Run Flow (reference)

1. **Host app boot** â†’ MainMenu. Click *Host Game* â†’ `NetworkManager.host_game(port)` (roster peer 1) â†’ `GameSession.host_fresh_lobby(port)` sets phase `hub` and loads `hub.tscn`; HUD + HubUI created; local Player spawned; scene registers spawn points.
2. **Client boot** â†’ MainMenu â†’ *Join Game* â†’ `NetworkManager.join_game(ip, port)` â†’ on connected sends registration; host roster updated + broadcasts. Client stays on MainMenu until `GameSession._rpc_go_scene("hub", â€¦)` arrives, then loads hub, creates scene-specific UI/players from roster.
3. **Hub**: interactions open local HubUI terminals. Host starts new descent via elevator (slot active) or loads slot. Host transitions all peers: facility payload `{seed, floor, restore}` (restore only when coming from Airlock).
4. **Facility**: deterministic build on all peers; host simulates enemies/traps/facility state and replicates; players loot, solve consoles, insert Power Cells, then request elevator departure; host validates conditions + all living players within 6.5 m â†’ `facility_request_airlock()` â†’ constructs airlock payload `{restore, award, from_facility:true}` â†’ transitions all peers; clients locally add Core Data award, revive, apply restore.
5. **Airlock**: host auto-saves after 0.8 s; clients flush pending voice harvest (`VoicePool.begin_airlock_harvest`). Vending purchases via host. Ready toggles sync; when all alive connected players ready â†’ 3 s countdown â†’ `host_next_floor()`; host override immediate. Next floor = same seed lineage, `floor_depth += 1`, inventories preserved, health â‰¥ 50%, Research/Scrap/upgrades preserved. Slots overwritten at next Airlock.
6. **Quit/Resume**: host quitting/returning ends lobby (clients get `connection_closed` and return to MainMenu); saved run remains in `user://saves/run_slot_X.json`; reload from Hub Descent Elevator.

## 8. Done Definition / Acceptance Checklist
- [ ] 8-player ENet host/join with profile UUID, roster sync, max 8 clamp, transport abstraction.
- [ ] First-person controller complete; 4-slot inventory; all 9 items usable; networked drops/pickups.
- [ ] Hub with all 6 terminals functional; lobby â†’ descent â†’ airlock â†’ next floor loop works solo and multiplayer.
- [ ] Procedural facility scales rooms/hazards/enemies with floor and is deterministic from seed; 2-person console sync + solo fallback; power-cell elevator.
- [ ] Airlock readiness + host override; autosave/load slot resume; vending + scrap conversion + upgrades; Core Data + meta perks.
- [ ] Mimic (avatar/flashlight/callsign/voice UUID copy, radio hijack), Listener (noise), Lurker (gaze/light flee + ambush); 3 traps.
- [ ] Bestiary auto-discovers every BaseEnemy/BaseTrap subclass.
- [ ] Proximity VOIP 16 kHz mono, radio PTT, VAD, gating at client+host, harvest at airlock, chunked manifests/clips.
- [ ] Host-only Cloudflare Whisper + OpenAI-compatible LLM + AudioSplicer + VoiceCloneProvider; clients never require keys; graceful offline degradation.
- [ ] All `.tscn` minimal/Uid-free; all large RPC payloads chunked â‰¤ 16 KB; headless audio safe.
- [ ] `tools/check.ps1` green; every milestone committed; README complete.

---

*End of ROADMAP.md â€” update checkboxes as milestones close.*
