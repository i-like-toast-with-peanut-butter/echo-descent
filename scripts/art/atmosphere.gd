class_name ArtAtmosphere
extends RefCounted
## Echo Descent - bunker atmosphere helpers (spooky, near-black, hazy; Phase-2 integration support).
##
## Consistent environments, CRT / hallucination overlays, deterministic dying-light flicker and
## dim practical-light presets for the *Derelict Bunker* direction (ART_DIRECTION.md §4, §5, §11.5).
## Everything is fallback-safe and headless-safe: no device / viewport access is performed while
## building resources, unsupported Environment properties are skipped, and shaders fall back to a
## subtle translucent ColorRect when unavailable.
##
## Usage (facility / hub / airlock / hero rooms):
##   add_child(ArtAtmosphere.make_environment("facility"))              # or "hub" | "airlock" | "hero"
##   ArtAtmosphere.apply_to_environment(existing_env, "hero")          # reuse the script's own Environment
##
##   var crt := ArtAtmosphere.attach_crt_overlay(hud_layer, 0.5, 0.25)  # last child of HUD CanvasLayer
##   ArtAtmosphere.set_overlay_strength(crt, 0.35)                      # optional live tweak
##
##   var halluc := ArtAtmosphere.attach_hallucination_overlay(hud_layer) # hidden until used
##   ArtAtmosphere.set_overlay_intensity(halluc, 0.8)                    # 0..1 during apply_hallucination()
##   ArtAtmosphere.set_overlay_intensity(halluc, 0.0)                    # hide again
##
##   # dying practical light (no extra RNG state needed):
##   var k := ArtAtmosphere.flicker_multiplier(time, light.get_instance_id(), 0.6)
##   light.light_energy = base_energy * k
##   # or a per-light state dictionary:
##   var state := ArtAtmosphere.make_flicker_state(seed)
##   light.light_energy = base_energy * ArtAtmosphere.update_flicker_state(state, delta, 0.6)
##
##   var lamp := ArtAtmosphere.make_practical_light("amber", -1.0, -1.0, true)  # dim + flickering
##   lamp.position = Vector3(0.0, 2.5, 0.0)
##   add_child(lamp)

# ---------------------------------------------------------------------------
# Environment presets (ART_DIRECTION.md §4.1 / §4.2 / §11.5)
# ---------------------------------------------------------------------------

const ENV_PRESETS := {
	"facility": {
		"ambient_color": Color(0.42, 0.50, 0.46), "ambient_energy": 0.045,
		"background": Color(0.006, 0.008, 0.008),
		"fog_color": Color(0.30, 0.36, 0.33), "fog_energy": 0.35, "fog_density": 0.040,
		"exposure": 1.0, "saturation": 0.90, "contrast": 1.06,
		"glow_intensity": 0.45, "glow_strength": 0.70, "glow_bloom": 0.05, "glow_threshold": 1.0,
	},
	"corridor": {
		"ambient_color": Color(0.40, 0.48, 0.45), "ambient_energy": 0.04,
		"background": Color(0.005, 0.007, 0.007),
		"fog_color": Color(0.30, 0.36, 0.33), "fog_energy": 0.36, "fog_density": 0.050,
		"exposure": 1.0, "saturation": 0.88, "contrast": 1.08,
		"glow_intensity": 0.45, "glow_strength": 0.70, "glow_bloom": 0.05, "glow_threshold": 1.0,
	},
	"hero": {
		"ambient_color": Color(0.40, 0.48, 0.46), "ambient_energy": 0.04,
		"background": Color(0.005, 0.007, 0.007),
		"fog_color": Color(0.32, 0.38, 0.35), "fog_energy": 0.38, "fog_density": 0.022,
		"exposure": 1.04, "saturation": 0.90, "contrast": 1.08,
		"glow_intensity": 0.50, "glow_strength": 0.75, "glow_bloom": 0.06, "glow_threshold": 1.0,
	},
	"hub": {
		"ambient_color": Color(0.42, 0.50, 0.46), "ambient_energy": 0.060,
		"background": Color(0.006, 0.008, 0.008),
		"fog_color": Color(0.30, 0.36, 0.33), "fog_energy": 0.32, "fog_density": 0.020,
		"exposure": 1.02, "saturation": 0.90, "contrast": 1.05,
		"glow_intensity": 0.50, "glow_strength": 0.75, "glow_bloom": 0.06, "glow_threshold": 1.0,
	},
	"airlock": {
		"ambient_color": Color(0.42, 0.50, 0.46), "ambient_energy": 0.050,
		"background": Color(0.006, 0.008, 0.008),
		"fog_color": Color(0.30, 0.36, 0.33), "fog_energy": 0.32, "fog_density": 0.025,
		"exposure": 1.0, "saturation": 0.90, "contrast": 1.06,
		"glow_intensity": 0.45, "glow_strength": 0.70, "glow_bloom": 0.05, "glow_threshold": 1.0,
	},
	"menu": {
		"ambient_color": Color(0.40, 0.46, 0.44), "ambient_energy": 0.055,
		"background": Color(0.006, 0.008, 0.008),
		"fog_color": Color(0.28, 0.34, 0.32), "fog_energy": 0.34, "fog_density": 0.028,
		"exposure": 1.0, "saturation": 0.88, "contrast": 1.08,
		"glow_intensity": 0.45, "glow_strength": 0.70, "glow_bloom": 0.05, "glow_threshold": 1.0,
	},
}

