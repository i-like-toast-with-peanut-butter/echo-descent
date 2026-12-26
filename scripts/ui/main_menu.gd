extends Control
## Main menu — primary entry flow (ROADMAP §5.13).
## Callsign/profile, host (GameSession.host_fresh_lobby), join (NetworkManager.join_game),
## Host Settings modal (HostSettingsUI), controls summary. Built entirely in code.

const COL_PANEL := Color(0.045, 0.058, 0.072, 0.92)
const COL_BORDER := Color(0.24, 0.34, 0.40, 0.9)
const COL_ACCENT := Color(0.45, 0.9, 1.0, 1.0)
const COL_TEXT := Color(0.88, 0.93, 0.96, 1.0)
const COL_MUTED := Color(0.56, 0.65, 0.72, 1.0)
const COL_DIM := Color(0.42, 0.50, 0.57, 1.0)
const COL_OK := Color(0.45, 0.95, 0.6, 1.0)
const COL_WARN := Color(1.0, 0.78, 0.35, 1.0)
const COL_DANGER := Color(1.0, 0.35, 0.3, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.45, 1.0)

const ROW_LABEL_WIDTH := 78.0
const CONTROLS: Array = [
	["W A S D", "Move"],
	["Shift", "Sprint (drains stamina)"],
	["Ctrl / C", "Crouch (duck under laser beams)"],
	["F", "Toggle flashlight"],
	["E", "Interact / pick up"],
	["LMB", "Use selected hotbar item"],
	["G", "Drop selected item"],
	["1 – 4", "Select hotbar slot"],
	["V (hold)", "Radio push-to-talk"],
	["Esc", "Pause / release mouse"],
]

var _profile: Dictionary = {}
var _busy: String = ""
var _last_signal_error: String = ""
var _host_settings: Control = null

var _callsign_edit: LineEdit = null
var _id_label: Label = null
var _core_label: Label = null
var _swatch: ColorRect = null
var _suit_label: Label = null
var _host_port: SpinBox = null
var _host_button: Button = null
var _join_ip: LineEdit = null
var _join_port: LineEdit = null
var _join_button: Button = null
var _settings_button: Button = null
var _status_label: Label = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	_connect_network_signals()
	_refresh_profile()
	_set_busy("")
	# Returning to the menu after a lost host / dropped connection: surface the reason.
	var lost: String = _lost_session_reason()
	if lost != "":
		_set_status("Disconnected — %s" % lost, COL_WARN)
	else:
		_set_status("Ready. Choose a callsign, then host or join a descent.", Color(0.72, 0.82, 0.88))


## NetworkManager keeps the last host/join/disconnect reason in get_last_error().
## A fresh main menu with a non-empty error means the player was just disconnected.
func _lost_session_reason() -> String:
	if NetworkManager == null or not NetworkManager.has_method("get_last_error"):
		return ""
	if NetworkManager.is_online():
		return ""
	var err: String = str(NetworkManager.call("get_last_error")).strip_edges()
	if err == "" or err == "unknown error":
		return ""
	return err


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	# Esc aborts a pending client connection attempt while the menu is still interactive.
	if _busy == "join" and event.is_action_pressed("ui_cancel"):
		_cancel_join()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


# ===========================================================================
# Network wiring
# ===========================================================================

func _connect_network_signals() -> void:
	var handlers: Dictionary = {
		"host_failed": "_on_host_failed",
		"join_succeeded": "_on_join_succeeded",
		"join_failed": "_on_join_failed",
		"connection_closed": "_on_connection_closed",
		"profile_updated": "_on_profile_updated",
	}
	for sig_name_v in handlers.keys():
		var sig_name: String = str(sig_name_v)
		if not NetworkManager.has_signal(sig_name):
			continue
		var cb: Callable = Callable(self, str(handlers[sig_name]))
		if not NetworkManager.is_connected(sig_name, cb):
			NetworkManager.connect(sig_name, cb)


func _on_host_failed(reason: String) -> void:
	_last_signal_error = _clean_reason(reason)
	_set_busy("")
	_set_status("Host failed: %s" % _last_signal_error, COL_DANGER)


func _on_join_succeeded() -> void:
	_last_signal_error = ""
	_set_status("Connected — waiting for host…", COL_OK)


