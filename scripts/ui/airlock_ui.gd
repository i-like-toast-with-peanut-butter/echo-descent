class_name AirlockUI
extends CanvasLayer
## AirlockUI — Airlock intermission terminal overlay (ROADMAP §5.13, Milestone 2).
## Instantiated by GameSession in the airlock scene (CanvasLayer 20). Listens to
## GameSession.terminal_requested:
##   vending · ready_check · host_override
## One modal at a time, exactly one GameSession UI block while open, Esc / scrim /
## Close all close it. Never pauses the SceneTree.

const TERMINAL_TYPES: Array[String] = ["vending", "ready_check", "host_override"]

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
const COL_SUBPANEL := Color(0.055, 0.063, 0.055, 0.94)
const COL_CARD_BORDER := Color(0.290, 0.306, 0.267, 0.80)

const TERMINAL_META := {
	"vending": {"kicker": "AIRLOCK TERMINAL  ·  SUPPLY FABRICATOR", "title": "VENDING TERMINAL", "width": 960.0, "note": "RUN-WIDE UPGRADES"},
	"ready_check": {"kicker": "AIRLOCK TERMINAL  ·  READY-CHECK", "title": "READY-CHECK", "width": 900.0, "note": "SEALED UNTIL ALL READY"},
	"host_override": {"kicker": "AIRLOCK TERMINAL  ·  HOST OVERRIDE", "title": "HOST OVERRIDE", "width": 840.0, "note": "HOST ONLY"},
}
## Header icon for each terminal type (ART_DIRECTION §11.4).
const TERMINAL_ICONS := {
	"vending": "vending",
	"ready_check": "ready",
	"host_override": "override",
}
## Tiny OSD channel tag shown in the modal header ("● CH 06  ·  PLAY").
const TERMINAL_OSD := {
	"vending": "CH 06",
	"ready_check": "CH 07",
	"host_override": "CH 08",
}
## Vending offer id -> SVG icon.
const OFFER_ICONS := {
	"med_gel": "health",
	"convert_scrap": "scrap",
	"suit_plating": "health",
	"flashlight_overcharge": "battery",
	"runner_serum": "stamina",
}

# --- Modal scaffolding ---
var _built: bool = false
var _open: bool = false
var _current_type: String = ""
var _pushed_block: bool = false
var _busy: bool = false

var _root: Control = null
var _modal_layer: Control = null
var _frame: PanelContainer = null
var _header_icon: TextureRect = null
var _kicker_label: Label = null
var _title_label: Label = null
var _header_note_label: Label = null
var _osd_label: Label = null
var _close_button: Button = null
var _content: VBoxContainer = null
var _crt_rect: ColorRect = null

# --- Vending widgets ---
var _vend_research_label: Label = null
var _vend_scrap_label: Label = null
var _vend_core_label: Label = null
var _vend_list_box: VBoxContainer = null
var _vend_feedback_label: Label = null

# --- Ready-check widgets ---
var _ready_banner: PanelContainer = null
var _ready_banner_label: Label = null
var _ready_banner_sub: Label = null
var _ready_toggle_button: Button = null
var _ready_rows_box: VBoxContainer = null

# --- Host override widgets ---
var _override_confirm_button: Button = null
var _override_cancel_button: Button = null
var _override_feedback_label: Label = null
var _override_info_label: Label = null

# --- Persistent state across modal rebuilds ---
# --- Modal CRT power-open/close transition (deterministic, no Tweens) ---
var _fx_kind: String = "idle"
var _fx_t: float = 0.0
var _fx_close_pending: bool = false

var _vend_feedback_text: String = ""
var _vend_feedback_color: Color = COL_MUTED
var _vend_pending_offer: String = ""
var _vend_refresh_queued: bool = false
var _ready_refresh_queued: bool = false
var _override_feedback_text: String = ""
var _override_feedback_color: Color = COL_MUTED


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_in_group("airlock_ui"):
		add_to_group("airlock_ui")
	_ensure_built()
	_connect_signals()
	set_process(false)


func _process(delta: float) -> void:
	if _fx_kind == "idle":
		set_process(false)
		return
	_step_modal_fx(delta)


func _exit_tree() -> void:
	_open = false
	_current_type = ""
	_fx_kind = "idle"
	_fx_t = 0.0
	_fx_close_pending = false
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
	_connect_if_needed(GameSession, "economy_changed", "_on_economy_changed")
	_connect_if_needed(GameSession, "run_upgrades_changed", "_on_run_upgrades_changed")
	_connect_if_needed(GameSession, "airlock_state_changed", "_on_airlock_state_changed")
	_connect_if_needed(NetworkManager, "roster_updated", "_on_roster_updated")
	_connect_if_needed(NetworkManager, "profile_updated", "_on_profile_updated")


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


func get_modal_frame() -> Control:
	return _frame


