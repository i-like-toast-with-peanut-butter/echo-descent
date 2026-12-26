class_name ArtTheme
extends RefCounted
## Echo Descent - analog bunker terminal UI theme ("derelict Cold-War console", not glossy sci-fi).
##
## Palette: graphite / grey-green panels, worn steel borders, off-white/bone text, muted amber
## primary accent, rust for danger, moss for success, dim CRT teal for info. Boxy corners (2-3 px),
## double-thickness top/left borders to fake old stamped steel, no gradients or neon glows.
##
## Fonts: "display"/"display_regular" (Chakra Petch Regular), "display_semibold" (SemiBold),
## "display_bold" (Bold), "mono"/"readout" (Share Tech Mono). Falls back to ThemeDB.fallback_font.
##
## Usage (later integration in UI scripts):
##   ArtTheme.apply_to_root(self)                      # root Control / CanvasLayer
##   ArtTheme.style_button(ok_button, "primary")       # variants: default primary danger success ghost
##   ArtTheme.style_panel(panel, "dialog")             # variants: panel raised dialog inset hud terminal
##   ArtTheme.style_progress(battery_bar, ArtTheme.color("accent"))
##   ArtTheme.apply_font(title_label, "display_bold", 30)

# --- Palette (sRGB) ---------------------------------------------------------------------------
const BG_DEEP := Color(0.043, 0.050, 0.043, 1.0)       # #0b0d0b near-black soot
const BG_PANEL := Color(0.094, 0.106, 0.090, 0.95)     # #181b17 graphite-green plate
const BG_RAISED := Color(0.125, 0.141, 0.117, 1.0)     # #20241e
const BG_INSET := Color(0.055, 0.063, 0.055, 1.0)      # #0e100e
const BORDER := Color(0.290, 0.306, 0.267, 1.0)        # worn steel #4a4e44
const BORDER_LIGHT := Color(0.420, 0.435, 0.380, 1.0)  # #6b6f61
const TEXT := Color(0.847, 0.824, 0.753, 1.0)          # bone #d8d2c0
const TEXT_DIM := Color(0.640, 0.620, 0.553, 1.0)      # #a39e8d
const TEXT_FAINT := Color(0.478, 0.467, 0.420, 1.0)    # #7a776b
const DISABLED := Color(0.373, 0.369, 0.333, 1.0)      # #5f5e55
const AMBER := Color(0.820, 0.604, 0.263, 1.0)         # #d19a43 muted ochre lamp
const AMBER_DIM := Color(0.541, 0.400, 0.180, 1.0)     # #8a662e
const AMBER_BG := Color(0.360, 0.271, 0.118, 1.0)      # #5c451e
const RUST := Color(0.710, 0.384, 0.235, 1.0)          # #b5623c
const RUST_BG := Color(0.290, 0.137, 0.106, 1.0)       # #4a231b
const MOSS := Color(0.576, 0.631, 0.373, 1.0)          # #93a15f
const MOSS_BG := Color(0.173, 0.200, 0.125, 1.0)       # #2c3320
const TEAL := Color(0.498, 0.639, 0.572, 1.0)          # #7fa392 old CRT teal-green
const WARNING := Color(0.851, 0.643, 0.255, 1.0)       # #d9a441

const COLOR_ALIASES := {
	"bg_deep": BG_DEEP, "deep": BG_DEEP, "soot": BG_DEEP,
	"bg": BG_PANEL, "panel": BG_PANEL, "panel_bg": BG_PANEL,
	"raised": BG_RAISED, "panel_light": BG_RAISED,
	"inset": BG_INSET,
	"border": BORDER, "border_light": BORDER_LIGHT,
	"text": TEXT, "bone": TEXT, "text_dim": TEXT_DIM, "text_faint": TEXT_FAINT, "disabled": DISABLED,
	"accent": AMBER, "primary": AMBER, "amber": AMBER, "amber_dim": AMBER_DIM, "amber_bg": AMBER_BG,
	"warning": WARNING,
	"danger": RUST, "rust": RUST, "rust_bg": RUST_BG,
	"success": MOSS, "moss": MOSS, "moss_bg": MOSS_BG,
	"info": TEAL, "teal": TEAL,
	"shadow": Color(0.0, 0.0, 0.0, 0.55),
}