const ENV_ALIASES := {
	"default": "facility", "facility_corridor": "corridor", "room": "facility",
	"hero_room": "hero", "heroes": "hero", "main_menu": "menu", "mainmenu": "menu",
	"staging": "hub", "vending": "airlock",
}

## Bright, restrained "dying practical" light presets (energy, range_m, colour).
const LIGHT_PRESETS := {
	"amber": {"color": Color(0.95, 0.55, 0.20), "energy": 0.65, "range": 3.8},
	"teal": {"color": Color(0.30, 0.62, 0.56), "energy": 0.55, "range": 3.6},
	"red": {"color": Color(0.88, 0.14, 0.08), "energy": 0.70, "range": 3.5},
	"cold": {"color": Color(0.68, 0.76, 0.66), "energy": 0.55, "range": 4.2},
	"warm": {"color": Color(1.0, 0.74, 0.44), "energy": 0.50, "range": 3.8},
	"bio": {"color": Color(0.32, 0.72, 0.36), "energy": 0.45, "range": 3.2},
	"crt": {"color": Color(0.22, 0.62, 0.44), "energy": 0.35, "range": 2.2},
}

const HALLUCINATION_FALLBACK_TINT := Color(0.24, 0.18, 0.30)


static func preset_names() -> PackedStringArray:
	return PackedStringArray(["facility", "corridor", "hero", "hub", "airlock", "menu"])


static func normalize_kind(kind: String) -> String:
	var k := kind.strip_edges().to_lower()
	if ENV_PRESETS.has(k):
		return k
	if ENV_ALIASES.has(k):
		return str(ENV_ALIASES[k])
	return "facility"


static func get_preset(kind: String) -> Dictionary:
	return (ENV_PRESETS[normalize_kind(kind)] as Dictionary).duplicate()


# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------

## Safely set a property only if this Godot version exposes it (fallback-safe across renderers).
static func _set_prop(obj: Object, prop: String, value: Variant) -> bool:
	if obj == null:
		return false
	for p in obj.get_property_list():
		if str(p.get("name", "")) == prop:
			obj.set(prop, value)
			return true
	return false


