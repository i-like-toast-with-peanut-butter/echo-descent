# Echo Descent — Art Direction & Integration Guide

> **Theme:** *Derelict Bunker* — an abandoned Cold-War-era deep research bunker that has been sealed, damp and forgotten for decades. Analog military/industrial hardware rotting in the dark, concrete weeping rust and moss, and most of the world visible only in the weak cone of a flashlight.
>
> **Owner:** ArtAndAssetsAgent. **Phase 1 (this delivery):** assets, runtime art library, material library, UI theme, fonts, icons, generated textures, shaders, previews and this guide. Nothing outside `assets/**`, `scripts/art/**`, `tools/art/**`, `ART_DIRECTION.md` and `tests/test_art.gd` has been modified. **Phase 2 (Lead-coordinated):** swap the runtime primitives in domain scripts using the Integration Map in §11.

---

## 1. Creative Direction

**What it is**

- A run-down, abandoned underground bunker fused with analog industrial horror: board-formed and water-stained grey concrete, riveted rusted steel bulkheads, olive-drab / khaki military paint, peeling grey-green institutional paint, chipped ochre hazard markings, exposed pipes, low conduits, sagging cables.
- Damp decay everywhere: moss and lichen creeping from vents, plinths, pipe tops and ceiling corners; rust streaks bleeding down from bolts and hatches; standing water and slime pooled at the feet of props; vines hanging in broken set-pieces.
- Heavy, boxy, Cold-War / 1970s–80s analog hardware: chunky beveled consoles with CRT glass and physical keys, big bakelite-style knobs, relay racks with mostly dead LEDs, freight-lift doors, valve wheels, pressure gauges, cage lamps and military stencil plates.
- Darkness first: the default look is near-black with deep shadows, thin haze, and a near-total absence of continuous lighting. The flashlight is the primary light source; everything else is a sparse, weak, failing practical.
- Creatures are pale, wet, grimy bunker/cave-born mutants with moss and rusted hardware fused into them; their bioluminescence is sickly, patchy and dim.

**What it is NOT (removed from the original "Abyssal Industrial" pass)**

- No clean futuristic sci-fi station, no sleek glossy panels, no bright clean neon strips, no saturated cyan/teal accent lighting everywhere, no rows of bright ceiling lights, no fully lit rooms or big bright atriums.
- No uniform grid of tiny identical rooms: floors are mainly **narrow, claustrophobic corridors connecting a smaller number of bigger, memorable "hero" rooms**.

**What changed after the mid-task direction update** (all rebuilt and re-rendered)
1. Entire Blender + runtime palette rewritten: dirty grey concrete, moss/lichen, weathered/rusted steel, olive-drab/khaki, peeling institutional green, faded ochre hazard paint; bright emissives replaced with dim, sickly low-energy practicals (all palette emission strengths ≤ 2.2, most ≤ 1.5).
2. Weathering geometry added to every model: low-poly moss/lichen clumps, rust streaks bleeding from details, slime/puddle polygons, repair tape, mud caked on boots, welded rust patches, broken/missing parts.
3. Specific redesigns: the eight console / computer / machine models (terminal_hub, terminal_vending, console_coop, supply_cache, override_panel, hub_console_bank, desk_terminal, server_rack) are now heavy 1970s-80s riveted gunmetal / olive-drab military hardware with thick-bezel dark-glass CRTs, chunky keys/toggles/knobs/gauges/reels and dim indicators - see item 9; elevator became a rusted freight-lift frame with worn painted floor chevrons, chained lift-gate rail, rivets, caged beacons; blast doors are thick riveted rusted steel with oxide-red bands; lab tank is a murky green tank overgrown with algae; hub props use olive/khaki institutional paint and rust; operator is a worn olive-grey hazmat suit with scuffs/rust/rags (still tintable).
4. Enemy skin: darker, grimmer, moss/lichen on backs/carapaces, rusted restraint gear/cables, muted eyes and organs.
5. UI: analog bunker terminal palette (graphite/grey-green, bone text, muted amber, rust, moss, dim CRT teal), boxy stamped-steel styling; icons and theme palette rewritten accordingly.
6. Previews re-rendered as low-key, high-contrast, near-black scenes with one weak light pool and dim practical rims.
7. Added tileable generated textures (mossy concrete, rusted steel, wet floor + ORM, faded hazard stripes) and three shaders (world-space triplanar grimy surface with moss/wetness, CRT scanline/grain/vignette overlay, hallucination gas post effect).
8. Added two large hero-room landmarks (`hero_reactor_turbine`, `hero_culture_tank_broken`) and wrote the corridor/hero-room layout + lighting rules in §5–§6 and §11.3.
9. **Retro-metal console pass (latest):** the eight consoles / computer cabinets (`terminal_hub`, `terminal_vending`, `console_coop`, `supply_cache`, `override_panel`, `hub_console_bank`, `desk_terminal`, `server_rack`) were rebuilt in `tools/art/assets_old_hw.py` (+ reusable hardware helpers in `tools/art/old_hw.py`) as heavy 1970s–80s riveted ironmongery: gunmetal / olive-drab steel cabinets, bolted service doors and hinges, thick worn CRT bezels with deep dark glass and small dim phosphor read-outs, chunky mechanical keybanks, bakelite knobs, guarded bat toggles, round analog dial gauges, louvred vents, tape reels, stencilled plates and coiled handset cords. All clean sci-fi glow strips, pale cyan pads/rings and flat glowing rectangles are gone; only tiny dim indicator lamps, dim CRT phosphor (`Screen`) and one small amber beacon/bulb remain. Three GLB-only paint/steel materials were added (`M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab`); every runtime-referenced material name (`Screen`, `E_White`, `E_Cyan`, `E_Amber`, `E_Teal`, `E_Red`, `E_Green`, `E_Warm`) and all node names/pivots are unchanged.

---

## 2. Palette

Values are sRGB-authored for Godot/Blender (glTF converts Blender linear values to sRGB on import, so imported GLB colours appear brighter than the raw Blender numbers).

### 2.1 Surfaces & paint

| Use | Godot `ArtMaterials` const | RGB | Notes |
|---|---|---|---|
| Dirty concrete | `CONCRETE` | 0.27, 0.265, 0.235 | walls, plinths, slabs; texture-backed via `tex_concrete_moss.png` |
| Dark wet concrete | `CONCRETE_DARK` / `CONCRETE_WET` | 0.115, 0.115, 0.105 / 0.085, 0.09, 0.08 | damp lower walls, crawl spaces, wet areas |
| Moss / lichen | `MOSS`, `MOSS_DARK`, `LICHEN` | 0.125, 0.185, 0.065 / 0.065, 0.095, 0.04 / 0.32, 0.36, 0.21 | clumps, creeping growth, pale lichen highlights |
| Weathered steel | `STEEL_DARK`, `STEEL`, `STEEL_LIGHT`, `STEEL_BARE` | 0.068–0.50 | housings dark, frames mid, worn edges light; `tex_steel_rust.png` for big rusty surfaces |
| Rust | `RUST`, `RUST_DARK` | 0.33, 0.135, 0.058 / 0.155, 0.065, 0.032 | streaks, patches, heavily corroded plates |
| Olive-drab / khaki paint | `OLIVE`, `KHAKI` | 0.215, 0.225, 0.125 / 0.34, 0.31, 0.21 | military crates, dispensers, lockers, generator block, rags |
| Peeling institutional paint | `PAINT_GREEN` (`M_Teal_Paint`) | 0.125, 0.20, 0.175 | muted grey-green paint on pedestals, door panels, gaskets |
| Faded ochre hazard paint | `HAZARD_AMBER` (`M_Amber`) | 0.62, 0.40, 0.085 | chipped stripes, chevrons, labels; `tex_hazard_faded.png` |
| Oxide red / dried blood paint | `OXIDE_RED` (`M_RedPaint`) | 0.34, 0.085, 0.055 | blast door mid-bands, valve wheels, signs |
| Soot / rubber / copper / verdigris | `SOOT`, `RUBBER`, `COPPER`, `VERDIGRIS` | — | gaskets, cables, pipes; verdigris on copper lines |
| Dirty enamel / murky glass | `ENAMEL_DIRTY`, `GLASS_MURKY` | 0.52, 0.50, 0.42 / 0.16, 0.22, 0.17 (α 0.42) | labels, tanks, vending glass |
| Cloth | `FABRIC`, `SHEET`, `BLANKET`, `BURLAP` | — | mattresses, pillows, wool blankets, bedroll burlap |
| Retro-metal console steel & drab paint (GLB-only) | `M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab` | 0.072, 0.085, 0.088 / 0.165, 0.182, 0.180 / 0.128, 0.138, 0.078 | heavy old terminal/console/rack cabinets, bolted plates, CRT bezels (`assets_old_hw.py`; raw GLB materials, not restyled at runtime) |

### 2.2 Dim, sickly emissives (sparse practicals only)

| Godot id / GLB material | Emission RGB | Energy | Typical use |
|---|---|---|---|
| `glow_cyan` / `E_Cyan` | 0.16, 0.60, 0.56 | 1.0 | dying teal status ring/pad A/cable LEDs |
| `glow_amber` / `E_Amber` | 0.95, 0.48, 0.11 | 1.15 | failing amber lamps, caged beacons, pad B, kick-strip lamp |
| `glow_red` / `E_Red` | 0.88, 0.12, 0.06 | 1.4 | emergency red strips, hazard beacon, lockdown lamp |
| `glow_green` / `E_Green` | 0.36, 0.82, 0.34 | 1.0 | radar readouts, cache inner plate, few live rack LEDs |
| `glow_violet` / `E_Violet` | 0.54, 0.26, 0.74 | 1.2 | unused spares / hallucination accents |
| `glow_warm` / `E_Warm` | 1.0, 0.70, 0.40 | 1.2 | desk lamp filament |
| `glow_white` / `E_White` | 0.70, 0.78, 0.70 | 1.1 | dying cold fluorescent tubes |
| `glow_teal` / `E_Teal` | 0.22, 0.70, 0.50 | 1.0 | coop sync orb |
| `screen` / `Screen` | 0.18, 0.62, 0.44 | 1.0 | CRT teal-green screens (runtime tintable/replaceable) |
| `visor` / `VisorGlow*` | 0.24, 0.76, 0.74 / amber / warm / red | 1.1–1.25 | operator visors |
| `lamp_lens` / `LampLens` | 1.0, 0.74, 0.44 | 1.35 | chest-mounted flashlight lens, fill lens, held item lenses |
| `laser_red` / `LaserLens` | 0.95, 0.10, 0.05 | 2.2 | tripwire lens (brightest emissive in the pack) |
| `glow_bio_green` / `E_Bio_Green`, `Specimen` | 0.40, 0.82, 0.36 | 1.25 / 0.9 | Listener sonar organs, tank residue, specimen |
| `glow_bio_violet` / `Eye_Violet` | 0.58, 0.28, 0.78 | 1.75 | Lurker eye cluster, Mimic tell iris |

Rule: emissive geometry is **small and isolated**. A screen or lamp is a few centimetres of glow on a lot of dark metal. In Godot keep emission energies at these values; do not multiply them for "pop".

### 2.3 Creatures

`FLESH_PALE` (0.37, 0.38, 0.34 — cold pale grey-green), `FLESH_SHADOW` (0.12, 0.14, 0.13), `SINEW` (0.26, 0.105, 0.09), `MEMBRANE` (0.20, 0.26, 0.21, alpha 0.82, faint glow), `BONE` (0.47, 0.42, 0.32), `CHITIN_PALE` (0.33, 0.32, 0.26), `CHITIN_DARK` (0.04, 0.05, 0.05), `CLAW` (0.055, 0.05, 0.045), `MAW`.

### 2.4 UI palette (see `scripts/art/ui_theme.gd`)

`BG_DEEP #0b0d0b` · `BG_PANEL #181b17` · `BG_RAISED #20241e` · `BG_INSET #0e100e` · `BORDER #4a4e44` · `BORDER_LIGHT #6b6f61` · `TEXT #d8d2c0` (bone) · `TEXT_DIM #a39e8d` · `TEXT_FAINT #7a776b` · `AMBER #d19a43` (primary accent) · `AMBER_DIM #8a662e` · `AMBER_BG #5c451e` · `RUST #b5623c` (danger) · `MOSS #93a15f` (success) · `TEAL #7fa392` (info / CRT readout) · `WARNING #d9a441` · `DISABLED #5f5e55`.

---

## 3. Shape Language, Scale & Conventions

