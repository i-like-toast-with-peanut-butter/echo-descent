# Echo Descent

**An 8-player 3D first-person co-op roguelite horror descent built with Godot 4.3+ and GDScript.**

You are not human. You are an **autonomous recon unit** — an obsolete, ruggedized robot under Surface Command — lowered into a derelict Cold-War research bunker. Each unit is fully self-directed in the field (played by you) but receives its instructions straight from the people who sent it in, displayed on its own optic/HUD screen. Recover Power Cells, hold the two-person console sync, and transmit as much data as possible before your chassis or signal is lost. Along the way the Mimics learn your chassis, your callsign, your chest lamp and — if the host enables the AI features — the recorded voices of your destroyed squadmates.

> **Status:** complete playable loop (Hub → procedural floors → Airlock → endless next floor), 8-player ENet networking, proximity VOIP + Walkie-Talkie radio with power/equip rules, modular enemy/trap base classes, host-only AI Director with Cloudflare Whisper transcription, LLM decisions and hybrid spliced/TTS voice generation. Fully re-art-directed as a pitch-dark derelict Cold-War bunker with **46** Blender-generated robot/creature/prop models, an old-mainframe Hub, old-metal analog consoles, CRT/old-camera UI, first-person robot body + tool viewmodel, a single caged **chest lamp** with a tight 22° beam, chassis customization, a first-launch Recovery Uplink intro cutscene, borderless green typewriter text, **five monster kinds** (Mimic, Tympanum Listener, Watcher, Lurker and the new darkness-dwelling **Gloam**), grounded procedural gait/attack/feeding animations for robots and monsters, animated traps and world mechanisms, a **133-clip original sound pack** routed through the SFX/UI/Ambience/Music/Radio/Voice buses, lethal attacks with an 8 s Listener feeding/dismemberment sequence, ground-resting loot and no floating world tags outside Hub/Airlock consoles. Milestones 5 + 6.5 and Expansion M1 are implemented. Verification is headless + real multi-process ENet probes (`tools/check.ps1`).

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
   - **Surface Command Uplink / Host Console** (Host) — configure Cloudflare Whisper / LLM / Cloudflare TTS keys locally and watch the live **AI CALL LOG** (every LLM, TTS and Whisper request, result, fallback and Mimic delivery).
6. **Floor loop:** scavenge → collect and insert **Power Cells** at the Airlock Elevator → complete the **Co-op Console Sync** (Console A + Console B by two different players within 12 s; a lone survivor gets a 4 s bypass) → all living players gather at the elevator → ride to the Airlock.
7. **Airlock:** everyone receives Core Data, the Host auto-saves the run, and players spend Research Data at the Supply Fabricator (Vending Terminal). Toggle the Ready-Check switch (`E`). When every connected survivor is ready, a 3 s countdown takes the team to the next floor. The Host can use the Override console to descend immediately. Saved runs resume from this Airlock.

### Playtest with friends (LAN / internet)
- **Same build:** every player needs this repository/build and **Godot 4.3+**. No API keys or host settings are required for clients — or for the host if you skip the optional AI Director.
- **UPnP auto port mapping (recommended for internet play):** **Host Game** automatically requests a UDP port mapping from a UPnP-capable router (no download, no router login). The Hub HUD then shows `FRIEND JOINS <public-ip>:<port>`; friends enter that IP + port under **Join Game**. CGNAT or disabled UPnP falls back to LAN/virtual-LAN/port-forwarding instructions in the same panel.
- **Host:** launch, enter a callsign, click **Host Game** (UDP `8910` default; up to 8 units total = host + 7 clients). Solo play is simply hosting and descending yourself.
- **LAN:** clients enter the host's IPv4 address (`ipconfig`) and click **Join Game**. Allow **UDP 8910** through Windows Firewall on the host's private network when prompted.
- **Internet:** use the automatic **UPnP** mapping shown on the host HUD (works on most home routers with UPnP enabled); if UPnP is unavailable/CGNAT, install a virtual LAN such as Tailscale/ZeroTier/Radmin VPN on both sides (no router access needed) or, if you have router access, forward **UDP 8910** to the host PC. The shipping transport is ENet direct IP (Steam transport remains a documented stub).
- **One-file auto-updating launcher:** send friends **`launcher/EchoDescentLauncher.exe`** (~25 KB). It checks the hosted `manifest.json`, downloads/verifies (SHA-256) the latest `EchoDescent-<version>.zip` (portable `EchoDescent.exe` runtime + `EchoDescent.pck`), swaps it into `%LOCALAPPDATA%\EchoDescent\game\`, and launches the game - no Godot install needed. Friend-facing release repo: <https://github.com/i-like-toast-with-peanut-butter/echo-descent>; manifest URL: `https://raw.githubusercontent.com/i-like-toast-with-peanut-butter/echo-descent/main/updates/manifest.json`. Publisher workflow and hosting details: `launcher/README.md`.
- **Private Tailscale friends pack (no port forwarding/UPnP):** install Tailscale on the host PC and invite each friend to the tailnet (Tailscale admin -> Users -> Invite; they install Tailscale and sign in once). Run `powershell -ExecutionPolicy Bypass -File tools/launcher/build_friends_zip.ps1` after putting the host tailnet address in the ignored `friends_config.local.json` (or pass `-TailnetHost`/`-TailnetPort`). It creates `dist/friends/EchoDescent-Tailscale-Friends.zip` (gitignored) containing the official signed Tailscale installer, `START-HERE.txt`, and a friend-only `EchoDescentLauncher.exe` with the tailnet host baked in. That launcher passes `--tailnet-host/--tailnet-port` on every launch (survives auto-updates), so friends get Join IP/port prefilled and the host Hub HUD shows a `TAILNET <ip:port>` line + `COPY TAILNET IP`/F9. The tailnet address never appears in tracked files, public launches or GitHub releases (the generic public launcher stays IP-free); the private friends ZIP is sent directly (Discord/email).
- **Optional host extras (voice-only Mimic):** Host Settings can add Cloudflare Whisper / LLM / TTS keys. **Mimic dialogue is voice only — no chat/subtitle text is shown for Mimic lines.** The recommended zero-local-server setup uses the same Cloudflare Workers AI account/token for all three: Whisper transcription (`@cf/openai/whisper-large-v3-turbo`), LLM decisions (OpenAI-compatible Workers AI endpoint with `@cf/meta/llama-3.3-70b-instruct-fp8-fast`), and TTS voice (`tts_provider = cloudflare`, `tts_model = @cf/deepgram/aura-2-en`). Voice-pool spliced clips are used first, then Cloudflare TTS. If the LLM is disabled or unreachable the built-in heuristic still chooses Mimic actions; if no audio clip can be produced the Mimic has no voice for that line (it never falls back to chat text). Voice cloning / custom speech-model intake is deferred to a later expansion.
- **Fresh-start reset:** delete `%APPDATA%\Godot\app_userdata\Echo Descent\` (`profile.cfg`, `host_settings.cfg`, `saves/`, `voice_pool/`) to replay the first-launch Recovery Uplink intro and clear test progress; or launch with `-- --no-intro`.

---

## Controls

| Action | Binding |
|---|---|
| Move / look | `W A S D` / Mouse |
| Sprint (drains stamina, makes footstep noise) | `Shift` |
| Crouch (quieter, avoids laser beams) | `Ctrl` or `C` |
| Chest lamp toggle (sole personal light; drains battery) | `F` (works from any hotbar slot; the beam comes from the caged lamp set flush into your robot's chest — there is no handheld flashlight item) |
| Interact / pick up | `E` |
| Use / attack with selected hotbar item | Left Mouse |
| Drop selected stack | `G` |
| Hotbar slots | `1` `2` `3` `4` |
| Walkie-Talkie push-to-talk (hold) | `V` — only transmits while the Walkie-Talkie is **equipped and powered ON** |
| Dead — spectate squad | `A` / `D`, `Left` / `Right` or Mouse Wheel cycle living units; Mouse orbits the spectator camera |
| Dead — dead channel push-to-talk (hold) | `V` — speaks only to other dead units (open-mic dead-channel speech also works) |
| Audio & input settings | `Esc` → **SETTINGS** in the pause menu, or **AUDIO & INPUT SETTINGS** on the main menu |
| Pause / release mouse | `Esc` (click the game window to recapture) |

### Audio & input settings
Open **SETTINGS** in the pause menu or **AUDIO & INPUT SETTINGS** on the main menu. Sliders apply live and are saved to `user://settings.cfg`:
- **Sound levels:** Master, Music, Ambience, SFX, Voice / Radio (VOIP + Radio), UI.
- **Microphone:** Mic Level (`-24 … +24 dB` input gain applied before voice-activity detection) and Mic Sensitivity (voice-activity threshold, lower = more sensitive).
- **Input:** Mouse Sensitivity (`0.25× … 3.0×` look speed).
- **RESET DEFAULTS** restores every slider.