## Opens a terminal modal. Returns true when opened; unknown terminals post a
## notification and return false.
func open_terminal(terminal_type: String) -> bool:
	_ensure_built()
	var t: String = terminal_type.strip_edges().to_lower()
	if not TERMINAL_TYPES.has(t):
		GameSession.post_notification("Unknown terminal: %s" % terminal_type)
		return false
	if _open and _current_type == t:
		# Already open (double-click / repeated interact): keep the existing modal and block.
		return true
	if _open:
		# Switching terminals: silent close so only the new terminal's open chirp plays.
		close_modal(true)
	# Any in-flight close fade is cancelled (its close chirp already played).
	_fx_close_pending = false
	_fx_kind = "idle"
	_fx_t = 0.0
	UIArt.reset_modal_fx(_frame)
	_current_type = t
	_open = true
	_busy = false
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


func close_modal(silent: bool = false) -> void:
	if not _open:
		return
	# is_modal_open() / UI block release stay synchronous; only the CRT power-off visual
	# settles (~0.16 s) before the modal layer hides and its content is freed.
	_open = false
	_current_type = ""
	_busy = false
	_vend_pending_offer = ""
	_begin_modal_close_fx(not silent)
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
	_root.name = "AirlockUIRoot"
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
	_frame.custom_minimum_size = Vector2(940, 0)
	# CRT tube bezel: slightly rounder corners + faint scanline glass behind the content.
	UIArt.style_crt_screen(_frame, "dialog", 0.08, 5)
	center.add_child(_frame)

	var v := VBoxContainer.new()
	v.name = "ModalBox"
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(v)

	var header := HBoxContainer.new()
	header.name = "ModalHeader"
	header.add_theme_constant_override("separation", 12)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(header)
	_header_icon = UIArt.icon_rect("vending", 34.0, COL_ACCENT)
	_header_icon.name = "ModalIcon"
	_header_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_header_icon)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(titles)
	_kicker_label = _label("AIRLOCK TERMINAL", 11, COL_TEAL, false, "mono")
	_kicker_label.name = "ModalKicker"
	titles.add_child(_kicker_label)
	_title_label = _label("", 26, COL_ACCENT, false, "display_bold")
	_title_label.name = "ModalTitle"
	titles.add_child(_title_label)
	# Tiny old-TV OSD tag next to the header notes (e.g. "● CH 06  ·  PLAY").
	_osd_label = _label("● CH 00  ·  PLAY", 9, Color(0.50, 0.62, 0.55, 0.55), false, "mono")
	_osd_label.name = "ModalOsd"
	_osd_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_osd_label)
	_header_note_label = _label("", 11, COL_DIM, false, "mono")
	_header_note_label.name = "ModalHeaderNote"
	_header_note_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_header_note_label)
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


func _build_modal(t: String) -> void:
	_clear_content()
	_vend_pending_offer = ""
	_override_feedback_text = ""
	_override_feedback_color = COL_MUTED
	var meta: Dictionary = TERMINAL_META.get(t, TERMINAL_META["vending"])
	_kicker_label.text = str(meta.get("kicker", "AIRLOCK TERMINAL"))
	_title_label.text = str(meta.get("title", t.capitalize()))
	_header_note_label.text = "%s  ·  FLOOR %d" % [str(meta.get("note", "")), int(GameSession.floor_depth)]
	_frame.custom_minimum_size = Vector2(float(meta.get("width", 920.0)), 0.0)
	if _header_icon != null:
		var head_tex: Texture2D = UIArt.icon(str(TERMINAL_ICONS.get(t, "vending")))
		_header_icon.texture = head_tex
		_header_icon.visible = head_tex != null
	if _osd_label != null:
		_osd_label.text = "● %s  ·  PLAY" % str(TERMINAL_OSD.get(t, "CH 00"))
	match t:
		"vending":
			_vend_feedback_text = ""
			_vend_feedback_color = COL_MUTED
			_build_vending()
		"ready_check":
			_build_ready_check()
		_:
			_build_host_override()


func _clear_content() -> void:
	if _content != null:
		for ch in _content.get_children():
			_content.remove_child(ch)
			ch.queue_free()
	_vend_research_label = null
	_vend_scrap_label = null
	_vend_core_label = null
	_vend_list_box = null
	_vend_feedback_label = null
	_ready_banner = null
	_ready_banner_label = null
	_ready_banner_sub = null
	_ready_toggle_button = null
	_ready_rows_box = null
	_override_confirm_button = null
	_override_cancel_button = null
	_override_feedback_label = null
	_override_info_label = null


func _on_terminal_requested(terminal_type: String, _player: Node = null) -> void:
	open_terminal(terminal_type)


# ===========================================================================
# Signal handlers
# ===========================================================================

func _on_economy_changed(_research: int, _scrap: int) -> void:
	if not _open or _current_type != "vending":
		return
	if _vend_pending_offer != "":
		_vend_pending_offer = ""
		_vend_feedback_text = "Purchase confirmed by the host — it now applies to the whole squad."
		_vend_feedback_color = COL_OK
		UIArt.play_ui_sfx(self, "ui_confirm")
	_request_vending_refresh()