const FONT_FILES := {
	"display": "res://assets/fonts/ChakraPetch-Regular.ttf",
	"display_regular": "res://assets/fonts/ChakraPetch-Regular.ttf",
	"display_semibold": "res://assets/fonts/ChakraPetch-SemiBold.ttf",
	"display_bold": "res://assets/fonts/ChakraPetch-Bold.ttf",
	"body": "res://assets/fonts/ChakraPetch-Regular.ttf",
	"heading": "res://assets/fonts/ChakraPetch-Bold.ttf",
	"mono": "res://assets/fonts/ShareTechMono-Regular.ttf",
	"readout": "res://assets/fonts/ShareTechMono-Regular.ttf",
}

static var _theme: Theme = null
static var _font_cache: Dictionary = {}


# ---------------------------------------------------------------------------
# Lookups
# ---------------------------------------------------------------------------

## Named theme colour, e.g. color("accent"), color("text"), color("danger"), color("moss").
static func color(name: String) -> Color:
	var key := name.to_lower()
	if COLOR_ALIASES.has(key):
		return COLOR_ALIASES[key] as Color
	# also accept HTML colours for convenience
	if Color.html_is_valid(name):
		return Color.html(name)
	push_warning("ArtTheme.color: unknown colour '%s'" % name)
	return TEXT


## Load a bundled OFL font; kind = display | display_regular | display_semibold | display_bold |
## body | heading | mono | readout. Falls back to ArtLibrary.font / ThemeDB.fallback_font.
static func font(kind: String = "display") -> Font:
	var key := kind.to_lower()
	if _font_cache.has(key):
		return _font_cache[key] as Font
	var font_res: Font = null
	var path: String = FONT_FILES.get(key, "")
	if path != "" and ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Font:
			font_res = res as Font
	if font_res == null:
		font_res = ArtLibrary.font(key if FONT_FILES.has(key) else "display")
	if font_res == null:
		font_res = ThemeDB.fallback_font
	_font_cache[key] = font_res
	return font_res


static func color_hex(name: String) -> String:
	return "#" + color(name).to_html(false)


# ---------------------------------------------------------------------------
# StyleBox builders (boxy stamped-steel plates, no gradients)
# ---------------------------------------------------------------------------

