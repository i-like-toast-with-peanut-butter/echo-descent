# Echo Descent - Art Pack Pipeline (`tools/art/`)

Reproducible, headless, CPU-only generation of the **Derelict Bunker** art pack. The Blender
geometry pipeline needs no Blender GUI and no third-party Python packages (numpy ships with
Blender for textures only); the complete 123-sound audio pack uses the **Python standard library only**
and runs with system Python 3.8+ as well as Blender's bundled Python.

```
tools/art/
  lib_art.py                  helper library (palette, bevel/tube/torus/prism builders, weathering, pivots, hierarchy: parent_to/add_group/set_orient, export, manifest)
  old_hw.py                   reusable 1970s-80s analog hardware helpers (CRT, gauge, toggle, knob, lamp, 7-seg, louvres, key bank, reel, handset, cord)
  assets_operator.py          operator_body recon robot (13 legacy root parts: torso, pelvis, legs, arms, sensor head, recorder backpack, 4 optics, flush chest lamp + child bones operator_shin_l/r, operator_forearm_l/r)
  assets_operator_variants.py operator_body_bulwark (Bulwark Mk II heavy frame) + operator_body_searcher (Searcher Mk III scout frame)
  assets_enemies.py           enemy_lurker (Lurker_Body, 4x Lurker_Leg_* -> Lurker_Shin_*, Lurker_Mandible_L/R, Lurker_Pedipalp_L/R, Lurker_EyeCluster), mimic_tell_eye
  assets_listener.py          enemy_listener - The Tympanum, original non-humanoid blind acoustic predator (blooming ear-drum dish + tuning forks, keeled chitin carapace, throat sonar sac, digitigrade talons, whip tail, folded mantis forelimbs; no eyes). 17-node rig: Listener_Body -> Listener_Tail, Listener_Hind_L/R -> Listener_Shin_L/R, Listener_Claws group -> Listener_Forelimb_UL/UR/LL/LR -> Listener_Forearm_*; root Listener_Ears, Listener_SonarGlow
  assets_watcher.py           enemy_watcher (sighted hunter reused from the old eyed/ear-fan Listener geometry; Watcher_Body -> Watcher_Head -> Watcher_Eyes, Watcher_Ear_L/R; Watcher_Leg_L/R -> Watcher_Shin_L/R; Watcher_Claws group -> Watcher_Arm_L/R -> Watcher_Forearm_L/R -> Watcher_Claw_L/R)
  assets_old_hw.py            retro-metal console/terminal/cache/rack builders (terminal_hub, terminal_vending, console_coop, supply_cache, override_panel, hub_console_bank, desk_terminal, server_rack)
  assets_facility.py          22 facility kit models (delegates the retro-metal builders above)
  assets_hub.py               hub_signal_dish, hub_generator (hub_console_bank delegated to assets_old_hw.py)
  assets_hub_round.py         hub_round_computer - 5.0 m ceiling-high round old-military mainframe (ring desk + 4 CRT terminals, stacked tape/patch/relay server spire, ceiling junction, cable trunks, TapeReel_0..11 spinner nodes under Core_TapeBay/Core_Spire)
  assets_heroes.py            hero_reactor_turbine, hero_culture_tank_broken (double-height hero-room landmarks)
  assets_fp_hand.py           fp_hand_r, fp_hand_l first-person robot gripper hands (pivot = palm/grip centre, forearm toward +Z)
  assets_items.py             8 active item_* pickups (item_flashlight removed in Expansion M1)
  build_all.py                runs the asset modules, exports assets/models/*.glb, merges asset_manifest.json
  build_textures.py           numpy tileable textures -> assets/textures/*.png
  build_icons.py              22 SVG UI icons -> assets/icons/icon_*.svg
  audio_dsp.py                stdlib-only DSP helpers for the sound pack (finish / finish_loop, tone/noise/click/thud/ring/sweep/whoosh/buzz/growl/chitter/wet-rip layers, WAV writer)
  audio_boot.py               the 10 boot/intro sound generators (unchanged ids, 16 kHz, crossfaded 4 s loops for boot_psu_hum / boot_static_bed)
  audio_sfx.py                gameplay sound generators: footsteps x16, player/robot x6, items/lamp x12, radio x7, world/traps x23, monsters x25, UI x8
  audio_ambience.py           ambience beds x7, music loops x2 (amb_chase_tension_loop, amb_airlock_relief_loop), beacon tick / drips / metal groans
  audio_sheet.py              stdlib-only PNG waveform contact sheet of the pack -> assets/previews/preview_sound_pack.png (1600x1000, colour-coded by category, white tick = loop-safe)
  build_audio.py              orchestrator for the complete 123-WAV pack -> assets/audio/*.wav (registry, orphan pruning, level/loop report; stdlib Python only)
  render_previews.py          low-key Cycles preview scenes -> assets/previews/*.png
  asset_manifest.json         machine-readable inventory (tris, verts, per-node pivots/bounds/materials, sizes)
```