func _on_run_upgrades_changed(_upgrades: Dictionary) -> void:
	if _open and _current_type == "vending":
		_request_vending_refresh()


func _on_profile_updated(_profile: Dictionary) -> void:
	if _open and _current_type == "vending":
		_request_vending_refresh()


func _on_airlock_state_changed(_state: Dictionary) -> void:
	if _open and _current_type == "ready_check":
		_request_ready_refresh()


func _on_roster_updated(_roster: Dictionary) -> void:
	if _open and _current_type == "ready_check":
		_request_ready_refresh()


# Deferred rebuilds coalesce bursts of signals and avoid rebuilding inside a
# button's own pressed callback.
func _request_vending_refresh() -> void:
	if _vend_refresh_queued:
		return
	_vend_refresh_queued = true
	call_deferred("_vending_refresh_deferred")


func _vending_refresh_deferred() -> void:
	_vend_refresh_queued = false
	if not _open or _current_type != "vending":
		return
	_clear_content()
	_build_vending()


func _request_ready_refresh() -> void:
	if _ready_refresh_queued:
		return
	_ready_refresh_queued = true
	call_deferred("_ready_refresh_deferred")


func _ready_refresh_deferred() -> void:
	_ready_refresh_queued = false
	if not _open or _current_type != "ready_check":
		return
	_clear_content()
	_build_ready_check()


# ===========================================================================
# Terminal: VENDING
# ===========================================================================

func _build_vending() -> void:
	# --- Balance header (dim bunker balance plate) ---
	var header_panel := _panel(Color(0.055, 0.067, 0.055, 0.94), COL_CARD_BORDER, 16, 10)
	_content.add_child(header_panel)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 28)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_panel.add_child(hrow)
	_vend_research_label = _add_balance_stat(hrow, "RESEARCH DATA", COL_TEAL, "VendingResearchLabel", "research")
	_vend_scrap_label = _add_balance_stat(hrow, "SCRAP", COL_GOLD, "VendingScrapLabel", "scrap")
	_vend_core_label = _add_balance_stat(hrow, "CORE DATA", Color(0.72, 0.79, 0.50, 1.0), "VendingCoreLabel", "core")
	var hspacer := Control.new()
	hspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hspacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(hspacer)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 0)
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(hv)
	var note1 := _label("RUN-WIDE  ·  SHARED BY THE SQUAD", 10, COL_DIM, false, "mono")
	note1.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hv.add_child(note1)
	var note2 := _label("CORE DATA IS PROFILE CURRENCY  ·  NOT SPENT HERE", 10, COL_DIM, false, "mono")
	note2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hv.add_child(note2)

	_vend_research_label.text = str(int(GameSession.research_total))
	_vend_scrap_label.text = str(int(GameSession.scrap_total))
	_vend_core_label.text = str(_core_data())

	_content.add_child(_label("Run-wide supply fabricator upgrades for the whole squad of recon units. Scrap recycles into Research Data at 5 → 12. Spend Research before deployment.", 12, COL_MUTED, true))

	# --- Offer cards ---
	_vend_list_box = VBoxContainer.new()
	_vend_list_box.name = "VendingList"
	_vend_list_box.add_theme_constant_override("separation", 6)
	_vend_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vend_list_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_vend_list_box)
	var offers: Array[Dictionary] = _vending_offerings()
	if offers.is_empty():
		_vend_list_box.add_child(_label("The vending terminal is out of stock.", 13, COL_WARN))
	else:
		for offer in offers:
			_vend_list_box.add_child(_make_offer_card(offer))

	# --- Feedback ---
	_vend_feedback_label = _label("", 13, COL_MUTED, true)
	_vend_feedback_label.name = "VendingFeedbackLabel"
	_content.add_child(_vend_feedback_label)
	if _vend_feedback_text != "":
		_vend_feedback_label.text = _vend_feedback_text
		_vend_feedback_label.add_theme_color_override("font_color", _vend_feedback_color)
	else:
		_vend_feedback_label.text = "Fabricated by the host for the whole squad. Med-Gel is repeatable; upgrades cap at level 2; Research and Scrap do not carry between runs."
		_vend_feedback_label.add_theme_color_override("font_color", COL_MUTED)


func _add_balance_stat(parent: HBoxContainer, caption: String, color: Color, node_name: String, icon_name: String) -> Label:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	var cap_row := HBoxContainer.new()
	cap_row.add_theme_constant_override("separation", 5)
	cap_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(cap_row)
	cap_row.add_child(UIArt.icon_rect(icon_name, 13.0, Color(color.r, color.g, color.b, 0.95)))
	cap_row.add_child(_label(caption, 10, COL_MUTED, false, "mono"))
	var val := _label("0", 24, color, false, "mono")
	val.name = node_name
	box.add_child(val)
	return val