static func _box(bg: Color, border: Color, margins: Vector4 = Vector4(12, 8, 12, 8), radius: int = 2,
		heavy: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	# heavier top/left "lit edge" and thinner right/bottom "shadow edge" = worn beveled plate
	sb.border_width_left = 2 if heavy else 1
	sb.border_width_top = 2 if heavy else 1
	sb.border_width_right = 1
	sb.border_width_bottom = 2 if heavy else 1
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 2
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	sb.anti_aliasing = true
	return sb


static func _with_shadow(sb: StyleBoxFlat, size: int = 6, offset: Vector2 = Vector2(0, 3)) -> StyleBoxFlat:
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	sb.shadow_size = size
	sb.shadow_offset = offset
	return sb


static func _flat(bg: Color, margins: Vector4 = Vector4(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 0
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


static func _empty(margins: Vector4 = Vector4(0, 0, 0, 0)) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


static func _button_boxes(variant: String) -> Dictionary:
	var bg_normal := Color(0.145, 0.163, 0.137, 1.0)   # #252a23
	var bg_hover := Color(0.176, 0.196, 0.161, 1.0)    # #2d3229
	var bg_pressed := Color(0.075, 0.086, 0.075, 1.0)  # #131613
	var bg_disabled := Color(0.090, 0.098, 0.082, 1.0)
	var bd := BORDER
	var bd_hover := AMBER_DIM
	var bd_pressed := Color(0.227, 0.239, 0.204, 1.0)
	var fg := TEXT
	var fg_hover := Color(0.937, 0.914, 0.839, 1.0)
	var fg_pressed := AMBER
	var fg_disabled := DISABLED
	match variant:
		"primary", "accent", "amber":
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
		"danger", "rust":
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
		"success", "moss":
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
		"ghost", "flat":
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
		"normal": _box(bg_normal, bd, Vector4(14, 8, 14, 8), 2, true),
		"hover": _box(bg_hover, bd_hover, Vector4(14, 8, 14, 8), 2, true),
		"pressed": _box(bg_pressed, bd_pressed, Vector4(14, 9, 14, 7), 2, false),
		"disabled": _box(bg_disabled, Color(0.204, 0.216, 0.184, 1.0), Vector4(14, 8, 14, 8), 2, false),
		"focus": _box(Color(0, 0, 0, 0), Color(0.820, 0.604, 0.263, 0.9), Vector4(14, 8, 14, 8), 2, false),
		"fg": fg, "fg_hover": fg_hover, "fg_pressed": fg_pressed, "fg_disabled": fg_disabled,
	}


static func _panel_box(variant: String) -> StyleBoxFlat:
	match variant:
		"raised", "dialog", "window":
			return _with_shadow(_box(BG_RAISED, Color(0.365, 0.380, 0.322, 1.0), Vector4(20, 16, 20, 18), 3, true), 10, Vector2(0, 4))
		"inset":
			return _box(BG_INSET, Color(0.196, 0.208, 0.176, 1.0), Vector4(10, 8, 10, 8), 2, false)
		"hud":
			return _with_shadow(_box(Color(0.066, 0.078, 0.066, 0.82), Color(0.267, 0.278, 0.243, 0.85), Vector4(10, 8, 10, 8), 2, true), 4, Vector2(0, 2))
		"terminal", "crt":
			return _with_shadow(_box(Color(0.043, 0.055, 0.047, 0.97), Color(0.239, 0.286, 0.247, 1.0), Vector4(16, 12, 16, 12), 3, true), 8, Vector2(0, 3))
		"transparent":
			return _flat(Color(0, 0, 0, 0))
		_:
			return _with_shadow(_box(BG_PANEL, BORDER, Vector4(16, 12, 16, 14), 2, true), 6, Vector2(0, 3))


# ---------------------------------------------------------------------------
# Theme builder
# ---------------------------------------------------------------------------

## Build (and cache) the complete project-wide Theme. Apply to a root Control / Window.
static func build_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.resource_name = "EchoDescentBunkerTheme"
	t.default_font = font("display_regular")
	t.default_font_size = 16

	# --- Button / OptionButton / MenuButton ---
	for btype in ["Button", "OptionButton", "MenuButton"]:
		_apply_button_type(t, btype, "default")
	# --- Labels ---
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0.0, 0.0, 0.0, 0.55))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_constant("shadow_outline_size", "Label", 2)
	t.set_constant("line_spacing", "Label", 3)
	t.set_font("font", "Label", font("display_regular"))
	t.set_font_size("font_size", "Label", 16)
	# --- Panels ---
	t.set_stylebox("panel", "Panel", _panel_box("panel"))
	t.set_stylebox("panel", "PanelContainer", _panel_box("panel"))
	t.set_stylebox("panel", "PopupPanel", _panel_box("raised"))
	# --- LineEdit / TextEdit (mono readouts / chat) ---
	for etype in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", etype, _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(10, 7, 10, 7), 2, false))
		t.set_stylebox("focus", etype, _box(BG_INSET, AMBER_DIM, Vector4(10, 7, 10, 7), 2, true))
		t.set_stylebox("read_only", etype, _box(Color(0.071, 0.075, 0.067, 1.0), Color(0.157, 0.165, 0.137, 1.0), Vector4(10, 7, 10, 7), 2, false))
		t.set_color("font_color", etype, TEXT)
		t.set_color("font_placeholder_color", etype, TEXT_FAINT)
		t.set_color("font_readonly_color", etype, TEXT_DIM)
		t.set_color("font_selected_color", etype, TEXT)
		t.set_color("caret_color", etype, AMBER)
		t.set_color("selection_color", etype, Color(0.820, 0.604, 0.263, 0.30))
		t.set_font("font", etype, font("mono"))
		t.set_font_size("font_size", etype, 15)
	t.set_stylebox("normal", "TextEdit", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(10, 8, 10, 8), 2, false))
	# --- PopupMenu (OptionButton dropdowns etc.) ---
	t.set_stylebox("panel", "PopupMenu", _with_shadow(_box(BG_RAISED, BORDER, Vector4(6, 6, 6, 6), 2, true), 8, Vector2(0, 3)))
	t.set_stylebox("hover", "PopupMenu", _flat(Color(0.290, 0.220, 0.102, 0.92), Vector4(10, 6, 10, 6)))
	t.set_stylebox("separator", "PopupMenu", _flat(BORDER, Vector4(0, 2, 0, 2)))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.937, 0.808, 1.0))
	t.set_color("font_disabled_color", "PopupMenu", DISABLED)
	t.set_color("font_accelerator_color", "PopupMenu", TEXT_FAINT)
	t.set_font("font", "PopupMenu", font("mono"))
	t.set_font_size("font_size", "PopupMenu", 14)
	t.set_constant("v_separation", "PopupMenu", 6)
	# --- CheckBox / CheckButton ---
	for ctype in ["CheckBox", "CheckButton"]:
		t.set_color("font_color", ctype, TEXT)
		t.set_color("font_hover_color", ctype, Color(0.937, 0.914, 0.839, 1.0))
		t.set_color("font_pressed_color", ctype, AMBER)
		t.set_color("font_hover_pressed_color", ctype, AMBER)
		t.set_color("font_focus_color", ctype, TEXT)
		t.set_color("font_disabled_color", ctype, DISABLED)
		t.set_font("font", ctype, font("display_semibold"))
		t.set_font_size("font_size", ctype, 16)
		t.set_stylebox("normal", ctype, _empty())
		t.set_stylebox("pressed", ctype, _empty())
		t.set_stylebox("hover", ctype, _empty())
		t.set_stylebox("hover_pressed", ctype, _empty())
		t.set_stylebox("disabled", ctype, _empty())
		t.set_stylebox("focus", ctype, _box(Color(0, 0, 0, 0), Color(0.820, 0.604, 0.263, 0.8), Vector4(4, 2, 4, 2), 2, false))
	# --- ProgressBar ---
	t.set_stylebox("background", "ProgressBar", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(0, 0, 0, 0), 1, false))
	t.set_stylebox("fill", "ProgressBar", _flat(AMBER))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_color("font_outline_color", "ProgressBar", Color(0, 0, 0, 0.75))
	t.set_constant("outline_size", "ProgressBar", 4)
	t.set_font("font", "ProgressBar", font("mono"))
	t.set_font_size("font_size", "ProgressBar", 13)
	# --- Sliders ---
	t.set_stylebox("slider", "HSlider", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(0, 4, 0, 4), 2, false))
	t.set_stylebox("grabber_area", "HSlider", _flat(AMBER_DIM))
	t.set_stylebox("grabber_area_highlight", "HSlider", _flat(AMBER))
	# --- Scrollbars ---
	for sbtype in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sbtype, _box(BG_INSET, Color(0.102, 0.110, 0.094, 0.0), Vector4(2, 2, 2, 2), 2, false))
		t.set_stylebox("grabber", sbtype, _box(Color(0.290, 0.306, 0.267, 0.9), Color(0.365, 0.380, 0.322, 1.0), Vector4(1, 1, 1, 1), 2, true))
		t.set_stylebox("grabber_highlight", sbtype, _box(Color(0.420, 0.435, 0.380, 0.95), AMBER_DIM, Vector4(1, 1, 1, 1), 2, true))
		t.set_stylebox("grabber_pressed", sbtype, _box(AMBER_DIM, AMBER, Vector4(1, 1, 1, 1), 2, true))
	# --- ItemList ---
	t.set_stylebox("panel", "ItemList", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(6, 6, 6, 6), 2, false))
	t.set_stylebox("focus", "ItemList", _box(Color(0, 0, 0, 0), AMBER_DIM, Vector4(6, 6, 6, 6), 2, false))
	t.set_stylebox("selected", "ItemList", _flat(Color(0.290, 0.220, 0.102, 0.85)))
	t.set_stylebox("selected_focus", "ItemList", _flat(Color(0.360, 0.271, 0.118, 0.95)))
	t.set_stylebox("hovered", "ItemList", _flat(Color(0.145, 0.163, 0.137, 0.75)))
	t.set_stylebox("hovered_selected", "ItemList", _flat(Color(0.360, 0.271, 0.118, 0.95)))
	t.set_stylebox("cursor", "ItemList", _empty())
	t.set_stylebox("cursor_unselected", "ItemList", _empty())
	t.set_color("font_color", "ItemList", TEXT_DIM)
	t.set_color("font_selected_color", "ItemList", Color(0.969, 0.929, 0.831, 1.0))
	t.set_color("font_hovered_color", "ItemList", TEXT)
	t.set_color("font_hovered_selected_color", "ItemList", Color(1.0, 0.961, 0.875, 1.0))
	t.set_font("font", "ItemList", font("mono"))
	t.set_font_size("font_size", "ItemList", 14)
	t.set_constant("v_separation", "ItemList", 4)
	# --- Tabs ---
	for ttype in ["TabContainer", "TabBar"]:
		var sel := _box(BG_RAISED, AMBER_DIM, Vector4(14, 7, 14, 7), 2, true)
		sel.border_width_bottom = 0
		var uns := _box(Color(0.075, 0.086, 0.075, 0.9), BORDER, Vector4(14, 6, 14, 6), 2, false)
		uns.border_width_bottom = 0
		var hov := _box(Color(0.145, 0.163, 0.137, 0.95), BORDER_LIGHT, Vector4(14, 6, 14, 6), 2, false)
		hov.border_width_bottom = 0
		var foc := _box(Color(0, 0, 0, 0), AMBER, Vector4(14, 6, 14, 6), 2, false)
		foc.border_width_bottom = 0
		t.set_stylebox("tab_selected", ttype, sel)
		t.set_stylebox("tab_unselected", ttype, uns)
		t.set_stylebox("tab_hovered", ttype, hov)
		t.set_stylebox("tab_disabled", ttype, uns)
		t.set_stylebox("tab_focus", ttype, foc)
		t.set_color("font_selected_color", ttype, TEXT)
		t.set_color("font_unselected_color", ttype, TEXT_DIM)
		t.set_color("font_hovered_color", ttype, TEXT)
		t.set_color("font_disabled_color", ttype, DISABLED)
		t.set_font("font", ttype, font("display_semibold"))
		t.set_font_size("font_size", ttype, 15)
	var tc_panel := _panel_box("panel")
	tc_panel.border_width_top = 0
	t.set_stylebox("panel", "TabContainer", tc_panel)
	# --- RichTextLabel ---
	t.set_color("default_color", "RichTextLabel", TEXT_DIM)
	t.set_color("font_shadow_color", "RichTextLabel", Color(0, 0, 0, 0))
	t.set_font("normal_font", "RichTextLabel", font("display_regular"))
	t.set_font("bold_font", "RichTextLabel", font("display_semibold"))
	t.set_font("italics_font", "RichTextLabel", font("display_regular"))
	t.set_font("mono_font", "RichTextLabel", font("mono"))
	t.set_font_size("normal_font_size", "RichTextLabel", 16)
	t.set_font_size("bold_font_size", "RichTextLabel", 16)
	t.set_font_size("italics_font_size", "RichTextLabel", 16)
	t.set_font_size("mono_font_size", "RichTextLabel", 15)
	# --- Tooltips ---
	t.set_stylebox("panel", "TooltipPanel", _with_shadow(_box(Color(0.055, 0.063, 0.055, 0.96), AMBER_DIM, Vector4(10, 6, 10, 6), 2, true), 5, Vector2(0, 2)))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font("font", "TooltipLabel", font("display_regular"))
	t.set_font_size("font_size", "TooltipLabel", 14)
	# --- Separators ---
	t.set_stylebox("separator", "HSeparator", _flat(Color(0.29, 0.306, 0.267, 0.7), Vector4(0, 6, 0, 6)))
	t.set_constant("separation", "HSeparator", 8)
	_theme = t
	return t


