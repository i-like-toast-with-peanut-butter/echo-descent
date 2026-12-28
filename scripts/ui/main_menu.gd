extends Control
## Main menu — primary entry flow (ROADMAP §5.13).
## Callsign/profile, host (GameSession.host_fresh_lobby), join (NetworkManager.join_game),
## Host Settings modal (HostSettingsUI), controls summary. Built entirely in code.

# Bunker palette (ART_DIRECTION §2.4 via UIArt / ArtTheme): graphite-green plates,
# worn steel borders, bone text, muted amber primary, rust danger, moss success, CRT teal accents.
const COL_PANEL := Color(0.094, 0.106, 0.090, 0.94)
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
const COL_STATUS_IDLE := Color(0.78, 0.76, 0.68, 1.0)

const ROW_LABEL_WIDTH := 78.0
const CONTROLS: Array = [
	["W A S D", "Move"],
	["Shift", "Sprint (drains stamina)"],
	["Ctrl / C", "Crouch (duck under laser beams)"],
	["F", "Toggle chest lamp"],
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
var _tailnet_hint_label: Label = null
var _settings_button: Button = null
var _audio_settings_button: Button = null
var _settings_overlay: Control = null
var _settings_frame: PanelContainer = null
var _settings_menu: SettingsMenu = null
var _replay_button: Button = null
var _status_label: Label = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Analog bunker terminal theme (ArtTheme when present, inherited by every child below).
	UIArt.apply_theme(self)
	_build_ui()
	_connect_network_signals()
	_connect_intro_signal()
	_refresh_profile()
	_set_busy("")
	# Friend-only Tailscale launcher: prefill the join fields (and host port) when the
	# private tailnet host config was passed on the command line (via NetworkManager).
	_apply_tailnet_prefill()
	# Returning to the menu after a lost host / dropped connection: surface the reason.
	var lost: String = _lost_session_reason()
	if lost != "":
		_set_status("Disconnected — %s" % lost, COL_WARN)
	else:
		_set_status("Ready. Choose a callsign, then host or join a descent.", COL_STATUS_IDLE)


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
	# Esc closes the audio & input settings overlay first.
	if is_settings_open() and event.is_action_pressed("ui_cancel"):
		close_settings()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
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
	var chassis_v: Variant = _profile.get("chassis", "recon")
	var chassis_id: String = str(chassis_v) if chassis_v != null else "recon"
	if chassis_id.strip_edges() == "":
		chassis_id = "recon"
	_suit_label.text = "CHASSIS %s  ·  FACE %s  ·  PAINT #%s" % [_chassis_short(chassis_id), visor.to_upper(), suit_color.to_html(false).to_upper()]
	_suit_label.tooltip_text = "Autonomous recon unit: %s chassis, %s face/optics, paint #%s. Copied exactly by Mimics." % [_chassis_short(chassis_id).capitalize(), visor.capitalize(), suit_color.to_html(false).to_upper()]
	_refresh_replay_button()


func _chassis_short(chassis_id: String) -> String:
	var cid: String = chassis_id.strip_edges().to_lower()
	if cid == "":
		cid = "recon"
	return cid.to_upper()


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
		UIArt.play_ui_sfx(self, "ui_error")
		return
	_last_signal_error = ""
	_set_busy("host")
	_set_status("Opening UDP %d + requesting UPnP port mapping…" % port, COL_ACCENT)
	# Lobby opens straight into the Hub (scene swap can free this menu inside the call):
	# capture the persistent root first so the confirm cue survives the transition.
	var audio_root: Node = get_tree().root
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
		UIArt.play_ui_sfx(self if is_inside_tree() else audio_root, "ui_error")
	else:
		UIArt.play_ui_sfx(audio_root, "ui_confirm")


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
		UIArt.play_ui_sfx(self, "ui_error")
		return
	_last_signal_error = ""
	_set_busy("join")
	_set_status("Connecting to %s:%d…" % [ip, port], COL_ACCENT)
	var audio_root: Node = get_tree().root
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
		UIArt.play_ui_sfx(self if is_inside_tree() else audio_root, "ui_error")
	else:
		UIArt.play_ui_sfx(audio_root, "ui_confirm")


func _cancel_join() -> void:
	# leave_game() while NetworkManager is still "connecting" simply tears the attempt down.
	UIArt.play_ui_sfx(self, "ui_click")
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
			_apply_button_kind(_join_button, "success")
	if _settings_button != null:
		_settings_button.disabled = not free
	if _host_port != null:
		_host_port.editable = free
	if _join_ip != null:
		_join_ip.editable = free
	if _join_port != null:
		_join_port.editable = free
	_refresh_replay_button()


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
	_refresh_replay_button()


# ===========================================================================
# Audio & input settings overlay (sound levels / microphone / mouse look)
# ===========================================================================

func is_settings_open() -> bool:
	return _settings_overlay != null and is_instance_valid(_settings_overlay) and _settings_overlay.visible


## Opens the modal audio & input overlay above every other menu element.
func open_settings() -> void:
	_ensure_settings_overlay()
	if _callsign_edit != null:
		_callsign_edit.release_focus()
	if _join_ip != null:
		_join_ip.release_focus()
	if _join_port != null:
		_join_port.release_focus()
	if _settings_overlay.get_parent() == self:
		move_child(_settings_overlay, get_child_count() - 1)
	if _settings_menu != null:
		_settings_menu.refresh_from_manager()
	_settings_overlay.visible = true


func close_settings() -> void:
	if _settings_overlay != null and is_instance_valid(_settings_overlay):
		_settings_overlay.visible = false


func get_settings_menu() -> SettingsMenu:
	_ensure_settings_overlay()
	return _settings_menu


func _on_audio_settings_pressed() -> void:
	if is_settings_open():
		close_settings()
	else:
		open_settings()


func _on_settings_closed() -> void:
	close_settings()


func _ensure_settings_overlay() -> void:
	if _settings_overlay != null and is_instance_valid(_settings_overlay):
		return
	_settings_overlay = Control.new()
	_settings_overlay.name = "SettingsOverlay"
	_settings_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_overlay.visible = false
	_settings_overlay.z_index = 60
	add_child(_settings_overlay)
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.name = "SettingsDim"
	dim.color = Color(0.012, 0.016, 0.014, 0.86)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.name = "SettingsCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_settings_frame = PanelContainer.new()
	_settings_frame.name = "SettingsFrame"
	_settings_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_frame.custom_minimum_size = Vector2(660, 0)
	UIArt.style_crt_screen(_settings_frame, "dialog", 0.08, 5)
	center.add_child(_settings_frame)

	var box := VBoxContainer.new()
	box.name = "SettingsBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	_settings_frame.add_child(box)

	var header_row := HBoxContainer.new()
	header_row.name = "SettingsHeaderRow"
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	header_row.add_theme_constant_override("separation", 10)
	box.add_child(header_row)
	header_row.add_child(UIArt.icon_rect("terminal", 16.0, COL_ACCENT))
	var title := _label("AUDIO & INPUT SETTINGS", 22, COL_ACCENT, false, "display_bold")
	title.name = "SettingsTitle"
	header_row.add_child(title)
	var osd := _label("● CH 08  ·  AUDIO", 10, Color(0.50, 0.62, 0.55, 0.60), false, "mono")
	osd.name = "SettingsOsdLabel"
	osd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(osd)

	var rule := ColorRect.new()
	rule.color = Color(0.290, 0.306, 0.267, 0.70)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)

	_settings_menu = SettingsMenu.new()
	_settings_menu.name = "SettingsMenu"
	_settings_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_menu.closed.connect(_on_settings_closed)
	box.add_child(_settings_menu)