- **Stylised low-poly** (not voxel/boxes-only): chunky beveled masses + tubes/extrusions for limbs, ribs, pipes, cables, ear fans, valves and hazard stripes. 300–17.5k triangles per asset, 190.9k total across 40 models.
- **Meters, real-world scale.** Blender +Y = front, +Z = up; exported with glTF Y-up conversion, so models **face Godot −Z**, +X is the model's right, +Y is up.
- **Origins/pivots:** feet/base at floor centre by default. Exceptions (documented in the manifest and §7):
  - `operator_body`: root between the feet; each part node's origin is its joint pivot.
  - `blast_door`: origin at slab centre (Godot `(0, 1.42, 0)`).
  - `ceiling_light`: origin at the top mounting plane (fixture hangs down to y = −0.15).
  - `wall_pipe_set`: origin on the wall plane centre (extends out to z = −0.35).
  - `override_panel`: origin on the mounting plane centre (back at z = 0, front at z ≈ −0.36, height −0.50…+0.38 incl. cable stub).
  - `supply_cache`: `Cache_Body` at floor centre; `Cache_Lid` pivot at rear hinge `(0, 0.665, 0.415)`.
  - `vent_grate`: origin at plate centre, flat in XY (top y = +0.05, back y = −0.037).
  - `pipe_elbow`: origin at corner floor point; legs extend Godot +X and +Z.
  - Item pickups: origin at the visual centre.
- **Materials:** embedded Principled BSDF only (no external image dependencies). Material names are stable (`M_*`, `E_*`, `Suit_*`, `VisorGlow*`, `Screen`, `LampLens`, `PowerCore*`, creature names) and `ArtMaterials.base_material_name()` / `find_material()` / `restyle()` / `replace_material()` work from those names after glTF import.
- **Bounds in the inventory table include weathering overhang** (puddle polygons, moss tufts, loose cables, antenna tips).

---

## 4. Lighting Bible (facility, hub and airlock)

> Recommended for `WorldEnvironment` in `facility.gd`, `hub.gd`, `airlock.gd` and any visual integration. Numbers assume Godot 4.3 with the Compatibility renderer; if glow is unavailable, drop the glow block and rely on fog + CRT overlay.

### 4.1 Environment baseline (near-black, hazy, cold)

> **Ready-made helper (Phase 2):** `ArtAtmosphere.make_environment(kind)` / `ArtAtmosphere.apply_to_environment(env, kind)` in `scripts/art/atmosphere.gd` implement the presets below for `"facility"` (0.045 ambient / 0.040 fog), `"corridor"` (0.04 / 0.050), `"hero"` (0.04 / 0.022), `"hub"` (0.06 / 0.020), `"airlock"` (0.05 / 0.025) and `"menu"` (0.055 / 0.028), with alias fallback to `facility`. See §8.3 for the full helper API (overlays, flicker, practical lights).

```gdscript
var env := Environment.new()
env.background_mode = Environment.BG_COLOR
env.background_color = Color(0.006, 0.008, 0.008)      # never visible through walls; near-black
env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
env.ambient_light_color = Color(0.42, 0.50, 0.46)      # cold grey-green bounce
env.ambient_light_energy = 0.05                        # facility: 0.03–0.07; hub 0.05–0.07; airlock 0.04–0.06
env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
env.tonemap_exposure = 1.0
env.tonemap_white = 1.0
env.fog_enabled = true
env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
env.fog_light_color = Color(0.30, 0.36, 0.33)          # damp green-grey haze
env.fog_light_energy = 0.35                            # 0.2–0.5; haze must never lift the blacks
env.fog_density = 0.035                                # corridors 0.03–0.06; hero rooms 0.015–0.03; hub 0.015–0.025
env.fog_sky_affect = 0.0
env.fog_aerial_perspective = 0.0
# Optional (Forward+/Mobile, or Compatibility builds with glow): keep it restrained
env.glow_enabled = true
env.glow_intensity = 0.55
env.glow_strength = 0.75
env.glow_bloom = 0.06
env.glow_hdr_threshold = 1.0
env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
```

Also set the existing WorldEnvironment via `facility_generator._make_environment()` / `hub._build_environment()` / `airlock._build_environment()`; if you keep a sky, make the sky colour near black and disable sky reflections on room materials.

### 4.2 Light budget — practicals are the exception, not the rule

| Fixture | Node | Colour | Energy | Range / angle | Where / how many |
|---|---|---|---|---|---|
| Weak fluorescent ceiling light | `OmniLight3D` (or downward `SpotLight3D` 80–95°, blend 0.95) | `(0.68, 0.76, 0.66)` | **0.35–0.8** (spot 0.8–1.4) | range **3.5–5.0 m**, attenuation 1.6–2.0 | at most **1 live fixture per 14–18 m** of corridor; 2–4 dark/dead fixtures purely as silhouettes; ~40 % of live ones flicker |
| Dying amber emergency lamp | `OmniLight3D` | `(0.95, 0.55, 0.20)` | **0.45–0.9** | range 3.0–4.5 m | one per room / at terminal clusters; never more than 2 in sight |
| Red hazard beacon | `OmniLight3D` | `(0.88, 0.14, 0.08)` | **0.5–0.9** | range 3.0–4.0 m | pulsing practicals only on locked blast doors, locked lift, override consoles (pulse 0.6–1.1 Hz, 25–60 % depth) |
| CRT / terminal glow | `OmniLight3D` | `(0.22, 0.62, 0.44)` or amber `(0.90, 0.52, 0.20)` | **0.25–0.5** | range 1.6–2.6 m | attached per active screen; the screen's own material does the visual work |
| Bio tank / residue | `OmniLight3D` | `(0.32, 0.72, 0.36)` | **0.3–0.6** | range 2.5–3.6 m | one per `lab_tank` / broken tank, slow 0.2 Hz breathing |
| Hero-room key pool (skylight / shaft) | `SpotLight3D` | `(0.58, 0.68, 0.64)` | **1.2–2.2** | angle 26–34°, range 9–14 m, blend 0.85 | exactly **1** per hero room, aimed at the landmark; fog catches the shaft |
| Hero-room local lamp / beacon | `OmniLight3D`/`SpotLight3D` | amber / red / teal | 0.6–1.1 | range 4–6 m | 1–2 additional pools maximum; 70–85 % of the room stays in silhouette |
| Player flashlight | `SpotLight3D` (already on PlayerController) | `(1.0, 0.86, 0.66)` warm | 2.6–3.6 | range 11–14 m, angle 26–30°, attenuation 0.8–1.0 | **the** primary light source; no shadows or one cheap shadow if affordable |
| Hub terminal pool | `SpotLight3D` down from ceiling above each terminal | `(0.86, 0.80, 0.64)` | **0.9–1.3** | angle 40–46°, range 4.5–5.5 m | one per terminal, spaced so pools barely touch; the rest of the hub is deep shadow |
| Airlock ceiling | 1–2 weak cold pools | `(0.68, 0.76, 0.66)` | 0.6–1.0 | range 4.5–6 m | 1 above the ready-check area, 1 dim amber over vending; red/green status lamps at doors |

**Counts per floor (guidance):** live lights = `hero_rooms` (2–4 key pools) + `standard_rooms` (0–1 each, ~35 % of rooms get an emergency lamp) + corridors (roughly one live fixture every 14–18 m, alternating with dead ones) + door beacons + tanks. Target average **≤ 8–10 live lights within view**; typical corridor view should show 1–2 faint pools and long darkness beyond.

**Global tuning:** no room is fully lit. If a wall is readable without the flashlight across the room, it is too bright. Darkest areas of a hero room should drop to < 4 % luminance at night-time monitor brightness; landmarks get 8–18 % highlights from the fog-lit shaft.

**Flicker helper**

```gdscript
# call from _process(delta) for failing lights
func _flicker(l: Light3D, base: float, t: float, seed_phase: float, depth := 0.28) -> void:
    var slow: float = 0.82 + 0.18 * sin(t * 0.9 + seed_phase)
    var bad: float = 1.0 if fmod(t * 1.7 + seed_phase, 5.0) > 0.22 else 0.25   # short brown-outs
    l.light_energy = base * slow * bad * (1.0 - depth * absf(sin(t * 21.0 + seed_phase)))
```

CRT overlay and hallucination post effects: prefer the turnkey `ArtAtmosphere.attach_crt_overlay(hud_layer, 0.5, 0.25)` and `ArtAtmosphere.attach_hallucination_overlay(hud_layer)` + `ArtAtmosphere.set_overlay_intensity(overlay, 0..1)` helpers (§8.3) — they manage full-rect anchors, mouse-filter ignore, hiding at zero intensity and fallback tint rects if a shader is missing. Raw versions remain available: `ArtMaterials.make_crt_overlay(0.6)` / `ArtMaterials.make_hallucination()` return a `ShaderMaterial` or `null` — guard with `if mat != null`.

---

## 5. Level Layout: Claustrophobic Corridors + Hero Rooms

> Guidance for LevelAndHubAgent when adapting `facility_generator.gd` / `facility.gd`. Keep the deterministic plan API and node naming; change dimensions and visual dressing as below.

### 5.1 Corridors — narrow, low, ribbed, dark

| Parameter | Recommended value | Notes / asset link |
|---|---|---|
| Clear corridor width | **2.2–2.4 m** (use 2.3 m) | replace the current 3 m corridors; fits `elevator_arch` opening 2.0 m + relief, bulkhead ribs protrude 0.1 m each side |
| Corridor ceiling height | **2.7–2.9 m** (use 2.8 m) | low overhead pipes/cables at 2.55–2.70 m (see `preview_corridor.png`); never a bright strip the whole way |
| Corridor length / rhythm | 8–22 m straight runs, 1–2 gentle 90° turns or a recessed alcove | darkness pooling at the far end; alternate 1 live fixture / 1–2 dead fixtures |
| Bulkhead ribs | every **1.3–1.5 m**: 0.10 m proud frame + top rib; dark dado band 0.9 m | use rusted steel (`ArtMaterials.steel(true)` / `make_bunker_surface("steel_rusted")`), painted band `paint_green` |
| Wall surfaces | textured mossy/wet concrete (`make_bunker_surface("concrete_wet")` or `concrete(true, true)`) | trim sheets normal UVs ignored: the triplanar shader works on plain `BoxMesh` |
| Floor | `ArtMaterials.wet_floor(true)` or `make_bunker_surface("floor_wet")`; drain channel down the centre; scattered puddles | puddles = `M_Puddle` polygons or the wet-floor texture's glossy puddle mask |
| Door openings | 1.9–2.2 m wide × 2.2–2.35 m high; rusted riveted frames | `blast_door_frame` has a 2.6 × 2.5 m clear opening (good for 3.0 m room-side leaves or scaled 0.82 for corridor leaves); `blast_door` slab is 3.0 × 2.82 m — slide it behind the wall or scale to 0.82 for 2.3 m corridors; **collision remains the existing runtime blockers** |
| Overhead dressing | 2 thin pipes + cable bundle along one wall at 2.55–2.7 m, occasional hanging cable | `wall_pipe_set` scaled 1.1–1.25 on walls; skip models that drop below 2.45 m if they would clip the player capsule |

### 5.2 Rooms — modest default rooms, a few big hero rooms

| Parameter | Recommended value |
|---|---|
| Standard rooms | 8–12 m wide, ceiling **2.8–3.0 m**; 40–55 % unlit, otherwise one weak amber/teal lamp pool |
| Hero rooms | **2–4 per floor** (≥1, seeded): **14–18 m** wide, **double-height 5.0–6.5 m** (some 5 m, landmark set-pieces up to 6.5 m); a strong sense of arrival after tight corridors |
| Hero room ceiling treatment | exposed roof trusses, dark ceiling void, 1 broken skylight/collapsed roof gap + fog shaft, hanging cables/roots |
| Plan/grid spacing | `18 m` spacing can only fit ~13 m rooms — raise cell spacing to **22–24 m** (or center hero rooms on cells while keeping 2.3 m corridors between room walls) and keep corridor clear width 2.3 m. Store the seeded archetype on the room dict, e.g. `"hero_kind": "reactor" | "specimen" | "storage" | "control" | "lift_bay"` |
| Exit room | always freight elevator bay (`lift_bay`); consoles room types double as `control` hero rooms | |
| Start room | dim staging bay with 1 dying amber lamp + 1 caged lamp + operator spawn pads; not brightly lit |

**Hero-room archetypes (mix seeded per floor; each is mostly unlit silhouette with 1–3 weak pools):**

