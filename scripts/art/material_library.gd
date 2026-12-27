class_name ArtMaterials
extends RefCounted
## Echo Descent - bunker material factory (abandoned Cold-War research facility).
##
## Palette: dirty grey concrete, moss/lichen, weathered & rusted steel, olive-drab / khaki military
## paint, peeling grey-green institutional paint, faded ochre hazard paint, soot/rubber, murky glass.
## Emissives (E_*) are deliberately dim, sickly "dying practicals" (CRT teal-green, failing amber
## lamps, emergency red, urine-green and violet bio-luminescence) - never bright clean sci-fi neon.
##
## All getters are cached and safe in headless mode; texture-backed materials fall back to flat
## color-only materials if the generated PNGs have not been imported yet.
##
## Usage:
##   var wall := MeshInstance3D.new(); wall.mesh = BoxMesh.new()
##   wall.material_override = ArtMaterials.concrete(true)          # mossy texture-backed concrete
##   floor.material_override = ArtMaterials.wet_floor(true)        # wet floor (albedo + ORM)
##   pipe.material_override = ArtMaterials.steel(true)             # rusted steel
##   var lamp := ArtMaterials.emissive(ArtMaterials.AMBER, 1.3)

# --- Bunker palette (sRGB, matches tools/art/lib_art.py PALETTE) -----------------------------
const CONCRETE := Color(0.27, 0.265, 0.235)
const CONCRETE_DARK := Color(0.115, 0.115, 0.105)
const CONCRETE_WET := Color(0.085, 0.09, 0.08)
const MOSS := Color(0.125, 0.185, 0.065)
const MOSS_DARK := Color(0.065, 0.095, 0.04)
const LICHEN := Color(0.32, 0.36, 0.21)
const STEEL := Color(0.185, 0.195, 0.185)
const STEEL_DARK := Color(0.068, 0.072, 0.07)
const STEEL_LIGHT := Color(0.36, 0.37, 0.335)
const STEEL_BARE := Color(0.50, 0.50, 0.46)
const RUST := Color(0.33, 0.135, 0.058)
const RUST_DARK := Color(0.155, 0.065, 0.032)
const PAINT_GREEN := Color(0.125, 0.20, 0.175)    # peeling institutional grey-green
const OLIVE := Color(0.215, 0.225, 0.125)         # olive-drab military paint
const KHAKI := Color(0.34, 0.31, 0.21)
const HAZARD_AMBER := Color(0.62, 0.40, 0.085)    # faded ochre warning paint
const OXIDE_RED := Color(0.34, 0.085, 0.055)
const COPPER := Color(0.34, 0.23, 0.13)
const VERDIGRIS := Color(0.16, 0.30, 0.25)
const ENAMEL_DIRTY := Color(0.52, 0.50, 0.42)
const GLASS_MURKY := Color(0.16, 0.22, 0.17)
const GLASS_DARK := Color(0.012, 0.022, 0.02)
const SOOT := Color(0.022, 0.024, 0.022)
const FABRIC := Color(0.21, 0.21, 0.17)
const SHEET := Color(0.40, 0.39, 0.33)
const BLANKET := Color(0.13, 0.15, 0.10)
const BURLAP := Color(0.30, 0.26, 0.18)
# Creature tones
const FLESH_PALE := Color(0.37, 0.38, 0.34)
const FLESH_SHADOW := Color(0.12, 0.14, 0.13)
const SINEW := Color(0.26, 0.105, 0.09)
const MEMBRANE := Color(0.20, 0.26, 0.21)
const BONE := Color(0.47, 0.42, 0.32)
const CHITIN_PALE := Color(0.33, 0.32, 0.26)
const CHITIN_DARK := Color(0.04, 0.05, 0.05)
const CLAW := Color(0.055, 0.05, 0.045)
# --- Dim, sickly practical/emissive colours (keep backgrounds dark; emission energies low) -----
const CYAN := Color(0.16, 0.60, 0.56)
const AMBER := Color(0.95, 0.48, 0.11)
const RED := Color(0.88, 0.12, 0.06)
const GREEN := Color(0.36, 0.82, 0.34)
const VIOLET := Color(0.54, 0.26, 0.74)
const WARM := Color(1.0, 0.70, 0.40)
const COLD_WHITE := Color(0.70, 0.78, 0.70)
const TEAL := Color(0.22, 0.70, 0.50)
const BIO_GREEN := Color(0.40, 0.82, 0.36)
const BIO_VIOLET := Color(0.58, 0.28, 0.78)
const SCREEN_GLOW := Color(0.18, 0.62, 0.44)
const LAMP_GLOW := Color(1.0, 0.74, 0.44)

