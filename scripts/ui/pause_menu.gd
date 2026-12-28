class_name PauseMenu
extends CanvasLayer
## PauseMenu — in-session pause overlay (ROADMAP §5.13), styled as an old bunker
## field terminal (ArtTheme via UIArt, with a built-in bunker fallback).
## Never pauses the SceneTree. Opening pushes exactly one UI block and releases
## the mouse; closing pops exactly one block and lets GameSession recapture it.
## The HUD owns Esc toggling (see hud.gd) and instantiates this as its child.

const COL_PANEL := UIArt.BG_RAISED
const COL_BORDER := UIArt.BORDER
const COL_ACCENT := UIArt.AMBER
const COL_TEXT := UIArt.TEXT
const COL_MUTED := UIArt.TEXT_DIM
const COL_DANGER := UIArt.RUST
const COL_WARN := UIArt.WARNING

const CONTROLS: Array = [
	["W A S D", "Move"],
	["Shift", "Sprint (drains stamina, makes footstep noise)"],
	["Ctrl / C", "Crouch (duck under laser tripwires)"],
	["F", "Toggle chest lamp"],
	["E", "Interact / pick up"],
	["LMB", "Use selected hotbar item"],
	["G", "Drop selected item"],
	["1 – 4", "Select hotbar slot"],
	["V (hold)", "Radio push-to-talk (needs Walkie-Talkie)"],
	["A / D · Wheel", "While dead: spectate previous / next living unit"],
	["Mouse (dead)", "While dead: orbit the spectator camera"],
	["V (hold, dead)", "Dead channel push-to-talk (only dead units hear you)"],
	["Esc", "Resume / pause menu (settings)"],
]

var _open: bool = false
var _pushed_block: bool = false
var _leave_armed: bool = false
var _built: bool = false
# --- Panel CRT power settle (deterministic, no Tweens) ---
var _fx_kind: String = "idle"       # idle | opening | closing
var _fx_t: float = 0.0
var _fx_close_pending: bool = false

var _root: Control = null
var _frame: PanelContainer = null
var _status_label: Label = null
var _controls_button: Button = null
var _controls_panel: PanelContainer = null
var _settings_button: Button = null
var _settings_panel: PanelContainer = null
var _settings_menu: SettingsMenu = null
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
	set_process(false)


func _process(delta: float) -> void:
	if _fx_kind == "idle":
		set_process(false)
		return
	_step_panel_fx(delta)


func _exit_tree() -> void:
	# Never leak a UI block if torn down while open (scene change, host disconnect...).
	_fx_kind = "idle"
	_fx_t = 0.0
	_fx_close_pending = false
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


## True while the in-pause audio & input settings inset is expanded.
func is_settings_open() -> bool:
	return _open and _settings_panel != null and _settings_panel.visible


## The embedded reusable audio/input SettingsMenu (close button hidden; toggled by SETTINGS).
func get_settings_menu() -> SettingsMenu:
	_ensure_built()
	return _settings_menu


func open_menu() -> void:
	_ensure_built()
	if _open:
		return
	_open = true
	_leave_armed = false
	_controls_panel.visible = false
	_controls_button.text = "CONTROLS"
	_settings_panel.visible = false
	_settings_button.text = "SETTINGS"
	_refresh_role()
	_apply_button_kind(_leave_button, "default")
	_set_confirm("", false)
	_root.visible = true
	UIArt.set_subtree_mouse_blocked(_root, false)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	if not _pushed_block:
		GameSession.push_ui_block()
		_pushed_block = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_start_panel_open_fx()


func close_menu() -> void:
	if not _open:
		return
	# is_open() becomes false and the UI block pops immediately; the panel itself settles
	# out over ~0.16 s (CRT power-off) before the root hides.
	_open = false
	_leave_armed = false
	_begin_panel_close_fx()
	if _pushed_block:
		_pushed_block = false
		GameSession.pop_ui_block()
	if GameSession.local_player != null and is_instance_valid(GameSession.local_player) and not GameSession.is_ui_blocked():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------------------
# Panel CRT power transition (deterministic; no Tween nodes, resets to idle)
# ---------------------------------------------------------------------------

func _start_panel_open_fx() -> void:
	if _frame == null:
		return
	_fx_close_pending = false
	_fx_kind = "opening"
	_fx_t = 0.0
	UIArt.play_ui_sfx(self, "ui_modal_open")
	UIArt.apply_modal_fx(_frame, 0.0, UIArt.MODAL_FX_DURATION, false)
	set_process(true)