| Archetype | Landmark / mood | Candidate asset ids | Light story |
|---|---|---|---|
| **Reactor / turbine hall** | huge dead rusted reactor vessel + broken turbine wheel, catwalk ring silhouettes, overhead trusses, big coolant pipes, catwalk railing | `hero_reactor_turbine` (non-colliding centrepiece), `hub_generator` ×1–2 at 0.9–1.2 scale as auxiliary gensets, `wall_pipe_set` ×2–3 at 1.6–2.0 scale, `server_rack`, `crate_lab_b`, `barrel_hazard`, `vent_grate` | one dim skylight shaft on the vessel crown; tiny pulsing `E_Red` beacon high up; optional amber spill from one gauge cluster; 80 % shadow |
| **Flooded specimen / chapel** | giant cracked culture tank with skeletal specimen and hanging roots/cables, shallow reflective wet floor, moss mounds, broken overhead gantry ring | `hero_culture_tank_broken` (non-colliding centrepiece), `lab_tank` ×2–3 around, `vent_grate` ×2 on floor, `wall_pipe_set`, `crate_lab_c` ×2, puddle meshes/moss clumps | cold shaft falling through the broken roof onto the tank; faint `E_Bio_Green` residue glow at the base; wet floor reflects the shaft; nothing else lit |
| **Collapsed storage bay** | stacked crates to ceiling, crane chain/hook silhouette, caved ceiling + rain/light shaft, worn lockers, bunks | `crate_lab_a/b/c` ×8–14 stacked (2–3 high), `bunk_bed` ×1–2, `locker_bank` ×2, `barrel_hazard` ×2–3, `pipe_elbow`, `wall_pipe_set`, `ceiling_light` (mostly dead) | one narrow rain/light shaft through the roof gap, one flickering amber maintenance lamp half-buried in crates |
| **Old control room / archive** | banks of dead CRT consoles, cluttered desks, relay racks, tape/paper debris, one weak emergency lamp | `hub_console_bank` (scale 0.85–1.0) or 2–3 `desk_terminal`, `server_rack` ×2–3, `locker_bank` ×1–2, `terminal_hub` ×1, `override_panel`, `bunk_bed` optional | 1 weak amber emergency lamp over the central console; 1–2 dim CRT screens (`Screen` material tinted dull teal/amber); relay rack lamps mostly dead |
| **Freight elevator bay** (exit) | rusted lift arch with dying status ring, heavy riveted blast door/frame, override post, crate staging | `elevator_arch` (front and centre), `blast_door_frame` + `blast_door`, `override_panel` on post, `crate_lab_a/b` ×2–4, `barrel_hazard`, `wall_pipe_set`, `tripwire_emitter` optional flanking | dim teal `E_Cyan` ring on the arch (turn green when unlocked), caged amber beacons, red beacon on the blast door, one weak overhead pool; exit should be visible as a small pool of light from across the room |

Landmark placement: hero-room landmarks are best as **non-colliding decorative silhouettes outside the walkable ring** (place at room centre or against a back wall, add runtime blockers or reuse existing prop collision for the base only). Corridors and rooms still get their collision from the existing runtime geometry.

### 5.3 Hub and Airlock lighting/set dressing

- **Hub (Surface Command bunker):** dim, cavernous, moody staging hall — dark concrete, exposed roof beams/cables, concertina/hanging lights absent. Only **localized pools around terminals**: each terminal gets one `SpotLight3D` pool (0.9–1.3 energy, 40–46°, range 4.5–5.5 m) plus the terminal's own small screen/accent glow. `hub_signal_dish` stands in a corner pool, `hub_console_bank` in a pool near the spawn area, `hub_generator` off to one side with amber spill. Ambient 0.05–0.07; deep shadow across 60–70 % of the hall. Optional CRT overlay at low strength (0.35–0.5). Keep the existing terminals/labels/colliders.
- **Airlock:** sealed freight bay: 1 weak cold pool above the ready-check terminal, 1 dim amber pool over the vending dispenser, red lamp on the exit door / green on all-ready, `locker_bank`/`bunk_bed`/`crate_lab_*` along walls, `server_rack` + `elevator_arch` framing the exit. Ambient 0.04–0.06; fog density 0.02–0.03.
- **Start rooms:** one dying amber lamp + one dead fixture, floor moss/puddle, `terminal_hub` or `desk_terminal` optional.

---

## 6. Asset Inventory (42 GLB models, `assets/models/`)

All are self-contained `.glb` files; dimensions are Godot X × Y × Z in metres (bounds include moss/puddle/cable overhang); tri counts are from `tools/art/asset_manifest.json` (the manifest is regenerated by `tools/art/build_all.py` and is the canonical machine-readable inventory).

| id | bounds X × Y × Z (m) | tris | size | node(s) |
|---|---|---|---|---|
| `operator_body` | 1.00 × 2.09 × 0.89 | 16506 | 690 KB | operator_leg_l, operator_leg_r, operator_pelvis, operator_torso, operator_helmet, operator_backpack, operator_arm_l, operator_arm_r, operator_visor_standard, operator_visor_split, operator_visor_halo, operator_visor_veteran, **operator_chest_lamp** |
| `enemy_listener` | 1.05 × 2.05 × 0.89 | 17516 | 372 KB | Listener_Body, Listener_Claws, Listener_Ears, Listener_SonarGlow |
| `enemy_lurker` | 1.35 × 1.17 × 1.89 | 9760 | 205 KB | Lurker_Body, Lurker_EyeCluster |
| `mimic_tell_eye` | 0.51 × 0.36 × 0.16 | 1708 | 62 KB | MimicTell_Visor, MimicTell_Eye |
| `terminal_hub` | 1.25 × 1.76 × 0.84 | 13450 | 541 KB | Terminal_Hub |
| `terminal_vending` | 1.10 × 1.99 × 0.98 | 7860 | 376 KB | Terminal_Vending |
| `console_coop` | 1.16 × 1.48 × 0.87 | 11160 | 406 KB | Console_Coop |
| `supply_cache` | 1.11 × 0.82 × 0.91 | 5884 | 284 KB | Cache_Body, Cache_Lid |
| `elevator_arch` | 3.35 × 2.87 × 0.98 | 6940 | 261 KB | Elevator_Arch |
| `blast_door` | 3.02 × 2.82 × 0.46 | 4896 | 226 KB | Blast_Door |
| `blast_door_frame` | 3.60 × 3.04 × 0.99 | 3172 | 144 KB | Blast_Door_Frame |
| `override_panel` | 0.56 × 0.88 × 0.36 | 5008 | 200 KB | Override_Panel |
| `crate_lab_a` | 0.99 × 0.81 × 0.80 | 1996 | 110 KB | Crate_Lab_A |
| `crate_lab_b` | 1.20 × 1.12 × 0.88 | 2212 | 116 KB | Crate_Lab_B |
| `crate_lab_c` | 0.86 × 1.13 × 0.84 | 2132 | 119 KB | Crate_Lab_C |
| `barrel_hazard` | 0.66 × 0.95 × 0.64 | 2772 | 91 KB | Barrel_Hazard |
| `lab_tank` | 0.91 × 2.22 × 1.16 | 6854 | 195 KB | Lab_Tank |
| `server_rack` | 1.05 × 1.99 × 0.96 | 11108 | 396 KB | Server_Rack |
| `locker_bank` | 1.27 × 2.02 × 0.72 | 4572 | 207 KB | Locker_Bank |
| `bunk_bed` | 1.08 × 1.46 × 2.04 | 2316 | 128 KB | Bunk_Bed |
| `desk_terminal` | 1.55 × 1.26 × 0.88 | 9704 | 405 KB | Desk_Terminal |
| `ceiling_light` | 1.36 × 0.15 × 0.43 | 772 | 41 KB | Ceiling_Light |
| `wall_pipe_set` | 1.86 × 0.69 × 0.35 | 3052 | 102 KB | Wall_Pipe_Set |
| `pipe_elbow` | 0.96 × 0.42 × 0.96 | 2956 | 82 KB | Pipe_Elbow |
| `vent_grate` | 0.74 × 0.10 × 0.82 | 1076 | 52 KB | Vent_Grate |
| `tripwire_emitter` | 0.49 × 1.30 × 0.53 | 2796 | 97 KB | Tripwire_Emitter |
| `hub_signal_dish` | 1.96 × 2.45 × 1.77 | 7926 | 234 KB | Hub_Signal_Dish |
| `hub_generator` | 2.08 × 1.66 × 1.25 | 9576 | 324 KB | Hub_Generator |
| `hub_console_bank` | 2.61 × 1.62 × 1.10 | 21748 | 775 KB | Hub_Console_Bank |
| `hero_reactor_turbine` | 5.29 × 5.36 × 5.74 | 13664 | 385 KB | Hero_Reactor_Turbine |
| `hero_culture_tank_broken` | 3.73 × 4.97 × 4.75 | 10788 | 286 KB | Hero_Culture_Tank_Broken |
| `fp_hand_r` | 0.26 × 0.39 × 0.57 | 3778 | 105 KB | FP_HandR, FP_Cuff, FP_Sleeve |
| `fp_hand_l` | 0.27 × 0.40 × 0.57 | 3734 | 102 KB | FP_HandL, FP_Cuff, FP_Sleeve |
| `item_flashlight` | 0.14 × 0.14 × 0.44 | 1496 | 54 KB | Flashlight |
| `item_walkie_talkie` | 0.12 × 0.36 × 0.09 | 952 | 50 KB | Walkie_Talkie |
| `item_battery_pack` | 0.18 × 0.23 × 0.11 | 892 | 45 KB | Battery_Pack |
| `item_power_cell` | 0.17 × 0.43 × 0.19 | 1520 | 53 KB | Power_Cell |
| `item_keycard` | 0.22 × 0.03 × 0.11 | 752 | 38 KB | Keycard |
| `item_stun_baton` | 0.12 × 0.12 × 0.54 | 1924 | 55 KB | Stun_Baton |
| `item_motion_sensor` | 0.19 × 0.30 × 0.10 | 1244 | 52 KB | Motion_Sensor |
| `item_research_data` | 0.17 × 0.31 × 0.17 | 972 | 48 KB | Research_Data |
| `item_scrap` | 0.29 × 0.25 × 0.22 | 1656 | 56 KB | Scrap |

### 6.1 Character / enemy part details

**`operator_body`** — worn hazmat/exo operator, 1.82 m to helmet crown, 2.09 m incl. whip antenna; root origin between the feet; faces Godot −Z. 13 top-level nodes:

| Node | Pivot (Godot, at rest) | Notes |
|---|---|---|
| `operator_torso` | (0, 1.06, 0) | chest rig, breath hose, status LEDs, yoke, collar, back plate |
| `operator_pelvis` | (0, 0.95, 0) | belt, pouches, canister, torn wool rag |
| `operator_leg_l` / `operator_leg_r` | (∓0.115, 0.93, 0) | hip pivot; thigh/shin/boot incl. mud, rust, khaki wraps |
| `operator_arm_l` / `operator_arm_r` | (∓0.315, 1.505, 0) | shoulder pivot; pauldron, gauntlet, glove; left arm has wrist display |
| `operator_helmet` | (0, 1.60, 0) | neck pivot; shell, brow, jaw, ear pods, rear breather, lichen |
| `operator_backpack` | (0, 1.33, 0.15) | pack hull, canisters, burlap bedroll, antenna, lashed tool, tarp, pack LED |
| `operator_visor_standard` / `_split` / `_halo` / `_veteran` | (0, 1.683, −0.152) | overlapping at the face socket; show exactly one |
| `operator_chest_lamp` | (0.0, 1.37, −0.19) | **primary chest-mounted flashlight** on the centre of the chest plate, barrel facing −Z; lens centre at local `(0, 0, -0.25)` = rest-pose root space `(0, 1.37, -0.44)`; protective brow overhangs to local z −0.268. Cable runs down to the belt. Dim warm lens `LampLens` + `E_Warm` emitter dot + `E_Cyan` status LED. The old `operator_shoulder_lamp` node is **removed** (no longer in the GLB); `ArtLibrary.chest_lamp_node()` still falls back to that legacy name if an older avatar is loaded. |

- **Suit tint:** override/`ArtMaterials.restyle` the materials **`Suit_Base`** (primary wear panels) and **`Suit_Dark`** (secondary undersuit, tinted `suit_color.darkened(0.42)`). Default embedded colours are muted olive-grey (`Suit_Base` ≈ mid grey-olive, `Suit_Dark` darker) so the pack still reads as worn military without tinting. Hardware stays steel/khaki/rubber/rust.
- **Visor glow:** `VisorGlow` (standard cyan-teal, halo warm, veteran red-orange), `VisorGlow_A` (split left/amber), `VisorGlow_B` (split right/teal). `ArtLibrary.set_operator_visor()` does visibility + glow colour.
- Mesh nodes are static rigid parts (no armature/skin): animate by rotating the part pivots (legs/arms swing, helmet pitch, torso lean) or by the existing whole-`_body` crouch/lunge transforms.

**`enemy_listener`** — 2.05 m hunched blind humanoid; pale grimy skin, huge ribbed fan ear-membranes with dim green sonar cores and veins, stitched-shut eye sockets, stitched mouth with jagged seam teeth, exposed bone ribs around a dim green core, spine cables, rusted restraint harness ring + fused control module, long forearms with hooked claws, moss/lichen on back, knees and skull, mud-caked feet. Nodes: `Listener_Body` (origin feet), `Listener_Claws` (origin), `Listener_Ears` + `Listener_SonarGlow` (both pivot at the ear-hub centre `(0, 1.735, −0.335)` so scaling them produces a "sonar flare" without detaching from the head). Emissive material `E_Bio_Green`.

