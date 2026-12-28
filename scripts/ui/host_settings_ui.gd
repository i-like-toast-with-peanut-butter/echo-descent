class_name HostSettingsUI
extends Control
## HostSettingsUI — full-rect modal config panel for the host-only AI stack.
## Contract: ROADMAP §5.13. Keys never leave this machine: values are written
## to user://host_settings.cfg by AIDirector.save_settings(patch).

signal closed

const SETTINGS_PATH := "user://host_settings.cfg"
const INFO_TEXT := "Host only — keys stay in user://host_settings.cfg and are never sent to clients. No keys? The heuristic Director still issues actions and Mimic dialogue is voice-only (no subtitle or chat text is shown for Mimic lines); Whisper, LLM and TTS are optional extras."
const TTS_PROVIDERS: Array[String] = ["local_http", "openai", "cloudflare"]
const AI_LOG_VIEW_LINES := 14
const AI_LOG_POLL_SEC := 0.5

const DEFAULT_SETTINGS := {
	"cloudflare_account_id": "",
	"cloudflare_api_token": "",
	"llm_endpoint_url": "",
	"llm_api_key": "",
	"llm_model": "deepseek-v4.1-flash",
	"director_enabled": true,
	"llm_enabled": true,
	"whisper_enabled": true,
	"tts_provider": "local_http",
	"tts_url": "http://127.0.0.1:8000",
	"tts_api_key": "",
	"tts_model": "f5-tts",
	"tts_timeout_sec": 12.0,
	"director_interval_sec": 11.0,
}

# Bunker palette (ART_DIRECTION §2.4 via UIArt / ArtTheme).
const COL_PANEL := UIArt.BG_RAISED
const COL_BORDER := UIArt.BORDER
const COL_ACCENT := UIArt.AMBER
const COL_TEAL := UIArt.TEAL
const COL_TEXT := UIArt.TEXT
const COL_MUTED := UIArt.TEXT_DIM
const COL_FAINT := UIArt.TEXT_FAINT
const COL_OK := UIArt.MOSS
const COL_WARN := UIArt.WARNING
const COL_DANGER := UIArt.RUST
const COL_WHISPER := UIArt.AMBER
const COL_LLM := UIArt.TEAL
const COL_TTS := UIArt.MOSS

var _built: bool = false
var _open: bool = false
var _pushed_block: bool = false
# --- Panel CRT power settle on open (deterministic, no Tweens; close hides at once) ---
var _fx_kind: String = "idle"       # idle | opening
var _fx_t: float = 0.0

var _frame: PanelContainer = null
var _scroll: ScrollContainer = null
var _form_box: VBoxContainer = null
var _status_label: Label = null

var _director_check: CheckButton = null
var _whisper_check: CheckButton = null
var _llm_check: CheckButton = null
var _acc_id_edit: LineEdit = null
var _cf_token_edit: LineEdit = null
var _llm_url_edit: LineEdit = null
var _llm_key_edit: LineEdit = null
var _llm_model_edit: LineEdit = null
var _tts_provider_opt: OptionButton = null
var _tts_url_edit: LineEdit = null
var _tts_key_edit: LineEdit = null
var _tts_model_edit: LineEdit = null
var _interval_spin: SpinBox = null
var _save_button: Button = null
var _reset_button: Button = null
var _close_button: Button = null

# Saved-configuration status badges (mirror AIDirector state; never touch the network).
var _status_whisper_badge: PanelContainer = null
var _status_whisper_label: Label = null
var _status_llm_badge: PanelContainer = null
var _status_llm_label: Label = null
var _status_tts_badge: PanelContainer = null
var _status_tts_label: Label = null
var _mode_summary_label: Label = null

# Live AI CALL LOG diagnostics panel (read-only; never shows secrets).
var _ai_log_scroll: ScrollContainer = null
var _ai_log_text: Label = null
var _ai_log_path_label: Label = null
var _ai_log_refresh_button: Button = null
var _ai_log_clear_button: Button = null
var _ai_log_poll_accum: float = 0.0
var _ai_log_rendered: String = ""


func _ready() -> void:
	_ensure_built()
	visible = _open
	var ai: Node = _autoload_node("AIDirector")
	if ai != null and ai.has_signal("settings_changed"):
		var cb: Callable = Callable(self, "_on_ai_settings_changed")
		if not ai.is_connected("settings_changed", cb):
			ai.connect("settings_changed", cb)
	set_process(false)


func _process(delta: float) -> void:
	if _fx_kind != "idle":
		_step_panel_fx(delta)
	if _open and visible:
		# Live AI CALL LOG refresh (poll only while the panel is visible).
		_ai_log_poll_accum += maxf(0.0, delta)
		if _ai_log_poll_accum >= AI_LOG_POLL_SEC:
			_ai_log_poll_accum = 0.0
			_refresh_ai_log_view(false)
	elif _fx_kind == "idle":
		set_process(false)


func _exit_tree() -> void:
	# Never leak a UI block if the panel is torn down while open.
	_fx_kind = "idle"
	_fx_t = 0.0
	if _pushed_block:
		_pushed_block = false
		var gs: Node = _autoload_node("GameSession")
		if gs != null and gs.has_method("pop_ui_block"):
			gs.call("pop_ui_block")


func _input(event: InputEvent) -> void:
	if not _open or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if event.is_action_pressed("ui_cancel"):
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		close_panel()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func is_open() -> bool:
	return _open


func open_panel() -> void:
	_ensure_built()
	_load_fields(_current_settings())
	_update_status_badges()
	_set_status("", COL_MUTED)
	var was_open: bool = _open and visible
	visible = true
	_open = true
	if not _pushed_block:
		var gs: Node = _autoload_node("GameSession")
		if gs != null and gs.has_method("push_ui_block"):
			gs.call("push_ui_block")
			_pushed_block = true
	_ai_log_poll_accum = 0.0
	_refresh_ai_log_view(true)
	if not was_open:
		# Explicit open (user action / terminal): CRT power-on chirp, skipped on duplicate open_panel().
		_start_panel_open_fx()
	else:
		set_process(true)