# ===========================================================================
# Replay intro (subtle ghost button in the status footer)
# ===========================================================================

## The IntroCutscene autoload, or null when it is not registered (button stays hidden).
func _intro_cutscene() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var n: Node = tree.root.get_node_or_null("IntroCutscene")
	if n != null and n.has_method("play_intro"):
		return n
	return null


## Visible only after the intro has been seen, when the menu is idle (no host/join in
## progress, not online as a client), the host-settings modal is closed and the autoload
## exists. Kept subtle and in the footer row so the 1280x720 layout never shifts.
func _refresh_replay_button() -> void:
	if _replay_button == null:
		return
	_replay_button.visible = _can_replay_intro()
	if _replay_button.visible:
		_replay_button.disabled = false


func _can_replay_intro() -> bool:
	if _busy != "":
		return false
	if _host_settings != null and is_instance_valid(_host_settings) and _host_settings.visible:
		return false
	if NetworkManager != null and NetworkManager.has_method("is_online"):
		var on_v: Variant = NetworkManager.call("is_online")
		if typeof(on_v) == TYPE_BOOL and bool(on_v):
			return false
	if NetworkManager == null or not NetworkManager.has_method("has_seen_intro"):
		return false
	var seen_v: Variant = NetworkManager.call("has_seen_intro")
	if not (typeof(seen_v) == TYPE_BOOL and bool(seen_v)):
		return false
	return _intro_cutscene() != null