static func _apply_button_type(t: Theme, btype: String, variant: String) -> void:
	var boxes := _button_boxes(variant)
	t.set_stylebox("normal", btype, boxes["normal"])
	t.set_stylebox("hover", btype, boxes["hover"])
	t.set_stylebox("pressed", btype, boxes["pressed"])
	t.set_stylebox("disabled", btype, boxes["disabled"])
	t.set_stylebox("focus", btype, boxes["focus"])
	for state in ["hover_pressed", "hover_pressed"]:
		if state == "hover_pressed":
			t.set_stylebox("hover_pressed", btype, boxes["pressed"])
	t.set_color("font_color", btype, boxes["fg"])
	t.set_color("font_hover_color", btype, boxes["fg_hover"])
	t.set_color("font_pressed_color", btype, boxes["fg_pressed"])
	t.set_color("font_hover_pressed_color", btype, boxes["fg_pressed"])
	t.set_color("font_focus_color", btype, boxes["fg_hover"])
	t.set_color("font_disabled_color", btype, boxes["fg_disabled"])
	t.set_color("icon_normal_color", btype, boxes["fg"])
	t.set_color("icon_hover_color", btype, boxes["fg_hover"])
	t.set_color("icon_pressed_color", btype, boxes["fg_pressed"])
	t.set_color("icon_disabled_color", btype, boxes["fg_disabled"])
	t.set_font("font", btype, font("display_semibold"))
	t.set_font_size("font_size", btype, 16)
	t.set_constant("h_separation", btype, 8)
	t.set_constant("outline_size", btype, 0)