func _begin_panel_close_fx() -> void:
	if _frame == null or _root == null:
		_finish_panel_close()
		return
	_fx_kind = "closing"
	_fx_t = 0.0
	_fx_close_pending = true
	UIArt.play_ui_sfx(self, "ui_modal_close")
	UIArt.apply_modal_fx(_frame, 0.0, UIArt.MODAL_FX_DURATION, true)
	# Click-through immediately: resuming never eats the next click / button press.
	UIArt.set_subtree_mouse_blocked(_root, true)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _finish_panel_close() -> void:
	_fx_close_pending = false
	_fx_kind = "idle"
	_fx_t = 0.0
	if _root != null:
		UIArt.set_subtree_mouse_blocked(_root, false)
		_root.visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIArt.reset_modal_fx(_frame)
	set_process(false)


func _step_panel_fx(delta: float) -> void:
	if _fx_kind == "idle":
		set_process(false)
		return
	_fx_t += maxf(0.0, delta)
	var closing: bool = _fx_kind == "closing"
	var running: bool = UIArt.apply_modal_fx(_frame, _fx_t, UIArt.MODAL_FX_DURATION, closing)
	if running:
		return
	if closing:
		_finish_panel_close()
	else:
		_fx_kind = "idle"
		_fx_t = 0.0
		set_process(false)