func _connect_intro_signal() -> void:
	var cut: Node = _intro_cutscene()
	if cut == null or not cut.has_signal("intro_finished"):
		return
	var cb: Callable = Callable(self, "_on_intro_finished")
	if not cut.is_connected("intro_finished", cb):
		cut.connect("intro_finished", cb)


func _on_intro_finished(_entered_hub: bool) -> void:
	# e.g. host failed after a replay and we fell back to the menu: show the button again.
	_refresh_profile()
	_refresh_replay_button()


func _on_replay_intro_pressed() -> void:
	if _busy != "":
		return
	var cut: Node = _intro_cutscene()
	if cut == null:
		_refresh_replay_button()
		return
	if cut.has_method("is_playing"):
		var pv: Variant = cut.call("is_playing")
		if typeof(pv) == TYPE_BOOL and bool(pv):
			return
	if _callsign_edit != null:
		_callsign_edit.release_focus()
	if _join_ip != null:
		_join_ip.release_focus()
	if _join_port != null:
		_join_port.release_focus()
	cut.call("play_intro", true, true)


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

	# --- Title block: stencilled bunker-crest logo + industrial heading ---
	var title_row := HBoxContainer.new()
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_theme_constant_override("separation", 14)
	page.add_child(title_row)
	var logo: TextureRect = UIArt.icon_rect("footer_logo", 62.0, Color(0.86, 0.83, 0.74, 1.0))
	logo.name = "TitleLogo"
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(logo)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", -4)
	title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_col)
	var title := _label("ECHO DESCENT", 60, Color(0.870, 0.846, 0.760, 1.0), false, "display_bold")
	title.name = "Title"
	# Worn amber underglow instead of neon: soft dark outline + faint lamp bleed.
	title.add_theme_color_override("font_shadow_color", Color(0.42, 0.26, 0.08, 0.55))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 3)
	title.add_theme_constant_override("shadow_outline_size", 14)
	title_col.add_child(title)
	var subtitle := _label("AUTONOMOUS RECON UNITS  ·  8-UNIT CO-OP HORROR ROGUELITE", 14, COL_TEAL, false, "mono")
	subtitle.name = "Subtitle"
	title_col.add_child(subtitle)
	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_spacer)
	var version_label := _label("v%s  ·  BUNKER TERMINAL 07  ·  HOST-AUTHORITATIVE CO-OP" % GameConfig.VERSION, 11, COL_DIM, false, "mono")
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

	_settings_button = _make_button("HOST SETTINGS  ·  AI DIRECTOR / WHISPER / TTS", "ghost", 13)
	_settings_button.name = "HostSettingsButton"
	_settings_button.icon = UIArt.icon("terminal")
	if _settings_button.icon != null:
		_settings_button.add_theme_constant_override("icon_max_width", 20)
	_settings_button.custom_minimum_size = Vector2(0, 42)
	_settings_button.tooltip_text = "Configure the host-only AI stack. Keys are stored locally on this machine."
	_settings_button.pressed.connect(_on_host_settings_pressed)
	right_col.add_child(_settings_button)

	_audio_settings_button = _make_button("AUDIO & INPUT SETTINGS", "ghost", 12)
	_audio_settings_button.name = "AudioSettingsButton"
	_audio_settings_button.icon = UIArt.icon("terminal")
	if _audio_settings_button.icon != null:
		_audio_settings_button.add_theme_constant_override("icon_max_width", 18)
	_audio_settings_button.custom_minimum_size = Vector2(0, 36)
	_audio_settings_button.tooltip_text = "Adjust sound levels, microphone gain and sensitivity, and mouse look."
	_audio_settings_button.pressed.connect(_on_audio_settings_pressed)
	right_col.add_child(_audio_settings_button)

	var tip := _label("Host runs AI & transcription. Clients only need the game.", 12, COL_MUTED, true)
	tip.name = "FooterTip"
	right_col.add_child(tip)

	# --- Status footer (terminal read-out line on a thin CRT glass strip) ---
	var footer := PanelContainer.new()
	footer.name = "StatusFooter"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIArt.style_crt_screen(footer, "hud", 0.06, 3)
	page.add_child(footer)
	var footer_row := HBoxContainer.new()
	footer_row.name = "FooterRow"
	footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_theme_constant_override("separation", 12)
	footer.add_child(footer_row)
	_status_label = _label("", 13, COL_TEXT, true, "mono")
	_status_label.name = "StatusLabel"
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer_row.add_child(_status_label)
	# Subtle ghost "REPLAY INTRO" (seen-intro + idle + autoload registered only).
	_replay_button = _make_button("REPLAY INTRO", "ghost", 11)
	_replay_button.name = "ReplayIntroButton"
	_replay_button.tooltip_text = "Replay the Surface Command recovery prologue. Skippable at any time with Space, Enter, Esc or click."
	_replay_button.custom_minimum_size = Vector2(122, 24)
	_replay_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_replay_button.visible = false
	_replay_button.pressed.connect(_on_replay_intro_pressed)
	footer_row.add_child(_replay_button)

	# --- CRT scanline / grain / vignette overlay (pure ambience, ignores the mouse) ---
	_add_crt_overlay()

	# --- Modal audio & input settings overlay (built hidden; always the top-most child) ---
	_ensure_settings_overlay()


