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
- **Player robots (story):** the players are old autonomous recon robots sent into the derelict Cold-War lab / bunker to investigate and transmit as much data as possible before they are lost. They are fully autonomous units driven directly by the players; instructions, status and read-outs appear on their built-in screens, lamps and chest optics. Their chassis is chipped olive-drab / gunmetal painted steel over exposed servo, bellows and hydraulic joints, with an old sensor-head (camera housing + dark optic glass, no human face), a flush caged chest headlamp and a prominent old military field-recorder / radio transmitter pack on the back.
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

10. **Autonomous recon-robot redesign (latest):** `operator_body.glb` is now an old 1970s-80s military recon robot, not a person in a hazmat suit. Painted cast armour plates use `Suit_Base` (primary) / `Suit_Dark` (secondary) and stay runtime-tintable; the chassis is exposed mechanical gearing (`M_Gunmetal`, `M_Gunmetal_Light`, `M_Steel`, `M_Steel_Dark`, `M_Steel_Light`, `M_Bare`) with servo hip/knee/ankle/shoulder/elbow/wrist joints, ribbed `M_Rubber` bellows, hydraulic pistons/hoses and steel gripper hands. Stencils `R-07`, hazard stripes, khaki webbing/tape, rust, moss and lichen carry the derelict-bunker wear. The head is an armoured camera housing with dark glass and four optic variants (round CRT lens / twin lenses / sensor slit + roof halo ring / heavy-brow cluster + scar). The `operator_backpack` is a prominent old field-recorder / radio transmitter pack (reel-to-reel tape bay, analog signal meter, data-cartridge slot, louvres, hazard band, `R-07` + arrow stencil, twin whip/stub antennas, side canisters, webbing straps, cable loom). The chest lamp is now a **recessed circular caged headlamp seated flush in a cast ring on the breastplate** (no protruding barrel). `fp_hand_r/l` are matching articulated steel robot grippers with painted armour forearm shells and ribbed flex bellows. New preview `preview_operator_back.png` + refreshed `preview_characters.png`, `preview_fp_view.png`, `preview_hub.png`, `preview_hero_rooms.png`.

11. **Operator robot chassis variants (latest):** two body kits share the recon robot family and the same 13 part node names, chest lamp pivot/lens coordinates and tint/visor material names: `operator_body_bulwark.glb` (Bulwark Mk II - heavy siege/recon frame: broader layered chest/gorget, big layered shoulder pauldrons, reinforced forearm/shin/thigh slabs, heavy tread boots, larger boxier armoured sensor head with all 4 optics, bigger reinforced recorder pack with scaled twin reels, guard rails/bars, aux canister, 2nd whip antenna, heavy webbing straps) and `operator_body_searcher.glb` (Searcher Mk III - lean long-range scout: narrower torso/pelvis/limbs, slimmer armour with exposed joint cables/fins/sensors, taller slimmer sensor head with roof mast + rangefinder, lightweight single-reel recorder pack with extra sensor canister and long whip antenna). `ArtLibrary` gained `OPERATOR_BODY_VARIANTS`, `operator_model_id(chassis)`, `operator_model(chassis)` and a String-chassis form of `configure_operator(...)`; `model_ids()` is now 44. New turnaround sheet `preview_chassis_variants.png` (front + back pairs of all three).

12. **Original sound pack (Milestone 6.5 Phase B, extended with The Gloam + metal-clack footsteps):** **133 original WAVs** (16 kHz mono 16-bit PCM, 5899 KB total, 189 s audio, peak -6.0..-2.3 dBFS, no clipping) in `assets/audio/`, all synthesized with the Python standard library only (`tools/art/audio_dsp.py`, `audio_boot.py`, `audio_sfx.py`, `audio_ambience.py`, orchestrated by `tools/art/build_audio.py`; no samples/downloads). The 10 original boot ids are unchanged (`boot_relay_click`, `boot_psu_hum`*, `boot_fan_spinup`, `boot_drive_seek`, `boot_tape_rewind`, `boot_post_beep`, `boot_crt_degauss`, `boot_static_bed`*, `boot_uplink_chirp`, `boot_servo_stand`); added footsteps (20: walk/metal/sprint/crouch/water x4 - hard metal-clack robot boots: metal sole striking concrete/steel, steel-plate ring on metal deck, wet puddle steps; no booms, peaks -4.4..-5.8 dBFS; see 14.6), player/robot, items/lamp/use, walkie/radio, world/interactables/traps, monsters (Mimic 5, Tympanum Listener 9, Watcher 5, Lurker 6, The Gloam 6 - `gloam_wander_moan`, `gloam_stalk_whisper`, `gloam_attack`, `gloam_hurt`, `gloam_stun`, `gloam_death`), UI, dead-ventilation ambience beds (electrical/tonal/metal-tick only - the only fan in the pack is the boot-only `boot_fan_spinup`) and two tension/relief music loops. **15 loop-safe ids** (`*_loop` + `boot_psu_hum`, `boot_static_bed`, `ghost_whisper_bed`) are crossfaded click-free loops. `ArtAudio` (`scripts/art/audio_library.gd`) exposes the full registry (`SOUND_IDS`, `LOOP_SAFE_IDS`, `category`, `bus_for`, `default_volume_db`, `stream`, `play_one_shot`, `play_loop`, `play_spatial`, `variation_id`, `random_variation`) and routes every sound onto the project buses (`UI`, `Music`, `Ambience`, `Radio`, `SFX` -> `Master`). See §8.5 and §9.3.

13. **Expansion M1 art pass:** (a) **handheld flashlight item art removed** - `assets/models/item_flashlight.glb` (+ its source builder) was deleted, leaving **8 active pickups** (`item_walkie_talkie`, `item_battery_pack`, `item_power_cell`, `item_keycard`, `item_stun_baton`, `item_motion_sensor`, `item_research_data`, `item_scrap`); `preview_items.png` and `preview_fp_view.png` were re-rendered (the FP preview torch is now primitive geometry) and `ArtLibrary.item_model("flashlight")` returns `null`. (b) **Chest-lamp volumetric cone FX helper**: `scripts/art/fx_library.gd` (`class_name ArtFx`) + `scripts/art/shaders/chest_lamp_cone.gdshader` build a quiet, dusty additive beam cone along local -Z for the chest lamp (`make_lamp_cone`, `set_lamp_cone_enabled`, `update_lamp_cone`, `is_lamp_cone`; see §8.6). New preview `preview_chest_lamp_cone.png`.

14. **Expansion M1 enemy redesign (sighted Watcher + The Tympanum blind Listener):** the old eyed / ear-fan Listener geometry was reused as the sighted stalker **`enemy_watcher.glb`** (The Watcher): leaner, more upright forward-stalking pose, reduced ribbed sensory crests, long hooked claws and prominent glowing amber eyes (`E_Gaze_Amber`) with teal auxiliary eyes (`E_Cyan`) and `Eye_Dark` pupils in the new `Watcher_Eyes` node; nodes `Watcher_Body`, `Watcher_Claws`, `Watcher_Eyes`. The blind Listener was then rebuilt as the completely original non-humanoid **Tympanum** (`tools/art/assets_listener.py`; see item 16), replacing the first eyeless humanoid redesign that still read as 'the Watcher without eyes'. `ArtLibrary.model_ids()` is now 45.

15. **Hub centrepiece: ceiling-high round old-military mainframe (`hub_round_computer.glb`, latest):** the hub's sci-fi central pedestal / glowing rings are replaced by a 5.0 m tall circular 1970s–80s mainframe/server installation (`tools/art/assets_hub_round.py`, model 45, 31,476 tris, 1.37 MB, bounds 6.09 × 5.00 × 6.09 m incl. floor cable loops, origin at floor centre). The circular riveted gunmetal/olive-drab console ring (outer r 2.60 m, inner r 1.25 m, desk top z 1.08 m) carries four outward-facing CRT operator terminals at 45°/135°/225°/315° (`Terminal_A..D`, pivots at r 2.02 m) with `Screen` phosphor CRT, chunky keys, toggles, knobs, gauges, tiny dim lamps, card slot, bakelite handset + coiled cord, plus bolted fascia bays (louvers, hazard stripes, stencils). The central mainframe rises from the ring through the lower drum (`Core_Column`, `Core_TapeBay` reel-to-reel drive cabinets + vacuum-tube/relay/breaker racks) into a stacked **server spire** (`Core_Spire`, 3 cabinet tiers × 4 faces): reel-to-reel tape stacks (8 more visible round reels) on the 45°/225° faces, and patch-bay jack fields with patch cables, vented server doors with LED rows, `MAINFRAME` / `CMD-07` nameplates, card readers and breaker rows on the 135°/315° faces. Corner ladder cable trays, a hazard-banded header platform and `CeilingJunction` (mounting box + flange, top at z = 5.00 m) mount it into the 5.0 m hub ceiling. Thick rubber/copper cable bundles drop from the ceiling junction down the trays, drape over the desk ring past the terminals, run down the outer fascia to floor junction boxes and pool into floor loops (max radius ~3.05 m). Dim emissives only: `Screen`, `E_Amber`, `E_Green`, `E_Red`, `E_Teal`, `E_Warm` (no `E_Cyan`, no neon). New tall 3/4 preview `preview_hub_round_computer.png`.

16. **The Tympanum - original blind Listener redesign (latest enemy art, supersedes the first eyeless humanoid Listener):** `enemy_listener.glb` is rebuilt from a brand-new generator `tools/art/assets_listener.py` (new `listener` build module): a forward-hunched, eyeless, animal/alien acoustic stalker with a giant **blooming tympanic ear-drum dish** of 6 overlapping cupped auricle petals (`Membrane`, ribbed with `Flesh_Pale` cartilage spines, 4 `Bone`/`Flesh_Pale` lateral ribs, `Vein_Green` threads, hooked `Bone` thorns and fine ciliary bristles) flaring around a dark **sinkhole acoustic aperture** (`Maw` funnel + 3 concentric `Bone`/`Flesh_Pale` acoustic ridges + 2 deep `E_Bio_Green` glow rings) with a pair of asymmetrical splayed **tuning-fork antennae/barbels** (tall thin prongs, left fork wider/taller, right barbel shorter) on the crown. Narrow forward-leaning keeled `Chitin_Dark` carapace shells + 5 dorsal keel fins over wet pale blue-grey `Hide_Blue` hide with `Vein_Green` veins and `Chitin_Pale` scutes; flexible segmented neck (3 chitin collars + tendons); exposed **throat sonar sac** under the dish (`Flesh_Shadow`/`Flesh_Pale` outer sac + 3 folds, glowing `E_Bio_Green` gland + 2 bladders + veins in `Listener_SonarGlow`); crouched reverse-jointed digitigrade hind legs (sinewy `Hide_Blue` thighs with `Flesh_Sinew`/`Flesh_Pale` tendons, chitin thigh/knee/hock armour + bone spurs, thin reverse shins, `Hide_Blue` metatarsus, three-toed `Claw` talons planted wide + rear dewclaws, mud-caked feet, rusted shackle on the left hock); whip tail with 5 chitin bands, `Vein_Green` top vein, bony club + 2 rattle pods and 3 long bone resonant spines + 3 small dorsal chitin spines; two pairs of folded **mantis/sound-sensing forelimbs** in `Listener_Claws` (upper pair large: chitin-sheathed femurs with barbs, folded tibias with rows of `Bone` barbs, `Claw` raptorial blade claws with hooks, thin `Bone` tuning-probe filaments; lower pair smaller, tucked under); moss/lichen clumps, dry mud and grime. Zero eyes, sockets, `Eye_*`/`Gaze` materials; no humanoid ribcage/arms/shoulders. **Assets:** 14,864 tris, 300 KB (307,492 B), bounds **1.28 × 2.03 × 1.79 m** (1.93 m at the ear dish, 2.03 m incl. tuning-fork tips), origin at feet centre on the floor, faces Godot −Z. **Articulated nodes / world pivots (Godot; Milestone 6.5 Phase A, 17 nodes):** root `Listener_Body` (0, 0, 0) = hunched torso, pelvis, neck, carapace, throat sac outer; its children: `Listener_Tail` (tail base (0, 0.86, 0.15)), `Listener_Hind_L/R` (hip pivots (∓0.150, 0.845, 0.090)) → `Listener_Shin_L/R` (knee pivots (∓0.325, 0.500, −0.175); knee cap/spur, shin, hock, metatarsus, three-toed talons), and `Listener_Claws` (group node at (0, 0, 0), no mesh) → `Listener_Forelimb_UL/UR` (shoulder pivots (∓0.160, 1.115, −0.150)) and `Listener_Forelimb_LL/LR` (shoulder pivots (∓0.135, 0.985, −0.095)), each with child `Listener_Forearm_UL/UR/LL/LR` (elbow pivots (∓0.455, 1.225, −0.320) upper, (∓0.355, 0.960, −0.250) lower; elbow/spur, tibia + barbs, wrist, blade claw + hooks, tuning probe). Root siblings `Listener_Ears` (0.0, 1.24, −0.44) and `Listener_SonarGlow` (0.0, 1.24, −0.44) share the dish/neck hub pivot; `Listener_SonarGlow` is `E_Bio_Green` only. `Membrane` (0.25) and `Vein_Green` (0.35) stay dimmer than the sonar glow (1.25). No eyes, sockets, `Eye_*` or `Gaze` materials, no humanoid ribcage/arms/shoulders. `tests/test_art.gd` asserts nodes/pivots, the articulated hierarchy (17 nodes: 4 hind-leg parts, 4 forelimbs + 4 forearms, tail, dish, sonar glow, Claws group), material set, zero eye nodes/materials, compact size/tris and non-humanoid layout (ear dish tops the model, forelimbs in Claws, tail/legs under Body).

17. **The Gloam - original darkness stalker (`enemy_gloam.glb`, latest roster expansion):** new from-scratch generator `tools/art/assets_gloam.py` (new `gloam` build module; model 46): a tall, gaunt, hunched near-black stalker - **15,610 tris, 322 KB** (329,504 B), 1.13 x 2.19 x 0.96 m, origin at feet centre, faces -Z, **14 articulated nodes** (`Gloam_Body` root -> `Gloam_Head` -> `Gloam_Eyes`, `Gloam_Rags`, `Gloam_Leg_L/R` -> `Gloam_Shin_L/R`, `Gloam_Arm_L/R` -> `Gloam_Forearm_L/R` -> `Gloam_Claw_L/R`). Its own near-black palette (`Gloam_Hide`, `Gloam_Rag`, `Gloam_Ash`, `Gloam_Bone`, `Gloam_Claw`, `Gloam_Rust`, `Gloam_Moss` - every imported Godot albedo value < 0.12, hides roughness 0.96-0.99) makes it dissolve into unlit corridors; the only emissive material is `E_Gloam` (7 small pale cold eyes in the E_Gloam-only `Gloam_Eyes` node, pale grey albedo, cold pale cyan-white emission at **0.15** base energy exported via `KHR_materials_emissive_strength`) which the game raises to ~2.8 when the chest lamp reveals it. New previews: `preview_gloam.png` (1440 x 810 hero under the warm chest-lamp beam, eyes raised to 2.8) and the 4-monster `preview_enemies.png` line-up (Tympanum, Mimic tell prop, Watcher, Gloam, Lurker). Six new Gloam one-shots extended the pack to 129 WAVs - now **133 WAVs / 15 loop-safe** after the footstep rework + 4 `footstep_water_*` puddle steps (see 14.6).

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
| `glow_bio_green` / `E_Bio_Green`, `Specimen` | 0.40, 0.82, 0.36 | 1.25 / 0.9 | Listener throat/ear sonar organs, Watcher body cores, tank residue, specimen |
| `glow_bio_violet` / `Eye_Violet` | 0.58, 0.28, 0.78 | 1.75 | Lurker eye cluster, Mimic tell iris |
| `glow_gaze_amber` / `E_Gaze_Amber` | 1.0, 0.58, 0.16 | 2.6 | Watcher primary glowing eyes (with `Eye_Dark` slit pupils; brightest organic emissive) |

Rule: emissive geometry is **small and isolated**. A screen or lamp is a few centimetres of glow on a lot of dark metal. In Godot keep emission energies at these values; do not multiply them for "pop".

### 2.3 Creatures

`FLESH_PALE` (0.37, 0.38, 0.34 — cold pale grey-green), `FLESH_SHADOW` (0.12, 0.14, 0.13), `SINEW` (0.26, 0.105, 0.09), `MEMBRANE` (0.20, 0.26, 0.21, alpha 0.82, faint glow), `BONE` (0.47, 0.42, 0.32), `CHITIN_PALE` (0.33, 0.32, 0.26), `CHITIN_DARK` (0.04, 0.05, 0.05), `CLAW` (0.055, 0.05, 0.045), `MAW`, `EYE_DARK` (0.012, 0.014, 0.013 - Watcher pupils), `E_GAZE_AMBER` (1.0, 0.58, 0.16 @ 2.6 - Watcher primary eye glow), `E_CYAN` (Watcher smaller auxiliary eyes, shared teal glow). `HIDE_BLUE` (0.24, 0.31, 0.35 - wet blue-grey Tympanum hide), `VEIN_GREEN` (0.05, 0.11, 0.07, dim 0.35 emission - green-black veins). **The Gloam** (all deliberately near-black: Blender linear values chosen so the imported Godot display albedo stays < 0.12): `Gloam_Hide` linear (0.0085, 0.0102, 0.0116) -> imported #171a1c, roughness 0.96; `Gloam_Rag` (0.0048, 0.0058, 0.0066) -> #0f1113, 0.98; `Gloam_Ash` (0.0110, 0.0115, 0.0118) -> #1b1c1c, 0.99; `Gloam_Bone` (0.0070, 0.0096, 0.0126) -> #14191d slate, metallic 0.10, 0.62; `Gloam_Claw` (0.0042, 0.0052, 0.0062) -> #0d1012, metallic 0.18, 0.40; `Gloam_Rust` (0.0115, 0.0058, 0.0034) -> #1c110b; `Gloam_Moss` (0.0046, 0.0098, 0.0044) -> #0f190e; `E_Gloam` pale grey albedo (0.40, 0.43, 0.41) -> #aaafac with cold pale cyan-white emission (0.80, 0.90, 0.82) -> #e7f3ea at 0.15 base energy. None of the Gloam materials except `E_Gloam` is emissive.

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

## 6. Asset Inventory (46 GLB models, `assets/models/`; audio pack in `assets/audio/`, see §9.3)

All are self-contained `.glb` files; dimensions are Godot X × Y × Z in metres (bounds include moss/puddle/cable overhang); tri counts are from `tools/art/asset_manifest.json` (the manifest is regenerated by `tools/art/build_all.py` and is the canonical machine-readable inventory).