func _make_offer_card(offer: Dictionary) -> Control:
	var id: String = str(offer.get("id", ""))
	var name_s: String = str(offer.get("name", id.capitalize()))
	var desc: String = str(offer.get("desc", ""))
	var level: int = int(offer.get("level", 0))
	var max_level: int = int(offer.get("max_level", 0))
	var is_heal: bool = bool(offer.get("is_heal", false))
	var is_convert: bool = bool(offer.get("is_convert", false))
	var cost: int = int(offer.get("cost", 0))
	var cost_kind: String = str(offer.get("cost_kind", "research"))
	var maxed: bool = bool(offer.get("maxed", false))
	var available: bool = bool(offer.get("available", false))
	var accent: Color = COL_ACCENT
	if is_heal:
		accent = COL_OK
	elif is_convert:
		accent = COL_GOLD
	elif maxed:
		accent = COL_GOLD

	var border: Color = Color(accent.r, accent.g, accent.b, 0.42)
	if maxed:
		border = Color(0.55, 0.46, 0.24, 0.85)
	var card := _panel(COL_CARD, border, 14, 7)
	card.name = "OfferCard_" + id
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(h)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 3)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(left)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(top)
	var offer_icon: TextureRect = UIArt.icon_rect(str(OFFER_ICONS.get(id, "vending")), 18.0, Color(accent.r, accent.g, accent.b, 0.95))
	offer_icon.name = "OfferIcon"
	top.add_child(offer_icon)
	top.add_child(_label(name_s, 17, COL_GOLD if maxed else accent, false, "display_bold"))
	if max_level > 0:
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 3)
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for i in range(max_level):
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(22, 6)
			pip.color = accent if i < level else Color(0.18, 0.19, 0.16, 0.95)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pips.add_child(pip)
		top.add_child(pips)
		var lvl := _label("LEVEL %d / %d" % [level, max_level], 11, COL_MUTED, false, "mono")
		lvl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(lvl)
	elif is_heal:
		var badge_h := _badge("REPEATABLE  ·  HEALS THE WHOLE SQUAD", COL_OK)
		badge_h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(badge_h)
	elif is_convert:
		var badge_c := _badge("CONVERSION  ·  5 SCRAP → 12 RESEARCH", COL_GOLD)
		badge_c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(badge_c)
	left.add_child(_label(desc, 13, COL_MUTED, true))

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(206, 0)
	right.add_theme_constant_override("separation", 4)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(right)
	var unit: String = "Scrap" if cost_kind == "scrap" else "Research"
	var cost_label := _label("", 13, COL_MUTED, false, "mono")
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var btn := _make_button("", "primary" if available else "secondary", 13)
	btn.name = "Buy_" + id
	btn.custom_minimum_size = Vector2(206, 38)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bal: int = int(GameSession.research_total)
	if cost_kind == "scrap":
		bal = int(GameSession.scrap_total)
	if maxed:
		cost_label.text = "MAXED"
		cost_label.add_theme_color_override("font_color", COL_GOLD)
		btn.text = "MAXED"
		btn.disabled = true
		btn.tooltip_text = "%s is already at maximum level." % name_s
	elif is_heal:
		cost_label.text = ("%d %s" % [cost, unit]) if available else ("%d %s  ·  have %d" % [cost, unit, bal])
		cost_label.add_theme_color_override("font_color", COL_ACCENT if available else Color(0.86, 0.58, 0.46, 1.0))
		btn.text = "HEAL TEAM"
		btn.disabled = not available
		btn.tooltip_text = ("Spend %d Research Data to heal every survivor to full health." % cost) if available else ("Needs %d Research Data — the squad has %d." % [cost, bal])
	elif is_convert:
		cost_label.text = ("%d %s" % [cost, unit]) if available else ("%d %s  ·  have %d" % [cost, unit, bal])
		cost_label.add_theme_color_override("font_color", COL_GOLD if available else Color(0.86, 0.58, 0.46, 1.0))
		btn.text = "RECYCLE 5 SCRAP"
		btn.disabled = not available
		btn.tooltip_text = "Convert 5 Scrap into 12 Research Data for the squad." if available else ("Needs 5 Scrap — the squad has %d." % bal)
	else:
		cost_label.text = ("%d %s" % [cost, unit]) if available else ("%d %s  ·  have %d" % [cost, unit, bal])
		cost_label.add_theme_color_override("font_color", COL_ACCENT if available else Color(0.86, 0.58, 0.46, 1.0))
		btn.text = "BUY  ·  %d" % cost
		btn.disabled = not available
		btn.tooltip_text = ("Spend %d Research Data on %s (level %d → %d)." % [cost, name_s, level, level + 1]) if available else ("Needs %d Research Data — the squad has %d." % [cost, bal])
	right.add_child(cost_label)
	if not maxed:
		# Primary amber plate when affordable; neutral steel (disabled) when not.
		UIArt.style_icon_button(btn, str(OFFER_ICONS.get(id, "vending")), btn.text, "primary" if available else "default")
		UIArt.set_button_font_size(btn, 13)
	if not btn.disabled:
		btn.pressed.connect(_on_vending_buy_pressed.bind(id))
	# Purchase outcome (confirm / error / click) is played by the handler.
	UIArt.set_button_sfx(btn, "none")
	right.add_child(btn)
	return card