func _on_join_failed(reason: String) -> void:
	_last_signal_error = _clean_reason(reason)
	_set_busy("")
	_set_status("Join failed: %s" % _last_signal_error, COL_DANGER)


func _on_connection_closed() -> void:
	_set_busy("")
	if _last_signal_error == "":
		_set_status("Connection closed — disconnected from host.", COL_WARN)
	else:
		_set_status("Disconnected: %s" % _last_signal_error, COL_WARN)


func _on_profile_updated(profile: Dictionary) -> void:
	_refresh_profile(profile)


func _clean_reason(reason: String) -> String:
	var r: String = reason.strip_edges()
	if r == "":
		return "unknown error"
	return r


# ===========================================================================
# Profile / callsign
# ===========================================================================

func _read_profile() -> Dictionary:
	var p: Variant = NetworkManager.get("profile")
	if typeof(p) == TYPE_DICTIONARY:
		return (p as Dictionary).duplicate(true)
	if NetworkManager.has_method("get_local_info"):
		var info: Dictionary = NetworkManager.get_local_info()
		if not info.is_empty():
			return info.duplicate(true)
	return {}


func _refresh_profile(profile_override: Variant = null) -> void:
	if typeof(profile_override) == TYPE_DICTIONARY:
		_profile = (profile_override as Dictionary).duplicate(true)
	else:
		_profile = _read_profile()
	if _callsign_edit == null:
		return
	var display_name: String = str(_profile.get("name", "")).strip_edges()
	if display_name == "":
		display_name = "Operator"
	if not _callsign_edit.has_focus() and _callsign_edit.text != display_name:
		_callsign_edit.text = display_name
	var uuid: String = str(_profile.get("uuid", ""))
	var prefix: String = "--------"
	if uuid.length() >= 8:
		prefix = uuid.substr(0, 8).to_upper()
	elif uuid.length() > 0:
		prefix = uuid.to_upper()
	_id_label.text = "ID  %s" % prefix
	var core: int = 0
	var core_v: Variant = _profile.get("core_data", 0)
	if typeof(core_v) == TYPE_INT or typeof(core_v) == TYPE_FLOAT:
		core = int(core_v)
	if NetworkManager.has_method("get_core_data"):
		var c2: Variant = NetworkManager.call("get_core_data")
		if typeof(c2) == TYPE_INT or typeof(c2) == TYPE_FLOAT:
			core = int(c2)
	_core_label.text = "CORE DATA  %d" % core
	var suit_color: Color = Color(0.3, 0.62, 0.85, 1.0)
	var col_v: Variant = _profile.get("suit_color", null)
	if typeof(col_v) == TYPE_COLOR:
		suit_color = col_v as Color
	elif typeof(col_v) == TYPE_STRING:
		suit_color = Color.from_string(str(col_v), suit_color)
	_swatch.color = suit_color
	var visor: String = str(_profile.get("visor", "standard")).strip_edges()
	if visor == "":
		visor = "standard"
	_suit_label.text = "SUIT  #%s  ·  VISOR  %s" % [suit_color.to_html(false).to_upper(), visor.to_upper()]


func _apply_callsign() -> String:
	if _callsign_edit == null:
		return "Operator"
	var new_name: String = _callsign_edit.text.strip_edges()
	while new_name.length() > 0 and new_name.find("  ") >= 0:
		new_name = new_name.replace("  ", " ")
	if new_name.length() > 20:
		new_name = new_name.substr(0, 20).strip_edges()
	if new_name == "":
		new_name = "Operator"
	if _callsign_edit.text != new_name:
		_callsign_edit.text = new_name
	var current: String = str(_profile.get("name", ""))
	if new_name != current and NetworkManager.has_method("update_profile"):
		NetworkManager.update_profile({"name": new_name})
		_profile["name"] = new_name
	return new_name


func _on_callsign_submitted(_text: String) -> void:
	_apply_callsign()
	_refresh_profile()


func _on_callsign_focus_exited() -> void:
	_apply_callsign()


# ===========================================================================
# Host / Join actions
# ===========================================================================