const TEX_DIR := "res://assets/textures/"
const SHADER_DIR := "res://scripts/art/shaders/"

# id -> {c, r, m} (color, roughness, metallic) OR {c, e, en} for emissive definitions
const PALETTE := {
	"concrete": {"c": CONCRETE, "r": 0.95, "m": 0.0},
	"concrete_dark": {"c": CONCRETE_DARK, "r": 0.96, "m": 0.0},
	"concrete_wet": {"c": CONCRETE_WET, "r": 0.55, "m": 0.0},
	"moss": {"c": MOSS, "r": 0.95, "m": 0.0},
	"moss_dark": {"c": MOSS_DARK, "r": 0.97, "m": 0.0},
	"lichen": {"c": LICHEN, "r": 0.95, "m": 0.0},
	"slime": {"c": Color(0.06, 0.10, 0.04), "r": 0.22, "m": 0.0, "a": 0.72},
	"puddle": {"c": Color(0.025, 0.035, 0.03), "r": 0.04, "m": 0.15, "a": 0.55},
	"steel": {"c": STEEL, "r": 0.56, "m": 0.55},
	"steel_dark": {"c": STEEL_DARK, "r": 0.62, "m": 0.45},
	"steel_light": {"c": STEEL_LIGHT, "r": 0.44, "m": 0.62},
	"bare_steel": {"c": STEEL_BARE, "r": 0.30, "m": 0.80},
	"rust": {"c": RUST, "r": 0.90, "m": 0.15},
	"rust_dark": {"c": RUST_DARK, "r": 0.95, "m": 0.10},
	"paint_green": {"c": PAINT_GREEN, "r": 0.80, "m": 0.15},
	"olive": {"c": OLIVE, "r": 0.80, "m": 0.08},
	"khaki": {"c": KHAKI, "r": 0.85, "m": 0.05},
	"hazard_amber": {"c": HAZARD_AMBER, "r": 0.72, "m": 0.05},
	"oxide_red": {"c": OXIDE_RED, "r": 0.78, "m": 0.05},
	"rubber": {"c": Color(0.038, 0.04, 0.036), "r": 0.94, "m": 0.0},
	"soot": {"c": SOOT, "r": 0.88, "m": 0.05},
	"copper": {"c": COPPER, "r": 0.58, "m": 0.62},
	"verdigris": {"c": VERDIGRIS, "r": 0.80, "m": 0.25},
	"enamel_dirty": {"c": ENAMEL_DIRTY, "r": 0.75, "m": 0.05},
	"glass_murky": {"c": GLASS_MURKY, "r": 0.22, "m": 0.0, "a": 0.42},
	"dark_glass": {"c": GLASS_DARK, "r": 0.12, "m": 0.15},
	"fabric": {"c": FABRIC, "r": 0.95, "m": 0.0},
	"sheet": {"c": SHEET, "r": 0.95, "m": 0.0},
	"blanket": {"c": BLANKET, "r": 0.96, "m": 0.0},
	"burlap": {"c": BURLAP, "r": 0.96, "m": 0.0},
	# creatures
	"flesh_pale": {"c": FLESH_PALE, "r": 0.55, "m": 0.04},
	"flesh_shadow": {"c": FLESH_SHADOW, "r": 0.62, "m": 0.04},
	"sinew": {"c": SINEW, "r": 0.42, "m": 0.05},
	"membrane": {"c": MEMBRANE, "r": 0.42, "m": 0.0, "a": 0.82},
	"bone": {"c": BONE, "r": 0.50, "m": 0.05},
	"chitin_pale": {"c": CHITIN_PALE, "r": 0.34, "m": 0.15},
	"chitin_dark": {"c": CHITIN_DARK, "r": 0.30, "m": 0.30},
	"claw": {"c": CLAW, "r": 0.30, "m": 0.20},
	"maw": {"c": Color(0.06, 0.018, 0.02), "r": 0.6, "m": 0.0},
	# dim emissives: "e" = emission colour, "en" = energy
	"glow_cyan": {"c": Color(0.03, 0.14, 0.13), "r": 0.35, "m": 0.0, "e": CYAN, "en": 1.0},
	"glow_amber": {"c": Color(0.22, 0.12, 0.025), "r": 0.35, "m": 0.0, "e": AMBER, "en": 1.15},
	"glow_red": {"c": Color(0.22, 0.03, 0.02), "r": 0.35, "m": 0.0, "e": RED, "en": 1.4},
	"glow_green": {"c": Color(0.05, 0.16, 0.05), "r": 0.35, "m": 0.0, "e": GREEN, "en": 1.0},
	"glow_violet": {"c": Color(0.14, 0.05, 0.22), "r": 0.35, "m": 0.0, "e": VIOLET, "en": 1.2},
	"glow_warm": {"c": Color(0.26, 0.20, 0.11), "r": 0.35, "m": 0.0, "e": WARM, "en": 1.2},
	"glow_white": {"c": Color(0.26, 0.28, 0.24), "r": 0.35, "m": 0.0, "e": COLD_WHITE, "en": 1.1},
	"glow_teal": {"c": Color(0.03, 0.13, 0.10), "r": 0.35, "m": 0.0, "e": TEAL, "en": 1.0},
	"glow_bio_green": {"c": Color(0.05, 0.14, 0.05), "r": 0.35, "m": 0.0, "e": BIO_GREEN, "en": 1.25},
	"glow_bio_violet": {"c": Color(0.15, 0.05, 0.24), "r": 0.35, "m": 0.0, "e": BIO_VIOLET, "en": 1.35},
	"screen": {"c": Color(0.02, 0.05, 0.04), "r": 0.28, "m": 0.0, "e": SCREEN_GLOW, "en": 1.0},
	"visor": {"c": Color(0.02, 0.07, 0.07), "r": 0.20, "m": 0.0, "e": Color(0.24, 0.76, 0.74), "en": 1.1},
	"lamp_lens": {"c": Color(0.30, 0.25, 0.16), "r": 0.20, "m": 0.0, "e": LAMP_GLOW, "en": 1.35},
	"laser_red": {"c": Color(0.25, 0.03, 0.02), "r": 0.20, "m": 0.0, "e": Color(0.95, 0.10, 0.05), "en": 2.2},
	"power_core": {"c": Color(0.03, 0.14, 0.15), "r": 0.25, "m": 0.0, "e": Color(0.22, 0.72, 0.68), "en": 1.35},
	"power_core_yellow": {"c": Color(0.22, 0.16, 0.03), "r": 0.25, "m": 0.0, "e": Color(0.92, 0.70, 0.26), "en": 1.5},
	"eye_green": {"c": Color(0.05, 0.18, 0.06), "r": 0.25, "m": 0.0, "e": Color(0.36, 0.86, 0.38), "en": 1.6},
	"eye_violet": {"c": Color(0.14, 0.05, 0.22), "r": 0.25, "m": 0.0, "e": Color(0.56, 0.26, 0.76), "en": 1.75},
}

