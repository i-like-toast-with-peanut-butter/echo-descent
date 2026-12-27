class_name HubUI
extends CanvasLayer
## HubUI — Surface Command Hub terminal overlay (ROADMAP §5.13, Milestone 2).
## Instantiated by GameSession in the hub scene (CanvasLayer 20). Listens to
## GameSession.terminal_requested and opens one modal at a time:
##   mic_calibration · locker · meta_progression · field_manual · descent_elevator
##   host_settings (host: embedded HostSettingsUI modal; clients: info panel)
## Every modal holds exactly ONE GameSession UI block while open (never double
## pushed), closes on Esc / scrim click / Close button, and never pauses the tree.

const TERMINAL_TYPES: Array[String] = ["mic_calibration", "locker", "meta_progression", "field_manual", "descent_elevator"]
const CONST_CALIB_SECONDS := 10.0

# Bunker palette (ART_DIRECTION §2.4 via UIArt / ArtTheme): graphite-green plates,
# worn steel borders, bone text, muted amber primary, rust danger, moss success, CRT teal info.
const COL_PANEL_BG := UIArt.BG_PANEL
const COL_BORDER := UIArt.BORDER
const COL_ACCENT := UIArt.AMBER
const COL_TEAL := UIArt.TEAL
const COL_TEXT := UIArt.TEXT
const COL_MUTED := UIArt.TEXT_DIM
const COL_DIM := UIArt.TEXT_FAINT
const COL_OK := UIArt.MOSS
const COL_WARN := UIArt.WARNING
const COL_DANGER := UIArt.RUST
const COL_GOLD := UIArt.AMBER
const COL_CARD := Color(0.070, 0.084, 0.071, 0.96)
const COL_CARD_BORDER := Color(0.290, 0.306, 0.267, 0.80)
const COL_SUBPANEL := Color(0.055, 0.063, 0.055, 0.94)

const LOCKER_PRESETS: Array = [
	{"name": "Signal Cyan", "color": Color(0.30, 0.62, 0.85, 1.0)},
	{"name": "Hazard Orange", "color": Color(0.92, 0.48, 0.18, 1.0)},
	{"name": "Medic Teal", "color": Color(0.20, 0.72, 0.65, 1.0)},
	{"name": "Salvage Gold", "color": Color(0.85, 0.70, 0.25, 1.0)},
	{"name": "Riot Red", "color": Color(0.80, 0.25, 0.25, 1.0)},
	{"name": "Deep Violet", "color": Color(0.55, 0.38, 0.82, 1.0)},
	{"name": "Moss Green", "color": Color(0.42, 0.62, 0.32, 1.0)},
	{"name": "Ghost Grey", "color": Color(0.72, 0.76, 0.80, 1.0)},
]
const VISOR_FALLBACK: Array[String] = ["standard", "split", "halo", "veteran"]
## Local fallback chassis definitions when NetworkManager.get_chassis_styles() is absent.
const CHASSIS_FALLBACK: Array[Dictionary] = [
	{"id": "recon", "name": "Recon Mk I", "desc": "Balanced recon frame — compact torso, chest lamp and a rear recorder pack. Built to scout, record and report."},
	{"id": "bulwark", "name": "Bulwark Mk II", "desc": "Wide heavy frame — slab shoulders and a deep recorder pack. Built to take a beating and keep transmitting."},
	{"id": "searcher", "name": "Searcher Mk III", "desc": "Slim tall frame — long antenna mast and a side recorder. Built to listen at range and watch the dark."},
]
const META_ACCENTS := {
	"vitality": UIArt.RUST,
	"battery": UIArt.TEAL,
	"stamina": UIArt.MOSS,
}
## Header icon for each terminal type (ART_DIRECTION §11.4).
const TERMINAL_ICONS := {
	"mic_calibration": "mic",
	"locker": "locker",
	"meta_progression": "meta",
	"field_manual": "manual",
	"descent_elevator": "elevator",
	"host_settings": "host",
}
## Tiny OSD channel tag shown in the modal header ("● CH 02  ·  PLAY").
const TERMINAL_OSD := {
	"mic_calibration": "CH 01",
	"locker": "CH 02",
	"meta_progression": "CH 03",
	"field_manual": "CH 04",
	"descent_elevator": "CH 05",
	"host_settings": "CH 09",
}
const TERMINAL_META := {
	"mic_calibration": {"kicker": "HUB TERMINAL  ·  VOICEPRINT REFERENCE", "title": "MIC CALIBRATION", "width": 900.0, "note": "10 s  ·  16 kHz  ·  MONO"},
	"locker": {"kicker": "HUB TERMINAL  ·  RECON UNIT CUSTOMIZATION", "title": "CHASSIS & OPTIC LOCKER", "width": 940.0, "note": "SHARED SHELL  ·  COPIED BY MIMICS"},
	"meta_progression": {"kicker": "HUB TERMINAL  ·  CORE DATA ARCHIVE", "title": "CORE DATA ARCHIVE", "width": 920.0, "note": "PERMANENT FIELD UPGRADES"},
	"field_manual": {"kicker": "HUB TERMINAL  ·  FIELD MANUAL & HOSTILE INDEX", "title": "FIELD MANUAL", "width": 1040.0, "note": ""},
	"descent_elevator": {"kicker": "HUB TERMINAL  ·  DESCENT ELEVATOR", "title": "DESCENT ELEVATOR", "width": 920.0, "note": "AUTOSAVE AT EVERY AIRLOCK"},
	"host_settings": {"kicker": "HUB TERMINAL  ·  HOST ONLY", "title": "HOST SETTINGS", "width": 760.0, "note": "HOST MACHINE ONLY"},
}

# --- Modal scaffolding ---
var _built: bool = false
var _open: bool = false
var _current_type: String = ""
var _pushed_block: bool = false
var _busy: bool = false
var _host_settings_panel: HostSettingsUI = null

var _root: Control = null
var _modal_layer: Control = null
var _frame: PanelContainer = null
var _header_icon: TextureRect = null
var _kicker_label: Label = null
var _title_label: Label = null
var _header_note_label: Label = null
var _osd_label: Label = null
var _header_action_button: Button = null
var _close_button: Button = null
var _content: VBoxContainer = null
var _crt_rect: ColorRect = null
# --- Modal CRT power-open/close transition (deterministic, no Tweens) ---
var _fx_kind: String = "idle"        # idle | opening | closing
var _fx_t: float = 0.0
var _fx_close_pending: bool = false

# --- Mic calibration widgets ---
var _mic_status_label: Label = null
var _mic_help_label: Label = null
var _device_option: OptionButton = null
var _refresh_devices_button: Button = null
var _vad_slider: HSlider = null
var _vad_value_label: Label = null
var _calib_state_label: Label = null
var _calib_progress_label: Label = null
var _calib_db_label: Label = null
var _calib_bar: ProgressBar = null
var _calib_result_label: Label = null
var _calib_path_label: Label = null
var _record_button: Button = null
var _cancel_button: Button = null

# --- Locker widgets ---
var _locker_current_label: Label = null
var _locker_preview: _SuitPreview = null
var _locker_preview_caption: Label = null
var _locker_swatches: Array[Button] = []
var _locker_picker: ColorPickerButton = null
var _locker_visor_option: OptionButton = null
var _locker_visor_desc: Label = null
var _locker_chassis_buttons: Array[Button] = []
var _locker_chassis_desc: Label = null
var _locker_chassis_ids: Array[String] = []
var _locker_feedback_label: Label = null
var _locker_apply_button: Button = null
var _last_applied_patch: Dictionary = {}

# --- Meta progression widgets ---
var _meta_balance_label: Label = null
var _meta_rows_box: VBoxContainer = null
var _meta_feedback_label: Label = null

# --- Field manual ---
var _field_manual_panel: FieldManualPanel = null

# --- Descent elevator widgets ---
var _slot_buttons: Array[Button] = []
var _elevator_detail_box: VBoxContainer = null
var _start_button: Button = null
var _load_button: Button = null
var _elevator_feedback_label: Label = null

# --- Persistent state across modal builds ---
var _recording: bool = false
var _mic_available: bool = false
var _mic_message: String = ""
var _last_calib_had_event: bool = false
var _last_calib_ok: bool = false
var _last_calib_path: String = ""
var _last_calib_message: String = ""

var _locker_color: Color = Color(0.30, 0.62, 0.85, 1.0)
var _locker_visor: String = "standard"
var _locker_chassis: String = "recon"
var _locker_profile_color: Color = Color(0.30, 0.62, 0.85, 1.0)
var _locker_profile_visor: String = "standard"
var _locker_profile_chassis: String = "recon"
var _locker_feedback_text: String = ""
var _locker_feedback_color: Color = COL_MUTED
var _locker_syncing: bool = false

var _meta_feedback_text: String = ""
var _meta_feedback_color: Color = COL_MUTED
var _meta_affordable_prev: Dictionary = {}   # id -> bool from the previous row rebuild

var _slot_infos: Array = []
var _selected_slot: int = 1
var _elevator_feedback_text: String = ""
var _elevator_feedback_color: Color = COL_MUTED


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_in_group("hub_ui"):
		add_to_group("hub_ui")
	_ensure_built()
	_connect_signals()
	set_process(false)


func _process(delta: float) -> void:
	if _fx_kind == "idle":
		set_process(false)
		return
	_step_modal_fx(delta)


func _exit_tree() -> void:
	# Never leak a UI block or a running recording if the scene changes underneath us.
	var was_recording: bool = _recording
	_recording = false
	_open = false
	_current_type = ""
	_fx_kind = "idle"
	_fx_t = 0.0
	_fx_close_pending = false
	if was_recording:
		# Resolve via the main loop: autoload order during shutdown is not guaranteed.
		var loop: MainLoop = Engine.get_main_loop()
		if loop is SceneTree:
			var vs: Node = (loop as SceneTree).root.get_node_or_null("VoiceService")
			if vs != null and vs.has_method("cancel_calibration"):
				vs.call("cancel_calibration")
	if _pushed_block:
		_pushed_block = false
		if is_instance_valid(GameSession) and GameSession.has_method("pop_ui_block"):
			GameSession.pop_ui_block()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if not _open:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		UIArt.play_ui_sfx(self, "ui_click")
		close_modal()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


func _connect_signals() -> void:
	_connect_if_needed(GameSession, "terminal_requested", "_on_terminal_requested")
	_connect_if_needed(NetworkManager, "profile_updated", "_on_profile_updated")
	_connect_if_needed(VoiceService, "mic_status_changed", "_on_mic_status_changed")
	_connect_if_needed(VoiceService, "calibration_progress", "_on_calibration_progress")
	_connect_if_needed(VoiceService, "calibration_finished", "_on_calibration_finished")


func _connect_if_needed(obj: Object, sig_name: String, method: String) -> void:
	if obj == null or not is_instance_valid(obj) or not obj.has_signal(sig_name):
		return
	var cb: Callable = Callable(self, method)
	if not obj.is_connected(sig_name, cb):
		obj.connect(sig_name, cb)


# ===========================================================================
# Public API
# ===========================================================================

func is_modal_open() -> bool:
	return _open


func get_open_terminal_type() -> String:
	return _current_type


func has_host_settings_open() -> bool:
	return _host_settings_panel != null and is_instance_valid(_host_settings_panel) and _host_settings_panel.visible


func get_host_settings_panel() -> HostSettingsUI:
	if _host_settings_panel != null and is_instance_valid(_host_settings_panel):
		return _host_settings_panel
	return null


func get_field_manual_panel() -> FieldManualPanel:
	if _field_manual_panel != null and is_instance_valid(_field_manual_panel):
		return _field_manual_panel
	return null


func get_modal_frame() -> Control:
	return _frame


## Opens a terminal modal. Returns true when a modal (or the host settings panel)
## was opened; unknown terminal types post a notification and return false.
func open_terminal(terminal_type: String) -> bool:
	_ensure_built()
	var t: String = terminal_type.strip_edges().to_lower()
	if t == "host_settings":
		if NetworkManager.is_host():
			_open_host_settings()
			return true
		return _open_modal("host_settings")
	if not TERMINAL_TYPES.has(t):
		GameSession.post_notification("Unknown terminal: %s" % terminal_type)
		return false
	return _open_modal(t)


func close_modal(silent: bool = false) -> void:
	if not _open:
		return
	var was_type: String = _current_type
	var was_recording: bool = _recording
	# Visibility / input / block semantics stay synchronous: is_modal_open() is false and
	# the UI block is released on this call. Only the CRT power-off visual settles (~0.16 s)
	# on the next frames before the layer is hidden and the content freed.
	_open = false
	_current_type = ""
	_busy = false
	_recording = false
	_begin_modal_close_fx(not silent)
	if was_type == "mic_calibration" and was_recording:
		if VoiceService.has_method("cancel_calibration"):
			VoiceService.cancel_calibration()
	if _pushed_block:
		_pushed_block = false
		GameSession.pop_ui_block()


# ---------------------------------------------------------------------------
# Modal CRT power transition (deterministic; no Tween nodes, resets to idle)
# ---------------------------------------------------------------------------

func _start_modal_open_fx() -> void:
	if _frame == null:
		return
	_fx_close_pending = false
	_fx_kind = "opening"
	_fx_t = 0.0
	if _modal_layer != null:
		UIArt.set_subtree_mouse_blocked(_modal_layer, false)
		_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	# CRT power-on chirp (one cue per transition; switching terminals uses a silent close).
	UIArt.play_ui_sfx(self, "ui_modal_open")
	UIArt.apply_modal_fx(_frame, 0.0, UIArt.MODAL_FX_DURATION, false)
	set_process(true)