func _on_vending_buy_pressed(offer_id: String) -> void:
	if not _open or _current_type != "vending":
		return
	var before_offers: Array[Dictionary] = _vending_offerings()
	var before_entry: Dictionary = _find_offer(before_offers, offer_id)
	var offer_name: String = str(before_entry.get("name", offer_id))
	var before_research: int = int(GameSession.research_total)
	var before_scrap: int = int(GameSession.scrap_total)
	var before_level: int = int(before_entry.get("level", 0))
	if GameSession.has_method("request_purchase"):
		GameSession.request_purchase(offer_id)
	else:
		_vend_feedback_text = "Purchase failed — the vending service is unavailable."
		_vend_feedback_color = COL_WARN
		UIArt.play_ui_sfx(self, "ui_error")
		_request_vending_refresh()
		return
	if NetworkManager.is_host():
		# Host purchases resolve synchronously: check whether anything actually changed.
		var after_offers: Array[Dictionary] = _vending_offerings()
		var after_entry: Dictionary = _find_offer(after_offers, offer_id)
		var changed: bool = int(GameSession.research_total) != before_research or int(GameSession.scrap_total) != before_scrap or int(after_entry.get("level", 0)) != before_level
		if changed:
			_vend_feedback_text = "Purchased: %s — active for the whole squad." % offer_name
			_vend_feedback_color = COL_OK
			UIArt.play_ui_sfx(self, "ui_confirm")
		else:
			_vend_feedback_text = "Purchase failed — not enough resources for %s." % offer_name
			_vend_feedback_color = COL_WARN
			UIArt.play_ui_sfx(self, "ui_error")
	else:
		_vend_pending_offer = offer_id
		_vend_feedback_text = "Requested %s — waiting for the host to confirm…" % offer_name
		_vend_feedback_color = COL_ACCENT
		UIArt.play_ui_sfx(self, "ui_click")
	_request_vending_refresh()


func _vending_offerings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if GameSession == null or not GameSession.has_method("get_vending_offerings"):
		return out
	var v: Variant = GameSession.call("get_vending_offerings")
	if typeof(v) == TYPE_ARRAY:
		for item in (v as Array):
			if typeof(item) == TYPE_DICTIONARY:
				out.append(item as Dictionary)
	return out


func _find_offer(offers: Array[Dictionary], offer_id: String) -> Dictionary:
	for o in offers:
		if str(o.get("id", "")) == offer_id:
			return o
	return {}


# ===========================================================================
# Terminal: READY-CHECK
# ===========================================================================