func _on_host_pressed() -> void:
	if _busy != "":
		return
	_apply_callsign()
	var port: int = int(_host_port.value)
	if port < 1024 or port > 65535:
		_set_status("Choose a host port between 1024 and 65535.", COL_DANGER)
		return
	_last_signal_error = ""
	_set_busy("host")
	_set_status("Opening UDP port %d and preparing the Surface Hub…" % port, COL_ACCENT)
	var ok_v: Variant = false
	if GameSession.has_method("host_fresh_lobby"):
		ok_v = GameSession.host_fresh_lobby(port)
	var ok: bool = typeof(ok_v) == TYPE_BOOL and bool(ok_v)
	if not ok:
		_set_busy("")
		if _last_signal_error != "":
			_set_status("Host failed: %s" % _last_signal_error, COL_DANGER)
		else:
			_set_status("Host failed — port %d may already be in use. Try another port." % port, COL_DANGER)


func _on_join_pressed() -> void:
	# While connecting, the Join button doubles as CANCEL CONNECTION.
	if _busy == "join":
		_cancel_join()
		return
	if _busy != "":
		return
	_apply_callsign()
	var ip: String = _join_ip.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
		_join_ip.text = ip
	var port: int = _parse_port(_join_port.text)
	if port < 0:
		_set_status("Enter a valid port (1–65535) to join.", COL_DANGER)
		return
	_last_signal_error = ""
	_set_busy("join")
	_set_status("Connecting to %s:%d…" % [ip, port], COL_ACCENT)
	var ok_v: Variant = false
	if NetworkManager.has_method("join_game"):
		ok_v = NetworkManager.join_game(ip, port)
	var ok: bool = typeof(ok_v) == TYPE_BOOL and bool(ok_v)
	if not ok:
		_set_busy("")
		if _last_signal_error != "":
			_set_status("Join failed: %s" % _last_signal_error, COL_DANGER)
		else:
			_set_status("Could not connect to %s:%d — check the address and that the host is running." % [ip, port], COL_DANGER)


func _cancel_join() -> void:
	# leave_game() while NetworkManager is still "connecting" simply tears the attempt down.
	if NetworkManager.has_method("leave_game"):
		NetworkManager.call("leave_game")
	_last_signal_error = ""
	_set_busy("")
	_set_status("Connection cancelled. You can host or join again.", COL_WARN)


func _on_join_ip_submitted(_text: String) -> void:
	_join_port.grab_focus()


func _on_join_port_submitted(_text: String) -> void:
	_on_join_pressed()


func _parse_port(text: String) -> int:
	var s: String = text.strip_edges()
	if not s.is_valid_int():
		return -1
	var p: int = s.to_int()
	if p < 1 or p > 65535:
		return -1
	return p


func _set_busy(mode: String) -> void:
	_busy = mode
	var free: bool = mode == ""
	if _host_button != null:
		_host_button.disabled = not free
		_host_button.text = "HOSTING…" if mode == "host" else "HOST GAME"
	if _join_button != null:
		# While connecting the Join button stays clickable and becomes CANCEL CONNECTION.
		_join_button.disabled = (mode == "host")
		if mode == "join":
			_join_button.text = "CANCEL CONNECTION"
			_join_button.tooltip_text = "Abort the connection attempt and stay in the main menu (Esc)."
			_apply_button_kind(_join_button, "danger")
		else:
			_join_button.text = "JOIN GAME"
			_join_button.tooltip_text = "Connect to the host. You will enter when the host starts or syncs the scene."
			_apply_button_kind(_join_button, "secondary")
	if _settings_button != null:
		_settings_button.disabled = not free
	if _host_port != null:
		_host_port.editable = free
	if _join_ip != null:
		_join_ip.editable = free
	if _join_port != null:
		_join_port.editable = free


func _set_status(text: String, color: Color) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)


# ===========================================================================
# Host settings modal
# ===========================================================================