**`enemy_lurker`** — ~1.17 m at abdomen spike tips (1.0 m body), 1.89 m long; low spindly pale chitin crawler: 4 long many-jointed legs with high knees (femur/tibia/tarsus + knee spurs), 2 forward pedipalp arms, peaked carapace plates, folded abdomen arch with dorsal spikes and telson, wedge mask head with mandibles/needle teeth, cluster of 9 glowing violet eyes + maw glow, moss/lichen on carapace and head, rusted cable dangling from flank. Nodes: `Lurker_Body` (origin feet centre), `Lurker_EyeCluster` (pivot `(0, 0.605, −0.675)`, materials `Eye_Violet`, dim). Ambush/skittish silhouette.

**`mimic_tell_eye`** — 0.51 × 0.36 × 0.16 m prop: cracked operator-style visor with jagged shards (dim `VisorGlow` / dark glass), heavy steel frame, dangling cable, amber LED, and a single staring eyeball behind it (`Bone_White` sclera, `Eye_Violet` iris, `M_Black` pupil, sinew veins). Nodes `MimicTell_Visor` (origin centre) + `MimicTell_Eye` (eye centre pivot `(0.012, −0.006, −0.028)` for gaze/pulse).

### 6.2 Kit node details

- `supply_cache`: `Cache_Body` (origin floor centre) + `Cache_Lid` (hinge pivot `(0, 0.665, 0.415)`). Rotate `Cache_Lid.rotation.x` toward **-1.25 rad** to swing it open; inner `E_Green` plate is then revealed. Retro-metal: riveted olive-drab shell, gunmetal strapping/corner guards, two over-centre latches, heavy card-reader box with amber beacon lamp (`E_Amber`), cyan reader slot (`E_Cyan`), small `Screen` read-out, 3 chunky keys, `E_Green` lock LED.
- `elevator_arch`: single node; doorway clear opening **2.0 m wide × 2.25 m high**; status ring uses `E_Cyan` (tint to green when unlocked); caged amber beacons `E_Amber`; inner red lamps `E_Red`; worn floor chevrons are paint (`M_Amber`), not lights; floor pad 0.024 m thick.
- `blast_door`: single slab, origin centre `(0, 1.42, 0)`, front −Z; riveted rusted steel + oxide-red bands, hazard stripes `M_Amber`, dim red strips/beacon `E_Red`; double-sided ribs.
- `blast_door_frame`: clear opening 2.6 × 2.5 m, outer 3.6 × 3.04 m; red lamps `E_Red`.
- **Retro-metal consoles (rebuilt 2026-12-27, `tools/art/assets_old_hw.py`):**
  - `terminal_hub` (single node `Terminal_Hub`): heavy riveted gunmetal / olive-drab steel cabinet, bolted service door (louver vent, stencil plate, latch, hinges, rust streaks), sun-hooded thick-bezel CRT with deep dark glass and dim `Screen` phosphor rows, 10 × 4 raised ivory keybank, bat toggles, bakelite knobs, two analog gauges, tiny `E_Amber`/`E_Red`/`E_Green` lamps, caged `E_Amber` warning lamp on top and a side-hung black handset with coiled cord and socket. `Screen` is the only large emissive; painted hazard band is `M_Amber` paint.
  - `terminal_vending` (single node `Terminal_Vending`): stamped-steel locker-style cabinet with hinged bolted service door, thick-bezel recessed CRT (`Screen`), amber 3-digit 7-segment price display (`E_Amber`), ration-card reader plate (slot lip `E_Amber`, keys), six chunky ivory/red bakelite selection buttons, louvered vents, hinged delivery hatch, painted hazard band, stencil plates, side louvres and rear compressor bulge. `E_White` = tiny hooded lamp strip under the header (runtime-tinted); `E_Green`/`E_Red` tiny lamps.
  - `console_coop` (single node `Console_Coop`): riveted pedestal/deck, station A (`E_Cyan`) and B (`E_Amber`) each with a big domed mushroom sync button + ivory hold paddle + two guarded bat toggles + rotary knob + analog gauge, two recessed round-corner CRT tubes (`Screen`), cast central sync post with caged `E_Teal` orb and small `E_White` beacon bulb, ribbed conduit, moss/rust. Runtime restyle names all present: `Screen`, `E_Cyan`, `E_Amber`, `E_Teal`, `E_White`.
  - `override_panel` (single node `Override_Panel`): cast gunmetal wall junction box on a bolted backplate (origin on mounting plane, front −Z to 0.36 m), thick-bezel small CRT (`Screen`), key switch, red knife lever under a flip-up steel safety cover, two bat toggles, lamps (`E_White`, `E_Red`, `E_Amber`), caged `E_Amber` warning bulb + red pilot on the top flange, hazard stripes, exposed conduit and rubber cables below.
  - `hub_console_bank` (single node `Hub_Console_Bank`): 2.6 m wide old control-room bank — lower bays (reel-to-reel tape drive with two reels, analog meter/switch panel, louvred vent door), sloped deck with three chunky ivory keybanks, guard toggles, bakelite knobs, gauges and lamps, three boxy round-corner CRT monitors in heavy steel frames with dark glass and dim `Screen` rows, two tall side relay racks (gauge, knobs, toggles, lamps, louvres), top cable loom, rust/grime/moss. `Screen` = 3 faces; `E_Green`/`E_Amber`/`E_Red` tiny lamps (dead lamps are dark).
  - `desk_terminal` (single node `Desk_Terminal`): worn riveted gunmetal desk, bolted drawer pedestal with pull handles, angle-iron legs and modesty panel, olive-drab CRT terminal with thick bezel/sun hood (`Screen`), chunky ivory keybank + spacebar, side telephone/tape unit with gauge/toggles, bakelite handset + coiled cord, papers, fan-fold printout, tape reel, folder, enamel mug, anglepoise desk lamp (`E_Warm` lens). `E_Green` = CRT pilot.
  - `server_rack` (single node `Server_Rack`): open riveted gunmetal rack frame in an olive-drab cabinet with five old analog units — louvred vent door, relay switch panel (2 gauges, guarded toggles, lamps), reel-to-reel tape bay (2 reels), 3-gauge meter panel (gauges + toggles), upper louvred door — plus latch handle, lock cylinder, hinges, top cable bundle, rear louvre. Tiny `E_Amber`/`E_Green` lamps only; dead lamps are dark metal.
- `lab_tank`: `M_Glass` outer cylinder + translucent `TankFluid`, glowing `Specimen` rings, `E_Bio_Green` organism specks, floating fetal specimen, algae clumps, gauge, valve wheel.
- `tripwire_emitter`: lens at local `(0, 1.02, −0.27)` facing −Z, `LaserLens` material.

---

### 6.3 First-person viewmodel hands (`fp_hand_r.glb`, `fp_hand_l.glb`)

Worn bunker glove + armoured forearm for the local player's first-person view (Phase-2 feature; the hand is on screen constantly, so it carries the same materials as the operator: rubber glove, steel knuckle guard / gauntlet, **`Suit_Base` canvas sleeve (tintable with `ArtLibrary.tint_operator` / `ArtMaterials.restyle` to the player's suit colour)**, faded `M_Amber` band, `M_Khaki` wrap, rust/grime, no emissives).

| Property | `fp_hand_r` (required, gripping hand) | `fp_hand_l` (optional support hand) |
|---|---|---|
| Nodes | `FP_HandR` (pivot `(0,0,0)`), `FP_Cuff` (wrist pivot `(0.058, −0.035, 0.082)`), `FP_Sleeve` (same wrist pivot) | `FP_HandL` (pivot `(0,0,0)`), `FP_Cuff` + `FP_Sleeve` (wrist pivot `(−0.060, −0.060, 0.082)`) |
| Origin | **Palm / grip centre** — the held item's grip sits at `(0,0,0)` | Support grip centre (cupping from below-left around the same item axis) |
| Grip axis | Godot **Z** through the origin; fingers + thumb curl around a ~6.5 cm handle (clear bore radius ≈ 0.034; nothing inside r < 0.03 near the origin) | Same axis; fingers cup under/left, thumb over the top |
| Item orientation | Item long axis roughly along Godot Z pointing forward (−Z): e.g. `item_flashlight` lens toward −Z, its body radius (~0.037 at scale 1.0–1.15) fills the bore | Same |
| Forearm | Slimmer worn sleeve/cuff (Phase-2 windowed-review tweak so the hand does not crowd the lower-right of the frame): runs back toward **+Z** (camera), down to y ≈ −0.28, right to x ≈ +0.17; open end at z ≈ +0.49 sits behind the camera | Runs back toward +Z, down to y ≈ −0.29, left to x ≈ −0.19 |
| Bounds (X × Y × Z, m) | 0.24 × 0.37 × 0.56 | 0.25 × 0.38 × 0.57 |
| Triangles | 3778 (hand 2098 / cuff 488 / sleeve 1192) | 3734 |
| Materials | `Suit_Base` (sleeve), `M_Rubber`, `M_Steel_Dark`, `M_Steel_Light`, `M_Steel`, `M_Bare`, `M_Amber`, `M_Khaki`, `M_Rust`, `M_Rust_Dark` | same |
| Suggested camera-local placement | `ArtLibrary.FP_HAND_R_CAMERA_POS = (0.24, −0.24, −0.38)`, yaw `FP_HAND_R_CAMERA_YAW = +0.16 rad` (inward), optional small pitch/roll | `FP_HAND_L_CAMERA_POS = (−0.16, −0.26, −0.52)`, yaw `FP_HAND_L_CAMERA_YAW = −0.20 rad`, or nearer the barrel e.g. `(0.16, −0.30, −0.70)` for two-handed holds |

**Sample held-item placement (right hand, camera-local):**
```gdscript
var hand := ArtLibrary.fp_hand("r")            # fp_hand_r; origin = grip centre
camera.add_child(hand)
hand.position = ArtLibrary.FP_HAND_R_CAMERA_POS          # (0.24, -0.24, -0.38)
hand.rotation = Vector3(0.04, ArtLibrary.FP_HAND_R_CAMERA_YAW, -0.10)   # slight pitch / inward yaw / roll
ArtLibrary.tint_operator(hand, suit_color)                # tint the Suit_Base sleeve to match the avatar

var item := ArtLibrary.item_model("flashlight")           # or any item_* / prop mesh
hand.add_child(item)                                       # item origin sits at the grip centre
item.position = Vector3(0.0, 0.0, -0.05)                  # nudge forward in the palm; lens points -Z
item.rotation = Vector3.ZERO
item.scale = Vector3.ONE * 1.15                           # ~1.15-1.25: flashlight body radius ~0.043-0.046 fills the bore; gameplay tunes
# Two-handed example: left support hand under the barrel -> left.position = (-0.02, -0.28, -0.62), yaw -0.25
```
Notes: hand + item inherit camera sway/bob (move `hand.position` for head-bob, rotate slightly when walking/crouching); when sprinting/crouching, lower the hand (`position.y −= 0.06`, extra roll) rather than hiding it; the flashlight's `SpotLight3D` should stay on the camera (aim source) while the hand + item are visual only; keep the hand out of shadow-map casting (`cast_shadow = OFF`) to avoid self-shadow acne close to the lens.

## 7. UI Art Pack

### 7.1 Fonts (`assets/fonts/`, both SIL Open Font License 1.1)

| File | Use | License |
|---|---|---|
| `ChakraPetch-SemiBold.ttf` | default display / buttons (`display`, `display_semibold`) | `OFL-chakrapetch.txt` |
| `ChakraPetch-Bold.ttf` | headings, titles (`display_bold`, `heading`) | `OFL-chakrapetch.txt` |
| `ChakraPetch-Regular.ttf` | body copy (`display_regular`, `body`) | `OFL-chakrapetch.txt` |
| `ShareTechMono-Regular.ttf` | mono readouts, inputs, terminal text (`mono`, `readout`) | `OFL-sharetechmono.txt` |

### 7.2 Icons (`assets/icons/icon_*.svg`, 64 × 64 viewBox, own designs)

`icon_terminal`, `icon_mic`, `icon_locker`, `icon_meta`, `icon_manual`, `icon_elevator`, `icon_host`, `icon_vending`, `icon_ready`, `icon_override`, `icon_warning`, `icon_radio`, `icon_battery`, `icon_health`, `icon_stamina`, `icon_power`, `icon_research`, `icon_scrap`, `icon_core`, `icon_skull`, `icon_eye`, `icon_footer_logo`.

