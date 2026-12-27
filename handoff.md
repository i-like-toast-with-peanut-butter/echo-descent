# Echo Descent — Pause / Handoff Notes

**Paused:** 2026-12-27 (user needed to shut down the laptop).
**Repo:** `C:\ai projects\games\horror game` — branch `master`, last clean milestone commit `3d51726` (Milestone 3).
**Godot:** `C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe`
**Blender:** `C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe`

## Objective
Build "Echo Descent": an 8-player 3D first-person co-op roguelite horror game in Godot 4.3+ (GDScript, minimal .tscn, procedural runtime+Blender art). The user then asked for a major art/pacing/direction update: run-down dark underground bunker (grey concrete/moss/rusted steel, little light, small corridors + a few bigger interesting hero rooms), older-metal consoles, an old-TV/old-camera scanline UI blended with modern readability, walkie-talkie power/hold mechanics, and a first-person body + item hand view with chest-mounted flashlight (F).

## Committed milestones
- `63d9e34` M0: repo + ROADMAP.
- `7c14669` M1: core runtime, network, gameplay, level, enemies, voice pool, UI foundations.
- `93a7d4b` M2: playable solo loop, HubUI/AirlockUI/PauseMenu, solo probe (102 checks).
- `3d51726` M3: multiplayer sync, full proximity VOIP/radio, context gating, multi-process ENet probe (`tools/mp_check.ps1`), plus partial early art pack files.

## Work completed after M3 but NOT yet committed (Milestone 3.5 in progress; snapshot in the pause/WIP commit)
- Art pack: 42 Blender `.glb` models (`assets/models/`), textures, 22 SVG icons, OFL fonts, ArtLibrary/ArtMaterials/ArtTheme/ArtAtmosphere/shaders (`scripts/art/`), `ART_DIRECTION.md`, `tests/test_art.gd`, generation scripts (`tools/art/`). Operator chest lamp (`operator_chest_lamp`), `fp_hand_r/l` viewmodels.
- Gameplay: `PlayerAvatar`/`WorldItem`/`CoopConsole` use art models with fallbacks; first-person body view; camera-space hand + per-item holds/use animations; chest-mounted flashlight with `F`; Walkie-Talkie power model (`walkie_on` default off, `walkie_charge` 100, 0.3%/s drain, auto-off at 0, Battery Pack +25% walkie charge, equipped = selected slot; ON lets you hear radio from any slot, transmit only ON + equipped + V). `ItemDatabase` descriptions updated. `tests/test_gameplay.gd` 344 checks.
- Voice: `VoiceService.set_walkie_state(powered_on, equipped)`, receive/transmit/play_radio_clip gating, new stats; tests `_test_walkie_gating` in `tests/test_net.gd`. MP probe updated to power walkies on (host 59 + client 5 checks).
- Lead: `GameSession.report_walkie_state`, walkie fields in cached player state + save JSON (`walkie_on`, `walkie_charge`), peer_states reset at fresh descent, `tests/mp_probe.gd/.tscn`, `tools/mp_check.ps1`, `tools/check.ps1` now runs the MP probe (5 stages + MP), README/ROADMAP updates, `screenshots/` gallery (18 images + `index.html`), test_runner now invokes art suite.
- Level: derelict-bunker redesign — corridors 2.3 m wide / 2.8 m high, grid 23 m, hero rooms 2–4 per floor (reactor_hall, specimen_chamber, collapsed_storage, control_archive, lift_bay) 14–18 m / 5–6.5 m tall, hero props, wet/moss/rust materials, near-black lighting, kit dressing, rethemed Hub/Airlock, narrow-corridor traps, hero detour routing fix, enemies excluded from blast-door rooms, hub/lift-bay/airlock lighting/label polish done. `tests/test_level.gd` 7708 checks.
- Enemies/traps: Listener/Lurker GLB models + pulses, blast door/frame/override/tripwire emitter/vent art, narrow-corridor steering fix; Listener nameplate above head + darker organics. Enemy unit 257, facility 51.
- UI: bunker art theme applied everywhere (`ui_art.gd` bridge, fonts/icons/CRT overlay/hallucination shader), walkie HUD chip states + hotbar `PWR xx% · ON/OFF`; `tests/test_ui_save.gd` 606 checks.
- `project.godot`: `[audio] driver/enable_input=true` added.
- Last verified full pipeline (before the three in-flight final passes): `tools/check.ps1` PASSED — test runner 283, solo 102, MP host 59 / clients 5, boot clean; art tests 994; gameplay 344; enemies 257+51; level 7708; voice 298+; UI 606.