func _begin_modal_close_fx(play_sound: bool = true) -> void:
	if _frame == null or _modal_layer == null:
		_finish_modal_close()
		return
	_fx_kind = "closing"
	_fx_t = 0.0
	_fx_close_pending = true
	if play_sound:
		UIArt.play_ui_sfx(self, "ui_modal_close")
	UIArt.apply_modal_fx(_frame, 0.0, UIArt.MODAL_FX_DURATION, true)
	# The fading frame is click-through immediately (no swallowed input, no stray button
	# presses); the layer hides and content is freed when the settle finishes.
	if _modal_layer != null:
		UIArt.set_subtree_mouse_blocked(_modal_layer, true)
		_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _finish_modal_close() -> void:
	_fx_close_pending = false
	_fx_kind = "idle"
	_fx_t = 0.0
	if _modal_layer != null:
		UIArt.set_subtree_mouse_blocked(_modal_layer, false)
		_modal_layer.visible = false
		_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _root != null:
		_root.visible = false
	UIArt.reset_modal_fx(_frame)
	_clear_content()
	set_process(false)


func _cancel_modal_fx() -> void:
	if _fx_close_pending:
		_finish_modal_close()
	else:
		_fx_kind = "idle"
		_fx_t = 0.0
		UIArt.reset_modal_fx(_frame)
		set_process(false)


## Steps the open/close transition by `delta` seconds (also driven by _process).
func _step_modal_fx(delta: float) -> void:
	if _fx_kind == "idle":
		set_process(false)
		return
	_fx_t += maxf(0.0, delta)
	var closing: bool = _fx_kind == "closing"
	var running: bool = UIArt.apply_modal_fx(_frame, _fx_t, UIArt.MODAL_FX_DURATION, closing)
	if running:
		return
	if closing:
		_finish_modal_close()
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
		"layer_visible": _modal_layer != null and _modal_layer.visible,
		"root_visible": _root != null and _root.visible,
		"content_children": _content.get_child_count() if _content != null else -1,
	}


## Closes any open modal / host-settings panel (used by tests and scene teardown).
func close_all() -> void:
	close_modal()
	if _host_settings_panel != null and is_instance_valid(_host_settings_panel):
		var panel: HostSettingsUI = _host_settings_panel
		_host_settings_panel = null
		if panel.has_method("close_panel"):
			panel.call("close_panel", true)
		panel.queue_free()


# ===========================================================================
# Modal scaffolding
# ===========================================================================

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS

	_root = Control.new()
	_root.name = "HubUIRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Bunker terminal theme: applied to the modal root, inherited by every Control below.
	UIArt.apply_theme(self)

	_modal_layer = Control.new()
	_modal_layer.name = "ModalLayer"
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_layer.visible = false
	_root.add_child(_modal_layer)
	_modal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(0.016, 0.020, 0.017, 0.86)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_layer.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(_on_scrim_gui_input)

	var center := CenterContainer.new()
	center.name = "ModalCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_frame = PanelContainer.new()
	_frame.name = "ModalFrame"
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.custom_minimum_size = Vector2(880, 0)
	# CRT tube bezel: slightly rounder corners + faint scanline glass behind the content.
	UIArt.style_crt_screen(_frame, "dialog", 0.08, 5)
	center.add_child(_frame)

	var v := VBoxContainer.new()
	v.name = "ModalBox"
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(v)

	# Header: terminal icon + kicker/title on the left, note + optional action + Close on the right.
	var header := HBoxContainer.new()
	header.name = "ModalHeader"
	header.add_theme_constant_override("separation", 12)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(header)
	_header_icon = UIArt.icon_rect("terminal", 34.0, COL_ACCENT)
	_header_icon.name = "ModalIcon"
	_header_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_header_icon)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(titles)
	_kicker_label = _label("HUB TERMINAL", 11, COL_TEAL, false, "mono")
	_kicker_label.name = "ModalKicker"
	titles.add_child(_kicker_label)
	_title_label = _label("", 26, COL_ACCENT, false, "display_bold")
	_title_label.name = "ModalTitle"
	titles.add_child(_title_label)
	# Tiny old-TV OSD tag next to the header notes (e.g. "● CH 02  ·  PLAY").
	_osd_label = _label("● CH 00  ·  PLAY", 9, Color(0.50, 0.62, 0.55, 0.55), false, "mono")
	_osd_label.name = "ModalOsd"
	_osd_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_osd_label)
	_header_note_label = _label("", 11, COL_DIM, false, "mono")
	_header_note_label.name = "ModalHeaderNote"
	_header_note_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_header_note_label)
	_header_action_button = _make_button("RESCAN", "secondary", 12)
	_header_action_button.name = "ModalHeaderAction"
	_header_action_button.custom_minimum_size = Vector2(112, 34)
	_header_action_button.visible = false
	_header_action_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_action_button.pressed.connect(_on_header_action_pressed)
	header.add_child(_header_action_button)
	_close_button = _make_button("CLOSE  ·  ESC", "ghost", 12)
	_close_button.name = "ModalCloseButton"
	_close_button.custom_minimum_size = Vector2(126, 34)
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_button.tooltip_text = "Close this terminal (Esc)."
	_close_button.pressed.connect(close_modal)
	header.add_child(_close_button)

	var rule := ColorRect.new()
	rule.color = Color(0.290, 0.306, 0.267, 0.65)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(rule)

	_content = VBoxContainer.new()
	_content.name = "ModalContent"
	_content.add_theme_constant_override("separation", 10)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_content)

	# Full-screen restrained CRT overlay above the modal (scanlines / grain / vignette).
	_crt_rect = UIArt.crt_overlay_rect(0.36, "CrtOverlay", "modal")
	if _crt_rect != null:
		_root.add_child(_crt_rect)
		_crt_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_crt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _on_scrim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			UIArt.play_ui_sfx(self, "ui_click")
			close_modal()


func _open_modal(t: String) -> bool:
	_ensure_built()
	if _open and _current_type == t:
		# Already open (double-click / repeated interact): keep the existing modal and block.
		return true
	# A terminal modal and the HostSettingsUI modal never coexist: close settings first.
	if _host_settings_panel != null and is_instance_valid(_host_settings_panel):
		var hs: HostSettingsUI = _host_settings_panel
		_host_settings_panel = null
		if hs.has_method("close_panel"):
			hs.call("close_panel", true)
		if is_instance_valid(hs):
			hs.queue_free()
	if _open:
		# Switching terminals: close silently so only the new modal's open chirp plays.
		close_modal(true)
	# Any in-flight close fade is cancelled (its close chirp already played for that action).
	_fx_close_pending = false
	_fx_kind = "idle"
	_fx_t = 0.0
	UIArt.reset_modal_fx(_frame)
	_current_type = t
	_open = true
	_busy = false
	_header_action_button.visible = false
	_root.visible = true
	_modal_layer.visible = true
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_build_modal(t)
	if not _pushed_block:
		_pushed_block = true
		GameSession.push_ui_block()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_start_modal_open_fx()
	return true


func _build_modal(t: String) -> void:
	_clear_content()
	var meta: Dictionary = TERMINAL_META.get(t, TERMINAL_META["host_settings"])
	_kicker_label.text = str(meta.get("kicker", "HUB TERMINAL"))
	_title_label.text = str(meta.get("title", t.capitalize()))
	_header_note_label.text = str(meta.get("note", ""))
	_frame.custom_minimum_size = Vector2(float(meta.get("width", 880.0)), 0.0)
	if _header_icon != null:
		var head_tex: Texture2D = UIArt.icon(str(TERMINAL_ICONS.get(t, "terminal")))
		_header_icon.texture = head_tex
		_header_icon.visible = head_tex != null
	if _osd_label != null:
		_osd_label.text = "● %s  ·  PLAY" % str(TERMINAL_OSD.get(t, "CH 00"))
	if _header_action_button != null:
		# Only the field manual uses the header action; start every modal from a clean button.
		_header_action_button.icon = null
		_header_action_button.text = "RESCAN"
		UIArt.style_button(_header_action_button, "default")
		UIArt.set_button_font_size(_header_action_button, 12)
	match t:
		"mic_calibration":
			_build_mic_calibration()
		"locker":
			_build_locker()
		"meta_progression":
			_build_meta_progression()
		"field_manual":
			_build_field_manual()
		"descent_elevator":
			_build_descent_elevator()
		_:
			_build_host_settings_info()


func _clear_content() -> void:
	if _content != null:
		for ch in _content.get_children():
			_content.remove_child(ch)
			ch.queue_free()
	_mic_status_label = null
	_mic_help_label = null
	_device_option = null
	_refresh_devices_button = null
	_vad_slider = null
	_vad_value_label = null
	_calib_state_label = null
	_calib_progress_label = null
	_calib_db_label = null
	_calib_bar = null
	_calib_result_label = null
	_calib_path_label = null
	_record_button = null
	_cancel_button = null
	_locker_current_label = null
	_locker_preview = null
	_locker_preview_caption = null
	_locker_swatches.clear()
	_locker_picker = null
	_locker_visor_option = null
	_locker_visor_desc = null
	_locker_chassis_buttons.clear()
	_locker_chassis_desc = null
	_locker_chassis_ids.clear()
	_locker_feedback_label = null
	_locker_apply_button = null
	_meta_balance_label = null
	_meta_rows_box = null
	_meta_feedback_label = null
	_field_manual_panel = null
	_slot_buttons.clear()
	_elevator_detail_box = null
	_start_button = null
	_load_button = null
	_elevator_feedback_label = null


func _on_terminal_requested(terminal_type: String, _player: Node = null) -> void:
	open_terminal(terminal_type)


func _on_header_action_pressed() -> void:
	if _current_type == "field_manual" and _field_manual_panel != null and is_instance_valid(_field_manual_panel):
		_field_manual_panel.refresh()
		_update_manual_header_note()


func _update_manual_header_note() -> void:
	if _header_note_label == null:
		return
	var count: int = 0
	if _field_manual_panel != null and is_instance_valid(_field_manual_panel):
		count = _field_manual_panel.get_entries().size()
	_header_note_label.text = "%d RECORD%s  ·  AUTO-DISCOVERED" % [count, "" if count == 1 else "S"]


# ===========================================================================
# Host settings (host: real HostSettingsUI modal; clients: info panel)
# ===========================================================================

func _open_host_settings() -> void:
	# HostSettingsUI manages its own single UI block, so drop ours first (silent: its own open chirp plays).
	if _open:
		close_modal(true)
	if _host_settings_panel != null and is_instance_valid(_host_settings_panel):
		if _host_settings_panel.has_method("open_panel"):
			_host_settings_panel.call("open_panel")
		return
	var panel: HostSettingsUI = HostSettingsUI.new()
	panel.name = "HostSettingsUI"
	panel.connect("closed", Callable(self, "_on_host_settings_closed"))
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_host_settings_panel = panel
	if panel.has_method("open_panel"):
		panel.call("open_panel")
	else:
		panel.visible = true


func _on_host_settings_closed() -> void:
	if _host_settings_panel != null and is_instance_valid(_host_settings_panel):
		_host_settings_panel.queue_free()
	_host_settings_panel = null


# ===========================================================================
# Terminal: MIC CALIBRATION
# ===========================================================================