func _build_ready_check() -> void:
	var st: Dictionary = _airlock_status()
	var roster: Dictionary = _roster()
	var ids: Array = roster.keys()
	ids.sort()
	var my_id: int = _local_peer_id()
	var ready_map: Dictionary = {}
	var rm_v: Variant = st.get("ready", {})
	if typeof(rm_v) == TYPE_DICTIONARY:
		ready_map = rm_v as Dictionary
	var ready_count: int = int(st.get("ready_count", 0))
	var total: int = int(st.get("total", ids.size()))
	var countdown: float = float(st.get("countdown", 0.0))
	var all_ready: bool = bool(st.get("all_ready", false))
	var override_used: bool = bool(st.get("override", false))
	var local_ready: bool = _ready_for(ready_map, my_id)

	# --- Status banner ---
	_ready_banner = _panel(Color(0.055, 0.067, 0.055, 0.94), Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.65), 16, 12)
	_content.add_child(_ready_banner)
	var bbox := VBoxContainer.new()
	bbox.add_theme_constant_override("separation", 4)
	bbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ready_banner.add_child(bbox)
	_ready_banner_label = _label("", 20, COL_ACCENT, false, "display_bold")
	_ready_banner_label.name = "ReadyBannerLabel"
	_ready_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bbox.add_child(_ready_banner_label)
	_ready_banner_sub = _label("", 12, COL_MUTED, true)
	_ready_banner_sub.name = "ReadyBannerSub"
	_ready_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bbox.add_child(_ready_banner_sub)
	if countdown > 0.0:
		_ready_banner_label.text = "ALL SURVIVORS READY  ·  DESCENDING IN %d…" % int(ceil(countdown))
		_ready_banner_label.add_theme_color_override("font_color", COL_OK)
		_ready_banner.add_theme_stylebox_override("panel", _sb(Color(0.173, 0.200, 0.125, 0.96), Color(COL_OK.r, COL_OK.g, COL_OK.b, 0.75), 1, 2, 16, 12, true))
		_ready_banner_sub.text = "The doors are cycling. Stand clear of the airlock frame — next stop, Floor %d." % (int(GameSession.floor_depth) + 1)
	elif all_ready:
		_ready_banner_label.text = "ALL SURVIVORS READY  ·  DOORS CYCLING"
		_ready_banner_label.add_theme_color_override("font_color", COL_OK)
		_ready_banner.add_theme_stylebox_override("panel", _sb(Color(0.173, 0.200, 0.125, 0.96), Color(COL_OK.r, COL_OK.g, COL_OK.b, 0.75), 1, 2, 16, 12, true))
		_ready_banner_sub.text = "Waiting for the countdown to begin…"
	elif override_used:
		_ready_banner_label.text = "HOST OVERRIDE USED  ·  DOORS CYCLING"
		_ready_banner_label.add_theme_color_override("font_color", COL_WARN)
		_ready_banner.add_theme_stylebox_override("panel", _sb(Color(0.200, 0.153, 0.071, 0.96), Color(COL_WARN.r, COL_WARN.g, COL_WARN.b, 0.70), 1, 2, 16, 12, true))
		_ready_banner_sub.text = "The host forced the airlock. Descending immediately."
	else:
		var waiting: int = maxi(0, total - ready_count)
		_ready_banner_label.text = "READY CHECK  ·  %d / %d READY  ·  WAITING ON %d" % [ready_count, total, waiting]
		_ready_banner_sub.text = "Doors stay sealed until every survivor is ready. Host override is available."

	# --- Local toggle button (moss call-to-action, amber cancel plate) ---
	_ready_toggle_button = _make_button("", "primary", 18)
	_ready_toggle_button.name = "ReadyToggleButton"
	_ready_toggle_button.custom_minimum_size = Vector2(0, 56)
	_ready_toggle_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if local_ready:
		_ready_toggle_button.text = "CANCEL READY  ·  STAY IN THE AIRLOCK"
		UIArt.style_icon_button(_ready_toggle_button, "ready", _ready_toggle_button.text, "warn")
		_ready_toggle_button.tooltip_text = "Withdraw your ready vote. The countdown stops until every survivor is ready again."
	else:
		_ready_toggle_button.text = "I'M READY  ·  OPEN THE DOORS"
		UIArt.style_icon_button(_ready_toggle_button, "ready", _ready_toggle_button.text, "success")
		_ready_toggle_button.tooltip_text = "Vote ready. When every living survivor is ready, the airlock descends after a 3-second countdown."
	UIArt.set_button_font_size(_ready_toggle_button, 18)
	_ready_toggle_button.add_theme_constant_override("icon_max_width", 30)
	_ready_toggle_button.disabled = not NetworkManager.is_online()
	if not _ready_toggle_button.disabled:
		_ready_toggle_button.pressed.connect(_on_ready_toggle_pressed)
	# Ready/cancel cue (ui_ready_confirm / ui_click / ui_error) is played by the handler.
	UIArt.set_button_sfx(_ready_toggle_button, "none")
	_content.add_child(_ready_toggle_button)

	# --- Survivor list ---
	var list_panel := _panel(COL_SUBPANEL, COL_CARD_BORDER, 14, 10)
	_content.add_child(list_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 5)
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list_panel.add_child(lv)
	lv.add_child(_label("SURVIVORS  ·  %d / %d READY" % [ready_count, total], 11, COL_MUTED, false, "mono"))
	_ready_rows_box = VBoxContainer.new()
	_ready_rows_box.name = "ReadyList"
	_ready_rows_box.add_theme_constant_override("separation", 4)
	_ready_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_child(_ready_rows_box)
	if ids.is_empty():
		_ready_rows_box.add_child(_label("No survivors on the roster.", 12, COL_MUTED))
	for pid_v in ids:
		var pid: int = int(pid_v)
		var info_v: Variant = roster.get(pid_v)
		if typeof(info_v) != TYPE_DICTIONARY:
			info_v = roster.get(pid)
		var info: Dictionary = info_v as Dictionary if typeof(info_v) == TYPE_DICTIONARY else {}
		var is_me: bool = pid == my_id
		var is_ready: bool = _ready_for(ready_map, pid)
		var alive_v: Variant = info.get("alive", true)
		var alive: bool = bool(alive_v) if typeof(alive_v) == TYPE_BOOL else true
		var col: Color = Color(0.80, 0.78, 0.70, 1.0)
		var cv: Variant = info.get("suit_color", null)
		if typeof(cv) == TYPE_COLOR:
			col = cv as Color
		if not alive:
			col = Color(0.45, 0.44, 0.39, 1.0)
		var row := HBoxContainer.new()
		row.name = "ReadyRow_%d" % pid
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sw := ColorRect.new()
		sw.color = col
		sw.custom_minimum_size = Vector2(6, 18)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sw)
		if not alive:
			row.add_child(UIArt.icon_rect("skull", 13.0, COL_DANGER))
		var name_s: String = str(info.get("name", "Operator")).strip_edges()
		if name_s == "":
			name_s = "Operator"
		if is_me:
			name_s += "  (you)"
		row.add_child(_label(name_s, 14, col))
		if pid == 1:
			var host_badge := _badge("HOST", Color(0.62, 0.78, 0.70, 1.0))
			host_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(host_badge)
		var rsp := Control.new()
		rsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(rsp)
		if is_ready:
			row.add_child(_label("READY ✓", 13, COL_OK, false, "mono"))
		elif not alive:
			row.add_child(_label("DOWN", 13, COL_DANGER, false, "mono"))
		else:
			row.add_child(_label("WAITING…", 13, COL_MUTED, false, "mono"))
		_ready_rows_box.add_child(row)

	_content.add_child(_label("Airlock doors stay sealed until every unit is ready. Host override is available. The host can also force the doors from the Host Override terminal — the squad deploys automatically once the countdown reaches zero.", 11, COL_DIM, true))