| id | bounds X × Y × Z (m) | tris | size | node(s) |
|---|---|---|---|---|
| `operator_body` | 1.04 × 2.02 × 0.74 | 21896 | 829 KB | 13 legacy root nodes (operator_leg_l/r, operator_arm_l/r, operator_torso, operator_pelvis, operator_helmet, operator_backpack, operator_visor_standard/_split/_halo/_veteran, operator_chest_lamp) + 4 child bones (operator_shin_l/r under legs, operator_forearm_l/r under arms) |
| `operator_body_bulwark` | 1.33 × 2.08 × 0.83 | 24792 | 967 KB | same 13 legacy nodes + 4 child bones (operator_shin_l/r, operator_forearm_l/r) as operator_body (Bulwark Mk II heavy frame) |
| `operator_body_searcher` | 0.90 × 2.14 × 0.67 | 22732 | 865 KB | same 13 legacy nodes + 4 child bones (operator_shin_l/r, operator_forearm_l/r) as operator_body (Searcher Mk III scout frame) |
| `enemy_listener` | 1.28 × 2.03 × 1.79 | 14864 | 309 KB | Listener_Body -> Listener_Tail, Listener_Hind_L -> Listener_Shin_L, Listener_Hind_R -> Listener_Shin_R, Listener_Claws (group) -> Listener_Forelimb_UL/UR/LL/LR -> Listener_Forearm_UL/UR/LL/LR; root: Listener_Ears, Listener_SonarGlow (The Tympanum, eyeless non-humanoid) |
| `enemy_watcher` | 0.92 × 2.00 × 0.94 | 18128 | 367 KB | Watcher_Body -> Watcher_Head -> Watcher_Eyes, Watcher_Ear_L/R; Watcher_Leg_L/R -> Watcher_Shin_L/R; Watcher_Claws (group) -> Watcher_Arm_L/R -> Watcher_Forearm_L/R -> Watcher_Claw_L/R |
| `enemy_lurker` | 1.35 × 1.17 × 1.89 | 9760 | 205 KB | Lurker_Body -> Lurker_Leg_FL/FR/RL/RR -> Lurker_Shin_FL/FR/RL/RR, Lurker_Mandible_L/R, Lurker_Pedipalp_L/R; root: Lurker_EyeCluster |
| `enemy_gloam` | 1.13 × 2.19 × 0.96 | 15610 | 322 KB | Gloam_Body -> Gloam_Head -> Gloam_Eyes, Gloam_Rags, Gloam_Leg_L/R -> Gloam_Shin_L/R, Gloam_Arm_L/R -> Gloam_Forearm_L/R -> Gloam_Claw_L/R (The Gloam, original darkness stalker) |
| `mimic_tell_eye` | 0.51 × 0.36 × 0.16 | 1708 | 62 KB | MimicTell_Visor, MimicTell_Eye |
| `terminal_hub` | 1.25 × 1.76 × 0.84 | 13450 | 541 KB | Terminal_Hub |
| `terminal_vending` | 1.10 × 1.99 × 0.98 | 7860 | 376 KB | Terminal_Vending |
| `console_coop` | 1.16 × 1.48 × 0.87 | 11160 | 406 KB | Console_Coop |
| `supply_cache` | 1.11 × 0.82 × 0.91 | 5884 | 284 KB | Cache_Body, Cache_Lid |
| `elevator_arch` | 3.35 × 2.87 × 0.98 | 6940 | 261 KB | Elevator_Arch -> Elevator_Ring, Elevator_Beacon_L/R |
| `blast_door` | 3.02 × 2.82 × 0.46 | 4896 | 226 KB | Blast_Door -> BlastDoor_Bolt_L/R |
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
| `vent_grate` | 0.74 × 0.10 × 0.82 | 1076 | 54 KB | Vent_Grate -> Vent_Louvers (group) -> Vent_Louver_0..8 |
| `tripwire_emitter` | 0.49 × 1.30 × 0.53 | 2796 | 99 KB | Tripwire_Emitter -> Emitter_Rotor -> Emitter_Lens |
| `hub_signal_dish` | 1.96 × 2.45 × 1.77 | 7926 | 237 KB | Hub_Signal_Dish -> Dish_Rotor |
| `hub_generator` | 2.08 × 1.66 × 1.25 | 9576 | 317 KB | Hub_Generator -> Generator_Flywheel_L/R |
| `hub_console_bank` | 2.61 × 1.62 × 1.10 | 21748 | 775 KB | Hub_Console_Bank |
| `hub_round_computer` | 6.09 × 5.00 × 6.09 | 31476 | 1385 KB | 10 legacy nodes (Ring_Desk, Terminal_A..D, Core_Column, Core_TapeBay, Core_Spire, CeilingJunction, CableTrunk) + 12 reels TapeReel_0..11 (0..3 under Core_TapeBay, 4..11 under Core_Spire) |
| `hero_reactor_turbine` | 5.29 × 5.36 × 5.74 | 13664 | 385 KB | Hero_Reactor_Turbine |
| `hero_culture_tank_broken` | 3.73 × 4.97 × 4.75 | 10788 | 286 KB | Hero_Culture_Tank_Broken |
| `fp_hand_r` | 0.25 × 0.38 × 0.57 | 5064 | 154 KB | FP_HandR, FP_Cuff, FP_Sleeve |
| `fp_hand_l` | 0.26 × 0.39 × 0.58 | 5064 | 154 KB | FP_HandL, FP_Cuff, FP_Sleeve |
| `item_walkie_talkie` | 0.12 × 0.36 × 0.09 | 952 | 50 KB | Walkie_Talkie |
| `item_battery_pack` | 0.18 × 0.23 × 0.11 | 892 | 45 KB | Battery_Pack |
| `item_power_cell` | 0.17 × 0.43 × 0.19 | 1520 | 53 KB | Power_Cell |
| `item_keycard` | 0.22 × 0.03 × 0.11 | 752 | 38 KB | Keycard |
| `item_stun_baton` | 0.12 × 0.12 × 0.54 | 1924 | 55 KB | Stun_Baton |
| `item_motion_sensor` | 0.19 × 0.30 × 0.10 | 1244 | 52 KB | Motion_Sensor |
| `item_research_data` | 0.17 × 0.31 × 0.17 | 972 | 48 KB | Research_Data |
| `item_scrap` | 0.29 × 0.25 × 0.22 | 1656 | 56 KB | Scrap |

### 6.1 Character / enemy part details

**`operator_body`** — old autonomous recon robot (1970s-80s military hardware), 1.90 m to housing crown, 2.02 m incl. whip antenna; root origin between the feet; faces Godot −Z; bounds 1.04 × 2.02 × 0.74 m, 21,896 tris, 829 KB. 13 legacy root nodes (names/pivots unchanged) + 4 articulated child bones (`operator_shin_l/r` under `operator_leg_l/r`, `operator_forearm_l/r` under `operator_arm_l/r`) = 17 nodes:

| Node | Pivot (Godot, at rest) | Notes |
|---|---|---|
| `operator_torso` | (0, 1.06, 0) | ribbed rubber waist bellows + side pistons, cast `M_Gunmetal` frame, painted `Suit_Base` breastplate with `Suit_Dark` side plates/lames, bolted seams, `R-07` + hazard + arrow stencils, status LEDs (`E_Cyan`/`E_Amber`), lamp socket recess, shoulder sockets/yokes, back plate/mounts |
| `operator_pelvis` | (0, 0.95, 0) | cast gearbox block, `Suit_Base` front plate + `Suit_Dark` rear/lower plates, hip axle + rubber sockets, side power/coolant canister with hose, khaki webbing strap + small pouch |
| `operator_leg_l` / `operator_leg_r` | (∓0.115, 0.93, 0) | **hip pivot; legacy name = thigh segment** (direct root child): servo hip joint + bolts, dark inner truss, ribbed bellows, painted `Suit_Base` thigh armour + `Suit_Dark` side plate, hazard stripe/rim, thigh bolts/marks/tape/chip. Child bone **`operator_shin_l` / `operator_shin_r`** (knee pivot (∓0.115, 0.500, ∓0.012) Godot): knee servo + bolts, armoured knee cap/plate/stripe, dark shin frame, ribbed bellows, painted `Suit_Base` greave + `Suit_Dark` side plate, twin hydraulic calf pistons + hose, ankle servo, treaded steel/rubber boots (sole, lugs, toe plate, heel, instep, hazard strap, rust plate), mud/moss/rust streaks |
| `operator_arm_l` / `operator_arm_r` | (∓0.315, 1.505, 0) | **shoulder pivot; legacy name = upper-arm segment** (direct root child): servo shoulder/elbow joints + bolts, painted `Suit_Base` pauldron + `Suit_Dark` side, rim/stripe/marks, armoured upper arm + piston, elbow pad/plate/chip, pauldron moss/scuffs. Child bone **`operator_forearm_l` / `operator_forearm_r`** (elbow pivot (∓0.393, 1.218, 0) Godot): gauntlet forearm frame/armour/side/rim/band, forearm piston + hose, wrist bellows/cuff, steel gripper palm/fingers/thumb with rubber pads, gauntlet rust; left forearm carries an old `E_Cyan` wrist instrument |
| `operator_helmet` | (0, 1.60, 0) | neck pivot; armoured camera housing (`Suit_Base` shell + `Suit_Dark` top/side plates), dark `M_DarkGlass` face panel, riveted brow/jaw/side rails, side sensor pods with vents + tiny `E_Cyan`/`E_Amber` LEDs, rear housing/vents, cable glands + hoses, `R-07` brow stencil, lichen/moss |
| `operator_backpack` | (0, 1.33, 0.15) | **old military field-recorder / radio transmitter pack** (MUST stay prominent): gunmetal/olive case + tinted `Suit_Base` side shells, rear `M_Olive_Drab` recorder panel with recessed reel-to-reel tape bay (2 reels + heads), analog signal meter (`M_Sheet` face + `M_RedPaint` needle), data-cartridge slot + `M_Amber` eject, vents, `E_Cyan`/`E_Amber` lamps, hazard band + `R-07`/arrow stencils, twin antennas (`E_Amber` tips, `RecorderAntenna` to ~2.02 m), side canisters, `M_Khaki` webbing shoulder straps + buckles, cable hoses, brackets, tape/rust/moss |
| `operator_visor_standard` / `_split` / `_halo` / `_veteran` | (0, 1.683, −0.152) | overlapping at the face socket; show exactly one. `standard` = single round CRT/camera lens (`VisorGlow`) in a bolted cast bezel; `split` = twin round lenses left `VisorGlow_A` (amber) / right `VisorGlow_B` (cyan); `halo` = wide `VisorGlow` sensor slit bar + sensor node + rugged gunmetal halo ring with `VisorGlow` inner band on a roof gimbal; `veteran` = heavy riveted brow with clustered optics (large main lens + 2 auxiliary lenses, `VisorGlow`) + diagonal `VisorGlow` scar |
| `operator_chest_lamp` | (0.0, 1.37, −0.19) | **recessed circular caged chest headlamp** seated flush in a cast ring (`LampReinforceRing`/`LampCollar`/`LampGasket`, 6 hex bolts) on the breastplate centre. Lens front centre local **`(0, 0, -0.035)`** → rest-pose root **`(0, 1.37, -0.225)`**, facing −Z. `LampLens` disc + `E_Warm` emitter dot + `LampLensRing` + `LampGuardRing` + cross guard bars/hub (front reaches rest z ≈ −0.238, i.e. ~4 cm proud of the chest plate at z ≈ −0.196 — no long barrel) + `E_Cyan` status LED + caged hazard tabs + rubber cable/strain relief down into the chest. `operator_shoulder_lamp` remains **removed** (legacy fallback lookup only). |

- **Robot materials / tint:** `Suit_Base` (primary painted armour plates) and `Suit_Dark` (secondary armour/recess plates) are tinted per instance via `ArtLibrary.tint_operator` / `configure_operator` (`Suit_Base = suit_color`, `Suit_Dark = suit_color.darkened(0.42)`). FP-body restyle keys all exist on the model: `Suit_Base`, `Suit_Dark`, `M_Steel_Light`, `M_Steel`, `M_Steel_Dark`, `M_Khaki`, `M_Amber`, `M_Teal_Paint`, `M_Bare`, `M_Rubber`. Other materials: `M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab`, `M_DarkGlass`, `M_Black`, `M_White`, `M_Sheet`, `M_RedPaint`, `M_Rust`, `M_Rust_Dark`, `M_Moss_Dark`, `M_Lichen`, `LampLens`, `E_Warm`, `E_Cyan`, `E_Amber`, `VisorGlow`, `VisorGlow_A`, `VisorGlow_B`. No organic cloth materials remain.
- **Visor glow:** `VisorGlow` (standard cyan-teal, halo warm, veteran red-orange), `VisorGlow_A` (split left/amber), `VisorGlow_B` (split right/teal). `ArtLibrary.set_operator_visor()` does visibility + glow colour.
- Mesh nodes are rigid parts organised as parent/child bones (no armature/skin): rotate `operator_leg_l/r` (hips) and `operator_arm_l/r` (shoulders) for swings, bend `operator_shin_l/r` (knees) and `operator_forearm_l/r` (elbows) for steps / claw reach / gripper use, pitch `operator_helmet`, lean `operator_torso`, or keep using the whole-`_body` crouch/lunge transforms. Child bones inherit the parent bone transform; `RigAnimator` (§8.7) provides the gait math.

#### Operator chassis variants (`operator_body_bulwark.glb`, `operator_body_searcher.glb`)

Same story family of old autonomous recon robots, same 13 legacy part node names (`operator_torso`, `operator_pelvis`, `operator_leg_l/r`, `operator_arm_l/r`, `operator_helmet`, `operator_backpack`, `operator_visor_standard/_split/_halo/_veteran`, `operator_chest_lamp`) - still direct root children with unchanged pivots - plus the same 4 articulated child bones (`operator_shin_l/r` under `operator_leg_l/r` at the knee pivots, `operator_forearm_l/r` under `operator_arm_l/r` at the elbow pivots; 17 nodes per GLB), same robot materials (`Suit_Base`, `Suit_Dark` tintable armour; `LampLens`, `E_Warm`, `E_Cyan`; `VisorGlow`, `VisorGlow_A`, `VisorGlow_B`; `M_Gunmetal`, `M_Gunmetal_Light`, `M_Steel`, `M_Steel_Light`, `M_Steel_Dark`, `M_Rubber`, `M_Amber`, `M_Khaki`, `M_Olive_Drab`, `M_DarkGlass`, `M_Sheet`, ...) and the **identical chest lamp node**: pivot `(0.0, 1.37, -0.19)` (Godot), lens front local `(0.0, 0.0, -0.035)`, rest `(0.0, 1.37, -0.225)`; same flush caged 4 cm chest assembly (`operator_chest_lamp` mesh unchanged from recon, 1028 tris).

| | `operator_body` (recon) | `operator_body_bulwark` (Bulwark Mk II) | `operator_body_searcher` (Searcher Mk III) |
|---|---|---|---|
| Role / silhouette | balanced recon frame; 1.04 × 2.02 × 0.74 m | heavy siege/recon frame; broad layered armor; **1.33 × 2.08 × 0.83 m** | lean long-range scout; narrow tall frame; **0.90 × 2.14 × 0.67 m** |
| Tris / size | 21,896 / 829 KB | 24,792 / 967 KB | 22,732 / 865 KB |
| Torso pivot | (0, 1.06, 0) | (0, 1.06, 0) | (0, 1.06, 0) |
| Pelvis pivot | (0, 0.95, 0) | (0, 0.95, 0) | (0, 0.95, 0) |
| Hip pivots | (±0.115, 0.93, 0) | **(±0.145, 0.93, 0)** | (±0.115, 0.93, 0) |
| Knee pivots (`operator_shin_l/r`) | (∓0.115, 0.500, −0.012) | (∓0.145, 0.500, −0.013) | (∓0.115, 0.500, −0.010) |
| Elbow pivots (`operator_forearm_l/r`) | (∓0.393, 1.218, 0) | (∓0.489, 1.218, 0) | (∓0.334, 1.218, 0) |
| Shoulder pivots | (±0.315, 1.505, 0) | **(±0.400, 1.505, 0)** | **(±0.270, 1.505, 0)** |
| Helmet pivot | (0, 1.60, 0) | (0, 1.60, 0) | (0, 1.60, 0) |
| Visor pivots (`_standard/_split/_halo/_veteran`, all four same) | (0, 1.683, −0.152) | **(0, 1.6896, −0.1672)** | **(0, 1.6905, −0.1444)** |
| Backpack pivot | (0, 1.33, 0.15) | (0, 1.33, 0.15) | (0, 1.33, 0.15) |
| Chest lamp pivot / lens local / lens rest | (0, 1.37, −0.19) / (0, 0, −0.035) / (0, 1.37, −0.225) | **identical** | **identical** |
| Body spec | recon armour proportions | torso x1.26/y1.03 + gorget/collar slabs; pelvis x1.22; legs x1.22/y1.12 shifted to ±0.145 + heavy sole/lugs/toe, shin/thigh slabs, knee blocks; arms x/y1.14 shifted to ±0.40 + layered 0.65 half-width pauldron shells w/ hazard stripe, forearm slabs; helmet/visors scale (1.14, 1.10, 1.08) + brow slab/cheek armour; pack scale (1.18, 1.12, 1.06) + side rails, rear frame bars, tape-bay guards, aux canister, 2nd whip antenna, strap pads/buckles | torso x0.78/z1.03 + collar braces/cables; pelvis x0.86; legs x0.84/y0.86 + shin fins/ankle sensors/inner cable; arms x/y0.82 at ±0.27 + slim caps, forearm scanner w/ lens + amber LED, wrist sensor, shoulder-elbow cable; helmet/visors scale (0.86, 0.95, 1.09) + roof sensor mast (`E_Cyan` tip, top ~2.09 m) + rangefinder + side fins; custom lightweight single-reel recorder pack (one big tape reel, signal meter, cartridge slot, vents, hazard band, `R-07`/arrow, khaki straps, brackets) + extra sensor canister (amber band + glass cap) + long whip antenna (tip ~2.14 m) |
| Backpack | twin-reel recorder pack | bigger reinforced twin-reel recorder pack (scaled 1.18/1.12/1.06 + heavy guards, aux canister, 2 antennas) | lightweight single-reel recorder pack + sensor canister + long antenna |
| Optic styles | all 4 | all 4 (same meshes scaled + re-pivoted) | all 4 (same meshes scaled + re-pivoted) |

- Every variant exposes `Suit_Base` / `Suit_Dark` painted armour (tint with `ArtLibrary.tint_operator`), a `M_Olive_Drab` + `M_Sheet` + `M_Amber` + `M_Khaki` recorder pack, and all chest-lamp / visor materials. `configure_operator`, `tint_operator`, `set_operator_visor`, `chest_lamp_node`, `chest_lamp_lens_local` and `attach_chest_flashlight` work on any variant (parts are found by name).

**`enemy_listener`** - **The Tympanum** (Expansion M1 final, original non-humanoid design; `tools/art/assets_listener.py`): 1.93 m at the ear dish (2.03 m with tuning-fork tips), 1.28 × 2.03 × 1.79 m, 14,864 tris, 309 KB, 17 articulated nodes. A forward-hunched, eyeless, animal/alien acoustic stalker. **Ear-dish head (no face):** six overlapping cupped auricle petals (`Membrane`, ribbed with `Flesh_Pale` cartilage spines, 4 `Bone`/`Flesh_Pale` lateral ribs each, `Vein_Green` threads, small hooked `Bone` thorns and fine ciliary sound bristles along the rims; alternating petals layered for a fuller bloom) flare around a dark **sinkhole acoustic aperture** (deep `Maw` funnel + 3 concentric `Bone`/`Flesh_Pale` acoustic ridges + base collar + 2 `E_Bio_Green` glow rings) on a crown of `Chitin_Dark` sockets carrying a pair of asymmetrical splayed **tuning-fork antennae/barbels** (left two-tine fork, right shorter barbel + secondary tine; tall thin `Bone`/`Flesh_Pale` prongs). **Body:** narrow forward-leaning keeled carapace - 5 overlapping `Chitin_Dark` shells with `Chitin_Pale` scutes, 5 dorsal keel fins, wet blue-grey `Hide_Blue` torso/belly, `Vein_Green` flank veins, segmented neck with 3 chitin collars, pelvis with chitin plate. **Sonar organ:** exposed throat sac under the dish (`Flesh_Shadow` outer sac + `Flesh_Pale` rim + 3 `Flesh_Pale`/`Membrane` folds; glowing `E_Bio_Green` gland + 2 side bladders + 5 resonant veins in `Listener_SonarGlow`). **Hind legs (crouched, digitigrade, reverse-jointed):** sinewy `Hide_Blue` thighs with `Flesh_Sinew`/`Flesh_Pale` tendons + `Vein_Green` veins, chitin thigh scutes/plates, knee caps + `Bone` knee spurs, thin reverse shins with chitin ridge + hock spurs, `Hide_Blue` metatarsus, `Claw` rear dewclaw, three splayed toes with chitin knuckles and long hooked `Claw` talons; mud-caked feet and a rusted `M_Rust` shackle with broken link on the left hock. **Tail:** whip tail (8-point arc, ~0.85 m) with 5 `Chitin_Dark` bands, `Vein_Green` top vein, bony `Bone` club + 2 `Chitin_Pale` rattle pods and 3 long resonant `Bone` spines + 3 small dorsal chitin spines. **Forelimbs (`Listener_Claws`):** two pairs of folded mantis/sound-sensing limbs - upper pair larger (chitin-sheathed femurs with `Bone` barbs, folded tibias with rows of `Bone` barbs, `Claw` raptorial blade claws with inner hooks, thin `Bone` tuning-probe filaments from the wrists) and lower pair ~0.72× tucked under. Moss/lichen on carapace and tail, `Membrane` flank tatters. **Articulated nodes / world pivots (Godot; Milestone 6.5 Phase A, 17 nodes):** root `Listener_Body` (0, 0, 0) = hunched torso, pelvis, neck, carapace, throat sac outer; its children: `Listener_Tail` (tail base (0, 0.86, 0.15)), `Listener_Hind_L/R` (hip pivots (∓0.150, 0.845, 0.090)) → `Listener_Shin_L/R` (knee pivots (∓0.325, 0.500, −0.175); knee cap/spur, shin, hock, metatarsus, three-toed talons), and `Listener_Claws` (group node at (0, 0, 0), no mesh) → `Listener_Forelimb_UL/UR` (shoulder pivots (∓0.160, 1.115, −0.150)) and `Listener_Forelimb_LL/LR` (shoulder pivots (∓0.135, 0.985, −0.095)), each with child `Listener_Forearm_UL/UR/LL/LR` (elbow pivots (∓0.455, 1.225, −0.320) upper, (∓0.355, 0.960, −0.250) lower; elbow/spur, tibia + barbs, wrist, blade claw + hooks, tuning probe). Root siblings `Listener_Ears` (0.0, 1.24, −0.44) and `Listener_SonarGlow` (0.0, 1.24, −0.44) share the dish/neck hub pivot; `Listener_SonarGlow` is `E_Bio_Green` only. `Membrane` (0.25) and `Vein_Green` (0.35) stay dimmer than the sonar glow (1.25). No eyes, sockets, `Eye_*` or `Gaze` materials, no humanoid ribcage/arms/shoulders. `tests/test_art.gd` asserts nodes/pivots, the articulated hierarchy (17 nodes: 4 hind-leg parts, 4 forelimbs + 4 forearms, tail, dish, sonar glow, Claws group), material set, zero eye nodes/materials, compact size/tris and non-humanoid layout (ear dish tops the model, forelimbs in Claws, tail/legs under Body).