## Regenerate

```powershell
$blender = "C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe"
$godot   = "C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe"

& $blender -b --factory-startup -P tools/art/build_all.py                       # all 45 GLBs + manifest (~12 s)
& $blender -b --factory-startup -P tools/art/build_all.py -- operator_variants  # only selected modules
& $blender -b --factory-startup -P tools/art/build_textures.py                  # 5 tileable PNGs (~1.6 MB)
& $blender -b --factory-startup -P tools/art/build_icons.py                     # 22 SVG icons
python tools/art/build_audio.py                                                 # 123 WAVs -> assets/audio/ (~5.6 MB, stdlib Python, 16 kHz mono PCM16)
& $blender -b --factory-startup -P tools/art/render_previews.py                 # all 12 Blender preview scenes (~7 min CPU)
& $blender -b --factory-startup -P tools/art/render_previews.py -- chassis_variants fp_view

& $godot --headless --path . --import --quit
& $godot --headless --path . --script C:\path\to\art_test_runner.gd             # temp SceneTree runner calling tests/test_art.gd
& $godot --headless --path . res://tests/test_runner.tscn
```

Modules: `operator`, `operator_variants`, `enemies`, `listener`, `watcher`, `facility`, `hub`, `hub_round`, `heroes`, `fp_hand`, `items` (`build_all.py -- --list`). After deleting an asset id, also prune its key from `asset_manifest.json` (`merge_manifest()` only adds/updates entries; e.g. `item_flashlight` in Expansion M1).

## Conventions

- Metres; Blender +Y is front / +Z up -> after glTF Y-up conversion models face Godot **-Z**.
- Origin at feet/base centre unless documented in `ART_DIRECTION.md` §3/§6 or `asset_manifest.json`
  (`blast_door` centre, `ceiling_light` top mount, `wall_pipe_set` wall plane, `override_panel`
  mounting plane, `supply_cache` lid hinge, part-joint pivots on `operator_body*`).
- Geometry is built in world space; pivots are applied at export (mesh shifted by `-pivot`,
  `object.location = pivot`). Hierarchy: `parent_to(child, parent)` declares glTF children (pivots stay
  world-space in the builder; the exporter converts to parent-relative local transforms), `add_group(name,
  pivot)` makes an empty Node3D group node, `set_orient(name, rot_z)` gives a node a basis rotation
  (local Z spin axis for the mainframe `TapeReel_*`; mesh is baked with the inverse rotation). Manifest
  objects list `kind` (mesh/group), `parent`, `children`, world `pivot_godot`, `orient_z_deg`,
  `subtree_tris` and `subtree_bounds_godot_*`. All operator chassis variants share the 13 legacy part
  node names + exact chest lamp pivot `(0, 1.37, -0.19)` / lens local `(0, 0, -0.035)` / rest
  `(0, 1.37, -0.225)`, and add `operator_shin_l/r` (knees) + `operator_forearm_l/r` (elbows) as child
  bones of `operator_leg_l/r` + `operator_arm_l/r`.