func _on_ready_toggle_pressed() -> void:
	if not _open or _current_type != "ready_check":
		return
	var was_ready: bool = false
	if GameSession.has_method("is_local_ready"):
		var rv0: Variant = GameSession.call("is_local_ready")
		was_ready = typeof(rv0) == TYPE_BOOL and bool(rv0)
	if not GameSession.has_method("request_ready_toggle"):
		UIArt.play_ui_sfx(self, "ui_error")
		return
	GameSession.request_ready_toggle()
	# Host: airlock_state_changed fires synchronously and queues the deferred rebuild.
	# Client: the host's state snapshot refreshes the panel when it arrives.
	if was_ready:
		# Cancelling a ready vote = ordinary toggle click.
		UIArt.play_ui_sfx(self, "ui_click")
		return
	var now_ready: bool = false
	if GameSession.has_method("is_local_ready"):
		var rv1: Variant = GameSession.call("is_local_ready")
		now_ready = typeof(rv1) == TYPE_BOOL and bool(rv1)
	if now_ready:
		UIArt.play_ui_sfx(self, "ui_ready_confirm")
	elif NetworkManager.is_online():
		# Client toggle in flight: soft click now, ui_confirm when the host confirms the purchase.
		UIArt.play_ui_sfx(self, "ui_click")
	else:
		UIArt.play_ui_sfx(self, "ui_error")


# ===========================================================================
# Terminal: HOST OVERRIDE
# ===========================================================================

func _build_host_override() -> void:
	if not NetworkManager.is_host():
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
		lb.add_child(_label("Only the Host can override the Airlock doors.", 15, COL_TEXT, true))
		lb.add_child(_label("If the squad is stuck, ask the host to use the Host Override terminal beside the airlock. The Ready-Check still opens the doors automatically once every survivor is ready.", 13, COL_MUTED, true))
		return

	var st: Dictionary = _airlock_status()
	var ready_count: int = int(st.get("ready_count", 0))
	var total: int = int(st.get("total", 0))
	var countdown: float = float(st.get("countdown", 0.0))

	# Rust-lit hazard plate: forcing the airlock is a destructive action.
	var panel := _panel(Color(0.180, 0.086, 0.071, 0.94), Color(COL_DANGER.r, COL_DANGER.g, COL_DANGER.b, 0.85), 18, 16)
	_content.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vb)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(hrow)
	hrow.add_child(UIArt.icon_rect("warning", 24.0, COL_DANGER))
	hrow.add_child(_label("FORCE THE AIRLOCK OPEN", 20, COL_DANGER, false, "display_bold"))
	var q := _label("Force the Airlock doors open and descend now?", 16, Color(0.93, 0.91, 0.83, 1.0), true, "display_semibold")
	q.name = "OverrideQuestion"
	vb.add_child(q)
	_override_info_label = _label("", 13, COL_MUTED, true)
	_override_info_label.name = "OverrideInfoLabel"
	vb.add_child(_override_info_label)
	if countdown > 0.0:
		_override_info_label.text = "Ready-Check: %d / %d ready — the doors open in %d s anyway. Overriding now skips the rest of the countdown." % [ready_count, total, int(ceil(countdown))]
	elif total > 0 and ready_count >= total:
		_override_info_label.text = "Ready-Check: %d / %d ready — everyone is ready; the doors are about to cycle." % [ready_count, total]
	else:
		_override_info_label.text = "Ready-Check: %d / %d ready. Overriding ignores the Ready-Check and sends every survivor to the next floor immediately — survivors who have not readied up do not get a vote. The current run is autosaved at this Airlock first." % [ready_count, total]
	vb.add_child(_label("Use this only when the squad agrees or someone is stuck. Once the doors cycle it cannot be undone.", 11, COL_DIM, true))

	var btn_row := _row(12)
	vb.add_child(btn_row)
	_override_confirm_button = _make_button("CONFIRM OVERRIDE  ·  DESCEND NOW", "danger", 14)
	_override_confirm_button.name = "OverrideConfirmButton"
	_override_confirm_button.custom_minimum_size = Vector2(344, 42)
	UIArt.style_icon_button(_override_confirm_button, "warning", "CONFIRM OVERRIDE  ·  DESCEND NOW", "danger")
	UIArt.set_button_font_size(_override_confirm_button, 14)
	_override_confirm_button.tooltip_text = "Force the doors open and descend immediately."
	_override_confirm_button.pressed.connect(_on_override_confirm_pressed)
	UIArt.set_button_sfx(_override_confirm_button, "none")
	btn_row.add_child(_override_confirm_button)
	_override_cancel_button = _make_button("CANCEL", "ghost", 14)
	_override_cancel_button.name = "OverrideCancelButton"
	_override_cancel_button.custom_minimum_size = Vector2(150, 42)
	_override_cancel_button.tooltip_text = "Back out without overriding (Esc)."
	_override_cancel_button.pressed.connect(close_modal)
	btn_row.add_child(_override_cancel_button)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_row.add_child(sp)

	_override_feedback_label = _label("", 13, COL_MUTED, true)
	_override_feedback_label.name = "OverrideFeedbackLabel"
	_content.add_child(_override_feedback_label)
	if _override_feedback_text != "":
		_override_feedback_label.text = _override_feedback_text
		_override_feedback_label.add_theme_color_override("font_color", _override_feedback_color)
	else:
		_override_feedback_label.text = "Nothing has been overridden yet."
		_override_feedback_label.add_theme_color_override("font_color", COL_MUTED)