## Blender/GLB material names -> palette ids (used to look up runtime replacements).
const GLB_MATERIAL_MAP := {
	"M_Concrete": "concrete", "M_Concrete_Dark": "concrete_dark", "M_Concrete_Wet": "concrete_wet",
	"M_Moss": "moss", "M_Moss_Dark": "moss_dark", "M_Lichen": "lichen", "M_Slime": "slime", "M_Puddle": "puddle",
	"M_Steel": "steel", "M_Steel_Dark": "steel_dark", "M_Steel_Light": "steel_light", "M_Bare": "bare_steel",
	"M_Rust": "rust", "M_Rust_Dark": "rust_dark", "M_Teal_Paint": "paint_green", "M_Olive": "olive",
	"M_Khaki": "khaki", "M_Amber": "hazard_amber", "M_RedPaint": "oxide_red", "M_Rubber": "rubber",
	"M_Black": "soot", "M_Copper": "copper", "M_Verdigris": "verdigris", "M_White": "enamel_dirty",
	"M_Glass": "glass_murky", "M_DarkGlass": "dark_glass", "M_Fabric": "fabric", "M_Sheet": "sheet",
	"M_Blanket": "blanket", "M_Burlap": "burlap",
	"Flesh_Pale": "flesh_pale", "Flesh_Shadow": "flesh_shadow", "Flesh_Sinew": "sinew", "Membrane": "membrane",
	"Bone": "bone", "Bone_White": "bone", "Chitin_Pale": "chitin_pale", "Chitin_Dark": "chitin_dark",
	"Claw": "claw", "Maw": "maw",
	"E_Cyan": "glow_cyan", "E_Amber": "glow_amber", "E_Red": "glow_red", "E_Green": "glow_green",
	"E_Violet": "glow_violet", "E_Warm": "glow_warm", "E_Yellow": "glow_amber", "E_White": "glow_white",
	"E_Teal": "glow_teal", "E_Bio_Green": "glow_bio_green", "E_Bio_Violet": "glow_bio_violet",
	"E_Bio_Teal": "glow_cyan", "Screen": "screen", "VisorGlow": "visor", "LampLens": "lamp_lens",
	"LaserLens": "laser_red", "PowerCore": "power_core", "PowerCore_Yellow": "power_core_yellow",
	"Specimen": "glow_bio_green", "Eye_Green": "eye_green", "Eye_Violet": "eye_violet",
}