func close_panel(silent: bool = false) -> void:
	var was_open: bool = _open or visible
	_open = false
	visible = false
	# Close hides synchronously (callers / has_host_settings_open() rely on it) and resets
	# any in-flight open settle so the frame never keeps a stale transform/tint.
	_fx_kind = "idle"
	_fx_t = 0.0
	UIArt.reset_modal_fx(_frame)
	set_process(false)
	if was_open and not silent:
		UIArt.play_ui_sfx(self, "ui_modal_close")
	if _pushed_block:
		_pushed_block = false
		var gs: Node = _autoload_node("GameSession")
		if gs != null and gs.has_method("pop_ui_block"):
			gs.call("pop_ui_block")
	if was_open:
		closed.emit()


# ---------------------------------------------------------------------------
# Panel CRT power transition (deterministic; no Tween nodes, resets to idle)
# ---------------------------------------------------------------------------

func _start_panel_open_fx() -> void:
	if _frame == null:
		return
	_fx_kind = "opening"
	_fx_t = 0.0
	UIArt.play_ui_sfx(self, "ui_modal_open")
	UIArt.apply_modal_fx(_frame, 0.0, UIArt.MODAL_FX_DURATION, false)
	set_process(true)


func _step_panel_fx(delta: float) -> void:
	if _fx_kind == "idle":
		if not (_open and visible):
			set_process(false)
		return
	_fx_t += maxf(0.0, delta)
	var running: bool = UIArt.apply_modal_fx(_frame, _fx_t, UIArt.MODAL_FX_DURATION, false)
	if not running:
		_fx_kind = "idle"
		_fx_t = 0.0
		if not (_open and visible):
			set_process(false)