func _build_mic_calibration() -> void:
	_recording = false
	_content.add_child(_label("Records a clean 10-second 16 kHz mono voiceprint reference for this recon unit's recorder. The Director uses it to recognise the voice on your channel — and so does anything that learns to copy you.", 13, COL_MUTED, true))

	# --- Microphone status panel (dim CRT-teal plate) ---
	var status_panel := _panel(Color(0.055, 0.067, 0.055, 0.94), Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.75), 14, 10)
	_content.add_child(status_panel)
	var sbox := VBoxContainer.new()
	sbox.add_theme_constant_override("separation", 4)
	sbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_panel.add_child(sbox)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sbox.add_child(srow)
	srow.add_child(UIArt.icon_rect("mic", 18.0, COL_ACCENT))
	_mic_status_label = _label("MICROPHONE", 15, COL_TEXT, false, "display_semibold")
	_mic_status_label.name = "MicStatusLabel"
	srow.add_child(_mic_status_label)
	_mic_help_label = _label("", 12, COL_MUTED, true)
	_mic_help_label.name = "MicHelpLabel"
	sbox.add_child(_mic_help_label)

	# --- Device row ---
	var dev_row := _row(10)
	_content.add_child(dev_row)
	dev_row.add_child(_row_label("INPUT DEVICE", 132.0))
	_device_option = OptionButton.new()
	_device_option.name = "MicDeviceOption"
	_device_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_device_option.custom_minimum_size = Vector2(0, 34)
	_device_option.focus_mode = Control.FOCUS_NONE
	_device_option.tooltip_text = "Microphone used for voice capture and calibration."
	_style_option(_device_option)
	_device_option.item_selected.connect(_on_mic_device_selected)
	dev_row.add_child(_device_option)
	_refresh_devices_button = _make_button("REFRESH", "secondary", 12)
	_refresh_devices_button.name = "MicRefreshButton"
	_refresh_devices_button.custom_minimum_size = Vector2(126, 34)
	UIArt.style_icon_button(_refresh_devices_button, "eye", "REFRESH", "default")
	UIArt.set_button_font_size(_refresh_devices_button, 12)
	_refresh_devices_button.tooltip_text = "Re-scan audio devices and microphone availability."
	_refresh_devices_button.pressed.connect(_on_mic_refresh_pressed)
	dev_row.add_child(_refresh_devices_button)

	# --- VAD row ---
	var vad_row := _row(10)
	_content.add_child(vad_row)
	vad_row.add_child(_row_label("VAD THRESHOLD", 132.0))
	_vad_slider = HSlider.new()
	_vad_slider.name = "VadThresholdSlider"
	_vad_slider.min_value = -60.0
	_vad_slider.max_value = -20.0
	_vad_slider.step = 0.5
	_vad_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vad_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_vad_slider.custom_minimum_size = Vector2(0, 24)
	_vad_slider.focus_mode = Control.FOCUS_NONE
	_vad_slider.tooltip_text = "Voice-activity threshold. Lower = more sensitive (captures quieter speech, but also more room noise)."
	var vad_now: float = _voice_vad_threshold()
	_vad_slider.set_value_no_signal(clampf(vad_now, -60.0, -20.0))
	_vad_slider.value_changed.connect(_on_vad_changed)
	vad_row.add_child(_vad_slider)
	_vad_value_label = _label("", 13, COL_ACCENT, false, "mono")
	_vad_value_label.name = "VadValueLabel"
	_vad_value_label.custom_minimum_size = Vector2(82, 0)
	_vad_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vad_row.add_child(_vad_value_label)
	_update_vad_label(_vad_slider.value)
	_content.add_child(_label("Lower = more sensitive: quiet speech is captured more often, but breathing and room noise start counting as speech. Default is -38 dB.", 11, COL_DIM, true))

	# --- Level / progress panel ---
	var prog_panel := _panel(COL_SUBPANEL, COL_CARD_BORDER, 14, 10)
	_content.add_child(prog_panel)
	var pbox := VBoxContainer.new()
	pbox.add_theme_constant_override("separation", 6)
	pbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_panel.add_child(pbox)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 10)
	prow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbox.add_child(prow)
	_calib_state_label = _label("STANDBY", 13, COL_MUTED, false, "display_semibold")
	_calib_state_label.name = "CalibStateLabel"
	_calib_state_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prow.add_child(_calib_state_label)
	_calib_db_label = _label("LEVEL  — dB", 13, COL_MUTED, false, "mono")
	_calib_db_label.name = "CalibDbLabel"
	_calib_db_label.custom_minimum_size = Vector2(132, 0)
	_calib_db_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prow.add_child(_calib_db_label)
	_calib_progress_label = _label("0.0 / 10.0 s", 13, COL_TEXT, false, "mono")
	_calib_progress_label.name = "CalibProgressLabel"
	_calib_progress_label.custom_minimum_size = Vector2(112, 0)
	_calib_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prow.add_child(_calib_progress_label)
	_calib_bar = ProgressBar.new()
	_calib_bar.name = "CalibProgressBar"
	_calib_bar.show_percentage = false
	_calib_bar.min_value = 0.0
	_calib_bar.max_value = CONST_CALIB_SECONDS
	_calib_bar.step = 0.0
	_calib_bar.value = 0.0
	_calib_bar.custom_minimum_size = Vector2(0, 16)
	_calib_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIArt.style_progress(_calib_bar, COL_ACCENT)
	pbox.add_child(_calib_bar)
	pbox.add_child(_label("Read aloud in your normal speaking voice: \"The quick brown fox jumps over the lazy dog. Echo checks the signal — one, two, three, five, nine.\"", 11, COL_DIM, true))

	# --- Result + path ---
	_calib_result_label = _label("", 13, COL_TEXT, true)
	_calib_result_label.name = "CalibResultLabel"
	_content.add_child(_calib_result_label)
	_calib_path_label = _label("", 11, COL_DIM, true, "mono")
	_calib_path_label.name = "CalibPathLabel"
	_content.add_child(_calib_path_label)

	# --- Buttons ---
	var btn_row := _row(10)
	_content.add_child(btn_row)
	_record_button = _make_button("RECORD 10 s", "primary", 14)
	_record_button.name = "RecordButton"
	_record_button.custom_minimum_size = Vector2(196, 40)
	UIArt.style_icon_button(_record_button, "mic", "RECORD 10 s", "primary")
	UIArt.set_button_font_size(_record_button, 14)
	_record_button.pressed.connect(_on_record_pressed)
	UIArt.set_button_sfx(_record_button, "none")
	btn_row.add_child(_record_button)
	_cancel_button = _make_button("CANCEL RECORDING", "ghost", 13)
	_cancel_button.name = "CancelRecordButton"
	_cancel_button.custom_minimum_size = Vector2(196, 40)
	_cancel_button.tooltip_text = "Stop recording without saving a calibration sample."
	_cancel_button.pressed.connect(_on_cancel_record_pressed)
	btn_row.add_child(_cancel_button)
	var btn_spacer := Control.new()
	btn_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_row.add_child(btn_spacer)
	var save_hint := _label("Saved to user://voice_pool/<your-uuid>/ and synced to the host", 11, COL_DIM, false, "mono")
	save_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_row.add_child(save_hint)

	# Populate devices last: refreshing devices can emit mic_status_changed synchronously.
	_populate_mic_devices()
	_refresh_mic_state_from_service()
	_update_mic_widgets()
	_update_calib_result_widgets()


func _voice_vad_threshold() -> float:
	if VoiceService == null:
		return -38.0
	var v: Variant = VoiceService.get("vad_threshold_db")
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return -38.0


func _update_vad_label(value: float) -> void:
	if _vad_value_label == null:
		return
	_vad_value_label.text = "%.1f dB" % value
	_vad_value_label.add_theme_color_override("font_color", COL_WARN if value > -30.0 else COL_ACCENT)


func _on_vad_changed(value: float) -> void:
	_update_vad_label(value)
	if VoiceService != null:
		VoiceService.vad_threshold_db = value


func _populate_mic_devices() -> void:
	if _device_option == null:
		return
	_device_option.clear()
	if VoiceService == null:
		_device_option.add_item("Default (voice service unavailable)")
		_device_option.disabled = true
		return
	var devices: Array = []
	if VoiceService.has_method("refresh_input_devices"):
		var dv: Variant = VoiceService.call("refresh_input_devices")
		if typeof(dv) == TYPE_ARRAY:
			devices = dv as Array
	if devices.is_empty():
		devices.append("Default")
	var current: String = str(VoiceService.get("input_device_name"))
	if current == "":
		current = "Default"
	var sel: int = 0
	for i in range(devices.size()):
		var dn: String = str(devices[i])
		_device_option.add_item(dn)
		if dn == current:
			sel = i
	_device_option.select(sel)


func _refresh_mic_state_from_service() -> void:
	if VoiceService == null:
		_mic_available = false
		_mic_message = "Voice service unavailable."
		return
	var av: Variant = VoiceService.get("mic_available")
	_mic_available = typeof(av) == TYPE_BOOL and bool(av)
	var mv: Variant = VoiceService.get("_last_mic_message")
	var msg: String = str(mv) if typeof(mv) == TYPE_STRING else ""
	if msg == "":
		if _mic_available:
			msg = "Microphone ready (%s)." % str(VoiceService.get("input_device_name"))
		else:
			msg = "No microphone detected."
	_mic_message = msg


func _on_mic_refresh_pressed() -> void:
	if _recording:
		return
	_populate_mic_devices()
	_refresh_mic_state_from_service()
	_update_mic_widgets()


func _on_mic_device_selected(index: int) -> void:
	if _device_option == null or _recording:
		return
	if index < 0 or index >= _device_option.item_count:
		return
	var device_name: String = _device_option.get_item_text(index)
	if VoiceService != null and VoiceService.has_method("set_input_device"):
		VoiceService.call("set_input_device", device_name)
	_refresh_mic_state_from_service()
	_update_mic_widgets()


func _mic_no_mic_help() -> String:
	if _mic_available:
		return ""
	return "\nNo usable microphone? You can still play: subtitles cover every Mimic line, and the Director falls back to spliced clips or text-only taunts. Connect a mic, press REFRESH and record whenever you are ready."


func _update_mic_widgets() -> void:
	if not _open or _current_type != "mic_calibration":
		return
	if _mic_status_label != null:
		if _mic_available:
			_mic_status_label.text = "● MICROPHONE READY"
			_mic_status_label.add_theme_color_override("font_color", COL_OK)
		else:
			_mic_status_label.text = "● MICROPHONE UNAVAILABLE"
			_mic_status_label.add_theme_color_override("font_color", COL_WARN)
	if _mic_help_label != null:
		_mic_help_label.text = _mic_message + _mic_no_mic_help()
		_mic_help_label.add_theme_color_override("font_color", COL_MUTED if _mic_available else Color(0.84, 0.76, 0.58, 1.0))
	if _record_button != null:
		_record_button.disabled = (not _mic_available) or _recording
		_record_button.text = "RECORDING…" if _recording else "RECORD 10 s"
		if _recording:
			_record_button.tooltip_text = "Recording a 10-second calibration sample…"
		elif not _mic_available:
			_record_button.tooltip_text = "No microphone is available. Connect an input device and press REFRESH, or play without voice capture."
		else:
			_record_button.tooltip_text = "Record a 10-second calibration sample from the selected microphone."
	if _cancel_button != null:
		_cancel_button.disabled = not _recording
	if _device_option != null:
		_device_option.disabled = _recording
		if VoiceService != null:
			var current: String = str(VoiceService.get("input_device_name"))
			for i in range(_device_option.item_count):
				if _device_option.get_item_text(i) == current:
					if _device_option.selected != i:
						_device_option.select(i)
					break
	if _refresh_devices_button != null:
		_refresh_devices_button.disabled = _recording
	if _calib_state_label != null and not _recording:
		_calib_state_label.text = "STANDBY  ·  READY TO RECORD" if _mic_available else "STANDBY  ·  NO MICROPHONE"
		_calib_state_label.add_theme_color_override("font_color", COL_MUTED)


func _update_calib_result_widgets() -> void:
	if _calib_result_label == null:
		return
	if not _last_calib_had_event:
		var existing: String = _existing_calibration_path()
		if existing != "":
			_calib_result_label.text = "Calibration sample on file — record again to replace it."
			_calib_result_label.add_theme_color_override("font_color", COL_ACCENT)
			if _calib_path_label != null:
				_calib_path_label.text = "SAVED FILE  %s" % existing
		else:
			_calib_result_label.text = "No calibration recorded this session yet. One clean 10-second sample lets the Director clone your voice for the Mimic."
			_calib_result_label.add_theme_color_override("font_color", COL_MUTED)
			if _calib_path_label != null:
				_calib_path_label.text = ""
		return
	var col: Color = COL_OK if _last_calib_ok else COL_WARN
	var msg_line: String = _last_calib_message
	var low_msg: String = msg_line.to_lower()
	if _last_calib_ok:
		if not (low_msg.begins_with("calibration saved") or low_msg.begins_with("saved")):
			msg_line = "Calibration saved — " + msg_line
	else:
		if not (low_msg.begins_with("calibration not saved") or low_msg.begins_with("calibration failed") or low_msg.begins_with("calibration cancelled") or low_msg.begins_with("calibration canceled")):
			msg_line = "Calibration not saved — " + msg_line
	_calib_result_label.text = msg_line
	_calib_result_label.add_theme_color_override("font_color", col)
	if _calib_path_label != null:
		if _last_calib_path != "":
			_calib_path_label.text = "SAVED FILE  %s" % _last_calib_path
		else:
			_calib_path_label.text = ""


## Path of an existing calibration clip for the local profile, or "" when none exists.
## M3 VoicePool stores calibration as a clip with source/purpose "calibration"
## (user://voice_pool/<uuid>/<clip_id>.wav); the legacy calibration.wav is a fallback.
func _existing_calibration_path() -> String:
	var uuid: String = ""
	if NetworkManager != null:
		var p: Variant = NetworkManager.get("profile")
		if typeof(p) == TYPE_DICTIONARY:
			uuid = str((p as Dictionary).get("uuid", ""))
	if uuid == "":
		return ""
	var vp: Node = get_node_or_null("/root/VoicePool")
	if vp != null and vp.has_method("get_clips_for_uuid"):
		var clips_v: Variant = vp.call("get_clips_for_uuid", uuid)
		if typeof(clips_v) == TYPE_ARRAY:
			var best_id: String = ""
			var best_file: String = ""
			for c_v in (clips_v as Array):
				if typeof(c_v) != TYPE_DICTIONARY:
					continue
				var c: Dictionary = c_v as Dictionary
				if str(c.get("source", "")) == "calibration" or str(c.get("purpose", "")) == "calibration":
					var cid: String = str(c.get("clip_id", ""))
					if cid > best_id:
						best_id = cid
						best_file = str(c.get("file", ""))
			if best_id != "":
				if best_file == "":
					best_file = best_id + ".wav"
				return "user://voice_pool/%s/%s" % [uuid, best_file]
	var legacy: String = "user://voice_pool/%s/calibration.wav" % uuid
	if FileAccess.file_exists(legacy):
		return legacy
	return ""


