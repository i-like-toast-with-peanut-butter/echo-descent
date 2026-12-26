class_name PauseMenu
extends CanvasLayer
## PauseMenu — in-session pause overlay (ROADMAP §5.13).
## Never pauses the SceneTree. Opening pushes exactly one UI block and releases
## the mouse; closing pops exactly one block and lets GameSession recapture it.
## The HUD owns Esc toggling (see hud.gd) and instantiates this as its child.

const COL_PANEL := Color(0.045, 0.058, 0.072, 0.985)
const COL_BORDER := Color(0.24, 0.34, 0.40, 0.95)
const COL_ACCENT := Color(0.45, 0.9, 1.0, 1.0)
const COL_TEXT := Color(0.88, 0.93, 0.96, 1.0)
const COL_MUTED := Color(0.56, 0.65, 0.72, 1.0)
const COL_DANGER := Color(1.0, 0.35, 0.3, 1.0)
const COL_WARN := Color(1.0, 0.78, 0.35, 1.0)

const CONTROLS: Array = [
	["W A S D", "Move"],
	["Shift", "Sprint (drains stamina, makes footstep noise)"],
	["Ctrl / C", "Crouch (duck under laser tripwires)"],
	["F", "Toggle flashlight"],
	["E", "Interact / pick up"],
	["LMB", "Use selected hotbar item"],
	["G", "Drop selected item"],
	["1 – 4", "Select hotbar slot"],
	["V (hold)", "Radio push-to-talk (needs Walkie-Talkie)"],
	["Esc", "Resume"],
]

var _open: bool = false
var _pushed_block: bool = false
var _leave_armed: bool = false
var _built: bool = false

var _root: Control = null
var _frame: PanelContainer = null
var _status_label: Label = null
var _controls_button: Button = null
var _controls_panel: PanelContainer = null
var _resume_button: Button = null
var _leave_button: Button = null
var _confirm_label: Label = null


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_in_group("pause_menu"):
		add_to_group("pause_menu")
	_ensure_built()
	if _root != null:
		_root.visible = _open


func _exit_tree() -> void:
	# Never leak a UI block if torn down while open (scene change, host disconnect...).
	if _pushed_block:
		_pushed_block = false
		if is_instance_valid(GameSession) and GameSession.has_method("pop_ui_block"):
			GameSession.pop_ui_block()


# ===========================================================================
# Public API
# ===========================================================================

func is_open() -> bool:
	return _open


func is_leave_armed() -> bool:
	return _leave_armed


func open_menu() -> void:
	_ensure_built()
	if _open:
		return
	_open = true
	_leave_armed = false
	_controls_panel.visible = false
	_controls_button.text = "CONTROLS"
	_refresh_role()
	_apply_button_kind(_leave_button, "secondary")
	_set_confirm("", false)
	_root.visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	if not _pushed_block:
		GameSession.push_ui_block()
		_pushed_block = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_menu() -> void:
	if not _open:
		return
	_open = false
	_leave_armed = false
	if _root != null:
		_root.visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _pushed_block:
		_pushed_block = false
		GameSession.pop_ui_block()
	if GameSession.local_player != null and is_instance_valid(GameSession.local_player) and not GameSession.is_ui_blocked():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func toggle() -> void:
	if _open:
		close_menu()
	else:
		open_menu()


# ===========================================================================
# UI construction
# ===========================================================================

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS

	_root = Control.new()
	_root.name = "PauseRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.name = "PauseDim"
	dim.color = Color(0.008, 0.012, 0.018, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.name = "PauseCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_frame = PanelContainer.new()
	_frame.name = "PauseFrame"
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.custom_minimum_size = Vector2(640, 0)
	_frame.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 10, 28, 20))
	center.add_child(_frame)

	var box := VBoxContainer.new()
	box.name = "PauseBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	_frame.add_child(box)

	var title := _label("PAUSED", 36, COL_ACCENT)
	title.name = "PauseTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0.3, 0.85, 1.0, 0.35))
	title.add_theme_constant_override("shadow_outline_size", 12)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	box.add_child(title)

	_status_label = _label("", 11, COL_MUTED)
	_status_label.name = "PauseStatusLabel"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status_label)

	var note := _label("The descent keeps moving — Echo Descent never pauses the simulation in co-op. Your squad is still out there.", 13, COL_MUTED, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)

	var rule := ColorRect.new()
	rule.color = Color(0.30, 0.42, 0.50, 0.5)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)

	var buttons := HBoxContainer.new()
	buttons.name = "PauseButtons"
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)

	_resume_button = _make_button("RESUME", "primary")
	_resume_button.name = "ResumeButton"
	_resume_button.tooltip_text = "Return to the game (Esc)."
	_resume_button.pressed.connect(close_menu)
	buttons.add_child(_resume_button)

	_controls_button = _make_button("CONTROLS", "secondary")
	_controls_button.name = "ControlsButton"
	_controls_button.tooltip_text = "Show or hide the control reference."
	_controls_button.pressed.connect(_on_controls_pressed)
	buttons.add_child(_controls_button)

	_leave_button = _make_button("LEAVE LOBBY", "secondary")
	_leave_button.name = "LeaveButton"
	_leave_button.custom_minimum_size = Vector2(190, 40)
	_leave_button.pressed.connect(_on_leave_pressed)
	buttons.add_child(_leave_button)

	_confirm_label = _label("", 12, COL_WARN, true)
	_confirm_label.name = "ConfirmLabel"
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_label.visible = false
	box.add_child(_confirm_label)

	# Expandable control reference.
	_controls_panel = PanelContainer.new()
	_controls_panel.name = "ControlsPanel"
	_controls_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_panel.visible = false
	_controls_panel.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.078, 0.096, 0.92), Color(0.20, 0.28, 0.34, 0.9), 1, 6, 18, 12))
	box.add_child(_controls_panel)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_controls_panel.add_child(grid)
	for pair_v in CONTROLS:
		var pair: Array = pair_v as Array
		var k := _label(str(pair[0]), 12, Color(0.65, 0.93, 1.0, 1.0))
		k.custom_minimum_size = Vector2(96, 0)
		grid.add_child(k)
		grid.add_child(_label(str(pair[1]), 12, Color(0.82, 0.88, 0.92, 1.0)))