**`enemy_watcher`** — 2.00 m, 0.92 × 2.00 × 0.94 m, 18,128 tris, 367 KB, 16 articulated nodes: **The Watcher**, a sighted stalker built in Expansion M1 by reusing the old eyed / ear-fan Listener geometry (`tools/art/assets_watcher.py`, same helpers as the original; old source path preserved in git history instead of lost). Leaner (x0.94) and slightly more upright forward-stalking pose; ribbed ear-fans reduced ~13 % and repurposed as sensory crests; long hooked dark claws; pale worn flesh, exposed ribs around preserved `E_Bio_Green` inner cores, harness/rust/moss. Identity: **prominent glowing eyes** — two large amber `E_Gaze_Amber` globes (emission 2.6) seated in dark `Flesh_Shadow` orbital rims, vertical `Eye_Dark` slit pupils and bright `E_Gaze_Amber` glints, plus a smaller teal `E_Cyan` auxiliary eye at each outer corner (dark `Eye_Dark` pupil). **Articulated nodes / world pivots (Godot; Milestone 6.5 Phase A, 16 nodes):** root `Watcher_Body` (0, 0, 0) = pelvis, spine, ribcage, chest core, harness, cables; children: `Watcher_Head` (neck pivot (0, 1.550, −0.192); neck, skull, brow, mouth, ear cups) → `Watcher_Eyes` (unchanged face pivot (0, 1.757, −0.509); materials `E_Gaze_Amber`, `E_Cyan`, `Eye_Dark`, `Flesh_Shadow`), `Watcher_Ear_L/R` (fan crests, pivots (∓0.111, 1.735, −0.284); ribs, membrane, E_Bio_Green core/veins, moss); legacy name `Watcher_Claws` is a group node at the origin (0, 0, 0, no mesh) holding `Watcher_Arm_L/R` (shoulder pivots (∓0.240, 1.500, −0.140)) → `Watcher_Forearm_L/R` (elbow pivots (∓0.343, 1.155, −0.204)) → `Watcher_Claw_L/R` (wrist/palm pivots (∓0.322, 0.655, −0.609); 4 hooked finger claws + thumb claw); `Watcher_Leg_L/R` (hip pivots (∓0.127, 0.990, 0.019)) → `Watcher_Shin_L/R` (knee pivots (∓0.174, 0.620, −0.232); knee cap/spike, shin, ankle, foot, three-toed talons). Preserves `Flesh_Pale`, `Bone`, `Membrane`, `Chitin_Dark`, `Claw`, `Maw`, `M_Steel*`, `M_Rust*`, etc. `tests/test_art.gd` checks the legacy nodes plus the full articulated hierarchy/pivots, material set, eye-cluster materials, amber emission > 2.0 and that no `Listener_*` nodes remain.

**`enemy_lurker`** — ~1.17 m at abdomen spike tips (1.0 m body), 1.89 m long; low spindly pale chitin crawler: 4 long many-jointed legs with high knees (femur/tibia/tarsus + knee spurs), 2 forward pedipalp arms, peaked carapace plates, folded abdomen arch with dorsal spikes and telson, wedge mask head with mandibles/needle teeth, cluster of 9 glowing violet eyes + maw glow, moss/lichen on carapace and head, rusted cable dangling from flank. **Articulated nodes / world pivots (Godot; Milestone 6.5 Phase A, 14 nodes):** root `Lurker_Body` (0, 0, 0) = thorax, carapace, folded abdomen, telson, head, maw, eye sockets; children: 4 hip-pivoted leg nodes `Lurker_Leg_FL/FR/RL/RR` (hip pivots (∓0.135, 0.585, −0.235) front / (∓0.135, 0.585, +0.200) rear; coxa, femur, ridge), each with child `Lurker_Shin_FL/FR/RL/RR` (knee pivots (∓0.360, 0.885, −0.300) front, (∓0.374, 0.900, +0.440) rear; knee, knee spur, tibia, ankle, tarsus claw); `Lurker_Mandible_L/R` (pivots (∓0.115, 0.475, −0.575); upper/lower pincers + spur); `Lurker_Pedipalp_L/R` (pivots (∓0.135, 0.485, −0.415); pedipalp base/elbow/claw/spur). Root sibling `Lurker_EyeCluster` (pivot (0, 0.605, −0.675); materials `Eye_Violet`, dim). 4 walking legs total (front + rear pairs); ambush/skittish silhouette.

**`enemy_gloam`** - **The Gloam** (Milestone 6.5 roster expansion, original from-scratch monster; `tools/art/assets_gloam.py`, module `gloam`): a tall, gaunt, hunched darkness stalker - 2.05 m at the shoulder hump, 2.19 m at the swept-back skull crest, 1.13 × 2.19 × 0.96 m, **15,610 tris**, **322 KB** (329,504 B), origin at feet centre, faces −Z. A slow wandering shadow that is meant to read as a barely-there silhouette in unlit corridors and resolve only under the warm chest lamp. **Sculpt:** hunched charcoal-black hide (`Gloam_Hide`) with a curved spine mass, belly/chest/back-hunch volumes and 5 sagging belly fold rolls + 3 flank creases per side + trapezius folds, a dorsal ridge of 12 dark-slate `Gloam_Bone` nubs with knobs, 4 exposed `Gloam_Bone` rib ridges with nubs wrapping each flank + sternum ridge, big shoulder masses with `Gloam_Bone` shoulder knobs, clavicles and two swept-back scapula fins per side, hip knobs + iliac crests, flank tatter triangles, tiny very dark crust accents (`Gloam_Rust`, `Gloam_Moss`) and `Gloam_Ash` soot drips. **Head:** neck with fold rings and tendons, sagging throat wattle, bowed cranium, heavy forward brow plate + `Gloam_Bone` brow bar over the eye cluster, short muzzle, dark sunken eye sockets, gaunt cheek hollows/cheek+temple bones, dark maw, hanging open jaw with `Gloam_Bone` jaw spurs, chin and cheek rag barbels, swept-back `Gloam_Bone` crown crest (3 centre spines) + 3 side horns per side, skull moss/rust/soot. **Rags (`Gloam_Rags`):** 7 tattered back-curtain strips (5 ragged split-tip `Gloam_Rag` + 2 `Gloam_Ash`) from hump/shoulders and 6 waist/loin strips (4 `Gloam_Rag` + 2 `Gloam_Ash`) with 9 rag knots. **Legs:** reverse-bent knock-kneed (knees inward/forward, hocks back): thigh mass/tube, hide folds, sinews, hip spur + cuff; knee knob, patella, knee spur, thin shin + ridge + sinew, hock knob + backward spur, metatarsus, ankle scute, ball; three splayed clawed toes (`Gloam_Hide` toes + `Gloam_Claw` hooked claws + `Gloam_Bone` knuckles) + rear spur toe, soot pad. **Arms:** long dangling arms: shoulder mass + spur, upper arm with sinew strands and fold rolls; elbow knob + long `Gloam_Bone` elbow spur, forearm with tendons and folds, wrist knob + nub; hand with palm + `Gloam_Bone` palm ridge, 4 long hooked `Gloam_Claw` fingers (knuckle + joint nubs, 0.35–0.46 m, tips reaching y ≈ 0.25, near the floor) and an inward hooking thumb claw. **Eyes (`Gloam_Eyes`, E_Gloam only):** 7 small pale cold eyes - two main (r 0.024/0.026) under the brow, two inner-top, two outer side, one low muzzle eye (icospheres, 260 tris). **Materials & dark-blend:** only its own near-black palette is used (8 materials, no foreign bright mats): `Gloam_Hide` imported albedo #171a1c (v 0.110), roughness 0.96; `Gloam_Rag` #0f1113 (v 0.075), 0.98; `Gloam_Ash` #1b1c1c (v 0.111), 0.99; `Gloam_Bone` dark slate #14191d (v 0.116, blue > red), metallic 0.10, roughness 0.62; `Gloam_Claw` #0d1012 (v 0.072), metallic 0.18, roughness 0.40; `Gloam_Rust` #1c110b (v 0.109), 0.95; `Gloam_Moss` #0f190e (v 0.099), 0.97. **Only `E_Gloam` is emissive:** pale grey albedo #aaafac (v 0.69), roughness 0.28, cold pale cyan-white emission #e7f3ea (linear 0.80, 0.90, 0.82) at **0.15 base emission energy** (exported with `KHR_materials_emissive_strength` by `lib_art._fix_low_emissive_strength`, so Godot imports `emission_energy_multiplier = 0.15` with the full-colour emission and code can raise it to ~2.8 or tint it amber). No `Eye_*`/`Gaze` material names; the only node with "eye" in its name is `Gloam_Eyes`. **Articulated hierarchy (14 nodes, world pivots Godot, glTF children with parent-relative locals):** `Gloam_Body` (0, 0, 0) root (pelvis, torso, hump, ribs, spine ridge, shoulders, crust); children `Gloam_Head` (0, 1.620, −0.335) → `Gloam_Eyes` (0, 1.935, −0.705); `Gloam_Rags` (0, 1.860, −0.060); `Gloam_Leg_L/R` (∓0.140, 1.045, 0.000) → `Gloam_Shin_L/R` (∓0.070, 0.590, −0.210); `Gloam_Arm_L/R` (∓0.300, 1.800, −0.220) → `Gloam_Forearm_L/R` (∓0.455, 1.310, −0.290) → `Gloam_Claw_L/R` (∓0.470, 0.800, −0.470). `tests/test_art.gd::test_gloam` asserts the manifest entry (46 assets, category enemy, tris/size/bounds), every node's parent + world pivot + non-empty mesh, shin-to-floor / claw-reach bounds, all 8 materials, dark-blend values (all non-E_Gloam albedo v < 0.12, hides roughness ≥ 0.9, only E_Gloam emissive), E_Gloam emission colour/energy, E_Gloam-only eyes node, zero `Eye_*`/`Gaze` materials, previews and docs. **Previews:** `preview_gloam.png` (1440 × 810 hero: warm 24° chest-lamp beam from chest height, cold rim + faint amber kicker, E_Gloam raised to 2.8) and the refreshed `preview_enemies.png` 4-monster line-up (Tympanum, Mimic tell prop, Watcher, Gloam with lit pale eyes, Lurker).

**`mimic_tell_eye`** — 0.51 × 0.36 × 0.16 m prop: cracked operator-style visor with jagged shards (dim `VisorGlow` / dark glass), heavy steel frame, dangling cable, amber LED, and a single staring eyeball behind it (`Bone_White` sclera, `Eye_Violet` iris, `M_Black` pupil, sinew veins). Nodes `MimicTell_Visor` (origin centre) + `MimicTell_Eye` (eye centre pivot `(0.012, −0.006, −0.028)` for gaze/pulse).

### 6.2 Kit node details

- `supply_cache`: `Cache_Body` (origin floor centre) → child `Cache_Lid` (rear-top hinge pivot `(0, 0.665, 0.405)`). Rotate `Cache_Lid.rotation.x` toward **-1.25 rad** to swing it open; inner `E_Green` plate is then revealed. Retro-metal: riveted olive-drab shell, gunmetal strapping/corner guards, two over-centre latches, heavy card-reader box with amber beacon lamp (`E_Amber`), cyan reader slot (`E_Cyan`), small `Screen` read-out, 3 chunky keys, `E_Green` lock LED.
- `elevator_arch`: `Elevator_Arch` (origin floor centre of doorway; doorway clear opening **2.0 m wide × 2.25 m high**; inner red lamps `E_Red`; worn floor chevrons are paint (`M_Amber`), not lights; floor pad 0.024 m thick) → child `Elevator_Ring` (pivot (0, 2.55, −0.43) at the status-ring centre; `RingBack`, `StatusRingOuter` `E_Cyan` (tint to green when unlocked), `StatusRingInner`, `RingGlyphV/H`, `RingCore`; spin about local Z) and `Elevator_Beacon_L/R` (pivots (∓1.24, 2.735, −0.405); base + `E_Amber` amber dome + 2 cages). No gate slabs in this GLB (Level places `blast_door` separately).
- `blast_door`: `Blast_Door` (origin centre `(0, 1.42, 0)`, front −Z; riveted rusted steel + oxide-red bands, hazard stripes `M_Amber`, dim red strips/beacon `E_Red`; double-sided ribs; slide along ±X to open) → children `BlastDoor_Bolt_L/R` (pivots (∓1.455, 1.42, 0.0); 3 locking pins + `E_Amber` glow caps each; translate along local X to slam/lock in or out). No hydraulic arms in this GLB.
- `blast_door_frame`: clear opening 2.6 × 2.5 m, outer 3.6 × 3.04 m; red lamps `E_Red`.
- **Retro-metal consoles (rebuilt 2026-12-27, `tools/art/assets_old_hw.py`):**
  - `terminal_hub` (single node `Terminal_Hub`): heavy riveted gunmetal / olive-drab steel cabinet, bolted service door (louver vent, stencil plate, latch, hinges, rust streaks), sun-hooded thick-bezel CRT with deep dark glass and dim `Screen` phosphor rows, 10 × 4 raised ivory keybank, bat toggles, bakelite knobs, two analog gauges, tiny `E_Amber`/`E_Red`/`E_Green` lamps, caged `E_Amber` warning lamp on top and a side-hung black handset with coiled cord and socket. `Screen` is the only large emissive; painted hazard band is `M_Amber` paint.
  - `terminal_vending` (single node `Terminal_Vending`): stamped-steel locker-style cabinet with hinged bolted service door, thick-bezel recessed CRT (`Screen`), amber 3-digit 7-segment price display (`E_Amber`), ration-card reader plate (slot lip `E_Amber`, keys), six chunky ivory/red bakelite selection buttons, louvered vents, hinged delivery hatch, painted hazard band, stencil plates, side louvres and rear compressor bulge. `E_White` = tiny hooded lamp strip under the header (runtime-tinted); `E_Green`/`E_Red` tiny lamps.
  - `console_coop` (single node `Console_Coop`): riveted pedestal/deck, station A (`E_Cyan`) and B (`E_Amber`) each with a big domed mushroom sync button + ivory hold paddle + two guarded bat toggles + rotary knob + analog gauge, two recessed round-corner CRT tubes (`Screen`), cast central sync post with caged `E_Teal` orb and small `E_White` beacon bulb, ribbed conduit, moss/rust. Runtime restyle names all present: `Screen`, `E_Cyan`, `E_Amber`, `E_Teal`, `E_White`.
  - `override_panel` (single node `Override_Panel`): cast gunmetal wall junction box on a bolted backplate (origin on mounting plane, front −Z to 0.36 m), thick-bezel small CRT (`Screen`), key switch, red knife lever under a flip-up steel safety cover, two bat toggles, lamps (`E_White`, `E_Red`, `E_Amber`), caged `E_Amber` warning bulb + red pilot on the top flange, hazard stripes, exposed conduit and rubber cables below.
  - `hub_console_bank` (single node `Hub_Console_Bank`): 2.6 m wide old control-room bank — lower bays (reel-to-reel tape drive with two reels, analog meter/switch panel, louvred vent door), sloped deck with three chunky ivory keybanks, guard toggles, bakelite knobs, gauges and lamps, three boxy round-corner CRT monitors in heavy steel frames with dark glass and dim `Screen` rows, two tall side relay racks (gauge, knobs, toggles, lamps, louvres), top cable loom, rust/grime/moss. `Screen` = 3 faces; `E_Green`/`E_Amber`/`E_Red` tiny lamps (dead lamps are dark).
- **`hub_round_computer`** (Expansion M1 hub centrepiece; `tools/art/assets_hub_round.py`): 5.0 m ceiling-high round old-military mainframe / big old server, origin at floor centre (central axis = origin, arbitrary yaw — 4-fold radial layout), bounds 6.09 × 5.00 × 6.09 m (ring outer radius 2.60 m, max radius ~3.05 m incl. floor cable loops), 31,476 tris, 1.39 MB, **no collision**. Ten legacy named nodes + 12 articulated reel nodes (`TapeReel_0..11`, listed after `CableTrunk`):
  - `Ring_Desk` — 24-sided raw-shell circular console desk ring (outer r 2.60 m, inner r 1.25 m, deck top z 1.08 m): concrete kick ring, bolted outer deck plates (alternating `M_Olive_Drab` / `M_Gunmetal_Light` / `M_Steel_Dark`) with rivets, 16 fascia bay panels (4 louvered `_louver_fast` vents, 4 hazard-stripe bays, 2 stencil bays) between 16 `M_Steel_Dark` buttress ribs, inner-wall ribs/access panels, base rust drips, 6 moss/lichen clumps (`M_Moss*`/`M_Lichen`) and 4 floor puddles (`M_Slime`/`M_Puddle`, z ≈ 0.006).
  - `Terminal_A`, `Terminal_B`, `Terminal_C`, `Terminal_D` — four identical-layout outward-facing operator workstations at 45°/135°/225°/315°, node pivots at each terminal centre (r 2.02 m, y = 0 on the floor plane; meshes centred on the ring). Each: `M_Gunmetal` monitor housing with `M_Olive_Drab` cheeks + `M_Gunmetal_Light` hood, recessed CRT (`M_DarkGlass` + `Screen` phosphor + dark read-out bars, `ui_rows` 2–3), sloped control deck with 8 × 3 chunky keys (ivory + dark + amber keys), 3 bat toggles (2 guarded), 2 bakelite knobs, 1 round analog gauge (`M_Sheet` face, `M_RedPaint` needle), 3 dim lamps (variants mix `E_Green`/`E_Amber`/`E_Red`), side card reader with slot/card stub/`E_Amber` lamp (+X), side bakelite handset + coiled cord (−X), rear cable, fascia stencil plate (`M_White` bars + amber tab) and rust drips on A/C.
  - `Core_Column` — lower mainframe drum (stepped plinth + hazard tabs, `M_Gunmetal` drum from z 0.41 to 2.03 with `M_Steel_Dark`/`M_Gunmetal_Light` bands, `M_Olive_Drab` upper drum z 2.03–2.45 with hazard band), two vacuum-tube + relay/breaker rack face modules at 135°/315° (protruding `M_Gunmetal_Light` rack: 4 large `M_Glass` vacuum tubes per bank with dim `E_Warm` filaments / one `E_Teal`, 2 analog gauges, `E_Teal`/`E_Amber` lamps, breaker panel with 3 lever breakers, `_louver_fast` cooling vent, stencil plates), junction conduits/clamps at 0°/90°/180°/270°, rust streaks and moss/lichen clumps.
  - `Core_TapeBay` — two reel-to-reel tape drive cabinets on the opposite core faces at 45°/225° (front faces local y ≈ 0.98–1.04): `M_Olive_Drab` cabinet, dark face plate, khaki tape ribbons, `M_Steel_Light` read-head block + dark window, two capstan rollers, stencil strip plate, `E_Amber` + `E_Green` lamps, knob, louver vent and latch. Its 4 reels (`TapeReel_0..3`, R 0.150 m) are child nodes (see below).
  - `Core_Spire` — the stacked 1970s–80s server mainframe tower from z 2.48 to 4.69 on a `M_Gunmetal` central column: 4 faces × 3 riveted cabinet tiers (1.12 × 0.46 × 0.64 m each, alternating `M_Olive_Drab` / `M_Gunmetal` / `M_Gunmetal_Light`); **faces 45°/225°** carry stacked reel-to-reel tape drive bays (tiers 0–1: two big reel child nodes each, `TapeReel_4..11`, R 0.178 m; khaki tape ribbons, read-head blocks + dark windows, `E_Amber`/`E_Green` status LEDs) and a tier-2 `_louver_fast` server door with 3 LEDs and stencil plate; **faces 135°/315°** carry a patch-bay tier (2 × 3 brass `M_Bare` jack sockets per bay with 3 sagging patch cables in `M_Amber`/`M_RedPaint`/`M_Khaki`), a vented server door tier (louver + 4 LED row + stencil plate) and a nameplate tier (tier 2): **`MAINFRAME`** white bar-stencil on `M_Gunmetal_Light` plate (face 135°) or `CMD-07` (face 315°), plus two card-reader slots with `E_Amber` LEDs, and a 3-breaker row. Riveted corner posts with tie bands at 0°/90°/180°/270°, 4 corner ladder cable trays (rails + rungs + thick `M_Rubber` tray cable), hazard-banded `M_Gunmetal_Light` header platform (`SpireHeader`, z 4.54) with collar and 8 bolts.
  - `CeilingJunction` — ceiling mount at the top of the spire: `M_Olive_Drab` junction box (0.86 × 0.86 × 0.28 m, z 4.62–4.90) with `M_Amber`/`M_Black` hazard tabs + stencil plate, 4 corner `M_Steel_Dark` rods, `M_Gunmetal` step plate, `M_Bare` flange bolts and the `M_Steel_Dark` ceiling flange (1.50 × 1.50 × 0.06 m, top at exactly **z = 5.00 m**) that meets the 5.0 m hub ceiling.
  - `CableTrunk` — thick cable work: the 4 original radial bundles at 0°/90°/180°/270° from the lower core across the desk deck, over the outer lip, down the fascia to floor junction boxes (`M_Steel_Dark` box + `M_Olive_Drab` lid + amber hazard tab + `E_Green` LED, r ≈ 2.84 m), **plus** 4 tall drop bundles (two cables each: thick r 0.03–0.048 `M_Rubber` + thinner side run + a thin `M_Copper` lead on the low bundle) starting under `CeilingJunction` (z 4.86), running down the corner cable trays, slacking out over the desk ring past the terminals (z ≈ 1.15 on the deck), down the fascia in clamps/straps and pooling into floor loops/coils around the junction boxes (max radius ~3.05 m). Straps and clamps are plain `M_Steel_Dark` boxes.
  - `TapeReel_0..11` — **articulated tape reels** (Milestone 6.5 Phase A): `TapeReel_0..3` are children of `Core_TapeBay` (TapeL at 45°: 0, 1; TapeR at 225°: 2, 3; 0.30 m dia), `TapeReel_4..11` are children of `Core_Spire` (45° face tiers 0/1: 4–7; 225° face tiers 0/1: 8–11; 0.36 m dia). Each node pivots at its hub centre and the mesh is baked with the node basis rotated so its **local Z axis is the reel spin axis / normal** (the reel face points along local −Z, radially outward; Godot `rotation.y` = −45° on the 45° faces, +135° on the 225° faces; manifest `orient_z_deg`). Spin with `reel.rotation.z += omega * dt`; local mesh extents are ±R in X/Y and sit behind the pivot along −Z (tape pack, flange, hub, spokes: `M_Khaki`/`M_Steel_Light`/`M_Steel_Dark`/`M_Black`).
  - **Emissive budget / restyle names:** ONLY `Screen` (CRT phosphor, emission 1.0), `E_Amber` (1.15), `E_Green` (1.0), `E_Red` (1.4), `E_Teal` (1.0), `E_Warm` (1.2) are used — all dim pack defaults ≤ 1.5; no `E_Cyan`, no `PowerCore*`, no `VisorGlow`, no `LaserLens`, no neon rings or strips. Restyle per instance with `ArtMaterials.restyle(model, "Screen", accent, 0.9, "both")` (or `E_Warm`/`E_Teal`/`E_Amber`/`E_Green`/`E_Red`/`E_Green`) — never mutate shared GLB materials directly. Other materials: `M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab`, `M_Steel_Dark`, `M_Steel_Light`, `M_Khaki`, `M_Amber`, `M_Bare`, `M_Black`, `M_White`, `M_Rust`, `M_Rust_Dark`, `M_Moss`, `M_Moss_Dark`, `M_Lichen`, `M_Copper`, `M_Rubber`, `M_Glass`, `M_DarkGlass`, `M_Sheet`, `M_RedPaint`, `M_Concrete_Dark`, `M_Slime`, `M_Puddle`.

  - `hub_signal_dish`: `Hub_Signal_Dish` (static base, pedestal, turntable, yoke arms/axles, counterweight, cables, console, moss/puddle) → child `Dish_Rotor` (pivot (0, 1.63, 0) at the yoke axle / dish apex; the whole tilted reflector dish, rim, ribs, hub, feed struts/horn/`E_Cyan` lens, rim `E_Amber` beacon, rim moss). Rotate `Dish_Rotor.rotation.x` to pitch/elevate the dish (about the yoke axle); `rotation.y` yaws it about the vertical axis through the axle.
  - `hub_generator`: `Hub_Generator` (static skid, engine block, stack, coolant pipes, control pedestal, moss/puddle) → children `Generator_Flywheel_L/R` (pivots (∓0.43, 1.17, 0.02) at the twin turbine drum centres; drum, 5 fins, end caps, hub). Spin about local X (the drum axis).
  - `desk_terminal` (single node `Desk_Terminal`): worn riveted gunmetal desk, bolted drawer pedestal with pull handles, angle-iron legs and modesty panel, olive-drab CRT terminal with thick bezel/sun hood (`Screen`), chunky ivory keybank + spacebar, side telephone/tape unit with gauge/toggles, bakelite handset + coiled cord, papers, fan-fold printout, tape reel, folder, enamel mug, anglepoise desk lamp (`E_Warm` lens). `E_Green` = CRT pilot.
  - `server_rack` (single node `Server_Rack`): open riveted gunmetal rack frame in an olive-drab cabinet with five old analog units — louvred vent door, relay switch panel (2 gauges, guarded toggles, lamps), reel-to-reel tape bay (2 reels), 3-gauge meter panel (gauges + toggles), upper louvred door — plus latch handle, lock cylinder, hinges, top cable bundle, rear louvre. Tiny `E_Amber`/`E_Green` lamps only; dead lamps are dark metal.