## Motion snapshot for tests / automation.
func get_motion_state() -> Dictionary:
	return {
		"fx": _fx_kind,
		"elapsed": _fx_t,
		"duration": UIArt.MODAL_FX_DURATION,
		"processing": is_processing(),
		"open": _open,
		"visible": visible,
		"frame_visible": _frame != null and _frame.visible,
		"frame_scale": _frame.scale if _frame != null else Vector2.ONE,
		"frame_modulate": _frame.modulate if _frame != null else Color.WHITE,
	}


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Control root: the bunker theme (fonts, buttons, inputs, scrollbars...) is inherited.
	UIArt.apply_theme(self)

	# Dim backdrop (blocks all clicks to whatever is underneath).
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.01, 0.015, 0.02, 0.80)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_frame = PanelContainer.new()
	_frame.name = "SettingsFrame"
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.custom_minimum_size = Vector2(840, 0)
	# CRT tube bezel: slightly rounder corners + faint scanline glass behind the content.
	UIArt.style_crt_screen(_frame, "dialog", 0.08, 5)
	center.add_child(_frame)

	var root := VBoxContainer.new()
	root.name = "SettingsRoot"
	root.add_theme_constant_override("separation", 10)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 12)
	root.add_child(header)
	var head_icon: TextureRect = UIArt.icon_rect("host", 26.0, COL_ACCENT)
	head_icon.name = "HostSettingsIcon"
	header.add_child(head_icon)
	header.add_child(_label("HOST SETTINGS", 24, COL_ACCENT, false, "display_bold"))
	var sub := _label("AI DIRECTOR  ·  WHISPER  ·  TTS VOICE CLONE", 11, COL_FAINT, false, "mono")
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	header.add_child(sub)
	# Tiny old-TV OSD tag.
	var hs_osd := _label("● CH 09  ·  CONFIG", 9, Color(0.50, 0.62, 0.55, 0.55), false, "mono")
	hs_osd.name = "HostSettingsOsd"
	hs_osd.size_flags_vertical = Control.SIZE_SHRINK_END
	header.add_child(hs_osd)
	var h_spacer := Control.new()
	h_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(h_spacer)
	var path_label := _label(SETTINGS_PATH, 11, COL_FAINT, false, "mono")
	path_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(path_label)

	# Info banner (dim CRT-teal plate: host-only / keys stay local)
	var info_panel := PanelContainer.new()
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_theme_stylebox_override("panel", UIArt.box(Color(0.058, 0.082, 0.070, 0.94), Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.75), 1, 2, 12, 7, true))
	root.add_child(info_panel)
	var info_label := _label(INFO_TEXT, 12, Color(0.76, 0.84, 0.79, 1.0), true)
	info_label.name = "InfoBanner"
	info_panel.add_child(info_label)

	# Saved-configuration badges: quick read on what the Director will actually use.
	var status_row := HBoxContainer.new()
	status_row.name = "StatusBadgeRow"
	status_row.add_theme_constant_override("separation", 8)
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status_row)
	var wb: Dictionary = _add_status_badge(status_row, "WhisperStatusBadge", "WhisperStatusLabel")
	_status_whisper_badge = wb.get("badge") as PanelContainer
	_status_whisper_label = wb.get("label") as Label
	var lb: Dictionary = _add_status_badge(status_row, "LlmStatusBadge", "LlmStatusLabel")
	_status_llm_badge = lb.get("badge") as PanelContainer
	_status_llm_label = lb.get("label") as Label
	var tb: Dictionary = _add_status_badge(status_row, "TtsStatusBadge", "TtsStatusLabel")
	_status_tts_badge = tb.get("badge") as PanelContainer
	_status_tts_label = tb.get("label") as Label
	var status_spacer := Control.new()
	status_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_child(status_spacer)
	var status_note := _label("SAVED CONFIGURATION", 10, COL_FAINT, false, "mono")
	status_note.name = "StatusNote"
	status_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(status_note)

	# Degraded-mode read-out: exactly what the SAVED configuration will do right now.
	_mode_summary_label = _label("", 10, COL_FAINT, false, "mono")
	_mode_summary_label.name = "ModeSummaryLabel"
	_mode_summary_label.clip_text = true
	root.add_child(_mode_summary_label)

	# Scrollable form
	_scroll = ScrollContainer.new()
	_scroll.name = "FormScroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 230)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(_scroll)
	_scroll.resized.connect(_on_scroll_resized)

	_form_box = VBoxContainer.new()
	_form_box.name = "FormBox"
	_form_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form_box.add_theme_constant_override("separation", 10)
	_form_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_form_box)

	_build_whisper_section()
	_build_llm_section()
	_build_tts_section()

	# Status line
	_status_label = _label("", 12, COL_MUTED, false, "mono")
	_status_label.name = "StatusLabel"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0, 18)
	root.add_child(_status_label)

	# Live AI CALL LOG diagnostics (read-only; secrets are never written to the log).
	var log_panel := PanelContainer.new()
	log_panel.name = "AiLogPanel"
	log_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	UIArt.style_panel(log_panel, "panel")
	root.add_child(log_panel)
	var log_v := VBoxContainer.new()
	log_v.name = "AiLogBox"
	log_v.add_theme_constant_override("separation", 4)
	log_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_panel.add_child(log_v)
	var log_head := HBoxContainer.new()
	log_head.name = "AiLogHeader"
	log_head.add_theme_constant_override("separation", 8)
	log_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_v.add_child(log_head)
	var log_title := _label("AI CALL LOG", 13, COL_ACCENT, false, "display_bold")
	log_title.tooltip_text = "Live read-only trace of the host AI pipeline: settings, trigger, LLM, TTS, Whisper and Mimic delivery. Secrets are redacted."
	log_head.add_child(log_title)
	var log_sub := _label("LIVE  ·  LAST %d LINES  ·  SECRETS REDACTED" % AI_LOG_VIEW_LINES, 9, COL_FAINT, false, "mono")
	log_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	log_head.add_child(log_sub)
	var log_spacer := Control.new()
	log_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_head.add_child(log_spacer)
	_ai_log_refresh_button = _make_button("REFRESH", "ghost")
	_ai_log_refresh_button.name = "AiLogRefreshButton"
	_ai_log_refresh_button.custom_minimum_size = Vector2(92, 26)
	_ai_log_refresh_button.tooltip_text = "Reload the AI CALL LOG now."
	UIArt.set_button_font_size(_ai_log_refresh_button, 10)
	UIArt.set_button_sfx(_ai_log_refresh_button, "none")
	_ai_log_refresh_button.pressed.connect(_on_ai_log_refresh_pressed)
	log_head.add_child(_ai_log_refresh_button)
	_ai_log_clear_button = _make_button("CLEAR LOG", "ghost")
	_ai_log_clear_button.name = "AiLogClearButton"
	_ai_log_clear_button.custom_minimum_size = Vector2(100, 26)
	_ai_log_clear_button.tooltip_text = "Clear the in-memory AI log buffer and empty the log file."
	UIArt.set_button_font_size(_ai_log_clear_button, 10)
	UIArt.set_button_sfx(_ai_log_clear_button, "none")
	_ai_log_clear_button.pressed.connect(_on_ai_log_clear_pressed)
	log_head.add_child(_ai_log_clear_button)
	_ai_log_path_label = _label("", 9, COL_FAINT, false, "mono")
	_ai_log_path_label.name = "AiLogPathLabel"
	_ai_log_path_label.clip_text = true
	_ai_log_path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_log_path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_log_path_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_v.add_child(_ai_log_path_label)
	_ai_log_scroll = ScrollContainer.new()
	_ai_log_scroll.name = "AiLogScroll"
	_ai_log_scroll.custom_minimum_size = Vector2(0, 112)
	_ai_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_log_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_ai_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_ai_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	log_v.add_child(_ai_log_scroll)
	_ai_log_text = Label.new()
	_ai_log_text.name = "AiLogText"
	_ai_log_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ai_log_text.add_theme_font_override("font", UIArt.font("mono"))
	_ai_log_text.add_theme_font_size_override("font_size", 10)
	_ai_log_text.add_theme_color_override("font_color", Color(0.72, 0.82, 0.74, 1.0))
	_ai_log_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ai_log_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_log_text.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_ai_log_scroll.add_child(_ai_log_text)

	# Buttons
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(buttons)
	_reset_button = _make_button("RESET TO DEFAULTS", "ghost")
	_reset_button.tooltip_text = "Restore every host setting to its built-in default."
	_reset_button.pressed.connect(_on_reset_pressed)
	UIArt.set_button_sfx(_reset_button, "none")
	buttons.add_child(_reset_button)
	var b_spacer := Control.new()
	b_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_child(b_spacer)
	_close_button = _make_button("CLOSE", "default")
	_close_button.tooltip_text = "Close without saving (Esc)."
	_close_button.pressed.connect(close_panel)
	UIArt.set_button_sfx(_close_button, "click")
	buttons.add_child(_close_button)
	_save_button = _make_button("SAVE SETTINGS", "primary")
	_save_button.icon = UIArt.icon("host")
	_save_button.add_theme_constant_override("icon_max_width", 20)
	_save_button.tooltip_text = "Write these values to user://host_settings.cfg."
	_save_button.pressed.connect(_on_save_pressed)
	UIArt.set_button_sfx(_save_button, "none")
	buttons.add_child(_save_button)

	# Stable node names (tests / automation / theming hooks).
	_whisper_check.name = "WhisperEnabledCheck"
	_director_check.name = "DirectorEnabledCheck"
	_llm_check.name = "LlmEnabledCheck"
	_acc_id_edit.name = "CloudflareAccountEdit"
	_cf_token_edit.name = "CloudflareTokenEdit"
	_llm_url_edit.name = "LlmEndpointEdit"
	_llm_key_edit.name = "LlmKeyEdit"
	_llm_model_edit.name = "LlmModelEdit"
	_tts_url_edit.name = "TtsUrlEdit"
	_tts_key_edit.name = "TtsKeyEdit"
	_tts_model_edit.name = "TtsModelEdit"
	_reset_button.name = "ResetButton"
	_close_button.name = "CloseButton"
	_save_button.name = "SaveButton"
	_update_status_badges()
	_refresh_ai_log_view(true)

	# Restrained full-screen CRT overlay (ignores the mouse; hidden with this panel).
	var crt: ColorRect = UIArt.crt_overlay_rect(0.36, "CrtOverlay", "modal")
	if crt != null:
		add_child(crt)
		crt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		crt.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _build_whisper_section() -> void:
	var grid := _build_section(
		_form_box,
		"CLOUDFLARE WHISPER — SPEECH TO TEXT",
		"Optional. With an account ID + API token (and Whisper enabled) gated squad speech is transcribed so the Director can react to it. Without keys nothing is uploaded: the heuristic Director still issues Mimic actions, and Mimic dialogue stays voice-only (no subtitles or chat text for Mimic lines).",
		COL_WHISPER
	)
	_acc_id_edit = _make_line_edit("Cloudflare account ID")
	_add_row(grid, "Cloudflare Account ID", _acc_id_edit)
	_cf_token_edit = _make_line_edit("Cloudflare API token (secret)", true)
	_add_row(grid, "Cloudflare API Token", _cf_token_edit)
	_whisper_check = _make_check("Transcribe speech with Whisper on this host")
	_add_row(grid, "Whisper enabled", _whisper_check)