Line colour bone `#d8d2c0` (`stroke-width` 2.2–2.6, round caps/joins), accents amber `#c8923a`, rust `#a85c34`, moss `#8fa05f`, dim teal `#7fa392`, dark fill `#1b1d1a`. Regenerate with `tools/art/build_icons.py` (plain Python or Blender Python). Suggested mapping: hub terminals → `terminal`/`mic`/`locker`/`meta`/`manual`/`elevator`/`host`; airlock → `vending`/`ready`/`override`; HUD → `health`/`stamina`/`battery`/`power`/`radio`/`research`/`scrap`/`core`/`warning`; bestiary → `skull`/`eye`; main menu/footer → `footer_logo`.

### 7.3 Theme (`scripts/art/ui_theme.gd`, `class_name ArtTheme`)

Analog bunker terminal styling: graphite / grey-green plates (`BG_PANEL`), boxy 2–3 px corners, worn stamped-steel borders (2 px top/left, 1 px right/bottom), bone text, muted amber primary buttons, rust danger, moss success, dim CRT teal readouts, subtle drop shadows on dialogs, no gradients or neon.

```gdscript
# Once per UI root (works for Control, Window, or CanvasLayer-based HUD):
ArtTheme.apply_to_root(self)

# Per-control helpers (override the theme on that control):
ArtTheme.style_button(host_button, "primary")        # default | primary | danger | success | ghost
ArtTheme.style_icon_button(vending_button, "vending", "VENDING")
ArtTheme.style_panel(dialog_panel, "dialog")         # panel | raised | dialog | inset | hud | terminal
ArtTheme.style_label(title_label, "heading")         # title | heading | subheading | body | caption | mono | value | warning | danger | success | dim
ArtTheme.style_progress(health_bar, ArtTheme.color("danger"))
ArtTheme.style_input(api_key_input)
ArtTheme.apply_font(readout_label, "mono", 15)

# Icons / colours / fonts:
button.icon = ArtLibrary.ui_icon("meta")             # or "icon_meta"
var accent := ArtTheme.color("accent")               # "bg", "panel", "border", "text", "text_dim", "accent", "danger", "success", "info", "warning" ...
var f := ArtLibrary.font("display_bold")             # falls back to ThemeDB.fallback_font if missing
```

`ArtTheme.font(kind)` and `ArtLibrary.font(kind)` never crash if TTFs are missing; the theme still builds with `ThemeDB.fallback_font`.

---

## 8. Runtime Library (`scripts/art/`)

### 8.1 `ArtLibrary` (`asset_library.gd`)

```gdscript
static func model(id: String) -> Node3D                 # cached PackedScene, instantiated; null if missing
static func scene(id: String) -> PackedScene            # null if missing
static func has_model(id: String) -> bool
static func model_ids() -> PackedStringArray            # 42 ids
static func item_model(item_id: String) -> Node3D       # "flashlight" -> item_flashlight
static func fp_hand(side := "r") -> Node3D              # "r" -> fp_hand_r, "l"/"left" -> fp_hand_l
# chest-mounted flashlight (operator_body) + constants:
#   OPERATOR_CHEST_LAMP = "operator_chest_lamp", OPERATOR_CHEST_LAMP_LEGACY = "operator_shoulder_lamp"
#   CHEST_LAMP_LENS_LOCAL = (0, 0, -0.25)        # lens offset in the lamp node's local space
#   CHEST_LAMP_LENS_REST_LOCAL = (0, 1.37, -0.44) # lens in rest-pose avatar/root space
#   FP_HAND_R_ID / FP_HAND_L_ID, FP_HAND_R_CAMERA_POS = (0.24, -0.24, -0.38), FP_HAND_R_CAMERA_YAW = 0.16
#   FP_HAND_L_CAMERA_POS = (-0.16, -0.26, -0.52), FP_HAND_L_CAMERA_YAW = -0.20
static func chest_lamp_node(root: Node3D) -> Node3D               # operator_chest_lamp, else legacy shoulder lamp
static func chest_lamp_lens_local(root: Node3D) -> Vector3        # (0,0,-0.25) chest / (-0.04,0.08,-0.177) legacy
static func attach_chest_flashlight(root: Node3D, light: SpotLight3D) -> bool  # parent light to lamp at lens, facing -Z
static func extract_parts(root: Node, names: Array) -> Dictionary
static func find_part(root: Node, part_name: String) -> Node3D
static func parts_with_prefix(root: Node, prefix: String) -> Dictionary
static func configure_operator(root: Node3D, suit_color: Color, visor_style := "standard", visor_energy := 1.15) -> Dictionary
static func tint_operator(root: Node3D, suit_color: Color) -> void
static func set_operator_visor(root: Node3D, style: String, visor_energy := 1.15) -> Node3D
static func count_triangles(root: Node) -> int
static func ui_icon(icon_name: String) -> Texture2D     # accepts "terminal" or "icon_terminal"; null if missing
static func icon_names() -> PackedStringArray
static func font(kind: String) -> Font                  # display | display_regular | display_semibold | display_bold | heading | body | mono | readout
static func ui_theme() -> Theme                         # cached ArtTheme.build_theme()
static func clear_cache() -> void
```

### 8.2 `ArtMaterials` (`material_library.gd`)

```gdscript
static func get_material(id: String) -> StandardMaterial3D   # cached palette id ("concrete", "steel_dark", "glow_amber", "screen", "flesh_pale", ...)
static func palette_ids() -> PackedStringArray
static func emissive(color: Color, energy := 1.3) -> StandardMaterial3D
static func glass(tint := GLASS_MURKY, alpha := 0.4) -> StandardMaterial3D
static func concrete(wet := false, mossy := true) -> StandardMaterial3D   # tex_concrete_moss, triplanar, fallback flat
static func wet_floor(wet := true) -> StandardMaterial3D                  # tex_wet_floor + ORM (AO/roughness/metallic), triplanar
static func steel(rusted := false, dark := false) -> StandardMaterial3D   # rusted -> tex_steel_rust triplanar
static func hazard_faded() -> StandardMaterial3D                          # tex_hazard_faded triplanar
static func texture(file_name: String) -> Texture2D
# GLB runtime helpers (match glTF material base names):
static func base_material_name(mat: Material) -> String
static func find_surface(inst: MeshInstance3D, mat_name: String) -> int
static func mesh_instances(root: Node) -> Array[MeshInstance3D]
static func find_material(root: Node, mat_name: String) -> Material
static func restyle(root: Node, mat_name: String, color: Color, emission_energy := -1.0, mode := "albedo", shared := false) -> int  # mode: albedo | emission | both
static func replace_material(root: Node, mat_name: String, replacement: Material) -> int
# Shader helpers (null if shader/texture unavailable):
static func make_crt_overlay(strength := 1.0) -> ShaderMaterial
static func make_hallucination(intensity := 0.0) -> ShaderMaterial
static func make_bunker_surface(kind := "concrete") -> ShaderMaterial  # concrete | concrete_wet | steel_rusted | floor_wet | hazard_faded
```

`GLB_MATERIAL_MAP` maps every Blender/GLB material name (`M_Steel_Dark`, `E_Amber`, `Screen`, `Eye_Violet`, …) to a palette id, so `ArtMaterials.get_material("glow_amber")` etc. can replace imported materials if you prefer not to touch the GLB ones.

> **Important — shared GLB materials & instance isolation (Phase 2 fix).** glTF-imported material resources are **shared by every instance** of the same PackedScene (two `operator_body` instances share one `Suit_Base`; two `terminal_hub` instances share one `Screen`; two `enemy_listener` instances share one `E_Bio_Green`). `ArtMaterials.restyle()` therefore duplicates the material on first edit and installs it as a surface override on **that** MeshInstance3D only (`resource_local_to_scene = true`), and reuses its own override on later calls. `ArtLibrary.tint_operator / configure_operator / set_operator_visor` use this path, so 8 differently-coloured suits, per-terminal screen tints and per-enemy pulses never bleed into each other. Rules for integration code:
> - Prefer `ArtMaterials.restyle(model, "Screen", accent, 1.1, "both")` (or `find_material(model, name)` **on an already-restyled instance**) over mutating the result of `find_material()` on a pristine instance; direct mutation of a pristine `find_material()` resource edits the shared source and affects every instance (past and future).
> - `restyle(..., shared = true)` is the explicit opt-in for editing the shared source material (e.g., global kill-switch); avoid it for per-instance state.
> - `replace_material(model, name, material)` always installs an instance-local surface override (safe).

### 8.3 `ArtAtmosphere` (`atmosphere.gd`) — environments, overlays, dying-light flicker, practicals

Optional Phase-2 helper (uses `ArtMaterials` + the shaders; fallback-safe, headless-safe, no RNG/global state). Only one `WorldEnvironment` should be active per viewport: either add `make_environment(kind)`, or call `apply_to_environment(existing_environment, kind)` on the Environment your level script already owns.

```gdscript
# --- environments (add one per scene / configure existing one in place) ---
add_child(ArtAtmosphere.make_environment("facility"))           # "facility" | "corridor" | "hero" | "hub" | "airlock" | "menu"
ArtAtmosphere.apply_to_environment(existing_env, "hero")         # in-place, returns void; null-safe
# WorldEnvironment helpers: get_meta("art_atmosphere_kind"), group "art_atmosphere"

# --- full-screen overlays (ColorRect, mouse_filter = IGNORE, full-rect anchored) ---
var crt := ArtAtmosphere.attach_crt_overlay(hud_layer, 0.5, 0.25)   # last child of HUD CanvasLayer; scanning/grain/vignette
ArtAtmosphere.set_overlay_strength(crt, 0.35)                       # live tweak; 0 hides
var halluc := ArtAtmosphere.attach_hallucination_overlay(hud_layer) # created hidden, post-process shader
ArtAtmosphere.set_overlay_intensity(halluc, 0.8)                    # 0..1 during apply_hallucination(duration); 0 hides
# (equivalent raw access when the shader is active: halluc.material.set_shader_parameter("intensity", v))
# standalone constructors: make_crt_overlay(strength := 0.5, scanline_strength := 0.25), make_hallucination_overlay()
# If a shader failed to load, a subtle translucent tint ColorRect is returned instead (never null).

# --- deterministic dying-light flicker (no RNG state, no allocations) ---
# flicker_multiplier(time, seed_value, intensity := 1.0) -> 0.0..1.05 (mostly 0.84..1.0, occasional stuttering brown-outs)
func _process(delta: float) -> void:
    _t += delta
    for i in _flicker_lights.size():
        var l: Light3D = _flicker_lights[i]
        l.light_energy = float(l.get_meta("base_energy")) * ArtAtmosphere.flicker_multiplier(_t, i * 131 + 7, 0.6)
# stateful wrapper for callers that prefer a dict:
var st := ArtAtmosphere.make_flicker_state(seed)                     # {seed, time, intensity}
var k := ArtAtmosphere.update_flicker_state(st, delta, 0.6)         # advances st.time, returns multiplier

# --- dim practical-light presets: amber | teal | red | cold | warm | bio | crt ---
var lamp := ArtAtmosphere.make_practical_light("amber", -1.0, -1.0, true)  # kind, energy override, range override, flicker meta
lamp.position = Vector3(0.0, 2.5, 0.0)
add_child(lamp)
# presets (energy, range m, colour): amber (0.65, 3.8, #f28c33) · teal (0.55, 3.6, #4c9e8f) · red (0.70, 3.5, #e02414)
#   cold (0.55, 4.2, #aec2a8) · warm (0.50, 3.8, #ffbd70) · bio (0.45, 3.2, #52b85c) · crt (0.35, 2.2, #389e70)
# ArtAtmosphere.get_light_preset(kind) returns {color, energy, range}; fade helper: light.set_meta("fade_visual", node)
```

Environment preset summary (set via `_set_prop` only when the property exists; volumetric fog / SSAO / SSIL / SDFGI stay off for the Compatibility renderer):

| kind | ambient energy | fog density / energy | exposure | glow intensity / strength / bloom | contrast / saturation |
|---|---|---|---|---|---|
| `facility` | 0.045 | 0.040 / 0.35 | 1.00 | 0.45 / 0.70 / 0.05 | 1.06 / 0.90 |
| `corridor` | 0.040 | 0.050 / 0.36 | 1.00 | 0.45 / 0.70 / 0.05 | 1.08 / 0.88 |
| `hero` | 0.040 | 0.022 / 0.38 | 1.04 | 0.50 / 0.75 / 0.06 | 1.08 / 0.90 |
| `hub` | 0.060 | 0.020 / 0.32 | 1.02 | 0.50 / 0.75 / 0.06 | 1.05 / 0.90 |
| `airlock` | 0.050 | 0.025 / 0.32 | 1.00 | 0.45 / 0.70 / 0.05 | 1.06 / 0.90 |
| `menu` | 0.055 | 0.028 / 0.34 | 1.00 | 0.45 / 0.70 / 0.05 | 1.08 / 0.88 |

### 8.4 Example: build a world-space grimy wall/floor without UVs

