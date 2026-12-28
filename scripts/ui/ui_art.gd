class_name UIArt
extends RefCounted
## UIArt — fail-soft bridge between Echo Descent's UI scripts and the optional art pack
## (scripts/art/ui_theme.gd = ArtTheme, asset_library.gd = ArtLibrary, material_library.gd = ArtMaterials).
##
## Art scripts are loaded dynamically (no hard class_name dependency) so the UI keeps working
## with the plain bunker palette + default Godot fonts when the art pack is absent:
##   * palette constants below mirror ART_DIRECTION.md §2.4 / ArtTheme (used as colours and fallbacks)
##   * style_* helpers delegate to ArtTheme when present, otherwise apply an equivalent built-in
##     bunker StyleBox / font / colour override so every control still looks right
##   * icon()/item_icon()/crt_material()/hallucination_material() return null when a texture or
##     shader is unavailable — callers skip the icon / overlay in that case.

const THEME_PATH := "res://scripts/art/ui_theme.gd"
const LIBRARY_PATH := "res://scripts/art/asset_library.gd"
const MATERIALS_PATH := "res://scripts/art/material_library.gd"
const ICON_DIR := "res://assets/icons/"

# --- Bunker palette (mirror of ART_DIRECTION §2.4 / ArtTheme; verified by tests) ---
const BG_DEEP := Color(0.043, 0.050, 0.043, 1.0)
const BG_PANEL := Color(0.094, 0.106, 0.090, 0.95)
const BG_RAISED := Color(0.125, 0.141, 0.117, 1.0)
const BG_INSET := Color(0.055, 0.063, 0.055, 1.0)
const BORDER := Color(0.290, 0.306, 0.267, 1.0)
const BORDER_LIGHT := Color(0.420, 0.435, 0.380, 1.0)
const TEXT := Color(0.847, 0.824, 0.753, 1.0)
const TEXT_DIM := Color(0.640, 0.620, 0.553, 1.0)
const TEXT_FAINT := Color(0.478, 0.467, 0.420, 1.0)
const DISABLED := Color(0.373, 0.369, 0.333, 1.0)
const AMBER := Color(0.820, 0.604, 0.263, 1.0)
const AMBER_DIM := Color(0.541, 0.400, 0.180, 1.0)
const AMBER_BG := Color(0.360, 0.271, 0.118, 1.0)
const RUST := Color(0.710, 0.384, 0.235, 1.0)
const RUST_BG := Color(0.290, 0.137, 0.106, 1.0)
const MOSS := Color(0.576, 0.631, 0.373, 1.0)
const MOSS_BG := Color(0.173, 0.200, 0.125, 1.0)
const TEAL := Color(0.498, 0.639, 0.572, 1.0)
const WARNING := Color(0.851, 0.643, 0.255, 1.0)

## Inventory item id -> icon name (ART_DIRECTION.md §11.4 recommended map).
## Expansion M1: the handheld flashlight item is gone (the chest-mounted lamp toggled by F is
## the sole light), so it has no item-icon mapping; the 8 remaining carryable items keep theirs.
const ITEM_ICONS := {
	"walkie_talkie": "radio",
	"battery_pack": "battery",
	"power_cell": "power",
	"keycard": "override",
	"stun_baton": "warning",
	"motion_sensor": "eye",
	"research_data": "research",
	"scrap": "scrap",
}

## Our UI button "kinds" -> ArtTheme button variants (default | primary | danger | success | ghost).
const BUTTON_VARIANTS := {
	"default": "default", "secondary": "default", "normal": "default",
	"primary": "primary", "accent": "primary", "amber": "primary", "warn": "primary", "warning": "primary",
	"danger": "danger", "rust": "danger",
	"success": "success", "moss": "success",
	"ghost": "ghost", "flat": "ghost",
}

## Tuned full-screen CRT overlay presets ("old camera meets modern read-out"):
## visible but soft scanlines, light grain, gentle vignette, faint flicker - never murky.
## Values map onto the existing crt_overlay.gdshader uniforms (overlay_strength,
## scanline_strength, grain_strength, vignette_strength, flicker_strength, scanline_count).
const CRT_PRESETS := {
	"menu": {"overlay": 0.46, "scanline": 0.19, "grain": 0.045, "vignette": 0.55, "flicker": 0.024, "scanline_count": 360.0},
	"hud": {"overlay": 0.33, "scanline": 0.18, "grain": 0.035, "vignette": 0.45, "flicker": 0.020, "scanline_count": 360.0},
	"modal": {"overlay": 0.36, "scanline": 0.17, "grain": 0.035, "vignette": 0.50, "flicker": 0.018, "scanline_count": 360.0},
	"pause": {"overlay": 0.40, "scanline": 0.18, "grain": 0.040, "vignette": 0.52, "flicker": 0.020, "scanline_count": 360.0},
}

## Key aliases accepted by crt_overlay_rect(..., params) / tune_crt_material().
const CRT_PARAM_UNIFORMS := {
	"overlay": "overlay_strength", "overlay_strength": "overlay_strength",
	"scanline": "scanline_strength", "scanline_strength": "scanline_strength",
	"grain": "grain_strength", "grain_strength": "grain_strength",
	"vignette": "vignette_strength", "vignette_strength": "vignette_strength",
	"flicker": "flicker_strength", "flicker_strength": "flicker_strength",
	"scanline_count": "scanline_count", "shade_tint": "shade_tint",
}

## Lightweight CRT-glass backing shader (UI-owned, no screen texture / no backbuffer copy):
## faint horizontal scanlines + soft inner edge shading + a weak top-left glass sheen.
## Drawn BEHIND a panel's content so text contrast is never touched.
const CRT_GLASS_SHADER_CODE := """shader_type canvas_item;
render_mode unshaded, blend_mix;
uniform float glass_strength : hint_range(0.0, 0.35) = 0.07;
uniform float scanline_count = 96.0;
uniform float scan_depth = 0.55;
uniform float edge_soft = 0.10;
uniform float sheen = 0.55;
uniform vec3 glass_tint : source_color = vec3(0.060, 0.080, 0.062);
uniform vec3 phosphor_tint : source_color = vec3(0.42, 0.54, 0.44);
void fragment() {
	vec2 uv = UV;
	float scan = 0.5 + 0.5 * sin(uv.y * scanline_count * 6.2831853);
	float scan_dark = 1.0 - smoothstep(0.30, 0.88, scan);
	vec2 d = min(uv, 1.0 - uv);
	float edge = smoothstep(0.0, edge_soft, min(d.x * 1.2, d.y));
	float inner_shadow = 1.0 - edge;
	float band = smoothstep(0.62, 0.0, uv.x * 0.85 + uv.y * 0.55);
	float sheen_mask = band * sheen * 0.22;
	float s = clamp(glass_strength, 0.0, 0.35);
	vec3 col = mix(glass_tint, phosphor_tint, scan_dark * 0.22 + sheen_mask * 0.35);
	float alpha = s * (0.80 + scan_dark * scan_depth) + inner_shadow * s * 1.1 + sheen_mask * s;
	COLOR = vec4(col, clamp(alpha, 0.0, 0.36));
}
"""