static var _cache: Dictionary = {}
static var _tex_cache: Dictionary = {}


static func palette_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for k in PALETTE.keys():
		ids.append(str(k))
	return ids


## Return a cached plain StandardMaterial3D for a palette id (see PALETTE).
static func get_material(id: String) -> StandardMaterial3D:
	var key := id.to_lower()
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	# Texture-backed bunker materials
	if key == "moss_concrete" or key == "concrete_mossy" or key == "concrete_moss":
		return concrete(true, true)
	if key == "steel_rusted" or key == "rusted_steel":
		return steel(true, false)
	if key == "floor" or key == "floor_wet" or key == "wet_floor":
		return wet_floor(true)
	if key == "hazard_faded":
		return hazard_faded()

	var def: Dictionary = PALETTE.get(key, {})
	if def.is_empty():
		push_warning("ArtMaterials.get_material: unknown id '%s'" % id)
		def = {"c": Color(0.35, 0.35, 0.35), "r": 0.7, "m": 0.0}
	var m := StandardMaterial3D.new()
	m.resource_name = "Art_%s" % key
	m.albedo_color = def.get("c", Color(0.35, 0.35, 0.35))
	m.roughness = float(def.get("r", 0.7))
	m.metallic = float(def.get("m", 0.0))
	if def.has("e"):
		m.emission_enabled = true
		m.emission = def["e"]
		m.emission_energy_multiplier = float(def.get("en", 1.2))
	if def.has("a"):
		var a: float = float(def["a"])
		m.albedo_color.a = a
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache[key] = m
	return m


static func make(id: String) -> StandardMaterial3D:
	return get_material(id)