### Death, spectating, dead channel & emergency squad reboot
- **Spectate living squadmates:** when your chassis dies the body camera is released and a top-level **spectator camera** follows a living unit in a collision-safe third-person orbit (it pulls in before walls). The bottom panel shows `SPECTATING <CALLSIGN> · UNIT n / m`. Use `A`/`D`, `Left`/`Right` or the **Mouse Wheel** to cycle living units, the **Mouse** to orbit, and `Esc` for the field terminal (pause/settings/leave). When the watched unit dies the camera automatically switches to the next living unit; if no living unit remains the overlay reads `NO LIVING UNITS · AWAITING EMERGENCY REBOOT` and the body camera is restored.
- **Dead channel (dead-to-dead voice):** dead units automatically speak on a dead-only voice channel (voice-activity gated), and holding `V` while dead pushes continuous dead-channel talk without needing a Walkie-Talkie. Only dead units hear it; living units never receive dead-channel audio. Dead-channel frames are non-spatial, produce no voice noise for Listeners and never feed the Mimic/AI Director speech pipeline. Dead units still hear living world proximity from where they spectate.
- **Emergency squad reboot:** if **every player is dead** during a run, the host starts a **5 s** countdown (`EMERGENCY REBOOT IN n s · ALL UNITS REDEPLOY AT ENTRY`) synced to all peers. When it expires every unit is revived at its spawn point with **50 HP, 50 battery and a fresh default kit (Walkie-Talkie only)**; items dropped on death stay where they fell, spectating ends and the roster is alive again. If someone joins or revives mid-countdown the reboot is cancelled.
- **Airlock Elevator hide room:** the exit-room elevator is no longer just an `elevator_arch` doorframe — a real enclosed **lift-car vestibule** (5.6 m wide × 4.4 m deep × 3.5 m high, 3.3 m × 2.95 m open front facing the approach, solid walls/back/roof and lift-gate pillars) is built around it with world-layer collision. Standing inside hides you: enemies cannot perceive, target, hear-as-a-target or attack units in the lift room until they step out again. The elevator interact/prompt/departure logic is unchanged.

### First-person view
- Looking down reveals your robot's **first-person torso, legs and flush caged chest lamp**; head/optics are hidden from your own camera but visible on teammates and the Mimic.
- Selecting a hotbar slot with an item brings up a camera-space **mechanical gripper hand** holding that item; empty slots show no hand. Using an item plays its animation (Battery Pack raise/inject, Stun Baton wind-up swing, Motion Sensor press, Walkie-Talkie raise/switch, Power Cell/Keycard present). Holding `V` with the walkie equipped and ON raises it toward your face. There is no handheld Flashlight: the chest lamp is toggled with `F` and casts a tight 22° beam with a soft additive cone, idle/walk sway and pitch clamp.
- Remote operators and the Mimic wear the full third-person recon-robot model: worn hull, selected chassis, paint job, optic face, flush chest lamp and the field-recorder radio backpack with reels and whip antennas.

### Recon robots, chassis & story
- Players are **autonomous recon robots** built for a Cold-War bunker and left sealed inside for years. Surface Command has re-established an uplink and wakes you to gather Power Cells, map the facility and transmit everything you find before your chassis fails.
- Each robot keeps a **field recorder/radio backpack** (tape reels, gauges, data cartridge, whip antennas) — dead units' recorded voices remain in the host's voice pool, which is why the Mimic prefers them.
- **Chassis / Body:** `Recon Mk I` (balanced), `Bulwark Mk II` (wide heavy armor, reinforced twin-reel recorder pack), `Searcher Mk III` (tall scout frame, lightweight single-reel pack + long antenna). Choose in the Hub Locker; more bodies can be added as new model variants.
- **Face / Optics:** `standard` (single CRT lens), `split` (twin lenses), `halo` (sensor bar + ring), `veteran` (clustered optics, heavy brow).
- **Paint job:** 8 worn armor presets + custom color picker. All choices persist in `profile.cfg`, sync through the roster, apply live, and are copied by Mimics.