- Materials are Principled BSDF only with stable names (`M_*`, `E_*`, `Suit_*`, `VisorGlow*`,
  `Screen`, `LampLens`, `PowerCore*`, `Specimen`, creature names). Runtime tinting/restyles use these names.
- Weathering helpers: `add_moss`/`add_clump`, `add_streak`, `add_puddle` (low-poly clumps, rust
  drips, slime/water polygons). Bounds include their overhang.
- Audio pack (`assets/audio/`, 123 WAVs, ~5.6 MB, 16 kHz mono PCM16): **original stdlib-Python synthesis only** (no samples/downloads),
  DC-free, faded one-shots, crossfaded click-free loops (`finish_loop`), peak -6.0..-2.3 dBFS, RMS -24..-7.5 dBFS, no clipping.
  Categories/buses (`scripts/art/audio_library.gd`, `class_name ArtAudio`): `ui_*` -> `UI` (-8 dB);
  `amb_chase_tension_loop`, `amb_airlock_relief_loop` -> `Music` (-10 dB); other `amb_*`, `ghost_whisper_bed`, `gas_hiss_loop` ->
  `Ambience` (-14 dB); `radio_*` -> `Radio` (else `SFX`); everything else -> `SFX` (-5 dB; footsteps -7 dB); missing bus -> `Master`.
  Loop-safe ids (15, `ArtAudio.LOOP_SAFE_IDS`): `boot_psu_hum`, `boot_static_bed`, `player_servo_loop`, `radio_static_loop`,
  `elevator_motor_loop`, `tripwire_hum_loop`, `gas_hiss_loop`, `ghost_whisper_bed`, `amb_hub_hum_loop`, `amb_corridor_loop`,
  `amb_hero_drone_loop`, `amb_airlock_hum_loop`, `amb_chase_tension_loop`, `amb_airlock_relief_loop`, `amb_electrical_buzz_loop`.
  API: `SOUND_IDS`, `LOOP_SAFE_IDS`, `ids()`, `loop_safe_ids()`, `normalize_id(id)`, `has_sound(id)`, `stream(id)`,
  `is_loop_safe(id)` / `is_loop(id)`, `category(id)`, `category_ids(cat)`, `bus_for(id)`, `resolve_bus(id, bus_override)`,
  `default_volume_db(id)`, `play_one_shot(parent, id, volume_db=-6.0, pitch_scale=1.0, bus_override="")`,
  `play_loop(parent, id, volume_db=-6.0, fade_in=0.0, bus_override="")`,
  `play_spatial(parent, id, world_pos, volume_db=0.0, pitch_scale=1.0, max_distance=24.0, unit_size=4.0)`,
  `variation_id(base_id, index, count=4)`, `random_variation(base_id, count=4, rng=null)`, `clear_cache()`.
  Full inventory / durations / sizes: `ART_DIRECTION.md` §9.3; generator files: `audio_dsp.py`, `audio_boot.py`, `audio_sfx.py`,
  `audio_ambience.py`, `audio_sheet.py`, `build_audio.py`. Waveform contact sheet: `assets/previews/preview_sound_pack.png`.
- Do **not** commit Blender binaries, the portable zip, `.blend` caches, `__pycache__`, `.pyc` or
  downloaded audio. `tests/test_art.gd` scans `tools/art` and `assets` for forbidden files.
- Asset ids, node names and the runtime API (`ArtLibrary`, `ArtMaterials`, `ArtTheme`, `ArtAtmosphere`,
  `ArtAudio`, `ArtFx`, `RigAnimator`) are contract; see `ART_DIRECTION.md` §8-§11. `ArtFx` (`scripts/art/fx_library.gd`) +
  `scripts/art/shaders/chest_lamp_cone.gdshader` build the soft additive chest-lamp beam cone (Expansion M1).
  `RigAnimator` (`scripts/art/rig_animator.gd`, Milestone 6.5 Phase A) is the pure static gait helper (advance_phase,
  step_swing, step_lift, bob, weight_shift, turn_lean, idle_breath, step_crossed, damp, damp_vec, damp_angle, crouch_amount).
