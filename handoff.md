# Echo Descent — Handoff (Milestone 6.5 complete, playtest build)

**Repo:** `C:\ai projects\games\horror game` (branch `master`)
**Godot 4.3:** `C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe` (windowed: `...\Godot_v4.3-stable_win64.exe`)
**Blender 4.2.3:** `C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe`

## Status
- **Milestone 5 + Expansion M1:** commit `2f77ae1`.
- **Milestone 6.5 (complete):** this commit — full sound pack + audio wiring + animations + UI motion/audio + true darkness + fifth monster **The Gloam** + placeholder audit + docs/gallery.
- **Voice cloning / offline speech-model intake / emotion labeling:** deferred by user to **Expansion M2** (not started).
- **Next roadmap work (optional after playtest):** Expansion M2 (intent voice cache/pre-gen/backpack telemetry + offline voice intake/emotion-intent labels), M3 True Form/RE_DISGUISE, M4 AIRLOCK_SABOTAGE, M7 hardening, M8 release.

## Playtest build (launched at completion)
- Frozen snapshot copy: `%TEMP%\opencode\echo_playtest_snapshot` (excludes `.git/.godot/tests/tools/screenshots/build`), imported, launched windowed.
- Runtime user data was cleaned first so first launch shows the **Recovery Uplink intro** (profile reset). User data path: `%APPDATA%\Godot\app_userdata\Echo Descent\`.
- Quick controls: WASD move, Shift sprint, Ctrl/C crouch, F chest lamp, E interact, LMB use, 1–4 hotbar, G drop, V radio PTT (walkie selected + ON), Esc pause. Starting kit = Walkie-Talkie only. Host Game (UDP 8910) works solo or with friends; clients need no API keys. README has a "Playtest with friends" section (LAN / UDP 8910 / virtual LAN / firewall).
- To relaunch latest build fresh: copy working tree to a temp snapshot, run `godot --headless --path <snapshot> --import --quit`, then `Godot_v4.3-stable_win64.exe --path <snapshot>`.

## Verified counts (final)
- `tools/check.ps1`: **VERIFICATION PASSED** — runner **314/314**, solo **103/103**, MP host **59** + client **5** (+ late 0), boot smoke OK, import/check-only OK.
- Art + audio (`tests/test_art.gd`): **4,077 passed** (46 GLBs, 129 WAVs/15 loop-safe, Gloam rig/dark palette/E_Gloam, rigs/pivots, previews, docs).
- Level (`tests/test_level.gd`): **8,068 passed** (true darkness, 5-kind roster, animations, audio, labels 23/0/9).
- Enemies: **523 unit + 61 facility**.
- Gameplay: **812**.
- UI/save: **1,000** (standalone).
- Voice/AI: **570 standalone / 441 sync** (mock-HTTP, layering, Radio bus DSP).
- Net (`test_net`): all checks passed standalone (`run_all`).
- Note: running `test_net` after gameplay in one custom process showed 4 cross-suite VoiceService state failures; standalone `test_net` and `test_runner` pass. Not a product bug, but don't combine those two suites in one process without resetting VoiceService state.

## What landed in M6.5
- **Art:** articulated rigs for Listener/Watcher/Lurker/3 operator chassis/traps/hub mechanisms + `scripts/art/rig_animator.gd` (`RigAnimator`); glTF hierarchy + world pivots in manifest. **46th model `enemy_gloam.glb`** (15,610 tris, 14 nodes, dark matte Gloam_Hide/Rag/Ash/Bone/Claw/Rust/Moss + E_Gloam eyes 0.15 base, previews `preview_enemies.png` 4-monster lineup + `preview_gloam.png`). **129 WAVs** (6 Gloam ids) via `tools/art/build_audio.py` + `audio_*.py`, waveform sheet `preview_sound_pack.png`.
- **ArtAudio (`scripts/art/audio_library.gd`):** registry + `play_one_shot/play_loop/play_spatial`, category/bus routing, `variation_id/random_variation`, loop-safe flags, cache. Buses in `default_bus_layout.tres`: `Master` (limiter) ← Music/Ambience/SFX/UI/Voice ← VOIP/Radio (+VoiceCapture). `VoiceService` adds Radio HighPass→Distortion→LowPass idempotently even though Radio is predefined.
- **Gameplay:** `PlayerAvatar` articulated walk/sprint/crouch/idle locomotion auto-driven from actual displacement (no moonwalk, teleport reset, remotes/Mimic automatic); `PlayerAudio` local cues (footsteps via gait foot-plant events, servo loop, equip/swap/drop/pickup, walkie on/off, chest lamp+flicker, battery, stun swing/zap, motion sensor, keycard, power cell, robot hurt/stun/death/reboot, `ghost_whisper_bed` hallucination bed).
- **Enemies:** distance-driven gait in `base_enemy.gd`, `_rpc_enemy_gait(phase,speed)` + anim hooks; full state animations for Listener/Watcher/Lurker/Mimic; trap animations (blast-door bolts/slab bounce, tripwire rotor kick/sag, vent louvers) and SFX via `ActorSfx`; legacy synthesized trap beeps/hiss/slam removed. **`GloamEnemy`**: 80 HP, wander 1.0 m/s → relentless stalk 2.35 m/s, claw 55 dmg / 2.4 s cd / 0.65 s windup / 1.9 m, stun 5 s, grace 7 s; detects via LOS 8.5 m / noise 14 m / lamp 11 m; solid always, dark-matte blend, host chest-lamp reveal via `FLAG_GLOAM_LIT=32` (albedo ×2.9, E_Gloam 0.04→2.8); per-state/per-wander SFX; bestiary "The Gloam".
- **Level:** true darkness (ambient 0.0035, fog light 0.012/density 0.072, bg ~0.0006, glow 0.18/0.45/0.02 threshold 1.15, corridor lenses 0.014/0.028, **zero corridor live lights**, non-emissive doorway paint, >=1 unlit ordinary room/floor; lamp-off captures mean ≤0.0004, p99 0). 5-kind roster `clampi(5 + floor/2, 5, 10)`, Gloam dynamic spawn via `gloam_enemy.gd` (fallback Lurker). Mechanism animation (`world_anim.gd`: reels/LEDs/dish/flywheels/elevator rings/beacons/console pulse+press/cache lid/lamp flicker/Airlock ring/status) and audio (`level_audio.gd`: ambience beds, seeded drips/groans, console/cache/elevator/airlock cues, clean scene-exit cleanup).
- **UI:** motion polish (CRT modal power transitions, hotbar/battery/walkie pulses, shared cursor blink, pause freeze) + SFX (`ui_modal_open/close`, click/hover/confirm/error/ready-confirm, typewriter ticks at 1 per ~4 chars; UI restricted to 8 `ui_*` ids).
- **Network:** radio/PTT cues (`walkie_ptt_down/up`, squelch, owned static bed, hijack surge) with diagnostics `get_audio_cue_stats()`; Radio DSP fix; VOIP/gating untouched.
- **Lead:** test_runner updated for 5 kinds/Gloam + 19 bus checks; README, ROADMAP, ART_DIRECTION §14 placeholder audit, 37-image gallery (`screenshots/index.html` incl. true-black lamp-off/on corridors and Gloam render).

## Known notes / caveats
- **3 reserve audio ids unused:** `console_error`, `door_close`, `amb_chase_tension_loop` (valid assets; future hooks). Documented in audit.
- **Armed laser tripwire** still emits its own red beam + light, so it is visible in a dark corridor (intended hazard telegraph; Level's true-black captures excluded tripwire corridors).
- **Enemy death poses:** rig collapse applies, but existing death visibility flag may hide `_visual_root` before the pose reads; optional polish.
- **No monitor needed for no-mic playtesting**, but microphone capture/VOIP requires a non-headless run with input+output audio devices.
- **Voice cloning deferred** to M2; README notes no recorded external audio imported; all 129 WAVs are original in-repo synthesis.
- Handoff / previous pause notes are obsolete; this file is current.

## Post-6.5 user-directed UI / physics / lamp update (COMPLETE)
- **HUD declutter (UI):** removed ZonePanel/top-left instruction plate, ResourcesPanel/top-right counters, VitalsPanel/bottom-left health/stamina/battery bars + ControlsHint. New top-left `HUDRoot/BodyStatus` (`_ChassisStatus` pure draw): compact front-view robot silhouette + `CHASSIS nn%`, 5 visual states (intact/light/heavy/critical/dead), health read-only. New `HUDRoot/BottomCenter/StaminaBar` 200x5 px: hidden when full/unused, visible while below full/sprinting, fades 0.5 s after 3 s grace at full; pause freezes, death hides. No HUD battery display; notifications moved to y=74. UI suite **1,017**.
- **In-world screens (Level):** `scripts/level/info_screens.gd` + `info_screen_link.gd`; `HubBriefingScreen` 7.0x1.84 m (controls + DESCENT PROTOCOL mission, 6 labels) at (1.85,2.14,11.86) facing hub centre; `HubResourceBoard` 3.4x1.84 m (4 labels) at (-3.75,2.14,11.86); `AirlockResourceScreen` 2.15x1.60 m (4 labels) at (5.82,2.18,4.88). Live Research/Scrap/Core Data via `economy_changed` + `profile_updated` + 0.35 s fallback poll. Label counts Hub **33** / facility **0** / Airlock **13**; no new lights/colliders (wall-mounted).
- **Chest-lamp battery dimming (Gameplay):** `PlayerController.lamp_power_for_ratio(ratio)=pow(clamp(ratio,0,1),0.85)`; local chest SpotLight energy `4.1*power`, additive cone energy/alpha, lens/warm/FP emissives all scale monotonically; 0% -> light/cone hidden, lens dark; range/angle unchanged; Battery Pack restore brightens immediately. `PlayerAvatar.set_lamp_power(power)` / `get_lamp_power()`; remote proxies dim from synced `battery_ratio`; Mimic copies target's lamp power through disguise payload (`lamp_power`) + reliable `"lamp"` event `{"on","range","power"}`, event without power is legacy-safe. Windowed captures `lamp_100/50/15/05.png`. Gameplay suite **851**.
- **Console physics (user bug "consolses have no physics"):** all consoles/caches now have child `StaticBody3D` `SolidBody` + `BoxShape3D` `SolidShape`, layer `COLLISION_WORLD | COLLISION_INTERACT` (3), mask 0, so CharacterBody players/enemies are blocked while the interaction ray hitting the solid resolves up one parent to the interactable/prompt. Colliders: `scripts/level/interact_solid.gd` specs - HubTerminal terminal_hub 1.14x1.92x0.80 @ (0,0.96,0.03), terminal_vending 1.12x1.98x0.82 @ (0,0.99,0.03), override-panel-on-post 0.78x1.94x0.50 @ (0,0.97,0.12); SupplyCache 1.12x0.88x0.94 @ (0,0.44,-0.02); CoopConsole (`coop_console.gd`) 1.10x1.48x0.86 @ (0.02,0.74,-0.075); blast-door `OverridePanel` SolidBody under `ConsoleRig/OverridePanel` 0.54x1.92x0.80 (ConsoleRig-local centre (-0.05,-0.04,0), covers floor to 1.92 m). Spawn ring/pods/cache clearance verified; helper getters `get_solid_body()/get_solid_collider()`.
- **Verification:** full `tools/check.ps1` **VERIFICATION PASSED** - runner **317/317**, solo **103/103**, MP host **59** + client **5**, boot OK. Standalone: art **4,077**, level **8,113**, gameplay **851**, UI **1,017**, enemies **550 unit + 63 facility**, voice **570 standalone / 441 sync**, net standalone all pass (don't run test_net after gameplay in one process; shared VoiceService state causes 4 false failures; standalone/check.ps1 fine).
- **Gallery:** `screenshots/index.html` now **43** images, added decluttered HUD, body damage + stamina, Hub briefing/resource CRT screens, Airlock ledger.
- **Post-6.5 commit:** recorded with this update (after `2c708eb`).