# --- Borderless CRT phosphor message text (old-TV green letters, no boxes) -------------------
const PHOSPHOR := Color(0.50, 0.96, 0.56, 1.0)          # readable phosphor green
const PHOSPHOR_BRIGHT := Color(0.68, 1.0, 0.72, 1.0)    # typed/active line highlight
const PHOSPHOR_DIM := Color(0.38, 0.68, 0.44, 0.96)     # speakers / secondary lines
const PHOSPHOR_AMBER := Color(0.86, 0.70, 0.36, 0.96)   # command / alert prefix
const PHOSPHOR_SHADOW := Color(0.004, 0.012, 0.006, 0.94)

## Tiny UI-owned glyph shader: darkens alternate SCREEN rows across the glyph pixels only
## (~10-14 %), adds a faint flicker and a slight phosphor gain. No box, no screen texture.
const PHOSPHOR_GLYPH_SHADER_CODE := """shader_type canvas_item;
render_mode unshaded, blend_mix;
uniform float scan_dark : hint_range(0.0, 0.4) = 0.12;
uniform float scan_period = 4.0;
uniform float flicker : hint_range(0.0, 0.25) = 0.035;
uniform float phosphor_gain : hint_range(0.8, 1.4) = 1.06;
void fragment() {
	vec4 base = texture(TEXTURE, UV) * COLOR;
	float y = FRAGCOORD.y;
	float band = smoothstep(0.35, 0.95, 0.5 + 0.5 * sin(y * 6.2831853 / max(scan_period, 1.0)));
	float fl = 1.0 - flicker * (0.5 + 0.5 * sin(TIME * 27.0) * sin(TIME * 6.1));
	float k = (1.0 - scan_dark * band) * fl;
	COLOR = vec4(base.rgb * k * phosphor_gain, base.a);
}
"""

static var _checked: bool = false
static var _theme_script: Script = null
static var _library_script: Script = null
static var _materials_script: Script = null
static var _theme_cache: Theme = null
static var _icon_cache: Dictionary = {}
static var _icon_missing: Dictionary = {}
static var _glass_shader: Shader = null
static var _glass_shader_checked: bool = false
static var _glyph_shader: Shader = null
static var _glyph_shader_checked: bool = false


# ===========================================================================
# Art pack loading (cached, fail-soft)
# ===========================================================================

static func _ensure_loaded() -> void:
	if _checked:
		return
	_checked = true
	_theme_script = _load_script(THEME_PATH)
	_library_script = _load_script(LIBRARY_PATH)
	_materials_script = _load_script(MATERIALS_PATH)


static func _load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res != null and res is Script:
		return res as Script
	return null


## Drops cached script handles / theme / icons (tests simulating a missing art pack).
static func reset_cache() -> void:
	_checked = false
	_theme_script = null
	_library_script = null
	_materials_script = null
	_theme_cache = null
	_icon_cache.clear()
	_icon_missing.clear()


static func has_art_theme() -> bool:
	_ensure_loaded()
	return _theme_script != null


static func has_art_library() -> bool:
	_ensure_loaded()
	return _library_script != null


static func has_art_materials() -> bool:
	_ensure_loaded()
	return _materials_script != null


## The ArtTheme Theme resource, or null when the art pack is unavailable.
static func theme() -> Theme:
	_ensure_loaded()
	if _theme_script == null:
		return null
	if _theme_cache == null:
		var t: Variant = _theme_script.call("build_theme")
		if t is Theme:
			_theme_cache = t as Theme
	return _theme_cache


## Applies the bunker theme to a Control/Window root or every themeless Control below a
## CanvasLayer / plain Node. Returns false when the art pack is absent.
static func apply_theme(root: Node) -> bool:
	_ensure_loaded()
	if root == null or _theme_script == null:
		return false
	_theme_script.call("apply_to_root", root)
	return true


## Named palette colour ("accent", "danger", "text", "teal", ...). Falls back to the
## mirrored constants when ArtTheme is missing.
static func color(name: String) -> Color:
	_ensure_loaded()
	if _theme_script != null:
		var c: Variant = _theme_script.call("color", name)
		if typeof(c) == TYPE_COLOR:
			return c as Color
	match name.to_lower():
		"bg_deep", "deep", "soot":
			return BG_DEEP
		"bg", "panel", "panel_bg":
			return BG_PANEL
		"raised", "panel_light":
			return BG_RAISED
		"inset":
			return BG_INSET
		"border":
			return BORDER
		"border_light":
			return BORDER_LIGHT
		"text", "bone":
			return TEXT
		"text_dim":
			return TEXT_DIM
		"text_faint", "disabled":
			return TEXT_FAINT
		"accent", "primary", "amber":
			return AMBER
		"amber_dim":
			return AMBER_DIM
		"amber_bg":
			return AMBER_BG
		"danger", "rust":
			return RUST
		"rust_bg":
			return RUST_BG
		"success", "moss":
			return MOSS
		"moss_bg":
			return MOSS_BG
		"info", "teal":
			return TEAL
		"warning":
			return WARNING
	return TEXT


## Bundled font (Chakra Petch / Share Tech Mono) or the engine fallback font.
## kind: display | display_regular | display_semibold | display_bold | body | heading | mono | readout
static func font(kind: String = "display") -> Font:
	_ensure_loaded()
	if _theme_script != null:
		var f: Variant = _theme_script.call("font", kind)
		if f is Font:
			return f as Font
	if _library_script != null:
		var f2: Variant = _library_script.call("font", kind)
		if f2 is Font:
			return f2 as Font
	var fb: Font = ThemeDB.fallback_font
	if fb == null:
		var ff := FontFile.new()
		fb = ff
	return fb