## Convenience: build a dim emissive StandardMaterial3D (not cached).
static func emissive(color: Color, energy: float = 1.3, albedo: Color = Color(0.04, 0.045, 0.04)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(albedo.r + color.r * 0.15, albedo.g + color.g * 0.15, albedo.b + color.b * 0.15, 1.0)
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = maxf(0.0, energy)
	return m


static func glass(tint: Color = GLASS_MURKY, alpha: float = 0.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	m.roughness = 0.2
	m.metallic = 0.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ---------------------------------------------------------------------------
# Texture-backed bunker surfaces (fallback to colour-only when PNGs are missing)
# ---------------------------------------------------------------------------

static func texture(file_name: String) -> Texture2D:
	if _tex_cache.has(file_name):
		return _tex_cache[file_name] as Texture2D
	var path := TEX_DIR + file_name
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Texture2D:
			tex = res as Texture2D
	_tex_cache[file_name] = tex
	return tex


static func _apply_triplanar(m: StandardMaterial3D, scale: float = 1.0) -> void:
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.uv1_triplanar_sharpness = 2.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## Grimy mossy concrete (tileable texture if imported, else flat concrete). `wet` darkens/glossens.
static func concrete(wet: bool = false, mossy: bool = true) -> StandardMaterial3D:
	var key := "tex_concrete_%s_%s" % ["wet" if wet else "dry", "mossy" if mossy else "plain"]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.resource_name = "Art_Concrete_%s" % key
	var tex := texture("tex_concrete_moss.png")
	if tex != null:
		m.albedo_texture = tex
		m.albedo_color = Color(0.82, 0.82, 0.80) if not wet else Color(0.50, 0.52, 0.50)
		_apply_triplanar(m, 0.55)
	else:
		m.albedo_color = CONCRETE if not wet else CONCRETE_WET
	m.roughness = 0.55 if wet else 0.94
	m.metallic = 0.02
	_cache[key] = m
	return m


## Wet grimy bunker floor: albedo + ORM (AO=red, roughness=green, metallic=blue) triplanar.
static func wet_floor(wet: bool = true) -> StandardMaterial3D:
	var key := "tex_floor_%s" % ("wet" if wet else "dry")
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.resource_name = "Art_Floor_%s" % key
	var alb := texture("tex_wet_floor.png")
	if alb != null:
		m.albedo_texture = alb
		m.albedo_color = Color(0.9, 0.9, 0.9) if wet else Color(1.0, 1.0, 1.0)
		_apply_triplanar(m, 0.42)
		var orm := texture("tex_wet_floor_orm.png")
		if orm != null:
			m.ao_enabled = true
			m.ao_texture = orm
			m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.ao_light_affect = 0.25
			m.roughness_texture = orm
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.metallic_texture = orm
			m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		else:
			m.roughness = 0.22
			m.metallic = 0.12
	else:
		m.albedo_color = Color(0.055, 0.062, 0.055) if wet else CONCRETE_DARK
		m.roughness = 0.22 if wet else 0.85
		m.metallic = 0.12 if wet else 0.02
	_cache[key] = m
	return m


## Weathered steel. rusted=true => rusted albedo texture; dark=true => darker tint.
static func steel(rusted: bool = false, dark: bool = false) -> StandardMaterial3D:
	var key := "tex_steel_%s_%s" % ["rusted" if rusted else "clean", "dark" if dark else "std"]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var tex := texture("tex_steel_rust.png") if rusted else null
	if tex != null:
		var m := StandardMaterial3D.new()
		m.resource_name = "Art_Steel_%s" % key
		m.albedo_texture = tex
		m.albedo_color = Color(0.72, 0.72, 0.70) if dark else Color(1.0, 1.0, 1.0)
		_apply_triplanar(m, 0.65)
		m.roughness = 0.68 if rusted else 0.5
		m.metallic = 0.42 if rusted else 0.62
		_cache[key] = m
		return m
	return get_material("steel_dark" if dark else ("rust" if rusted else "steel"))


## Chipped / faded ochre-black hazard stripes (texture-backed when available).
static func hazard_faded() -> StandardMaterial3D:
	if _cache.has("tex_hazard_faded"):
		return _cache["tex_hazard_faded"] as StandardMaterial3D
	var tex := texture("tex_hazard_faded.png")
	var m := StandardMaterial3D.new()
	m.resource_name = "Art_HazardFaded"
	if tex != null:
		m.albedo_texture = tex
		_apply_triplanar(m, 1.25)
		m.roughness = 0.74
		m.metallic = 0.08
	else:
		m.albedo_color = HAZARD_AMBER
		m.roughness = 0.74
	_cache["tex_hazard_faded"] = m
	return m


# ---------------------------------------------------------------------------
# Runtime helpers for imported GLB materials (tint suits, visors, screens, LED pulses)
# ---------------------------------------------------------------------------

static func base_material_name(mat: Material) -> String:
	if mat == null:
		return ""
	var n := mat.resource_name
	if n == "":
		return ""
	return n.split(".")[0]


## Find the i-th surface material of a MeshInstance3D whose base name matches mat_name; -1 if none.
static func find_surface(inst: MeshInstance3D, mat_name: String) -> int:
	if inst == null or inst.mesh == null:
		return -1
	for i in inst.mesh.get_surface_count():
		var mat := inst.get_active_material(i)
		if mat != null and base_material_name(mat) == mat_name:
			return i
		if inst.mesh.surface_get_material(i) != null and base_material_name(inst.mesh.surface_get_material(i)) == mat_name:
			return i
	return -1


## Collect every mesh instance below `root` (recursively).
static func mesh_instances(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root == null:
		return out
	if root is MeshInstance3D:
		out.append(root as MeshInstance3D)
	for c in root.get_children():
		out.append_array(mesh_instances(c))
	return out


## Count surface materials with base name `mat_name` below root.
static func count_material(root: Node, mat_name: String) -> int:
	var n := 0
	for mi in mesh_instances(root):
		if find_surface(mi, mat_name) >= 0:
			n += 1
	return n


## Return the live material named `mat_name` from the first mesh that has it (or null).
## The returned material is the imported GLB's material resource; changes affect all users of it.
static func find_material(root: Node, mat_name: String) -> Material:
	for mi in mesh_instances(root):
		var idx := find_surface(mi, mat_name)
		if idx >= 0:
			return mi.get_active_material(idx)
	return null


## Replace or tint a material by base name on every mesh below root.
## mode: "albedo" (default), "emission", "both". Returns number of surfaces touched.
##
## Instance isolation: glTF-imported materials are shared between all instances of the same
## PackedScene, so by default (shared = false) the first change on a surface duplicates the
## material and installs it as a surface override on THAT MeshInstance3D only. Suits of different
## players, per-terminal screen tints and pulsing enemies therefore never bleed into each other.
## Set shared = true to deliberately edit the shared source material (affects all instances,
## including future ones, until the scene is re-imported).
static func restyle(root: Node, mat_name: String, color: Color, emission_energy: float = -1.0,
		mode: String = "albedo", shared: bool = false) -> int:
	var touched := 0
	var seen: Dictionary = {}
	var rev_seen: Dictionary = {}
	for mi in mesh_instances(root):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(i)
			if mat == null or base_material_name(mat) != mat_name:
				continue
			touched += 1
			var target: Material = mat
			if not shared:
				# reuse our own per-instance override if present, otherwise duplicate the shared source
				if mi.get_surface_override_material(i) == null:
					target = _duplicate_with_name(mat, base_material_name(mat))
					mi.set_surface_override_material(i, target)
				if rev_seen.has(target.get_instance_id()):
					continue
				rev_seen[target.get_instance_id()] = true
			else:
				if seen.has(mat.get_instance_id()):
					continue
				seen[mat.get_instance_id()] = true
			if target is StandardMaterial3D:
				var sm := target as StandardMaterial3D
				if mode == "albedo" or mode == "both":
					sm.albedo_color = color
				if mode == "emission" or mode == "both":
					sm.emission_enabled = true
					sm.emission = color
					if emission_energy >= 0.0:
						sm.emission_energy_multiplier = emission_energy
				elif emission_energy >= 0.0 and sm.emission_enabled:
					sm.emission_energy_multiplier = emission_energy
			elif target is BaseMaterial3D and (mode == "emission" or mode == "both"):
				# non-Standard BaseMaterial3D fallback (albedo + emission exist on BaseMaterial3D)
				var bm := target as BaseMaterial3D
				bm.albedo_color = color
				bm.emission_enabled = true
				bm.emission = color
				if emission_energy >= 0.0:
					bm.emission_energy_multiplier = emission_energy
	return touched


static func _duplicate_with_name(mat: Material, keep_name: String) -> Material:
	var dup: Material = mat.duplicate() as Material
	if dup != null:
		dup.resource_name = keep_name
		if dup is StandardMaterial3D:
			(dup as StandardMaterial3D).resource_local_to_scene = true
		elif dup is BaseMaterial3D:
			(dup as BaseMaterial3D).resource_local_to_scene = true
	else:
		dup = mat
	return dup


## Replace material slots named `mat_name` with `replacement` on every mesh below root.
static func replace_material(root: Node, mat_name: String, replacement: Material) -> int:
	var touched := 0
	for mi in mesh_instances(root):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(i)
			if mat != null and base_material_name(mat) == mat_name:
				mi.set_surface_override_material(i, replacement)
				touched += 1
	return touched


# ---------------------------------------------------------------------------
# Optional shader helpers (CRT scanline overlay, hallucination distortion, triplanar bunker surface)
# ---------------------------------------------------------------------------

static func _load_shader(file_name: String) -> Shader:
	var path := SHADER_DIR + file_name
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Shader:
			return res as Shader
	return null


## Full-screen canvas overlay material: scanlines + subtle film grain + vignette + flicker.
## Put on a ColorRect (mouse_filter = IGNORE) covering the viewport above the HUD or below it.
static func make_crt_overlay(strength: float = 1.0) -> ShaderMaterial:
	var sh := _load_shader("crt_overlay.gdshader")
	if sh == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("overlay_strength", strength)
	m.set_shader_parameter("scanline_strength", 0.16)
	m.set_shader_parameter("grain_strength", 0.05)
	m.set_shader_parameter("vignette_strength", 0.6)
	return m


## Full-screen canvas distortion material for hallucination gas (wave warp + chroma split + violet/green tint).
static func make_hallucination(intensity: float = 0.0) -> ShaderMaterial:
	var sh := _load_shader("hallucination.gdshader")
	if sh == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("intensity", clampf(intensity, 0.0, 1.0))
	return m


## World-space triplanar grimy surface shader (walls / floors / bulkheads built from BoxMesh etc.).
## kind: "concrete" (mossy), "concrete_wet", "steel_rusted", "floor_wet", "hazard_faded".
static func make_bunker_surface(kind: String = "concrete") -> ShaderMaterial:
	var sh := _load_shader("bunker_surface.gdshader")
	if sh == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = sh
	match kind:
		"steel_rusted":
			m.set_shader_parameter("albedo_tex", texture("tex_steel_rust.png"))
			m.set_shader_parameter("tint", Color(0.86, 0.86, 0.84))
			m.set_shader_parameter("world_scale", 0.65)
			m.set_shader_parameter("moss_amount", 0.18)
			m.set_shader_parameter("wetness", 0.12)
			m.set_shader_parameter("overall_roughness", 0.62)
		"floor_wet":
			m.set_shader_parameter("albedo_tex", texture("tex_wet_floor.png"))
			m.set_shader_parameter("orm_tex", texture("tex_wet_floor_orm.png"))
			m.set_shader_parameter("tint", Color(0.90, 0.90, 0.88))
			m.set_shader_parameter("world_scale", 0.42)
			m.set_shader_parameter("moss_amount", 0.35)
			m.set_shader_parameter("wetness", 0.45)
			m.set_shader_parameter("use_orm", 1.0)
		"hazard_faded":
			m.set_shader_parameter("albedo_tex", texture("tex_hazard_faded.png"))
			m.set_shader_parameter("tint", Color(0.92, 0.9, 0.86))
			m.set_shader_parameter("world_scale", 1.2)
			m.set_shader_parameter("moss_amount", 0.12)
			m.set_shader_parameter("wetness", 0.1)
		"concrete_wet":
			m.set_shader_parameter("albedo_tex", texture("tex_concrete_moss.png"))
			m.set_shader_parameter("tint", Color(0.58, 0.60, 0.56))
			m.set_shader_parameter("world_scale", 0.55)
			m.set_shader_parameter("moss_amount", 0.7)
			m.set_shader_parameter("wetness", 0.5)
		_:
			m.set_shader_parameter("albedo_tex", texture("tex_concrete_moss.png"))
			m.set_shader_parameter("tint", Color(0.86, 0.86, 0.82))
			m.set_shader_parameter("world_scale", 0.5)
			m.set_shader_parameter("moss_amount", 0.55)
			m.set_shader_parameter("wetness", 0.2)
	return m