func _on_record_pressed() -> void:
	if _recording or not _open or _current_type != "mic_calibration":
		return
	if VoiceService == null or not VoiceService.has_method("start_calibration"):
		_last_calib_had_event = true
		_last_calib_ok = false
		_last_calib_path = ""
		_last_calib_message = "Voice service unavailable."
		_update_calib_result_widgets()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	if _calib_bar != null:
		_calib_bar.max_value = CONST_CALIB_SECONDS
		_calib_bar.value = 0.0
	if _calib_progress_label != null:
		_calib_progress_label.text = "0.0 / 10.0 s"
	if _calib_db_label != null:
		_calib_db_label.text = "LEVEL  — dB"
		_calib_db_label.add_theme_color_override("font_color", COL_MUTED)
	var prev_sig: String = "%s|%s" % [_last_calib_message, str(_last_calib_ok)]
	var started: bool = false
	var ok_v: Variant = VoiceService.call("start_calibration", CONST_CALIB_SECONDS)
	if typeof(ok_v) == TYPE_BOOL:
		started = bool(ok_v)
	if started:
		_recording = true
		UIArt.play_ui_sfx(self, "ui_confirm")
		if _calib_state_label != null:
			_calib_state_label.text = "● RECORDING — SPEAK NOW"
			_calib_state_label.add_theme_color_override("font_color", Color(0.92, 0.54, 0.38, 1.0))
		if _calib_result_label != null:
			_calib_result_label.text = "Recording… keep the microphone steady and read the phrase below."
			_calib_result_label.add_theme_color_override("font_color", COL_ACCENT)
		if _calib_path_label != null:
			_calib_path_label.text = ""
	else:
		_recording = false
		var now_sig: String = "%s|%s" % [_last_calib_message, str(_last_calib_ok)]
		if now_sig == prev_sig:
			# start_calibration() returned false without emitting calibration_finished.
			_last_calib_had_event = true
			_last_calib_ok = false
			_last_calib_path = ""
			_last_calib_message = "Could not start calibration. Check the microphone and try again."
			_update_calib_result_widgets()
			UIArt.play_ui_sfx(self, "ui_error")
	_update_mic_widgets()


func _on_cancel_record_pressed() -> void:
	if not _recording:
		return
	_recording = false
	if VoiceService != null and VoiceService.has_method("cancel_calibration"):
		VoiceService.call("cancel_calibration")
	_update_mic_widgets()


func _on_mic_status_changed(available: bool, message: String) -> void:
	_mic_available = available
	if message.strip_edges() != "":
		_mic_message = message.strip_edges()
	if _open and _current_type == "mic_calibration":
		_update_mic_widgets()


func _on_calibration_progress(elapsed: float, total: float, rms_db: float) -> void:
	if not _open or _current_type != "mic_calibration":
		return
	if _calib_bar != null:
		_calib_bar.max_value = maxf(total, 0.1)
		_calib_bar.value = clampf(elapsed, 0.0, _calib_bar.max_value)
	if _calib_progress_label != null:
		_calib_progress_label.text = "%.1f / %.1f s" % [clampf(elapsed, 0.0, maxf(total, 0.0)), total]
	if _calib_db_label != null:
		if rms_db <= -79.0 or not is_finite(rms_db):
			_calib_db_label.text = "LEVEL  SILENCE"
			_calib_db_label.add_theme_color_override("font_color", COL_DIM)
		else:
			_calib_db_label.text = "LEVEL  %.1f dB" % rms_db
			var col: Color = COL_OK
			if rms_db < -40.0:
				col = COL_WARN
			elif rms_db > -3.0:
				col = COL_DANGER
			_calib_db_label.add_theme_color_override("font_color", col)
	if _calib_state_label != null and _recording:
		var pct: int = int(round(clampf(elapsed / maxf(total, 0.001), 0.0, 1.0) * 100.0))
		_calib_state_label.text = "● RECORDING — SPEAK NOW  (%d%%)" % pct


func _on_calibration_finished(ok: bool, path: String, message: String) -> void:
	_recording = false
	var msg: String = message.strip_edges()
	if msg == "":
		msg = "Calibration saved." if ok else "Calibration failed."
	_last_calib_had_event = true
	_last_calib_ok = ok
	_last_calib_path = path.strip_edges()
	_last_calib_message = msg
	if not _open or _current_type != "mic_calibration":
		return
	UIArt.play_ui_sfx(self, "ui_confirm" if ok else "ui_error")
	if ok and _calib_bar != null:
		_calib_bar.value = _calib_bar.max_value
		if _calib_progress_label != null:
			_calib_progress_label.text = "%.1f / %.1f s" % [_calib_bar.max_value, _calib_bar.max_value]
	_update_mic_widgets()
	_update_calib_result_widgets()


# ===========================================================================
# Terminal: SUIT LOCKER
# ===========================================================================

func _build_locker() -> void:
	var prof: Dictionary = _read_profile()
	_locker_profile_color = _color_from_profile(prof)
	_locker_profile_visor = _visor_from_profile(prof)
	_locker_profile_chassis = _chassis_from_profile(prof)
	_locker_color = _locker_profile_color
	_locker_visor = _locker_profile_visor
	_locker_chassis = _locker_profile_chassis
	_locker_feedback_text = ""
	_locker_feedback_color = COL_MUTED
	_locker_syncing = false
	_locker_swatches.clear()
	_locker_chassis_buttons.clear()
	_locker_chassis_ids.clear()
	_last_applied_patch = {}

	_content.add_child(_label("Autonomous recon unit customization — every choice is copied by Mimics. A copied chassis, face and paint job is still a Mimic: check the voice, count the squad, trust the chest lamp.", 13, COL_MUTED, true))

	_locker_current_label = _label("", 12, COL_TEAL, false, "mono")
	_locker_current_label.name = "LockerCurrentLabel"
	_content.add_child(_locker_current_label)

	# --- Live preview (body silhouette + paint + optic face) ---
	var prev_panel := _panel(Color(0.043, 0.050, 0.043, 0.94), COL_CARD_BORDER, 12, 6)
	_content.add_child(prev_panel)
	var prev_box := VBoxContainer.new()
	prev_box.add_theme_constant_override("separation", 2)
	prev_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prev_panel.add_child(prev_box)
	_locker_preview = _SuitPreview.new()
	_locker_preview.name = "SuitPreview"
	_locker_preview.custom_minimum_size = Vector2(0, 128)
	_locker_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prev_box.add_child(_locker_preview)
	_locker_preview_caption = _label("", 11, COL_MUTED, false, "mono")
	_locker_preview_caption.name = "SuitPreviewCaption"
	_locker_preview_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prev_box.add_child(_locker_preview_caption)

	# --- Section: CHASSIS / BODY ---
	var chassis_styles: Array[Dictionary] = _chassis_styles()
	var chassis_row := _row(8)
	_content.add_child(chassis_row)
	chassis_row.add_child(_row_label("CHASSIS / BODY", 132.0))
	for i in range(chassis_styles.size()):
		var cdef: Dictionary = chassis_styles[i]
		var cid: String = str(cdef.get("id", "recon"))
		if cid == "" or _locker_chassis_ids.has(cid):
			continue
		_locker_chassis_ids.append(cid)
		var cb := Button.new()
		cb.name = "ChassisButton_%s" % cid
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(0, 34)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.text = str(cdef.get("name", cid.capitalize())).to_upper()
		cb.tooltip_text = str(cdef.get("desc", ""))
		cb.pressed.connect(_on_locker_chassis_pressed.bind(cid))
		chassis_row.add_child(cb)
		_locker_chassis_buttons.append(cb)
	for u in range(_locker_chassis_buttons.size()):
		UIArt.set_button_font_size(_locker_chassis_buttons[u], 12)
	_locker_chassis_desc = _label("", 12, COL_MUTED, true)
	_locker_chassis_desc.name = "ChassisDescLabel"
	_content.add_child(_locker_chassis_desc)

	# --- Section: FACE / OPTICS ---
	var visor_row := _row(10)
	_content.add_child(visor_row)
	visor_row.add_child(_row_label("FACE / OPTICS", 132.0))
	_locker_visor_option = OptionButton.new()
	_locker_visor_option.name = "VisorOption"
	_locker_visor_option.focus_mode = Control.FOCUS_NONE
	_locker_visor_option.custom_minimum_size = Vector2(180, 34)
	_locker_visor_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_locker_visor_option.tooltip_text = "Optic / face pattern. Mimics copy the exact style."
	_style_option(_locker_visor_option)
	var styles: Array[String] = _visor_styles()
	var vsel: int = 0
	for i in range(styles.size()):
		_locker_visor_option.add_item(styles[i].to_upper())
		if styles[i] == _locker_visor:
			vsel = i
	_locker_visor_option.select(vsel)
	if vsel < styles.size():
		_locker_visor = styles[vsel]
	_locker_visor_option.item_selected.connect(_on_locker_visor_selected)
	visor_row.add_child(_locker_visor_option)
	_locker_visor_desc = _label("", 12, COL_MUTED, true)
	_locker_visor_desc.name = "VisorDescLabel"
	_locker_visor_desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	visor_row.add_child(_locker_visor_desc)

	# --- Section: PAINT JOB ---
	var color_row := _row(8)
	_content.add_child(color_row)
	color_row.add_child(_row_label("PAINT JOB", 132.0))
	for i in range(LOCKER_PRESETS.size()):
		var preset: Dictionary = LOCKER_PRESETS[i]
		var b := Button.new()
		b.name = "SuitPreset%d" % (i + 1)
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(40, 34)
		b.tooltip_text = "Armor paint: %s" % str(preset["name"])
		b.pressed.connect(_on_locker_preset_pressed.bind(i))
		color_row.add_child(b)
		UIArt.attach_button_sfx(b)
		_locker_swatches.append(b)
	var cspacer := Control.new()
	cspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cspacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	color_row.add_child(cspacer)
	var custom_cap := _label("CUSTOM", 11, COL_MUTED, false, "mono")
	custom_cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	color_row.add_child(custom_cap)
	_locker_picker = ColorPickerButton.new()
	_locker_picker.name = "SuitColorPicker"
	_locker_picker.edit_alpha = false
	_locker_picker.custom_minimum_size = Vector2(66, 34)
	_locker_picker.focus_mode = Control.FOCUS_NONE
	_locker_picker.tooltip_text = "Pick any custom armor paint colour."
	_locker_picker.color = _locker_color
	_locker_picker.color_changed.connect(_on_locker_color_changed)
	color_row.add_child(_locker_picker)
	UIArt.attach_button_sfx(_locker_picker)

	# --- Feedback + Apply ---
	_locker_feedback_label = _label("", 13, COL_MUTED, true)
	_locker_feedback_label.name = "LockerFeedbackLabel"
	_content.add_child(_locker_feedback_label)
	var act_row := _row(12)
	_content.add_child(act_row)
	_locker_apply_button = _make_button("APPLY TO PROFILE", "success", 14)
	_locker_apply_button.name = "LockerApplyButton"
	_locker_apply_button.custom_minimum_size = Vector2(226, 40)
	UIArt.style_icon_button(_locker_apply_button, "locker", "APPLY TO PROFILE", "success")
	UIArt.set_button_font_size(_locker_apply_button, 14)
	_locker_apply_button.tooltip_text = "Save this chassis, face and paint job to your profile and broadcast it to the lobby."
	_locker_apply_button.pressed.connect(_on_locker_apply_pressed)
	UIArt.set_button_sfx(_locker_apply_button, "none")
	act_row.add_child(_locker_apply_button)
	var note := _label("Applied to your profile and broadcast to the lobby — every recon unit sees it immediately. So does anything copying them.", 11, COL_DIM, true)
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	act_row.add_child(note)

	_update_locker_current_label()
	_update_locker_preview()


## Available chassis definitions: NetworkManager.get_chassis_styles() when present
## (array of {id, name, desc} or id strings), otherwise the local 3-chassis fallback.
func _chassis_styles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	if NetworkManager != null and NetworkManager.has_method("get_chassis_styles"):
		var v: Variant = NetworkManager.call("get_chassis_styles")
		if typeof(v) == TYPE_ARRAY:
			for it in (v as Array):
				var cid: String = ""
				var cname: String = ""
				var cdesc: String = ""
				if typeof(it) == TYPE_DICTIONARY:
					var d: Dictionary = it as Dictionary
					cid = str(d.get("id", "")).strip_edges().to_lower()
					cname = str(d.get("name", "")).strip_edges()
					cdesc = str(d.get("desc", "")).strip_edges()
				elif typeof(it) == TYPE_STRING:
					cid = str(it).strip_edges().to_lower()
				if cid == "" or seen.has(cid):
					continue
				seen[cid] = true
				out.append({"id": cid, "name": cname if cname != "" else cid.capitalize(), "desc": cdesc})
	if out.is_empty():
		for fb_v in CHASSIS_FALLBACK:
			var fb: Dictionary = fb_v as Dictionary
			out.append({"id": str(fb.get("id", "recon")), "name": str(fb.get("name", "Recon")), "desc": str(fb.get("desc", ""))})
	# Make sure the default "recon" chassis is always selectable even if the provider omits it.
	var has_recon: bool = false
	for o in out:
		if str((o as Dictionary).get("id", "")) == "recon":
			has_recon = true
			break
	if not has_recon:
		var rec: Dictionary = CHASSIS_FALLBACK[0] as Dictionary
		out.push_front({"id": "recon", "name": str(rec.get("name", "Recon Mk I")), "desc": str(rec.get("desc", ""))})
	return out


## Chassis id from a profile dictionary (guarded read; defaults to "recon").
func _chassis_from_profile(prof: Dictionary) -> String:
	var raw_v: Variant = prof.get("chassis", "")
	var cid: String = str(raw_v).strip_edges().to_lower() if raw_v != null else ""
	if cid == "":
		return "recon"
	var ids: Array[String] = []
	for d in _chassis_styles():
		ids.append(str((d as Dictionary).get("id", "")))
	if ids.has(cid):
		return cid
	return "recon" if ids.has("recon") or ids.is_empty() else ids[0]