### Screen messages, HUD & in-world info screens
- Surface Command instructions, pickups/purchases notices and system messages appear as **plain phosphor-green CRT letters with no boxes or panels** — subtle scanline/flicker on the glyphs, a dark text shadow for legibility, and a **one-by-one typewriter reveal** with a blinking cursor. Messages queue sequentially and fade after a readable hold. **Mimic dialogue is voice-only:** it is never printed as chat/subtitle text; you hear it through proximity audio or the hijacked radio channel.
- **Minimal HUD:** the clutter panels are gone — no top-left instruction plate, no top-right resource counters, and no bottom-left health/stamina/battery bars or controls hint.
  - **Top-left — chassis body diagram:** a compact front-view robot silhouette with `CHASSIS nn%` that reflects current health purely visually (bone-green intact → amber light damage → rust heavy damage with cracks → red critical with broken segments/sparks/pulsing core → dark collapsed dead). It only reads health and has no gameplay effect.
  - **Contextual stamina:** a slim bar above the hotbar with no numbers; hidden while stamina is full and unused, appears the moment stamina drops or you sprint, stays visible while below full, and fades away 3 s after stamina is full and inactive (new use interrupts the fade).
  - **Chest-lamp charge is shown physically:** there is no battery bar; as the lamp battery drains, the chest beam, additive cone and lens glow smoothly dim from full brightness to nothing (`pow(battery_ratio, 0.85)`), then the lamp switches off at 0%. Remote players and Mimics dim with their battery too.
  - Kept on HUD: bottom-center hotbar (with Walkie-Talkie `PWR xx% · ON/OFF`), interaction prompt, system subtitle slot, borderless notifications, bottom-right squad panel, motion-sensor radar, Airlock banner/autosave, damage/hallucination/dead-spectate overlays.
- **Hub & Airlock wall screens (replace the removed HUD info):**
  - **Hub — big FIELD BRIEFING CRT:** full control reference (`WASD MOVE · SHIFT SPRINT · CTRL/C CROUCH · F CHEST LAMP · E INTERACT · LMB USE · G DROP · 1–4 HOTBAR · V RADIO PTT · ESC PAUSE`) and the descent mission (`DESCENT PROTOCOL — RECOVER POWER CELLS · SYNC BOTH CONSOLES · REACH THE AIRLOCK ELEVATOR`).
  - **Hub resource board & Airlock resource screen:** live squad `RESEARCH DATA`, `SCRAP` and `CORE DATA` values, updating on economy/profile changes instead of HUD boxes.

### Recovery Uplink intro
- First normal launch: black screen → typed command lines (`SURFACE COMMAND // EMERGENCY RECOVERY UPLINK`, locating Bunker 07, chassis/recorder/chest lamp checks, optic feed offline → restoring) → CRT static and degauss as vision returns → low-angle first-person view rises as your robot stands up → typed live messages from the Recovery Team appear (no boxes) → HUD comes online in the Hub.
- Soundtrack of the boot is fully original: relay clunk, PSU hum, fan spin-up, drive seeks, tape rewind, POST beeps, CRT degauss, modem-like uplink chirp, and servo/hydraulic stand-up.
- Skip with `Space` / `Enter` / `Esc` / click. Auto-plays only on first windowed launch with an unseen profile; `--no-intro` bypasses it; `REPLAY INTRO` is in the main menu footer afterwards.

### Items
| Item | Use |
|---|---|
| Walkie-Talkie | **Left Mouse toggles power ON/OFF** while it is selected. Power state persists when you switch slots. While ON it drains 0.3% charge/s and you **hear** global radio traffic (and Mimic radio hijacks) from any slot; HUD shows `MONITORING` or `TRAFFIC · RECEIVING`. To **reply**, select the Walkie-Talkie (equip it) and hold `V`; HUD shows `READY` → `TRANSMITTING`. At 0% it dies and switches off. Battery Packs add +25% charge. |
| Battery Pack | Restores 60% chest-lamp battery **and +25% Walkie-Talkie charge**. Stacks up to 3. |
| Power Cell | Insert at the Airlock Elevator. Stacks up to 2. |
| Keycard | Consumed to open Supply Caches. |
| Stun Baton | Stuns the nearest enemy in a 2.4 m forward cone for 5 s. 1.4 s swing recovery; the same enemy can only be stunned once every 8 s. Also interrupts a feeding Listener. |
| Motion Sensor | Consumes one; HUD shows enemy pings within 16 m for 25 s. |
| Research Data | Auto-banked pickup (+15–35 Research Data). |
| Scrap | Auto-banked pickup (+5–12 Scrap); 5 Scrap converts to 12 Research Data at vending. |

Starting kit: Walkie-Talkie only (initially OFF, 100% charge) plus three empty slots. The chest lamp is always installed in your chassis and toggled with `F`; its battery, the walkie state and charge persist through Airlock saves and restore with the run. World items now rest flat on the floor with no floating label, halo or glow — look down and use the `(E) Pick up …` HUD prompt.

---

## Art & Atmosphere — Derelict Bunker

The visual direction is a **run-down, abandoned Cold-War-era underground research bunker**, not a clean sci-fi station:

- **Palette & materials:** dirty grey/blue-green concrete, wet floors, oxidized/rusted riveted steel, peeling olive-drab paint, faded hazard stripes, and moss/lichen creeping through damp corners and vents. Emissive lights are sparse, weak, failing practicals (dim amber/teal emergency lamps, dying CRT screens, a rare red beacon).
- **Darkness first:** near-total black ambient light and fog (facility ambient 0.0035, fog light energy 0.012, dark background, low glow). Corridors have **zero live lights** — with the chest lamp off they read as pure black with no readable doorway or wall shapes; only tiny sub-1% emissive points on distant props may glint. Rooms get only weak local pools on their landmarks; corridors never do. The flush caged **chest lamp** is the sole personal light: a narrow, bright 22° beam (upgraded range up to 18.2 m) with a soft additive cone and subtle sway/pitch clamp. Sighted monsters (Lurker, Watcher, Mimic) react to the lamp; the Listener is strictly acoustic; the **Gloam** blends into unlit darkness and must be caught in the lamp beam to resolve clearly.
- **Layout:** a spine of tight **~2.3 m wide, ~2.8 m high corridors** built from ribbed concrete/steel with low pipes and cables, connecting compact rooms and **2–4 larger hero set-piece rooms per floor** (14–18 m wide, 5–6.5 m tall): reactor/turbine hall, flooded specimen chamber with a broken culture tank, collapsed storage bay, dead control archive, and the freight lift bay (with the enclosed Airlock Elevator lift-car hide room around the arch). All seeded deterministically per floor. The **Surface Hub** centers on a 5 m-tall old round server/mainframe with four CRT terminals, tape reels, patch bays, a ceiling junction and cable trunks running to the floor; the old pedestal/beacon/neon rings are gone.
- **Animated world (Milestone 6.5):** robots and monsters use articulated pivots and distance-driven procedural gaits (`RigAnimator`) — walk/sprint/crouch stride cycles, knee/elbow bends, weight shift, bob, turn lean, idle servo breathing, footsteps synced to foot plants; monsters have full wind-up/attack/feeding/stun/death poses and clients receive synced gait so they never slide under interpolation. Hub tape reels/LEDs/dish/flywheels/lift ring, facility elevator ring/beacons/co-op console pulse/press/cache lid/room lamp flicker and Airlock hatch/beacons/status glow all animate deterministically. Traps animate their bolts/slab, laser rotors/coils and vent louvers. UI adds CRT modal power transitions, hotbar/battery/radio pulses and cursor blink.
- **Surface-aware metal-clack footsteps (post-6.5):** all 20 footstep clips are short, tight mechanical **metal-clack** impacts (hard 1-3 ms broadband click + bright inharmonic steel ring, **no low thud/boom**; <200 Hz content under ~0.3% on metal): `footstep_walk_*` = metal boot clack on damp concrete/stone (dry, short muted sole ping), `footstep_metal_*` = the hero clack of steel hitting steel deck/grate (dense 12-mode inharmonic plate ring up to ~7 kHz, 74-98 ms decay), `footstep_sprint_*` = harder double-edge clack, `footstep_crouch_*` = quiet muted metal tick + hydraulic hush, and **`footstep_water_1..4`** = metal clack + wet slap/squelch + droplets/ripple. Ground is queried every footstep: Hub/Airlock steel decks and facility corridor drain grating / metal-decked `reactor_hall` + `lift_bay` use **metal**; generated puddles use **water**; all other facility floors use **concrete**. Playback trims are very low (walk concrete **?24 dB** / metal **?21** / water **?20.5**; sprint **?18 / ?16.5 / ?16**; crouch **?31 / ?29 / ?29**), the locomotion servo bed is **?40/?36 dB**, gear-shift cue ?24 dB, and a 0.10 s guard coalesces stacked events so one foot plant = one quiet cue. In-game ambience is deliberately fan-free: the ventilation is dead, so the only fan sound is `boot_fan_spinup` during the startup boot; Hub/Facility/Airlock loops are pure electrical hum, tonal drones, a pad and sparse tonal metal ticks.
- **Art pack:** **46** low-poly `.glb` models generated reproducibly with Blender Python (`tools/art/`): three recon-robot chassis variants (`operator_body`, `operator_body_bulwark`, `operator_body_searcher` with articulated knee/elbow children, flush caged chest lamps, four optic faces, recorder/radio backpacks), the original non-humanoid **Tympanum Listener** (six-petal acoustic ear-dish, tuning-fork barbels, folded mantis forelimbs, reverse-jointed talons, green throat sonar sac; no eyes), **Watcher**, **Lurker**, the new **Gloam** (gaunt near-black darkness stalker with pale E_Gloam eyes that only flare when the chest lamp catches it), Mimic tell eye, robot-gripper first-person viewmodels, **8 item models** (no flashlight), `hub_round_computer`, old-metal analog terminals/console/cache/vending/override/racks/desk, bunker prop/trap/elevator/hub kit and hero-room landmarks. Plus **133 original WAVs** (`assets/audio/`: 20 surface-aware footsteps, player, items, radio, world/traps, five monsters, UI, ambience/music beds; 15 loop-safe, 5.8 MB) and tileable textures, 22 SVG icons and OFL fonts. Runtime helpers live in `scripts/art/` (`ArtLibrary`, `ArtMaterials`, `ArtFx`, `ArtTheme`, `ArtAtmosphere`, `ArtAudio`, `RigAnimator`) with automatic primitive fallbacks. See `ART_DIRECTION.md` for palette, lighting bible, asset/audio inventory, previews (`assets/previews/`) and integration map.
- **Floating tags:** there are **no floating world labels** over enemies, players, Mimics, dropped loot, co-op consoles, supply caches, facility elevators or trap panels, and the facility has **zero** `Label3D` nodes. The only world-space text tags are the intentional **Hub (33)** and **Airlock (13)** terminal/mainframe/signage labels plus the new mounted CRT info screens (6 briefing + 4 resource labels in Hub, 4 resource labels in Airlock; screens are flat, non-billboard) and environmental wall signage. Everything else is communicated by the HUD prompt, subtitles, bestiary and the borderless green message stream. Consoles/terminals/caches/co-op consoles/override panels all have solid physics bodies so players cannot walk through them while interaction rays still resolve their prompts.
- **UI:** analog bunker-terminal theme using bundled OFL fonts (Chakra Petch + Share Tech Mono), 22 custom SVG icons, muted graphite/rust/moss/amber palette, subtle CRT scanline/vignette overlay and a shader-driven hallucination overlay. Harmless if the art pack is missing.

---

## Enemies & Traps

Enemies inherit `BaseEnemy` (`scripts/enemies/base_enemy.gd`); traps inherit `BaseTrap` (`scripts/traps/base_trap.gd`). New subclasses with `static func get_bestiary_entry()` are discovered automatically by the Field Manual — no UI edits required.

Each floor guarantees at least one of each of the **five enemy kinds** — **Mimic, Listener, Watcher, Lurker and Gloam** — and scales to 10 total (`clampi(5 + floor / 2, 5, 10)`; Floors 1 = 5, 2–3 = 6, 4–5 = 7, 6–7 = 8, 8–9 = 9, 10+ = 10 with extras balanced across all five, so the cap is two of each). Enemies spawn at least two rooms away from the start, never in blast-door rooms, and get a 7 s spawn grace.