func _build_llm_section() -> void:
	var grid := _build_section(
		_form_box,
		"LLM DIRECTOR — MIMIC REASONING",
		"Optional. Any OpenAI-compatible chat completions endpoint. With an endpoint + API key (and LLM enabled) the Director asks this model when Mimics lure, ambush or hijack the radio. Without keys the built-in heuristic picks those moments; either way Mimic lines are voice-only — the LLM only chooses what the Mimic says, it never prints chat or subtitle text.",
		COL_LLM
	)
	_llm_url_edit = _make_line_edit("https://your-endpoint/v1")
	_add_row(grid, "LLM Endpoint URL", _llm_url_edit)
	_llm_key_edit = _make_line_edit("LLM API key (secret)", true)
	_add_row(grid, "LLM API Key", _llm_key_edit)
	_llm_model_edit = _make_line_edit("deepseek-v4.1-flash")
	_add_row(grid, "LLM Model", _llm_model_edit)
	_director_check = _make_check("Let the AI Director issue directives to Mimics")
	_add_row(grid, "Director enabled", _director_check)
	_llm_check = _make_check("Use the LLM endpoint above (unchecked = heuristic only)")
	_add_row(grid, "LLM enabled", _llm_check)
	_interval_spin = SpinBox.new()
	_interval_spin.name = "DirectorIntervalSpin"
	_interval_spin.min_value = 3.0
	_interval_spin.max_value = 180.0
	_interval_spin.step = 1.0
	_interval_spin.value = 11.0
	_interval_spin.suffix = "s"
	_interval_spin.allow_greater = false
	_interval_spin.allow_lesser = false
	_interval_spin.custom_minimum_size = Vector2(120, 32)
	_interval_spin.tooltip_text = "How often the Director considers a new action while a Mimic is active."
	var spin_edit: LineEdit = _interval_spin.get_line_edit()
	if spin_edit != null:
		UIArt.style_input(spin_edit)
		spin_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_add_row(grid, "Director interval", _interval_spin)
	_interval_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _build_tts_section() -> void:
	var grid := _build_section(
		_form_box,
		"TTS VOICE CLONE — MIMIC SPEECH",
		"Optional. When spliced/cached clips cannot cover a line, the host asks this provider to synthesize it (local HTTP, OpenAI-compatible, or Cloudflare Workers AI Aura-2 TTS with @cf/deepgram/aura-2-en). Without a working provider — or when the endpoint is unreachable (the probe fails fast in ~0.5 s) — nothing falls back to subtitles: Mimic dialogue is voice-only, so the Mimic simply has no voice for that line.",
		COL_TTS
	)
	_tts_provider_opt = OptionButton.new()
	_tts_provider_opt.name = "TtsProviderOption"
	_tts_provider_opt.custom_minimum_size = Vector2(180, 32)
	for provider_id in TTS_PROVIDERS:
		_tts_provider_opt.add_item(_tts_provider_label(provider_id))
	_tts_provider_opt.tooltip_text = "local_http posts to <url>/synthesize. openai posts to <url>/audio/speech."
	UIArt.attach_button_sfx(_tts_provider_opt)
	_add_row(grid, "TTS provider", _tts_provider_opt)
	_tts_provider_opt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_tts_url_edit = _make_line_edit("http://127.0.0.1:8000")
	_add_row(grid, "TTS URL", _tts_url_edit)
	_tts_key_edit = _make_line_edit("TTS API key (secret, optional)", true)
	_add_row(grid, "TTS API Key", _tts_key_edit)
	_tts_model_edit = _make_line_edit("f5-tts")
	_add_row(grid, "TTS Model", _tts_model_edit)


func _build_section(parent: VBoxContainer, title: String, caption: String, accent: Color) -> GridContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIArt.style_panel(panel, "panel")
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	v.add_child(_label(title, 14, accent, false, "display_bold"))
	if caption != "":
		var cap := _label(caption, 11, COL_MUTED, true)
		v.add_child(cap)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 2)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(gap)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(grid)
	return grid