## Configure an existing Environment resource in place with one of the bunker presets.
## kind: "facility" (default) | "corridor" | "hero" | "hub" | "airlock" | "menu" (+ aliases).
static func apply_to_environment(env: Environment, kind: String = "facility") -> void:
	if env == null:
		return
	var k := normalize_kind(kind)
	var p: Dictionary = ENV_PRESETS[k]
	env.resource_name = "ArtAtmosphere_%s" % k
	# near-black, colour-based environment (no sky -> no bright horizon / sky reflections)
	_set_prop(env, "background_mode", Environment.BG_COLOR)
	_set_prop(env, "background_color", p["background"])
	_set_prop(env, "background_energy_multiplier", 1.0)
	_set_prop(env, "sky", null)
	_set_prop(env, "ambient_light_source", Environment.AMBIENT_SOURCE_COLOR)
	_set_prop(env, "ambient_light_color", p["ambient_color"])
	_set_prop(env, "ambient_light_energy", float(p["ambient_energy"]))
	_set_prop(env, "ambient_light_sky_contribution", 0.0)
	_set_prop(env, "reflected_light_source", Environment.REFLECTION_SOURCE_DISABLED)
	# filmic tonemap keeps highlights from blowing out and dark scenes readable
	_set_prop(env, "tonemap_mode", Environment.TONE_MAPPER_FILMIC)
	_set_prop(env, "tonemap_exposure", float(p["exposure"]))
	_set_prop(env, "tonemap_white", 1.0)
	# depth fog / haze (Compatibility-safe; volumetric fog stays off)
	_set_prop(env, "fog_enabled", true)
	_set_prop(env, "fog_mode", Environment.FOG_MODE_EXPONENTIAL)
	_set_prop(env, "fog_light_color", p["fog_color"])
	_set_prop(env, "fog_light_energy", float(p["fog_energy"]))
	_set_prop(env, "fog_sun_scatter", 0.0)
	_set_prop(env, "fog_density", float(p["fog_density"]))
	_set_prop(env, "fog_sky_affect", 0.0)
	_set_prop(env, "fog_aerial_perspective", 0.0)
	# vertical fog is supported but kept neutral (no height falloff lift -> blacks stay black)
	_set_prop(env, "fog_height", 0.0)
	_set_prop(env, "fog_height_density", 0.0)
	_set_prop(env, "volumetric_fog_enabled", false)
	# restrained bloom only (ignored harmlessly on renderers without glow)
	_set_prop(env, "glow_enabled", true)
	_set_prop(env, "glow_normalized", true)
	_set_prop(env, "glow_intensity", float(p["glow_intensity"]))
	_set_prop(env, "glow_strength", float(p["glow_strength"]))
	_set_prop(env, "glow_bloom", float(p["glow_bloom"]))
	_set_prop(env, "glow_hdr_threshold", float(p["glow_threshold"]))
	_set_prop(env, "glow_blend_mode", Environment.GLOW_BLEND_MODE_SOFTLIGHT)
	_set_prop(env, "glow_levels/1", 0.0)
	_set_prop(env, "glow_levels/2", 0.6)
	_set_prop(env, "glow_levels/3", 1.0)
	_set_prop(env, "glow_levels/4", 0.8)
	_set_prop(env, "glow_levels/5", 0.4)
	_set_prop(env, "glow_levels/6", 0.0)
	_set_prop(env, "glow_levels/7", 0.0)
	# desaturated damp bunker grade
	_set_prop(env, "adjustment_enabled", true)
	_set_prop(env, "adjustment_brightness", 1.0)
	_set_prop(env, "adjustment_contrast", float(p["contrast"]))
	_set_prop(env, "adjustment_saturation", float(p["saturation"]))
	# heavy effects stay off for the Compatibility renderer / low-end hardware
	_set_prop(env, "ssao_enabled", false)
	_set_prop(env, "ssil_enabled", false)
	_set_prop(env, "sdfgi_enabled", false)
	_set_prop(env, "glow_map", null)