## SVG icon texture ("radio" or "icon_radio"), or null when missing.
static func icon(icon_name: String) -> Texture2D:
	_ensure_loaded()
	var id: String = icon_name.strip_edges()
	if id == "":
		return null
	if id.begins_with("icon_"):
		id = id.substr(5)
	if _icon_cache.has(id):
		return _icon_cache[id] as Texture2D
	if _icon_missing.has(id):
		return null
	var tex: Texture2D = null
	if _library_script != null:
		var t: Variant = _library_script.call("ui_icon", id)
		if t is Texture2D:
			tex = t as Texture2D
	if tex == null:
		# Direct load keeps icons working even if asset_library.gd is missing.
		var path: String = ICON_DIR + "icon_" + id + ".svg"
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				tex = res as Texture2D
	if tex == null:
		_icon_missing[id] = true
		return null
	_icon_cache[id] = tex
	return tex


## Inventory item id -> icon texture (null when unknown/unavailable).
static func item_icon(item_id: String) -> Texture2D:
	var id: String = str(ITEM_ICONS.get(item_id, ""))
	if id == "":
		return null
	return icon(id)


## Tuned CRT overlay parameters for a named preset ("menu" | "hud" | "modal" | "pause"),
## as a copy callers/tests can inspect. Unknown presets return an empty dictionary.
static func crt_preset(preset: String) -> Dictionary:
	if CRT_PRESETS.has(preset):
		return (CRT_PRESETS[preset] as Dictionary).duplicate()
	return {}


## Applies a CRT preset and/or explicit parameter overrides (short or uniform names) to a
## CRT ShaderMaterial. Unknown keys are ignored; missing uniforms are harmless no-ops.
static func tune_crt_material(mat: ShaderMaterial, preset: String = "", params: Dictionary = {}) -> void:
	if mat == null:
		return
	var cfg: Dictionary = {}
	if CRT_PRESETS.has(preset):
		cfg = (CRT_PRESETS[preset] as Dictionary).duplicate()
	for k_v in params.keys():
		cfg[str(k_v)] = params[k_v]
	for k in cfg.keys():
		var uniform: String = str(CRT_PARAM_UNIFORMS.get(str(k), ""))
		if uniform == "":
			continue
		var v: Variant = cfg[k]
		if uniform == "shade_tint":
			if typeof(v) == TYPE_COLOR:
				mat.set_shader_parameter(uniform, v as Color)
		elif typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
			mat.set_shader_parameter(uniform, float(v))


## Full-rect CRT overlay ColorRect (scanlines + grain + vignette + faint flicker) or null if
## the shader is unavailable. `preset` selects a tuned CRT_PRESETS entry; `params` overrides
## individual uniforms (e.g. {"scanline": 0.2}). mouse_filter is IGNORE so it never blocks input.
static func crt_overlay_rect(strength: float = 0.5, rect_name: String = "CrtOverlay", preset: String = "", params: Dictionary = {}) -> ColorRect:
	var mat: ShaderMaterial = crt_material(strength)
	if mat == null:
		return null
	tune_crt_material(mat, preset, params)
	var rect := ColorRect.new()
	rect.name = rect_name
	rect.color = Color(1.0, 1.0, 1.0, 1.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	rect.set_meta("uiart_crt_preset", preset)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return rect


static func crt_material(strength: float = 0.5) -> ShaderMaterial:
	_ensure_loaded()
	if _materials_script == null:
		return null
	var m: Variant = _materials_script.call("make_crt_overlay", strength)
	if m is ShaderMaterial:
		return m as ShaderMaterial
	return null


## Lightweight CRT "glass" backing for a PanelContainer: faint horizontal scanlines, soft
## inner edge shading and a weak top-left sheen, drawn BEHIND the panel's own content so
## text stays crisp. The rect is named "CrtGlass" and ignores the mouse. Idempotent: calling
## again on the same panel updates the strength and returns the existing layer.
## Returns the glass ColorRect, or null for invalid input.
static func apply_crt_glass(panel: Control, strength: float = 0.07, opts: Dictionary = {}) -> ColorRect:
	if panel == null or not is_instance_valid(panel):
		return null
	var s: float = clampf(strength, 0.0, 0.30)
	if panel.has_meta("uiart_crt_glass"):
		var existing_v: Variant = panel.get_meta("uiart_crt_glass")
		if existing_v is ColorRect and is_instance_valid(existing_v):
			var existing: ColorRect = existing_v as ColorRect
			existing.set_meta("uiart_glass_strength", s)
			if existing.material is ShaderMaterial:
				(existing.material as ShaderMaterial).set_shader_parameter("glass_strength", s)
			if existing.get_parent() == panel and existing.get_index() != 0:
				panel.move_child(existing, 0)
			return existing
	var rect := ColorRect.new()
	rect.name = "CrtGlass"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Visible fallback tint if the inline shader fails to compile (shader overrides COLOR).
	rect.color = Color(0.06, 0.08, 0.062, clampf(s * 0.6, 0.0, 0.16))
	var sh: Shader = _get_glass_shader()
	if sh != null:
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("glass_strength", s)
		for k_v in opts.keys():
			var k: String = str(k_v)
			if k == "scanline_count" or k == "scan_depth" or k == "edge_soft" or k == "sheen":
				var ov: Variant = opts[k_v]
				if typeof(ov) == TYPE_FLOAT or typeof(ov) == TYPE_INT:
					mat.set_shader_parameter(k, float(ov))
		rect.material = mat
	rect.set_meta("uiart_glass_strength", s)
	panel.add_child(rect)
	# Keep the glass behind the panel's own content (drawn first, content above it).
	panel.move_child(rect, 0)
	panel.set_meta("uiart_crt_glass", rect)
	return rect


## Returns the CRT glass layer previously attached to `panel` (or null).
static func crt_glass_for(panel: Control) -> ColorRect:
	if panel == null or not is_instance_valid(panel) or not panel.has_meta("uiart_crt_glass"):
		return null
	var v: Variant = panel.get_meta("uiart_crt_glass")
	if v is ColorRect and is_instance_valid(v):
		return v as ColorRect
	return null


## CRT-bezel panel: bunker `variant` plate with slightly rounder tube-style corners, lit
## border, plus the CRT glass backing (`glass_strength`). Returns the glass rect (or null).
static func style_crt_screen(panel: Control, variant: String = "dialog", glass_strength: float = 0.08, radius: int = 5) -> ColorRect:
	if panel == null:
		return null
	style_panel(panel, variant)
	var sb: StyleBox = panel.get_theme_stylebox("panel")
	if sb is StyleBoxFlat:
		var flat_sb: StyleBoxFlat = (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
		flat_sb.set_corner_radius_all(radius)
		flat_sb.corner_detail = 6
		flat_sb.anti_aliasing = true
		flat_sb.border_color = flat_sb.border_color.lightened(0.05)
		panel.add_theme_stylebox_override("panel", flat_sb)
	return apply_crt_glass(panel, glass_strength)


static func _get_glass_shader() -> Shader:
	if _glass_shader_checked:
		return _glass_shader
	_glass_shader_checked = true
	var sh := Shader.new()
	sh.code = CRT_GLASS_SHADER_CODE
	_glass_shader = sh
	return _glass_shader


## The UI-owned glyph scanline shader (shared by every phosphor message Label), or null.
static func _get_glyph_shader() -> Shader:
	if _glyph_shader_checked:
		return _glyph_shader
	_glyph_shader_checked = true
	var sh := Shader.new()
	sh.code = PHOSPHOR_GLYPH_SHADER_CODE
	_glyph_shader = sh
	return _glyph_shader


## Subtle old-TV scanline + faint flicker material for borderless green message glyphs.
## Applied to Labels via `label.material = ...`; no box, no screen texture, headless-safe.
static func phosphor_material(scan_dark: float = 0.12, scan_period: float = 4.0, flicker: float = 0.035) -> ShaderMaterial:
	var sh: Shader = _get_glyph_shader()
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("scan_dark", clampf(scan_dark, 0.0, 0.4))
	mat.set_shader_parameter("scan_period", maxf(1.0, scan_period))
	mat.set_shader_parameter("flicker", clampf(flicker, 0.0, 0.25))
	mat.set_shader_parameter("phosphor_gain", 1.06)
	return mat


## Styles a Label as borderless phosphor-green CRT message text (green mono font, dark
## outline/shadow for legibility over the 3D view, subtle glyph scanline material). No box.
## Returns the label so calls can be chained.
static func style_message_label(label: Label, font_size: int = 14, color: Color = PHOSPHOR, font_kind: String = "mono", wrap: bool = true) -> Label:
	if label == null:
		return null
	label.add_theme_font_override("font", font(font_kind))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	# Dark outline + soft drop shadow keep green letters readable over the 3D scene (no plate).
	label.add_theme_color_override("font_outline_color", PHOSPHOR_SHADOW)
	label.add_theme_constant_override("outline_size", 5 if font_size >= 13 else 4)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.62))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.material = phosphor_material()
	return label