func _on_host_settings_pressed() -> void:
	if _busy != "":
		return
	if _callsign_edit != null:
		_callsign_edit.release_focus()
	if _join_ip != null:
		_join_ip.release_focus()
	if _join_port != null:
		_join_port.release_focus()
	if _host_settings == null or not is_instance_valid(_host_settings):
		if not ResourceLoader.exists("res://scripts/ui/host_settings_ui.gd"):
			_set_status("Host settings panel is unavailable.", COL_DANGER)
			return
		var script_res: Resource = load("res://scripts/ui/host_settings_ui.gd")
		if script_res == null:
			_set_status("Host settings panel failed to load.", COL_DANGER)
			return
		var inst: Variant = script_res.new()
		if inst == null or not (inst is Control):
			_set_status("Host settings panel failed to load.", COL_DANGER)
			return
		_host_settings = inst as Control
		_host_settings.name = "HostSettingsUI"
		if _host_settings.has_signal("closed"):
			_host_settings.connect("closed", Callable(self, "_on_host_settings_closed"))
		add_child(_host_settings)
	if _host_settings.has_method("open_panel"):
		_host_settings.call("open_panel")
	else:
		_host_settings.visible = true


func _on_host_settings_closed() -> void:
	_refresh_profile()


# ===========================================================================
# UI construction
# ===========================================================================

func _build_ui() -> void:
	var backdrop := MenuBackdrop.new()
	backdrop.name = "Backdrop"
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.name = "PageMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var page := VBoxContainer.new()
	page.name = "Page"
	page.add_theme_constant_override("separation", 12)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(page)

	# --- Title block ---
	var title_row := HBoxContainer.new()
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(title_row)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", -2)
	title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_col)
	var title := _label("ECHO DESCENT", 62, Color(0.9, 0.98, 1.0, 1.0))
	title.name = "Title"
	title.add_theme_color_override("font_shadow_color", Color(0.3, 0.85, 1.0, 0.42))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	title.add_theme_constant_override("shadow_outline_size", 18)
	title_col.add_child(title)
	var subtitle := _label("8-PLAYER CO-OP HORROR ROGUELITE", 16, Color(0.62, 0.80, 0.88, 1.0))
	subtitle.name = "Subtitle"
	title_col.add_child(subtitle)
	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_spacer)
	var version_label := _label("v%s  ·  GODOT 4.3  ·  HOST-AUTHORITATIVE CO-OP" % GameConfig.VERSION, 11, COL_DIM)
	version_label.name = "VersionLabel"
	version_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	title_row.add_child(version_label)

	# --- Body columns ---
	var body := HBoxContainer.new()
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(body)

	var left_col := VBoxContainer.new()
	left_col.name = "LeftColumn"
	left_col.custom_minimum_size = Vector2(444, 0)
	left_col.add_theme_constant_override("separation", 12)
	left_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(left_col)
	left_col.add_child(_build_operator_panel())
	left_col.add_child(_build_host_panel())
	left_col.add_child(_build_join_panel())

	var mid_spacer := Control.new()
	mid_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(mid_spacer)

	var right_col := VBoxContainer.new()
	right_col.name = "RightColumn"
	right_col.custom_minimum_size = Vector2(392, 0)
	right_col.add_theme_constant_override("separation", 12)
	right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(right_col)
	var controls_panel := _build_controls_panel()
	controls_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(controls_panel)

	_settings_button = _make_button("HOST SETTINGS  ·  AI DIRECTOR / WHISPER / TTS", "secondary", 13)
	_settings_button.name = "HostSettingsButton"
	_settings_button.custom_minimum_size = Vector2(0, 42)
	_settings_button.tooltip_text = "Configure the host-only AI stack. Keys are stored locally on this machine."
	_settings_button.pressed.connect(_on_host_settings_pressed)
	right_col.add_child(_settings_button)

	var tip := _label("Host runs AI & transcription. Clients only need the game.", 12, COL_MUTED, true)
	tip.name = "FooterTip"
	right_col.add_child(tip)

	# --- Status footer ---
	var footer := PanelContainer.new()
	footer.name = "StatusFooter"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.04, 0.052, 0.88), COL_BORDER, 1, 6, 14, 7))
	page.add_child(footer)
	_status_label = _label("", 13, COL_TEXT, true)
	_status_label.name = "StatusLabel"
	footer.add_child(_status_label)