## Build a ready WorldEnvironment for the requested preset. Add it to the scene root:
##   add_child(ArtAtmosphere.make_environment("facility"))
## Note: if the scene already owns a WorldEnvironment, prefer apply_to_environment(existing.environment, kind)
## so there is only one WorldEnvironment per viewport.
static func make_environment(kind: String = "facility") -> WorldEnvironment:
	var k := normalize_kind(kind)
	var env := Environment.new()
	apply_to_environment(env, k)
	var we := WorldEnvironment.new()
	we.name = "ArtAtmosphere_%s" % k
	we.environment = env
	we.set_meta("art_atmosphere_kind", k)
	if not we.is_in_group("art_atmosphere"):
		we.add_to_group("art_atmosphere", true)  # persistent group, safe before entering the tree
	return we


## Overlay preset used by make_flicker_states()/state helpers: ambient environment only, no node.
static func environment_preset_names() -> PackedStringArray:
	return preset_names()


# ---------------------------------------------------------------------------
# Full-screen overlays (CRT scanlines / film grain / vignette, hallucination post effect)
# ---------------------------------------------------------------------------

static func _configure_full_rect(rect: ColorRect, node_name: String) -> void:
	rect.name = node_name
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.focus_mode = Control.FOCUS_NONE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.anchor_left = 0.0
	rect.anchor_top = 0.0
	rect.anchor_right = 1.0
	rect.anchor_bottom = 1.0
	rect.offset_left = 0.0
	rect.offset_top = 0.0
	rect.offset_right = 0.0
	rect.offset_bottom = 0.0


## CRT overlay: scanlines + subtle film grain + heavy vignette + faint flicker.
## strength (0..1) scales overall darkening; scanline_strength (0..1) scales the scanline darkening.
## Returns a full-rect, mouse-ignoring ColorRect (never null). Falls back to a faint translucent
## tint rect if `crt_overlay.gdshader` is unavailable.
static func make_crt_overlay(strength: float = 0.5, scanline_strength: float = 0.25) -> ColorRect:
	var rect := ColorRect.new()
	_configure_full_rect(rect, "ArtCrtOverlay")
	var s := clampf(strength, 0.0, 1.0)
	var sl := clampf(scanline_strength, 0.0, 1.0)
	rect.set_meta("art_overlay", "crt")
	rect.set_meta("strength", s)
	rect.set_meta("scanline_strength", sl)
	rect.visible = s > 0.004
	var mat := ArtMaterials.make_crt_overlay(s)
	if mat != null:
		mat.set_shader_parameter("scanline_strength", sl)
		rect.material = mat
		rect.color = Color(1.0, 1.0, 1.0, 1.0)
	else:
		# subtle translucent soot/vignette stand-in: darkens the frame a little, never blocks input
		rect.set_meta("art_overlay", "crt_fallback")
		rect.color = Color(0.012, 0.016, 0.014, clampf(0.10 * s + 0.05 * sl, 0.0, 0.30))
	return rect


## Adjust CRT overlay strength after creation (shader or fallback tint). Safe with null.
static func set_overlay_strength(overlay: ColorRect, strength: float) -> void:
	if overlay == null or not is_instance_valid(overlay):
		return
	var s := clampf(strength, 0.0, 1.0)
	overlay.set_meta("strength", s)
	if overlay.material is ShaderMaterial:
		(overlay.material as ShaderMaterial).set_shader_parameter("overlay_strength", s)
		overlay.visible = s > 0.004
	elif str(overlay.get_meta("art_overlay", "")) == "crt_fallback":
		overlay.color.a = clampf(0.10 * s + 0.05 * float(overlay.get_meta("scanline_strength", 0.2)), 0.0, 0.30)
		overlay.visible = s > 0.004