# ---------------------------------------------------------------------------
# Direct per-control styling helpers (override the theme on one control)
# ---------------------------------------------------------------------------

## Style a Button. variant: "default" | "primary" | "danger" | "success" | "ghost".
static func style_button(button: Button, variant: String = "default") -> void:
	if button == null:
		return
	var v := variant.to_lower()
	if v == "accent" or v == "amber":
		v = "primary"
	elif v == "rust":
		v = "danger"
	elif v == "moss":
		v = "success"
	elif v == "flat":
		v = "ghost"
	var boxes := _button_boxes(v)
	button.add_theme_stylebox_override("normal", boxes["normal"])
	button.add_theme_stylebox_override("hover", boxes["hover"])
	button.add_theme_stylebox_override("pressed", boxes["pressed"])
	button.add_theme_stylebox_override("hover_pressed", boxes["pressed"])
	button.add_theme_stylebox_override("disabled", boxes["disabled"])
	button.add_theme_stylebox_override("focus", boxes["focus"])
	button.add_theme_color_override("font_color", boxes["fg"])
	button.add_theme_color_override("font_hover_color", boxes["fg_hover"])
	button.add_theme_color_override("font_pressed_color", boxes["fg_pressed"])
	button.add_theme_color_override("font_hover_pressed_color", boxes["fg_pressed"])
	button.add_theme_color_override("font_focus_color", boxes["fg_hover"])
	button.add_theme_color_override("font_disabled_color", boxes["fg_disabled"])
	button.add_theme_color_override("icon_normal_color", boxes["fg"])
	button.add_theme_color_override("icon_hover_color", boxes["fg_hover"])
	button.add_theme_color_override("icon_pressed_color", boxes["fg_pressed"])
	button.add_theme_color_override("icon_disabled_color", boxes["fg_disabled"])
	button.add_theme_font_override("font", font("display_semibold"))
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_constant_override("h_separation", 8)
	button.add_theme_constant_override("outline_size", 0)