```gdscript
var wall_mat := ArtMaterials.make_bunker_surface("concrete_wet")   # triplanar texture + moss on low/up faces + damp gloss
if wall_mat != null:
    wall_mi.material_override = wall_mat
else:
    wall_mi.material_override = ArtMaterials.concrete(true, true)
floor_mi.material_override = ArtMaterials.wet_floor(true)          # puddle gloss + mossy seams + ORM
rib_mi.material_override = ArtMaterials.steel(true)                # rusted riveted plate texture
```

---

## 9. Generated Textures & Shaders

### 9.1 Textures (`assets/textures/`, generated by `tools/art/build_textures.py`, numpy + tiny PNG encoder, seamless/tileable)

| File | Size | Content |
|---|---|---|
| `tex_concrete_moss.png` | 512², 471 KB | grey dirty concrete: damp vertical streaks, cracks, moss patches, pale lichen, pits |
| `tex_steel_rust.png` | 512², 524 KB | weathered brushed steel: scratches, rust blooms + drips, pitting, verdigris hints |
| `tex_wet_floor.png` | 512², 261 KB | dark grimy concrete floor: expansion seams, mossy seam growth, puddle albedo |
| `tex_wet_floor_orm.png` | 512², 229 KB | ORM for wet floor: R = AO, G = roughness (0.07 in puddles → 0.74–0.95 dry/moss), B = metallic |
| `tex_hazard_faded.png` | 256², 115 KB | chipped/faded ochre-black diagonal hazard stripes with rusty chips |

Total 1.6 MB. Everything falls back gracefully to colour-only materials if textures are not imported.

### 9.2 Shaders (`scripts/art/shaders/`)

- **`bunker_surface.gdshader`** *(spatial)* — world-space triplanar albedo/ORM, moss creeping on upward + low surfaces, damp/wet darkening + gloss near the floor, optional ORM, slight `emission_glow`. No UVs needed: apply to procedural `BoxMesh` walls/floors or GLB surfaces alike.
- **`crt_overlay.gdshader`** *(canvas_item)* — full-screen scanlines, rolling flicker, film grain, heavy vignette, soot tint. Put on an ignoring `ColorRect` above HUD/scene (`ArtMaterials.make_crt_overlay(0.6)`).
- **`hallucination.gdshader`** *(canvas_item post-process)* — screen-texture wave warp, chromatic split, sickly violet↔moss vertical banding, crawling scan shadows, grain, closing vignette. Put on a full-screen `ColorRect` as the **last** child of the HUD overlay layer and animate `intensity` during `apply_hallucination(duration)`.

---

## 10. Previews (`assets/previews/`, 1440 × 810, low-key dark renders)

Regenerate everything with `blender -b --factory-startup -P tools/art/render_previews.py` (optionally `-- characters enemies items ...`). Renders use Cycles CPU, AgX, heavy darkness, one weak pool + dim teal/amber/red practical rims, wet floor/moss/puddle dressing, and finite haze only ahead of the camera.

| File | What it shows |
|---|---|
| `preview_characters.png` | 4 worn operator suit variants & the 4 visors (field grey-blue/standard, olive/split, khaki/halo, oxide-red/veteran) with the **chest-mounted flashlight** on each torso, wet studio floor, weak warm pool |
| `preview_fp_view.png` | first-person viewmodel mock: `fp_hand_r` gripping `item_flashlight` + optional `fp_hand_l` support hand on the barrel at camera framing (≈70° vertical FOV), suit-tinted sleeves, warm lamp bounce against a dark bunker wall |
| `preview_enemies.png` | Listener, Lurker and the Mimic tell prop as near-silhouettes with dim teal/bile/violet rims |
| `preview_terminals.png` | retro-metal analogue consoles: terminal_hub, console_coop, supply_cache, terminal_vending, tripwire_emitter, override_panel under a single weak torch pool |
| `preview_airlock.png` | rusted freight-lift bay: elevator_arch + blast_door_frame/blast_door + override_panel (cast junction box, flip-up cover, caged amber bulb) + ceiling_light, dying pool, teal ring, red beacon |
| `preview_props.png` | locker_bank, desk_terminal (olive CRT desk + handset + lamp), server_rack (relay/tape rack), lab_tank (murky, specimen, algae), bunk_bed, crates a/b/c, barrel, pipe elbow, wall pipes, vent |
| `preview_hub.png` | hub_console_bank (three round-corner CRT monitors, tape bay, side relay racks), hub_signal_dish, hub_generator + operator in a dim cavernous staging bunker |
| `preview_items.png` | all 9 pickup models on a damp wall bench |
| `preview_corridor.png` | claustrophobic 2.3 m × 2.8 m corridor mock-up: ribbed bulkheads, low pipes, moss/puddles, failing lamp, factory silhouettes, flashlight cone, Listener ahead, Lurker low |
| `preview_hero_rooms.png` | double-height hero-room mock-up: hero_reactor_turbine + hero_culture_tank_broken with operator for scale, cold skylight shaft, red beacon |

### 10.1 In-engine integration review (`integration_*.png`, final pass 2026-12-27)

Eight windowed captures (1280 × 720, OpenGL Compatibility, real game scenes driven by an isolated out-of-repo probe; all 0.33–0.45 MB) record the final integrated art pack after the retro-metal console rebuild, hub/lift-bay/airlock lighting and label pass, first-person hand/torso polish and old-TV/CRT UI pass:

| File | What it shows | Verdict |
|---|---|---|
| `integration_main_menu.png` | Main Menu: host/join panels, callsign + suit row, field notes, CRT frame and scanline backdrop | Good: legible, analog terminal layout, amber/moss accents, header/footer status bars |
| `integration_hub.png` | Surface Command Hub overview from the south-east: dais pedestal + beacon, teal/amber floor rings, Descent Lift arch, terminal row with old olive/gunmetal kiosks (`terminal_hub`) and readable world labels, compact dark FP hand | Good: set-piece pools and labels read without clipping; hall stays dark and cavernous |
| `integration_fp_lookdown.png` | Hub look-down with flashlight on: chest-lamp warm lens + dark trimmed first-person torso, held flashlight and compact dark right hand, dais/lift beyond | Good: torso no longer a pale mass; chest lamp reads clearly, body is a dark silhouette |
| `integration_facility_corridor.png` | Floor 1, 2.3 m corridor, flashlight on: rust-streaked bulkheads, wet floor, Listener with its name floating above the head (no chest overlap) | Strong: narrow, dark, genuinely creepy |
| `integration_hero_archive.png` | Control-archive hero room (seed 3) in the flashlight beam: rebuilt `hub_console_bank` (olive/gunmetal, three dim-phosphor `Screen` CRTs, reel bay, gauges, knobs) flanked by `desk_terminal` desks and `server_rack` relay racks, Research Data pickup at right | Strong: old analog console set reads clearly as 1970s–80s hardware |
| `integration_hero_lift_bay.png` | Hero room `lift_bay` elevator arch front, torch on: `AIRLOCK ELEVATOR — LOCKED · POWER CELLS 0/2`, teal ring, worn hazard stripes, olive/gunmetal portal | Strong landmark, prompt reads cleanly |
| `integration_airlock.png` | Floor 1 cleared: red-lit blast door + hazard ring, Host Override station, Ready-Check Switch terminal (old cabinet, green CRT), floor rings, `Core Data extracted: +30` toast | Strong red/green contrast, labels inside the frame |
| `integration_ui_airlock_vending.png` | Vending Terminal modal with old-TV/CRT scanline-ghost UI treatment | Good: dense but legible, cohesive analog UI |

Remaining rough edges observed while shooting (domain-owned, not edited here): (a) with the flashlight **on** at level pitch the first-person chest lamp / body can peek into the bottom-centre edge as a small warm bright blob (`scripts/player/player_avatar.gd`: `FP_BODY_DROP` / `FP_LAMP_OFFSET`); captures here avoid it by aiming slightly higher or keeping the torch off. (b) The airlock south-wall status banner (`WAITING FOR CREW`) is very large and clips at the frame edge from west-facing angles (`scripts/level/airlock.gd`). (c) In the look-down the chest-lamp lens reads as a hot bright disc against an almost black torso, so torso detail is mostly lost (`player_avatar.gd` FP palette / lamp lens energy). Earlier art-owned tweaks (slimmer `fp_hand_r/l`, retro-metal console rebuild, preview re-renders) remain in place.

---

## 11. Integration Map (Phase 2, Lead-coordinated)

> Every helper fails soft: if `ArtLibrary.model(id)` returns `null` (asset missing/not imported), keep the current primitive path. Do not rename existing signals, methods, RPCs, node names or colliders; hide/remove only the old visual children (and their old visual lights) when replacing visuals, or overlay the GLB on top of collision boxes where noted.

### 11.1 GameplayAndInventoryAgent — Operator / Mimic / Item pickups