- `lab_tank`: `M_Glass` outer cylinder + translucent `TankFluid`, glowing `Specimen` rings, `E_Bio_Green` organism specks, floating fetal specimen, algae clumps, gauge, valve wheel.
- `tripwire_emitter`: `Tripwire_Emitter` (static base, post, cable coil, gimbal ball, yoke arms; origin floor centre) → child `Emitter_Rotor` (yaw pivot (0, 0.94, 0.0) at the gimbal ball centre; head housing, top plate, amber strip, side pods/LEDs, rear fins, antenna, rust) → child `Emitter_Lens` (pitch/spin pivot (0, 1.025, −0.275) at the lens centre; barrel, muzzle, `LaserLens` lens + core; lens at local `(0, 1.02, −0.27)` facing −Z).
- `vent_grate`: `Vent_Grate` (static frame/cavity/bolts/cross bar/moss/rust, origin plate centre) → child group `Vent_Louvers` (Node3D, no mesh, at the origin) → `Vent_Louver_0..8` (one mesh per slat, pivots `(0, 0.008, 0.27 − 0.0675·i)` Godot; rotate each about local X to open, or hide/move the `Vent_Louvers` group for a gas burst).

---

### 6.3 First-person robot manipulator hands (`fp_hand_r.glb`, `fp_hand_l.glb`)

Old robot manipulator grippers for the local player's first-person view (Phase-2 feature): chunky articulated steel fingers/thumb with bare-metal pins and rubber grip pads wrapping an implied handle, painted cast armour back-of-hand plate and forearm shell (**`Suit_Base` tintable with `ArtLibrary.tint_operator` / `ArtMaterials.restyle`**, `Suit_Dark` secondary plates), dark steel hand frame, exposed wrist servo + geared `M_Gunmetal_Light` cuff, ribbed `M_Rubber` flex bellows, `M_Gunmetal` gauntlet plate, faded `M_Amber` band, `M_Khaki` webbing strap + buckle, hydraulic rod/housing/hose, rust/grime. **No emissives.**

| Property | `fp_hand_r` (required, gripping hand) | `fp_hand_l` (optional support hand) |
|---|---|---|
| Nodes | `FP_HandR` (pivot `(0,0,0)`), `FP_Cuff` (wrist pivot `(0.058, −0.035, 0.082)`), `FP_Sleeve` (same wrist pivot) | `FP_HandL` (pivot `(0,0,0)`), `FP_Cuff` + `FP_Sleeve` (wrist pivot `(−0.060, −0.060, 0.082)`) |
| Origin | **Palm / grip centre** — the held item's grip sits at `(0,0,0)` | Support grip centre (cupping from below-left around the same item axis) |
| Grip axis | Godot **Z** through the origin; steel fingers + thumb curl around a ~6.5 cm handle (clear bore radius ≈ 0.034; nothing inside r < 0.02 near the origin) | Same axis; fingers cup under/left, thumb over the top |
| Item orientation | Item long axis roughly along Godot Z pointing forward (−Z): e.g. `item_stun_baton` / `item_power_cell` point their hero end toward −Z; a held object of ~6.5–8 cm diameter (or any active pickup at scale ≈1.15, or a primitive hand torch — Expansion M1 deleted `item_flashlight.glb`) fills the bore | Same |
| Forearm | Dark steel frame + ribbed `M_Rubber` flex bellows near the wrist → painted `Suit_Base` forearm shell with `M_Gunmetal` gauntlet plate, amber band, khaki webbing strap, exposed piston/hose; runs back toward **+Z** (camera), down to y ≈ −0.29, right to x ≈ +0.18; open end at z ≈ +0.50 sits behind the camera | Runs back toward +Z, down to y ≈ −0.30, left to x ≈ −0.19 |
| Bounds (X × Y × Z, m) | 0.25 × 0.38 × 0.57 | 0.26 × 0.39 × 0.58 |
| Triangles | 5064 (hand 2856 / cuff 660 / sleeve 1692) | 5064 |
| Materials | `Suit_Base`, `Suit_Dark`, `M_Rubber`, `M_Steel_Dark`, `M_Steel_Light`, `M_Amber`, `M_Khaki`, `M_Bare`, `M_Gunmetal`, `M_Gunmetal_Light`, `M_Rust`, `M_Rust_Dark` (no `M_Steel` / no emissives) | same |
| Suggested camera-local placement | `ArtLibrary.FP_HAND_R_CAMERA_POS = (0.24, −0.24, −0.38)`, yaw `FP_HAND_R_CAMERA_YAW = +0.16 rad` (inward), optional small pitch/roll; gameplay uses a smaller/further hold `(0.29, −0.29, −0.42)` × 0.75 scale | `ArtLibrary.FP_HAND_L_CAMERA_POS = (−0.16, −0.26, −0.52)`, yaw `FP_HAND_L_CAMERA_YAW = −0.20 rad`, or nearer the barrel e.g. `(0.16, −0.30, −0.70)` for two-handed holds |

**Sample held-item placement (right hand, camera-local):**
```gdscript
var hand := ArtLibrary.fp_hand("r")            # fp_hand_r; origin = grip centre
camera.add_child(hand)
hand.position = ArtLibrary.FP_HAND_R_CAMERA_POS          # (0.24, -0.24, -0.38)
hand.rotation = Vector3(0.04, ArtLibrary.FP_HAND_R_CAMERA_YAW, -0.10)   # slight pitch / inward yaw / roll
ArtLibrary.tint_operator(hand, suit_color)                # tint the Suit_Base armour shell/plates to match the robot chassis

var item := ArtLibrary.item_model("power_cell")           # any of the 8 active item_* models (item_model("flashlight") is null after M1)
hand.add_child(item)                                       # item origin sits at the grip centre
item.position = Vector3(0.0, 0.0, -0.05)                  # nudge forward in the palm; hero end points -Z
item.rotation = Vector3.ZERO
item.scale = Vector3.ONE * 1.15                           # ~1.15-1.25: fills the ~6.5 cm gripper bore; gameplay tunes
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
static func model_ids() -> PackedStringArray            # 45 ids (recon + bulwark + searcher operator bodies, enemy_listener/watcher/lurker, hub_round_computer, ...)
static func item_model(item_id: String) -> Node3D       # "walkie_talkie" -> item_walkie_talkie, ... (8 active pickups; "flashlight" -> null after M1)
static func fp_hand(side := "r") -> Node3D              # "r" -> fp_hand_r, "l"/"left" -> fp_hand_l
# operator robot chassis variants (same 13 part nodes + chest lamp coords + materials):
#   OPERATOR_BODY_VARIANTS = {"recon": "operator_body", "bulwark": "operator_body_bulwark", "searcher": "operator_body_searcher"}
static func operator_model_id(chassis: String) -> String      # key or model id -> GLB id; unknown/empty -> "operator_body"
static func operator_model(chassis := "recon") -> Node3D     # instantiate "recon" / "bulwark" / "searcher" (unknown -> recon)
# chest-mounted flashlight (all operator_body variants) + constants:
#   OPERATOR_CHEST_LAMP = "operator_chest_lamp", OPERATOR_CHEST_LAMP_LEGACY = "operator_shoulder_lamp"
#   CHEST_LAMP_LENS_LOCAL = (0, 0, -0.035)       # lens offset in the lamp node's local space (recessed caged headlamp)
#   CHEST_LAMP_LENS_REST_LOCAL = (0, 1.37, -0.225) # lens in rest-pose avatar/root space
#   FP_HAND_R_ID / FP_HAND_L_ID, FP_HAND_R_CAMERA_POS = (0.24, -0.24, -0.38), FP_HAND_R_CAMERA_YAW = 0.16
#   FP_HAND_L_CAMERA_POS = (-0.16, -0.26, -0.52), FP_HAND_L_CAMERA_YAW = -0.20
static func chest_lamp_node(root: Node3D) -> Node3D               # operator_chest_lamp, else legacy shoulder lamp
static func chest_lamp_lens_local(root: Node3D) -> Vector3        # (0,0,-0.035) chest / (-0.04,0.08,-0.177) legacy
static func attach_chest_flashlight(root: Node3D, light: SpotLight3D) -> bool  # parent light to lamp at lens, facing -Z
static func extract_parts(root: Node, names: Array) -> Dictionary
static func find_part(root: Node, part_name: String) -> Node3D
static func parts_with_prefix(root: Node, prefix: String) -> Dictionary
static func configure_operator(root_or_chassis: Variant, suit_color: Color, visor_style := "standard", visor_energy := 1.15) -> Dictionary
    # pass a Node3D (any variant, existing behaviour) OR a chassis String key -> creates operator_model(key) and returns its parts + "_root"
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

### 8.5 `ArtAudio` (`audio_library.gd`) - sound pack registry + playback helpers (Milestone 6.5 Phase B)

`class_name ArtAudio extends RefCounted` - cached, headless-safe registry and play helpers for the complete original sound pack in `res://assets/audio/` (133 WAVs, see §9.3). No autoload required; missing files return `null`; play helpers never error on a null parent, unknown id, parent outside the tree or a headless/dummy audio driver. Buses are resolved by name against the running AudioServer layout (`default_bus_layout.tres`: `Master` (Limiter) <- `Music`, `Ambience`, `SFX`, `UI`, `Voice`; `Voice` <- `VOIP`, `Radio`, plus `VoiceCapture`).

```gdscript
const SOUND_IDS: Array[String]        # all 133 ids (boot first, then gameplay families, then beds)
const LOOP_SAFE_IDS: Array[String]    # 15 click-free loop ids (*_loop + boot_psu_hum/boot_static_bed/ghost_whisper_bed)
const CATEGORIES: Array[String]       # boot, footsteps, player, items, radio, world, monsters, ui, ambience, music
const CATEGORY_VOLUME_DB: Dictionary  # suggested trims: ui -8, footsteps -7, ambience -14, music -10, others -5

static func normalize_id(id: String) -> String          # full ids, boot_ short aliases, "*.wav", res:// paths -> id, else ""
static func ids() -> PackedStringArray                  # 133 ids
static func loop_safe_ids() -> PackedStringArray        # 15 loop-safe ids
static func is_loop_safe(id: String) -> bool            # is_loop(id) is an alias
static func has_sound(id: String) -> bool
static func stream(id: String) -> AudioStream           # cached AudioStreamWAV; null if missing/unknown
static func category(id: String) -> String              # boot|footsteps|player|items|radio|world|monsters|ui|ambience|music ("" unknown)
static func category_ids(cat: String) -> PackedStringArray
static func bus_for(id: String) -> String               # routing rules below; "Master" fallback
static func resolve_bus(id: String, bus_override := "") -> String   # final bus a play helper assigns
static func default_volume_db(id: String) -> float      # suggested mix trim by category (unknown -6.0)
static func play_one_shot(parent: Node, id: String, volume_db := -6.0, pitch_scale := 1.0, bus_override := "") -> AudioStreamPlayer
static func play_loop(parent: Node, id: String, volume_db := -6.0, fade_in := 0.0, bus_override := "") -> AudioStreamPlayer
static func play_spatial(parent: Node3D, id: String, world_pos: Vector3, volume_db := 0.0, pitch_scale := 1.0, max_distance := 24.0, unit_size := 4.0) -> AudioStreamPlayer3D
static func variation_id(base_id: String, index: int, count := 4) -> String        # "footstep_walk", 2 -> "footstep_walk_2" (1-based, wrapped)
static func random_variation(base_id: String, count := 4, rng: RandomNumberGenerator = null) -> String
static func clear_cache() -> void
```

- **Bus routing (`bus_for`):** `ui_*` -> `UI`; `amb_chase_tension_loop` + `amb_airlock_relief_loop` -> `Music`; other `amb_*`, `ghost_whisper_bed`, `gas_hiss_loop` -> `Ambience`; `radio_*` -> `Radio` (falls back to `SFX` if that bus is absent); everything else -> `SFX`; if the chosen bus is missing -> `Master`. `play_one_shot` / `play_loop` use `bus_override` when non-empty and present in the AudioServer (invalid override -> `Master`), else `bus_for(id)`.
- **Volumes:** `volume_db` arguments are applied exactly as passed (the 3-/4-arg legacy call shapes keep working). `default_volume_db(id)` only suggests a trim per category (UI -8, footsteps -7, ambience -14, music -10, SFX/monsters -5 dB).
- **`play_one_shot`** creates a child `AudioStreamPlayer`, sets stream/bus/volume/pitch, plays it and frees it on `finished` (orphan parents are configured but not started).
- **`play_loop`** duplicates the cached WAV, sets `LOOP_FORWARD` over the whole file (the cached one-shot stream stays unlooped), optional linear fade-in (needs an in-tree parent); caller owns the player (`queue_free()` to stop). Any known id is accepted, but ids not listed in `LOOP_SAFE_IDS` push a one-time warning.
- **`play_spatial`** creates a child `AudioStreamPlayer3D` on `parent` (normally a monster / trap node), routed via `bus_for(id)` (`SFX`; `Radio` for `radio_*`), inverse-distance attenuation with `unit_size` / `max_distance`, placed at `world_pos` (`global_position` when in-tree, local position otherwise), auto-freed on `finished`.
- **Variations:** `variation_id("footstep_walk", n)` cycles through the existing numbered variants `1..count` (`n` 1-based, wrapped; `count` is an upper bound, e.g. `variation_id("footstep_crouch", 5)` -> `footstep_crouch_1`, `variation_id("footstep_water", 2)` -> `footstep_water_2`). A variant id may be passed as the base (`"footstep_metal_3"` -> stem `footstep_metal`); non-variant known ids return themselves (`"boot_post_beep"`); unknown -> `""`. `random_variation(base, count, rng)` is deterministic when an `rng` is supplied.
- **Short aliases:** ids without the `boot_` prefix still resolve for the boot set (`"relay_click"` == `"boot_relay_click"`), so `IntroCutscene` keeps working unchanged.

```gdscript
# typical gameplay wiring (Enemies / Gameplay / Level / UI)
ArtAudio.play_one_shot(self, ArtAudio.random_variation("footstep_walk", 4, _rng), ArtAudio.default_volume_db("footstep_walk_1"), 0.97)
ArtAudio.play_one_shot(self, ArtAudio.random_variation("footstep_water", 4, _rng), -11.0, 1.0)  # wet/water surface set
ArtAudio.play_one_shot(self, "ui_click")                                    # -> UI bus, -6 dB
ArtAudio.play_one_shot(camera, "radio_squelch", -5.0)                       # -> Radio bus
ArtAudio.play_spatial(self, "listener_sonar_pulse", global_position, -2.0, 1.0, 26.0, 5.0)  # -> SFX bus, 3D
var bed := ArtAudio.play_loop(self, "amb_corridor_loop", ArtAudio.default_volume_db("amb_corridor_loop"), 1.5)  # -> Ambience
var chase := ArtAudio.play_loop(self, "amb_chase_tension_loop", -10.0, 0.8) # -> Music
# stop loops with bed.queue_free() / chase.queue_free()
```

### 8.6 `ArtFx` (`fx_library.gd`) - soft additive chest-lamp beam cone (Expansion M1)