## Style a Button with one of our SVG icons (icon_name without "icon_" prefix).
static func style_icon_button(button: Button, icon_name: String, text: String = "", variant: String = "default") -> void:
	if button == null:
		return
	style_button(button, variant)
	var tex := ArtLibrary.ui_icon(icon_name)
	if tex != null:
		button.icon = tex
		button.expand_icon = false
		button.add_theme_constant_override("icon_max_width", 26)
	if text != "":
		button.text = text


## Style a Panel / PanelContainer. variant: "panel" | "raised" | "dialog" | "inset" | "hud" |
## "terminal" | "transparent".
static func style_panel(panel: Control, variant: String = "panel") -> void:
	if panel == null:
		return
	panel.add_theme_stylebox_override("panel", _panel_box(variant.to_lower()))


## Style a Label. variant: "body" | "heading" | "subheading" | "caption" | "title" | "mono" |
## "value" | "warning" | "danger" | "success".
static func style_label(label: Label, variant: String = "body") -> void:
	if label == null:
		return
	var col := TEXT
	var kind := "display_regular"
	var size := 16
	match variant:
		"title":
			col = TEXT; kind = "display_bold"; size = 34
		"heading":
			col = AMBER; kind = "display_bold"; size = 22
		"subheading":
			col = TEXT; kind = "display_semibold"; size = 18
		"caption":
			col = TEXT_FAINT; kind = "display_regular"; size = 13
		"mono", "readout":
			col = TEAL; kind = "mono"; size = 15
		"value":
			col = AMBER; kind = "mono"; size = 18
		"warning":
			col = WARNING; kind = "display_semibold"; size = 16
		"danger":
			col = RUST; kind = "display_semibold"; size = 16
		"success":
			col = MOSS; kind = "display_semibold"; size = 16
		"dim":
			col = TEXT_DIM; kind = "display_regular"; size = 15
	label.add_theme_color_override("font_color", col)
	label.add_theme_font_override("font", font(kind))
	label.add_theme_font_size_override("font_size", size)