func _chassis_display_name(chassis_id: String) -> String:
	var cid: String = chassis_id.strip_edges().to_lower()
	for d in _chassis_styles():
		var dd: Dictionary = d as Dictionary
		if str(dd.get("id", "")) == cid:
			return str(dd.get("name", cid.capitalize()))
	return cid.capitalize()


func _chassis_description(chassis_id: String) -> String:
	var cid: String = chassis_id.strip_edges().to_lower()
	for d in _chassis_styles():
		var dd: Dictionary = d as Dictionary
		if str(dd.get("id", "")) == cid:
			var desc: String = str(dd.get("desc", "")).strip_edges()
			if desc != "":
				return desc
	return "Custom recon chassis."


## Patch dictionary sent by the last APPLY press (diagnostics / tests): {chassis, suit_color, visor}.
func get_last_customization_patch() -> Dictionary:
	return _last_applied_patch.duplicate(true)


func _visor_styles() -> Array[String]:
	var out: Array[String] = []
	if NetworkManager != null and NetworkManager.has_method("get_visor_styles"):
		var v: Variant = NetworkManager.call("get_visor_styles")
		if typeof(v) == TYPE_ARRAY:
			for it in (v as Array):
				var s: String = str(it).strip_edges().to_lower()
				if s != "" and not out.has(s):
					out.append(s)
	if out.is_empty():
		for s2 in VISOR_FALLBACK:
			out.append(s2)
	return out


func _visor_description(visor: String) -> String:
	match visor:
		"standard":
			return "Standard optic — one clean sensor band. Balanced recon faceplate, cheap to repair."
		"split":
			return "Split optic — twin angled lenses. Reads like two eyes in the dark; unnerving up close."
		"halo":
			return "Halo optic — a full sensor ring around the helmet. Unmissable — and easy to imitate."
		"veteran":
			return "Veteran optic — a scarred band from too many deployments. Worn with pride."
	return "Custom optic pattern."


func _update_locker_current_label() -> void:
	if _locker_current_label == null:
		return
	var prof: Dictionary = _read_profile()
	var name_s: String = str(prof.get("name", "Operator")).strip_edges()
	if name_s == "":
		name_s = "Operator"
	_locker_current_label.text = "CURRENT LOOK   ·   %s   ·   CHASSIS %s   ·   FACE %s   ·   PAINT #%s" % [name_s.to_upper(), _locker_profile_chassis.to_upper(), _locker_profile_visor.to_upper(), _locker_profile_color.to_html(false).to_upper()]
	_locker_current_label.add_theme_color_override("font_color", COL_TEAL)


func _update_locker_preview() -> void:
	if _locker_preview != null and is_instance_valid(_locker_preview):
		_locker_preview.suit_color = _locker_color
		_locker_preview.visor_style = _locker_visor
		_locker_preview.chassis = _locker_chassis
		_locker_preview.queue_redraw()
	if _locker_preview_caption != null:
		_locker_preview_caption.text = "LIVE PREVIEW   ·   %s   ·   FACE %s   ·   PAINT #%s" % [_chassis_display_name(_locker_chassis).to_upper(), _locker_visor.to_upper(), _locker_color.to_html(false).to_upper()]
	if _locker_chassis_desc != null:
		_locker_chassis_desc.text = _chassis_description(_locker_chassis)
	for i in range(_locker_chassis_buttons.size()):
		var cb: Button = _locker_chassis_buttons[i]
		if cb == null:
			continue
		var cid: String = _locker_chassis_ids[i] if i < _locker_chassis_ids.size() else ""
		var selected: bool = cid == _locker_chassis
		UIArt.set_button_font_size(cb, 12)
		UIArt.style_button(cb, "primary" if selected else "default")
	if _locker_visor_desc != null:
		_locker_visor_desc.text = _visor_description(_locker_visor)
	if _locker_picker != null and not _locker_picker.color.is_equal_approx(_locker_color):
		_locker_syncing = true
		_locker_picker.color = _locker_color
		_locker_syncing = false
	for i in range(_locker_swatches.size()):
		var preset: Dictionary = LOCKER_PRESETS[i]
		var pc: Color = preset["color"]
		_style_swatch(_locker_swatches[i], pc, pc.is_equal_approx(_locker_color))
	if _locker_feedback_label != null:
		if _locker_feedback_text != "":
			_locker_feedback_label.text = _locker_feedback_text
			_locker_feedback_label.add_theme_color_override("font_color", _locker_feedback_color)
		else:
			var dirty: bool = _locker_chassis != _locker_profile_chassis or not _locker_color.is_equal_approx(_locker_profile_color) or _locker_visor != _locker_profile_visor
			if dirty:
				_locker_feedback_label.text = "UNSAVED CHANGES — press APPLY TO PROFILE to save this unit."
				_locker_feedback_label.add_theme_color_override("font_color", COL_WARN)
			else:
				_locker_feedback_label.text = "This is your current unit. Press APPLY TO PROFILE to save changes."
				_locker_feedback_label.add_theme_color_override("font_color", COL_MUTED)


func _on_locker_chassis_pressed(chassis_id: String) -> void:
	var cid: String = chassis_id.strip_edges().to_lower()
	if cid == "" or not _locker_chassis_ids.has(cid):
		return
	_locker_chassis = cid
	_locker_feedback_text = ""
	_update_locker_preview()


func _style_swatch(btn: Button, color: Color, selected: bool) -> void:
	if btn == null:
		return
	var border: Color = Color(0.98, 0.90, 0.72, 0.96) if selected else Color(0.10, 0.11, 0.09, 0.92)
	var bw: int = 3 if selected else 1
	btn.add_theme_stylebox_override("normal", _sb(color.darkened(0.12), border, bw, 2, 0, 0))
	btn.add_theme_stylebox_override("hover", _sb(color, Color(0.98, 0.90, 0.72, 0.9), 2, 2, 0, 0))
	btn.add_theme_stylebox_override("pressed", _sb(color.darkened(0.22), COL_ACCENT, 2, 2, 0, 0))
	btn.add_theme_stylebox_override("focus", _sb(color.darkened(0.12), border, bw, 2, 0, 0))


func _on_locker_preset_pressed(index: int) -> void:
	if index < 0 or index >= LOCKER_PRESETS.size():
		return
	var preset: Dictionary = LOCKER_PRESETS[index]
	_locker_color = preset["color"]
	_locker_feedback_text = ""
	_update_locker_preview()


func _on_locker_color_changed(color: Color) -> void:
	if _locker_syncing:
		return
	_locker_color = color
	_locker_feedback_text = ""
	_update_locker_preview()


func _on_locker_visor_selected(index: int) -> void:
	var styles: Array[String] = _visor_styles()
	if index < 0 or index >= styles.size():
		return
	_locker_visor = styles[index]
	_locker_feedback_text = ""
	_update_locker_preview()


func _on_locker_apply_pressed() -> void:
	var styles: Array[String] = _visor_styles()
	if not styles.has(_locker_visor):
		_locker_visor = styles[0]
	var valid_chassis: Array[String] = []
	for d in _chassis_styles():
		valid_chassis.append(str((d as Dictionary).get("id", "")))
	if not valid_chassis.has(_locker_chassis):
		_locker_chassis = "recon" if valid_chassis.has("recon") or valid_chassis.is_empty() else valid_chassis[0]
	var patch: Dictionary = {"chassis": _locker_chassis, "suit_color": _locker_color, "visor": _locker_visor}
	_last_applied_patch = patch.duplicate(true)
	var sent: bool = false
	if NetworkManager != null and NetworkManager.has_method("update_profile"):
		NetworkManager.update_profile(patch)
		sent = true
	UIArt.play_ui_sfx(self, "ui_confirm" if sent else "ui_error")
	var prof: Dictionary = _read_profile()
	_locker_profile_color = _color_from_profile(prof)
	_locker_profile_visor = _visor_from_profile(prof)
	# Keep the applied chassis if the profile backend does not persist/return "chassis" yet.
	if prof.has("chassis"):
		_locker_profile_chassis = _chassis_from_profile(prof)
	else:
		_locker_profile_chassis = _locker_chassis
	_locker_color = _locker_profile_color
	_locker_visor = _locker_profile_visor
	_locker_chassis = _locker_profile_chassis
	_locker_feedback_text = "Applied — %s chassis, face %s, paint #%s. The lobby sees the new shell, and so will anything copying you." % [_chassis_display_name(_locker_chassis), _locker_visor.to_upper(), _locker_color.to_html(false).to_upper()]
	_locker_feedback_color = COL_OK
	_update_locker_current_label()
	_update_locker_preview()


func _on_profile_updated(profile: Dictionary) -> void:
	if not _open:
		return
	if _current_type == "meta_progression":
		_rebuild_meta_rows()
	elif _current_type == "locker":
		_locker_profile_color = _color_from_profile(profile)
		_locker_profile_visor = _visor_from_profile(profile)
		if profile.has("chassis"):
			_locker_profile_chassis = _chassis_from_profile(profile)
			_locker_chassis = _locker_profile_chassis
			_locker_feedback_text = ""
		_update_locker_current_label()
		_update_locker_preview()


# ===========================================================================
# Terminal: META-PROGRESSION (Core Data archive)
# ===========================================================================

func _build_meta_progression() -> void:
	_meta_feedback_text = ""
	_meta_feedback_color = COL_MUTED
	_meta_affordable_prev.clear()
	_content.add_child(_label("Core Data is earned at every Airlock (+20 + 10 × floor). Spend it here on permanent field upgrades for every future recon deployment. Purchases are bound to this unit's local profile.", 13, COL_MUTED, true))

	var bal_panel := _panel(Color(0.055, 0.067, 0.055, 0.94), Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.72), 16, 10)
	_content.add_child(bal_panel)
	var bal_row := HBoxContainer.new()
	bal_row.add_theme_constant_override("separation", 10)
	bal_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bal_panel.add_child(bal_row)
	bal_row.add_child(UIArt.icon_rect("core", 22.0, COL_GOLD))
	var bal_cap := _label("CORE DATA", 12, COL_MUTED, false, "mono")
	bal_cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bal_row.add_child(bal_cap)
	_meta_balance_label = _label("0", 30, COL_GOLD, false, "mono")
	_meta_balance_label.name = "MetaBalanceLabel"
	bal_row.add_child(_meta_balance_label)
	var bspacer := Control.new()
	bspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bspacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bal_row.add_child(bspacer)
	var bal_note := _label("PERMANENT  ·  ALL FUTURE RUNS  ·  STORED IN PROFILE", 10, COL_DIM, false, "mono")
	bal_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bal_row.add_child(bal_note)

	_meta_rows_box = VBoxContainer.new()
	_meta_rows_box.name = "MetaRows"
	_meta_rows_box.add_theme_constant_override("separation", 8)
	_meta_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_meta_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_meta_rows_box)

	_meta_feedback_label = _label("", 13, COL_MUTED, true)
	_meta_feedback_label.name = "MetaFeedbackLabel"
	_content.add_child(_meta_feedback_label)
	_content.add_child(_label("Meta perks stack on top of vending upgrades and are applied the next time you spawn in the Hub. Research, Scrap and vending upgrades reset when a run ends; Core Data and these perks stay with your profile.", 11, COL_DIM, true))

	_rebuild_meta_rows()


func _rebuild_meta_rows() -> void:
	if _meta_rows_box == null or not is_instance_valid(_meta_rows_box):
		return
	for ch in _meta_rows_box.get_children():
		_meta_rows_box.remove_child(ch)
		ch.queue_free()
	var core: int = _core_data()
	var levels: Dictionary = _meta_levels()
	var defs: Array[Dictionary] = _meta_defs()
	if _meta_balance_label != null:
		_meta_balance_label.text = str(core)
		_meta_balance_label.add_theme_color_override("font_color", COL_GOLD if core > 0 else COL_MUTED)
	# Affordability transitions: a row that flips unaffordable -> affordable since the last
	# rebuild (profile_updated after an Airlock award, etc.) is highlighted as newly affordable.
	var aff_now: Dictionary = {}
	var newly: Dictionary = {}
	for def in defs:
		var did: String = str(def.get("id", ""))
		var dmax: int = maxi(1, int(def.get("max_level", 3)))
		var dlvl: int = clampi(int(levels.get(did, 0)), 0, dmax)
		var dcosts: Array = []
		if typeof(def.get("costs", [])) == TYPE_ARRAY:
			dcosts = def.get("costs", []) as Array
		var dcost: int = int(dcosts[dlvl]) if (dlvl < dmax and dlvl < dcosts.size()) else 0
		var aff: bool = dlvl < dmax and core >= dcost
		aff_now[did] = aff
		newly[did] = aff and _meta_affordable_prev.has(did) and not bool(_meta_affordable_prev.get(did, false))
	_meta_affordable_prev = aff_now
	if defs.is_empty():
		_meta_rows_box.add_child(_label("No meta upgrades are available right now.", 13, COL_WARN))
	else:
		for def in defs:
			_meta_rows_box.add_child(_make_meta_row(def, core, levels, bool(newly.get(str(def.get("id", "")), false))))
	if _meta_feedback_label != null:
		if _meta_feedback_text != "":
			_meta_feedback_label.text = _meta_feedback_text
			_meta_feedback_label.add_theme_color_override("font_color", _meta_feedback_color)
		else:
			_meta_feedback_label.text = "Select BUY to spend Core Data. Purchases apply immediately and cannot be refunded."
			_meta_feedback_label.add_theme_color_override("font_color", COL_MUTED)