## Hallucination gas overlay: screen-texture wave warp + chromatic split + sickly violet/moss tint.
## Starts hidden (visible = false). Drive it with set_overlay_intensity(overlay, 0..1).
## Returns a full-rect, mouse-ignoring ColorRect (never null); falls back to a violet translucent
## veil if `hallucination.gdshader` is unavailable.
static func make_hallucination_overlay() -> ColorRect:
	var rect := ColorRect.new()
	_configure_full_rect(rect, "ArtHallucinationOverlay")
	rect.set_meta("art_overlay", "hallucination")
	rect.set_meta("intensity", 0.0)
	var mat := ArtMaterials.make_hallucination(0.0)
	if mat != null:
		mat.set_shader_parameter("intensity", 0.0)
		rect.material = mat
		rect.color = Color(1.0, 1.0, 1.0, 1.0)
	else:
		rect.set_meta("art_overlay", "hallucination_fallback")
		rect.color = Color(HALLUCINATION_FALLBACK_TINT.r, HALLUCINATION_FALLBACK_TINT.g, HALLUCINATION_FALLBACK_TINT.b, 0.0)
	rect.visible = false
	return rect


## Set hallucination intensity 0..1 (also hides the overlay at ~0). Safe with null.
## Equivalent to: overlay.material.set_shader_parameter("intensity", v) when the shader is active.
static func set_overlay_intensity(overlay: ColorRect, value: float) -> void:
	if overlay == null or not is_instance_valid(overlay):
		return
	var v := clampf(value, 0.0, 1.0)
	overlay.set_meta("intensity", v)
	var kind := str(overlay.get_meta("art_overlay", "hallucination"))
	if overlay.material is ShaderMaterial:
		(overlay.material as ShaderMaterial).set_shader_parameter("intensity", v)
		overlay.visible = v > 0.004
	elif kind == "hallucination_fallback":
		overlay.color.a = v * 0.34
		overlay.visible = v > 0.004
	else:
		overlay.modulate.a = v
		overlay.visible = v > 0.004


static func overlay_intensity(overlay: ColorRect) -> float:
	if overlay == null or not is_instance_valid(overlay):
		return 0.0
	return float(overlay.get_meta("intensity", 0.0))


## Convenience: create a CRT overlay and append it as the last child of a HUD CanvasLayer / Control.
static func attach_crt_overlay(parent: Node, strength: float = 0.5, scanline_strength: float = 0.25) -> ColorRect:
	var rect := make_crt_overlay(strength, scanline_strength)
	if parent == null:
		return rect
	parent.add_child(rect)
	if parent is Control:
		_configure_full_rect(rect, rect.name)
	return rect


## Convenience: create a hallucination overlay (hidden) and append it as the last child of a HUD layer.
static func attach_hallucination_overlay(parent: Node) -> ColorRect:
	var rect := make_hallucination_overlay()
	if parent == null:
		return rect
	parent.add_child(rect)
	if parent is Control:
		_configure_full_rect(rect, rect.name)
	return rect


# ---------------------------------------------------------------------------
# Deterministic dying-light flicker (no RNG state, no allocations)
# ---------------------------------------------------------------------------

static func _hash01(n: float) -> float:
	var x := sin(n * 127.1 + 311.7) * 43758.5453
	return x - floor(x)


## Deterministic energy multiplier for a failing fluorescent / emergency lamp.
## Mostly on (breathing 0.84..1.0 with a small buzz); occasionally browns out in short stutters.
## time: seconds (any float), seed_value: any int (e.g. light.get_instance_id() or a level index),
## intensity: 0 = steady 1.0, 1 = clearly failing (more + deeper dropouts). Returns 0.0..1.05.
static func flicker_multiplier(time: float, seed_value: int, intensity: float = 1.0) -> float:
	var k := clampf(intensity, 0.0, 1.0)
	if k <= 0.0001:
		return 1.0
	var s := float(absi(seed_value) % 9973) * 0.731 + 0.137
	# slow "tube warming/cooling" droop: 0.88..1.0
	var droop := 0.94 + 0.06 * sin(time * (0.55 + 0.35 * _hash01(s + 1.0)) + s * 1.7)
	# faint mains buzz: ~19-28 Hz ripple, 4-7 % depth
	var buzz := 1.0 - 0.055 * absf(sin(time * (19.0 + 9.0 * _hash01(s + 2.0)) + s))
	# brown-out windows: slots of 2.3-3.6 s; each slot may contain one short stuttering dropout
	var slot_len: float = 2.3 + 1.3 * _hash01(s + 3.0)
	var slot: float = floor(time / slot_len)
	var local: float = time - slot * slot_len
	var h: float = _hash01(slot * 1.618 + s * 0.37)
	var has_dropout: bool = h < (0.16 + 0.30 * k)
	var drop_start: float = slot_len * (0.30 + 0.45 * _hash01(slot * 2.13 + s * 0.91))
	var drop_len: float = 0.06 + 0.26 * k * _hash01(slot * 2.71 + s * 0.53)
	var m: float = droop * buzz
	if has_dropout and local >= drop_start and local <= drop_start + drop_len:
		var t_in: float = (local - drop_start) / maxf(drop_len, 0.0001)
		# two or three gasps inside the brown-out instead of a clean fade
		var stutter: float = 0.16 + 0.52 * absf(sin(t_in * PI * 3.0))
		m *= lerpf(1.0, stutter * 0.42, k)
	return clampf(m, 0.0, 1.05)