func _add_crt_overlay() -> void:
	# Tuned "menu" CRT preset: visible but soft scanlines over the backdrop, never murky.
	var crt: ColorRect = UIArt.crt_overlay_rect(0.46, "CrtOverlay", "menu")
	if crt == null:
		return
	add_child(crt)
	crt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crt.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _build_operator_panel() -> PanelContainer:
	var panel := _make_panel("OperatorPanel", "terminal")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(UIArt.icon_rect("locker", 16.0, COL_ACCENT))
	head.add_child(_label("RECON UNIT", 15, COL_ACCENT, false, "display_bold"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("SURFACE COMMAND UPLINK", 9, Color(0.50, 0.62, 0.55, 0.60), false, "mono"))
	_id_label = _label("ID  --------", 11, COL_DIM, false, "mono")
	_id_label.name = "IdLabel"
	head.add_child(_id_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var cs_label := _label("UNIT DESIGNATION", 11, COL_MUTED, false, "mono")
	cs_label.custom_minimum_size = Vector2(132, 0)
	cs_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cs_label)
	_callsign_edit = LineEdit.new()
	_callsign_edit.name = "CallsignEdit"
	_callsign_edit.placeholder_text = "Recon Unit"
	_callsign_edit.max_length = 20
	_callsign_edit.text = "Operator"
	_callsign_edit.custom_minimum_size = Vector2(0, 34)
	_callsign_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_callsign_edit.select_all_on_focus = true
	_callsign_edit.tooltip_text = "Designation of this autonomous recon unit on the roster (max 20 characters). Saved to your profile."
	_style_line_edit(_callsign_edit)
	_callsign_edit.text_submitted.connect(_on_callsign_submitted)
	_callsign_edit.focus_exited.connect(_on_callsign_focus_exited)
	row.add_child(_callsign_edit)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 6)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(meta_row)
	_swatch = ColorRect.new()
	_swatch.name = "SuitSwatch"
	_swatch.color = Color(0.3, 0.62, 0.85, 1.0)
	_swatch.custom_minimum_size = Vector2(18, 18)
	_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta_row.add_child(_swatch)
	_suit_label = _label("CHASSIS RECON  ·  FACE STANDARD  ·  PAINT #4D9ED9", 10, COL_MUTED, false, "mono")
	_suit_label.name = "SuitLabel"
	_suit_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_suit_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_suit_label.clip_text = true
	_suit_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_row.add_child(_suit_label)
	_core_label = _label("CORE DATA  0", 11, COL_GOLD, false, "mono")
	_core_label.name = "CoreDataLabel"
	_core_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_core_label)

	var hint := _label("Autonomous recon robot under Surface Command. Customize chassis, face/optics and paint at the Hub locker; Core Data buys permanent field upgrades.", 11, COL_DIM, true)
	box.add_child(hint)
	return panel