- **The Mimic** — copies a player's exact third-person model, chassis, paint job, optic face, recorder backpack, chest lamp/cone, callsign data and voice identity (voice pools of dead teammates are prioritized). It shadows and isolates prey, then speaks through proximity audio **or hijacks the Walkie-Talkie channel** with lines directed by the host's AI Director. It mirrors its copied target's chest-lamp on/off/range state and is alerted by lamp-lit players within 13 m. Claw does 40 damage every 2.1 s; a committed strike on an **isolated** target (no teammate within 9.5 m at wind-up start and impact) is an execution (instant kill). A nearby teammate, stun or damage during the 0.55 s wind-up turns it back into a normal 40-damage claw.
- **The Listener (Tympanum)** — blind and strictly noise-only: it ignores chest lamps and sight, but homes on sprint footsteps and loud microphone input (reported from each client's VAD) and searches for 6 s after losing the trail. Its taloned strike is always lethal (`9999`, so even a fully upgraded 190 HP unit dies); first-contact wind-up is 0.85 s, follow-up 0.55 s. After a landed kill it enters **FEEDING** for **8 s**, hunched over the victim and tearing the robot apart (dismemberment debris on remote peers; the victim sees the death overlay). Stun Baton or damage interrupts feeding and it never resumes; survivors get that window to escape. It ignores noise and other targets while feeding, then returns to patrol/search.
- **The Watcher** — a sighted stalker with amber gaze and a 5 s stun weakness. It scans a ±37.5° cone out to 8.5 m (4.8 m if you are crouched in darkness), plus 8.5 m when your chest lamp is on (17 m total) and notices an active lamp outside its cone up to 11.5 m. It loses you after 3.8 s and searches for 4 s. Claw does **52 damage** every 2.2 s with a 0.6 s wind-up — two hits kill a fresh 100 HP unit.
- **The Lurker** — skittish ambush crawler. Looking straight at it (32°) or catching it in your chest-lamp beam (28°) makes it flee to vents and dark corners; it watches for lowered lamps and players who turn away, then ambushes. A hidden-emerge ambush is lethal (`9999`) with a 0.8 s wind-up, aborted to a flee if the target gazes at it, catches it in the beam, steps out of reach or damages it. Once revealed, its claw does 35 damage every 2.1 s (0.65 s wind-up).
- **The Gloam** — a slow darkness-dweller that blends into unlit spaces. It is always a solid, rendered, collidable creature — not script-invisible — but its near-black matte hide, rags and claws nearly vanish in unlit corridors and rooms, and its pale eye cluster stays dim until the chest-lamp beam catches it; under the lamp, its hide, ribs, seven pale eyes and long hooked claws resolve clearly (`E_Gloam` flares). It wanders the facility slowly via floor paths, pausing at destinations, until it finds a living unit by line-of-sight/proximity (~8.5 m), noise (sprint footsteps, voices, alarms within ~14 m) or chest-lamp beam (~11 m). Once it picks a target it **relentlessly stalks** them through rooms and corridors even after losing sight, repathing until it reaches them; if the target dies it returns to wandering. Claw does **55 damage** every 2.4 s with a 0.65 s wind-up (two hits kill a fresh 100 HP unit; not a one-shot), and it has 80 health. It is slow (wander ~1.0 m/s, stalk ~2.35 m/s) so you can outrun it, keep the lamp on it to track/reveal it, or interrupt it with the Stun Baton (5 s stun).
- **Lockdown Blast Door** — slams shut on a leaf room; the trapped player cannot use the outside override. Another player must hack the external console (2.5 s). A failsafe releases it after 18 s if nobody is outside. The override console shows a mesh progress gauge (no floating text tag).
- **Laser Tripwire Alarm** — crossing the beam hurts for **50 damage on Floor 1, +5 per floor (cap 85; 45 base + 5×floor)** and triggers a loud alarm that attracts Listeners. Crouch under it. Resets after **7 s**.
- **Hallucination Gas Vent** — distorts the victim's vision and audio for 8 s and plays phantom whispers. 12 s cooldown. Local glows still mark interactables; HUD prompts handle interaction guidance.

---

## Host-Only AI Director (optional, degrades gracefully)

**Rule:** 100% of external AI configuration and calls run on the Host. Clients only record local WAV clips, stream gated live snippets, and receive synced manifests/clips. Nothing breaks without keys — the heuristic Director still issues actions, radio hijacks and movement directives. **Mimic lines are voice-only:** no chat/subtitle text is displayed for Mimic dialogue; if no voice clip is available (no pooled splice and no working TTS), the Mimic has no voice for that line.

Open **Host Settings** on the main menu or at the Hub Host Console. Settings are stored in `user://host_settings.cfg` on the host machine only.

| Setting | Purpose |
|---|---|
| Cloudflare Account ID / API Token | Host transcription via `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run/@cf/openai/whisper-large-v3-turbo` (segment timestamps) and Cloudflare Workers AI TTS when `tts_provider = cloudflare`. |
| LLM Endpoint URL / API Key / Model | OpenAI-compatible chat completions endpoint (default model `deepseek-v4.1-flash`). If the URL does not already contain `/chat/completions`, that path is appended. Options: **OpenCode Go** — endpoint `https://opencode.ai/inference/openai/v1`, model `opencode-go/deepseek-v4.1-flash`, Bearer = your OpenCode login token (the OpenCode app stores an OAuth access token, not an API key; the client adds the required `x-opencode-session` header automatically). Plain OpenCode API models (without the `opencode-go/` prefix) require paid account balance. **Cloudflare Workers AI** — endpoint `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/v1`, model `@cf/meta/llama-3.3-70b-instruct-fp8-fast`, API key = the Cloudflare API token. |
| Director enabled / Whisper enabled / LLM enabled | Independently toggle host features. |
| TTS Provider / URL / API Key / Model | `local_http` (default `http://127.0.0.1:8000`), `openai`, or `cloudflare` (Cloudflare Workers AI Deepgram Aura-2, `@cf/deepgram/aura-2-en`, using the Cloudflare account ID + API token). Used only when audio splicing cannot cover enough of a line. |

### AI call log (why is the Mimic silent?)
Every host AI step is logged to **`user://ai_director_log.txt`** (globalized `%APPDATA%\Godot\app_userdata\Echo Descent\ai_director_log.txt`), printed to the Godot/launcher stdout as `[AI] ...`, and shown live in the **AI CALL LOG** panel at the bottom of Host Settings (last 14 lines, REFRESH / CLEAR LOG buttons, and the log file path). No API keys, tokens or Authorization headers are written (they are redacted). Lines cover:
- session config summary on startup / settings save (flags, model names, sanitized endpoints; never secrets);
- director trigger / skip reasons (host-only, facility only, disabled, busy, no active Mimics);
- LLM request start (endpoint host+path, model, message count), result (`ok`, elapsed ms, HTTP/network error such as `HTTP 402` / `HTTP 403`, response preview) and accept/reject/fallback-to-heuristic;
- chosen action, voice resolution (cache splice, spliced clip, TTS provider call/result, or `no_audio`), Mimic selection and `receive_director_action` outcome;
- Whisper queue/call/result/retry and live-gating decisions.

If the Mimic is quiet, open Host Settings → AI CALL LOG: a failed LLM line falls back to heuristic actions (still voiced), a TTS failure shows `tts_result ok=false error=...` and `no_audio`, and a healthy line shows `tts_result ok=true` → `deliver_ok` with a real `clip_id`.

### Contextual audio gating (anti-spam / rate-limit protection)
1. Each client resamples its microphone to 16 kHz mono and runs VAD.
2. A finished speech segment is sent to the host's Whisper queue **only if**:
   - the speaker is within an active Mimic's `mimic_hearing_range` (kept in sync with `VoiceService.voip_max_distance`, default 24 m), **or**
   - the speaker is holding radio PTT while a Mimic is actively hijacking the radio channel.
3. All other banter is saved locally under `user://voice_pool/<uuid>/pending/` and batch-uploaded when the team enters an Airlock, growing the voice pool without adding live latency or API load.
4. The host re-checks the gate before transcribing a live snippet.

### Hybrid voice engine
- **AudioSplicer** first tries to reuse a complete pooled clip or reconstructs the line word-by-word from timestamped transcript segments of the chosen voice UUID.
- If splicing covers too little of the line, **VoiceCloneProvider** asks the configured TTS service (`cloudflare` Aura-2 is recommended and needs no local server; `local_http` and `openai` remain available).
- Newly generated/spliced audio becomes a permanent clip in the voice pool and is distributed to all clients in ≤ 16 KB reliable chunks. There is **no subtitle/chat fallback** for Mimic dialogue.

#### Local TTS HTTP contract (`tts_provider = local_http`)
`POST <tts_url>/synthesize` with JSON:
```json
{ "text": "...", "voice_id": "<player_uuid>", "format": "wav", "reference_audio_base64": "<optional calibration.wav>" }
```
Respond with raw `audio/wav` bytes (`Content-Type: audio/wav`) **or** JSON `{ "audio_base64": "<wav bytes>" }`. Default URL is `http://127.0.0.1:8000`; point it at any local bridge that wraps F5-TTS, Chatterbox, XTTS, etc. `tts_provider = openai` posts `{model, input, voice, response_format:"wav"}` to `<tts_url>/audio/speech` with a Bearer token.

#### Cloudflare Workers AI TTS (`tts_provider = cloudflare`, recommended)
`POST https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run/@cf/deepgram/aura-2-en` with the Cloudflare API token (`Authorization: Bearer ...`) and JSON:
```json
{ "text": "...", "speaker": "<Aura-2 speaker chosen per voice_uuid>", "encoding": "linear16", "container": "wav", "sample_rate": 16000 }
```
The response is a 16 kHz WAV (raw or JSON envelope), decoded into a generated voice-pool clip. Each `voice_uuid` maps deterministically to an Aura-2 speaker so each unit keeps a consistent synthetic voice. No local TTS server is required.

---

## Multiplayer & Networking

- **Transport:** ENet direct IP, host + up to 7 clients. `NetworkManager` depends only on a small `NetworkTransport` interface (`scripts/net/network_transport.gd`); `EnetTransport` is active and `SteamTransportStub` documents where to attach `SteamMultiplayerPeer` (App ID 480) later without touching game logic.
- **Persistent identity:** `user://profile.cfg` stores `player_uuid` (generated once), callsign, suit/visor, chassis, `intro_seen`, Core Data and meta perks. The UUID is your voice identity across lobbies and renames.
- **Ports:** default UDP `8910`. LAN works directly. For internet play the host must forward the UDP port (or use a virtual LAN such as ZeroTier/Radmin).
- **State ownership:** Host simulates and replicates enemies, traps, facility progress, world drops, vending, airlock readiness and AI. Each client simulates its own movement/camera and reports transforms, inventory/health/battery state, and noise.
- **Networking limits:** WAV transfers are chunked (`GameConfig.RPC_CHUNK_BYTES = 16384`), live voice uses 20 ms/640-byte unreliable ordered packets, all run saves and voice-pool data stay under `user://`.

### User data paths
| Path | Contents |
|---|---|
| `user://profile.cfg` | UUID, callsign, suit/visor, chassis, `intro_seen`, Core Data, meta perks. |
| `user://host_settings.cfg` | Host-only API keys / director & TTS settings. |
| `user://settings.cfg` | Client audio & input settings (bus volumes, mic gain, VAD sensitivity, mouse sensitivity). |
| `user://ai_director_log.txt` | Host AI call log (LLM / TTS / Whisper requests, results, fallback and Mimic delivery diagnostics; secrets redacted). |
| `user://saves/run_slot_<1..3>.json` | Airlock run saves (seed, floor, economy, upgrades, player inventories/health/battery). |
| `user://voice_pool/<player_uuid>/manifest.json` | Clip metadata, transcripts and segment timestamps. |
| `user://voice_pool/<player_uuid>/<clip_id>.wav` | 16 kHz, 16-bit, mono clips (recorded, calibration, spliced, generated). |
| `user://voice_pool/<player_uuid>/pending/` | Locally harvested clips awaiting Airlock batch upload. |

---

## Architecture

```
project.godot                      Autoloads, InputMap, GL Compatibility renderer
default_bus_layout.tres            Audio buses: Master (limiter) -> Music / Ambience / SFX / UI, Voice -> VOIP + Radio
scenes/*.tscn                      Minimal root+script scenes (no uid://; all content built in code)
assets/models/                     46 Blender-generated .glb models (3 articulated robot chassis, Tympanum Listener/Gloam/Watcher/Lurker/Mimic tell, hub mainframe, old-metal kit, hero props, 8 items, FP grippers)
assets/audio/                     133 original synthesized WAVs (5.8 MB, 15 loop-safe): boot, footsteps, player, items, radio, world/traps, 5 monsters, UI, ambience/music beds
assets/textures|icons|fonts|previews  Generated tileable textures, SVG icons, OFL fonts, dark previews + integration screenshots
scripts/art/                       ArtLibrary, ArtMaterials, ArtFx (additive chest-lamp cone), ArtTheme, ArtAtmosphere, ArtAudio (sound registry + bus routing), RigAnimator (gaits), shaders
scripts/core/
  game_config.gd                   Shared constants (layers, VOIP limits, chunk size)
  game_session.gd                  Lead-owned orchestrator: scene flow, run state, economy,
                                   airlock readiness, player spawning, RPC glue
scripts/autoload/
  network_manager.gd               ENet host/join, roster, profile, meta progression, UPnP host mapping state
  scripts/net/upnp_mapper.gd       Automatic router UDP port mapping + public IP discovery (built-in Godot UPNP)
  voice_service.gd                 Mic capture, VAD, 3D VOIP relay, radio, noise reporting, dead-only voice channel, mic input gain
  settings_manager.gd              Audio bus levels, mic gain/sensitivity, mouse sensitivity (user://settings.cfg)
  voice_pool_manager.gd            Clip store, pending harvest, chunk upload/download, manifests
  ai_director.gd                   Host-only Whisper/LLM/TTS director + settings + AI call log (user://ai_director_log.txt)
  save_manager.gd                  JSON run slots
scripts/player/                    PlayerController (FP body, viewmodel, chest lamp, walkie power),
                                   PlayerAvatar (articulated gait), PlayerAudio (local SFX cues), InventoryComponent
scripts/items/                     ItemDatabase, WorldItem, CoopConsole
scripts/level/                     Hub, FacilityGenerator (tight corridors + hero rooms + true darkness), Facility, Airlock, SupplyCache,
                                   WorldAnim (mechanism motion), LevelAudio (zone ambience/cues),
                                   InfoScreens + InfoScreenLink (Hub briefing/resource + Airlock resource CRT screens)
scripts/enemies/  scripts/traps/   BaseEnemy (synced gait) + Mimic/Tympanum Listener/Watcher/Lurker/Gloam; BaseTrap + blast door/laser tripwire/vent
scripts/voice/                     WhisperClient, LLMClient, AudioSplicer, VoiceCloneProvider
scripts/ui/                        MainMenu, HUD, HubUI, AirlockUI, HostSettingsUI (+ AI CALL LOG), SettingsMenu, Bestiary, FieldManual, PauseMenu, UIArt, IntroCutscene
tests/                             Headless test runner, solo/MP integration probes, AI log diagnostics + domain/art helpers
launcher/                          EchoDescentLauncher.exe (one-file auto-updater/launcher) + publisher README
updates/manifest.json              Published release manifest (release zip + SHA-256 + version/build_id)
export_presets.cfg                 Godot "Windows Desktop" export preset used by --export-pack (no templates needed)
tools/launcher/                    Launcher.cs, build_launcher.ps1, build_release.ps1, build_friends_zip.ps1 (private Tailscale + launcher ZIP)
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
3. `godot --headless --path . res://tests/test_runner.tscn` ? runs inside the real project tree with autoloads: loads every script, validates the audio bus layout (`Master` limiter + Music/Ambience/SFX/UI/Voice/VOIP/Radio), WAV utilities, inventory/items (8 items, walkie-only starter kit), AudioSplicer, deterministic facility generation (5 monster kinds, `clampi(5 + floor/2, 5, 10)`), hero rooms/true-darkness lighting, bestiary auto-discovery (5 monsters + 3 traps), save round-trips/corruption safety, autoload contracts, settings suite and domain helpers (**323** top-level checks).
4. `godot --headless --path . res://tests/test_ai_log.tscn` — AI call-log diagnostics suite: ring buffer/file append, secret + URL redaction, config summaries, Cloudflare TTS setting plumbing, voice-only Mimic guard, Host Settings AI CALL LOG panel (**73** checks).
5. `godot --headless --path . res://tests/solo_loop_probe.tscn` — real solo-host integration: opens every Hub terminal modal, descends to Floor 1, opens a Supply Cache with a Keycard, completes the solo console fallback, inserts Power Cells, departs to the Airlock, checks Core Data/autosave/vending, readies up through the 3 s countdown to Floor 2, exercises the all-dead emergency squad reboot on Floor 2, the Host override to Floor 3, returns to the menu, and reloads the saved Airlock run. The probe restores the local profile, host settings, and test save slot afterward (**108** checks).
6. `powershell -ExecutionPolicy Bypass -File tools/mp_check.ps1` — launches a real separate host process plus two client processes over ENet (each with isolated `APPDATA`): client join, roster/spawn/state sync, VOIP relay sanity (walkies powered on), shared descent, client-opened Supply Cache, two-peer console sync, Power Cell insertion, departure validation, Airlock Core Data/autosave, client vending purchase, Ready-Check countdown to Floor 2, dead-client spectating + all-dead networked squad reboot, client leave, late-join resync of unlocked Floor 2 progress, and cleanup (**host 66 + client 5**).
7. `godot --headless --path . --quit-after 30` — boots the main menu and fails on script errors.

`tools/check.ps1` runs stages 1-4 plus the solo and multiplayer probes and the boot smoke; pass `-SkipMP` if you only want the single-process stages. Domain suites can be run standalone from their `tests/test_*.gd` helpers: gameplay **888**, UI/save **1,075**, voice **627 standalone / 498 sync** (mock-HTTP + radio bus DSP + dead channel + mic gain + OpenCode session headers), enemies **564 unit + 63 facility**, level **8,232 + 16 lift-room physics probe**, settings **229**, net suite all checks passed standalone, art+audio **4,449**. Latest full pipeline: runner **323/323**, AI log **73/73**, solo probe **108/108**, MP host **66** + client **5**, boot smoke OK.

For a shareable visual overview, open `screenshots/index.html` (43 captioned 1280x720 in-engine captures and 1440x810 renders of the real game: mainframe Hub, Tympanum Listener, Watcher/Lurker/Mimic/Gloam, true-black lamp-off vs tight-beam lamp-on corridors, decluttered HUD with chassis damage diagram/contextual stamina, Hub briefing + resource CRTs, Airlock ledger, robot chassis/lockers, UI screens and more).

Headless environments have no audio device. Microphone/capture initialization detects headless/empty device lists and disables capture cleanly; all gameplay and tests remain functional.

---

## Design & Implementation Notes / Known Limitations

- **Voice activity + gating** relies on the host having the listed Mimics instantiated (`group "mimics"`). If no Mimic is nearby and radio is not hijacked, live speech is harvested only at the Airlock.
- **Whisper / LLM / TTS** require the host's own credentials and network access. Mimic dialogue is **voice-only** (no subtitles/chat text): the LLM (or heuristic fallback) selects a line, then the voice pipeline must provide a voice clip (pooled splice or TTS). Without a working TTS/pooled clip the Mimic has no voice for that line — it never falls back to chat text. The game never blocks waiting for an external service, and every request/result/fallback is visible in Host Settings → AI CALL LOG and `user://ai_director_log.txt`.
- **Cloudflare Workers AI** endpoint availability/response schema is subject to Cloudflare's service; parsing supports `text` + `segments` and falls back to a single segment.
- **Steam transport** is intentionally a stub; ENet direct IP is the shipping transport for this version.
- **Walkie-Talkie power model:** the device starts OFF; Use/LMB toggles it while selected, it stays ON across slot changes, drains 0.3%/s and auto-shuts off at 0%. ON = hear radio traffic from any slot; equipped + ON + hold `V` = transmit. VoiceService enforces the same receive/transmit gating on clients, and AIDirector/Mimic radio hijack audio is skipped locally when your walkie is OFF. State/charge persist in run saves. Battery Packs restore +25% walkie charge.
- **Floating tags:** world-space nameplates/labels were removed everywhere except the Hub/Airlock console/mainframe/signage tags, the mounted Hub/Airlock briefing+resource CRT screens, and environmental wall signage. Enemies, players, Mimics, loot, co-op consoles, caches, the facility elevator and trap panels have no floating text, and the facility contains zero Label3D nodes; use the HUD prompt, subtitles, Field Manual, green notifications and wall screens. The Hub terminal labels read e.g. Mic Calibration, Chassis & Optic Locker, Meta-Progression, Field Manual, Descent Lift, Host Console; the Airlock keeps Vending, Ready-Check and Host Override.
- **Chest lamp:** the handheld Flashlight item, its hotbar pose and its viewmodel icon were removed. `F` toggles the flush caged chest lamp from any slot; it drains 0.5% battery/s, illuminates a tight 22° beam up to 14 m (18.2 m fully upgraded), and is the only personal light. Its brightness, additive beam cone and lens glow scale monotonically with `pow(battery_ratio, 0.85)` — full at 100%, visibly dimmer at 50%, very dim near 0%, completely dark/off at 0% (no HUD battery bar). The hand viewmodel remains for Walkie-Talkie, Battery Pack, Stun Baton, Motion Sensor, Power Cell and Keycard.
- **HUD declutter:** the old top-left instruction plate, top-right resource panel, bottom-left health/stamina/battery bars and controls hint were removed. Health is shown purely as a top-left chassis damage diagram, stamina as a bar that appears only while used/below full and fades 3 s after full/inactive, and objectives/controls/resources live on Hub/Airlock wall CRT screens.
- **Console physics:** Hub/Airlock terminals, co-op consoles, supply caches and blast-door override panels carry solid layer-3 bodies (world + interact) matched to their meshes: players and enemies cannot walk through them, but the interaction ray still resolves the console behind the first hit so prompts and `E` interaction work from the front.
- **Lethality:** a fresh 100 HP unit dies in 2–3 hits from normal claws (Mimic 40, Watcher 52, Gloam 55, Lurker 35). Telegraphed one-shots exist (Listener always, Lurker hidden ambush, Mimic on an isolated target); upgrades extend survival. Spawn grace is 7 s.
- **Loot:** WorldItems sit flat on the floor in fixed rest poses, with no bob, glow, halo, light or world label, a low collider and a `(E) Pick up …` prompt when looked at. Facility spawns and drops settle onto the floor via raycast.
- **Local UI** is built in code and styled by `scripts/art/ui_theme.gd` using bundled OFL fonts and custom SVG icons, with a built-in bunker fallback if the art pack is absent. No recorded external audio files are imported; the game's **129 synthesized WAVs** are generated in-repo by `tools/art/build_audio.py`, and voice uses microphone capture, the generated `.wav` voice pool and procedural cues.
- **First-person view** hides your own helmet/visors and replaces the body's right arm with the camera-space hand/item viewmodel; remote operators and the Mimic show the complete Blender character. Robots and monsters are articulated named-part rigs animated by deterministic procedural motion (`RigAnimator` + part transforms — no skeletal clips): distance-driven walk/sprint/crouch/shambling/skitter gaits, wind-up/attack/feeding/stun/death poses, synchronized to clients through replicated gait phase/speed.
- **The Gloam** is a slow wandering darkness dweller; it remains a solid rendered/collidable creature at all times, but its near-black materials and suppressed eye glow blend into unlit spaces until a player's chest lamp illuminates it, at which point its hide, rags, claws and pale eyes resolve. It wanders through rooms via floor paths, finds targets by proximity/LOS, noise or lamp beam, then relentlessly stalks them; outrun it, keep the lamp on it, or use the Stun Baton.
- **Optional AI / voice cloning deferred:** the host-only Whisper/LLM/TTS pipeline, voice pool, splicing and radio-hijack behavior run without keys in heuristic mode (voiced when pooled clips/TTS can supply audio; no subtitle/chat fallback). Offline custom speech-model intake, emotion/intent clip labeling and true voice cloning are planned for Expansion M2 and are not required for playtesting; the Cloudflare Aura-2 provider gives each `voice_uuid` a consistent synthetic voice in the meantime.
- **Dead ventilation:** the only fan audio in the game is the boot-only `boot_fan_spinup` one-shot during the startup sequence. In-game ambience loops contain no air/hiss/fan/noise-bed layers (verified acoustically in `tests/test_art.gd`).
- **First-person crouch:** the FP body and camera are synchronized (FP crouch blend = eye progress) and the crouched FP body sits 0.80 m low with a gentle lean, so the camera stays clear of the torso/collar during crouch, crouch-walk and stand-up while still framing the chest lamp when looking down.
- **Hosting over the internet (UPnP):** clicking **Host Game** automatically asks the router (UPnP/NAT-PMP) to open the chosen UDP port in a background worker, then the Hub HUD shows **`FRIEND JOINS <public-ip>:<port>`** with a **COPY IP** button/F9 shortcut and status (`REQUESTING? ? UPnP PORT MAPPED`). If UPnP is disabled, no gateway answers, or the ISP uses CGNAT, the panel explains the fallback (LAN address / VPN / port forward) ? no download or router login is needed when UPnP works.
- **Art pack regeneration** requires Blender 4.2 (not bundled); only the generated `.glb`/textures/icons/fonts/previews and Python generators are committed. See `ART_DIRECTION.md` §12 for commands.
- **Port forwarding / NAT traversal** is manual. For internet play use port forwarding or a virtual LAN.

---

*See `ROADMAP.md` for the full design specification, interface contracts, RPC table, and milestone history.*