func _build_operator_panel() -> PanelContainer:
	var panel := _make_panel("OperatorPanel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	head.add_child(_label("OPERATOR", 15, COL_ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	_id_label = _label("ID  --------", 11, COL_MUTED)
	_id_label.name = "IdLabel"
	head.add_child(_id_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var cs_label := _label("CALLSIGN", 11, COL_MUTED)
	cs_label.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, 0)
	cs_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cs_label)
	_callsign_edit = LineEdit.new()
	_callsign_edit.name = "CallsignEdit"
	_callsign_edit.placeholder_text = "Operator"
	_callsign_edit.max_length = 20
	_callsign_edit.text = "Operator"
	_callsign_edit.custom_minimum_size = Vector2(0, 34)
	_callsign_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_callsign_edit.select_all_on_focus = true
	_callsign_edit.tooltip_text = "Your callsign on the roster (max 20 characters). Saved to your profile."
	_style_line_edit(_callsign_edit)
	_callsign_edit.text_submitted.connect(_on_callsign_submitted)
	_callsign_edit.focus_exited.connect(_on_callsign_focus_exited)
	row.add_child(_callsign_edit)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 10)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(meta_row)
	_swatch = ColorRect.new()
	_swatch.name = "SuitSwatch"
	_swatch.color = Color(0.3, 0.62, 0.85, 1.0)
	_swatch.custom_minimum_size = Vector2(20, 20)
	_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta_row.add_child(_swatch)
	_suit_label = _label("SUIT  #4D9ED9  ·  VISOR  STANDARD", 11, COL_MUTED)
	_suit_label.name = "SuitLabel"
	_suit_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_suit_label)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta_row.add_child(sp2)
	_core_label = _label("CORE DATA  0", 12, COL_GOLD)
	_core_label.name = "CoreDataLabel"
	_core_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_core_label)

	var hint := _label("Change suit color and visor at the Locker Terminal in the hub. Core Data is spent on permanent perks.", 11, COL_DIM, true)
	box.add_child(hint)
	return panel


func _build_host_panel() -> PanelContainer:
	var panel := _make_panel("HostPanel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	head.add_child(_label("HOST DESCENT", 15, COL_ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("UP TO 8 OPERATORS", 10, COL_DIM))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var port_label := _label("UDP PORT", 11, COL_MUTED)
	port_label.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, 0)
	port_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(port_label)
	_host_port = SpinBox.new()
	_host_port.name = "HostPortSpin"
	_host_port.min_value = 1024
	_host_port.max_value = 65535
	_host_port.step = 1
	_host_port.rounded = true
	_host_port.value = float(GameConfig.DEFAULT_PORT)
	_host_port.custom_minimum_size = Vector2(116, 34)
	_host_port.tooltip_text = "UDP port to host on. Default %d." % GameConfig.DEFAULT_PORT
	_style_spinbox(_host_port)
	row.add_child(_host_port)
	_host_button = _make_button("HOST GAME", "primary", 14)
	_host_button.name = "HostButton"
	_host_button.custom_minimum_size = Vector2(0, 38)
	_host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_button.tooltip_text = "Open a lobby as host and enter the Surface Command Hub."
	_host_button.pressed.connect(_on_host_pressed)
	row.add_child(_host_button)

	var hint := _label("You run the lobby, AI Director and saves. Forward UDP %d on your router for players outside your network." % GameConfig.DEFAULT_PORT, 11, COL_DIM, true)
	box.add_child(hint)
	return panel