func _build_host_panel() -> PanelContainer:
	var panel := _make_panel("HostPanel", "panel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(UIArt.icon_rect("host", 16.0, COL_ACCENT))
	head.add_child(_label("HOST DESCENT", 15, COL_ACCENT, false, "display_bold"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("UP TO 8 RECON UNITS", 10, COL_DIM, false, "mono"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var port_label := _label("UDP PORT", 11, COL_MUTED, false, "mono")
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
	_host_button.icon = UIArt.icon("host")
	if _host_button.icon != null:
		_host_button.add_theme_constant_override("icon_max_width", 20)
	_host_button.custom_minimum_size = Vector2(0, 38)
	_host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_button.tooltip_text = "Open a lobby as host and enter the Surface Command Hub."
	_host_button.pressed.connect(_on_host_pressed)
	UIArt.set_button_sfx(_host_button, "none")
	row.add_child(_host_button)

	var hint := _label("You run the Surface Command uplink, AI Director and saves. The game asks your router (UPnP) to open UDP %d automatically; friends outside your network join with the public IP shown in the Hub." % GameConfig.DEFAULT_PORT, 11, COL_DIM, true)
	hint.name = "HostHintLabel"
	box.add_child(hint)
	return panel


func _build_join_panel() -> PanelContainer:
	var panel := _make_panel("JoinPanel", "panel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(UIArt.icon_rect("radio", 16.0, COL_ACCENT))
	head.add_child(_label("JOIN DESCENT", 15, COL_ACCENT, false, "display_bold"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("RECON UNIT  ·  CLIENT", 10, COL_DIM, false, "mono"))

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	row1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row1)
	var ip_label := _label("HOST IP", 11, COL_MUTED, false, "mono")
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
	var port_label := _label("PORT", 11, COL_MUTED, false, "mono")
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
	_join_button = _make_button("JOIN GAME", "success", 14)
	_join_button.name = "JoinButton"
	_join_button.icon = UIArt.icon("radio")
	if _join_button.icon != null:
		_join_button.add_theme_constant_override("icon_max_width", 20)
	_join_button.custom_minimum_size = Vector2(168, 38)
	_join_button.tooltip_text = "Connect to the host. You will enter when the host starts or syncs the scene."
	_join_button.pressed.connect(_on_join_pressed)
	UIArt.set_button_sfx(_join_button, "none")
	row2.add_child(_join_button)

	var hint := _label("Clients need no API keys — the Surface Command uplink handles AI, voice and saves. Once connected, wait; the host deploys everyone into the bunker.", 11, COL_DIM, true)
	box.add_child(hint)
	# Shown only when a private launcher preconfigured a Tailnet host (args via NetworkManager).
	_tailnet_hint_label = _label("", 11, COL_ACCENT, true, "mono")
	_tailnet_hint_label.name = "TailnetHintLabel"
	_tailnet_hint_label.visible = false
	box.add_child(_tailnet_hint_label)
	return panel


## Private Tailscale launcher support: when NetworkManager reports a tailnet host config,
## prefill Join IP / port (and the host port so hosting binds the same port) and show a
## short explanatory line. No-op when no tailnet host is configured (menu defaults stay).
func _apply_tailnet_prefill() -> void:
	var snap: Dictionary = UIArt.tailnet_snapshot(NetworkManager)
	var configured: bool = bool(snap.get("configured", false))
	var host: String = str(snap.get("host", ""))
	var port: int = int(snap.get("port", UIArt.TAILNET_DEFAULT_PORT))
	var addr: String = str(snap.get("address", ""))
	if _tailnet_hint_label != null:
		if configured:
			_tailnet_hint_label.text = "Tailnet host preconfigured (%s) — just click JOIN GAME." % addr
			_tailnet_hint_label.visible = true
		else:
			_tailnet_hint_label.text = ""
			_tailnet_hint_label.visible = false
	if not configured:
		return
	if _join_ip != null:
		_join_ip.text = host
		_join_ip.tooltip_text = "Tailnet host preconfigured (%s). Click JOIN GAME to connect." % addr
	if _join_port != null:
		_join_port.text = str(port)
	if _host_port != null and port >= 1024 and port <= 65535:
		_host_port.value = float(port)


func _build_controls_panel() -> PanelContainer:
	var panel := _make_panel("ControlsPanel", "panel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(UIArt.icon_rect("manual", 16.0, COL_ACCENT))
	head.add_child(_label("CONTROLS", 15, COL_ACCENT, false, "display_bold"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	head.add_child(_label("KEYBOARD + MOUSE", 10, COL_DIM, false, "mono"))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	# Compact row pitch leaves room for the AUDIO & INPUT SETTINGS button so the footer
	# keeps its bottom margin at 1280x720.
	grid.add_theme_constant_override("v_separation", 3)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	for pair in CONTROLS:
		var entry: Array = pair as Array
		# Key caps read like stamped amber key legends; actions in bone body copy.
		var key_label := _label(str(entry[0]), 12, UIArt.AMBER, false, "mono")
		key_label.custom_minimum_size = Vector2(96, 0)
		grid.add_child(key_label)
		var action_label := _label(str(entry[1]), 12, Color(0.80, 0.78, 0.70, 1.0), true)
		action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(action_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(spacer)

	var rule_notes := ColorRect.new()
	rule_notes.color = Color(0.290, 0.306, 0.267, 0.55)
	rule_notes.custom_minimum_size = Vector2(0, 1)
	rule_notes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule_notes)
	box.add_child(_label("FIELD NOTES", 11, COL_TEAL, false, "mono"))
	var notes: Array[String] = [
		"Sprinting makes noise. Listeners are blind — not deaf.",
		"Crouch under laser tripwires. Never sprint through a dark doorway.",
		"Dead recon units still have a voice. The Mimic knows how to use it.",
	]
	for note in notes:
		var note_row := HBoxContainer.new()
		note_row.add_theme_constant_override("separation", 8)
		note_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bullet := _label("•", 12, COL_ACCENT)
		bullet.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		note_row.add_child(bullet)
		note_row.add_child(_label(note, 11, COL_MUTED, true))
		box.add_child(note_row)

	var rule := ColorRect.new()
	rule.color = Color(0.290, 0.306, 0.267, 0.55)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)
	var tagline := _label("Trust the chest lamp. Doubt the voice on the radio.", 12, Color(0.66, 0.72, 0.56, 1.0), true)
	box.add_child(tagline)
	return panel


# ===========================================================================
# Widget helpers
# ===========================================================================

## Bunker plates: "terminal" (operator plate), "panel" (host / join / controls), etc. — ArtTheme variants.
func _make_panel(panel_name: String, variant: String = "panel") -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# CRT tube bezel: slightly rounder corners + faint scanline glass behind the content.
	UIArt.style_crt_screen(panel, variant, 0.055, 4)
	return panel


## kind: "primary" (amber call-to-action), "success" (moss join), "ghost" (quiet), "secondary"/"default"
## or "danger" (rust abort / destructive). Icons are attached by callers and survive restyling.
func _make_button(text: String, kind: String, font_size: int = 13) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	UIArt.set_button_font_size(b, font_size)
	_apply_button_kind(b, kind)
	return b


func _apply_button_kind(b: Button, kind: String) -> void:
	if b == null:
		return
	if not b.has_meta("uiart_font_size"):
		UIArt.set_button_font_size(b, 13)
	UIArt.style_button(b, kind)


func _style_line_edit(edit: LineEdit) -> void:
	# Dark CRT mono input field (ArtTheme style_input / built-in fallback).
	UIArt.style_input(edit)
	edit.add_theme_font_size_override("font_size", 14)


func _style_spinbox(spin: SpinBox) -> void:
	spin.add_theme_font_size_override("font_size", 14)
	var le: LineEdit = spin.get_line_edit()
	if le != null:
		_style_line_edit(le)
		le.alignment = HORIZONTAL_ALIGNMENT_CENTER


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


# ===========================================================================
# Animated atmospheric backdrop (pure _draw, no assets)
# ===========================================================================

class MenuBackdrop extends Control:
	## Derelict bunker wall behind the terminal: sooty concrete-black gradient, faint block
	## seams, a dying sonar/CRT scope bloom in the gap between columns (dim teal + a weak
	## amber filament), rusted conduit hints and heavy vignette. No bright sci-fi cyan.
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
		# Sooty grey-green gradient: dirty concrete top, near-black floor.
		var top := Color(0.058, 0.066, 0.056, 1.0)
		var bottom := Color(0.014, 0.017, 0.014, 1.0)
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([top, top, bottom, bottom])
		)
		# Faint poured-concrete panel seams every 64 px (blueprint graticule, almost subliminal).
		var seam_col := Color(0.30, 0.34, 0.29, 0.065)
		var cell: float = 64.0
		var gx: float = 0.0
		while gx < w:
			draw_line(Vector2(gx, 0.0), Vector2(gx, h), seam_col, 1.0)
			gx += cell
		var gy: float = 0.0
		while gy < h:
			draw_line(Vector2(0.0, gy), Vector2(w, gy), seam_col, 1.0)
			gy += cell
		# Stencilled sector marks in the corners of the wall (worn paint, barely visible).
		draw_line(Vector2(w * 0.60, 26.0), Vector2(w * 0.60 + 150.0, 26.0), Color(0.50, 0.44, 0.30, 0.10), 2.0)
		draw_line(Vector2(w * 0.60, 34.0), Vector2(w * 0.60 + 86.0, 34.0), Color(0.50, 0.44, 0.30, 0.07), 1.0)

		# Focal point: the old sonar / shaft scope, sunk between the columns.
		var c := Vector2(w * 0.52, h * 0.48)
		var pulse: float = 0.5 + 0.5 * sin(_time * 0.8)
		# Dim, murky lamp bloom (teal-grey drifting toward sickly ochre) - no neon.
		var bloom: Color = Color(0.28, 0.40, 0.33, 1.0).lerp(Color(0.52, 0.38, 0.18, 1.0), 0.34 + 0.26 * sin(_time * 0.21))
		for i in range(14):
			var t: float = float(i) / 13.0
			var r: float = lerpf(430.0, 30.0, t)
			var a: float = 0.016 + 0.020 * t + 0.008 * pulse * t
			draw_circle(c, r, Color(bloom.r, bloom.g, bloom.b, a))
		# Scope housing: dark hatch, worn steel rim, weak amber filament that flickers.
		draw_circle(c, 31.0, Color(0.022, 0.027, 0.023, 0.94))
		draw_arc(c, 31.0, 0.0, TAU, 48, Color(0.30, 0.31, 0.27, 0.9), 2.0, true)
		draw_arc(c, 35.0, 0.0, TAU, 48, Color(0.10, 0.11, 0.10, 0.9), 1.0, true)
		var flick: float = 0.82 + 0.18 * sin(_time * 11.0) * sin(_time * 3.7)
		draw_circle(c, 5.0 + 1.3 * pulse, Color(0.85, 0.60, 0.26, (0.38 + 0.24 * pulse) * flick))
		draw_circle(c, 13.0, Color(0.85, 0.60, 0.26, 0.05 * flick))

		# Weathered range rings (old scope graticule).
		var rings: Array[float] = [96.0, 188.0, 286.0, 392.0]
		for rr in rings:
			draw_arc(c, rr, 0.0, TAU, 96, Color(0.50, 0.62, 0.54, 0.085), 1.0, true)
		# Crosshair ticks around the scope.
		for k in range(4):
			var ang: float = TAU * float(k) / 4.0
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(c + dir * 38.0, c + dir * 48.0, Color(0.50, 0.62, 0.54, 0.22), 1.0, true)
		# Slow echo sweeps: dim CRT-teal rings creeping outward and fading.
		for k in range(5):
			var phase: float = fposmod(_time * 0.075 + float(k) / 5.0, 1.0)
			var radius: float = 42.0 + phase * 500.0
			var alpha: float = pow(1.0 - phase, 1.8) * 0.20
			draw_arc(c, radius, 0.0, TAU, 128, Color(0.54, 0.68, 0.60, alpha), 1.4, true)
		# Dying radar sweep arm.
		var sweep_ang: float = _time * 0.35
		draw_arc(c, 188.0, sweep_ang - 0.55, sweep_ang, 16, Color(0.62, 0.74, 0.62, 0.20), 2.0, true)

		# Rusted conduit / support-beam silhouettes on the right half.
		var rx: float = w * 0.80
		draw_line(Vector2(rx, 0.0), Vector2(rx, h), Color(0.0, 0.0, 0.0, 0.30), 6.0)
		draw_line(Vector2(rx + 6.0, 0.0), Vector2(rx + 6.0, h), Color(0.42, 0.30, 0.18, 0.11), 1.0)
		draw_line(Vector2(w * 0.905, 0.0), Vector2(w * 0.905, h), Color(0.0, 0.0, 0.0, 0.24), 10.0)
		# Rust weep streaks under the beam joints.
		draw_line(Vector2(rx - 2.0, h * 0.58), Vector2(rx - 3.0, h * 0.84), Color(0.45, 0.22, 0.10, 0.16), 3.0)
		draw_line(Vector2(w * 0.905 + 3.0, h * 0.30), Vector2(w * 0.905 + 2.0, h * 0.52), Color(0.45, 0.22, 0.10, 0.13), 3.0)

		# Glass highlight arc on the black scope ring (old tube reflection, top-left).
		draw_arc(c, 28.0, deg_to_rad(-152.0), deg_to_rad(-78.0), 14, Color(0.90, 0.88, 0.78, 0.30), 2.0, true)
		draw_arc(c, 24.5, deg_to_rad(-140.0), deg_to_rad(-108.0), 8, Color(0.92, 0.90, 0.80, 0.16), 1.0, true)

		# Coarse CRT scanlines (the shader overlay adds fine grain + vignette in windowed mode).
		var y: float = 0.0
		while y < h:
			draw_line(Vector2(0.0, y), Vector2(w, y), Color(0.0, 0.0, 0.0, 0.065), 1.0)
			y += 4.0
		# Left-side readability gradient + bottom vignette.
		var shade := Color(0.010, 0.013, 0.011, 0.80)
		var clear := Color(0.010, 0.013, 0.011, 0.0)
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w * 0.56, 0), Vector2(w * 0.56, h), Vector2(0, h)]),
			PackedColorArray([shade, clear, clear, shade])
		)
		var bottom_shade := Color(0.0, 0.0, 0.0, 0.45)
		draw_polygon(
			PackedVector2Array([Vector2(0, h * 0.82), Vector2(w, h * 0.82), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([clear, clear, bottom_shade, bottom_shade])
		)

		# --- Old camera / TV viewfinder OSD layer (subtle; every panel sits above this backdrop) ---
		# Faint warm CRT-glass bloom behind the bunker crest (top-left title block).
		var logo_c := Vector2(72.0, 65.0)
		draw_circle(logo_c, 52.0, Color(0.82, 0.60, 0.26, 0.026))
		draw_circle(logo_c, 38.0, Color(0.82, 0.60, 0.26, 0.034))
		draw_circle(logo_c, 26.0, Color(0.88, 0.72, 0.40, 0.040))
		# Viewfinder corner brackets.
		var m: float = 19.0
		var arm: float = 24.0
		var br_col := Color(0.74, 0.72, 0.62, 0.30)
		draw_line(Vector2(m, m), Vector2(m + arm, m), br_col, 1.5, true)
		draw_line(Vector2(m, m), Vector2(m, m + arm), br_col, 1.5, true)
		draw_line(Vector2(w - m, m), Vector2(w - m - arm, m), br_col, 1.5, true)
		draw_line(Vector2(w - m, m), Vector2(w - m, m + arm), br_col, 1.5, true)
		draw_line(Vector2(m, h - m), Vector2(m + arm, h - m), br_col, 1.5, true)
		draw_line(Vector2(m, h - m), Vector2(m, h - m - arm), br_col, 1.5, true)
		draw_line(Vector2(w - m, h - m), Vector2(w - m - arm, h - m), br_col, 1.5, true)
		draw_line(Vector2(w - m, h - m), Vector2(w - m, h - m - arm), br_col, 1.5, true)
		# Top lens-scale tick ruler (very faint).
		var tick_col := Color(0.62, 0.68, 0.58, 0.20)
		var tx: float = w * 0.52 - 84.0
		var ti: int = 0
		while tx <= w * 0.52 + 84.0:
			var th: float = 6.0 if ti % 4 == 0 else 3.0
			draw_line(Vector2(tx, 9.0), Vector2(tx, 9.0 + th), tick_col, 1.0)
			tx += 8.0
			ti += 1
		# OSD microcopy: blinking REC dot + "REC   RECON UPLINK 07   SURFACE CMD".
		var osd_font: Font = UIArt.font("mono")
		if osd_font != null:
			var osd_txt: String = "REC   RECON UPLINK 07   SURFACE CMD"
			var osd_size: int = 11
			var tw: float = osd_font.get_string_size(osd_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, osd_size).x
			var ox: float = w * 0.52 - (tw + 14.0) * 0.5
			var oy: float = 34.0
			var blink: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(_time * 2.6))
			draw_circle(Vector2(ox + 3.0, oy - 4.0), 3.0, Color(0.86, 0.40, 0.28, 0.30 + 0.55 * blink))
			draw_string(osd_font, Vector2(ox + 14.0, oy), osd_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, osd_size, Color(0.72, 0.76, 0.66, 0.56))
		# Faint horizontal tracking band drifting down the "tape" (slow, low opacity).
		var ty: float = fposmod(_time * 13.0, h + 120.0) - 60.0
		draw_line(Vector2(0.0, ty), Vector2(w, ty), Color(0.82, 0.86, 0.78, 0.045), 1.0)
		draw_line(Vector2(0.0, ty + 2.0), Vector2(w, ty + 2.0), Color(0.0, 0.0, 0.0, 0.10), 2.0)