## Pause-time agent status update
- **UIAndSaveSystemAgent:** finished the old-TV/CRT + modern blend before pausing; `tests/test_ui_save.gd` 632/0, `test_runner` 283/0, solo probe 102/0, `check.ps1 -SkipMP` passed; CRT screenshots in temp (`ui_scratch/shots/crt_*.png`); no files mid-write.
- **GameplayAndInventoryAgent:** viewmodel/torso polish code edits in `player_controller.gd`/`player_avatar.gd` are written, but `tests/test_gameplay.gd` was mid-update and screenshot/test verification was not finished. Re-run/complete gameplay tests and inspect viewmodel after resume.
- **ArtAndAssetsAgent:** paused cleanly with the retro-metal console rebuild **partially done**: new old-analog hardware builders and palette materials are written (`tools/art/old_hw.py`, `tools/art/assets_old_hw.py`, palette updates in `tools/art/lib_art.py`), but they are **not yet wired into** `tools/art/assets_facility.py` / `tools/art/assets_hub.py`, and the GLBs/manifest/previews/ART_DIRECTION/tests were not rebuilt or verified. On resume: splice these builders into the console builders, run `tools/art/build_all.py`, re-render previews, update docs/tests, import, and inspect screenshots.
- **UI/Art retrospective tweaks:** UI agent reported CRT pass complete, but verify Art shader/asset edits didn't conflict.

## In-flight at pause (do these first on resume)
Three subagents were asked to pause; their final passes may be partially written or completed:
1. **ArtAndAssetsAgent** — retro-metal console rebuild: older riveted steel/analog CRT hardware for `terminal_hub`, `terminal_vending`, `console_coop`, `supply_cache`, `override_panel`, `hub_console_bank`, `desk_terminal`, `server_rack`; preserve model IDs, material names used by code (`Screen`, `E_Cyan`, `E_Amber`, `E_Teal`, `E_White`, etc.), sizes/pivots; regenerate previews/tests/manifest/ART_DIRECTION.
2. **UIAndSaveSystemAgent** — old-TV/old-camera + modern readability pass: restrained scanlines/soft phosphor/vignette on HUD/modals/menu, OSD/viewfinder motifs, CRT-glass panels; keep 1280×720 readability/tests; tune overlay strengths via existing CRT shader/UIArt.
3. **GameplayAndInventoryAgent** — viewmodel/torso polish from Art review: reduce hand/arm scale + fill light (~0.72–0.78 hand scale, fill ~0.3, darker per-instance glove/sleeve/cuff), shrink/lower/darken FP torso, make chest lamp lens readable looking down; recapture shots.

Check for their messages/status when the harness resumes. If any file is half-written, `git diff` / rerun import and finish or revert that part. The pause checkpoint commit contains whatever was complete at shutdown; treat it as WIP, not final M3.5.

