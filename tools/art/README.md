# Echo Descent - Art Pack Pipeline (`tools/art/`)

Reproducible, headless, CPU-only generation of the **Derelict Bunker** art pack. The Blender
geometry pipeline needs no Blender GUI and no third-party Python packages (numpy ships with
Blender for textures only); the boot audio pack uses the **Python standard library only** and
runs with system Python 3.8+ as well as Blender's bundled Python.

```
tools/art/
  lib_art.py                  helper library (palette, bevel/tube/torus/prism builders, weathering, pivots, export, manifest)
  old_hw.py                   reusable 1970s-80s analog hardware helpers (CRT, gauge, toggle, knob, lamp, 7-seg, louvres, key bank, reel, handset, cord)
  assets_operator.py          operator_body recon robot (13 named parts: torso, pelvis, legs, arms, sensor head, recorder backpack, 4 optics, flush chest lamp)
  assets_operator_variants.py operator_body_bulwark (Bulwark Mk II heavy frame) + operator_body_searcher (Searcher Mk III scout frame)
  assets_enemies.py           enemy_lurker, mimic_tell_eye
  assets_listener.py          enemy_listener - The Tympanum, original non-humanoid blind acoustic predator (blooming ear-drum dish + tuning forks, keeled chitin carapace, throat sonar sac, digitigrade talons, whip tail, folded mantis forelimbs; no eyes)
  assets_watcher.py           enemy_watcher (sighted hunter reused from the old eyed/ear-fan Listener geometry; Watcher_Body/Claws/Eyes)
  assets_old_hw.py            retro-metal console/terminal/cache/rack builders (terminal_hub, terminal_vending, console_coop, supply_cache, override_panel, hub_console_bank, desk_terminal, server_rack)
  assets_facility.py          22 facility kit models (delegates the retro-metal builders above)
  assets_hub.py               hub_signal_dish, hub_generator (hub_console_bank delegated to assets_old_hw.py)
  assets_hub_round.py         hub_round_computer - 5.0 m ceiling-high round old-military mainframe (ring desk + 4 CRT terminals, stacked tape/patch/relay server spire, ceiling junction, cable trunks)
  assets_heroes.py            hero_reactor_turbine, hero_culture_tank_broken (double-height hero-room landmarks)
  assets_fp_hand.py           fp_hand_r, fp_hand_l first-person robot gripper hands (pivot = palm/grip centre, forearm toward +Z)
  assets_items.py             8 active item_* pickups (item_flashlight removed in Expansion M1)
  build_all.py                runs the asset modules, exports assets/models/*.glb, merges asset_manifest.json
  build_textures.py           numpy tileable textures -> assets/textures/*.png
  build_icons.py              22 SVG UI icons -> assets/icons/icon_*.svg
  build_audio.py              stdlib-only procedural boot/intro WAV synthesis -> assets/audio/*.wav (10 files, 22,050 Hz PCM16 mono)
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
python tools/art/build_audio.py                                                 # 10 boot WAVs -> assets/audio/ (~823 KB, stdlib Python)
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
  `object.location = pivot`). All operator chassis variants share the 13 part node names and the
  exact chest lamp pivot `(0, 1.37, -0.19)` / lens local `(0, 0, -0.035)` / rest `(0, 1.37, -0.225)`.
- Materials are Principled BSDF only with stable names (`M_*`, `E_*`, `Suit_*`, `VisorGlow*`,
  `Screen`, `LampLens`, `PowerCore*`, `Specimen`, creature names). Runtime tinting/restyles use these names.
- Weathering helpers: `add_moss`/`add_clump`, `add_streak`, `add_puddle` (low-poly clumps, rust
  drips, slime/water polygons). Bounds include their overhang.
- Audio: 16-bit PCM mono 22,050 Hz WAVs, DC-free, short edge fades, peak-normalised -4..-6 dBFS,
  no clipping; `boot_psu_hum` and `boot_static_bed` are fade-loopable. Runtime helper is
  `scripts/art/audio_library.gd` (`class_name ArtAudio`): `stream(id)`, `play_one_shot(parent, id, volume_db, pitch_scale)`,
  `play_loop(parent, id, volume_db, fade_in)`, `ids()`, `has_sound(id)`, `is_loop_safe(id)`.
- Do **not** commit Blender binaries, the portable zip, `.blend` caches, `__pycache__`, `.pyc` or
  downloaded audio. `tests/test_art.gd` scans `tools/art` and `assets` for forbidden files.
- Asset ids, node names and the runtime API (`ArtLibrary`, `ArtMaterials`, `ArtTheme`, `ArtAtmosphere`,
  `ArtAudio`, `ArtFx`) are contract; see `ART_DIRECTION.md` §8-§11. `ArtFx` (`scripts/art/fx_library.gd`) +
  `scripts/art/shaders/chest_lamp_cone.gdshader` build the soft additive chest-lamp beam cone (Expansion M1).
- Enemies: `enemy_listener.glb` is **The Tympanum** (`assets_listener.py`), an original non-humanoid blind acoustic
  predator: Listener_Body + Listener_Claws (origin), Listener_Ears + Listener_SonarGlow (shared dish/neck hub pivot
  Godot (0, 1.24, -0.44); E_Bio_Green only on SonarGlow). Zero eye nodes / `Eye_*` materials; new palette keys
  `Hide_Blue` + `Vein_Green`. `enemy_watcher.glb` is the sighted Watcher (Watcher_Body, Watcher_Claws, Watcher_Eyes;
  `E_Gaze_Amber` primary eye glow, `E_Cyan` aux eyes, `Eye_Dark` pupils). Both stand at the origin, face Godot -Z, and
  are built with `tools/art/lib_art.py` helpers.
- Hub centrepiece: `hub_round_computer.glb` (`assets_hub_round.py`) is a 5.0 m ceiling-high round old mainframe/server -
  `Ring_Desk`, `Terminal_A..D` (45/135/225/315 deg, pivots r 2.02), `Core_Column`, `Core_TapeBay`, `Core_Spire`, `CeilingJunction`
  (flange top z 5.00), `CableTrunk` (ceiling-to-floor drops + floor loops, max radius ~3.05 m). Origin floor centre; no collision;
  dim emissives only (`Screen`, `E_Amber`, `E_Green`, `E_Red`, `E_Teal`, `E_Warm`). Preview: `preview_hub_round_computer.png`.
- Engine previews not rendered by Blender: `preview_chest_lamp_cone.png` and `preview_enemies_corridor.png`
  (1280x720 Godot Compatibility captures of dark corridor scenes using ArtFx + the enemy GLBs).