## Motion snapshot for tests / automation.
func get_motion_state() -> Dictionary:
	return {
		"fx": _fx_kind,
		"elapsed": _fx_t,
		"duration": UIArt.MODAL_FX_DURATION,
		"processing": is_processing(),
		"open": _open,
		"pending_close": _fx_close_pending,
		"frame_visible": _frame != null and _frame.visible,
		"frame_scale": _frame.scale if _frame != null else Vector2.ONE,
		"frame_modulate": _frame.modulate if _frame != null else Color.WHITE,
		"root_visible": _root != null and _root.visible,
	}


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
	# Bunker theme for the HUD layer; every Control below inherits it.
	UIArt.apply_theme(self)

	var dim := ColorRect.new()
	dim.name = "PauseDim"
	dim.color = Color(0.018, 0.024, 0.020, 0.84)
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
	_frame.custom_minimum_size = Vector2(660, 0)
	# CRT tube bezel: slightly rounder corners + faint scanline glass behind the content.
	UIArt.style_crt_screen(_frame, "dialog", 0.08, 5)
	center.add_child(_frame)

	var box := VBoxContainer.new()
	box.name = "PauseBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	_frame.add_child(box)

	# Header: icon + terminal-style caption.
	var kicker_row := HBoxContainer.new()
	kicker_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kicker_row.alignment = BoxContainer.ALIGNMENT_CENTER
	kicker_row.add_theme_constant_override("separation", 8)
	box.add_child(kicker_row)
	var k_icon: TextureRect = UIArt.icon_rect("terminal", 15.0, UIArt.TEAL)
	kicker_row.add_child(k_icon)
	kicker_row.add_child(_label("FIELD TERMINAL  ·  SESSION HELD", 11, UIArt.TEAL, false, "mono"))
	# Tiny OSD tag: the "tape" is held on pause.
	var p_osd := _label("● CH 00  ·  PAUSE", 9, Color(0.50, 0.62, 0.55, 0.55), false, "mono")
	p_osd.name = "PauseOsdLabel"
	kicker_row.add_child(p_osd)

	var title := _label("PAUSED", 36, COL_ACCENT, false, "display_bold")
	title.name = "PauseTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	title.add_theme_constant_override("shadow_outline_size", 6)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 2)
	box.add_child(title)

	_status_label = _label("", 11, COL_MUTED, false, "mono")
	_status_label.name = "PauseStatusLabel"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status_label)

	var note := _label("The descent keeps moving — Echo Descent never pauses the simulation in co-op. Your squad is still out there.", 13, COL_MUTED, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)

	var rule := ColorRect.new()
	rule.color = Color(0.290, 0.306, 0.267, 0.70)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)

	var buttons := HBoxContainer.new()
	buttons.name = "PauseButtons"
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)

	_resume_button = _make_button("RESUME", "primary", 14)
	_resume_button.name = "ResumeButton"
	_resume_button.custom_minimum_size = Vector2(126, 40)
	_resume_button.tooltip_text = "Return to the game (Esc)."
	_resume_button.pressed.connect(close_menu)
	buttons.add_child(_resume_button)

	_controls_button = _make_button("CONTROLS", "default", 14)
	_controls_button.name = "ControlsButton"
	_controls_button.custom_minimum_size = Vector2(132, 40)
	_controls_button.tooltip_text = "Show or hide the control reference."
	_controls_button.pressed.connect(_on_controls_pressed)
	buttons.add_child(_controls_button)

	_settings_button = _make_button("SETTINGS", "default", 14)
	_settings_button.name = "SettingsButton"
	_settings_button.custom_minimum_size = Vector2(132, 40)
	_settings_button.tooltip_text = "Adjust sound levels, microphone gain and sensitivity, and mouse look."
	_settings_button.pressed.connect(_on_settings_pressed)
	buttons.add_child(_settings_button)

	_leave_button = _make_button("LEAVE LOBBY", "default", 14)
	_leave_button.name = "LeaveButton"
	_leave_button.custom_minimum_size = Vector2(176, 40)
	_leave_button.pressed.connect(_on_leave_pressed)
	buttons.add_child(_leave_button)

	_confirm_label = _label("", 12, COL_WARN, true)
	_confirm_label.name = "ConfirmLabel"
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_label.visible = false
	box.add_child(_confirm_label)

	# Expandable control reference (inset plate).
	_controls_panel = PanelContainer.new()
	_controls_panel.name = "ControlsPanel"
	_controls_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_panel.visible = false
	UIArt.style_panel(_controls_panel, "inset")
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
		var k := _label(str(pair[0]), 12, UIArt.AMBER, false, "mono")
		k.custom_minimum_size = Vector2(96, 0)
		grid.add_child(k)
		grid.add_child(_label(str(pair[1]), 13, Color(0.80, 0.78, 0.70, 1.0), false, "display_regular"))

	# Expandable audio & input settings inset (shares the frame with the control reference;
	# only one of ControlsPanel / SettingsPanel is open at a time).
	_settings_panel = PanelContainer.new()
	_settings_panel.name = "SettingsPanel"
	_settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_panel.visible = false
	UIArt.style_panel(_settings_panel, "inset")
	box.add_child(_settings_panel)
	_settings_menu = SettingsMenu.new()
	_settings_menu.name = "SettingsMenu"
	_settings_menu.show_close_button = false
	_settings_menu.closed.connect(_on_settings_closed)
	_settings_panel.add_child(_settings_menu)

	# Full-screen restrained CRT overlay (scanlines / grain / vignette; ignores the mouse).
	var crt: ColorRect = UIArt.crt_overlay_rect(0.40, "CrtOverlay", "pause")
	if crt != null:
		_root.add_child(crt)
		crt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		crt.mouse_filter = Control.MOUSE_FILTER_IGNORE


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
	var show: bool = not _controls_panel.visible
	_controls_panel.visible = show
	_controls_button.text = "HIDE CONTROLS" if show else "CONTROLS"
	if show and _settings_panel != null:
		_settings_panel.visible = false
		if _settings_button != null:
			_settings_button.text = "SETTINGS"


func _on_settings_pressed() -> void:
	if _settings_panel == null:
		return
	var show: bool = not _settings_panel.visible
	_settings_panel.visible = show
	if _settings_button != null:
		_settings_button.text = "HIDE SETTINGS" if show else "SETTINGS"
	if show:
		if _controls_panel != null:
			_controls_panel.visible = false
			_controls_button.text = "CONTROLS"
		if _settings_menu != null:
			_settings_menu.refresh_from_manager()


func _on_settings_closed() -> void:
	if _settings_panel == null:
		return
	_settings_panel.visible = false
	if _settings_button != null:
		_settings_button.text = "SETTINGS"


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
	UIArt.set_button_font_size(b, font_size)
	_apply_button_kind(b, kind)
	return b


func _apply_button_kind(b: Button, kind: String) -> void:
	if b == null:
		return
	if not b.has_meta("uiart_font_size"):
		UIArt.set_button_font_size(b, 14)
	UIArt.style_button(b, kind)


func _label(text: String, font_size: int, color: Color, wrap: bool = false, font_kind: String = "display_regular") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UIArt.font(font_kind))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l