## Optional stateful wrapper for callers that prefer a Dictionary. Keys: seed, time, intensity.
static func make_flicker_state(seed_value: int, intensity: float = 1.0) -> Dictionary:
	return {"seed": seed_value, "time": 0.0, "intensity": clampf(intensity, 0.0, 1.0)}


## Advance a flicker state by delta seconds and return the energy multiplier for the new time.
## Deterministic for the same seed / deltas (matches flicker_multiplier(state.time, seed, intensity)).
static func update_flicker_state(state: Dictionary, delta: float, intensity: float = -1.0) -> float:
	if state.is_empty():
		return 1.0
	var t := float(state.get("time", 0.0)) + maxf(delta, 0.0)
	state["time"] = t
	var seed_v := int(state.get("seed", 0))
	var k := float(state.get("intensity", 1.0)) if intensity < 0.0 else clampf(intensity, 0.0, 1.0)
	state["intensity"] = k
	return flicker_multiplier(t, seed_v, k)


# ---------------------------------------------------------------------------
# Practical light presets (dim, local, optional flicker metadata)
# ---------------------------------------------------------------------------

## Preset dictionary {"color", "energy", "range"} for a dying-practicals kind, or {} if unknown.
static func get_light_preset(kind: String) -> Dictionary:
	var k := kind.strip_edges().to_lower()
	if not LIGHT_PRESETS.has(k):
		return {}
	return (LIGHT_PRESETS[k] as Dictionary).duplicate()


## Build a dim local practical light: kind = amber | teal | red | cold | warm | bio | crt.
## energy/range_m < 0 use the preset defaults. `flicker` stores metadata "flicker": true and
## "flicker_seed" for the caller's _process loop (use flicker_multiplier(time, seed, 0.6)).
## Shadow casting stays off (cheap, Compatibility-friendly).
static func make_practical_light(kind: String = "amber", energy: float = -1.0, range_m: float = -1.0,
		flicker: bool = false) -> OmniLight3D:
	var k := kind.strip_edges().to_lower()
	var preset: Dictionary = LIGHT_PRESETS.get(k, LIGHT_PRESETS["amber"])
	var light := OmniLight3D.new()
	light.name = "ArtPractical_%s" % (k if LIGHT_PRESETS.has(k) else "amber")
	light.light_color = preset["color"]
	light.light_energy = float(preset["energy"]) if energy < 0.0 else maxf(0.0, energy)
	light.omni_range = float(preset["range"]) if range_m < 0.0 else maxf(0.5, range_m)
	light.omni_attenuation = 1.7
	light.shadow_enabled = false
	light.set_meta("art_light_kind", k if LIGHT_PRESETS.has(k) else "amber")
	light.set_meta("base_energy", light.light_energy)
	light.set_meta("flicker", flicker)
	if flicker:
		light.set_meta("flicker_seed", int(absi(hash(light.get_instance_id())) % 9973))
		light.set_meta("flicker_intensity", 0.6)
	return light