## Apply a bundled font + size to any Control (uses theme overrides).
static func apply_font(control: Control, kind: String = "display", size: int = 16) -> void:
	if control == null:
		return
	control.add_theme_font_override("font", font(kind))
	control.add_theme_font_size_override("font_size", size)


## Style a ProgressBar with a custom fill colour (e.g. color("danger") for health, color("accent") for battery).
static func style_progress(bar: ProgressBar, fill_color: Color = AMBER) -> void:
	if bar == null:
		return
	bar.add_theme_stylebox_override("background", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(0, 0, 0, 0), 1, false))
	bar.add_theme_stylebox_override("fill", _flat(fill_color))
	bar.add_theme_font_override("font", font("mono"))
	bar.add_theme_font_size_override("font_size", 13)
	bar.add_theme_color_override("font_color", TEXT)
	bar.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	bar.add_theme_constant_override("outline_size", 4)


## Style a LineEdit / TextEdit as a dark CRT input field.
static func style_input(field: Control) -> void:
	if field == null:
		return
	field.add_theme_stylebox_override("normal", _box(BG_INSET, Color(0.227, 0.239, 0.204, 1.0), Vector4(10, 7, 10, 7), 2, false))
	field.add_theme_stylebox_override("focus", _box(BG_INSET, AMBER_DIM, Vector4(10, 7, 10, 7), 2, true))
	field.add_theme_color_override("font_color", TEXT)
	field.add_theme_color_override("font_placeholder_color", TEXT_FAINT)
	field.add_theme_color_override("caret_color", AMBER)
	field.add_theme_color_override("selection_color", Color(0.820, 0.604, 0.263, 0.30))
	field.add_theme_font_override("font", font("mono"))
	field.add_theme_font_size_override("font_size", 15)


## Borderless inset section header label (returns a styled Label for convenience).
static func section_header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	style_label(l, "heading")
	l.uppercase = false
	return l


## Apply the theme to a root Control / Window (direct) or to every themeless Control below a
## CanvasLayer / Node (used by HUD, HubUI, AirlockUI, menus).
static func apply_to_root(root: Node) -> void:
	if root == null:
		return
	var t := build_theme()
	if root is Control:
		(root as Control).theme = t
		return
	if root is Window:
		(root as Window).theme = t
		return
	_apply_recursive(root, t)


static func _apply_recursive(node: Node, t: Theme) -> void:
	for c in node.get_children():
		if c is Control:
			var ctrl := c as Control
			if ctrl.theme == null:
				ctrl.theme = t
		elif c is Window:
			var win := c as Window
			if win.theme == null:
				win.theme = t
		_apply_recursive(c, t)