func _make_meta_row(def: Dictionary, core: int, levels: Dictionary, newly_affordable: bool = false) -> Control:
	var id: String = str(def.get("id", ""))
	var name_s: String = str(def.get("name", id.capitalize()))
	var desc: String = str(def.get("desc", ""))
	var max_level: int = maxi(1, int(def.get("max_level", 3)))
	var level: int = clampi(int(levels.get(id, 0)), 0, max_level)
	var costs: Array = []
	if typeof(def.get("costs", [])) == TYPE_ARRAY:
		costs = def.get("costs", []) as Array
	var maxed: bool = level >= max_level
	var cost: int = 0
	if not maxed and level < costs.size():
		cost = int(costs[level])
	var per_level: float = float(def.get("per_level", 0.0))
	var accent: Color = META_ACCENTS.get(id, COL_ACCENT)

	var card := _panel(COL_CARD, Color(accent.r, accent.g, accent.b, 0.45), 14, 10)
	card.name = "MetaRow_" + id
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(h)
	var stripe := ColorRect.new()
	stripe.color = accent
	stripe.custom_minimum_size = Vector2(4, 0)
	stripe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(stripe)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 3)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(left)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(top)
	top.add_child(_label(name_s.to_upper(), 16, Color(0.93, 0.91, 0.83, 1.0), false, "display_bold"))
	var pips := HBoxContainer.new()
	pips.add_theme_constant_override("separation", 3)
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(max_level):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(18, 6)
		pip.color = accent if i < level else Color(0.18, 0.19, 0.16, 0.95)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(pip)
	top.add_child(pips)
	var lvl_label := _label("LEVEL %d / %d" % [level, max_level], 11, COL_MUTED, false, "mono")
	lvl_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(lvl_label)
	left.add_child(_label(desc, 13, COL_MUTED, true))
	if per_level > 0.0:
		left.add_child(_label(_meta_effect_text(id, per_level, level, level + 1 if not maxed else level), 12, Color(0.78, 0.76, 0.68, 1.0), true, "mono"))

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(176, 0)
	right.add_theme_constant_override("separation", 4)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(right)
	var cost_label := _label("", 12, COL_MUTED, false, "mono")
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(cost_label)
	# Explicit enough / insufficient / newly-affordable state read-out under the cost.
	var state_label := _label("", 10, COL_MUTED, false, "mono")
	state_label.name = "MetaState_" + id
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(state_label)
	var affordable: bool = (not maxed) and core >= cost
	var btn := _make_button("", "primary" if affordable else "secondary", 13)
	btn.name = "MetaBuy_" + id
	btn.custom_minimum_size = Vector2(176, 38)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if maxed:
		cost_label.text = "MAXED"
		cost_label.add_theme_color_override("font_color", COL_GOLD)
		state_label.text = "MAXED  ·  ALL BONUSES ACTIVE"
		state_label.add_theme_color_override("font_color", COL_GOLD)
		btn.text = "MAXED"
		btn.disabled = true
		btn.tooltip_text = "%s is already at maximum level." % name_s
	else:
		cost_label.text = "%d Core Data" % cost
		cost_label.add_theme_color_override("font_color", COL_GOLD if affordable else Color(0.86, 0.58, 0.46, 1.0))
		if affordable:
			state_label.text = "NEWLY AFFORDABLE  ·  READY TO BUY" if newly_affordable else "ENOUGH CORE DATA  ·  READY TO BUY"
			state_label.add_theme_color_override("font_color", COL_OK if newly_affordable else COL_GOLD)
		else:
			state_label.text = "NEED %d MORE CORE DATA" % maxi(0, cost - core)
			state_label.add_theme_color_override("font_color", Color(0.86, 0.58, 0.46, 1.0))
		btn.text = "BUY  ·  %d" % cost
		UIArt.style_icon_button(btn, "core", btn.text, "primary" if affordable else "default")
		UIArt.set_button_font_size(btn, 13)
		btn.tooltip_text = "Spend %d Core Data to raise %s to level %d." % [cost, name_s, level + 1]
		btn.pressed.connect(_on_meta_buy_pressed.bind(id))
	# Outcome cue (confirm / error) is played by the handler, so no generic click cue.
	UIArt.set_button_sfx(btn, "none")
	right.add_child(btn)
	return card


func _meta_effect_text(id: String, per_level: float, cur: int, nxt: int) -> String:
	# `per_level` is a fraction for battery (0.15 = +15% per level) and flat points otherwise.
	var cur_txt: String = ""
	var nxt_txt: String = ""
	if id == "battery":
		cur_txt = "+%d%% lamp battery capacity" % int(roundf(per_level * 100.0 * float(cur)))
		nxt_txt = "+%d%% lamp battery capacity" % int(roundf(per_level * 100.0 * float(nxt)))
		if nxt > cur:
			return "NOW  %s   →   NEXT LEVEL  %s" % [cur_txt, nxt_txt]
		return "CURRENT  %s" % cur_txt
	var cur_v: int = int(roundf(per_level * float(cur)))
	var nxt_v: int = int(roundf(per_level * float(nxt)))
	if id == "stamina":
		cur_txt = "+%d max stamina" % cur_v
		nxt_txt = "+%d max stamina" % nxt_v
	else:
		cur_txt = "+%d max health" % cur_v
		nxt_txt = "+%d max health" % nxt_v
	if nxt > cur:
		return "NOW  %s   →   NEXT LEVEL  %s" % [cur_txt, nxt_txt]
	return "CURRENT  %s" % cur_txt


func _on_meta_buy_pressed(id: String) -> void:
	var defs: Array[Dictionary] = _meta_defs()
	var def: Dictionary = {}
	for d in defs:
		if str(d.get("id", "")) == id:
			def = d
			break
	if def.is_empty():
		_meta_feedback_text = "That upgrade is no longer available."
		_meta_feedback_color = COL_WARN
		_rebuild_meta_rows()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	var name_s: String = str(def.get("name", id.capitalize()))
	var max_level: int = int(def.get("max_level", 3))
	var level: int = int(_meta_levels().get(id, 0))
	var costs: Array = []
	if typeof(def.get("costs", [])) == TYPE_ARRAY:
		costs = def.get("costs", []) as Array
	if level >= max_level:
		_meta_feedback_text = "%s is already at maximum level (%d / %d)." % [name_s, level, max_level]
		_meta_feedback_color = COL_WARN
		_rebuild_meta_rows()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	var cost: int = int(costs[level]) if level < costs.size() else 0
	var core: int = _core_data()
	if core < cost:
		_meta_feedback_text = "Not enough Core Data — %s level %d costs %d; you have %d. Earn more at the next Airlock." % [name_s, level + 1, cost, core]
		_meta_feedback_color = COL_WARN
		_rebuild_meta_rows()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	var ok: bool = false
	if NetworkManager != null and NetworkManager.has_method("purchase_meta_upgrade"):
		var rv: Variant = NetworkManager.call("purchase_meta_upgrade", id)
		ok = typeof(rv) == TYPE_BOOL and bool(rv)
	if ok:
		_meta_feedback_text = "%s upgraded to level %d / %d. The bonus applies from your next spawn." % [name_s, level + 1, max_level]
		_meta_feedback_color = COL_OK
	else:
		_meta_feedback_text = "Purchase failed — Core Data or profile state changed. Try again."
		_meta_feedback_color = COL_WARN
	UIArt.play_ui_sfx(self, "ui_confirm" if ok else "ui_error")
	_rebuild_meta_rows()


# ===========================================================================
# Terminal: FIELD MANUAL
# ===========================================================================

func _build_field_manual() -> void:
	var holder := Control.new()
	holder.name = "ManualHolder"
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.custom_minimum_size = Vector2(980, 540)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(holder)
	var panel: FieldManualPanel = FieldManualPanel.new()
	panel.name = "FieldManualPanel"
	panel.set_compact(true)
	holder.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field_manual_panel = panel
	if panel.has_method("refresh"):
		panel.call("refresh")
	_header_action_button.visible = true
	UIArt.style_icon_button(_header_action_button, "eye", "RESCAN", "default")
	UIArt.set_button_font_size(_header_action_button, 12)
	_update_manual_header_note()


# ===========================================================================
# Terminal: DESCENT ELEVATOR
# ===========================================================================

func _build_descent_elevator() -> void:
	_slot_buttons.clear()
	_slot_infos = []
	_selected_slot = clampi(int(GameSession.active_slot), 1, 3)
	if not NetworkManager.is_host():
		_build_elevator_host_only()
		return
	_content.add_child(_label("Pick a save slot, then deploy a fresh recon unit on Floor 1 or resume a run paused at an Airlock. The active slot autosaves at every Airlock — one slot per run.", 13, COL_MUTED, true))

	var slot_row := _row(10)
	_content.add_child(slot_row)
	slot_row.add_child(_row_label("SAVE SLOT", 92.0))
	_slot_infos = _read_slot_infos()
	for slot in [1, 2, 3]:
		var b := Button.new()
		b.name = "SlotButton%d" % slot
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIArt.apply_font(b, "display_semibold", 13)
		b.tooltip_text = "Select save slot %d." % slot
		b.pressed.connect(_on_elevator_slot_pressed.bind(slot))
		slot_row.add_child(b)
		UIArt.attach_button_sfx(b)
		_slot_buttons.append(b)

	var detail_panel := _panel(COL_SUBPANEL, COL_CARD_BORDER, 16, 12)
	detail_panel.custom_minimum_size = Vector2(0, 176)
	_content.add_child(detail_panel)
	_elevator_detail_box = VBoxContainer.new()
	_elevator_detail_box.name = "ElevatorDetailBox"
	_elevator_detail_box.add_theme_constant_override("separation", 5)
	_elevator_detail_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_panel.add_child(_elevator_detail_box)

	var act_row := _row(10)
	_content.add_child(act_row)
	_start_button = _make_button("START NEW DESCENT", "primary", 14)
	_start_button.name = "StartDescentButton"
	_start_button.custom_minimum_size = Vector2(284, 42)
	UIArt.style_icon_button(_start_button, "elevator", "START NEW DESCENT", "primary")
	UIArt.set_button_font_size(_start_button, 14)
	_start_button.pressed.connect(_on_elevator_start_pressed)
	UIArt.set_button_sfx(_start_button, "none")
	act_row.add_child(_start_button)
	_load_button = _make_button("LOAD SAVED RUN", "secondary", 14)
	_load_button.name = "LoadSavedButton"
	_load_button.custom_minimum_size = Vector2(284, 42)
	UIArt.style_icon_button(_load_button, "terminal", "LOAD SAVED RUN", "default")
	UIArt.set_button_font_size(_load_button, 14)
	_load_button.pressed.connect(_on_elevator_load_pressed)
	UIArt.set_button_sfx(_load_button, "none")
	act_row.add_child(_load_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	act_row.add_child(spacer)

	_elevator_feedback_label = _label("", 13, COL_MUTED, true)
	_elevator_feedback_label.name = "ElevatorFeedbackLabel"
	_content.add_child(_elevator_feedback_label)
	_content.add_child(_label("Saves occur automatically at every Airlock. Starting a new descent in a used slot keeps the old save until the new run reaches its first Airlock autosave. Loading resumes at an Airlock with the squad, Research, Scrap, upgrades and inventories intact.", 11, COL_DIM, true))

	_elevator_feedback_text = ""
	_elevator_feedback_color = COL_MUTED
	_refresh_elevator_ui()


func _build_elevator_host_only() -> void:
	var lock_panel := _panel(Color(0.129, 0.102, 0.051, 0.94), Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.70), 18, 16)
	_content.add_child(lock_panel)
	var lb := VBoxContainer.new()
	lb.add_theme_constant_override("separation", 8)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock_panel.add_child(lb)
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 10)
	lrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_child(lrow)
	lrow.add_child(UIArt.icon_rect("warning", 24.0, COL_WARN))
	lrow.add_child(_label("HOST ONLY", 22, COL_WARN, false, "display_bold"))
	lb.add_child(_label("Only the Host can start or load a descent.", 15, COL_TEXT, true))
	lb.add_child(_label("The elevator answers to the host's key. Stay close — when the doors open, every survivor rides down together. While you wait, use the other terminals to calibrate your microphone, repaint your chassis, spend Core Data and study the Field Manual.", 13, COL_MUTED, true))


func _read_slot_infos() -> Array:
	if SaveManager == null or not SaveManager.has_method("list_saves"):
		return []
	var raw: Variant = SaveManager.call("list_saves")
	if typeof(raw) == TYPE_ARRAY:
		return raw as Array
	return []


func _slot_info(infos: Array, slot: int) -> Dictionary:
	for item in infos:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item as Dictionary
		if int(d.get("slot", -1)) == slot:
			return d
	return {"slot": slot, "exists": false, "floor_depth": 0, "seed": 0, "saved_at": "", "players": 0, "research": 0, "scrap": 0}


func _slot_has_valid_save(info: Dictionary) -> bool:
	if info.is_empty() or info.has("error"):
		return false
	if not bool(info.get("exists", false)):
		return false
	return int(info.get("seed", 0)) != 0 and int(info.get("floor_depth", 0)) >= 1


func _slot_state_text(info: Dictionary) -> String:
	if _slot_has_valid_save(info):
		return "FLOOR %d SAVE" % int(info.get("floor_depth", 1))
	if info.has("error"):
		return "DAMAGED FILE"
	if bool(info.get("exists", false)) or bool(info.get("incomplete", false)):
		return "INCOMPLETE SAVE"
	return "EMPTY"


func _format_saved_at(raw: String) -> String:
	var s: String = raw.strip_edges().replace("T", " ")
	if s == "":
		return "unknown"
	if s.length() >= 16:
		return s.substr(0, 16) + " UTC"
	return s + " UTC"


