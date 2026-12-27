# Echo Descent — Art Pack Pipeline (`tools/art/`)

Reproducible, headless, CPU-only generation of the **Derelict Bunker** art pack. Nothing here
needs the Blender GUI, external textures or third-party Python packages (numpy ships with Blender).

```
tools/art/
  lib_art.py            helper library (palette, bevel/tube/torus/prism builders, weathering, export, manifest)
  assets_operator.py    operator_body (13 named parts: suit, limbs, helmet, backpack, 4 visors, shoulder lamp)
  assets_enemies.py     enemy_listener, enemy_lurker, mimic_tell_eye
  assets_facility.py    22 facility kit models (terminals, cache, elevator, doors, crates, tank, racks, pipes...)
  assets_hub.py         hub_signal_dish, hub_generator, hub_console_bank
  assets_heroes.py      hero_reactor_turbine, hero_culture_tank_broken (double-height hero-room landmarks)
  assets_fp_hand.py     fp_hand_r, fp_hand_l first-person viewmodel hands (pivot = palm/grip centre, forearm toward +Z)
  assets_items.py       9 item_* pickups
  build_all.py          runs the asset modules, exports assets/models/*.glb, merges asset_manifest.json
  build_textures.py     numpy tileable textures -> assets/textures/*.png
  build_icons.py        22 SVG UI icons -> assets/icons/icon_*.svg
  render_previews.py    low-key Cycles preview scenes -> assets/previews/*.png
  asset_manifest.json   machine-readable inventory (tris, verts, per-node pivots/bounds/materials, sizes)
```

## Regenerate

```powershell
$blender = "C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe"
$godot   = "C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe"

& $blender -b --factory-startup -P tools/art/build_all.py                       # all 40 GLBs + manifest (~8 s)
& $blender -b --factory-startup -P tools/art/build_all.py -- operator items     # only selected modules
& $blender -b --factory-startup -P tools/art/build_textures.py                  # 5 tileable PNGs (~1.6 MB)
& $blender -b --factory-startup -P tools/art/build_icons.py                     # 22 SVG icons
& $blender -b --factory-startup -P tools/art/render_previews.py                 # 9 previews (~5 min CPU)
& $blender -b --factory-startup -P tools/art/render_previews.py -- corridor hero_rooms

& $godot --headless --path . --import --quit
& $godot --headless --path . --script C:\path\to\art_test_runner.gd             # temp SceneTree runner calling tests/test_art.gd
& $godot --headless --path . res://tests/test_runner.tscn
```

Modules: `operator`, `enemies`, `facility`, `hub`, `heroes`, `fp_hand`, `items` (`build_all.py -- --list`).

## Conventions

- Metres; Blender +Y is front / +Z up → after glTF Y-up conversion models face Godot **−Z**.
- Origin at feet/base centre unless documented in `ART_DIRECTION.md` §3/§6 or `asset_manifest.json`
  (`blast_door` centre, `ceiling_light` top mount, `wall_pipe_set` wall plane, `override_panel`
  mounting plane, `supply_cache` lid hinge, part-joint pivots on `operator_body`).
- Geometry is built in world space; pivots are applied at export (mesh shifted by `-pivot`,
  `object.location = pivot`).
- Materials are Principled BSDF only with stable names (`M_*`, `E_*`, `Suit_*`, `VisorGlow*`,
  `Screen`, `LampLens`, `PowerCore*`, `Specimen`, creature names). Runtime tinting uses these names.
- Weathering helpers: `add_moss`/`add_clump`, `add_streak`, `add_puddle` (low-poly clumps, rust
  drips, slime/water polygons). Bounds include their overhang.
- Do **not** commit Blender binaries, the portable zip, `.blend` caches, `__pycache__` or `.pyc`.
  `tests/test_art.gd` scans `tools/art` and `assets` for forbidden files.
- Asset ids, node names and the runtime API (`ArtLibrary`, `ArtMaterials`, `ArtTheme`) are contract;
  see `ART_DIRECTION.md` §8–§11.