## Hallucination post-process material (wave warp + chroma split + violet/moss bands), or null.
static func hallucination_material() -> ShaderMaterial:
	_ensure_loaded()
	if _materials_script == null:
		return null
	var m: Variant = _materials_script.call("make_hallucination", 0.0)
	if m is ShaderMaterial:
		return m as ShaderMaterial
	return null


## Small TextureRect helper for labels/rows/buttons that cannot host a Button icon.
static func icon_rect(icon_name: String, px: float = 16.0, tint: Color = Color(1, 1, 1, 1)) -> TextureRect:
	var r := TextureRect.new()
	r.texture = icon(icon_name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.modulate = tint
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.visible = r.texture != null
	return r


# ===========================================================================
# Per-control styling (delegates to ArtTheme, with an equivalent built-in fallback)
# ===========================================================================

static func button_variant(variant: String) -> String:
	var key: String = variant.to_lower()
	if BUTTON_VARIANTS.has(key):
		return str(BUTTON_VARIANTS[key])
	return "default"


## Records the intended font size on a button so it survives repeated style_button() calls.
static func set_button_font_size(button: Button, font_size: int) -> void:
	if button == null:
		return
	button.set_meta("uiart_font_size", font_size)
	button.add_theme_font_size_override("font_size", font_size)


## Style a Button. variant: default | secondary | primary | success | danger | ghost (aliases accepted).
static func style_button(button: Button, variant: String = "default") -> void:
	if button == null:
		return
	_ensure_loaded()
	var v: String = button_variant(variant)
	if _theme_script != null:
		_theme_script.call("style_button", button, v)
	else:
		_fb_style_button(button, v)
	# Godot's get_meta(name, null) reports a missing-meta error, so probe with has_meta first.
	if button.has_meta("uiart_font_size"):
		var size_v: Variant = button.get_meta("uiart_font_size")
		if typeof(size_v) == TYPE_INT or typeof(size_v) == TYPE_FLOAT:
			button.add_theme_font_size_override("font_size", int(size_v))
	# Every styled button gets the soft hover cue + default click cue exactly once.
	attach_button_sfx(button)


## Style a Button with an SVG icon (icon_name without "icon_" prefix). Unknown icons are skipped.
static func style_icon_button(button: Button, icon_name: String, text: String = "", variant: String = "default") -> void:
	if button == null:
		return
	style_button(button, variant)
	if text != "":
		button.text = text
	var tex: Texture2D = icon(icon_name)
	if tex != null:
		button.icon = tex
		button.expand_icon = false
		button.add_theme_constant_override("icon_max_width", 24)


## Style a Panel / PanelContainer. variant: panel | raised | dialog | inset | hud | terminal | transparent.
static func style_panel(panel: Control, variant: String = "panel") -> void:
	if panel == null:
		return
	_ensure_loaded()
	if _theme_script != null:
		_theme_script.call("style_panel", panel, variant.to_lower())
		return
	var sb: StyleBox = _fb_panel_box(variant.to_lower())
	panel.add_theme_stylebox_override("panel", sb)


## Style a Label. variant: body | heading | subheading | caption | title | mono | value | warning | danger | success | dim.
static func style_label(label: Label, variant: String = "body") -> void:
	if label == null:
		return
	_ensure_loaded()
	if _theme_script != null:
		_theme_script.call("style_label", label, variant.to_lower())
		return
	_fb_style_label(label, variant.to_lower())


## Apply a bundled font + size to any Control (labels, buttons, inputs...).
static func apply_font(control: Control, kind: String = "display", size: int = 16) -> void:
	if control == null:
		return
	_ensure_loaded()
	if _theme_script != null:
		_theme_script.call("apply_font", control, kind, size)
		return
	control.add_theme_font_override("font", font(kind))
	control.add_theme_font_size_override("font_size", size)


## Style a ProgressBar with a custom fill colour.
static func style_progress(bar: ProgressBar, fill_color: Color = AMBER) -> void:
	if bar == null:
		return
	_ensure_loaded()
	if _theme_script != null:
		_theme_script.call("style_progress", bar, fill_color)
		return
	bar.add_theme_stylebox_override("background", box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), 1, 1, 0, 0, false))
	bar.add_theme_stylebox_override("fill", flat(fill_color))
	bar.add_theme_font_override("font", font("mono"))
	bar.add_theme_font_size_override("font_size", 13)
	bar.add_theme_color_override("font_color", TEXT)