func _style_slot_button(b: Button, selected: bool, has_save: bool) -> void:
	if b == null:
		return
	# Bunker slot plate: selected = amber lamp plate, saved = moss-keyed border, empty = steel.
	var bg: Color = Color(0.200, 0.153, 0.071, 0.94) if selected else Color(0.066, 0.078, 0.066, 0.94)
	var border: Color = COL_ACCENT if selected else (Color(COL_OK.r, COL_OK.g, COL_OK.b, 0.78) if has_save else Color(0.290, 0.306, 0.267, 0.90))
	b.add_theme_stylebox_override("normal", _sb(bg, border, 2 if selected else 1, 2, 10, 6, selected))
	b.add_theme_stylebox_override("hover", _sb(bg.lightened(0.08), COL_ACCENT, 1, 2, 10, 6, selected))
	b.add_theme_stylebox_override("pressed", _sb(bg.darkened(0.10), COL_ACCENT, 1, 2, 10, 6, false))
	b.add_theme_stylebox_override("focus", _sb(bg, border, 1, 2, 10, 6, false))
	b.add_theme_stylebox_override("disabled", _sb(Color(0.055, 0.063, 0.055, 0.70), Color(0.196, 0.208, 0.176, 0.60), 1, 2, 10, 6, false))
	b.add_theme_color_override("font_color", Color(0.98, 0.93, 0.80, 1.0) if selected else COL_TEXT)
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.88, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(0.98, 0.93, 0.80, 1.0))
	b.add_theme_color_override("font_focus_color", COL_TEXT)
	b.add_theme_color_override("font_disabled_color", Color(0.478, 0.467, 0.420, 0.85))


func _add_detail_cell(grid: GridContainer, caption: String, value: String, value_color: Color = COL_TEXT) -> void:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 0)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(cell)
	cell.add_child(_label(caption, 10, COL_DIM, false, "mono"))
	cell.add_child(_label(value, 14, value_color, false, "mono"))


func _refresh_elevator_ui() -> void:
	if not _open or _current_type != "descent_elevator":
		return
	if _slot_buttons.is_empty():
		return
	for i in range(_slot_buttons.size()):
		var slot: int = i + 1
		var info_i: Dictionary = _slot_info(_slot_infos, slot)
		var b: Button = _slot_buttons[i]
		b.text = "SLOT %d  ·  %s" % [slot, _slot_state_text(info_i)]
		b.disabled = _busy
		_style_slot_button(b, slot == _selected_slot, _slot_has_valid_save(info_i))

	var sel: Dictionary = _slot_info(_slot_infos, _selected_slot)
	var valid: bool = _slot_has_valid_save(sel)
	if _elevator_detail_box != null and is_instance_valid(_elevator_detail_box):
		for ch in _elevator_detail_box.get_children():
			_elevator_detail_box.remove_child(ch)
			ch.queue_free()
		if valid:
			var head := HBoxContainer.new()
			head.add_theme_constant_override("separation", 12)
			head.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_elevator_detail_box.add_child(head)
			head.add_child(_label("SAVED RUN — FLOOR %d" % int(sel.get("floor_depth", 1)), 18, COL_ACCENT, false, "display_bold"))
			var badge := _panel(Color(0.173, 0.200, 0.125, 0.92), Color(COL_OK.r, COL_OK.g, COL_OK.b, 0.85), 8, 2)
			badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			badge.add_child(_label("AIRLOCK SAVEPOINT", 10, COL_OK, false, "mono"))
			head.add_child(badge)
			var grid := GridContainer.new()
			grid.columns = 4
			grid.add_theme_constant_override("h_separation", 20)
			grid.add_theme_constant_override("v_separation", 6)
			grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_elevator_detail_box.add_child(grid)
			_add_detail_cell(grid, "SEED", str(int(sel.get("seed", 0))))
			_add_detail_cell(grid, "SURVIVORS", str(int(sel.get("players", 0))))
			_add_detail_cell(grid, "RESEARCH", str(int(sel.get("research", 0))), COL_ACCENT)
			_add_detail_cell(grid, "SCRAP", str(int(sel.get("scrap", 0))), COL_GOLD)
			_add_detail_cell(grid, "SAVED AT", _format_saved_at(str(sel.get("saved_at", ""))))
			_add_detail_cell(grid, "ACTIVE SLOT", str(_selected_slot))
			_elevator_detail_box.add_child(_label("Resume from the Airlock with inventories, health, Research, Scrap and upgrades intact. The vending terminal is waiting on the other side.", 12, COL_MUTED, true))
		elif sel.has("error"):
			_elevator_detail_box.add_child(_label("DAMAGED SAVE FILE — SLOT %d" % _selected_slot, 18, COL_WARN, false, "display_bold"))
			_elevator_detail_box.add_child(_label("This slot holds a file that is not a valid run (corrupt or unreadable). You cannot load it, but you can start a new descent here — the next Airlock autosave overwrites it.", 13, COL_MUTED, true))
			_elevator_detail_box.add_child(_label("If you were hoping to resume an old run, stop here and inspect user://saves/run_slot_%d.json before starting a new descent." % _selected_slot, 11, COL_DIM, true, "mono"))
		elif bool(sel.get("exists", false)):
			_elevator_detail_box.add_child(_label("INCOMPLETE SAVE — SLOT %d" % _selected_slot, 18, COL_WARN, false, "display_bold"))
			_elevator_detail_box.add_child(_label("The file in this slot is missing a valid seed or floor depth, so it cannot be resumed. Starting a new descent here replaces it at your next Airlock autosave.", 13, COL_MUTED, true))
		else:
			_elevator_detail_box.add_child(_label("EMPTY SLOT — SLOT %d" % _selected_slot, 18, Color(0.80, 0.78, 0.70, 1.0), false, "display_bold"))
			_elevator_detail_box.add_child(_label("No save on record for slot %d. Start a new descent here and your first autosave is written when the squad reaches an Airlock." % _selected_slot, 13, COL_MUTED, true))
			_elevator_detail_box.add_child(_label("Empty slots are safe to use. A slot that already holds a save is overwritten only when a new run reaches its first Airlock.", 11, COL_DIM, true))

	if _start_button != null:
		_start_button.text = "START NEW DESCENT  ·  SLOT %d" % _selected_slot
		_start_button.disabled = _busy
		_start_button.tooltip_text = "Begin a new run on Floor 1 using save slot %d." % _selected_slot
	if _load_button != null:
		_load_button.text = "LOAD SAVED RUN  ·  SLOT %d" % _selected_slot
		_load_button.disabled = _busy or not valid
		if valid:
			_load_button.tooltip_text = "Resume the Floor %d Airlock save in slot %d." % [int(sel.get("floor_depth", 1)), _selected_slot]
		else:
			_load_button.tooltip_text = "Slot %d has no valid saved run to load." % _selected_slot
	if _elevator_feedback_label != null:
		if _elevator_feedback_text != "":
			_elevator_feedback_label.text = _elevator_feedback_text
			_elevator_feedback_label.add_theme_color_override("font_color", _elevator_feedback_color)
		else:
			var state_txt: String = "ready to load or overwrite" if valid else "no valid save — ready for a fresh start"
			_elevator_feedback_label.text = "Slot %d selected — %s." % [_selected_slot, state_txt]
			_elevator_feedback_label.add_theme_color_override("font_color", COL_MUTED)


func _on_elevator_slot_pressed(slot: int) -> void:
	if _busy:
		return
	_selected_slot = clampi(slot, 1, 3)
	GameSession.active_slot = _selected_slot
	_elevator_feedback_text = ""
	_elevator_feedback_color = COL_MUTED
	_refresh_elevator_ui()


func _on_elevator_start_pressed() -> void:
	if _busy or not _open or _current_type != "descent_elevator":
		return
	if not NetworkManager.is_host():
		_elevator_feedback_text = "Only the Host can start or load a descent."
		_elevator_feedback_color = COL_WARN
		_refresh_elevator_ui()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	# Descending swaps the scene immediately (HubUI can leave the tree inside the call):
	# capture the persistent root first so the confirm cue survives the scene change.
	var audio_root: Node = get_tree().root
	var slot: int = clampi(_selected_slot, 1, 3)
	_busy = true
	GameSession.active_slot = slot
	_elevator_feedback_text = "Sealing elevator — opening the descent to Floor 1 on slot %d…" % slot
	_elevator_feedback_color = COL_ACCENT
	_refresh_elevator_ui()
	var ok: bool = false
	if GameSession.has_method("host_start_descent"):
		var rv: Variant = GameSession.host_start_descent()
		ok = typeof(rv) == TYPE_BOOL and bool(rv)
	if not ok and is_inside_tree():
		_busy = false
		_elevator_feedback_text = "Could not start the descent from slot %d. Make sure you are in the Surface Hub, then try again." % slot
		_elevator_feedback_color = COL_DANGER
		_slot_infos = _read_slot_infos()
		_refresh_elevator_ui()
		UIArt.play_ui_sfx(self, "ui_error")
	else:
		UIArt.play_ui_sfx(audio_root, "ui_confirm")


func _on_elevator_load_pressed() -> void:
	if _busy or not _open or _current_type != "descent_elevator":
		return
	if not NetworkManager.is_host():
		_elevator_feedback_text = "Only the Host can start or load a descent."
		_elevator_feedback_color = COL_WARN
		_refresh_elevator_ui()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	var slot: int = clampi(_selected_slot, 1, 3)
	_slot_infos = _read_slot_infos()
	var info: Dictionary = _slot_info(_slot_infos, slot)
	if not _slot_has_valid_save(info):
		_elevator_feedback_text = "Slot %d has no valid saved run to load." % slot
		_elevator_feedback_color = COL_WARN
		_refresh_elevator_ui()
		UIArt.play_ui_sfx(self, "ui_error")
		return
	# Loading swaps the scene immediately: play the confirm on the persistent root.
	var audio_root: Node = get_tree().root
	_busy = true
	GameSession.active_slot = slot
	_elevator_feedback_text = "Resuming slot %d from the Airlock…" % slot
	_elevator_feedback_color = COL_ACCENT
	_refresh_elevator_ui()
	var ok: bool = false
	if GameSession.has_method("host_load_saved_run"):
		var rv: Variant = GameSession.host_load_saved_run(slot)
		ok = typeof(rv) == TYPE_BOOL and bool(rv)
	if not ok and is_inside_tree():
		_busy = false
		_elevator_feedback_text = "Could not load slot %d — the save may be unreadable. Slot list refreshed." % slot
		_elevator_feedback_color = COL_DANGER
		_slot_infos = _read_slot_infos()
		_refresh_elevator_ui()
		UIArt.play_ui_sfx(self, "ui_error")
	else:
		UIArt.play_ui_sfx(audio_root, "ui_confirm")


# ===========================================================================
# Info modal (non-host host-settings)
# ===========================================================================

func _build_host_settings_info() -> void:
	var panel := _panel(Color(0.129, 0.102, 0.051, 0.94), Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.70), 18, 16)
	_content.add_child(panel)
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", 8)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(b)
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 10)
	lrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(lrow)
	lrow.add_child(UIArt.icon_rect("warning", 24.0, COL_WARN))
	lrow.add_child(_label("HOST ONLY", 22, COL_WARN, false, "display_bold"))
	b.add_child(_label("Host only — API keys never leave the host machine.", 15, COL_TEXT, true))
	b.add_child(_label("The host configures the AI Director, Cloudflare Whisper transcription and the TTS voice-clone provider on their own machine. Clients never receive keys and need none to play. If you are the host, interact with this terminal from your own session to open the settings.", 13, COL_MUTED, true))


# ===========================================================================
# Data helpers (guarded autoload access)
# ===========================================================================

func _read_profile() -> Dictionary:
	if NetworkManager == null:
		return {}
	if NetworkManager.has_method("get_profile"):
		var v: Variant = NetworkManager.call("get_profile")
		if typeof(v) == TYPE_DICTIONARY:
			return v as Dictionary
	var p: Variant = NetworkManager.get("profile")
	if typeof(p) == TYPE_DICTIONARY:
		return (p as Dictionary).duplicate(true)
	return {}


func _color_from_profile(prof: Dictionary) -> Color:
	var v: Variant = prof.get("suit_color", null)
	if typeof(v) == TYPE_COLOR:
		return v as Color
	if typeof(v) == TYPE_STRING:
		return Color.from_string(str(v), Color(0.30, 0.62, 0.85, 1.0))
	return Color(0.30, 0.62, 0.85, 1.0)


func _visor_from_profile(prof: Dictionary) -> String:
	var s: String = str(prof.get("visor", "standard")).strip_edges().to_lower()
	if s == "":
		s = "standard"
	return s


func _core_data() -> int:
	if NetworkManager == null:
		return 0
	if NetworkManager.has_method("get_core_data"):
		var v: Variant = NetworkManager.call("get_core_data")
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return int(v)
	var p: Variant = NetworkManager.get("profile")
	if typeof(p) == TYPE_DICTIONARY:
		return int((p as Dictionary).get("core_data", 0))
	return 0


func _meta_levels() -> Dictionary:
	if NetworkManager == null or not NetworkManager.has_method("get_meta_upgrades"):
		return {}
	var v: Variant = NetworkManager.call("get_meta_upgrades")
	if typeof(v) == TYPE_DICTIONARY:
		return v as Dictionary
	return {}


func _meta_defs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if NetworkManager == null or not NetworkManager.has_method("get_meta_upgrade_defs"):
		return out
	var v: Variant = NetworkManager.call("get_meta_upgrade_defs")
	if typeof(v) == TYPE_ARRAY:
		for item in (v as Array):
			if typeof(item) == TYPE_DICTIONARY:
				out.append(item as Dictionary)
	return out