`class_name ArtFx extends RefCounted` - headless-safe FX helper, no autoload, no domain wiring. `make_lamp_cone()` builds a quiet, dusty, view-independent additive beam for the chest lamp: four tapered planes crossed at 45° around local **−Z** (lens at the origin -> far end at `-length`; open AABB `[-radius..+radius]` in X/Y, `[-length..0]` in Z). `length = clamp(range * 0.65, 0.4, 24)` m (60-70 % of the light's reach); `end radius = max(0.06, tan(angle/2) * length * 0.85)` (~1.65 m at 12 m / 28°). Material: `scripts/art/shaders/chest_lamp_cone.gdshader` (spatial; `unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled`; depth **test** stays on) - radial soft profile `pow(1 - |2u-1|, 1.7)` * near fade * `pow(1 - t, 1.35)` far fade * faint drifting dust shimmer; peak `ALPHA ~ peak_alpha (0.10) * energy`, clamped <= 0.20; warm default tint `(1.0, 0.86, 0.62)`. Always `layers = 2` (viewmodel-safe / not on layer 1), `cast_shadow = OFF`, `gi_mode = DISABLED`, no children/collision. If the shader resource is unavailable it falls back to a `StandardMaterial3D` (unshaded, alpha, additive blend, cull disabled, depth draw disabled, base alpha 0.08 scaled by energy).

```gdscript
var cone := ArtFx.make_lamp_cone(12.0, 28.0, Color(1.0, 0.86, 0.62))   # MeshInstance3D; points along local -Z (lens at origin)
chest_lamp.add_child(cone)                                              # parent to operator_chest_lamp / camera rig so it follows the beam
ArtFx.set_lamp_cone_enabled(cone, true, 1.0)                            # visible = enabled; energy clamped 0..4 (0.8-1.4 subtle, 1.0 default)
ArtFx.set_lamp_cone_enabled(cone, false)                                # flashlight off -> hidden (energy kept so re-enabling is instant)
ArtFx.update_lamp_cone(cone, 14.0, 24.0)                                # retune mesh length/radius + shader fade_len when light range/angle changes
if ArtFx.is_lamp_cone(cone): ...                                        # true only for ArtFx cones (meta "art_lamp_cone")
ArtFx.cone_length_for(12.0)                                             # 7.8 m
ArtFx.cone_radius_for(12.0, 28.0)                                       # ~1.65 m
```

Null / invalid / plain nodes are no-ops for `set_lamp_cone_enabled` / `update_lamp_cone`; `is_lamp_cone(null)` is false. Constants: `CONE_LENGTH_FACTOR 0.65`, `CONE_RADIUS_FACTOR 0.85`, `CONE_PEAK_ALPHA 0.10`, `CONE_FALLBACK_ALPHA 0.08`, `CONE_CORE_POWER 1.7`, `CONE_SHIMMER 0.18`, `CONE_RENDER_LAYER 2`, `CONE_MIN_LENGTH 0.4`, `CONE_MAX_LENGTH 24.0`, `CONE_MIN_RADIUS 0.06`. Preview: `assets/previews/preview_chest_lamp_cone.png` (1280x720 windowed Compatibility capture of a dark corridor; lamp spot + cone at `energy = 1.6`). Covered by `tests/test_art.gd::test_fx_lamp_cone`.

### 8.7 `RigAnimator` (`rig_animator.gd`) - procedural gait / rig animation math (Milestone 6.5 Phase A)

`class_name RigAnimator extends RefCounted` - pure static, deterministic, headless-safe helpers (no scene tree / autoload / time dependency) for driving the articulated art-pack nodes. Gait phase is **distance-driven**: one full cycle (TAU) per stride length; at speed <= 0 the phase is held, so nothing glides or skates on the spot.

```gdscript
# phase / stride
RigAnimator.wrap_phase(phase) -> float                       # wrap any phase into [0, TAU)
RigAnimator.advance_phase(phase, speed, delta, stride_length := 1.25) -> float   # phase += TAU * speed * delta / stride; held (wrapped) when speed <= 0
# leg / body curves (side 0 and 1 are half a cycle apart; side 2 shares side 0 -> tripod gait)
RigAnimator.step_swing(phase, side := 0, amplitude := 1.0) -> float   # sin(phase + PI*side) * amplitude; + = leg forward
RigAnimator.step_lift(phase, side := 0, lift := 1.0) -> float         # max(0, sin(phase + PI*side)) * lift; >= 0, only during that leg's forward swing
RigAnimator.bob(phase, amplitude := 1.0) -> float                     # -cos(2*phase) * amplitude; lowest (-amp) at foot plants (phase = k*PI)
RigAnimator.weight_shift(phase, amount := 1.0) -> float               # -sin(phase) * amount; + toward side 0's planted leg at 3PI/2
RigAnimator.turn_lean(prev_yaw, yaw, delta, gain := 1.0) -> float     # smoothed signed roll target (rad); |x| < MAX_TURN_LEAN (0.35); frame-rate independent
RigAnimator.idle_breath(time, amplitude := 1.0, rate := 1.2) -> float # sin(time * rate) * amplitude
RigAnimator.step_crossed(prev_phase, new_phase) -> int                # foot-plant crossings (every PI of phase, 2 per stride), wrap-safe -> SFX/noise hooks
# smoothing / easing
RigAnimator.damp(current, target, rate, delta) -> float               # 1 - exp(-rate*delta) exponential approach; frame-rate independent
RigAnimator.damp_vec(current: Vector3, target: Vector3, rate, delta) -> Vector3
RigAnimator.damp_angle(current, target, rate, delta) -> float         # shortest way around the circle
RigAnimator.crouch_amount(current, target, speed, delta) -> float     # constant-speed move_toward, clamped (no overshoot)
```

Example (Watcher biped; see the header comment in `scripts/art/rig_animator.gd` for the full snippet): `phase = advance_phase(phase, speed, delta, 1.35)`; `steps = step_crossed(old_phase, phase)`; `leg_l.rotation.x = step_swing(phase, 0, 0.55)`; `shin_l.rotation.x = -step_lift(phase, 0, 0.9)`; `visual.position.y = bob(phase, 0.035)`; `visual.rotation.z = turn_lean(prev_yaw, yaw, delta, 0.8)`. Constants: `MAX_TURN_LEAN 0.35`, `MIN_TURN_DELTA 0.001`. Covered by `tests/test_art.gd::test_rig_animator`.

---

## 9. Generated Textures, Shaders & Audio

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
- **`chest_lamp_cone.gdshader`** *(spatial, additive beam, Expansion M1)* — used by `ArtFx` lamp cones: `unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled`, depth-tested; soft radial profile + near/far length falloff + faint drifting dust shimmer; uniforms `tint`, `energy` (0-4), `peak_alpha` (0.10), `fade_len`, `core_power` (1.7), `shimmer` (0.18); `ALPHA` clamped <= 0.20. Quiet dusty cone, never a solid triangle.

### 9.3 Original sound pack (`assets/audio/`) - 133 WAVs (Milestone 6.5 Phase B + The Gloam + metal-clack footsteps)

**Complete original pack:** **133 WAV files**, 16 kHz mono 16-bit PCM, **5899 KB total** (~5.8 MB), **189 s** of audio, peak levels -6.0 .. -2.3 dBFS (never above -1 dBFS, zero clipped samples), RMS -27.9 .. -7.5 dBFS (nothing silent or DC; the quietest files are the deliberately soft crouch footsteps). Synthesized with the **Python standard library only** (`math`, `random`, `wave`, `array`, `struct`) - no samples, no downloads, no numpy - and deterministic seeds. Generators: `tools/art/audio_dsp.py` (shared DSP + `finish` / `finish_loop`), `tools/art/audio_boot.py` (10 boot ids), `tools/art/audio_sfx.py` (footsteps, player, items, radio, world, monsters, UI), `tools/art/audio_ambience.py` (ambience, music, environmental one-shots), orchestrated by `tools/art/build_audio.py` (writes the WAVs, prunes orphan WAVs, checks peak/RMS/loop flags, prints the level report and draws the waveform contact sheet `assets/previews/preview_sound_pack.png` via `tools/art/audio_sheet.py` - 123 colour-coded waveform tiles in registry order, white corner tick = loop-safe). Runs with system Python 3.8+ or Blender's bundled Python:

```powershell
python tools/art/build_audio.py            # rebuild all 133 WAVs into assets/audio/ + level report + waveform sheet (stdlib only, ~15 s)
# or: blender -b --factory-startup -P tools/art/build_audio.py
godot --headless --path . --import --quit  # re-import the WAVs after regenerating
```

**Category matrix, bus routing and suggested mix trim** (`ArtAudio.category(id)` / `bus_for(id)` / `default_volume_db(id)`):

| Category | Ids | Contents | `bus_for` | Suggested trim |
|---|---:|---|---|---:|
| `boot` | 10 | Phase 1 boot/intro ids (unchanged ids; regenerated at 16 kHz) | `SFX` | -5 dB |
| `footsteps` | 20 | **Hard metal-clack robot boots** (no thuds/booms; peaks -4.2..-4.4 dBFS, crouch -5.8): `footstep_walk_1..4` (concrete/stone: crisp mid-high clack + short damped sole ping + dry grit, 0.23-0.28 s), `footstep_metal_1..4` (steel deck / metal-on-metal: 1-3 ms snap + dense 12-mode inharmonic steel-plate ring with 880-1180 Hz fundamentals up to ~7 kHz, decay 74-98 ms + latch click + sizzle, 0.32-0.38 s), `footstep_sprint_1..4` (faster/harder concrete double-edge clack + brief higher ring + hydraulic puff, 0.20-0.25 s), `footstep_crouch_1..4` (quietest: muted metal tick + hydraulic/servo hush, 0.24-0.29 s), `footstep_water_1..4` (puddle/wet concrete: metal clack + wet splash/squelch/flutter + droplets + ripple tail, 0.33-0.39 s) | `SFX` | -7 dB |
| `player` | 6 | `player_gear_shift`, `player_servo_loop`* (4 s servo bed), `robot_hurt`, `robot_stun`, `robot_death_powerdown` (2.4 s), `robot_reboot` | `SFX` | -5 dB |
| `items` | 12 | `item_pickup`, `item_equip`, `item_swap`, `item_drop`, `chest_lamp_on`, `chest_lamp_off`, `chest_lamp_flicker`, `battery_pack_use`, `stun_swing`, `stun_zap`, `motion_sensor_arm`, `motion_sensor_ping` | `SFX` | -5 dB |
| `radio` | 7 | `walkie_on`, `walkie_off`, `walkie_ptt_down`, `walkie_ptt_up`, `radio_static_loop`* (5 s static bed), `radio_squelch`, `radio_hijack_surge` | `radio_*` -> `Radio` (else `SFX`); `walkie_*` -> `SFX` | -5 dB |
| `world` | 23 | keycard, power cell, consoles, cache, elevator, doors/blast doors, tripwire, vents (see table below) | `SFX` | -5 dB |
| `monsters` | 31 | Mimic (5), Tympanum Listener (9), Watcher (5), Lurker (6), **The Gloam (6)**: `gloam_wander_moan`, `gloam_stalk_whisper`, `gloam_attack`, `gloam_hurt`, `gloam_stun`, `gloam_death` - local 3D via `play_spatial` | `SFX` | -5 dB |
| `ui` | 8 | `ui_hover`, `ui_click`, `ui_confirm`, `ui_error`, `ui_modal_open`, `ui_modal_close`, `ui_typing_tick`, `ui_ready_confirm` | `UI` | -8 dB |
| `ambience` | 14 | 7 looping beds - **ventilation dead (no fan/air/noise layers)**: `amb_hub_hum_loop` (8 s, 50 Hz mains/transformer hum + 50.125 Hz slow beat + faint 150/200 Hz buzz + two soft relay ticks), `amb_corridor_loop` (8 s, near-silent dry 40/40.5 Hz sub drone + 60/80/120 Hz + sparse distant metallic ticks + one soft hull creak), `amb_hero_drone_loop` (10 s, 32 Hz sub + slow beating 48/47.5 Hz fifths + 64/96 Hz + glassy 720 Hz partial), `amb_airlock_hum_loop` (8 s, 60 Hz electrical hum + 120/180 Hz + faint 300 Hz fluorescent buzz + 600 Hz ballast whine), `amb_electrical_buzz_loop` (5 s, 100 Hz buzz + crackle), `ghost_whisper_bed`*, `gas_hiss_loop`* + `amb_beacon_tick`, `amb_drip_1..3`, `amb_metal_groan_1..3` | `Ambience` | -14 dB |
| `music` | 2 | `amb_chase_tension_loop`* (8 s driving low pulse ostinato + minor-second cluster), `amb_airlock_relief_loop`* (8 s warm resolved A-major pad, tonal sine/partial chord only) | `Music` | -10 dB |

`*` = in `LOOP_SAFE_IDS`. **Loop-safe ids (15):** `boot_psu_hum`, `boot_static_bed`, `player_servo_loop`, `radio_static_loop`, `elevator_motor_loop`, `tripwire_hum_loop`, `gas_hiss_loop`, `ghost_whisper_bed`, `amb_hub_hum_loop`, `amb_corridor_loop`, `amb_hero_drone_loop`, `amb_airlock_hum_loop`, `amb_chase_tension_loop`, `amb_airlock_relief_loop`, `amb_electrical_buzz_loop`.

**Loop construction:** every loop is built from integer-cycle tones/LFOs plus noise, then `finish_loop()` crossfades an extra tail (60-80 ms, equal-power) into the head before a 2 ms edge taper, so the last sample flows into the first (no click, no gap) - use `ArtAudio.play_loop()` (duplicates the stream, `LOOP_FORWARD`, full length) or loop an `AudioStreamPlayer3D` the same way. One-shots get 0.8-8 ms raised-cosine fade edges.

**Bus layout (`default_bus_layout.tres`, added by Lead):** `Master` (Limiter effect) <- `Music`, `Ambience`, `SFX`, `UI`, `Voice`; `Voice` <- `VOIP`, `Radio`, plus `VoiceCapture` -> `Master`. `ArtAudio` looks buses up by name on the live AudioServer (`UI`, `Music`, `Ambience`, `Radio`, `SFX`, else `Master`), so the pack still works if a bus is missing.

**Character by family:** footsteps = **hard metal-clack robot boots** (20 one-shots, peaks -4.2..-4.4 dBFS, crouch -5.8; no thuds/booms, <200 Hz energy only 0.05-0.16% on walk/metal/sprint): walk = crisp mid-high clack + short damped sole ping + dry grit on concrete; metal = instant snap + dense inharmonic steel-plate ring (880-1180 Hz fundamentals up to ~7 kHz, 60-150 ms ring RMS -22..-18.5 dBFS) + latch click + sizzle on steel deck; sprint = fastest/hardest concrete double-edge clack + brief higher ring + hydraulic puff; crouch = quietest muted metal tick + hydraulic/servo hush; water = metal clack + wet splash/squelch/flutter + droplets + ripple tail; player/robot = ratchets, servo whines, hydraulic hiss, electric buzz, descending power-down; items = dry relay clicks, warm lamp hum, beeps, whooshes, crackling stun zaps; radio = band-limited static, squelch bursts, modulated hijack surge; world = heavy relays/clunks, pneumatic hiss, hinges/creaks, motor whine, klaxon alarm, pressure bursts, metal booms; monsters = wet chitin clicks and sonar pulses (Tympanum), harsh growls and gurgles (Watcher), dry skittering chitters and hisses (Lurker), creaking/distorted machine shrieks (Mimic), hollow airy moans / dry dragging whispers / heavy claw swipes / collapsing dust exhales (The Gloam); UI = short clean ticks, blips and sweeps; ambience = **dead ventilation, no fan/air/noise layers** (the only fan is the boot-only 2.6 s `boot_fan_spinup` played once by IntroCutscene): hub = 50 Hz mains/transformer hum + 50.125 Hz slow beat + faint 150/200 Hz buzz + two soft relay ticks; corridor = near-silent dry 40/40.5 Hz sub drone + sparse distant metallic ticks + one soft hull creak; hero = 32 Hz sub + slow beating 48/47.5 Hz fifths + 64/96 Hz + glassy 720 Hz partial; airlock = 60 Hz electrical hum + faint 300/600 Hz fluorescent buzz + ballast whine; relief = warm resolved A-major pad only (sine/partial chord); plus chase pulse tension (music), drips, metal groans, electrical buzz.

**Metal-clack footstep design (20 ids, iteration 2):** `_foot_walk` / `_foot_metal` / `_foot_sprint` / `_foot_crouch` / `_foot_water` in `tools/art/audio_sfx.py` build an unmistakable **metal clack** - a hard metal robot sole striking the floor, shaped by the surface. Shared helpers: `_foot_snap` (1-2 ms broadband contact snap), `_foot_modes` (dense inharmonic metal modes as detuned pairs; upper modes damp faster), `_foot_round` / `_foot_squash` (soft tanh saturation taming transient crest so the ring carries real RMS), `_foot_mix_layer` (mixes ring/wet layers at a fixed RMS relative to the transient peak). No `add_thud` booms anywhere. **`footstep_metal_1..4`** (hero clack, steel deck) = 1-3 ms click + broadband snap (3.2-6.2 kHz click + 1.4 kHz high-pass snap) + dense 12-mode inharmonic steel-plate ring (fundamentals 880 / 972 / 1064 / 1176 Hz; modes at x1.0, 1.33, 1.71, 2.05, 2.42, 2.86, 3.31, 4.05, 4.62, 5.35, 6.18, 7.0 -> up to ~7 kHz; fundamental decay 74-98 ms) + tiny latch/bounce click 14-22 ms after impact + short metallic sizzle. **`footstep_walk_1..4`** (concrete/stone) = crisp mid-high clack (click ~1.04-1.10 kHz / 2.36-2.45 kHz + 0.6-3 kHz snaps) + tiny dry stone grit ticks + very short damped sole ping (5 modes from ~1.43-1.54 kHz, decay 12-16 ms: no long ring) + small 240-310 Hz sole tick. **`footstep_sprint_1..4`** = double-edge click ~3 ms apart + snap + brief higher ring (modes from ~1.68-2.13 kHz, decay 20-29 ms -> 40-60 ms ring) + tiny hydraulic puff. **`footstep_crouch_1..4`** = muted low-mid metal tick (0.7-1.6 kHz click + short low-mid ping) + quiet hydraulic/servo hush + tiny latch click. **`footstep_water_1..4`** = metal clack at boot contact + wet splash + squelch flutter + bubble blip + 3 droplets + ripple tail. Measured design values (asserted in `tests/test_art.gd::test_footsteps_audio`): metal 98.8-99.2% energy >500 Hz, <0.1% <200 Hz, centroid proxy 3.4-3.6 kHz, peak at 2.5-5 ms, 60-150 ms ring RMS -21.9..-18.5 dBFS, peak -4.2 dBFS, RMS -20.0..-18.6 dBFS; walk 98.4-99.1% >500 Hz, <=0.16% <200 Hz, centroid 2.8-3.2 kHz, peak <=3.9 ms, 60-150 ms RMS -58.9..-46.2 dBFS (dry), peak -4.4 dBFS, RMS -22.3..-21.4 dBFS; sprint centroid 3.5-4.0 kHz, peak <=7.1 ms, RMS -22.1..-20.9 dBFS; crouch quietest/darkest (centroid 1.7-2.0 kHz, RMS -27.9..-27.4 dBFS, peak -5.8 dBFS); water keeps 95.7-96.8% >500 Hz and a wet last-30% tail of -37.8..-36.6 dBFS. Ranking enforced: centroid metal/sprint > walk > crouch. In-game loudness is controlled by the Gameplay/Level playback trims (e.g. -18 concrete walk / -15.5 metal walk / -15 water walk dB), never baked into the WAVs.

**Dead ventilation - in-game ambience loops are electrical / tonal / metal-tick only (no fan, air or hiss beds):** the facility's ventilation stopped working; the fan spins up only once during the boot sequence (`boot_fan_spinup`, 2.6 s, IntroCutscene) and is the only fan-named id in the pack. `tools/art/audio_ambience.py` builds the five in-game loops without any `add_noise` / `add_hiss` / `add_whoosh` / RNG-noise call (source-checked in tests): `amb_hub_hum_loop` = 50 Hz + 50.125 Hz beat + harmonics + 25/100/150/200 Hz + two soft relay ticks; `amb_corridor_loop` = dry 40/40.5 Hz beat + 60/80/120 Hz + sparse tonal metallic ticks (760/620/880 Hz damped partials) + one soft pitch-bent hull creak; `amb_hero_drone_loop` = 32 / 48 / 47.5 / 64 / 96 Hz + glassy 720 Hz partial; `amb_airlock_hum_loop` = 60 / 120 / 180 Hz + 300 Hz FM fluorescent buzz + 600 Hz ballast whine; `amb_airlock_relief_loop` = A-major sine/partial pad (110-660 Hz) only. All tones are integer-cycle over the loop length and `finish_loop` crossfades the extra 0.2 s tail, so seams stay click-free (first/last sample 0). Measured with 4th-order Butterworth filters (tests in `tests/test_art.gd::test_dead_ventilation_ambience`): energy above 1.5 kHz is below 0.1% on four loops (1.14% on corridor from the tonal ticks); high-band (>1.5 kHz) 50 ms frame RMS has median ~-108 dBFS and max -83 dBFS on hub, -57 dBFS on corridor (ticks only), -107 dBFS on hero/airlock/relief - i.e. no broadband noise floor at all (for contrast the untouched `amb_chase_tension_loop` and `amb_electrical_buzz_loop` still sit at -47 / -37 dBFS median). Peaks/RMS: hub -6.0 / -15.4 dBFS, corridor -6.2 / -20.6 dBFS, hero -5.5 / -15.4 dBFS, airlock -6.0 / -13.9 dBFS, relief -5.5 / -16.6 dBFS; loop lengths unchanged (8 / 8 / 10 / 8 / 8 s); the other 128 WAVs (incl. `boot_fan_spinup`, `amb_chase_tension_loop`, `amb_electrical_buzz_loop`, one-shots) are byte-identical.

**Full id inventory (actual durations / sizes; regenerate with `tools/art/build_audio.py`):**

**Boot / intro (10) - unchanged ids**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `boot_relay_click` | 0.20 s | 6 KB | shot |
| `boot_psu_hum` | 4.00 s | 125 KB | **loop** |
| `boot_fan_spinup` | 2.60 s | 81 KB | shot |
| `boot_drive_seek` | 1.50 s | 47 KB | shot |
| `boot_tape_rewind` | 1.65 s | 52 KB | shot |
| `boot_post_beep` | 0.16 s | 5 KB | shot |
| `boot_crt_degauss` | 1.25 s | 39 KB | shot |
| `boot_static_bed` | 4.00 s | 125 KB | **loop** |
| `boot_uplink_chirp` | 0.95 s | 30 KB | shot |
| `boot_servo_stand` | 3.20 s | 100 KB | shot |

**Footsteps (20) - metal-clack robot boots: walk / metal / sprint / crouch / water x 4**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `footstep_walk_1` | 0.23 s | 7 KB | shot |
| `footstep_walk_2` | 0.24 s | 8 KB | shot |
| `footstep_walk_3` | 0.26 s | 8 KB | shot |
| `footstep_walk_4` | 0.28 s | 9 KB | shot |
| `footstep_metal_1` | 0.32 s | 10 KB | shot |
| `footstep_metal_2` | 0.34 s | 11 KB | shot |
| `footstep_metal_3` | 0.36 s | 11 KB | shot |
| `footstep_metal_4` | 0.38 s | 12 KB | shot |
| `footstep_sprint_1` | 0.20 s | 6 KB | shot |
| `footstep_sprint_2` | 0.22 s | 7 KB | shot |
| `footstep_sprint_3` | 0.23 s | 7 KB | shot |
| `footstep_sprint_4` | 0.25 s | 8 KB | shot |
| `footstep_crouch_1` | 0.24 s | 8 KB | shot |
| `footstep_crouch_2` | 0.26 s | 8 KB | shot |
| `footstep_crouch_3` | 0.28 s | 9 KB | shot |
| `footstep_crouch_4` | 0.29 s | 9 KB | shot |
| `footstep_water_1` | 0.33 s | 10 KB | shot |
| `footstep_water_2` | 0.35 s | 11 KB | shot |
| `footstep_water_3` | 0.37 s | 12 KB | shot |
| `footstep_water_4` | 0.39 s | 12 KB | shot |

**Player / robot (6)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `player_gear_shift` | 0.50 s | 16 KB | shot |
| `player_servo_loop` | 4.00 s | 125 KB | **loop** |
| `robot_hurt` | 0.55 s | 17 KB | shot |
| `robot_stun` | 0.95 s | 30 KB | shot |
| `robot_death_powerdown` | 2.40 s | 75 KB | shot |
| `robot_reboot` | 1.40 s | 44 KB | shot |

**Items / lamp / use (12)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `item_pickup` | 0.30 s | 9 KB | shot |
| `item_equip` | 0.36 s | 11 KB | shot |
| `item_swap` | 0.30 s | 9 KB | shot |
| `item_drop` | 0.42 s | 13 KB | shot |
| `chest_lamp_on` | 0.32 s | 10 KB | shot |
| `chest_lamp_off` | 0.26 s | 8 KB | shot |
| `chest_lamp_flicker` | 0.56 s | 18 KB | shot |
| `battery_pack_use` | 0.95 s | 30 KB | shot |
| `stun_swing` | 0.34 s | 11 KB | shot |
| `stun_zap` | 0.65 s | 20 KB | shot |
| `motion_sensor_arm` | 0.55 s | 17 KB | shot |
| `motion_sensor_ping` | 0.85 s | 27 KB | shot |

**Walkie / radio (7)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `walkie_on` | 0.46 s | 14 KB | shot |
| `walkie_off` | 0.30 s | 9 KB | shot |
| `walkie_ptt_down` | 0.20 s | 6 KB | shot |
| `walkie_ptt_up` | 0.26 s | 8 KB | shot |
| `radio_static_loop` | 5.00 s | 156 KB | **loop** |
| `radio_squelch` | 0.42 s | 13 KB | shot |
| `radio_hijack_surge` | 1.20 s | 38 KB | shot |

**World / interactables / traps (23)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `keycard_swipe` | 0.46 s | 14 KB | shot |
| `keycard_denied` | 0.42 s | 13 KB | shot |
| `power_cell_insert` | 0.82 s | 26 KB | shot |
| `console_press` | 0.16 s | 5 KB | shot |
| `console_sync_confirm` | 0.62 s | 19 KB | shot |
| `console_error` | 0.46 s | 14 KB | shot |
| `cache_latch` | 0.36 s | 11 KB | shot |
| `cache_open` | 1.12 s | 35 KB | shot |
| `elevator_arrive` | 1.40 s | 44 KB | shot |
| `elevator_door_open` | 1.30 s | 41 KB | shot |
| `elevator_motor_loop` | 6.00 s | 188 KB | **loop** |
| `door_open` | 0.90 s | 28 KB | shot |
| `door_close` | 0.86 s | 27 KB | shot |
| `blast_door_slam` | 1.60 s | 50 KB | shot |
| `blast_door_release` | 1.10 s | 34 KB | shot |
| `blast_door_hack_progress` | 1.20 s | 38 KB | shot |
| `blast_door_override_done` | 1.05 s | 33 KB | shot |
| `tripwire_hum_loop` | 5.00 s | 156 KB | **loop** |
| `tripwire_alarm` | 1.30 s | 41 KB | shot |
| `tripwire_reset` | 0.50 s | 16 KB | shot |
| `vent_open` | 0.62 s | 19 KB | shot |
| `vent_gas_burst` | 1.50 s | 47 KB | shot |
| `vent_close` | 0.50 s | 16 KB | shot |

**Monsters (31)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `mimic_creak` | 0.85 s | 27 KB | shot |
| `mimic_lunge` | 0.72 s | 22 KB | shot |
| `mimic_hurt` | 0.55 s | 17 KB | shot |
| `mimic_stun` | 0.90 s | 28 KB | shot |
| `mimic_death` | 2.20 s | 69 KB | shot |
| `listener_gait_click_1` | 0.22 s | 7 KB | shot |
| `listener_gait_click_2` | 0.25 s | 8 KB | shot |
| `listener_sonar_pulse` | 1.60 s | 50 KB | shot |
| `listener_ear_twitch` | 0.36 s | 11 KB | shot |
| `listener_attack_swipe` | 0.46 s | 14 KB | shot |
| `listener_hurt` | 0.62 s | 19 KB | shot |
| `listener_stun` | 1.00 s | 31 KB | shot |
| `listener_death` | 2.00 s | 62 KB | shot |
| `listener_feed_rip` | 1.20 s | 38 KB | shot |
| `watcher_stalk_growl` | 1.45 s | 45 KB | shot |
| `watcher_attack_swipe` | 0.46 s | 14 KB | shot |
| `watcher_hurt` | 0.56 s | 18 KB | shot |
| `watcher_stun` | 0.90 s | 28 KB | shot |
| `watcher_death` | 2.10 s | 66 KB | shot |
| `lurker_skitter` | 0.72 s | 22 KB | shot |
| `lurker_hiss` | 0.82 s | 26 KB | shot |
| `lurker_attack_swipe` | 0.40 s | 12 KB | shot |
| `lurker_hurt` | 0.46 s | 14 KB | shot |
| `lurker_stun` | 0.82 s | 26 KB | shot |
| `lurker_death` | 1.55 s | 48 KB | shot |
| `gloam_wander_moan` | 1.85 s | 58 KB | shot |
| `gloam_stalk_whisper` | 1.10 s | 34 KB | shot |
| `gloam_attack` | 0.62 s | 19 KB | shot |
| `gloam_hurt` | 0.64 s | 20 KB | shot |
| `gloam_stun` | 0.95 s | 30 KB | shot |
| `gloam_death` | 2.30 s | 72 KB | shot |

**UI (8)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `ui_hover` | 0.09 s | 3 KB | shot |
| `ui_click` | 0.11 s | 3 KB | shot |
| `ui_confirm` | 0.30 s | 9 KB | shot |
| `ui_error` | 0.40 s | 12 KB | shot |
| `ui_modal_open` | 0.32 s | 10 KB | shot |
| `ui_modal_close` | 0.28 s | 9 KB | shot |
| `ui_typing_tick` | 0.07 s | 2 KB | shot |
| `ui_ready_confirm` | 0.72 s | 22 KB | shot |

**Ambience beds (14)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `amb_hub_hum_loop` | 8.00 s | 250 KB | **loop** |
| `amb_corridor_loop` | 8.00 s | 250 KB | **loop** |
| `amb_hero_drone_loop` | 10.00 s | 312 KB | **loop** |
| `amb_airlock_hum_loop` | 8.00 s | 250 KB | **loop** |
| `amb_electrical_buzz_loop` | 5.00 s | 156 KB | **loop** |
| `ghost_whisper_bed` | 8.00 s | 250 KB | **loop** |
| `gas_hiss_loop` | 6.00 s | 188 KB | **loop** |
| `amb_beacon_tick` | 0.28 s | 9 KB | shot |
| `amb_drip_1` | 0.50 s | 16 KB | shot |
| `amb_drip_2` | 0.62 s | 19 KB | shot |
| `amb_drip_3` | 0.56 s | 18 KB | shot |
| `amb_metal_groan_1` | 2.20 s | 69 KB | shot |
| `amb_metal_groan_2` | 2.50 s | 78 KB | shot |
| `amb_metal_groan_3` | 1.90 s | 59 KB | shot |

**Music beds (2)**

| Id | Duration | Size | Type |
|---|---:|---:|---|
| `amb_chase_tension_loop` | 8.00 s | 250 KB | **loop** |
| `amb_airlock_relief_loop` | 8.00 s | 250 KB | **loop** |

---

## 10. Previews (`assets/previews/`, 1440 × 810 Blender studio renders + 1280 × 720 Compatibility engine captures, low-key dark)

Regenerate everything with `blender -b --factory-startup -P tools/art/render_previews.py` (optionally `-- characters enemies items ...`). Renders use Cycles CPU, AgX, heavy darkness, one weak pool + dim teal/amber/red practical rims, wet floor/moss/puddle dressing, and finite haze only ahead of the camera.

| File | What it shows |
|---|---|
| `preview_characters.png` | 4 old autonomous recon-robot chassis paint variants & the 4 optic variants (field grey-blue/standard round lens, olive/split twin lenses, khaki/halo sensor slit + roof ring, oxide-red/veteran heavy brow + clustered optics + scar) with the **flush recessed caged chest headlamp**, stencils/hazard bands, exposed joints, wet studio floor, weak warm pool |
| `preview_operator_back.png` | rear three-quarter hero shot: two recon robots showing the **field-recorder / radio transmitter backpacks** (reel-to-reel tape bay, analog signal meter, cartridge slot, `R-07` + arrow stencils, hazard band, whip/stub antennas, side canisters, khaki webbing straps) and weathered armour, warm work-lamp pool + teal/amber rims |
| `preview_chassis_variants.png` | turnaround sheet of all three robot chassis variants (front + back/three-quarter pairs): recon (grey-blue, standard lens, twin-reel pack), Bulwark Mk II (olive, veteran cluster optics, broad shoulders/heavy boots, big reinforced twin-reel pack + aux canister/2 antennas), Searcher Mk III (khaki, halo ring/slit, narrow tall frame, single-reel pack + sensor canister + long whip antenna); chest lamps + recorder packs visible, warm work-lamp key pools + teal/amber rims |
| `preview_fp_view.png` | first-person robot viewmodel mock: steel/armour `fp_hand_r` gripper holding a primitive warm-lens hand torch (Expansion M1 removed `item_flashlight.glb`, so the preview torch is primitive cylinders/boxes) + `fp_hand_l` support gripper cradling it at camera framing (≈70° vertical FOV), dark tuned robot-hand palette (painted armour, ribbed flex bellows, amber band/khaki strap), warm lamp bounce against a dark bunker wall |
| `preview_enemies.png` | roster line-up (4 monsters + Mimic tell prop): **The Tympanum** blind Listener (left: blooming six-petal ear-drum dish, dark sinkhole aperture, concentric ridges, tuning-fork antennae, mantis forelimbs, glowing green throat sac, digitigrade talons), Mimic tell prop (floating cracked visor with staring eye, between Tympanum and Watcher), **sighted Watcher** (prominent glowing amber eyes + teal aux eyes, reduced sensory crests), **The Gloam** (centre-right: tall gaunt near-black hunched stalker, crown spines, dangling hooked claws, hanging rag strips, 7 pale cold eyes lit as if caught by the chest lamp) and **Lurker** (right: violet eye cluster) on the wet floor with dim teal/bile/violet rims |
| `preview_terminals.png` | retro-metal analogue consoles: terminal_hub, console_coop, supply_cache, terminal_vending, tripwire_emitter, override_panel under a single weak torch pool |
| `preview_airlock.png` | rusted freight-lift bay: elevator_arch + blast_door_frame/blast_door + override_panel (cast junction box, flip-up cover, caged amber bulb) + ceiling_light, dying pool, teal ring, red beacon |
| `preview_props.png` | locker_bank, desk_terminal (olive CRT desk + handset + lamp), server_rack (relay/tape rack), lab_tank (murky, specimen, algae), bunk_bed, crates a/b/c, barrel, pipe elbow, wall pipes, vent |
| `preview_hub.png` | hub_console_bank (three round-corner CRT monitors, tape bay, side relay racks), hub_signal_dish, hub_generator + recon-robot operator with recorder pack in a dim cavernous staging bunker (wall / side props only - the hub centre's ceiling-high mainframe is previewed in `preview_hub_round_computer.png`) |
| `preview_hub_round_computer.png` | tall 3/4 studio view (1440 × 810) of the ceiling-high round mainframe in a dark 5.0 m hub shell: circular console ring with four CRT terminals (green `Screen` glow, keys, handset, hazard bays), lower reel-to-reel tape bays + tube racks, stacked server spire with visible `MAINFRAME` / `CMD-07` nameplates, tape reel stacks, patch-bay cables, vented server doors and LED rows, dwarfed beneath the `CeilingJunction` flange meeting the ceiling; thick cable bundles draping from the tower over the ring to floor junction boxes/loops; low-key warm torch + cool key + teal/amber rims |
| `preview_items.png` | all **8 active pickup models** on a damp wall bench (Expansion M1 removed the handheld flashlight pickup) |
| `preview_corridor.png` | claustrophobic 2.3 m × 2.8 m corridor mock-up: ribbed bulkheads, low pipes, moss/puddles, failing lamp, factory silhouettes, flashlight cone, blind eyeless Tympanum Listener ahead (blooming ear dish), Lurker low |
| `preview_chest_lamp_cone.png` | 1280 × 720 Compatibility in-engine capture (Expansion M1): dark damp corridor lit by a chest lamp spot + `ArtFx.make_lamp_cone(12, 28)` at energy 1.6 — warm lens/housing hint, quiet dusty additive beam, ribs/pipes/dying amber lamp down the hall |
| `preview_enemies_corridor.png` | 1280 × 720 Compatibility in-engine capture in a dark facility corridor: The Tympanum blind Listener (foreground left: blooming ear-drum dish, tuning forks, green throat glow) and the sighted Watcher (behind right: glowing amber eyes) lit by the tight 22° chest lamp + ArtFx beam cone (real game session, HUD hidden) |
| `preview_gloam.png` | 1440 × 810 hero preview of **The Gloam** (`enemy_gloam.glb`, `tools/art/render_previews.py -- gloam`): the gaunt near-black stalker revealed under a tight 24° warm chest-lamp beam from chest height - hunched hump with spine ridge, rib nubs, crown crest, eye cluster (E_Gloam raised to 2.8), rag strips, dangling hooked claws, splayed talons - with a cold teal rim carving the silhouette and a faint amber kicker, dark wet studio floor |
| `preview_sound_pack.png` | 1600 × 1086 waveform contact sheet of the complete 133-sound pack (`tools/art/audio_sheet.py`, stdlib PNG; 12 × 12 tile grid): one tile per id in registry order (boot amber, footsteps blue - hard metal-clack walk/metal/sprint/crouch/water x4, with the steel-deck ring decay visible on the metal tiles, player orange, items lime, radio teal, world steel, monsters red, UI cyan, ambience green, music violet), bottom strip = category colour, white corner tick = loop-safe crossfaded loop |
| `preview_hero_rooms.png` | double-height hero-room mock-up: hero_reactor_turbine + hero_culture_tank_broken with recon-robot operator for scale, cold skylight shaft, red beacon |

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
- **Flashlight (chest-mounted on `operator_body.glb`):** the primary lamp node is **`operator_chest_lamp`** at root-space `(0.0, 1.37, -0.19)`; its lens front centre is local **`(0, 0, -0.035)`** = rest-pose root space **`(0, 1.37, -0.225)`**, facing −Z (flush recessed caged chest headlamp; chest plate front z ≈ −0.196). The old `operator_shoulder_lamp` node no longer exists in `operator_body.glb`; `ArtLibrary.chest_lamp_node(root)` checks `operator_chest_lamp` first and falls back to the legacy `operator_shoulder_lamp` name (lens `(-0.04, 0.08, -0.177)`) only if an old avatar asset is loaded. Attach the `SpotLight3D` with `ArtLibrary.attach_chest_flashlight(_art_root, _light)` — it reparents the light to the lamp node at the lens offset with identity rotation, so the beam follows torso turns/leans and the lens is the light origin. If no lamp node exists, keep the light on the avatar root / head pivot as today. When the flashlight is off, dim the lens: `ArtMaterials.restyle(_art_root, "LampLens", Color(1.0, 0.74, 0.44), 0.0, "emission")` (and back to `1.6` when on; `E_Warm` emitter dot 0.0–1.2). Keep `_light` energy modest (2.6–3.4, range 11–14 m, angle 27–29°). First-person: the local camera-mounted `SpotLight3D` on `PlayerController` stays the lighting source (same lens world position), while the avatar's chest lamp is hidden with the rest of `_body`. **Expansion M1 beam cone (soft/haze, optional):** `var cone := ArtFx.make_lamp_cone(range_m, angle_deg, Color(1.0, 0.86, 0.62)); chest_lamp.add_child(cone); ArtFx.set_lamp_cone_enabled(cone, on, 1.0 - 1.3)`; align it with the lamp axis (`-Z`), toggle it with the flashlight (`ArtFx.set_lamp_cone_enabled(cone, on, energy)`), call `ArtFx.update_lamp_cone(cone, range_m, angle_deg)` if range/angle change, and keep it on layer 2 (default) so it never blocks gameplay raycasts. It is purely visual — never parent collision to it.
- **First-person viewmodel hand (local player, `PlayerController` / `PlayerAvatar`):** add `ArtLibrary.fp_hand("r")` (and optionally `"l"`) as a child of the local `Camera3D` (or the avatar's camera rig) with `position = FP_HAND_R_CAMERA_POS (0.24, -0.24, -0.38)` and `rotation = Vector3(0.04, 0.16, -0.10)`; tint the painted cast armour shell/plates with `ArtLibrary.tint_operator(hand, suit_color)` (or restyle `VM_HAND_PALETTE` keys `Suit_Base`, `Suit_Dark`, `M_Steel_Light`, `M_Steel`, `M_Steel_Dark`, `M_Rubber`, `M_Amber`, `M_Khaki`, `M_Bare`, `M_Rust`, `M_Rust_Dark`). The hand's origin is the palm/grip centre, so any active held item (`ArtLibrary.item_model("power_cell")`, `item_stun_baton`, `item_motion_sensor`, …) can be added as a child of the hand (nudged forward ~`(0, 0, -0.05)`; long axis along −Z; a primitive hand torch or an active pickup at scale ≈1.15 fits the grip bore — `item_flashlight` art was removed in M1 and `item_model("flashlight")` returns `null`). Show the hand only for the local living player, hide it when first-person body is hidden by menus/death, lower it slightly while crouching/sprinting (`position.y -= 0.05…0.08`, extra roll), and keep `cast_shadow = OFF` on the hand + held item. Keep the primitive `PlayerAvatar` fallback when `fp_hand_r` is missing.
- Radio indicator: keep the existing `RadioLed` sphere or use `ArtMaterials.restyle(_art_root, "E_Cyan", Color(0.36, 0.82, 0.34), 1.2, "both")` on the pack LED for transmit feedback; leave nameplate `Label3D` unchanged.
- **Do not** edit `ArtMaterials.find_material(root, "Suit_Base")` on a pristine avatar: glTF materials are shared across all instances, so that would recolour every player and the Mimic. `tint_operator / configure_operator / set_operator_visor / restyle` are instance-local (per-avatar overrides); `restyle(..., shared = true)` is the explicit shared opt-in.
- Chassis variants: use `ArtLibrary.operator_model(chassis)` / `operator_model_id(chassis)` (keys `recon` / `bulwark` / `searcher`, unknown -> recon) instead of hard-coding `model("operator_body")`; every helper (`tint_operator`, `configure_operator`, `set_operator_visor`, `chest_lamp_node`, `chest_lamp_lens_local`, `attach_chest_flashlight`) works unchanged because part node names and the chest lamp pivot/lens coordinates are identical across variants. Fallback: if the chosen operator GLB is null, run exactly today's primitive code path.

**`scripts/enemies/mimic_enemy.gd`** — already copies `PlayerAvatar`; nothing extra required. Optional tell: on radio hijack / glitch states, spawn `ArtLibrary.model("mimic_tell_eye")` scaled ≈0.55–0.7 hovering ~0.12 m in front of the visor for 0.4–0.8 s (or as a floor prop near ambush spots), pulse `MimicTell_Eye` via `ArtMaterials.restyle(tell, "Eye_Violet", Color(0.58, 0.28, 0.78), 2.0, "both")`. The eye/iris are dim by default (`Eye_Violet` 1.75 energy).

**`scripts/items/world_item.gd` (`WorldItem`)**
- In `_build_visuals()` (around line 435): `var art := ArtLibrary.item_model(item_id)`; if non-null, parent it to `_visual_root` (or a child pivot), scale up slightly if needed for legibility (models are already 1.3–1.6× real scale at 0.2–0.55 m), keep `_visual_root` spin/bob; the primitive colored box/icon becomes the fallback only. Each model already carries an emissive accent (battery bars, power cell plasma, radio LED, sensor radar, research core, baton arcs, keycard strip; the handheld flashlight pickup art was removed in M1) — do not add another halo. Keep the existing `Area3D`/collision and label.
- The library maps the 8 active `ItemDatabase` ids: `walkie_talkie → item_walkie_talkie`, `battery_pack → item_battery_pack`, `power_cell → item_power_cell`, `keycard → item_keycard`, `stun_baton → item_stun_baton`, `motion_sensor → item_motion_sensor`, `research_data → item_research_data`, `scrap → item_scrap` (via `ArtLibrary.item_model(item_id)`). Expansion M1 removed `item_flashlight.glb`, so `flashlight`/`item_flashlight` has no GLB and `item_model("flashlight")` returns `null`; use the held primitive torch / chest lamp art for the light.
- Do **not** change `ItemDatabase` colors/semantics.

### 11.2 EnemiesAndTrapsAgent — Listener, Lurker, traps

**`scripts/enemies/listener_enemy.gd`**
- In `_build_visuals(root)` replace the primitive cylinders/boxes with `var art := ArtLibrary.model("enemy_listener")`; add to `root`; if null keep primitives. The class already rotates `_visual_root.rotation.x` for the attack lunge — keep using `_visual_root`.
- Parts: `Listener_Body`, `Listener_Claws`, `Listener_Ears`, `Listener_SonarGlow` (Expansion M1 blind redesign: no eye nodes or eye materials; `Listener_SonarGlow` is `E_Bio_Green` only - ear-cup cores, disc tracts, frill veins and the throat gland). Suggested life: in `_process`, scale `Listener_Ears`/`Listener_SonarGlow` around 1.0 ± 0.04·sin(t·2.1) while investigating, ±0.08 in chase (pivot is the ear-hub centre); pulse `Listener_SonarGlow` material `E_Bio_Green` via `ArtMaterials.restyle(art, "E_Bio_Green", Color(0.40, 0.82, 0.36), energy, "emission")` emission 1.1–2.0 (instance-local — two Listeners pulse independently; mutating `find_material()` on a pristine instance would share the material between all Listeners); on stun lower both (~0.9) and on death hide the nodes / stop. Keep all AI logic untouched. Keep the enemy `CollisionShape3D` and collision layers as they are.
- Existing `_rpc` state flags work unchanged.

**`enemy_watcher.glb` (Expansion M1, sighted hunter - integration pending in Enemies agent)**
- New model `enemy_watcher.glb` (old eyed/ear-fan Listener geometry reused and rebuilt): `ArtLibrary.model("enemy_watcher")`; nodes `Watcher_Body`, `Watcher_Claws`, `Watcher_Eyes` (eye/face cluster pivot `(0.0, 1.757, -0.509)`). Primary glow material `E_Gaze_Amber` on `Watcher_Eyes` (amber globes + glints), `E_Cyan` teal auxiliary eyes, `Eye_Dark` pupils; body keeps `Flesh_Pale`, `Bone`, `Membrane`, `E_Bio_Green` cores, `Chitin_Dark`, `Claw`. Suggested sighted-stalker behaviour: pulse `E_Gaze_Amber` emission 2.0-3.2 via `ArtMaterials.restyle(art, "E_Gaze_Amber", Color(1.0, 0.58, 0.16), energy, "emission")` (instance-local), optionally scale `Watcher_Eyes` 1.0-1.06 when tracking/locking on. If the model is missing, fall back to primitives or the Listener art.

**`scripts/enemies/lurker_enemy.gd`**
- Same swap in `_build_visuals(root)`: `ArtLibrary.model("enemy_lurker")` added to `_visual_root`; fallback when null. Nodes `Lurker_Body`, `Lurker_EyeCluster` (pivot at the eye cluster). Pulse `Eye_Violet` emission (1.4–2.4) with `ArtMaterials.restyle(art, "Eye_Violet", Color(0.56, 0.26, 0.76), energy, "emission")` (instance-local, so two Lurkers pulse independently) and scale `Lurker_EyeCluster` 1.0–1.08 when in chase/ambush, shrink/flicker when observed/hiding (existing hidden logic still toggles `_visual_root.visible`). The old lunge rotation on `_visual_root.rotation.x` remains valid.

**`enemy_gloam.glb` (Milestone 6.5 roster expansion - The Gloam, integration pending in Enemies agent)**
- Load `var art := ArtLibrary.model("enemy_gloam")` and add it under `_visual_root` (fallback to primitives when null). Parts via `ArtLibrary.find_part(art, "<name>")` / `extract_parts`: `Gloam_Body` (root, origin at feet), `Gloam_Head` (neck pivot `(0, 1.620, -0.335)`), `Gloam_Eyes` (pivot `(0, 1.935, -0.705)`, E_Gloam only), `Gloam_Rags` (pivot `(0, 1.860, -0.060)`), `Gloam_Leg_L/R` (hip `(∓0.140, 1.045, 0.000)`) -> `Gloam_Shin_L/R` (knee `(∓0.070, 0.590, -0.210)`), `Gloam_Arm_L/R` (shoulder `(∓0.300, 1.800, -0.220)`) -> `Gloam_Forearm_L/R` (elbow `(∓0.455, 1.310, -0.290)`) -> `Gloam_Claw_L/R` (wrist `(∓0.470, 0.800, -0.470)`). Rest pose faces −Z; use the slow gait (`RigAnimator.step_swing/step_lift/bob` at low speed, long stride ~1.5 m) and subtle `Gloam_Head`/`Gloam_Rags`/`Gloam_Claw_*` sway.
- **Dark blend (do not light it up permanently):** the GLB is authored near-black on purpose - imported albedo display values 0.07–0.12 (`Gloam_Hide` #171a1c … `Gloam_Bone` #14191d), hides roughness 0.96–0.99, and the ONLY emissive material is `E_Gloam` at 0.15 base energy. Under the facility ambient (~0.004–0.016) with the lamp off it is effectively a silhouette; keep it that way and never add a Light3D to the enemy.
- **Per-instance materials / lit reveal:** copy/restyle materials on the instance only (same pattern as the other enemies: duplicate the material or use `ArtMaterials.restyle(art, name, color, energy, mode)` / `ArtMaterials.find_material(art, name)` - never mutate the shared cached GLB materials). **E_Gloam** (`ArtMaterials.find_material(art, "E_Gloam")`, or localize from `Gloam_Eyes`): raise `emission_energy_multiplier` from **0.15** toward **~2.8** while the chest-lamp SpotLight3D (22°) illuminates the creature / it is inside the reveal cone, and relax back to 0.15 (or 0.0 in total darkness) when unlit; optionally tint `emission` toward warm amber `(0.95, 0.80, 0.55)`. For an extra lit read, per-instance raise `Gloam_Hide` / `Gloam_Bone` albedo slightly toward mid-grey (e.g. 0.16–0.22 display) only while revealed, or rely on the lamp's diffuse light.
- **Audio (6 new monster one-shots, category `monsters`, bus `SFX`, suggested trim -5 dB, none loop-safe):** `gloam_wander_moan` (1.85 s low hollow moan, slow wander), `gloam_stalk_whisper` (1.10 s dry dragging whisper/rasp, stalking), `gloam_attack` (0.62 s heavy claw swipe + airy growl), `gloam_hurt` (0.64 s dark wet grunt), `gloam_stun` (0.95 s choked hiss/daze), `gloam_death` (2.30 s long exhale / collapse into dust). Trigger with `ArtAudio.play_spatial(self, "gloam_attack", global_position, -2.0, 1.0, 24.0, 4.0)` (or `-5.0` + `default_volume_db`).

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
- **Hub centre mainframe (Expansion M1):** the old sci-fi central pedestal + glowing rings are replaced by `ArtLibrary.model("hub_round_computer")` (dynamic load, keep primitive/empty fallback if null). Origin = floor centre on the hub centre, 4-fold radial layout so any yaw reads correctly; circular console ring outer radius 2.60 m (desk top 1.08 m, four outward CRT terminals with pivots at r 2.02 m at 45°/135°/225°/315°), central mainframe spire rises to the ceiling with `CeilingJunction` flange top at z = 5.00 m (matches the 5.0 m hub interior — align the hub centre to the ceiling), floor cable loops/junction boxes stay within radius ~3.05 m (bounds 6.09 × 5.00 × 6.09 m). **No collision in the GLB** — Level adds the tall circular column/ceiling-clearance collider (~r 2.6–2.7 m at desk height, narrower column above, or a simple 2.6 m radius cylinder as needed). Dim only: `Screen`, `E_Teal`, `E_Warm`, `E_Amber`, `E_Green`, `E_Red` (restyle per instance via `ArtMaterials.restyle(model, "Screen", accent, 0.9, "both")`, `E_Teal`/`E_Warm` for tubes/tape glow; never add `E_Cyan` strips). Suggested ambience: keep the hub dim; let the CRT `Screen` + warm tube glow + a weak pool carry the centre.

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

### 11.6 UIAndStoryAgent - IntroCutscene boot audio integration

The first-launch intro cutscene can drive the old recon-robot / terminal power-up with `ArtAudio` (no autoload, no project settings changes needed). Suggested sequence against the ~3.2 s camera rise: `boot_relay_click` at the power switch -> `boot_psu_hum` (loop with fade-in) -> `boot_fan_spinup` -> `boot_crt_degauss` at the monitor flash -> `boot_drive_seek` / `boot_tape_rewind` while the robot/terminal boots -> `boot_post_beep` on the boot screen -> `boot_static_bed` (loop, quiet) + `boot_uplink_chirp` when Surface Command connects -> `boot_servo_stand` on the robot stand-up camera rise (~3.2 s; its two clunks sit at 0.04 s and 2.02 s). One-shots auto-free on finish; loop players returned by `play_loop` are owned by the cutscene (`queue_free()` on skip/end or fade `volume_db` with a Tween). All helpers tolerate null parents, a player outside the tree and headless/dummy audio drivers, and `ArtAudio.stream("missing")` returns null. Keep loop volumes around -8 to -12 dB and one-shots around -3 to -8 dB; files are already peak-normalised to -4..-6 dBFS.

---

## 12. Regeneration Pipeline (`tools/art/`)

```powershell
$blender = "C:\Users\maxth\AppData\Local\Temp\opencode\blender42\blender-4.2.3-windows-x64\blender.exe"
# 1) (re)build all 46 GLBs + manifest  (~12 s)
& $blender -b --factory-startup -P tools/art/build_all.py                # or: -- operator enemies listener watcher gloam facility hub hub_round heroes fp_hand items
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
| `lib_art.py` | Blender helper library: bunker palette, beveled boxes / cylinders / spheres / tori / Catmull-Rom tubes / prisms, weathering helpers (`add_moss`, `add_clump`, `add_puddle`, `add_streak`), pivots, **glTF hierarchy helpers** (`parent_to(child, parent)`, `add_group(name, pivot)` empty group nodes, `set_orient(name, rot_z)` node basis rotation), GLB export (+ `_fix_low_emissive_strength`: sub-1 emission strengths are re-exported as full-colour `emissiveFactor` + `KHR_materials_emissive_strength` so Godot imports them as `emission_energy_multiplier`, e.g. `E_Gloam` 0.15), stats & manifest merge (per-node `kind`, `parent`, `children`, `pivot_godot` (world), `orient_z_deg`, `subtree_tris`, `subtree_bounds_godot_*`). |
| `assets_operator.py` | `operator_body` recon robot: 13 legacy root parts + child bones `operator_shin_l/r` (knee) under `operator_leg_l/r` and `operator_forearm_l/r` (elbow) under `operator_arm_l/r` (17 nodes). |
| `assets_operator_variants.py` | `operator_body_bulwark` (Bulwark Mk II heavy frame) + `operator_body_searcher` (Searcher Mk III scout frame) built from the recon parts with variant proportions/extras; keep all 13 node names + exact chest lamp pivot/lens. Added to `build_all.MODULES` as `operator_variants`. |
| `assets_enemies.py` | `enemy_lurker` (14-node articulated rig: `Lurker_Body` → `Lurker_Leg_FL/FR/RL/RR` → `Lurker_Shin_FL/FR/RL/RR`, `Lurker_Mandible_L/R`, `Lurker_Pedipalp_L/R`; `Lurker_EyeCluster`) + `mimic_tell_eye` (the old eyed Listener lives on as `assets_watcher.py`; the blind Listener is built by `assets_listener.py`). |
| `assets_watcher.py` | `enemy_watcher` (The Watcher, sighted hunter reused from the old eyed/ear-fan Listener geometry: leaner upright stalker pose, reduced sensory crests, prominent amber `E_Gaze_Amber` eyes + teal `E_Cyan` aux eyes + `Eye_Dark` pupils; articulated 16-node hierarchy: `Watcher_Body` → `Watcher_Head` → `Watcher_Eyes`/`Watcher_Ear_L/R`; `Watcher_Leg_L/R` → `Watcher_Shin_L/R`; `Watcher_Claws` group → `Watcher_Arm_L/R` → `Watcher_Forearm_L/R` → `Watcher_Claw_L/R`). Added to `build_all.MODULES` as `watcher`. |
| `assets_gloam.py` | `enemy_gloam` - **The Gloam**, original darkness stalker (tall hunched near-black hide stalker, 14 articulated nodes `Gloam_Body` -> `Gloam_Head` -> `Gloam_Eyes`, `Gloam_Rags`, `Gloam_Leg/Shin`, `Gloam_Arm/Forearm/Claw`; own near-black palette + E_Gloam dim 0.15 base emission; 15,610 tris, 322 KB). Added to `build_all.MODULES` as `gloam`. |
| `assets_listener.py` | `enemy_listener` - **The Tympanum**, original non-humanoid blind acoustic predator (blooming ear-drum dish of six cupped auricle petals + dark sinkhole aperture + asymmetrical tuning-fork antennae, keeled `Chitin_Dark` carapace, throat sonar sac, reverse-jointed digitigrade hind legs with talons, whip tail with club/rattle/spines, two pairs of folded mantis forelimbs; no eyes). 17-node rig: `Listener_Body` → `Listener_Tail`, `Listener_Hind_L/R` → `Listener_Shin_L/R`, `Listener_Claws` group → `Listener_Forelimb_UL/UR/LL/LR` → `Listener_Forearm_UL/UR/LL/LR`; root `Listener_Ears` + `Listener_SonarGlow`. Added to `build_all.MODULES` as `listener`. |
| `assets_facility.py` | 22 facility/hub-kit models (the 7 retro-metal terminal/console/cache/rack/desk builders are delegated to `assets_old_hw.py`). |
| `assets_hub.py` | `hub_signal_dish`, `hub_generator`; `hub_console_bank` is delegated to `assets_old_hw.py`. |
| `assets_hub_round.py` | `hub_round_computer` - 5.0 m ceiling-high round old-military mainframe / server centrepiece (circular console ring + 4 CRT terminals, stacked tape/patch/relay spire `Core_Spire`, `CeilingJunction`, `CableTrunk` ceiling-to-floor cable drops/loops, 12 articulated reels `TapeReel_0..11` under `Core_TapeBay`/`Core_Spire`). Added to `build_all.MODULES` as `hub_round`. |
| `old_hw.py` | Reusable 1970s–80s analogue hardware helpers: thick-bezel CRT (dark glass + `Screen` + dim text rows), analog gauge, guarded bat toggle, bakelite knob, indicator lamp, 7-segment read-out, louver panel, grab/side handles, keycap bank, tape reel, telephone handset + coiled cord, rivet helpers, faux stencil lettering. |
| `assets_old_hw.py` | Builders for the 8 retro-metal machines: `terminal_hub`, `terminal_vending`, `console_coop`, `supply_cache`, `override_panel`, `hub_console_bank`, `desk_terminal`, `server_rack`. Keeps node names, pivots and runtime material names; adds GLB-only `M_Gunmetal`, `M_Gunmetal_Light`, `M_Olive_Drab` in `lib_art.PALETTE`. |
| `assets_heroes.py` | `hero_reactor_turbine`, `hero_culture_tank_broken`. |
| `assets_fp_hand.py` | `fp_hand_r`, `fp_hand_l` first-person viewmodel hands (glove + armoured sleeve, origin at grip centre). |
| `assets_items.py` | 8 active `item_*` pickups (Expansion M1 removed the handheld flashlight item `item_flashlight`). |
| `build_all.py` | Orchestrates module builds, exports to `assets/models/`, updates `tools/art/asset_manifest.json`. |
| `build_textures.py` | numpy tileable texture generator + minimal PNG encoder. |
| `build_icons.py` | Generates the 22 SVG icon sources. |
| `render_previews.py` | Cycles studio preview scenes (dark/low-key). |
| `audio_dsp.py` | Python stdlib-only DSP helpers for the sound pack (16 kHz mono PCM16 finish / finish_loop, tone/noise/click/thud/ring/sweep/whoosh/buzz/growl/chitter/wet-rip layers, WAV writer). |
| `audio_boot.py` | The 10 boot/intro sound generators (unchanged ids; `boot_psu_hum` + `boot_static_bed` are crossfaded 4 s loops). |
| `audio_sfx.py` | Gameplay sound generators: footsteps x20 (walk / metal / sprint / crouch / water x4 - hard metal-clack robot boots: snap + dense steel-plate ring on metal, crisp short concrete clack, dry grit, wet puddle steps, no thuds/booms), player/robot x6, items/lamp x12, walkie/radio x7, world/traps x23, monsters x31 (Mimic 5, Tympanum 9, Watcher 5, Lurker 6, Gloam 6), UI x8. |
| `audio_sheet.py` | Stdlib-only PNG waveform contact sheet of the 133-sound pack (12 x 12 tile grid, 1600 x 1086) -> `assets/previews/preview_sound_pack.png` (called from `build_audio.py`). |
| `audio_ambience.py` | Ambience beds x7 loops (ventilation dead: the 5 in-game loops `amb_hub_hum_loop`, `amb_corridor_loop`, `amb_hero_drone_loop`, `amb_airlock_hum_loop`, `amb_airlock_relief_loop` are pure electrical/tonal/metal-tick synthesis with no fan/air/hiss/noise layers), music loops x2 (`amb_chase_tension_loop`, `amb_airlock_relief_loop`), environmental one-shots (beacon tick, drips, metal groans). |
| `build_audio.py` | Orchestrator for the complete 133-WAV sound pack: registry, WAV writer, orphan pruning, peak/RMS/loop-flag checks + level report (stdlib only; `python tools/art/build_audio.py`). |
| `asset_manifest.json` | Machine-readable inventory: per-asset tris, verts, per-node pivots/bounds/materials, size bytes. `merge_manifest()` only adds/updates ids - if an asset is ever deleted, prune its key from the manifest too (as done for `item_flashlight` in M1). |

Runtime audio helper: `scripts/art/audio_library.gd` (`class_name ArtAudio`) - registry + playback for the complete 133-WAV sound pack in `assets/audio/`: `SOUND_IDS`, `LOOP_SAFE_IDS`, `ids()`, `loop_safe_ids()`, `normalize_id()`, `has_sound()`, `stream()`, `is_loop_safe()`/`is_loop()`, `category()`, `category_ids()`, `bus_for()`, `resolve_bus()`, `default_volume_db()`, `play_one_shot()`, `play_loop()`, `play_spatial()`, `variation_id()`, `random_variation()`, `clear_cache()`; routes sounds to the `UI`/`Music`/`Ambience`/`Radio`/`SFX` buses (see §8.5, §9.3; covered by `tests/test_art.gd::test_audio_pack` + `test_footsteps_audio`).

Runtime FX helper (Expansion M1): `scripts/art/fx_library.gd` (`class_name ArtFx`) + `scripts/art/shaders/chest_lamp_cone.gdshader` - soft additive chest-lamp beam cone (`make_lamp_cone`, `set_lamp_cone_enabled`, `update_lamp_cone`, `is_lamp_cone`; covered by `tests/test_art.gd::test_fx_lamp_cone`).

Runtime rig-animation helper (Milestone 6.5 Phase A): `scripts/art/rig_animator.gd` (`class_name RigAnimator`, ref-counted static math only) - distance-driven gait phase, leg swing/lift, bob, weight shift, turn lean, idle breath, footstep crossing count and frame-rate independent damp/crouch easing (§8.7; covered by `tests/test_art.gd::test_rig_animator`; rig/hierarchy checks in `tests/test_art.gd::test_articulated_rigs`).

Runtime support added in Phase 2: `scripts/art/atmosphere.gd` (`ArtAtmosphere` — environment presets, CRT/hallucination overlays, deterministic `flicker_multiplier` / `make_flicker_state` / `update_flicker_state`, dim practical-light presets; covered by `tests/test_art.gd::test_atmosphere_helpers`). No asset ids, paths, node names, pivots or materials changed in Phase 2.

Reproducible, CPU-only, no external image assets; commit only the scripts, GLBs, textures, icons, fonts + OFL licenses, previews and manifest. No Blender binaries, `.blend`, zips or caches live in the repo.

---

## 13. Known Limitations & Recommended Integration-Phase Work

1. **No skeletal / skin animation.** All models are rigid named nodes; Milestone 6.5 Phase A added parent/child joint hierarchies to the operator chassis (`operator_shin_l/r`, `operator_forearm_l/r`), Tympanum (`Listener_Tail`, `Listener_Hind/Shin`, `Listener_Forelimb/Forearm`), Watcher (`Watcher_Head/Ear_Eyes`, `Watcher_Leg/Shin`, `Watcher_Arm/Forearm/Claw`), Lurker (`Lurker_Leg/Shin`, `Lurker_Mandible`, `Lurker_Pedipalp`) and The Gloam (`Gloam_Head/Eyes/Rags`, `Gloam_Leg/Shin`, `Gloam_Arm/Forearm/Claw`) plus movable prop nodes (blast-door bolts, tripwire rotor/lens, vent louvers, elevator ring/beacons, mainframe tape reels, dish rotor, generator flywheels, cache lid). Gameplay/Enemies/Level animate these via node transforms; `RigAnimator` (§8.7) supplies deterministic gait math. The existing `_visual_root.rotation.x` lunges keep working; no glTF animation clips are exported.
2. **Operator first-person view** hides the whole `_body` as before; the GLB body is intended for remote proxies, Mimic and menus/spectator views. No separate first-person arms model was produced.
3. **Materials from GLB import are per-file** — tinting `Suit_Base` etc. affects only that avatar instance (good for 8 players); use the helpers rather than global material lookups.
4. **Moss/puddle geometry adds overhang** to model AABBs (see inventory bounds); place props by their documented footprint/origin rather than raw AABB. Puddle/slime polygons use alpha-blended materials and should sit just above the floor (y ≈ 0.004–0.03 in the GLBs) to avoid z-fighting if floors use overlapping planes.
5. **Blast door width vs narrow corridors.** `blast_door` (3.0 m) / `blast_door_frame` (2.6 m clear opening) are sized for wide leaf-room doorways or scaled ~0.82 for 2.3 m corridors; decide in Phase 2 whether to treat them as scaled corridor doors or room-side leaves. `elevator_arch` already fits 2.3 m corridors (opening 2.0 × 2.25 m).
6. **Shader compilation in Compatibility renderer** was not exercised on a GPU in this headless environment; all four shaders load and instantiate in Godot 4.3 headless (`chest_lamp_cone.gdshader` was additionally smoke-tested in a windowed Compatibility corridor capture, `preview_chest_lamp_cone.png`), but the Lead/UI agent should confirm the screen-texture hallucination effect and triplanar shader visually in a windowed run and keep the `null`/fallback path (`ArtMaterials.*` StandardMaterial3D alternatives).
7. **Hallucination shader** is a full-screen canvas post effect using `hint_screen_texture`; on weak GPUs prefer the StandardMaterial3D/HUD-overlay path during normal play and enable it only while hallucinating.
8. **No collision shapes on GLB assets** — collisions remain the runtime geometry per ROADMAP guardrails; landmarks (`hero_*`) are non-colliding silhouettes and need separate blockers if they sit inside walkable areas.
9. **Textures are stylised procedural noise**, not scanned PBR; roughness/metallic maps exist only for the wet floor (ORM). Additional normal maps were intentionally skipped to keep the pack small and self-contained.
10. **Blender emission strengths** were tuned so the assets read well in dark Godot scenes (≤ 2.2, except the Watcher's amber eye glow `E_Gaze_Amber` at 2.6); if the project enables strong glow, raise `glow_hdr_threshold` rather than emission energies.
11. **Recommended next steps:** integrate operator + items + enemies first (highest visual payoff, localized changes), then terminal/cache/elevator/blast-door swaps, then world-space triplanar wall/floor materials + corridor narrowing + hero rooms (biggest level change, needs generator edits), then UI theme pass, finishing with a windowed visual sanity run and updates to `README.md`/`ROADMAP.md` by the Lead.

---

## 14. Milestone 6.5 Placeholder Audit (final pass)

**Result:** normal play uses authored Blender models, the full original synthesized audio pack, styled CRT UI and articulated procedural animation across every system. No lorem/TODO/placeholder strings, generic synthesized trap beeps/hiss/slam, floating world tags or shipped fallback primitives remain in the normal presentation path.

### 14.1 Visuals & models
- **46 GLBs** cover all normal-play actors and props: 3 articulated robot chassis (`operator_body`, `_bulwark`, `_searcher` with `operator_shin_*`/`operator_forearm_*` children), five monster presentations (**Tympanum Listener**, **Watcher**, **Lurker**, **Gloam**, Mimic tell eye), 8 field-item models (the removed handheld flashlight has no model/item), `hub_round_computer`, `hub_signal_dish`, `hub_generator`, `elevator_arch`, `supply_cache`, `blast_door`/`blast_door_frame`, `tripwire_emitter`, `vent_grate`, terminals/vending/override/co-op console, racks, lockers, bunker props, hero-room landmarks and first-person gripper hands.
- **Rig/parts:** every creature, robot and mechanism that moves has named child nodes with joint pivots exported in `tools/art/asset_manifest.json`; animation is procedural (`scripts/art/rig_animator.gd` + runtime pose transforms), there are no skeletal clips to go missing.
- **Accepted runtime geometry (not placeholders):** level shell/collision boxes and corridor/room construction, effect geometry (additive chest-lamp cone, laser-tripwire beam, sparks, hallucination particles, beacon rings, HUD/UI controls and panels, menu CRT visuals), and **fallback-only** primitive builders inside scripts that activate only when a GLB is absent or fails to load (never in the shipped pack; covered by `tests/test_gameplay.gd`, `tests/test_enemies.gd`, `tests/test_level.gd`).
- **World text policy:** zero Label3D in the facility; only Hub (23) and Airlock (9) console/mainframe/status tags plus environmental wall signage remain. Enemy/player/Mimic/item/co-op-console/cache/elevator/trap labels are gone; HUD prompts, subtitles, notifications and the Field Manual carry all guidance.

### 14.2 Audio
- **133 WAVs / 133 registry IDs** (`assets/audio/`, `tools/art/build_audio.py` + `audio_*.py`, 16 kHz mono PCM16, 15 loop-safe beds, ~5.8 MB / 5899 KB, 188.6 s) with `ArtAudio` bus/category routing (`Master` limiter ? Music/Ambience/SFX/UI/Voice ? VOIP/Radio).
- **All but 3 of the 133 IDs are referenced by gameplay code** (player/items, network radio/PTT cues, level ambience/events, UI, all five monsters, all three traps including loop beds, hallucination whisper bed, boot/Intro cutscene; footsteps resolve dynamically per surface/speed via `footstep_<surface>_<n>`, including the new `footstep_water_1..4` puddle set). The remaining **3 are explicit reserve cues**: `console_error` (no clean broadcast failure path; UI owns its own error cue), `door_close` (no closing auto-door mechanism), `amb_chase_tension_loop` (chase tension uses monster audio/watcher cues; no global tension bed wired yet). They are valid, tested assets kept for future hooks.
- **Dead ventilation (in-game ambience):** the five in-game ambience loops (`amb_hub_hum_loop`, `amb_corridor_loop`, `amb_hero_drone_loop`, `amb_airlock_hum_loop`, `amb_airlock_relief_loop`) were rebuilt with **no fan/air/hiss/noise layers** - pure electrical mains hum, dry sub drones, glassy partials, a warm pad and sparse tonal metallic ticks/relays; `boot_fan_spinup` (boot-only, IntroCutscene) is the only fan-related sound left. See 14.7.
- **No legacy procedural trap audio remains:** the old synthesized tripwire beep, vent hiss, and blast-door slam/creak streams were removed from `scripts/traps/` along with their builders; traps now play only `ArtAudio` cues via `ActorSfx`. The Radio bus receives its HighPass ? Distortion ? LowPass walkie DSP when `VoiceService` initializes (idempotent with the pre-defined bus layout).
- **Voice cloning / custom speech model:** intentionally out of scope for the playtest build (deferred to Expansion M2); no placeholder TTS audio is shipped.

### 14.3 UI / copy / motion
- UI suite 1,017 checks; no filler icons/previews or placeholder text. 8-item hotbar icon map (no flashlight item), `F chest lamp`, `chassis` copy fixes, plain green borderless typewriter text with blinking cursor, CRT modal transitions, subtle hotbar/battery/radio pulses; all SFX routed through the UI bus and restricted to the 8 `ui_*` IDs.

### 14.4 Evidence
- `tests/test_art.gd`: 4,449 checks (46 models + rigs + dark Gloam palette + 133 WAVs incl. hard metal-clack footsteps + dead-ventilation ambience checks + previews + docs).
- Full pipeline (`tools/check.ps1`): runner, solo probe, MP probe and boot smoke green; domain suites: gameplay 877, UI/save 1,045, voice 570 standalone / 441 sync, enemies 550 unit + 63 facility, level 8,147, net suite all checks passed.
- Previews refreshed in `assets/previews/` (`preview_enemies.png` 4-monster lineup, `preview_gloam.png`, `preview_sound_pack.png`, etc.); gallery `screenshots/index.html` refreshed to 43 images including true-black lamp-off corridors and the Gloam render.

### 14.5 Post-6.5 follow-up audit (HUD declutter, in-world screens, lamp dimming, console physics)
- **HUD:** old top-left instruction plate, top-right resources panel and bottom-left bars/controls hint removed; top-left chassis body damage diagram (`HUDRoot/BodyStatus`, 5 visual states, reads health only) + contextual stamina bar (hidden when full/unused, fades 3 s after full; 200x5 px, no numbers). UI suite 1,017. All UI audio still restricted to the 8 `ui_*` IDs.
- **In-world screens replace moved info:** `HubBriefingScreen` (7.0x1.84 m CRT, 6 labels: controls + mission), `HubResourceBoard` (3.4x1.84 m, 4 labels) and `AirlockResourceScreen` (2.15x1.60 m, 4 labels) built from `info_screens.gd` + `info_screen_link.gd`; live Research/Scrap/Core Data from `GameSession.economy_changed` + `NetworkManager.profile_updated`. Label policy: Hub **33**, facility **0**, Airlock **13**.
- **Chest-lamp battery visualization:** no HUD battery bar; lamp light energy, additive cone strength and lens/warm emissives scale with `pow(battery_ratio, 0.85)` on local players, remote proxies (`PlayerController.apply_remote_state` -> `PlayerAvatar.set_lamp_power`) and disguised Mimics (copied target battery ratio via disguise payload + `"lamp"` event `power`). Full at 100%, off/dark at 0%; light range/angle unchanged.
- **Console physics:** every console/terminal/cache now has a child `StaticBody3D` `SolidBody` with `collision_layer = COLLISION_WORLD | COLLISION_INTERACT` (3), `collision_mask = 0`, and a fitted `BoxShape3D` `SolidShape`; players/enemies are blocked while the interaction ray resolves up one parent to the interactable/prompt. Colliders: HubTerminal `terminal_hub` 1.14x1.92x0.80 @ (0,0.96,0.03), `terminal_vending` 1.12x1.98x0.82 @ (0,0.99,0.03), `override_panel`-on-post 0.78x1.94x0.50 @ (0,0.97,0.12); SupplyCache 1.12x0.88x0.94 @ (0,0.44,-0.02); CoopConsole 1.10x1.48x0.86 @ (0.02,0.74,-0.075); blast-door override panel 0.54 deep x 1.92 high x 0.80 wide centred on its post line (ConsoleRig-local centre (-0.05,-0.04,0)). Hub spawn ring, Airlock pods and cache placements verified clear.

### 14.6 Post-6.5 footstep sound rework (iteration 2: hard metal-clack boots + water steps)
- **Feedback addressed (iteration 2):** after a first quieter-mechanical pass the footsteps still read as soft/tap-like ("the sound is still the same - make it like a metal clack from metal hitting metal"). All 20 footstep WAVs (`footstep_{walk,metal,sprint,crouch,water}_1..4`) were redesigned again in `tools/art/audio_sfx.py` as an unmistakable **metal clack** - a hard metal robot sole hitting the floor, shaped by the ground. Pack stays **133 WAVs / 133 registry IDs** (`footsteps` 20, loop-safe 15, 5899 KB / 188.6 s); the other **113 WAVs are byte-identical** to the previous pack (MD5 checked).
- **Design:** no `add_thud` booms anywhere. Shared helpers `_foot_snap`, `_foot_modes` (detuned inharmonic mode pairs, upper modes damp faster), `_foot_round` / `_foot_squash` (soft tanh saturation to tame transient crest so the ring carries RMS) and `_foot_mix_layer` (mixes the ring/wet layer at a fixed RMS relative to the transient peak).
  - `footstep_metal_1..4` (steel deck / metal-on-metal, hero clack): 1-3 ms click + broadband snap + dense 12-mode inharmonic steel-plate ring (fundamentals 880 / 972 / 1064 / 1176 Hz; modes x1.0, 1.33, 1.71, 2.05, 2.42, 2.86, 3.31, 4.05, 4.62, 5.35, 6.18, 7.0 up to ~7 kHz; fundamental decay 74-98 ms) + tiny latch/bounce click 14-22 ms after impact + short metallic sizzle. 0.32-0.38 s, peak -4.2 dBFS, RMS -20.0..-18.6 dBFS, **98.8-99.2% energy above 500 Hz**, **0.05-0.08% below 200 Hz**, centroid proxy 3.4-3.6 kHz, peak at 2.5-5.0 ms, 60-150 ms ring RMS -21.9..-18.5 dBFS, last-30% tail -43.7..-42.3 dBFS.
  - `footstep_walk_1..4` (concrete/stone): crisp mid-high clack (click ~1.04-1.10 kHz / 2.36-2.45 kHz + 0.6-3 kHz snaps), tiny dry stone grit ticks, very short damped sole ping (5 modes from ~1.43-1.54 kHz, decay 12-16 ms: no long ring), small 240-310 Hz sole tick. 0.23-0.28 s, peak -4.4 dBFS, RMS -22.3..-21.4 dBFS, 98.4-99.1% >500 Hz, 0.09-0.16% <200 Hz, centroid 2.8-3.2 kHz, peak at 2.1-3.9 ms, 60-150 ms RMS -58.9..-46.2 dBFS, last-30% tail silent (dry).
  - `footstep_sprint_1..4`: double-edge click ~3 ms apart + snap + brief higher ring (modes from ~1.68-2.13 kHz, decay 20-29 ms -> 40-60 ms ring) + tiny hydraulic puff. 0.205-0.247 s (fastest set), peak -4.3 dBFS, RMS -22.1..-20.9 dBFS, centroid 3.5-4.0 kHz, 60-150 ms ring RMS -46.0..-34.2 dBFS.
  - `footstep_crouch_1..4`: quietest/darkest set - muted low-mid metal tick (0.7-1.6 kHz click + short low-mid ping) + quiet hydraulic/servo hush + tiny latch click. 0.245-0.29 s, peak -5.8 dBFS, RMS -27.9..-27.4 dBFS, 73.5-80.6% >500 Hz (5.0-7.7% <200 Hz), centroid 1.7-2.0 kHz.
  - `footstep_water_1..4`: metal clack at boot contact + wet splash + squelch flutter + bubble blip + 3 droplets + ripple tail. 0.33-0.39 s, peak -4.5 dBFS, RMS -24.5..-23.7 dBFS, 95.7-96.8% >500 Hz, centroid 2.6-3.1 kHz, wet last-30% tail -37.8..-36.6 dBFS.
- **Audible at Gameplay trims** (default trims owned by Gameplay: -18 concrete walk / -15.5 metal walk / -15 water walk dB): metal walk -> peak -19.7 dBFS / RMS ~ -34.6 dBFS (loudest, brightest, longest ring); water walk -> peak -19.5 dBFS / RMS ~ -38.7 dBFS; concrete walk -> peak -22.4 dBFS / RMS ~ -40.0 dBFS. The metal-deck clack is clearly the standout sound.
- **Waveform sheet:** `preview_sound_pack.png` regenerated at 1600 x 1086 (12 x 12 grid, 133 tiles) - footstep tiles now show the hard onset spike and the steel-deck ring decay.
- **Verification:** `tests/test_art.gd::test_footsteps_audio` (all 20 files: registry/category/bus/trim; duration/peak/RMS family windows; hard-transient peak position; >500 Hz and <200 Hz energy shares; band-centroid windows + metal/sprint > walk > crouch ranking; metal ring 60-150 ms > -30 dBFS and > walk by 15 dB; walk dry tail < -90 dBFS and ring < -40 dBFS; sprint ring between walk and metal; water wet tail > -42 dBFS; crouch quietest/darkest; 20 unique content signatures; `footstep_water` variation helpers; docs). `test_audio_pack` still 133 ids / 20 footsteps. The 113 non-footstep WAVs were verified byte-identical.

### 14.7 Post-6.5 dead-ventilation ambience rework (fan only at boot)
- **Feedback addressed:** the facility's ventilation stopped working - the fan should only be heard spinning up at start-up. The five in-game ambience loops in `tools/art/audio_ambience.py` were rebuilt with **no filtered-noise air/hiss/whoosh/noise layers**: no `add_noise`, `add_hiss` or `add_whoosh` calls (source-checked), no RNG noise at all.
  - `amb_hub_hum_loop` (8 s): 50 Hz mains/transformer hum + harmonics, 50.125 Hz slow 1 Hz beat, 25/100/150/200 Hz + two faint relay/contactor ticks (tonal click + 118 Hz coil pulse). Peak -6.0 dBFS, RMS -15.4 dBFS.
  - `amb_corridor_loop` (8 s): near-silent dry 40 Hz + 40.5 Hz slow beating sub drone, 60/80/120 Hz, sparse distant tonal metallic ticks at 1.6 / 3.9 / 6.1 s (760/620/880 Hz damped inharmonic partials) and one soft pitch-bent hull creak. Peak -6.2 dBFS, RMS -20.6 dBFS.
  - `amb_hero_drone_loop` (10 s): 32 Hz sub + 48/47.5 Hz slow beating fifths + 64/96 Hz + glassy 720 Hz partial (tonal only). Peak -5.5 dBFS, RMS -15.4 dBFS.
  - `amb_airlock_hum_loop` (8 s): 60 Hz electrical hum + 120/180 Hz + faint 300 Hz FM fluorescent buzz (60 Hz flicker) + 600 Hz ballast whine. Peak -6.0 dBFS, RMS -13.9 dBFS.
  - `amb_airlock_relief_loop` (8 s): warm A-major sine/partial pad (110/165/220/275/330/440/660 Hz) only. Peak -5.5 dBFS, RMS -16.6 dBFS.
- **Unchanged:** 133 ids / 15 loop-safe / `footsteps` 20; same loop lengths (8/8/10/8/8 s); `boot_fan_spinup` (boot-only fan, 2.6 s) and the other **128 WAVs are byte-identical** (MD5 checked, incl. `boot_fan_spinup`, `boot_psu_hum`, `boot_static_bed`, `amb_chase_tension_loop`, `amb_electrical_buzz_loop`, all one-shots); waveform sheet `preview_sound_pack.png` regenerated (the 5 ambience tiles are now clean tonal loops).
- **Noise-floor verification (4th-order Butterworth 1.5 kHz filters, `tests/test_art.gd::test_dead_ventilation_ambience`):** energy above 1.5 kHz is < 0.1% on hub/hero/airlock/relief (0.00%) and 1.14% on corridor (tonal ticks only); high-band (>1.5 kHz) 50 ms frame RMS: hub med -108.3 / max -83.0 dBFS, corridor med -108.2 / max -57.2 dBFS, hero -108.3 / -107.1, airlock -108.2 / -107.2, relief -108.3 / -107.2; quietest-frame and median-frame floors are all <= -108 dBFS (pure numerical floor - no broadband noise bed). Contrast: untouched `amb_chase_tension_loop` med -46.6 dBFS and `amb_electrical_buzz_loop` med -36.8 dBFS. Loop seams: first/last sample 0, boundary step 0. Tests also verify no `add_noise`/`add_hiss`/`add_whoosh`/noise/air/fan tokens in the five makers, `boot_fan_spinup` is the only fan-named id (boot category, SFX bus, not loop-safe) and `audio_boot.py` still owns `make_boot_fan_spinup`.