## Exact next steps
1. `git status` / `git log` — inspect WIP snapshot; run `godot --headless --path . --import --quit` and fix any transient parse errors from paused agents.
2. Verify/finish Art retro consoles + UI old-TV blend + Gameplay viewmodel/torso polish. Inspect any new temp screenshots; recapture `assets/previews/integration_*.png` (main menu, hub, corridor, hero, airlock, vending) and refresh `screenshots/` gallery images so they show the new consoles/UI.
3. Run full suite: `powershell -ExecutionPolicy Bypass -File tools/check.ps1` (includes MP probe). Also run domain suites if touched (`tests/test_art.gd`, `test_gameplay.gd`, `test_ui_save.gd`, `test_enemies.gd`, `test_level.gd`, `test_net.gd`, `test_voice.gd`) via temp runners/APPDATA isolation.
4. Mark **Milestone 3.5** checkboxes `[x]` in `ROADMAP.md` and commit `Milestone 3.5: ...` (include removal of tracked `tools/art/__pycache__/*.pyc` already staged as deleted; `.gitignore` now ignores `__pycache__/`).
5. Continue original roadmap:
   - **M4** Host-only AI Director/Whisper/LLM/TTS/splicing audit/finalization (largely implemented and mocked-tested; check TTS fast-fail, live speech gating, generated clip sync, Mimic playback with walkie-off gating; add mock-server tests/screenshots of subtitles).
   - **M5** meta-progression/save-load/endless scaling audit (mostly implemented; verify upgrades, Core Data, saved resume, late-join economy; optional balance pass — enemies currently lethal when idle, vending costs; dead-player emergency kit already added).
   - **M6** remaining polish (audio/haptic/visual feedback, UI control tips, docs, README refresh, recapture screenshots).
   - **M7** expand verification/hardening (`test_runner` includes art suite; add tests as needed; check for regressions; consider runtime user-data cleanup). Note `tests/test_runner.gd` currently calls `test_art.run_all()` and expects zero failures.
   - **M8** release candidate docs, final checks, final commit/tag.
6. Before final delivery, clean **runtime user data** created by probes in `%APPDATA%\Godot\app_userdata\Echo Descent\` (profile.cfg with test Core Data/saves, host_settings.cfg leftover `director_enabled=false`, voice_pool test dirs `probe-voip-*`, saves/run_slot_*.json); the game should start fresh for the user. Do not delete anything under the repo except caches.
7. Keep the user's design preferences front and center: dark derelict bunker, grey concrete/moss/rusted steel, sparse failing lights, tight corridors with larger hero rooms, old-metal consoles, subtle old-TV scanlines + modern legibility, chest-mounted F flashlight, first-person body/hand/item-use animations, walkie power/hold-gating mechanics.

## Useful commands
- Godot import: `& $g --headless --path . --import --quit`
- Full pipeline: `powershell -ExecutionPolicy Bypass -File tools/check.ps1` (`-SkipMP` optional)
- Solo probe only: `& $g --headless --path . res://tests/solo_loop_probe.tscn`
- MP probe: `powershell -ExecutionPolicy Bypass -File tools/mp_check.ps1`
- Blender rebuild art: `& $blender -b --factory-startup -P tools/art/build_all.py` (then textures/icons/previews per `ART_DIRECTION.md` §12)
- Test runner scene: `& $g --headless --path . res://tests/test_runner.tscn`

## Known issues / notes
- Headless dummy-renderer prints harmless `Parameter "m" is null ... mesh_get_surface_count` on teardown; `check.ps1` ignores it.
- Residual host-side in-flight unreliable state RPC warnings on scene swaps/clients leaving (harmless; client side fixed via scene-ready handshake).
- `tests/test_runner` count 283 includes aggregated runtime suites; domain suites have their own counts (art 994, gameplay 344, UI 606, voice 298, net, enemies 257+51, level 7708) — re-run after latest passes since art/UI/gameplay agents were mid-edit at pause.
- Runtime user data currently contains test artifacts (Core Data/`host_settings.cfg` director disabled/saves/probe voice dirs) — clean before delivery.
- `screenshots/` gallery currently uses pre-retro-console/pre-old-TV screenshots; refresh after those passes finish.