func _set_override_feedback(text: String, color: Color) -> void:
	_override_feedback_text = text
	_override_feedback_color = color
	if _override_feedback_label != null and is_instance_valid(_override_feedback_label):
		_override_feedback_label.text = text
		_override_feedback_label.add_theme_color_override("font_color", color)


func _on_override_confirm_pressed() -> void:
	if _busy or not _open or _current_type != "host_override":
		return
	if not NetworkManager.is_host():
		_set_override_feedback("Only the Host can override the Airlock doors.", COL_WARN)
		UIArt.play_ui_sfx(self, "ui_error")
		return
	if str(GameSession.phase) != "airlock":
		_set_override_feedback("Override unavailable — the airlock is not sealed right now.", COL_WARN)
		UIArt.play_ui_sfx(self, "ui_error")
		return
	_busy = true
	if _override_confirm_button != null:
		_override_confirm_button.disabled = true
	if _override_cancel_button != null:
		_override_cancel_button.disabled = true
	_set_override_feedback("Override confirmed — forcing the doors and descending…", COL_ACCENT)
	# Descending swaps the scene synchronously: cue the confirm on the persistent root first.
	UIArt.play_ui_sfx(get_tree().root if is_inside_tree() else self, "ui_confirm")
	if GameSession.has_method("request_host_override"):
		GameSession.request_host_override()
	# On success host_force_descent() -> host_next_floor() tears this UI out of the tree
	# synchronously. If we are still in the tree, the override did not fire.
	if is_inside_tree():
		_busy = false
		if _override_confirm_button != null:
			_override_confirm_button.disabled = false
		if _override_cancel_button != null:
			_override_cancel_button.disabled = false
		_set_override_feedback("Override did not fire — the airlock may have already cycled, or the ready countdown finished first.", COL_WARN)
		UIArt.play_ui_sfx(self, "ui_error")


# ===========================================================================
# Data helpers
# ===========================================================================

func _airlock_status() -> Dictionary:
	if GameSession == null or not GameSession.has_method("get_airlock_status"):
		return {}
	var v: Variant = GameSession.call("get_airlock_status")
	if typeof(v) == TYPE_DICTIONARY:
		return v as Dictionary
	return {}


func _roster() -> Dictionary:
	if NetworkManager == null or not NetworkManager.has_method("get_players"):
		return {}
	var v: Variant = NetworkManager.call("get_players")
	if typeof(v) == TYPE_DICTIONARY:
		return v as Dictionary
	return {}


func _local_peer_id() -> int:
	if NetworkManager == null:
		return 1
	var v: Variant = NetworkManager.call("get_local_peer_id")
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	return 1


func _ready_for(ready_map: Dictionary, pid: int) -> bool:
	var v: Variant = ready_map.get(pid, ready_map.get(str(pid), false))
	return typeof(v) == TYPE_BOOL and bool(v)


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


# ===========================================================================
# Widget helpers
# ===========================================================================

func _row(separation: int = 10) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", separation)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


func _panel(bg: Color, border: Color, pad_x: int = 14, pad_y: int = 10, radius: int = 6) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", _sb(bg, border, 1, radius, pad_x, pad_y))
	return p


func _badge(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_theme_stylebox_override("panel", _sb(Color(color.r, color.g, color.b, 0.13), Color(color.r, color.g, color.b, 0.85), 1, 2, 7, 1))
	p.add_child(_label(text, 10, color, false, "mono"))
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
	# kind: "primary" (amber lamp), "warn" (amber cancel plate), "success" (moss), "danger" (rust),
	# "ghost" / "secondary" (steel) — mapped onto the ArtTheme button variants.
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


func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: int = 12, pad_y: int = 8, heavy: bool = false) -> StyleBoxFlat:
	# Boxy stamped-steel plate via UIArt (2 px corners, optional heavy top/left bevel).
	return UIArt.box(bg, border, border_w, mini(radius, 3), pad_x, pad_y, heavy)