func _add_row(grid: GridContainer, label_text: String, control: Control) -> void:
	var l := _label(label_text, 13, COL_TEXT)
	l.custom_minimum_size = Vector2(230, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


func _make_line_edit(placeholder: String, secret: bool = false) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(0, 32)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.caret_blink = true
	# CRT-style mono input field (ArtTheme style_input, or built-in fallback).
	UIArt.style_input(e)
	return e


func _make_check(text: String) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.tooltip_text = text
	UIArt.apply_font(c, "display_semibold", 12)
	c.add_theme_color_override("font_color", COL_TEXT)
	c.add_theme_color_override("font_hover_color", COL_ACCENT)
	c.add_theme_color_override("font_pressed_color", COL_ACCENT)
	c.add_theme_color_override("font_focus_color", COL_TEXT)
	c.add_theme_color_override("font_hover_pressed_color", COL_ACCENT)
	c.add_theme_color_override("font_disabled_color", COL_FAINT)
	UIArt.attach_button_sfx(c)
	return c


func _make_button(text: String, kind: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 36)
	UIArt.set_button_font_size(b, 13)
	UIArt.style_button(b, kind)
	return b


func _on_scroll_resized() -> void:
	if _scroll != null and _form_box != null:
		_form_box.custom_minimum_size.x = maxf(300.0, _scroll.size.x - 18.0)


# ---------------------------------------------------------------------------
# Settings load / save
# ---------------------------------------------------------------------------

func _autoload_node(autoload_name: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null(autoload_name)
	return null


func _current_settings() -> Dictionary:
	var out: Dictionary = DEFAULT_SETTINGS.duplicate(true)
	var ai: Node = _autoload_node("AIDirector")
	if ai != null and ai.has_method("get_settings"):
		var raw: Variant = ai.call("get_settings")
		if typeof(raw) == TYPE_DICTIONARY:
			var current: Dictionary = raw as Dictionary
			for key_v in current.keys():
				out[str(key_v)] = current[key_v]
	return out


func _str_val(settings: Dictionary, key: String) -> String:
	var v: Variant = settings.get(key, DEFAULT_SETTINGS.get(key, ""))
	if v == null:
		return str(DEFAULT_SETTINGS.get(key, ""))
	return str(v)


func _bool_val(settings: Dictionary, key: String) -> bool:
	var v: Variant = settings.get(key, DEFAULT_SETTINGS.get(key, false))
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v) != 0.0
	if typeof(v) == TYPE_STRING:
		var s: String = str(v).strip_edges().to_lower()
		return s == "true" or s == "1" or s == "yes" or s == "on"
	return false


func _float_val(settings: Dictionary, key: String) -> float:
	var v: Variant = settings.get(key, DEFAULT_SETTINGS.get(key, 0.0))
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_float():
		return str(v).to_float()
	return float(DEFAULT_SETTINGS.get(key, 0.0))


func _load_fields(settings: Dictionary) -> void:
	if not _built:
		return
	_acc_id_edit.text = _str_val(settings, "cloudflare_account_id")
	_cf_token_edit.text = _str_val(settings, "cloudflare_api_token")
	_llm_url_edit.text = _str_val(settings, "llm_endpoint_url")
	_llm_key_edit.text = _str_val(settings, "llm_api_key")
	_llm_model_edit.text = _str_val(settings, "llm_model")
	_tts_url_edit.text = _str_val(settings, "tts_url")
	_tts_key_edit.text = _str_val(settings, "tts_api_key")
	_tts_model_edit.text = _str_val(settings, "tts_model")
	_director_check.button_pressed = _bool_val(settings, "director_enabled")
	_whisper_check.button_pressed = _bool_val(settings, "whisper_enabled")
	_llm_check.button_pressed = _bool_val(settings, "llm_enabled")
	var provider: String = _str_val(settings, "tts_provider")
	var provider_idx: int = TTS_PROVIDERS.find(provider)
	if provider_idx < 0:
		provider_idx = 0
	_tts_provider_opt.select(provider_idx)
	_interval_spin.set_value_no_signal(clampf(_float_val(settings, "director_interval_sec"), 3.0, 180.0))
	_outline_field(_acc_id_edit, false)
	_outline_field(_cf_token_edit, false)
	_outline_field(_llm_url_edit, false)
	_outline_field(_llm_key_edit, false)
	_outline_field(_llm_model_edit, false)
	_outline_field(_tts_url_edit, false)
	_outline_field(_tts_key_edit, false)
	_outline_field(_tts_model_edit, false)
	if _scroll != null:
		_scroll.set_deferred("scroll_vertical", 0)


func _outline_field(edit: LineEdit, invalid: bool) -> void:
	if edit == null:
		return
	var border: Color = COL_DANGER if invalid else Color(0.227, 0.239, 0.204, 1.0)
	edit.add_theme_stylebox_override("normal", UIArt.box(UIArt.BG_INSET, border, 1, 2, 10, 7, false))
	edit.add_theme_stylebox_override("focus", UIArt.box(UIArt.BG_INSET, UIArt.AMBER_DIM, 1, 2, 10, 7, true))


## Reads the current values of every field as a patch dictionary.
func collect_patch() -> Dictionary:
	_ensure_built()
	var patch: Dictionary = _current_settings()
	patch["cloudflare_account_id"] = _acc_id_edit.text.strip_edges()
	patch["cloudflare_api_token"] = _cf_token_edit.text.strip_edges()
	patch["llm_endpoint_url"] = _llm_url_edit.text.strip_edges()
	patch["llm_api_key"] = _llm_key_edit.text.strip_edges()
	patch["llm_model"] = _llm_model_edit.text.strip_edges()
	patch["tts_url"] = _tts_url_edit.text.strip_edges()
	patch["tts_api_key"] = _tts_key_edit.text.strip_edges()
	patch["tts_model"] = _tts_model_edit.text.strip_edges()
	patch["director_enabled"] = _director_check.button_pressed
	patch["whisper_enabled"] = _whisper_check.button_pressed
	patch["llm_enabled"] = _llm_check.button_pressed
	var idx: int = _tts_provider_opt.selected
	if idx < 0 or idx >= TTS_PROVIDERS.size():
		idx = 0
	patch["tts_provider"] = TTS_PROVIDERS[idx]
	patch["director_interval_sec"] = float(_interval_spin.value)
	return patch


func _on_save_pressed() -> void:
	var patch: Dictionary = collect_patch()
	if str(patch.get("llm_model", "")) == "":
		patch["llm_model"] = str(DEFAULT_SETTINGS["llm_model"])
	if str(patch.get("tts_model", "")) == "":
		if str(patch.get("tts_provider", "local_http")) == "cloudflare":
			patch["tts_model"] = "@cf/deepgram/aura-2-en"
		else:
			patch["tts_model"] = str(DEFAULT_SETTINGS["tts_model"])
	if str(patch.get("tts_provider", "local_http")) == "local_http" and str(patch.get("tts_url", "")) == "":
		patch["tts_url"] = str(DEFAULT_SETTINGS["tts_url"])
	patch["director_interval_sec"] = clampf(float(patch.get("director_interval_sec", 11.0)), 3.0, 180.0)
	var ai: Node = _autoload_node("AIDirector")
	if ai == null or not ai.has_method("save_settings"):
		_set_status("AI Director autoload is unavailable — settings were not saved.", COL_DANGER)
		UIArt.play_ui_sfx(self, "ui_error")
		return
	var ok_v: Variant = ai.call("save_settings", patch)
	var ok: bool = typeof(ok_v) == TYPE_BOOL and bool(ok_v)
	if ok:
		_set_status("Settings saved to %s — active for the next Director / Whisper / TTS call." % SETTINGS_PATH, COL_OK)
		UIArt.play_ui_sfx(self, "ui_confirm")
	else:
		_set_status("Failed to save settings. Check that %s is writable." % SETTINGS_PATH, COL_DANGER)
		UIArt.play_ui_sfx(self, "ui_error")
	_update_status_badges()


func _on_reset_pressed() -> void:
	var ai: Node = _autoload_node("AIDirector")
	var persisted: bool = false
	if ai != null and ai.has_method("reset_settings"):
		ai.call("reset_settings")
		persisted = true
	_load_fields(_current_settings())
	if persisted:
		_set_status("Settings reset to defaults and saved.", COL_OK)
		UIArt.play_ui_sfx(self, "ui_confirm")
	else:
		_set_status("Fields reset to defaults (AI Director unavailable — nothing persisted).", COL_WARN)
		UIArt.play_ui_sfx(self, "ui_error")
	_update_status_badges()


func _on_ai_settings_changed(_settings: Dictionary) -> void:
	if _built:
		_update_status_badges()


func _set_status(text: String, color: Color) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)