# ===========================================================================
# Widget helpers
# ===========================================================================

func _row(separation: int = 10) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", separation)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


func _row_label(text: String, min_width: float) -> Label:
	var l := _label(text, 11, COL_MUTED, false, "mono")
	l.custom_minimum_size = Vector2(min_width, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


## Tinted / dynamic bunker plate (cards, banners, badges keep their per-element tint).
func _panel(bg: Color, border: Color, pad_x: int = 14, pad_y: int = 10, radius: int = 6) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", _sb(bg, border, 1, radius, pad_x, pad_y))
	return p


func _make_button(text: String, kind: String, font_size: int = 13) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 36)
	UIArt.set_button_font_size(b, font_size)
	_apply_button_kind(b, kind)
	return b


func _apply_button_kind(b: Button, kind: String) -> void:
	if b == null:
		return
	if not b.has_meta("uiart_font_size"):
		UIArt.set_button_font_size(b, 13)
	# kind: "primary" (amber lamp), "success" (moss), "danger" (rust), "ghost", "secondary" (steel).
	UIArt.style_button(b, kind)


func _style_option(opt: OptionButton) -> void:
	if opt == null:
		return
	# CRT mono drop-down field (ArtTheme variant colours).
	var bg: Color = UIArt.BG_INSET
	opt.add_theme_stylebox_override("normal", _sb(bg, Color(0.227, 0.239, 0.204, 0.95), 1, 2, 10, 6))
	opt.add_theme_stylebox_override("hover", _sb(bg, UIArt.AMBER_DIM, 1, 2, 10, 6))
	opt.add_theme_stylebox_override("pressed", _sb(bg, COL_ACCENT, 1, 2, 10, 6))
	opt.add_theme_stylebox_override("focus", _sb(bg, UIArt.AMBER_DIM, 1, 2, 10, 6))
	opt.add_theme_stylebox_override("disabled", _sb(Color(0.071, 0.075, 0.067, 0.7), Color(0.157, 0.165, 0.137, 0.7), 1, 2, 10, 6))
	opt.add_theme_color_override("font_color", COL_TEXT)
	opt.add_theme_color_override("font_hover_color", Color(0.94, 0.91, 0.84, 1.0))
	opt.add_theme_color_override("font_pressed_color", COL_ACCENT)
	opt.add_theme_color_override("font_focus_color", COL_TEXT)
	opt.add_theme_color_override("font_disabled_color", COL_DIM)
	opt.add_theme_font_override("font", UIArt.font("mono"))
	opt.add_theme_font_size_override("font_size", 13)
	UIArt.attach_button_sfx(opt)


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


func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: int = 12, pad_y: int = 8, heavy: bool = false) -> StyleBoxFlat:
	# Boxy stamped-steel plate via UIArt (2 px corners, optional heavy top/left bevel).
	return UIArt.box(bg, border, border_w, mini(radius, 3), pad_x, pad_y, heavy)


# ===========================================================================
# Suit preview drawing (pure _draw, no assets)
# ===========================================================================

class _SuitPreview extends Control:
	## Live recon-unit silhouette: chassis body (recon / bulwark / searcher), armor paint
	## job and optic/face style. Pure _draw, no assets.
	var suit_color: Color = Color(0.30, 0.62, 0.85, 1.0)
	var visor_style: String = "standard"
	var chassis: String = "recon"

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _beacon_col() -> Color:
		return Color(0.86, 0.48, 0.32, 0.95) if visor_style == "veteran" else Color(0.58, 0.74, 0.62, 0.95)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 16.0 or h < 16.0:
			return
		var cx: float = w * 0.5
		var paint: Color = suit_color
		var dark: Color = paint.darkened(0.45)
		var mid: Color = paint.darkened(0.22)
		var light: Color = paint.lightened(0.14)
		var steel: Color = Color(0.36, 0.37, 0.33, 1.0)
		var steel_dark: Color = Color(0.11, 0.12, 0.11, 1.0)
		var lamp_col: Color = Color(0.86, 0.66, 0.32, 0.95)
		# Subtle floor glow beneath the unit.
		draw_circle(Vector2(cx, h - 5.0), 80.0, Color(paint.r, paint.g, paint.b, 0.10))
		var head_c: Vector2 = Vector2(cx, h - 60.0)
		var head_r: float = 34.0
		var visor_w: float = 52.0
		var cid: String = chassis.strip_edges().to_lower()
		match cid:
			"bulwark":
				head_c = Vector2(cx, h - 56.0)
				head_r = 31.0
				visor_w = 46.0
				# Rear recorder pack + vent stacks behind the shoulders.
				draw_rect(Rect2(cx - 44.0, h - 82.0, 88.0, 38.0), paint.darkened(0.54))
				draw_rect(Rect2(cx - 44.0, h - 82.0, 88.0, 3.0), steel)
				draw_rect(Rect2(cx - 30.0, h - 77.0, 8.0, 11.0), steel_dark)
				draw_rect(Rect2(cx + 22.0, h - 77.0, 8.0, 11.0), steel_dark)
				# Wide torso slab.
				draw_rect(Rect2(cx - 74.0, h - 36.0, 148.0, 36.0), dark)
				draw_rect(Rect2(cx - 74.0, h - 36.0, 148.0, 4.0), light)
				# Slab shoulder pads with rivets.
				draw_rect(Rect2(cx - 98.0, h - 42.0, 30.0, 28.0), mid)
				draw_rect(Rect2(cx - 98.0, h - 42.0, 30.0, 3.0), light)
				draw_rect(Rect2(cx + 68.0, h - 42.0, 30.0, 28.0), mid)
				draw_rect(Rect2(cx + 68.0, h - 42.0, 30.0, 3.0), light)
				for rx in [cx - 91.0, cx - 75.0, cx + 75.0, cx + 91.0]:
					draw_circle(Vector2(float(rx), h - 16.0), 1.8, steel)
				# Chest plate + lamp.
				draw_rect(Rect2(cx - 26.0, h - 32.0, 52.0, 20.0), paint.darkened(0.34))
				draw_rect(Rect2(cx - 26.0, h - 32.0, 52.0, 2.0), light)
				draw_circle(Vector2(cx, h - 22.0), 4.2, lamp_col)
				draw_circle(Vector2(cx, h - 22.0), 8.5, Color(lamp_col.r, lamp_col.g, lamp_col.b, 0.18))
				# Helmet.
				draw_circle(head_c, head_r, paint.darkened(0.46))
				draw_circle(head_c, head_r - 3.0, mid)
				draw_circle(head_c + Vector2(0.0, -2.0), head_r - 9.0, light)
				# Short thick antenna stub.
				draw_line(head_c + Vector2(-head_r + 8.0, -head_r + 8.0), head_c + Vector2(-head_r + 2.0, -head_r - 8.0), steel_dark, 4.0, true)
				draw_circle(head_c + Vector2(-head_r + 1.0, -head_r - 10.0), 3.6, _beacon_col())
			"searcher":
				head_c = Vector2(cx, h - 74.0)
				head_r = 27.0
				visor_w = 40.0
				# Slim tall torso on a narrow spine.
				draw_rect(Rect2(cx - 38.0, h - 30.0, 76.0, 30.0), dark)
				draw_rect(Rect2(cx - 38.0, h - 30.0, 76.0, 3.0), light)
				draw_rect(Rect2(cx - 10.0, h - 54.0, 20.0, 26.0), paint.darkened(0.52))
				draw_rect(Rect2(cx - 10.0, h - 54.0, 20.0, 2.0), steel)
				# Slim shoulder joints + side recorder pack.
				draw_circle(Vector2(cx - 46.0, h - 22.0), 10.0, mid)
				draw_circle(Vector2(cx + 46.0, h - 22.0), 10.0, mid)
				draw_rect(Rect2(cx + 44.0, h - 36.0, 14.0, 21.0), steel_dark)
				draw_rect(Rect2(cx + 44.0, h - 36.0, 14.0, 2.0), steel)
				# Narrow chest plate + lamp + status LED.
				draw_rect(Rect2(cx - 18.0, h - 26.0, 36.0, 14.0), paint.darkened(0.34))
				draw_circle(Vector2(cx - 5.0, h - 19.0), 3.4, lamp_col)
				draw_circle(Vector2(cx + 7.0, h - 19.0), 2.0, Color(0.56, 0.74, 0.62, 0.95))
				# Taller neck ring + helmet.
				draw_rect(Rect2(cx - 12.0, h - 56.0, 24.0, 12.0), paint.darkened(0.5))
				draw_circle(head_c, head_r, paint.darkened(0.46))
				draw_circle(head_c, head_r - 2.5, mid)
				draw_circle(head_c + Vector2(0.0, -1.5), head_r - 8.0, light)
				# Long antenna mast + beacon + side sensor whisk.
				draw_line(head_c + Vector2(-15.0, -19.0), head_c + Vector2(-24.0, -40.0), steel_dark, 2.0, true)
				draw_circle(head_c + Vector2(-24.0, -42.0), 3.2, _beacon_col())
				draw_line(head_c + Vector2(16.0, -12.0), head_c + Vector2(29.0, -22.0), steel, 1.5, true)
				draw_circle(head_c + Vector2(30.0, -23.0), 2.0, Color(0.56, 0.74, 0.62, 0.9))
			_:
				# recon: balanced frame.
				draw_rect(Rect2(cx - 58.0, h - 30.0, 116.0, 30.0), dark)
				draw_rect(Rect2(cx - 58.0, h - 30.0, 116.0, 3.0), light)
				draw_circle(Vector2(cx - 60.0, h - 12.0), 15.0, mid)
				draw_circle(Vector2(cx + 60.0, h - 12.0), 15.0, mid)
				draw_circle(Vector2(cx - 60.0, h - 17.0), 13.0, paint.darkened(0.12))
				draw_circle(Vector2(cx + 60.0, h - 17.0), 13.0, paint.darkened(0.12))
				# Compact recorder pack on the back-left + chest plate/lamp.
				draw_rect(Rect2(cx - 72.0, h - 44.0, 18.0, 18.0), steel_dark)
				draw_rect(Rect2(cx - 72.0, h - 44.0, 18.0, 2.0), steel)
				draw_rect(Rect2(cx - 20.0, h - 27.0, 40.0, 16.0), paint.darkened(0.34))
				draw_circle(Vector2(cx, h - 19.0), 3.8, lamp_col)
				draw_circle(Vector2(cx, h - 19.0), 7.5, Color(lamp_col.r, lamp_col.g, lamp_col.b, 0.16))
				# Helmet.
				draw_circle(head_c, head_r, paint.darkened(0.44))
				draw_circle(head_c, head_r - 3.0, paint.darkened(0.14))
				draw_circle(head_c + Vector2(0.0, -3.0), head_r - 9.0, light)
				# Antenna + beacon.
				draw_line(head_c + Vector2(-24.0, -22.0), head_c + Vector2(-27.0, -36.0), paint.darkened(0.5), 2.0, true)
				draw_circle(head_c + Vector2(-27.0, -37.0), 3.2, _beacon_col())
		# Optic / face per style (old phosphor glow, muted), centered on the chosen head.
		var glow := Color(0.82, 0.89, 0.82, 0.94)
		var vy: float = head_c.y - 7.0
		var hw: float = visor_w * 0.5
		match visor_style:
			"split":
				draw_polygon(PackedVector2Array([
					Vector2(cx - hw, vy), Vector2(cx - 4.0, vy + 5.0),
					Vector2(cx - 4.0, vy + 15.0), Vector2(cx - hw + 2.0, vy + 13.0),
				]), PackedColorArray([glow, glow, glow, glow]))
				draw_polygon(PackedVector2Array([
					Vector2(cx + hw, vy), Vector2(cx + 4.0, vy + 5.0),
					Vector2(cx + 4.0, vy + 15.0), Vector2(cx + hw - 2.0, vy + 13.0),
				]), PackedColorArray([glow, glow, glow, glow]))
				draw_line(Vector2(cx, vy + 3.0), Vector2(cx, vy + 17.0), paint.darkened(0.5), 2.0, true)
			"halo":
				draw_arc(head_c, head_r - 7.0, 0.0, TAU, 48, Color(glow.r, glow.g, glow.b, 0.92), 4.0, true)
				draw_rect(Rect2(cx - hw * 0.65, vy + 2.0, hw * 1.3, 9.0), Color(glow.r, glow.g, glow.b, 0.85))
			"veteran":
				draw_rect(Rect2(cx - hw, vy, visor_w, 12.0), glow)
				draw_rect(Rect2(cx - hw, vy, visor_w, 3.0), Color(1.0, 1.0, 1.0, 0.5))
				var scar := Color(0.09, 0.10, 0.08, 0.90)
				draw_line(Vector2(cx - hw * 0.58, vy - 1.0), Vector2(cx - hw * 0.23, vy + 13.0), scar, 2.0, true)
				draw_line(Vector2(cx + 2.0, vy - 1.0), Vector2(cx + hw * 0.38, vy + 11.0), scar, 2.0, true)
				draw_line(Vector2(cx + hw * 0.58, vy - 0.5), Vector2(cx + hw * 0.77, vy + 7.0), scar, 2.0, true)
			_:
				draw_rect(Rect2(cx - hw, vy, visor_w, 12.0), glow)
				draw_rect(Rect2(cx - hw, vy, visor_w, 3.0), Color(1.0, 1.0, 1.0, 0.55))