func _build_join_panel() -> PanelContainer:
	var panel := _make_panel("JoinPanel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	head.add_child(_label("JOIN DESCENT", 15, COL_ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("CLIENT", 10, COL_DIM))

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	row1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row1)
	var ip_label := _label("HOST IP", 11, COL_MUTED)
	ip_label.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, 0)
	ip_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row1.add_child(ip_label)
	_join_ip = LineEdit.new()
	_join_ip.name = "JoinIpEdit"
	_join_ip.placeholder_text = "127.0.0.1"
	_join_ip.text = "127.0.0.1"
	_join_ip.max_length = 64
	_join_ip.custom_minimum_size = Vector2(0, 34)
	_join_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_ip.select_all_on_focus = true
	_join_ip.tooltip_text = "Host's IP address or hostname (LAN or forwarded public IP)."
	_style_line_edit(_join_ip)
	_join_ip.text_submitted.connect(_on_join_ip_submitted)
	row1.add_child(_join_ip)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row2)
	var port_label := _label("PORT", 11, COL_MUTED)
	port_label.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, 0)
	port_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row2.add_child(port_label)
	_join_port = LineEdit.new()
	_join_port.name = "JoinPortEdit"
	_join_port.placeholder_text = str(GameConfig.DEFAULT_PORT)
	_join_port.text = str(GameConfig.DEFAULT_PORT)
	_join_port.max_length = 5
	_join_port.custom_minimum_size = Vector2(96, 34)
	_join_port.tooltip_text = "Host's UDP port (default %d)." % GameConfig.DEFAULT_PORT
	_style_line_edit(_join_port)
	_join_port.text_submitted.connect(_on_join_port_submitted)
	row2.add_child(_join_port)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row2.add_child(sp2)
	_join_button = _make_button("JOIN GAME", "secondary", 14)
	_join_button.name = "JoinButton"
	_join_button.custom_minimum_size = Vector2(168, 38)
	_join_button.tooltip_text = "Connect to the host. You will enter when the host starts or syncs the scene."
	_join_button.pressed.connect(_on_join_pressed)
	row2.add_child(_join_button)

	var hint := _label("Clients need no API keys. Once connected, wait — the host moves everyone into the run.", 11, COL_DIM, true)
	box.add_child(hint)
	return panel


func _build_controls_panel() -> PanelContainer:
	var panel := _make_panel("ControlsPanel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	head.add_child(_label("CONTROLS", 15, COL_ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("KEYBOARD + MOUSE", 10, COL_DIM))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 5)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	for pair in CONTROLS:
		var entry: Array = pair as Array
		var key_label := _label(str(entry[0]), 12, Color(0.62, 0.93, 1.0, 1.0))
		key_label.custom_minimum_size = Vector2(96, 0)
		grid.add_child(key_label)
		var action_label := _label(str(entry[1]), 12, Color(0.80, 0.86, 0.90, 1.0), true)
		action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(action_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(spacer)

	var notes_title := _label("FIELD NOTES", 11, COL_ACCENT)
	box.add_child(notes_title)
	var notes: Array[String] = [
		"Sprinting makes noise. Listeners are blind — not deaf.",
		"Crouch under laser tripwires. Never sprint through a dark doorway.",
		"Dead operators still have a voice. The Mimic knows how to use it.",
	]
	for note in notes:
		var note_row := HBoxContainer.new()
		note_row.add_theme_constant_override("separation", 8)
		note_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bullet := _label("•", 11, Color(0.56, 0.65, 0.72, 1.0))
		bullet.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		note_row.add_child(bullet)
		note_row.add_child(_label(note, 11, COL_MUTED, true))
		box.add_child(note_row)

	var rule := ColorRect.new()
	rule.color = Color(0.24, 0.34, 0.40, 0.45)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)
	var tagline := _label("Trust the flashlight. Doubt the voice on the radio.", 12, Color(0.72, 0.62, 0.86, 1.0), true)
	box.add_child(tagline)
	return panel


# ===========================================================================
# Widget helpers
# ===========================================================================

func _make_panel(panel_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 7, 16, 12))
	return panel