# ---------------------------------------------------------------------------
# Saved-configuration status badges (read-only, local; no network requests)
# ---------------------------------------------------------------------------

func _add_status_badge(parent: HBoxContainer, badge_name: String, label_name: String) -> Dictionary:
	var badge := PanelContainer.new()
	badge.name = badge_name
	badge.mouse_filter = Control.MOUSE_FILTER_PASS
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(badge)
	var l := _label("", 11, COL_MUTED, false, "mono")
	l.name = label_name
	badge.add_child(l)
	badge.add_theme_stylebox_override("panel", UIArt.box(Color(COL_MUTED.r, COL_MUTED.g, COL_MUTED.b, 0.10), Color(COL_MUTED.r, COL_MUTED.g, COL_MUTED.b, 0.55), 1, 2, 8, 2, false))
	return {"badge": badge, "label": l}


func _paint_badge(badge: PanelContainer, label: Label, text: String, color: Color, tip: String) -> void:
	if badge == null or label == null:
		return
	label.text = text
	label.add_theme_color_override("font_color", color)
	badge.add_theme_stylebox_override("panel", UIArt.box(Color(color.r, color.g, color.b, 0.12), Color(color.r, color.g, color.b, 0.70), 1, 2, 8, 2, false))
	badge.tooltip_text = tip
	label.tooltip_text = tip


func _ai_flag(ai: Node, method: String, fallback: bool) -> bool:
	if ai != null and ai.has_method(method):
		var v: Variant = ai.call(method)
		if typeof(v) == TYPE_BOOL:
			return bool(v)
	return fallback


## One-line read-out of what the SAVED configuration will actually do (purely local, no
## network). Used under the status badges so degraded mode is explicit, e.g.
## "ACTIVE  ·  DIRECTOR: HEURISTIC  ·  TRANSCRIPTION: OFF  ·  TTS: OFF  ·  MIMIC VOICE ONLY".
func get_mode_summary() -> String:
	var ai: Node = _autoload_node("AIDirector")
	var s: Dictionary = _current_settings()
	var whisper_enabled: bool = _bool_val(s, "whisper_enabled")
	var director_enabled: bool = _bool_val(s, "director_enabled")
	var llm_enabled: bool = _bool_val(s, "llm_enabled")
	var fallback_whisper_ok: bool = _str_val(s, "cloudflare_account_id") != "" and _str_val(s, "cloudflare_api_token") != ""
	var fallback_llm_ok: bool = _str_val(s, "llm_endpoint_url") != "" and _str_val(s, "llm_api_key") != ""
	var whisper_ok: bool = _ai_flag(ai, "is_whisper_configured", fallback_whisper_ok)
	var llm_ok: bool = _ai_flag(ai, "is_llm_configured", fallback_llm_ok)
	var director_txt: String = "DIRECTOR: HEURISTIC"
	if not director_enabled:
		director_txt = "DIRECTOR: OFF"
	elif llm_ok and llm_enabled:
		director_txt = "DIRECTOR: LLM"
	var trans_txt: String = "TRANSCRIPTION: OFF"
	if whisper_ok and whisper_enabled:
		trans_txt = "TRANSCRIPTION: WHISPER"
	elif whisper_ok:
		trans_txt = "TRANSCRIPTION: OFF (SAVED)"
	var provider: String = _str_val(s, "tts_provider")
	var tts_url: String = _str_val(s, "tts_url")
	var tts_key: String = _str_val(s, "tts_api_key")
	var tts_txt: String = "TTS: OFF"
	if provider == "openai":
		if tts_url != "" and tts_key != "":
			tts_txt = "TTS: OPENAI"
		elif tts_url != "" or tts_key != "":
			tts_txt = "TTS: OPENAI (KEY NEEDED)"
	elif provider == "cloudflare":
		var cf_acc: String = _str_val(s, "cloudflare_account_id")
		var cf_tok: String = _str_val(s, "cloudflare_api_token")
		if cf_acc != "" and cf_tok != "":
			tts_txt = "TTS: CLOUDFLARE"
		else:
			tts_txt = "TTS: CLOUDFLARE (KEY NEEDED)"
	elif tts_url != "":
		tts_txt = "TTS: LOCAL HTTP"
	return "ACTIVE  ·  %s  ·  %s  ·  %s  ·  MIMIC VOICE ONLY" % [director_txt, trans_txt, tts_txt]