## Style a LineEdit / TextEdit as a dark CRT input field.
static func style_input(field: Control) -> void:
	if field == null:
		return
	_ensure_loaded()
	if _theme_script != null:
		_theme_script.call("style_input", field)
		return
	field.add_theme_stylebox_override("normal", box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), 1, 2, 10, 7, false))
	field.add_theme_stylebox_override("focus", box(BG_INSET, AMBER_DIM, 2, 2, 10, 7, true))
	field.add_theme_stylebox_override("read_only", box(Color(0.071, 0.075, 0.067, 1.0), Color(0.157, 0.165, 0.137, 1.0), 1, 2, 10, 7, false))
	field.add_theme_color_override("font_color", TEXT)
	field.add_theme_color_override("font_placeholder_color", TEXT_FAINT)
	field.add_theme_color_override("caret_color", AMBER)
	field.add_theme_color_override("selection_color", Color(0.820, 0.604, 0.263, 0.30))
	field.add_theme_font_override("font", font("mono"))
	field.add_theme_font_size_override("font_size", 15)


# ===========================================================================
# Built-in StyleBox builders (also used by UI scripts for tinted/dynamic elements)
# ===========================================================================

## Boxy stamped-steel plate: 2 px top/left "lit edge", 1 px right, 2 px bottom when heavy.
static func box(bg: Color, border: Color, border_w: int = 1, radius: int = 2, pad_x: int = 12, pad_y: int = 8, heavy: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	if heavy:
		sb.border_width_left = maxi(2, border_w)
		sb.border_width_top = maxi(2, border_w)
		sb.border_width_right = border_w
		sb.border_width_bottom = maxi(2, border_w)
	else:
		sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 2
	sb.content_margin_left = float(pad_x)
	sb.content_margin_right = float(pad_x)
	sb.content_margin_top = float(pad_y)
	sb.content_margin_bottom = float(pad_y)
	sb.anti_aliasing = true
	return sb


static func box_asym(bg: Color, border: Color, left: int, top: int, right: int, bottom: int, radius: int = 2) -> StyleBoxFlat:
	var sb := box(bg, border, 1, radius, left, top, false)
	sb.content_margin_right = float(right)
	sb.content_margin_bottom = float(bottom)
	return sb


static func flat(bg: Color, pad_x: int = 0, pad_y: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 0
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = float(pad_x)
	sb.content_margin_right = float(pad_x)
	sb.content_margin_top = float(pad_y)
	sb.content_margin_bottom = float(pad_y)
	return sb


static func with_shadow(sb: StyleBoxFlat, size: int = 6, offset: Vector2 = Vector2(0, 3)) -> StyleBoxFlat:
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	sb.shadow_size = size
	sb.shadow_offset = offset
	return sb


# ===========================================================================
# Fallback styling (used only when ArtTheme is missing)
# ===========================================================================

static func _fb_button_boxes(variant: String) -> Dictionary:
	var bg_normal := Color(0.145, 0.163, 0.137, 1.0)
	var bg_hover := Color(0.176, 0.196, 0.161, 1.0)
	var bg_pressed := Color(0.075, 0.086, 0.075, 1.0)
	var bg_disabled := Color(0.090, 0.098, 0.082, 1.0)
	var bd := BORDER
	var bd_hover := AMBER_DIM
	var bd_pressed := Color(0.227, 0.239, 0.204, 1.0)
	var fg := TEXT
	var fg_hover := Color(0.937, 0.914, 0.839, 1.0)
	var fg_pressed := AMBER
	var fg_disabled := DISABLED
	match variant:
		"primary":
			bg_normal = AMBER_BG
			bg_hover = Color(0.435, 0.329, 0.149, 1.0)
			bg_pressed = Color(0.227, 0.169, 0.071, 1.0)
			bg_disabled = Color(0.137, 0.125, 0.094, 1.0)
			bd = AMBER
			bd_hover = Color(0.937, 0.722, 0.345, 1.0)
			bd_pressed = AMBER_DIM
			fg = Color(0.949, 0.918, 0.839, 1.0)
			fg_hover = Color(1.0, 0.961, 0.875, 1.0)
			fg_pressed = AMBER
			fg_disabled = Color(0.39, 0.361, 0.306, 1.0)
		"danger":
			bg_normal = RUST_BG
			bg_hover = Color(0.365, 0.180, 0.137, 1.0)
			bg_pressed = Color(0.180, 0.086, 0.071, 1.0)
			bg_disabled = Color(0.129, 0.102, 0.090, 1.0)
			bd = RUST
			bd_hover = Color(0.855, 0.490, 0.306, 1.0)
			bd_pressed = Color(0.529, 0.251, 0.161, 1.0)
			fg = Color(0.933, 0.878, 0.824, 1.0)
			fg_hover = Color(1.0, 0.933, 0.878, 1.0)
			fg_pressed = RUST
			fg_disabled = Color(0.38, 0.322, 0.314, 1.0)
		"success":
			bg_normal = MOSS_BG
			bg_hover = Color(0.227, 0.267, 0.157, 1.0)
			bg_pressed = Color(0.102, 0.122, 0.078, 1.0)
			bg_disabled = Color(0.094, 0.102, 0.082, 1.0)
			bd = MOSS
			bd_hover = Color(0.686, 0.741, 0.467, 1.0)
			bd_pressed = Color(0.373, 0.420, 0.227, 1.0)
			fg = Color(0.914, 0.918, 0.847, 1.0)
			fg_hover = Color(0.973, 0.976, 0.918, 1.0)
			fg_pressed = MOSS
			fg_disabled = Color(0.34, 0.349, 0.298, 1.0)
		"ghost":
			bg_normal = Color(0.075, 0.086, 0.075, 0.0)
			bg_hover = Color(0.145, 0.163, 0.137, 0.85)
			bg_pressed = Color(0.075, 0.086, 0.075, 0.95)
			bd = Color(0.29, 0.306, 0.267, 0.0)
			bd_hover = AMBER_DIM
			bd_pressed = BORDER
			fg = TEXT_DIM
			fg_hover = TEXT
			fg_pressed = AMBER
	return {
		"normal": box(bg_normal, bd, 1, 2, 14, 8, true),
		"hover": box(bg_hover, bd_hover, 1, 2, 14, 8, true),
		"pressed": box_asym(bg_pressed, bd_pressed, 14, 9, 14, 7, 2),
		"disabled": box(bg_disabled, Color(0.204, 0.216, 0.184, 1.0), 1, 2, 14, 8, false),
		"focus": box(Color(0, 0, 0, 0), Color(0.820, 0.604, 0.263, 0.9), 1, 2, 14, 8, false),
		"fg": fg, "fg_hover": fg_hover, "fg_pressed": fg_pressed, "fg_disabled": fg_disabled,
	}


static func _fb_style_button(button: Button, variant: String) -> void:
	var b: Dictionary = _fb_button_boxes(variant)
	button.add_theme_stylebox_override("normal", b["normal"])
	button.add_theme_stylebox_override("hover", b["hover"])
	button.add_theme_stylebox_override("pressed", b["pressed"])
	button.add_theme_stylebox_override("hover_pressed", b["pressed"])
	button.add_theme_stylebox_override("disabled", b["disabled"])
	button.add_theme_stylebox_override("focus", b["focus"])
	button.add_theme_color_override("font_color", b["fg"])
	button.add_theme_color_override("font_hover_color", b["fg_hover"])
	button.add_theme_color_override("font_pressed_color", b["fg_pressed"])
	button.add_theme_color_override("font_hover_pressed_color", b["fg_pressed"])
	button.add_theme_color_override("font_focus_color", b["fg_hover"])
	button.add_theme_color_override("font_disabled_color", b["fg_disabled"])
	button.add_theme_color_override("icon_normal_color", b["fg"])
	button.add_theme_color_override("icon_hover_color", b["fg_hover"])
	button.add_theme_color_override("icon_pressed_color", b["fg_pressed"])
	button.add_theme_color_override("icon_disabled_color", b["fg_disabled"])
	button.add_theme_font_override("font", font("display_semibold"))
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_constant_override("h_separation", 8)
	button.add_theme_constant_override("outline_size", 0)


static func _fb_panel_box(variant: String) -> StyleBox:
	match variant:
		"raised", "dialog", "window":
			return with_shadow(box(BG_RAISED, Color(0.365, 0.380, 0.322, 1.0), 1, 3, 20, 16, true), 10, Vector2(0, 4))
		"inset":
			return box(BG_INSET, Color(0.196, 0.208, 0.176, 1.0), 1, 2, 10, 8, false)
		"hud":
			return with_shadow(box(Color(0.066, 0.078, 0.066, 0.82), Color(0.267, 0.278, 0.243, 0.85), 1, 2, 10, 8, true), 4, Vector2(0, 2))
		"terminal", "crt":
			return with_shadow(box(Color(0.043, 0.055, 0.047, 0.97), Color(0.239, 0.286, 0.247, 1.0), 1, 3, 16, 12, true), 8, Vector2(0, 3))
		"transparent":
			return flat(Color(0, 0, 0, 0))
	return with_shadow(box(BG_PANEL, BORDER, 1, 2, 16, 12, true), 6, Vector2(0, 3))


static func _fb_style_label(label: Label, variant: String) -> void:
	var col: Color = TEXT
	var kind: String = "display_regular"
	var size: int = 16
	match variant:
		"title":
			col = TEXT
			kind = "display_bold"
			size = 34
		"heading":
			col = AMBER
			kind = "display_bold"
			size = 22
		"subheading":
			col = TEXT
			kind = "display_semibold"
			size = 18
		"caption":
			col = TEXT_FAINT
			kind = "display_regular"
			size = 13
		"mono", "readout":
			col = TEAL
			kind = "mono"
			size = 15
		"value":
			col = AMBER
			kind = "mono"
			size = 18
		"warning":
			col = WARNING
			kind = "display_semibold"
			size = 16
		"danger":
			col = RUST
			kind = "display_semibold"
			size = 16
		"success":
			col = MOSS
			kind = "display_semibold"
			size = 16
		"dim":
			col = TEXT_DIM
			kind = "display_regular"
			size = 15
	label.add_theme_color_override("font_color", col)
	label.add_theme_font_override("font", font(kind))
	label.add_theme_font_size_override("font_size", size)


# ===========================================================================
# Motion / micro-feedback helpers (Milestone 6.5 - deterministic, no Tweens)
# ===========================================================================
## Shared blink timing for the CRT typewriter cursor (subtitle / notification / intro).
const CURSOR_BLINK_PERIOD := 0.9
const CURSOR_BLINK_ON := 0.55
## CRT "power settle" duration for modal open / close transitions.
const MODAL_FX_DURATION := 0.16
## Hotbar selection / use / pickup pulse.
const SLOT_PULSE_DURATION := 0.22
## Walkie chip change flash (the old battery-bar flash was removed with the decluttered HUD).
const RADIO_FLASH_DURATION := 0.20


## True while the block cursor is lit for a local blink clock that starts at 0 when a
## line begins typing: on for 0..0.55 s, off for 0.55..0.9 s, repeating every 0.9 s.
static func cursor_blink_on(clock: float) -> bool:
	return fposmod(clock, CURSOR_BLINK_PERIOD) < CURSOR_BLINK_ON


## Normalised 0..1 bell used by short pulses/flashes (0 at both ends, 1 at the midpoint).
static func pulse_bell(remaining: float, duration: float) -> float:
	if remaining <= 0.0 or duration <= 0.0:
		return 0.0
	var k: float = clampf(1.0 - remaining / duration, 0.0, 1.0)
	return sin(k * PI)


## CRT power-on / power-off envelope for a modal frame. `elapsed` runs 0..duration.
## Pure math snapshot for tests: {k, progress, alpha, scale_x, scale_y, brightness,
## tint, glow, finished}.
static func modal_fx_sample(elapsed: float, duration: float, closing: bool = false) -> Dictionary:
	var dur: float = maxf(duration, 0.001)
	var k: float = clampf(elapsed / dur, 0.0, 1.0)
	var p: float = (1.0 - k) if closing else k      # 0 = collapsed/off, 1 = settled/open
	var e: float = 1.0 - pow(1.0 - p, 3.0)          # ease-out cubic
	var glow: float = sin(clampf(p, 0.0, 1.0) * PI) # soft CRT flare mid-transition
	var brightness: float = lerpf(0.72, 1.0, e) + (0.20 if not closing else 0.12) * glow
	var tint: Color = Color(0.80, 1.0, 0.86, 1.0).lerp(Color.WHITE, e)
	var alpha_open: float = clampf(0.22 + 0.78 * e, 0.0, 1.0)
	var alpha_close: float = clampf(0.15 + 0.85 * e, 0.0, 1.0)
	return {
		"k": k,
		"progress": p,
		"alpha": alpha_close if closing else alpha_open,
		"scale_x": lerpf(0.972, 1.0, e),
		"scale_y": lerpf(0.90, 1.0, e),
		"brightness": brightness,
		"tint": tint,
		"glow": glow,
		"finished": k >= 1.0,
	}


## Applies the CRT power envelope to a Control (scale around centre + tinted brightness).
## Returns true while the transition is still running; at k >= 1.0 the control is reset
## exactly to scale (1,1) / modulate white and false is returned (no permanent drift).
static func apply_modal_fx(ctrl: Control, elapsed: float, duration: float, closing: bool = false) -> bool:
	if ctrl == null or not is_instance_valid(ctrl):
		return false
	var s: Dictionary = modal_fx_sample(elapsed, duration, closing)
	if bool(s.get("finished", false)):
		reset_modal_fx(ctrl)
		return false
	if ctrl.size.x > 1.0 and ctrl.size.y > 1.0:
		ctrl.pivot_offset = ctrl.size * 0.5
	ctrl.scale = Vector2(float(s.get("scale_x", 1.0)), float(s.get("scale_y", 1.0)))
	var br: float = float(s.get("brightness", 1.0))
	var tint: Color = s.get("tint", Color.WHITE) as Color
	ctrl.modulate = Color(br * tint.r, br * tint.g, br * tint.b, float(s.get("alpha", 1.0)))
	return true


## Exact reset of a modal frame's transition transform / tint (idle state).
static func reset_modal_fx(ctrl: Control) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	ctrl.scale = Vector2.ONE
	ctrl.modulate = Color.WHITE


## Temporarily makes a Control subtree click-through (blocked = true) or restores every
## node's original mouse_filter (blocked = false). Used while a modal's CRT power-off
## fades so the closing frame never swallows clicks or re-fires its buttons; original
## filters are kept in metadata, so restoring is exact and idempotent.
static func set_subtree_mouse_blocked(root: Control, blocked: bool) -> void:
	if root == null or not is_instance_valid(root):
		return
	if blocked:
		if not root.has_meta("m65_mf"):
			root.set_meta("m65_mf", root.mouse_filter)
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	elif root.has_meta("m65_mf"):
		var v: Variant = root.get_meta("m65_mf")
		if typeof(v) == TYPE_INT:
			root.mouse_filter = int(v)
		root.remove_meta("m65_mf")
	for ch in root.get_children():
		if ch is Control:
			set_subtree_mouse_blocked(ch as Control, blocked)


# ===========================================================================
# UI audio (Milestone 6.5 audio phase) - centralized UI cue routing via ArtAudio
# ===========================================================================
## The only sound ids the UI layer may play. Gameplay cues (item_pickup, item_equip, walkie_*,
## chest_lamp_*, ...) belong to Gameplay and are rejected by play_ui_sfx() so the UI can never
## duplicate them.
const UI_SFX_IDS: Array[String] = [
	"ui_hover", "ui_click", "ui_confirm", "ui_error", "ui_modal_open", "ui_modal_close",
	"ui_typing_tick", "ui_ready_confirm",
]
## Mix trims (dB) per UI cue: quiet hover + typing ticks, firm confirm/ready, moderate modal chirps.
const UI_SFX_DB := {
	"ui_hover": -16.0,
	"ui_click": -8.0,
	"ui_confirm": -6.5,
	"ui_error": -7.0,
	"ui_modal_open": -8.5,
	"ui_modal_close": -8.5,
	"ui_typing_tick": -19.0,
	"ui_ready_confirm": -5.5,
}
const UI_HOVER_GLOBAL_MIN_MSEC := 50
const UI_HOVER_BUTTON_MIN_MSEC := 140

static var _ui_sfx_counts: Dictionary = {}
static var _ui_sfx_last: String = ""
static var _ui_sfx_parent: Node = null
static var _ui_hover_last_msec: int = -100000

class _ButtonSfxRelay extends RefCounted:
	func on_hover(btn: BaseButton) -> void:
		UIArt._handle_button_hover(btn)

	func on_pressed(btn: BaseButton) -> void:
		UIArt._handle_button_pressed(btn)


static func ui_sfx_ids() -> Array[String]:
	return UI_SFX_IDS.duplicate()


static func is_ui_sfx_id(id: String) -> bool:
	return UI_SFX_IDS.has(id.strip_edges().to_lower())


## Mix trim for a UI cue (unknown -> -8 dB).
static func ui_sfx_db(id: String) -> float:
	var key: String = id.strip_edges().to_lower()
	if UI_SFX_DB.has(key):
		return float(UI_SFX_DB[key])
	return -8.0


## True when the cue's WAV is available through ArtAudio.
static func has_ui_sfx(id: String) -> bool:
	if not is_ui_sfx_id(id):
		return false
	return ArtAudio.has_sound(id)


## Central one-shot helper: plays one of UI_SFX_IDS on the UI bus through ArtAudio
## (auto-freed on finished), parented under `parent`. `extra_db` is added to the per-id mix
## trim. Unknown / non-UI ids (e.g. item_pickup, walkie_on) are ignored -> null, so the UI
## can never duplicate gameplay cues. Safe with null / invalid / out-of-tree parents.
## Stats: ui_sfx_count(id) / ui_sfx_last() / reset_ui_sfx_stats() (deterministic tests).
static func play_ui_sfx(parent: Node, id: String, extra_db: float = 0.0, pitch: float = 1.0) -> AudioStreamPlayer:
	var sid: String = id.strip_edges().to_lower()
	if not UI_SFX_IDS.has(sid):
		return null
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	if not ArtAudio.has_sound(sid):
		return null
	var db: float = clampf(ui_sfx_db(sid) + extra_db, -40.0, 0.0)
	var p: AudioStreamPlayer = ArtAudio.play_one_shot(parent, sid, db, maxf(0.05, pitch), "UI")
	if p == null:
		return null
	_ui_sfx_last = sid
	_ui_sfx_parent = parent
	_ui_sfx_counts[sid] = int(_ui_sfx_counts.get(sid, 0)) + 1
	return p


## Rate-limited hover cue: at most one ui_hover per button every UI_HOVER_BUTTON_MIN_MSEC and
## never faster than UI_HOVER_GLOBAL_MIN_MSEC across the whole UI (no machine-gun hover).
## `now_msec` (<0 = real clock) keeps tests deterministic.
static func play_ui_hover(parent: Node, source: Control = null, now_msec: int = -1) -> AudioStreamPlayer:
	var now: int = now_msec if now_msec >= 0 else Time.get_ticks_msec()
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	if source != null and is_instance_valid(source) and source.has_meta("ui_hover_msec"):
		var prev_v: Variant = source.get_meta("ui_hover_msec")
		if typeof(prev_v) == TYPE_INT or typeof(prev_v) == TYPE_FLOAT:
			if now - int(prev_v) < UI_HOVER_BUTTON_MIN_MSEC:
				return null
	if _ui_hover_last_msec > -99999 and now - _ui_hover_last_msec < UI_HOVER_GLOBAL_MIN_MSEC:
		return null
	if source != null and is_instance_valid(source):
		source.set_meta("ui_hover_msec", now)
	_ui_hover_last_msec = now
	return play_ui_sfx(parent, "ui_hover")


## Typewriter tick cue (quiet, -19 dB, deterministic caller-side character/pitch cadence).
static func play_ui_typing_tick(parent: Node, pitch: float = 1.0) -> AudioStreamPlayer:
	return play_ui_sfx(parent, "ui_typing_tick", 0.0, pitch)


static func ui_sfx_count(id: String) -> int:
	return int(_ui_sfx_counts.get(id.strip_edges().to_lower(), 0))


static func ui_sfx_last() -> String:
	return _ui_sfx_last


static func ui_sfx_last_parent() -> Node:
	return _ui_sfx_parent if _ui_sfx_parent != null and is_instance_valid(_ui_sfx_parent) else null


static func get_ui_sfx_stats() -> Dictionary:
	return {"counts": _ui_sfx_counts.duplicate(), "last": _ui_sfx_last, "hover_last_msec": _ui_hover_last_msec}


static func reset_ui_sfx_stats() -> void:
	_ui_sfx_counts.clear()
	_ui_sfx_last = ""
	_ui_sfx_parent = null
	_ui_hover_last_msec = -100000


## Closest stable audio parent for a control: the enclosing CanvasLayer (HubUI / AirlockUI /
## PauseMenu / HUD / IntroCutscene) or the top-level scene Control (MainMenu / HostSettings),
## so cue players live and die with their UI layer and free on scene change.
static func ui_audio_parent(node: Node) -> Node:
	if node == null or not is_instance_valid(node) or not node.is_inside_tree():
		return null
	var tree: SceneTree = node.get_tree()
	if tree == null:
		return null
	var n: Node = node
	while n != null:
		if n is CanvasLayer:
			return n
		var p: Node = n.get_parent()
		if p == null or p == tree.root:
			return n
		n = p
	return tree.root


## Wires a button's hover + pressed cues once (idempotent). Called automatically by
## style_button(); call manually for custom-styled buttons (slot plates, swatches, checks).
static func attach_button_sfx(button: BaseButton) -> void:
	if button == null or not is_instance_valid(button):
		return
	if button.has_meta("ui_sfx_wired"):
		return
	button.set_meta("ui_sfx_wired", true)
	# Signal connections to a RefCounted method do NOT keep the object alive in Godot 4,
	# so the relay is referenced from the button's metadata (freed together with it).
	var relay := _ButtonSfxRelay.new()
	button.set_meta("ui_sfx_relay", relay)
	button.mouse_entered.connect(relay.on_hover.bind(button))
	button.pressed.connect(relay.on_pressed.bind(button))


## Per-button audio mapping: mode "click" (default), "confirm", "error", "ready_confirm" or
## "none" (the handler plays its own outcome cue). `hover_enabled=false` silences hover only.
static func set_button_sfx(button: BaseButton, mode: String = "click", hover_enabled: bool = true) -> void:
	if button == null or not is_instance_valid(button):
		return
	button.set_meta("ui_sfx_mode", mode)
	button.set_meta("ui_sfx_hover", hover_enabled)
	attach_button_sfx(button)


static func _handle_button_hover(btn: BaseButton) -> void:
	if btn == null or not is_instance_valid(btn) or not btn.is_inside_tree():
		return
	if btn.has_meta("ui_sfx_hover") and not bool(btn.get_meta("ui_sfx_hover")):
		return
	var parent: Node = ui_audio_parent(btn)
	if parent == null:
		return
	play_ui_hover(parent, btn as Control if btn is Control else null)


static func _handle_button_pressed(btn: BaseButton) -> void:
	if btn == null or not is_instance_valid(btn) or not btn.is_inside_tree() or btn.disabled:
		return
	var mode: String = "click"
	if btn.has_meta("ui_sfx_mode"):
		mode = str(btn.get_meta("ui_sfx_mode"))
	var id: String = ""
	match mode:
		"click":
			id = "ui_click"
		"confirm":
			id = "ui_confirm"
		"error":
			id = "ui_error"
		"ready_confirm":
			id = "ui_ready_confirm"
		_:
			return
	var parent: Node = ui_audio_parent(btn)
	if parent == null:
		return
	play_ui_sfx(parent, id)


# ===========================================================================
# Private Tailnet host config (friend-only launcher args; NetworkManager owns the state)
# ===========================================================================
## Guarded reads of the NetworkManager tailnet API (all methods optional until the network
## build lands): host string ("" when none), UDP port (default 8910), "host:port" address,
## and configured flag. UI code never parses launcher args or stores an address itself.
const TAILNET_DEFAULT_PORT := 8910

static func tailnet_host(nm: Object) -> String:
	if nm == null or not is_instance_valid(nm) or not nm.has_method("get_tailnet_host"):
		return ""
	var v: Variant = nm.call("get_tailnet_host")
	if typeof(v) != TYPE_STRING:
		return ""
	return str(v).strip_edges()

static func tailnet_port(nm: Object) -> int:
	if nm != null and is_instance_valid(nm) and nm.has_method("get_tailnet_port"):
		var v: Variant = nm.call("get_tailnet_port")
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			var p: int = int(v)
			if p > 0 and p <= 65535:
				return p
	return TAILNET_DEFAULT_PORT

static func tailnet_address(nm: Object) -> String:
	if nm != null and is_instance_valid(nm) and nm.has_method("get_tailnet_address"):
		var v: Variant = nm.call("get_tailnet_address")
		if typeof(v) == TYPE_STRING and str(v).strip_edges() != "":
			return str(v).strip_edges()
	var h: String = tailnet_host(nm)
	if h == "":
		return ""
	return "%s:%d" % [h, tailnet_port(nm)]

static func tailnet_configured(nm: Object) -> bool:
	if nm != null and is_instance_valid(nm) and nm.has_method("is_tailnet_configured"):
		var v: Variant = nm.call("is_tailnet_configured")
		if typeof(v) == TYPE_BOOL:
			return bool(v)
	return tailnet_host(nm) != ""


## Convenience snapshot for the menu / HUD: {configured, host, port, address}. "configured"
## is only true when the flag is set AND an address is available.
static func tailnet_snapshot(nm: Object) -> Dictionary:
	var host: String = tailnet_host(nm)
	var port: int = tailnet_port(nm)
	var address: String = tailnet_address(nm)
	var configured: bool = tailnet_configured(nm) and host != "" and address != ""
	return {"configured": configured, "host": host, "port": port, "address": address}