## kind: "primary" (cyan call-to-action), "secondary" (neutral) or "danger" (abort / destructive).
func _make_button(text: String, kind: String, font_size: int = 13) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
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
	var hover_border: Color = COL_ACCENT
	var fg: Color = COL_TEXT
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
		hover_border = Color(1.0, 0.55, 0.5, 1.0)
		fg = Color(1.0, 0.92, 0.9, 1.0)
	b.add_theme_stylebox_override("normal", _sb(bg, border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("hover", _sb(hover, hover_border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("pressed", _sb(press, hover_border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("focus", _sb(bg, border, 1, 5, 16, 8))
	b.add_theme_stylebox_override("disabled", _sb(Color(0.07, 0.085, 0.10, 0.72), Color(0.20, 0.25, 0.29, 0.7), 1, 5, 16, 8))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_hover_pressed_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.52, 0.58, 0.85))


func _style_line_edit(edit: LineEdit) -> void:
	edit.add_theme_stylebox_override("normal", _sb(Color(0.03, 0.04, 0.052, 0.98), Color(0.24, 0.32, 0.38, 0.95), 1, 4, 10, 6))
	edit.add_theme_stylebox_override("focus", _sb(Color(0.04, 0.055, 0.07, 1.0), COL_ACCENT, 1, 4, 10, 6))
	edit.add_theme_stylebox_override("read_only", _sb(Color(0.03, 0.04, 0.052, 0.65), Color(0.18, 0.24, 0.28, 0.8), 1, 4, 10, 6))
	edit.add_theme_color_override("font_color", COL_TEXT)
	edit.add_theme_color_override("font_placeholder_color", Color(0.42, 0.50, 0.57, 0.8))
	edit.add_theme_color_override("caret_color", COL_ACCENT)
	edit.add_theme_color_override("selection_color", Color(0.2, 0.55, 0.7, 0.55))
	edit.add_theme_font_size_override("font_size", 14)


func _style_spinbox(spin: SpinBox) -> void:
	spin.add_theme_font_size_override("font_size", 14)
	var le: LineEdit = spin.get_line_edit()
	if le != null:
		_style_line_edit(le)
		le.alignment = HORIZONTAL_ALIGNMENT_CENTER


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


# ===========================================================================
# Animated atmospheric backdrop (pure _draw, no assets)
# ===========================================================================

class MenuBackdrop extends Control:
	var _time: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 8.0 or h < 8.0:
			return
		# Base vertical gradient.
		var top := Color(0.030, 0.052, 0.075, 1.0)
		var bottom := Color(0.010, 0.014, 0.020, 1.0)
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([top, top, bottom, bottom])
		)
		# Focal glow: the echo source (sonar / elevator shaft), centered in the open gap.
		var c := Vector2(w * 0.52, h * 0.47)
		var pulse: float = 0.5 + 0.5 * sin(_time * 0.9)
		for i in range(16):
			var t: float = float(i) / 15.0
			var r: float = lerpf(440.0, 26.0, t)
			var a: float = 0.016 + 0.020 * t + 0.010 * pulse * t
			draw_circle(c, r, Color(0.10, 0.38, 0.50, a))
		draw_circle(c, 24.0, Color(0.02, 0.05, 0.07, 0.85))
		draw_circle(c, 8.0 + 1.5 * pulse, Color(0.45, 0.9, 1.0, 0.42 + 0.22 * pulse))
		# Static guide rings.
		var guide_rings: Array[float] = [110.0, 205.0, 310.0, 420.0]
		for rr in guide_rings:
			draw_arc(c, rr, 0.0, TAU, 96, Color(0.45, 0.9, 1.0, 0.055), 1.0, true)
		# Expanding echo pulses.
		for k in range(6):
			var phase: float = fposmod(_time * 0.085 + float(k) / 6.0, 1.0)
			var radius: float = 34.0 + phase * 540.0
			var alpha: float = pow(1.0 - phase, 1.7) * 0.30
			draw_arc(c, radius, 0.0, TAU, 128, Color(0.45, 0.9, 1.0, alpha), 1.6, true)
		# Bearing ticks orbiting the source.
		for k in range(24):
			var ang: float = TAU * float(k) / 24.0 + _time * 0.03
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(c + dir * 62.0, c + dir * 74.0, Color(0.45, 0.9, 1.0, 0.15), 1.0, true)
		# Subtle scanlines.
		var y: float = 0.0
		while y < h:
			draw_line(Vector2(0.0, y), Vector2(w, y), Color(0.0, 0.0, 0.0, 0.05), 1.0)
			y += 4.0
		# Left-side readability gradient.
		var shade := Color(0.008, 0.012, 0.018, 0.78)
		var clear := Color(0.008, 0.012, 0.018, 0.0)
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w * 0.56, 0), Vector2(w * 0.56, h), Vector2(0, h)]),
			PackedColorArray([shade, clear, clear, shade])
		)
		# Bottom vignette.
		var bottom_shade := Color(0.0, 0.0, 0.0, 0.42)
		draw_polygon(
			PackedVector2Array([Vector2(0, h * 0.82), Vector2(w, h * 0.82), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([clear, clear, bottom_shade, bottom_shade])
		)