**`scripts/player/player_avatar.gd` (`PlayerAvatar`)**
- In `_build_body()` add `_art_root := ArtLibrary.model("operator_body")` as a child of `_body`; if non-null, skip creating the old primitive boxes/capsules (or hide them). `_art_root.position = Vector3.ZERO`.
- Replace `_apply_suit()` with `ArtLibrary.tint_operator(_art_root, suit_color)` (tints `Suit_Base` + darkened `Suit_Dark`). Call once in `_configure`/`set_suit_color`.
- Replace visor primitive building in `_apply_visor()` with `ArtLibrary.set_operator_visor(_art_root, visor_style, 1.15)`. Keep `VISOR_STYLES` validation; the pack's dim visor colours live in `ArtLibrary.VISOR_GLOW`.
- Keep the existing `_body` wrapper for crouch (`_body.position.y = -CROUCH_DROP`, `_body.rotation.x = deg_to_rad(-11)`), first-person hiding (`_body.visible = show`), and `HeadPivot` logic if you want head pitch: either parent is unchanged (helmet is a sibling inside the GLB root) or add `ArtLibrary.find_part(_art_root, "operator_helmet")` and set its `rotation.x = _look_pitch * 0.6` (pivot is at the neck). Torso lean/arms/legs can be animated by rotating the named part nodes around their joint pivots.
- **Flashlight (chest-mounted on `operator_body.glb`):** the primary lamp node is **`operator_chest_lamp`** at root-space `(0.0, 1.37, -0.19)`; its lens centre is local **`(0, 0, -0.25)`** = rest-pose root space **`(0, 1.37, -0.44)`**, facing −Z. The old `operator_shoulder_lamp` node no longer exists in `operator_body.glb`; `ArtLibrary.chest_lamp_node(root)` checks `operator_chest_lamp` first and falls back to the legacy `operator_shoulder_lamp` name (lens `(-0.04, 0.08, -0.177)`) only if an old avatar asset is loaded. Attach the `SpotLight3D` with `ArtLibrary.attach_chest_flashlight(_art_root, _light)` — it reparents the light to the lamp node at the lens offset with identity rotation, so the beam follows torso turns/leans and the lens is the light origin. If no lamp node exists, keep the light on the avatar root / head pivot as today. When the flashlight is off, dim the lens: `ArtMaterials.restyle(_art_root, "LampLens", Color(1.0, 0.74, 0.44), 0.0, "emission")` (and back to `1.6` when on; `E_Warm` emitter dot 0.0–1.2). Keep `_light` energy modest (2.6–3.4, range 11–14 m, angle 27–29°). First-person: the local camera-mounted `SpotLight3D` on `PlayerController` stays the lighting source (same lens world position), while the avatar's chest lamp is hidden with the rest of `_body`.
- **First-person viewmodel hand (local player, `PlayerController` / `PlayerAvatar`):** add `ArtLibrary.fp_hand("r")` (and optionally `"l"`) as a child of the local `Camera3D` (or the avatar's camera rig) with `position = FP_HAND_R_CAMERA_POS (0.24, -0.24, -0.38)` and `rotation = Vector3(0.04, 0.16, -0.10)`; tint the sleeve with `ArtLibrary.tint_operator(hand, suit_color)`. The hand's origin is the palm/grip centre, so the held item (`ArtLibrary.item_model("flashlight")`, `item_stun_baton`, `item_motion_sensor`, …) can be added as a child of the hand (nudged forward ~`(0, 0, -0.05)`; long axis along −Z; `item_flashlight` at scale ≈1.15 fits the grip bore). Show the hand only for the local living player, hide it when first-person body is hidden by menus/death, lower it slightly while crouching/sprinting (`position.y -= 0.05…0.08`, extra roll), and keep `cast_shadow = OFF` on the hand + held item. Keep the primitive `PlayerAvatar` fallback when `fp_hand_r` is missing.
- Radio indicator: keep the existing `RadioLed` sphere or use `ArtMaterials.restyle(_art_root, "E_Cyan", Color(0.36, 0.82, 0.34), 1.2, "both")` on the pack LED for transmit feedback; leave nameplate `Label3D` unchanged.
- **Do not** edit `ArtMaterials.find_material(root, "Suit_Base")` on a pristine avatar: glTF materials are shared across all instances, so that would recolour every player and the Mimic. `tint_operator / configure_operator / set_operator_visor / restyle` are instance-local (per-avatar overrides); `restyle(..., shared = true)` is the explicit shared opt-in.
- Fallback: if `ArtLibrary.model("operator_body") == null`, run exactly today's primitive code path.

**`scripts/enemies/mimic_enemy.gd`** — already copies `PlayerAvatar`; nothing extra required. Optional tell: on radio hijack / glitch states, spawn `ArtLibrary.model("mimic_tell_eye")` scaled ≈0.55–0.7 hovering ~0.12 m in front of the visor for 0.4–0.8 s (or as a floor prop near ambush spots), pulse `MimicTell_Eye` via `ArtMaterials.restyle(tell, "Eye_Violet", Color(0.58, 0.28, 0.78), 2.0, "both")`. The eye/iris are dim by default (`Eye_Violet` 1.75 energy).

**`scripts/items/world_item.gd` (`WorldItem`)**
- In `_build_visuals()` (around line 435): `var art := ArtLibrary.item_model(item_id)`; if non-null, parent it to `_visual_root` (or a child pivot), scale up slightly if needed for legibility (models are already 1.3–1.6× real scale at 0.2–0.55 m), keep `_visual_root` spin/bob; the primitive colored box/icon becomes the fallback only. Each model already carries an emissive accent (flashlight lens, battery bars, power cell plasma, radio LED, sensor radar, research core, baton arcs, keycard strip) — do not add another halo. Keep the existing `Area3D`/collision and label.
- The library maps `ItemDatabase` ids: `flashlight → item_flashlight`, `walkie_talkie → item_walkie_talkie`, `battery_pack → item_battery_pack`, `power_cell → item_power_cell`, `keycard → item_keycard`, `stun_baton → item_stun_baton`, `motion_sensor → item_motion_sensor`, `research_data → item_research_data`, `scrap → item_scrap` (via `ArtLibrary.item_model(item_id)`).
- Do **not** change `ItemDatabase` colors/semantics.

### 11.2 EnemiesAndTrapsAgent — Listener, Lurker, traps

**`scripts/enemies/listener_enemy.gd`**
- In `_build_visuals(root)` replace the primitive cylinders/boxes with `var art := ArtLibrary.model("enemy_listener")`; add to `root`; if null keep primitives. The class already rotates `_visual_root.rotation.x` for the attack lunge — keep using `_visual_root`.
- Parts: `Listener_Body`, `Listener_Claws`, `Listener_Ears`, `Listener_SonarGlow`. Suggested life: in `_process`, scale `Listener_Ears`/`Listener_SonarGlow` around 1.0 ± 0.04·sin(t·2.1) while investigating, ±0.08 in chase (pivot is the ear-hub centre); pulse `Listener_SonarGlow` material `E_Bio_Green` via `ArtMaterials.restyle(art, "E_Bio_Green", Color(0.40, 0.82, 0.36), energy, "emission")` emission 1.1–2.0 (instance-local — two Listeners pulse independently; mutating `find_material()` on a pristine instance would share the material between all Listeners); on stun lower both (~0.9) and on death hide the nodes / stop. Keep all AI logic untouched. Keep the enemy `CollisionShape3D` and collision layers as they are.
- Existing `_rpc` state flags work unchanged.

**`scripts/enemies/lurker_enemy.gd`**
- Same swap in `_build_visuals(root)`: `ArtLibrary.model("enemy_lurker")` added to `_visual_root`; fallback when null. Nodes `Lurker_Body`, `Lurker_EyeCluster` (pivot at the eye cluster). Pulse `Eye_Violet` emission (1.4–2.4) with `ArtMaterials.restyle(art, "Eye_Violet", Color(0.56, 0.26, 0.76), energy, "emission")` (instance-local, so two Lurkers pulse independently) and scale `Lurker_EyeCluster` 1.0–1.08 when in chase/ambush, shrink/flicker when observed/hiding (existing hidden logic still toggles `_visual_root.visible`). The old lunge rotation on `_visual_root.rotation.x` remains valid.

**`scripts/items/coop_console.gd` (`CoopConsole`)**
- In `_build_visuals()` replace primitive pedestal with `ArtLibrary.model("console_coop")` (single node with `Screen`, `E_Cyan` pad A, `E_Amber` pad B, `E_Teal` sync orb). Offline → dim pads (emission ≈ 0.4–0.6 via `ArtMaterials.restyle`/`find_material`), online → brighter (1.2–1.6). Keep the `Area3D`/`CollisionShape3D`, prompt text, holder wiring, and existing signal/online flag.

**Traps**
- `lockdown_blast_door.gd`: replace door slab visual with `ArtLibrary.model("blast_door")` (origin centre, front −Z) positioned at the doorway centre and slide it along its local X by ±(door width) when opening (keep runtime blocker on layer 16). Add `blast_door_frame` (scaled to doorway) around the opening, and `override_panel` on a post outside the room (origin on mounting plane; face it toward the player). Use `ArtMaterials.restyle(model, "E_Red", Color(0.88, 0.12, 0.06), 1.9, "both")` for locked state / pulse, amber-grey when released. Keep the existing external `Area3D` for the override interaction and all timer/failsafe logic. If doorway width is 2.3 m, scale blast_door and frame to ≈0.82 in X (and frame Z/Y accordingly) or mount the slab behind the wall.
- `laser_tripwire.gd`: place `tripwire_emitter` at beam endpoints `a` and `b` (origin floor; rotate so local −Z points along the beam), lens local `(0, 1.02, −0.27)` (lift post if beam height differs). Keep the existing red beam mesh/box; reduce its emission and alpha (e.g., alpha 0.55, emission 1.6) so it reads as a thin dying red line; `LaserLens` material handles the post glow. On trigger, flicker `LaserLens`/beam, then off during cooldown.
- `hallucination_vent.gd`: replace vent visual with `ArtLibrary.model("vent_grate")` placed at floor y ≈ 0.04 (or rotated 90° on walls); keep gas `CPUParticles3D` logic, tint gas sickly moss/violet (`Color(0.42, 0.55, 0.36, 0.45)` / violet accents) instead of bright neon.

### 11.3 LevelAndHubAgent — Hub, facility generator, caches, elevator, airlock

**Corridor / hero-room geometry (`facility_generator.gd`)** — follow §5: corridor clear width **2.3 m**, ceiling **2.8 m**; door openings 1.9–2.2 × 2.2–2.35 m; standard rooms 8–12 m at 2.8–3.0 m ceiling; **2–4 hero rooms 14–18 m wide at 5.0–6.5 m** (seeded archetype on room dict); grid spacing ~22–24 m so hero rooms fit with 2.3 m corridors. Suggested material swaps in `_build_structures/_build_room/_build_corridor`:
- floors → `ArtMaterials.wet_floor(true)` (or `make_bunker_surface("floor_wet")`);
- walls → `ArtMaterials.make_bunker_surface("concrete_wet")` / `concrete(true, true)`; lower dado band → `steel(true)` or `paint_green`;
- ceilings → `concrete(false, false)` tinted dark (`CONCRETE_DARK`);
- ribs/bulkheads/frames → `ArtMaterials.steel(true)` / `make_bunker_surface("steel_rusted")`; door frames riveted steel;
- hazard strips → `ArtMaterials.hazard_faded()` or muted `M_Amber`; remove/replace bright cyan/red emissive strips with **sparse** dim practicals in the room accent colours (dim amber for most rooms, dim teal only in start/exit/console rooms) — e.g. keep one short strip per wall pair max, emission 1.0–1.2, energy 0.25–0.45 with Omni range ~2.0–2.6 m, and add `M_Moss_Dark`/puddle decals along wall bases (low-poly clumps or simple quads with the concrete texture).
- Corridor dressing: `ceiling_light` (decimal scale 0.86–0.9 fits 2.3–2.8 m ceilings) mostly **dead** (no light) with `E_White` dimmed (0.3–0.5) on 2–4 fixtures; 1 live spot/omni every 14–18 m (table §4.2); `wall_pipe_set` on walls (scale 1.1–1.35, placed so lowest pipe stays above 2.4 m); `vent_grate` on floors/walls with moss; `override_panel` beside doors; occasional `tripwire_emitter`/`crate_lab_a`/`barrel_hazard` at corridor alcoves (keep collision to existing blockers).
- Room prop pool (replace generic `plan.props` boxes visually, keep collision boxes): `crate_lab_a/b/c`, `barrel_hazard`, `locker_bank`, `server_rack`, `desk_terminal`, `bunk_bed`, `lab_tank`, `vent_grate`, `wall_pipe_set`, `pipe_elbow`, `override_panel`, `terminal_hub`, `tripwire_emitter`. Choose deterministically from the seeded RNG so host/clients match.
- Hero rooms: place `hero_reactor_turbine` / `hero_culture_tank_broken` / other archetype dressing per §5.2, then add blockers for the landmark footprint (the base is ~4–5 m across) or place it on a raised/off-limits centre island. `hero_reactor_turbine` and `hero_culture_tank_broken` are non-colliding decoration.
- Environment: `_make_environment()` → §4.1 numbers (ambient 0.03–0.07, fog density 0.02–0.05, tonemap filmic, optional restrained glow). Quickest path: `ArtAtmosphere.apply_to_environment(env, "facility")` (or `"hero"` for hero rooms, `"corridor"`) inside the existing builder, or add one `ArtAtmosphere.make_environment("facility")` per scene; use `ArtAtmosphere.make_practical_light("amber" | "teal" | "red" | "cold" | "warm" | "bio" | "crt", ...)` for dim fixtures and `ArtAtmosphere.flicker_multiplier(time, seed, 0.6)` in the lamp `_process` loop (§8.3). Only one WorldEnvironment per viewport.
- Lighting: `_build_light` / `_build_lighting` → §4.2 energies/ranges/counts; tint plan `lights` colours to practical categories (amber/teal/red/white-dim), lower energies by ~70–85 % compared with the current bright values, alternate dead fixtures without lights, add flicker to ~40 % of live ones. Do not light every room.

**`hub.gd` / `hub_terminal.gd`**
- In `HubTerminal._build_visuals()`: build `var art := ArtLibrary.model("terminal_hub")` (or special-case `terminal_type == "descent_elevator"` → `elevator_arch` + separate interact `Area3D`; `vending` → `terminal_vending`; `ready_check` → `terminal_hub`; `host_override` → `override_panel` on a post) inside `Visuals`; keep `InteractShape`, `NameLabel`, `HintLabel`, accent light (retune: energy 0.6–0.9, range 4.0–5.0) and all interaction code. If `art != null`, hide the old primitive boxes/labels? Keep labels; hide old meshes. Tint screens: `ArtMaterials.restyle(art, "Screen", accent_bright, 1.15, "both")` — choose muted accents per terminal: amber `(0.90, 0.55, 0.20)` for meta/elevator/locker, CRT teal `(0.22, 0.62, 0.44)` for mic/manual/host_settings, green-moss `(0.45, 0.70, 0.34)` for ready. Pulse screen emission 0.9–1.25, never > 1.4.
- In `hub.gd`: replace/adorn hub primitive props with `hub_signal_dish` (corner), `hub_console_bank` (command station), `hub_generator` (side), `crate_lab_*`/`barrel_hazard`/`locker_bank`/`server_rack`/`bunk_bed`/`vent_grate`/`wall_pipe_set`/`pipe_elbow`, plus per-terminal pools per §5.3. Keep spawn points and colliders; reduce ambient/coloured lights by ~70 % and restrict to pools.

**`facility.gd` + `supply_cache.gd`**
- `AirlockElevator` interactable visual: `elevator_arch` (front toward room) + `override_panel` / `tripwire_emitter` optional; status ring `E_Cyan` dim teal when locked, set to green `(0.33, 0.78, 0.42)` and energy 1.6 when unlocked; beacons `E_Amber` pulse 0.5–1.0 Hz; add a weak teal point light (energy 0.35, range 3.5) at the ring. Keep the elevator `Area3D`, prompt, progress RPCs, and departure radius logic untouched.
- `SupplyCache._build_visuals()`: add `ArtLibrary.model("supply_cache")` to `Visuals`; hide old meshes; keep `InteractShape`, label, light (retune amber light energy 0.5–0.8, range 3.0–4.0). In `set_opened()`/`_apply_opened_visuals()` rotate `Cache_Lid.rotation.x = -1.25` (slerp optional), turn beacon `E_Amber` → dim green via `ArtMaterials.restyle(model, "E_Amber", Color(0.36, 0.82, 0.34), 0.5, "both")`, dim reader `E_Cyan` to 0.25, light to green energy 0.25. Keep `opened`, `cache_interact` flow, prompts.
- Decorate elevator/exit rooms, airlock pods etc. with `crate_lab_*`, `barrel_hazard`, `wall_pipe_set`, `locker_bank`, `server_rack`, `lab_tank` (see §5.2/§5.3).

**`airlock.gd`**
- HubTerminal special cases as above (`vending` → `terminal_vending`, `ready_check` → `terminal_hub` tuned CRT teal/green, `host_override` → `override_panel` on post). Use `ArtLibrary.model("blast_door")` scaled to fit as the sealed exit hatch visual inside `blast_door_frame` (static, closed; status strips tinted red when not all ready, moss-green when all ready). Spawn pods can stay primitives or use `crate_lab_c`/pads; add `locker_bank`, `bunk_bed`, `server_rack`, `elevator_arch` for the next-floor lift, `ceiling_light` dead silhouettes. Lighting: 1 weak cold pool above ready-check, 1 dim amber over vending, ambient 0.04–0.06, fog 0.02–0.03.

### 11.4 UIAndSaveSystemAgent — applying the theme/icons/fonts

- **Main menu (`main_menu.gd`)**: `ArtTheme.apply_to_root(self)` at the end of `_ready()` (or before adding children). Style the Host button `"primary"`, Join `"success"`, Host Settings `"ghost"`, optional `ArtTheme.style_icon_button(host_btn, "host", "HOST GAME")`. Title label `ArtTheme.style_label(title, "title")` + optional `icon_footer_logo` texture as a `TextureRect`. Use `ArtTheme.style_panel(panel, "terminal")` for the main plate. Dim background: keep scene dark with a subtle `ColorRect` + `ArtMaterials.make_crt_overlay(0.5)` as last child (mouse_filter ignore).
- **`hub_ui.gd` / `airlock_ui.gd` / `host_settings_ui.gd` / `pause_menu.gd` / `field_manual.gd`**: call `ArtTheme.apply_to_root(self)` (CanvasLayer → themes all Controls). Give modal root panels `ArtTheme.style_panel(panel, "dialog")`, inner cards `"panel"`/`"inset"`, primary action buttons `"primary"`, destructive/override `"danger"`, ready/apply `"success"`, cancel `"ghost"`. Inputs: `ArtTheme.style_input(line_edit)`. Headings: `ArtTheme.style_label(lbl, "heading")`; readouts/balances: `"mono"`/`"value"`; warnings `"warning"`. Add icons to buttons/tabs with `button.icon = ArtLibrary.ui_icon("meta")` (or `ArtTheme.style_icon_button`). Parent icons set the theme icon colours automatically.
- **`hud.gd`**: call `ArtTheme.apply_to_root(self)`; style hotbar/prompt panels with `ArtTheme.style_panel(container, "hud")`; bars with `ArtTheme.style_progress(bar, ArtTheme.color("danger"))` (health), `ArtTheme.color("accent")` (battery), `ArtTheme.color("moss")` (stamina); hotbar slot icons from `ArtLibrary.ui_icon(item_icon)` (`flashlight`→`icon_power` or `icon_terminal`? best: add `icon_battery` for battery, `icon_radio` for walkie, `icon_power` for power cell, `icon_terminal` for flashlight? recommended map: flashlight→`icon_terminal` fallback `icon_power`, walkie_talkie→`icon_radio`, battery_pack→`icon_battery`, power_cell→`icon_power`, keycard→`icon_override`, stun_baton→`icon_warning`, motion_sensor→`icon_eye`, research_data→`icon_research`, scrap→`icon_scrap`; currencies `icon_research`, `icon_scrap`, `icon_core`; team/dead → `icon_skull`/`icon_eye`; radio indicator → `icon_radio`).
- **Overlays**: `var crt := ArtAtmosphere.attach_crt_overlay(self, 0.5, 0.25)` (full-rect, mouse-ignoring, last child of the HUD CanvasLayer; subtle scanlines/grain/vignette; `ArtAtmosphere.set_overlay_strength(crt, v)` to tune). For hallucinations: `var halluc := ArtAtmosphere.attach_hallucination_overlay(self)` (hidden by default) and drive it with `ArtAtmosphere.set_overlay_intensity(halluc, v)` — animate `v` 0→0.85→0 over `apply_hallucination(duration)`; at ~0 the overlay hides itself (screen-texture post effects cost fill rate). Both helpers return a fallback translucent ColorRect if the shader is missing, so no extra null checks are required; the older primitives (`ArtMaterials.make_crt_overlay/make_hallucination`) remain available.
- Everything is optional: if a font/icon/theme helper returns null, current UI still functions.

### 11.5 Lighting / corridor-dimension quick reference for LevelAndHubAgent

| Zone | Ambient energy | Fog density | Live practicals | Emissive intensities |
|---|---|---|---|---|
| Corridor (2.2–2.4 m wide, 2.7–2.9 m ceiling) | 0.03–0.05 | 0.035–0.055 | ≤1 live ceiling fixture per 14–18 m (0.35–0.8 omni / 0.8–1.4 spot, range 3.5–5.0 m); 2–4 dead fixtures as props; 1 red beacon per locked door | dim `E_White` on live fixtures only |
| Standard room 8–12 m, ceiling 2.8–3.0 m | 0.04–0.06 | 0.02–0.035 | 0–1 amber/teal emergency lamp (0.45–0.9, range 3.0–4.5 m); CRT/tank glow 0.25–0.5 | screens 0.9–1.25 |
| Hero room 14–18 m, ceiling 5.0–6.5 m | 0.03–0.05 | 0.015–0.03 | 1 key pool/shaft (spot 1.2–2.2, 26–34°, range 9–14 m) + 1–2 landmark lamps/beacons (0.6–1.1, range 4–6 m); 70–85 % silhouette | landmark beacon / residue glow |
| Hub (dim cavernous staging hall) | 0.05–0.07 | 0.015–0.025 | 1 pool per terminal (0.9–1.3, 40–46°, range 4.5–5.5 m) + dish/generator local pools; 60–70 % shadow | CRT screens 0.9–1.25, beacons 0.9–1.4 |
| Airlock | 0.04–0.06 | 0.02–0.03 | 1 cold pool over ready-check + 1 amber pool over vending + red/green status lamps at exit | screens 0.9–1.2, strips 0.8–1.2 |
| Flashlight (always primary) | — | — | 2.6–3.6 energy, range 11–14 m, angle 26–30°, attenuation 0.8–1.0 | lens 1.4–1.8 |

---

## 12. Regeneration Pipeline (`tools/art/`)

```powershell
$blender = "C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe"
# 1) (re)build all 42 GLBs + manifest  (~8 s)
& $blender -b --factory-startup -P tools/art/build_all.py                # or: -- operator enemies facility hub heroes fp_hand items
# 2) regenerate tileable textures (numpy, bundled with Blender)
& $blender -b --factory-startup -P tools/art/build_textures.py
# 3) regenerate the 22 SVG icons (any Python 3 works too)
& $blender -b --factory-startup -P tools/art/build_icons.py
# 4) render low-key previews (~5 min CPU)
& $blender -b --factory-startup -P tools/art/render_previews.py          # or: -- corridor hero_rooms enemies ...
# 5) import + art tests
& "C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe" --headless --path . --import --quit
& "C:\Users\maxth\AppData\Local\Temp\opencode\godot43\Godot_v4.3-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn
```

| Script | Purpose |
|---|---|
| `lib_art.py` | Blender helper library: bunker palette, beveled boxes / cylinders / spheres / tori / Catmull-Rom tubes / prisms, weathering helpers (`add_moss`, `add_clump`, `add_puddle`, `add_streak`), pivots, GLB export, stats & manifest merge. |
| `assets_operator.py` | `operator_body` (13 named parts). |
| `assets_enemies.py` | `enemy_listener`, `enemy_lurker`, `mimic_tell_eye`. |
| `assets_facility.py` | 22 facility/hub-kit models (the 7 retro-metal terminal/console/cache/rack/desk builders are delegated to `assets_old_hw.py`). |
| `assets_hub.py` | `hub_signal_dish`, `hub_generator`; `hub_console_bank` is delegated to `assets_old_hw.py`. |
| `old_hw.py` | Reusable 1970s–80s analogue hardware helpers: thick-bezel CRT (dark glass + `Screen` + dim text rows), analog gauge, guarded bat toggle, bakelite knob, indicator lamp, 7-segment read-out, louver panel, grab/side handles, keycap bank, tape reel, telephone handset + coiled cord, rivet helpers, faux stencil lettering. |
| `assets_old_hw.py` | Builders for the 8 retro-metal machines: `terminal_hub`, `terminal_vending`, `console_coop`, `supply_cache`, `override_panel`, `hub_console_bank`, `desk_terminal`, `server_rack`. Keeps node names, pivots and runtime material names; adds GLB-only `M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab` in `lib_art.PALETTE`. |
| `assets_heroes.py` | `hero_reactor_turbine`, `hero_culture_tank_broken`. |
| `assets_fp_hand.py` | `fp_hand_r`, `fp_hand_l` first-person viewmodel hands (glove + armoured sleeve, origin at grip centre). |
| `assets_items.py` | 9 `item_*` pickups. |
| `build_all.py` | Orchestrates module builds, exports to `assets/models/`, updates `tools/art/asset_manifest.json`. |
| `build_textures.py` | numpy tileable texture generator + minimal PNG encoder. |
| `build_icons.py` | Generates the 22 SVG icon sources. |
| `render_previews.py` | Cycles studio preview scenes (dark/low-key). |
| `asset_manifest.json` | Machine-readable inventory: per-asset tris, verts, per-node pivots/bounds/materials, size bytes. |

Runtime support added in Phase 2: `scripts/art/atmosphere.gd` (`ArtAtmosphere` — environment presets, CRT/hallucination overlays, deterministic `flicker_multiplier` / `make_flicker_state` / `update_flicker_state`, dim practical-light presets; covered by `tests/test_art.gd::test_atmosphere_helpers`). No asset ids, paths, node names, pivots or materials changed in Phase 2.

Reproducible, CPU-only, no external image assets; commit only the scripts, GLBs, textures, icons, fonts + OFL licenses, previews and manifest. No Blender binaries, `.blend`, zips or caches live in the repo.

---

## 13. Known Limitations & Recommended Integration-Phase Work

1. **No skeletal animation.** Operator parts, Listener and Lurker are rigid named nodes with joint pivots; Phase 2 scripts should animate via part rotations (walk swing, lunge, sonar ear pulse, Lurker eye pulse) — the existing `_visual_root.rotation.x` lunges keep working.
2. **Operator first-person view** hides the whole `_body` as before; the GLB body is intended for remote proxies, Mimic and menus/spectator views. No separate first-person arms model was produced.
3. **Materials from GLB import are per-file** — tinting `Suit_Base` etc. affects only that avatar instance (good for 8 players); use the helpers rather than global material lookups.
4. **Moss/puddle geometry adds overhang** to model AABBs (see inventory bounds); place props by their documented footprint/origin rather than raw AABB. Puddle/slime polygons use alpha-blended materials and should sit just above the floor (y ≈ 0.004–0.03 in the GLBs) to avoid z-fighting if floors use overlapping planes.
5. **Blast door width vs narrow corridors.** `blast_door` (3.0 m) / `blast_door_frame` (2.6 m clear opening) are sized for wide leaf-room doorways or scaled ~0.82 for 2.3 m corridors; decide in Phase 2 whether to treat them as scaled corridor doors or room-side leaves. `elevator_arch` already fits 2.3 m corridors (opening 2.0 × 2.25 m).
6. **Shader compilation in Compatibility renderer** was not exercised on a GPU in this headless environment; all three shaders load and instantiate in Godot 4.3 headless, but the Lead/UI agent should confirm the screen-texture hallucination effect and triplanar shader visually in a windowed run and keep the `null`/fallback path (`ArtMaterials.*` StandardMaterial3D alternatives).
7. **Hallucination shader** is a full-screen canvas post effect using `hint_screen_texture`; on weak GPUs prefer the StandardMaterial3D/HUD-overlay path during normal play and enable it only while hallucinating.
8. **No collision shapes on GLB assets** — collisions remain the runtime geometry per ROADMAP guardrails; landmarks (`hero_*`) are non-colliding silhouettes and need separate blockers if they sit inside walkable areas.
9. **Textures are stylised procedural noise**, not scanned PBR; roughness/metallic maps exist only for the wet floor (ORM). Additional normal maps were intentionally skipped to keep the pack small and self-contained.
10. **Blender emission strengths** were tuned so the assets read well in dark Godot scenes (≤ 2.2); if the project enables strong glow, raise `glow_hdr_threshold` rather than emission energies.
11. **Recommended next steps:** integrate operator + items + enemies first (highest visual payoff, localized changes), then terminal/cache/elevator/blast-door swaps, then world-space triplanar wall/floor materials + corridor narrowing + hero rooms (biggest level change, needs generator edits), then UI theme pass, finishing with a windowed visual sanity run and updates to `README.md`/`ROADMAP.md` by the Lead.