## Refreshes the three status badges from the SAVED AIDirector settings (what the
## next Whisper / LLM / TTS call will actually use). Unsaved edits do not count
## until SAVE SETTINGS is pressed. Purely local reads; never performs a request.
func _tts_provider_label(provider_id: String) -> String:
	if provider_id == "cloudflare":
		return "cloudflare — Cloudflare Workers AI (Aura-2 TTS)"
	return provider_id


# ---------------------------------------------------------------------------
# Live AI CALL LOG panel (read-only diagnostics; secrets are redacted by AIDirector)
# ---------------------------------------------------------------------------

func _format_ai_config_line(cfg: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	parts.append("host=%s" % ("true" if bool(cfg.get("host", false)) else "false"))
	parts.append("director=%s" % ("true" if bool(cfg.get("director_enabled", false)) else "false"))
	parts.append("llm=%s" % ("true" if bool(cfg.get("llm_enabled", false)) else "false"))
	parts.append("llm_configured=%s" % ("true" if bool(cfg.get("llm_configured", false)) else "false"))
	parts.append("model=%s" % str(cfg.get("llm_model", "")))
	parts.append("endpoint=%s" % str(cfg.get("llm_endpoint", "")))
	parts.append("whisper=%s" % ("true" if bool(cfg.get("whisper_enabled", false)) else "false"))
	parts.append("whisper_configured=%s" % ("true" if bool(cfg.get("whisper_configured", false)) else "false"))
	parts.append("tts=%s" % str(cfg.get("tts_provider", "")))
	parts.append("tts_url=%s" % str(cfg.get("tts_url", "")))
	parts.append("tts_model=%s" % str(cfg.get("tts_model", "")))
	return " ".join(parts)


func _refresh_ai_log_view(jump_to_bottom: bool = false) -> void:
	if _ai_log_text == null:
		return
	var ai: Node = _autoload_node("AIDirector")
	var lines: Array[String] = []
	var cfg_line: String = ""
	var log_path: String = ""
	if ai != null:
		if ai.has_method("get_recent_log"):
			var rv: Variant = ai.call("get_recent_log", AI_LOG_VIEW_LINES)
			if rv is Array:
				for l_v in (rv as Array):
					lines.append(str(l_v))
		if ai.has_method("get_config_summary"):
			var cv: Variant = ai.call("get_config_summary")
			if cv is Dictionary:
				cfg_line = _format_ai_config_line(cv as Dictionary)
		if ai.has_method("get_ai_log_path"):
			log_path = str(ai.call("get_ai_log_path"))
	if _ai_log_path_label != null:
		if _ai_log_path_label.text != log_path:
			_ai_log_path_label.text = log_path
		if _ai_log_path_label.tooltip_text != log_path:
			_ai_log_path_label.tooltip_text = log_path
	var parts: PackedStringArray = PackedStringArray()
	if cfg_line != "":
		parts.append("CONFIG  " + cfg_line)
	if lines.is_empty():
		parts.append("(no AI log entries yet)")
	else:
		for i in range(lines.size()):
			parts.append(lines[i])
	var body: String = "\n".join(parts)
	if body != _ai_log_rendered or _ai_log_text.text != body:
		_ai_log_rendered = body
		_ai_log_text.text = body
	if jump_to_bottom and _ai_log_scroll != null:
		var vbar: VScrollBar = _ai_log_scroll.get_v_scroll_bar()
		if vbar != null:
			_ai_log_scroll.scroll_vertical = int(vbar.max_value)


func _on_ai_log_refresh_pressed() -> void:
	_refresh_ai_log_view(true)


func _on_ai_log_clear_pressed() -> void:
	var ai: Node = _autoload_node("AIDirector")
	if ai != null and ai.has_method("clear_ai_log"):
		ai.call("clear_ai_log")
	_refresh_ai_log_view(true)


func _update_status_badges() -> void:
	if _status_whisper_label == null or _status_llm_label == null or _status_tts_label == null:
		return
	var ai: Node = _autoload_node("AIDirector")
	var s: Dictionary = _current_settings()
	var whisper_enabled: bool = _bool_val(s, "whisper_enabled")
	var director_enabled: bool = _bool_val(s, "director_enabled")
	var llm_enabled: bool = _bool_val(s, "llm_enabled")
	var fallback_whisper_ok: bool = _str_val(s, "cloudflare_account_id") != "" and _str_val(s, "cloudflare_api_token") != ""
	var fallback_llm_ok: bool = _str_val(s, "llm_endpoint_url") != "" and _str_val(s, "llm_api_key") != ""
	var whisper_ok: bool = _ai_flag(ai, "is_whisper_configured", fallback_whisper_ok)
	var llm_ok: bool = _ai_flag(ai, "is_llm_configured", fallback_llm_ok)

	# --- Whisper ---
	if whisper_ok and whisper_enabled:
		_paint_badge(_status_whisper_badge, _status_whisper_label, "WHISPER CONFIGURED", COL_OK,
			"Cloudflare account ID and API token are saved and Whisper is enabled. Gated speech is transcribed on this host; Mimic dialogue stays voice-only (no subtitle or chat text for Mimic lines).")
	elif whisper_ok and not whisper_enabled:
		_paint_badge(_status_whisper_badge, _status_whisper_label, "WHISPER SAVED · DISABLED", COL_WARN,
			"Cloudflare credentials are saved, but 'Whisper enabled' is off. Live speech-to-text is skipped: the heuristic Director runs and Mimic lines remain voice-only (no subtitle text).")
	else:
		_paint_badge(_status_whisper_badge, _status_whisper_label, "WHISPER NOT CONFIGURED", COL_MUTED,
			"No Cloudflare account ID / API token saved. Nothing is uploaded and live transcription is skipped: Mimics fall back to spliced/cached voice clips, and lines without audio stay silent (voice-only; no subtitles are shown for Mimic lines).")

	# --- LLM Director ---
	if not director_enabled:
		_paint_badge(_status_llm_badge, _status_llm_label, "DIRECTOR DISABLED", COL_MUTED,
			"'Director enabled' is off in the saved configuration: Mimics receive no new AI directives. Mimic dialogue is voice-only; no subtitle or chat text is shown for Mimic lines.")
	elif llm_ok and llm_enabled:
		_paint_badge(_status_llm_badge, _status_llm_label, "LLM CONFIGURED", COL_OK,
			"Endpoint and API key are saved and the LLM is enabled. The Director asks this endpoint which Mimic action to take; the line is spoken through the voice pipeline only (voice-only, no subtitle text).")
	elif llm_ok and not llm_enabled:
		_paint_badge(_status_llm_badge, _status_llm_label, "LLM SAVED · HEURISTIC MODE", COL_WARN,
			"LLM credentials are saved, but 'LLM enabled' is off. The built-in heuristic picks lures, ambushes and radio hijacks; Mimic lines are voice-only (no subtitle or chat text).")
	else:
		_paint_badge(_status_llm_badge, _status_llm_label, "LLM NOT CONFIGURED · HEURISTIC", COL_WARN,
			"No endpoint / API key saved. The built-in heuristic line picker runs instead — Mimics still act, and their lines are voice-only (no subtitle or chat text is ever printed for Mimic lines).")

	# --- TTS voice clone ---
	var provider: String = _str_val(s, "tts_provider")
	var tts_url: String = _str_val(s, "tts_url")
	var tts_key: String = _str_val(s, "tts_api_key")
	if provider == "openai":
		if tts_url != "" and tts_key != "":
			_paint_badge(_status_tts_badge, _status_tts_label, "TTS OPENAI CONFIGURED", COL_OK,
				"OpenAI-compatible TTS endpoint and API key are saved. Used only when spliced/cached clips cannot cover a line; if synthesis fails the Mimic has no voice for that line (Mimic dialogue is voice-only, no subtitle/chat text).")
		else:
			_paint_badge(_status_tts_badge, _status_tts_label, "TTS OPENAI · KEY NEEDED", COL_WARN,
				"Provider is openai but the URL or API key is blank. Without them only spliced/cached clips can give the Mimic a voice; there is no subtitle/chat fallback.")
	elif provider == "cloudflare":
		var cf_acc: String = _str_val(s, "cloudflare_account_id")
		var cf_tok: String = _str_val(s, "cloudflare_api_token")
		var cf_model: String = _str_val(s, "tts_model").strip_edges()
		if not cf_model.begins_with("@cf/"):
			cf_model = "@cf/deepgram/aura-2-en"
		if cf_acc != "" and cf_tok != "":
			_paint_badge(_status_tts_badge, _status_tts_label, "TTS CLOUDFLARE CONFIGURED", COL_OK,
				"Cloudflare Workers AI TTS (Aura-2; @cf/deepgram/aura-2-en, model %s) uses the saved Cloudflare account ID and API token. Used only when spliced/cached clips cannot cover a line; if it fails the Mimic has no voice for that line — Mimic dialogue is voice-only, never subtitle/chat text." % cf_model)
		else:
			_paint_badge(_status_tts_badge, _status_tts_label, "TTS CLOUDFLARE · KEY NEEDED", COL_WARN,
				"Provider is cloudflare (Cloudflare Workers AI TTS, Aura-2; @cf/deepgram/aura-2-en, model %s) but the Cloudflare account ID or API token is blank. Without them only spliced/cached clips can give the Mimic a voice; there is no subtitle/chat fallback." % cf_model)
	elif tts_url != "":
		_paint_badge(_status_tts_badge, _status_tts_label, "TTS LOCAL HTTP", COL_ACCENT,
			"Local HTTP TTS endpoint saved (%s). Used only when spliced/cached clips cannot cover a line; if the server is unreachable the probe fails fast (~0.5 s) and the Mimic has no voice for that line — Mimic dialogue is voice-only and never falls back to subtitles/chat text." % tts_url)
	else:
		_paint_badge(_status_tts_badge, _status_tts_label, "TTS NOT CONFIGURED", COL_MUTED,
			"No TTS endpoint saved. Nothing is synthesized: if spliced/cached clips cannot cover a line, the Mimic has no voice for it — Mimic dialogue is voice-only, with no subtitle/chat fallback.")
	if _mode_summary_label != null:
		_mode_summary_label.text = get_mode_summary()


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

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


func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
	return UIArt.box(bg, border, border_w, mini(radius, 3), pad_x, pad_y, false)