func _refresh_role() -> void:
	if _status_label == null:
		return
	var is_host: bool = NetworkManager.is_host()
	var online: bool = NetworkManager.is_online()
	var roster: Dictionary = {}
	if NetworkManager.has_method("get_players"):
		var rv: Variant = NetworkManager.call("get_players")
		if typeof(rv) == TYPE_DICTIONARY:
			roster = rv as Dictionary
	var scene_text: String = "IN RUN"
	match str(GameSession.phase):
		"hub":
			scene_text = "SURFACE COMMAND HUB"
		"facility":
			scene_text = "DESCENT — FLOOR %d" % int(GameSession.floor_depth)
		"airlock":
			scene_text = "AIRLOCK — FLOOR %d CLEARED" % int(GameSession.floor_depth)
	var role: String = "HOST"
	if not is_host:
		role = "CLIENT" if online else "OFFLINE"
	_status_label.text = "%s  ·  %s  ·  %d / %d OPERATORS" % [role, scene_text, roster.size(), GameConfig.MAX_PLAYERS]
	if is_host:
		_leave_button.text = "LEAVE LOBBY"
		_leave_button.tooltip_text = "End the lobby for every player and return to the main menu. The latest Airlock autosave stays on this disk."
	else:
		_leave_button.text = "LEAVE TO MAIN MENU"
		_leave_button.tooltip_text = "Disconnect from the host and return to the main menu."


# ===========================================================================
# Button handlers
# ===========================================================================

func _on_controls_pressed() -> void:
	if _controls_panel == null:
		return
	_controls_panel.visible = not _controls_panel.visible
	_controls_button.text = "HIDE CONTROLS" if _controls_panel.visible else "CONTROLS"


func _on_leave_pressed() -> void:
	if not _leave_armed:
		_leave_armed = true
		_leave_button.text = "CONFIRM LEAVE"
		_apply_button_kind(_leave_button, "danger")
		if NetworkManager.is_host():
			_set_confirm("Click CONFIRM LEAVE again to end the lobby for every player. The latest Airlock autosave stays on this machine.", true)
		else:
			_set_confirm("Click CONFIRM LEAVE again to disconnect and return to the main menu.", true)
		return
	_do_leave()


func _do_leave() -> void:
	# Close first so our UI block is popped exactly once before the scene tears down.
	close_menu()
	if NetworkManager.is_host():
		GameSession.host_return_to_menu()
	else:
		GameSession.client_return_to_menu()


func _set_confirm(text: String, show: bool) -> void:
	if _confirm_label == null:
		return
	_confirm_label.text = text
	_confirm_label.visible = show


# ===========================================================================
# Widget helpers
# ===========================================================================

func _make_button(text: String, kind: String, font_size: int = 14) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 40)
	b.add_theme_font_size_override("font_size", font_size)
	_apply_button_kind(b, kind)
	return b


func _apply_button_kind(b: Button, kind: String) -> void:
	if b == null:
		return
	var bg: Color = Color(0.09, 0.12, 0.145, 0.96)
	var hover: Color = Color(0.14, 0.19, 0.22, 0.98)
	var press: Color = Color(0.06, 0.09, 0.11, 1.0)
	var border: Color = Color(0.30, 0.38, 0.44, 0.95)
	var fg: Color = COL_TEXT
	var fg_hover: Color = Color(1.0, 1.0, 1.0, 1.0)
	if kind == "primary":
		bg = Color(0.10, 0.34, 0.42, 0.98)
		hover = Color(0.13, 0.44, 0.54, 1.0)
		press = Color(0.07, 0.26, 0.33, 1.0)
		border = COL_ACCENT
		fg = Color(0.93, 0.99, 1.0, 1.0)
	elif kind == "danger":
		bg = Color(0.36, 0.10, 0.09, 0.98)
		hover = Color(0.50, 0.15, 0.12, 1.0)
		press = Color(0.28, 0.07, 0.06, 1.0)
		border = COL_DANGER
		fg = Color(1.0, 0.92, 0.9, 1.0)
	b.add_theme_stylebox_override("normal", _sb(bg, border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("hover", _sb(hover, border.lightened(0.15), 1, 5, 16, 8))
	b.add_theme_stylebox_override("pressed", _sb(press, border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("focus", _sb(bg, border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("disabled", _sb(Color(0.07, 0.085, 0.10, 0.72), Color(0.20, 0.25, 0.29, 0.7), 1, 5, 16, 8))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg_hover)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_hover_pressed_color", fg_hover)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.52, 0.58, 0.85))


func _label(text: String, font_size: int, color: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = float(pad_x)
	sb.content_margin_right = float(pad_x)
	sb.content_margin_top = float(pad_y)
	sb.content_margin_bottom = float(pad_y)
	return sb