- Enemies: `enemy_listener.glb` is **The Tympanum** (`assets_listener.py`), an original non-humanoid blind acoustic
  predator: Listener_Body (origin) -> Listener_Tail, Listener_Hind_L/R -> Listener_Shin_L/R, Listener_Claws (group at
  origin) -> Listener_Forelimb_UL/UR/LL/LR -> Listener_Forearm_UL/UR/LL/LR; root Listener_Ears + Listener_SonarGlow
  (shared dish/neck hub pivot Godot (0, 1.24, -0.44); E_Bio_Green only on SonarGlow). Zero eye nodes / `Eye_*`
  materials; palette keys `Hide_Blue` + `Vein_Green`. `enemy_watcher.glb` is the sighted Watcher (Watcher_Body ->
  Watcher_Head -> Watcher_Eyes (pivot 0, 1.757, -0.509), Watcher_Ear_L/R; Watcher_Leg_L/R -> Watcher_Shin_L/R;
  Watcher_Claws group -> Watcher_Arm_L/R -> Watcher_Forearm_L/R -> Watcher_Claw_L/R; `E_Gaze_Amber` primary eye glow,
  `E_Cyan` aux eyes, `Eye_Dark` pupils). `enemy_lurker.glb`: Lurker_Body -> Lurker_Leg_FL/FR/RL/RR ->
  Lurker_Shin_FL/FR/RL/RR, Lurker_Mandible_L/R, Lurker_Pedipalp_L/R; Lurker_EyeCluster. All stand at the origin, face
  Godot -Z, and are built with `tools/art/lib_art.py` helpers.
- Hub centrepiece: `hub_round_computer.glb` (`assets_hub_round.py`) is a 5.0 m ceiling-high round old mainframe/server -
  `Ring_Desk`, `Terminal_A..D` (45/135/225/315 deg, pivots r 2.02), `Core_Column`, `Core_TapeBay`, `Core_Spire`, `CeilingJunction`
  (flange top z 5.00), `CableTrunk` (ceiling-to-floor drops + floor loops, max radius ~3.05 m) + 12 reel nodes `TapeReel_0..11`
  (0..3 under `Core_TapeBay`, 4..11 under `Core_Spire`; pivot at hub centre, local Z = reel spin axis, reel face along −Z, spin `rotation.z`). Origin floor
  centre; no collision; dim emissives only (`Screen`, `E_Amber`, `E_Green`, `E_Red`, `E_Teal`, `E_Warm`). Preview:
  `preview_hub_round_computer.png`.
- Movable mechanism nodes (Milestone 6.5 Phase A): `blast_door` -> `BlastDoor_Bolt_L/R` (slide local X); `tripwire_emitter` ->
  `Emitter_Rotor` (yaw, pivot 0, 0.94, 0) -> `Emitter_Lens` (pitch/spin, pivot 0, 1.025, -0.275); `vent_grate` -> `Vent_Louvers`
  group -> `Vent_Louver_0..8` (rotate local X); `elevator_arch` -> `Elevator_Ring` (spin local Z, pivot 0, 2.55, -0.43),
  `Elevator_Beacon_L/R`; `supply_cache` `Cache_Body` -> `Cache_Lid`; `hub_signal_dish` -> `Dish_Rotor` (pitch local X, pivot
  0, 1.63, 0); `hub_generator` -> `Generator_Flywheel_L/R` (spin local X, pivots -/+0.43, 1.17, 0.02). Full table in
  `ART_DIRECTION.md` §6.2 / `asset_manifest.json` (`parent`, `pivot_godot`, `orient_z_deg`).
- Engine previews not rendered by Blender: `preview_chest_lamp_cone.png` and `preview_enemies_corridor.png`
  (1280x720 Godot Compatibility captures of dark corridor scenes using ArtFx + the enemy GLBs).

