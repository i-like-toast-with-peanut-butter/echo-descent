extends CanvasLayer
## HUD — baseline in-game overlay for hub / facility / airlock (ROADMAP §5.13).
## Instantiated by GameSession as its child and added to group "hud".
## Reads GameSession.local_player / economy / airlock state and NetworkManager
## roster by polling (~10 Hz) plus signals. Never pauses the SceneTree.

const ITEM_DB_PATH := "res://scripts/items/item_database.gd"
const PAUSE_MENU_PATH := "res://scripts/ui/pause_menu.gd"

const COL_ACCENT := Color(0.45, 0.9, 1.0, 1.0)
const COL_TEXT := Color(0.90, 0.94, 0.97, 1.0)
const COL_MUTED := Color(0.60, 0.68, 0.74, 1.0)
const COL_DIM := Color(0.42, 0.50, 0.57, 1.0)
const COL_PANEL := Color(0.03, 0.04, 0.05, 0.72)
const COL_PANEL_SOLID := Color(0.035, 0.045, 0.058, 0.88)
const COL_BORDER := Color(0.30, 0.42, 0.50, 0.55)
const COL_DANGER := Color(1.0, 0.35, 0.3, 1.0)
const COL_WARN := Color(1.0, 0.78, 0.35, 1.0)
const COL_OK := Color(0.45, 0.95, 0.6, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.45, 1.0)
const COL_HEALTH := Color(0.95, 0.32, 0.30, 1.0)
const COL_STAMINA := Color(1.0, 0.82, 0.32, 1.0)
const COL_BATTERY := Color(0.30, 0.86, 0.98, 1.0)
const COL_HALLUC_A := Color(0.45, 0.15, 0.70, 1.0)
const COL_HALLUC_B := Color(0.16, 0.62, 0.34, 1.0)
const COL_SELECTED_BORDER := Color(0.45, 0.9, 1.0, 1.0)

const RADAR_RANGE_M := 16.0
const HOTBAR_WIDTH := 138.0
const HOTBAR_HEIGHT := 58.0
const SUBTITLE_MAX_QUEUE := 8
const NOTIFICATION_LIFETIME := 4.0
const NOTIFICATION_FADE := 0.7
const NOTIFICATION_MAX := 5

# --- UI nodes ---
var _root: Control = null
var _halluc_rect: ColorRect = null
var _damage_rect: ColorRect = null
var _radar: _SensorRadar = null
var _death_overlay: Control = null
var _crosshair: Control = null

var _zone_label: Label = null
var _objective_label: Label = null
var _last_zone_text: String = ""

var _research_label: Label = null
var _scrap_label: Label = null
var _core_label: Label = null

var _bar_health: ProgressBar = null
var _bar_stamina: ProgressBar = null
var _bar_battery: ProgressBar = null
var _val_health: Label = null
var _val_stamina: Label = null
var _val_battery: Label = null
var _bar_value_labels: Array[Label] = []

var _subtitle_panel: PanelContainer = null
var _subtitle_speaker: Label = null
var _subtitle_text: Label = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _radio_panel: PanelContainer = null
var _radio_label: Label = null
var _radio_bars: _RadioBars = null
var _radio_style_idle: StyleBoxFlat = null
var _radio_style_tx: StyleBoxFlat = null
var _radio_style_rx: StyleBoxFlat = null

var _hotbar_box: HBoxContainer = null
var _slot_panels: Array[PanelContainer] = []
var _slot_name_labels: Array[Label] = []
var _slot_count_labels: Array[Label] = []
var _slot_bars: Array[ColorRect] = []
var _slot_style_selected: StyleBoxFlat = null
var _slot_style_filled: StyleBoxFlat = null
var _slot_style_empty: StyleBoxFlat = null

var _team_box: VBoxContainer = null
var _team_count_label: Label = null
var _team_sig: String = ""

var _airlock_panel: PanelContainer = null
var _airlock_label: Label = null

var _notif_box: VBoxContainer = null
var _notifs: Array[Dictionary] = []

var _pause_overlay: Control = null
var _pause_open: bool = false
var _pause_menu: Node = null

# --- Runtime state ---
var _bound_player: Node = null
var _sub_queue: Array[Dictionary] = []
var _sub_current: Dictionary = {}
var _sub_timer: float = 0.0
var _halluc_timer: float = 0.0
var _player_halluc: float = 0.0
var _anim_clock: float = 0.0
var _damage_alpha: float = 0.0
var _poll_accum: float = 0.0
var _last_health: float = -1.0
var _hotbar_sig: String = ""
var _hp_low_state: bool = false
var _bat_low_state: bool = false
var _item_db_script: Script = null
var _item_db_checked: bool = false

# --- Radio indicator state (M3) ---
var _radio_state: String = ""            # "" (hidden) | "idle" | "tx" | "rx"
var _radio_has_walkie: bool = false
var _radio_tx_player: bool = false       # from local player.radio_active
var _radio_tx_voice: bool = false        # from VoiceService.radio_state_changed / is_radio_transmitting()
var _radio_traffic_until_msec: int = 0   # activity window (msec) set by optional remote / Mimic radio-activity signals
var _radio_mic_ok: bool = true
var _radio_hooks_checked: bool = false
var _radio_activity_signals: Array[String] = []
var _radio_activity_methods: Array[String] = []
var _radio_activity_props: Array[String] = []
var _radio_has_stats: bool = false          # VoiceService.get_voip_stats() available (M3 pipeline)
var _radio_last_played_radio: int = -1      # last seen "chunks_played_radio" counter value


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	_build_ui()
	_connect_session_signals()
	_bind_voice_radio_hooks()
	var player: Node = _get_local_player()
	if player != null:
		_bind_player(player)
	_poll_accum = 0.0
	_poll_state()


func _exit_tree() -> void:
	# Never leak a UI block if torn down while the pause overlay is open.
	if _pause_open:
		_pause_open = false
		_pop_ui_block()


func _process(delta: float) -> void:
	_anim_clock += delta
	_update_overlays(delta)
	_update_subtitles(delta)
	_update_notifications(delta)
	_poll_accum += delta
	if _poll_accum >= 0.1:
		_poll_accum = 0.0
		_poll_state()


# ===========================================================================
# Public API
# ===========================================================================

func apply_hallucination(duration: float) -> void:
	_halluc_timer = maxf(_halluc_timer, clampf(duration, 0.0, 60.0))


func show_subtitle(speaker_name: String, text: String, duration: float = 3.5) -> void:
	var clean: String = text.strip_edges()
	if clean == "":
		return
	var dur: float = clampf(duration if duration > 0.0 else 3.5, 0.8, 20.0)
	_sub_queue.append({"speaker": speaker_name, "text": clean, "duration": dur})
	while _sub_queue.size() > SUBTITLE_MAX_QUEUE:
		_sub_queue.pop_front()
	if _sub_current.is_empty() and _sub_timer <= 0.0:
		_show_next_subtitle()


func post_notification(text: String) -> void:
	var clean: String = text.strip_edges()
	if clean == "" or _notif_box == null:
		return
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.045, 0.06, 0.9), Color(0.45, 0.9, 1.0, 0.55), 1, 5, 14, 6))
	var l := _label(clean, 13, COL_TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(l)
	_notif_box.add_child(panel)
	_notifs.append({"node": panel, "t": NOTIFICATION_LIFETIME})
	while _notifs.size() > NOTIFICATION_MAX:
		var old: Dictionary = _notifs.pop_front()
		var old_node: Variant = old.get("node")
		if old_node != null and is_instance_valid(old_node) and old_node is Node:
			(old_node as Node).queue_free()


func flash_damage() -> void:
	_damage_alpha = 1.0


func is_pause_open() -> bool:
	return _pause_open or _pause_menu_active()


## The active PauseMenu instance (created lazily on first Esc), or null.
func get_pause_menu() -> Node:
	if _pause_menu != null and is_instance_valid(_pause_menu):
		return _pause_menu
	return null


## Clears queued subtitles (does not touch the active one).
func clear_subtitle_queue() -> void:
	_sub_queue.clear()


## Radio chip state for tests / automation: "hidden" | "idle" | "tx" | "rx".
func get_radio_indicator_state() -> String:
	return _radio_state if _radio_state != "" else "hidden"


func get_radio_indicator_text() -> String:
	return _radio_label.text if _radio_label != null else ""


# ===========================================================================
# Signal wiring
# ===========================================================================

func _connect_session_signals() -> void:
	var pairs: Dictionary = {
		"local_player_spawned": "_on_local_player_spawned",
		"subtitle_shown": "_on_session_subtitle",
		"notification_posted": "_on_session_notification",
		"economy_changed": "_on_economy_changed",
		"run_upgrades_changed": "_on_run_upgrades_changed",
		"airlock_state_changed": "_on_airlock_state_changed",
		"phase_changed": "_on_phase_changed",
		"players_changed": "_on_players_changed",
	}
	for sig_v in pairs.keys():
		var sig_name: String = str(sig_v)
		if not GameSession.has_signal(sig_name):
			continue
		var cb: Callable = Callable(self, str(pairs[sig_v]))
		if not GameSession.is_connected(sig_name, cb):
			GameSession.connect(sig_name, cb)


func _on_local_player_spawned(player: Node) -> void:
	_bind_player(player)
	_last_health = -1.0
	_poll_state()


func _on_session_subtitle(speaker_name: String, text: String, duration: float) -> void:
	show_subtitle(speaker_name, text, duration)


func _on_session_notification(text: String) -> void:
	post_notification(text)


func _on_economy_changed(research: int, scrap: int) -> void:
	if _research_label != null:
		_research_label.text = str(research)
	if _scrap_label != null:
		_scrap_label.text = str(scrap)


func _on_run_upgrades_changed(_upgrades: Dictionary) -> void:
	_poll_state()


func _on_airlock_state_changed(_state: Dictionary) -> void:
	_update_team()
	_update_airlock_banner()


func _on_phase_changed(_phase: String) -> void:
	_poll_state()


func _on_players_changed() -> void:
	_team_sig = ""
	_update_team()


func _on_player_changed(_arg: Variant = null) -> void:
	# Accepts optional payloads (prompt_changed(text), stats_changed, inventory changed).
	_poll_state()


func _bind_player(player: Node) -> void:
	if _bound_player != null and is_instance_valid(_bound_player) and _bound_player != player:
		_disconnect_player(_bound_player)
	_bound_player = null
	if player == null or not is_instance_valid(player):
		return
	_bound_player = player
	_connect_obj_signal(player, "prompt_changed", "_on_player_changed")
	_connect_obj_signal(player, "stats_changed", "_on_player_changed")
	var inv: Variant = player.get("inventory")
	if inv != null and inv is Object:
		_connect_obj_signal(inv as Object, "changed", "_on_player_changed")


func _disconnect_player(player: Node) -> void:
	_disconnect_obj_signal(player, "prompt_changed", "_on_player_changed")
	_disconnect_obj_signal(player, "stats_changed", "_on_player_changed")
	var inv: Variant = player.get("inventory")
	if inv != null and inv is Object:
		_disconnect_obj_signal(inv as Object, "changed", "_on_player_changed")


func _connect_obj_signal(obj: Object, sig_name: String, method: String) -> void:
	if obj == null or not is_instance_valid(obj) or not obj.has_signal(sig_name):
		return
	var cb: Callable = Callable(self, method)
	if not obj.is_connected(sig_name, cb):
		obj.connect(sig_name, cb)


func _disconnect_obj_signal(obj: Object, sig_name: String, method: String) -> void:
	if obj == null or not is_instance_valid(obj) or not obj.has_signal(sig_name):
		return
	var cb: Callable = Callable(self, method)
	if obj.is_connected(sig_name, cb):
		obj.disconnect(sig_name, cb)


# ===========================================================================
# VoiceService radio hooks (contract signals + optional M3 additions, all guarded)
# ===========================================================================

## Connects to VoiceService's radio/mic state signals and probes for optional
## remote/mimic radio audio-activity hooks that the M3 VOIP pipeline may expose.
## Missing signals, methods or properties are skipped silently.
func _bind_voice_radio_hooks() -> void:
	if _radio_hooks_checked:
		return
	var vs: Node = get_node_or_null("/root/VoiceService")
	if vs == null:
		return
	_radio_hooks_checked = true
	_connect_obj_signal(vs, "radio_state_changed", "_on_voice_radio_state_changed")
	_connect_obj_signal(vs, "mic_status_changed", "_on_voice_mic_status_changed")
	var mv: Variant = vs.get("mic_available")
	if typeof(mv) == TYPE_BOOL:
		_radio_mic_ok = bool(mv)
	# Optional: remote / Mimic radio traffic ("receiving") activity hooks.
	var sig_candidates: Array[String] = [
		"radio_audio_activity", "radio_audio_activity_changed", "radio_activity_changed",
		"radio_traffic_changed", "radio_receive_activity", "remote_radio_activity",
		"radio_playback_activity", "radio_receiving_changed",
	]
	for sig_name in sig_candidates:
		if vs.has_signal(sig_name):
			_radio_activity_signals.append(sig_name)
			_connect_obj_signal(vs, sig_name, "_on_voice_radio_activity")
	var method_candidates: Array[String] = [
		"is_radio_audio_active", "is_radio_receiving", "is_radio_playing", "is_remote_radio_active",
		"get_radio_audio_active", "get_radio_activity_level", "get_radio_audio_level",
	]
	for method_name in method_candidates:
		if vs.has_method(method_name):
			_radio_activity_methods.append(method_name)
	var prop_candidates: Array[String] = [
		"radio_audio_active", "radio_receiving", "remote_radio_active", "radio_traffic_active", "radio_audio_level",
	]
	for prop_name in prop_candidates:
		if vs.get(prop_name) != null:
			_radio_activity_props.append(prop_name)
	# M3 VOIP pipeline: remote radio chunks and Mimic/Director radio clips are detected
	# from the public get_voip_stats() counter and playing "RadioClip" children.
	if vs.has_method("get_voip_stats"):
		_radio_has_stats = true
		var stats0: Variant = vs.call("get_voip_stats")
		if typeof(stats0) == TYPE_DICTIONARY:
			_radio_last_played_radio = int((stats0 as Dictionary).get("chunks_played_radio", 0))


func _on_voice_radio_state_changed(is_transmitting: bool) -> void:
	_radio_tx_voice = is_transmitting
	_refresh_radio_chip()


func _on_voice_mic_status_changed(available: bool, _message: String) -> void:
	_radio_mic_ok = available
	_refresh_radio_chip()


## Activity sink. Accepts the payload shapes an M3 VoiceService might use:
## no argument, bool, 0..1 level float, hold seconds, Dictionary {active, duration/remaining}.
func _on_voice_radio_activity(arg1: Variant = null, arg2: Variant = null) -> void:
	var active: bool = true
	var hold: float = 0.45
	match typeof(arg1):
		TYPE_BOOL:
			active = bool(arg1)
			hold = 0.45
		TYPE_INT, TYPE_FLOAT:
			var f: float = float(arg1)
			if f >= 0.0 and f <= 1.0:
				active = f > 0.02
				hold = 0.35
			else:
				hold = clampf(f, 0.0, 5.0)
				active = f > 0.0
		TYPE_DICTIONARY:
			var d: Dictionary = arg1 as Dictionary
			active = bool(d.get("active", d.get("playing", true)))
			var hv: Variant = d.get("duration", d.get("remaining", d.get("hold", 0.45)))
			if typeof(hv) == TYPE_FLOAT or typeof(hv) == TYPE_INT:
				hold = float(hv)
	if typeof(arg2) == TYPE_FLOAT or typeof(arg2) == TYPE_INT:
		var h2: float = float(arg2)
		if h2 > 0.0:
			hold = h2
	if active:
		# Level-style signals (repeated while audio plays) keep extending this window;
		# one-shot "playing" signals use their duration (clamped) or a short default pulse.
		_radio_traffic_until_msec = Time.get_ticks_msec() + int(clampf(hold, 0.12, 5.0) * 1000.0)
	else:
		_radio_traffic_until_msec = 0
	_refresh_radio_chip()


## Detects incoming radio traffic (remote radio PTT audio, Mimic/Director radio clips).
## Sources, in order: optional explicit hooks, VoiceService.get_voip_stats()
## "chunks_played_radio" delta (M3 pipeline), and playing "RadioClip" children.
## Called from the 10 Hz poll plus every chip refresh; never errors if hooks are absent.
func _poll_voice_radio_traffic() -> bool:
	if not _radio_hooks_checked:
		_bind_voice_radio_hooks()
	var vs: Node = get_node_or_null("/root/VoiceService")
	if vs == null:
		return false
	var now_msec: int = Time.get_ticks_msec()
	# 1) Optional explicit activity hooks (method / property) an M3+ VoiceService might expose.
	for method_name in _radio_activity_methods:
		if _radio_activity_value_active(vs.call(method_name)):
			return true
	for prop_name in _radio_activity_props:
		if _radio_activity_value_active(vs.get(prop_name)):
			return true
	# 2) Remote radio VOIP chunks played on this peer (public stats counter delta).
	if _radio_has_stats:
		var stats_v: Variant = vs.call("get_voip_stats")
		if typeof(stats_v) == TYPE_DICTIONARY:
			var played: int = int((stats_v as Dictionary).get("chunks_played_radio", 0))
			if _radio_last_played_radio >= 0 and played > _radio_last_played_radio:
				# Chunks arrive every 20 ms while someone holds radio PTT; keep the hint lit
				# briefly so the chip fades smoothly once the transmission ends.
				_radio_traffic_until_msec = maxi(_radio_traffic_until_msec, now_msec + 600)
			_radio_last_played_radio = played
	if _radio_traffic_until_msec > now_msec:
		return true
	# 3) Mimic / Director one-shot radio clips (play_radio_clip creates a "RadioClip" player).
	for ch in vs.get_children():
		if ch is AudioStreamPlayer:
			var asp: AudioStreamPlayer = ch as AudioStreamPlayer
			if asp.playing and (asp.bus == "Radio" or asp.name.begins_with("RadioClip")):
				return true
	return false


func _radio_activity_value_active(value: Variant) -> bool:
	match typeof(value):
		TYPE_BOOL:
			return bool(value)
		TYPE_INT, TYPE_FLOAT:
			return float(value) > 0.02
		TYPE_DICTIONARY:
			var d: Dictionary = value as Dictionary
			if bool(d.get("active", false)) or bool(d.get("playing", false)):
				return true
			for key in ["remaining", "level", "time_left", "duration"]:
				var v: Variant = d.get(key)
				if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and float(v) > 0.02:
					return true
	return false


## Recomputes the radio chip from cached inputs and restyles it.
## States: "" (hidden) | "tx" (local PTT) | "rx" (radio traffic playing) | "idle" (walkie carried, listening).
func _refresh_radio_chip() -> void:
	if _radio_panel == null:
		return
	var alive: bool = _get_local_player() != null and _is_player_alive()
	var tx: bool = alive and (_radio_tx_player or _radio_tx_voice)
	var traffic: bool = alive and (_radio_traffic_until_msec > Time.get_ticks_msec() or _poll_voice_radio_traffic())
	var state: String = ""
	if alive:
		if tx:
			state = "tx"
		elif traffic and _radio_has_walkie:
			state = "rx"
		elif _radio_has_walkie:
			state = "idle"
	var text: String = ""
	var color: Color = Color(0.62, 0.70, 0.76, 0.92)
	match state:
		"tx":
			if _radio_mic_ok:
				text = "RADIO TRANSMITTING  ·  LIVE CHANNEL"
				color = Color(1.0, 0.80, 0.42, 1.0)
			else:
				text = "RADIO KEYED  ·  NO MICROPHONE"
				color = Color(1.0, 0.62, 0.36, 1.0)
		"rx":
			text = "RADIO TRAFFIC  ·  RECEIVING"
			color = Color(0.62, 0.92, 1.0, 1.0)
		"idle":
			text = "RADIO READY  ·  HOLD V TO TALK"
			color = Color(0.62, 0.70, 0.76, 0.92)
		_:
			text = ""
	_radio_state = state
	if state == "":
		if _radio_panel.visible:
			_radio_panel.visible = false
		return
	if not _radio_panel.visible:
		_radio_panel.visible = true
	if _radio_label.text != text:
		_radio_label.text = text
		_radio_label.add_theme_color_override("font_color", color)
	match state:
		"tx":
			_radio_panel.add_theme_stylebox_override("panel", _radio_style_tx)
		"rx":
			_radio_panel.add_theme_stylebox_override("panel", _radio_style_rx)
		_:
			_radio_panel.add_theme_stylebox_override("panel", _radio_style_idle)


# ===========================================================================
# UI construction
# ===========================================================================

func _build_ui() -> void:
	_slot_style_selected = _sb(Color(0.06, 0.15, 0.19, 0.92), COL_SELECTED_BORDER, 2, 5, 8, 7)
	_slot_style_filled = _sb(Color(0.035, 0.046, 0.06, 0.84), Color(0.32, 0.42, 0.48, 0.78), 1, 5, 8, 7)
	_slot_style_empty = _sb(Color(0.03, 0.036, 0.046, 0.6), Color(0.2, 0.26, 0.3, 0.55), 1, 5, 8, 7)

	_root = Control.new()
	_root.name = "HUDRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 1) Hallucination tint (full rect, below everything).
	_halluc_rect = ColorRect.new()
	_halluc_rect.name = "HallucinationOverlay"
	_halluc_rect.color = Color(0.45, 0.15, 0.70, 0.0)
	_halluc_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_halluc_rect.visible = false
	_root.add_child(_halluc_rect)
	_halluc_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 2) Damage vignette.
	_damage_rect = ColorRect.new()
	_damage_rect.name = "DamageVignette"
	_damage_rect.color = Color(0.85, 0.06, 0.05, 0.0)
	_damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_rect.visible = false
	_root.add_child(_damage_rect)
	_damage_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 3) Motion sensor radar (drawn around the screen center).
	_radar = _SensorRadar.new()
	_radar.name = "MotionSensorRadar"
	_root.add_child(_radar)
	_radar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 4) Death overlay.
	_build_death_overlay()

	# 5) Top-left: zone + objective.
	_build_top_left()

	# 6) Top-right: resources.
	_build_top_right()

	# 7) Bottom-left: bars + controls hint.
	_build_bottom_left()

	# 8) Bottom-center: subtitles, prompt, radio, hotbar.
	_build_bottom_center()

	# 9) Bottom-right: squad.
	_build_team_panel()

	# 10) Airlock banner (top-center).
	_build_airlock_banner()

	# 11) Notifications (upper center, below the airlock banner).
	_notif_box = VBoxContainer.new()
	_notif_box.name = "Notifications"
	_notif_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notif_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_notif_box.add_theme_constant_override("separation", 5)
	_root.add_child(_notif_box)
	_anchor_rect(_notif_box, 0.5, 0.0, 0.5, 0.0, -320.0, 58.0, 320.0, 280.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)

	# 12) Crosshair.
	_build_crosshair()

	# 13) Fallback pause overlay, used only if scripts/ui/pause_menu.gd is unavailable.
	#     The real PauseMenu (CanvasLayer 30) is instantiated lazily on the first Esc.
	_build_pause_overlay()


func _build_death_overlay() -> void:
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_overlay.visible = false
	_root.add_child(_death_overlay)
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var tint := ColorRect.new()
	tint.color = Color(0.14, 0.02, 0.02, 0.56)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_overlay.add_child(tint)
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)
	center.add_child(box)

	var title := _label("SIGNAL LOST", 52, Color(1.0, 0.36, 0.30, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	title.add_theme_constant_override("shadow_outline_size", 10)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 2)
	box.add_child(title)

	var sub := _label("SPECTATING UNTIL AIRLOCK", 18, Color(0.86, 0.9, 0.93, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(gap)

	var warn := _label("Dead players' voices may be used by the Mimic.", 15, Color(0.86, 0.74, 0.98, 1.0))
	warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(warn)

	var hint := _label("Your suit telemetry is down. The squad can still hear the things wearing your voice.", 12, Color(0.72, 0.72, 0.78, 1.0))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


func _build_top_left() -> void:
	var panel := PanelContainer.new()
	panel.name = "ZonePanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 6, 12, 8))
	_root.add_child(panel)
	# Fixed width, height follows content (grows downward from the top-left corner).
	_anchor_rect(panel, 0.0, 0.0, 0.0, 0.0, 14.0, 12.0, 414.0, 12.0, Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	_zone_label = _label("SURFACE COMMAND HUB", 18, COL_ACCENT)
	_zone_label.name = "ZoneLabel"
	_zone_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	_zone_label.add_theme_constant_override("shadow_outline_size", 4)
	_zone_label.clip_text = true
	box.add_child(_zone_label)

	_objective_label = _label("", 13, Color(0.84, 0.89, 0.93, 1.0), true)
	_objective_label.name = "ObjectiveLabel"
	box.add_child(_objective_label)


func _build_top_right() -> void:
	var panel := PanelContainer.new()
	panel.name = "ResourcesPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 6, 12, 8))
	_root.add_child(panel)
	_anchor_rect(panel, 1.0, 0.0, 1.0, 0.0, -238.0, 12.0, -14.0, 12.0, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_END)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	_research_label = _add_resource_row(box, "RESEARCH", COL_ACCENT)
	_scrap_label = _add_resource_row(box, "SCRAP", COL_GOLD)
	_core_label = _add_resource_row(box, "CORE DATA", Color(0.55, 0.95, 0.66, 1.0))


func _add_resource_row(parent: VBoxContainer, caption: String, value_color: Color) -> Label:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var cap := _label(caption, 11, COL_MUTED)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cap)
	var val := _label("0", 15, value_color)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.custom_minimum_size = Vector2(72, 0)
	row.add_child(val)
	return val


func _build_bottom_left() -> void:
	var panel := PanelContainer.new()
	panel.name = "VitalsPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 6, 12, 8))
	_root.add_child(panel)
	# Fixed width, bottom-anchored, height follows content (grows upward).
	_anchor_rect(panel, 0.0, 1.0, 0.0, 1.0, 14.0, -12.0, 312.0, -12.0, Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BEGIN)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)

	_bar_value_labels.clear()
	_bar_health = _add_bar(box, "HEALTH", COL_HEALTH, 0)
	_val_health = _bar_value_labels[0]
	_bar_stamina = _add_bar(box, "STAMINA", COL_STAMINA, 1)
	_val_stamina = _bar_value_labels[1]
	_bar_battery = _add_bar(box, "BATTERY", COL_BATTERY, 2)
	_val_battery = _bar_value_labels[2]
	# Brighter value text; flips to COL_DANGER while the resource is critically low.
	_val_health.add_theme_color_override("font_color", Color(1.0, 0.62, 0.58, 1.0))
	_val_stamina.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48, 1.0))
	_val_battery.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0, 1.0))

	var hint := _label("WASD move · Shift sprint · Ctrl crouch · F light · E interact · LMB use · G drop · 1–4 slots · V radio · Esc menu", 10, Color(0.62, 0.70, 0.76, 0.9), true)
	hint.name = "ControlsHint"
	box.add_child(hint)


func _add_bar(parent: VBoxContainer, caption: String, color: Color, _index: int) -> ProgressBar:
	var group := VBoxContainer.new()
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.add_theme_constant_override("separation", 1)
	parent.add_child(group)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	group.add_child(row)
	var cap := _label(caption, 11, COL_MUTED)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cap)
	var val := _label("100 / 100", 11, Color(color.r, color.g, color.b, 1.0))
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.step = 0.0
	bar.value = 100.0
	bar.custom_minimum_size = Vector2(0, 13)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _sb(Color(0.05, 0.06, 0.075, 0.85), Color(0.26, 0.34, 0.40, 0.8), 1, 3, 0, 0))
	bar.add_theme_stylebox_override("fill", _sb(color, Color(color.r, color.g, color.b, 1.0), 0, 2, 0, 0))
	group.add_child(bar)
	_bar_value_labels.append(val)
	return bar


func _build_bottom_center() -> void:
	var col := VBoxContainer.new()
	col.name = "BottomCenter"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 6)
	_root.add_child(col)
	_anchor_rect(col, 0.5, 1.0, 0.5, 1.0, -320.0, -244.0, 320.0, -10.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

	# Subtitles
	_subtitle_panel = PanelContainer.new()
	_subtitle_panel.name = "SubtitlePanel"
	_subtitle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_panel.visible = false
	_subtitle_panel.add_theme_stylebox_override("panel", _sb(Color(0.012, 0.016, 0.024, 0.82), Color(0.4, 0.55, 0.65, 0.35), 1, 6, 16, 8))
	col.add_child(_subtitle_panel)
	var sub_box := VBoxContainer.new()
	sub_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_box.add_theme_constant_override("separation", 2)
	_subtitle_panel.add_child(sub_box)
	_subtitle_speaker = _label("", 13, COL_ACCENT)
	_subtitle_speaker.name = "SubtitleSpeaker"
	_subtitle_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_box.add_child(_subtitle_speaker)
	_subtitle_text = _label("", 16, Color(0.95, 0.97, 0.99, 1.0), true)
	_subtitle_text.name = "SubtitleText"
	_subtitle_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_box.add_child(_subtitle_text)

	# Interaction prompt
	_prompt_panel = PanelContainer.new()
	_prompt_panel.name = "PromptPanel"
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.visible = false
	_prompt_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt_panel.add_theme_stylebox_override("panel", _sb(Color(0.02, 0.03, 0.04, 0.84), Color(0.9, 0.82, 0.55, 0.6), 1, 5, 14, 5))
	col.add_child(_prompt_panel)
	_prompt_label = _label("", 14, Color(1.0, 0.94, 0.72, 1.0))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_panel.add_child(_prompt_label)

	# Radio chip (M3): idle listening → local PTT transmitting → remote/Mimic traffic.
	_radio_style_idle = _sb(Color(0.04, 0.05, 0.065, 0.72), Color(0.32, 0.42, 0.50, 0.55), 1, 5, 10, 3)
	_radio_style_tx = _sb(Color(0.14, 0.08, 0.02, 0.92), Color(1.0, 0.72, 0.35, 0.85), 1, 5, 10, 3)
	_radio_style_rx = _sb(Color(0.03, 0.085, 0.115, 0.90), Color(0.45, 0.9, 1.0, 0.78), 1, 5, 10, 3)
	_radio_panel = PanelContainer.new()
	_radio_panel.name = "RadioPanel"
	_radio_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radio_panel.visible = false
	_radio_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_radio_panel.add_theme_stylebox_override("panel", _radio_style_idle)
	col.add_child(_radio_panel)
	var radio_row := HBoxContainer.new()
	radio_row.name = "RadioRow"
	radio_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radio_row.alignment = BoxContainer.ALIGNMENT_CENTER
	radio_row.add_theme_constant_override("separation", 7)
	_radio_panel.add_child(radio_row)
	_radio_bars = _RadioBars.new()
	_radio_bars.name = "RadioBars"
	_radio_bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	radio_row.add_child(_radio_bars)
	_radio_label = _label("RADIO READY  ·  HOLD V TO TALK", 12, Color(0.62, 0.70, 0.76, 0.92))
	_radio_label.name = "RadioLabel"
	radio_row.add_child(_radio_label)

	# Hotbar
	_hotbar_box = HBoxContainer.new()
	_hotbar_box.name = "Hotbar"
	_hotbar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotbar_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_hotbar_box.add_theme_constant_override("separation", 8)
	col.add_child(_hotbar_box)
	for i in range(4):
		var panel := PanelContainer.new()
		panel.name = "Slot%d" % (i + 1)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.custom_minimum_size = Vector2(HOTBAR_WIDTH, HOTBAR_HEIGHT)
		panel.size_flags_vertical = Control.SIZE_SHRINK_END
		panel.add_theme_stylebox_override("panel", _slot_style_empty)
		_hotbar_box.add_child(panel)
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 4)
		panel.add_child(v)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 4)
		v.add_child(top)
		var num := _label(str(i + 1), 11, COL_MUTED)
		num.custom_minimum_size = Vector2(10, 0)
		top.add_child(num)
		var name_l := _label("EMPTY", 11, COL_DIM)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		top.add_child(name_l)
		var count_l := _label("", 11, COL_ACCENT)
		count_l.custom_minimum_size = Vector2(22, 0)
		count_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(count_l)
		var strip := ColorRect.new()
		strip.color = Color(0.24, 0.30, 0.35, 0.4)
		strip.custom_minimum_size = Vector2(0, 4)
		strip.size_flags_vertical = Control.SIZE_SHRINK_END
		strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(strip)
		_slot_panels.append(panel)
		_slot_name_labels.append(name_l)
		_slot_count_labels.append(count_l)
		_slot_bars.append(strip)


func _build_team_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "TeamPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, COL_BORDER, 1, 6, 12, 8))
	_root.add_child(panel)
	# Fixed width, bottom-anchored, height follows content (grows upward as the squad grows).
	_anchor_rect(panel, 1.0, 1.0, 1.0, 1.0, -252.0, -12.0, -14.0, -12.0, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BEGIN)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 1)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var title := _label("SQUAD", 12, COL_ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_team_count_label = _label("0 / 8", 10, COL_MUTED)
	head.add_child(_team_count_label)
	_team_box = VBoxContainer.new()
	_team_box.name = "TeamList"
	_team_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_team_box.add_theme_constant_override("separation", 3)
	box.add_child(_team_box)


func _build_airlock_banner() -> void:
	# Full-width transparent holder keeps the banner centered at its natural width.
	var holder := HBoxContainer.new()
	holder.name = "AirlockBannerHolder"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(holder)
	_anchor_rect(holder, 0.5, 0.0, 0.5, 0.0, -330.0, 10.0, 330.0, 10.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)

	_airlock_panel = PanelContainer.new()
	_airlock_panel.name = "AirlockBanner"
	_airlock_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_airlock_panel.visible = false
	_airlock_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_airlock_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_airlock_panel.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.055, 0.075, 0.9), Color(0.45, 0.9, 1.0, 0.6), 1, 6, 14, 7))
	holder.add_child(_airlock_panel)
	_airlock_label = _label("AIRLOCK", 13, COL_ACCENT)
	_airlock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_airlock_panel.add_child(_airlock_label)


func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_crosshair)
	_anchor_rect(_crosshair, 0.5, 0.5, 0.5, 0.5, -22.0, -22.0, 22.0, 22.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)

	var dot := ColorRect.new()
	dot.color = Color(0.93, 0.98, 1.0, 0.92)
	dot.position = Vector2(20.0, 20.0)
	dot.size = Vector2(4.0, 4.0)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(dot)
	var tick_col := Color(0.86, 0.95, 1.0, 0.68)
	var ticks: Array = [
		[Vector2(21.0, 5.0), Vector2(2.0, 9.0)],
		[Vector2(21.0, 30.0), Vector2(2.0, 9.0)],
		[Vector2(5.0, 21.0), Vector2(9.0, 2.0)],
		[Vector2(30.0, 21.0), Vector2(9.0, 2.0)],
	]
	for t in ticks:
		var pair: Array = t as Array
		var r := ColorRect.new()
		r.color = tick_col
		r.position = pair[0] as Vector2
		r.size = pair[1] as Vector2
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.add_child(r)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.name = "PauseFallbackOverlay"
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_root.add_child(_pause_overlay)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.012, 0.018, 0.80)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.custom_minimum_size = Vector2(520, 0)
	frame.add_theme_stylebox_override("panel", _sb(Color(0.045, 0.058, 0.072, 0.985), COL_BORDER, 1, 10, 26, 20))
	center.add_child(frame)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	frame.add_child(box)

	var title := _label("PAUSED", 34, COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var note := _label("The descent keeps moving — Echo Descent never pauses the simulation in co-op. Your squad is still out there.", 13, COL_MUTED, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)

	var rule := ColorRect.new()
	rule.color = Color(0.30, 0.42, 0.50, 0.5)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(grid)
	var controls: Array = [
		["W A S D", "Move"],
		["Shift", "Sprint"],
		["Ctrl / C", "Crouch"],
		["F", "Flashlight"],
		["E", "Interact / pick up"],
		["LMB", "Use hotbar item"],
		["G", "Drop selected item"],
		["1 – 4", "Select hotbar slot"],
		["V (hold)", "Radio push-to-talk"],
		["Esc", "Resume"],
	]
	for pair_v in controls:
		var pair: Array = pair_v as Array
		var k := _label(str(pair[0]), 12, Color(0.65, 0.93, 1.0, 1.0))
		k.custom_minimum_size = Vector2(96, 0)
		grid.add_child(k)
		grid.add_child(_label(str(pair[1]), 12, Color(0.82, 0.88, 0.92, 1.0)))

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(gap)

	var buttons := HBoxContainer.new()
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 14)
	box.add_child(buttons)

	var resume_btn := _make_button("RESUME", true)
	resume_btn.name = "FallbackResumeButton"
	resume_btn.pressed.connect(_resume_from_pause)
	buttons.add_child(resume_btn)

	var leave_btn := _make_button("LEAVE TO MAIN MENU", false)
	leave_btn.name = "FallbackLeaveButton"
	leave_btn.pressed.connect(_leave_from_pause)
	buttons.add_child(leave_btn)


# ===========================================================================
# Pause handling (Esc)
# ===========================================================================

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if not event.is_action_pressed("pause"):
		return
	if str(GameSession.scene_id) == "main_menu":
		return
	_handle_pause_pressed()
	if get_viewport() != null:
		get_viewport().set_input_as_handled()


func _handle_pause_pressed() -> void:
	# 1) An open PauseMenu always owns the toggle, even though it holds a UI block itself.
	if _pause_menu_active():
		_pause_menu_close()
		return
	# 2) Fallback inline overlay (only used when pause_menu.gd is unavailable).
	if _pause_open:
		_resume_from_pause()
		return
	# 3) Another modal (HubUI / AirlockUI terminal, HostSettings) owns Esc. HubUI and
	#    AirlockUI close their modal on Esc; HUD must not open pause on top of them.
	if GameSession.is_ui_blocked():
		return
	if _get_local_player() == null:
		return
	# 4) Preferred path: the dedicated PauseMenu (CanvasLayer 30, child of HUD).
	if _ensure_pause_menu():
		_pause_menu_open()
		return
	# 5) Last-resort inline fallback.
	_pause_open = true
	if _pause_overlay != null:
		_pause_overlay.visible = true
	GameSession.push_ui_block()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _ensure_pause_menu() -> bool:
	if _pause_menu != null and is_instance_valid(_pause_menu):
		return true
	_pause_menu = null
	if not ResourceLoader.exists(PAUSE_MENU_PATH):
		return false
	var res: Resource = load(PAUSE_MENU_PATH)
	if res == null or not (res is Script):
		return false
	var inst: Variant = (res as Script).new()
	if inst == null or not (inst is Node):
		return false
	_pause_menu = inst as Node
	if _pause_menu is CanvasLayer:
		(_pause_menu as CanvasLayer).layer = 30
	add_child(_pause_menu)
	return true


func _pause_menu_active() -> bool:
	if _pause_menu == null or not is_instance_valid(_pause_menu):
		return false
	if _pause_menu.has_method("is_open"):
		var v: Variant = _pause_menu.call("is_open")
		if typeof(v) == TYPE_BOOL:
			return bool(v)
	return false


func _pause_menu_open() -> void:
	if _pause_menu == null or not is_instance_valid(_pause_menu):
		return
	if _pause_menu.has_method("open_menu"):
		_pause_menu.call("open_menu")
	elif _pause_menu.has_method("open_pause"):
		_pause_menu.call("open_pause")


func _pause_menu_close() -> void:
	if _pause_menu == null or not is_instance_valid(_pause_menu):
		return
	if _pause_menu.has_method("close_menu"):
		_pause_menu.call("close_menu")
	elif _pause_menu.has_method("resume"):
		_pause_menu.call("resume")


func _resume_from_pause() -> void:
	if not _pause_open:
		return
	_pause_open = false
	if _pause_overlay != null:
		_pause_overlay.visible = false
	_pop_ui_block()
	if _get_local_player() != null and not GameSession.is_ui_blocked():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _leave_from_pause() -> void:
	if _pause_open:
		_pause_open = false
		if _pause_overlay != null:
			_pause_overlay.visible = false
		_pop_ui_block()
	if NetworkManager.is_host():
		GameSession.host_return_to_menu()
	else:
		GameSession.client_return_to_menu()


func _pop_ui_block() -> void:
	if GameSession.has_method("pop_ui_block"):
		GameSession.pop_ui_block()


# ===========================================================================
# Per-frame visual updates
# ===========================================================================

func _update_overlays(delta: float) -> void:
	# Hallucination tint
	var total_halluc: float = maxf(_halluc_timer, _player_halluc)
	if total_halluc > 0.01:
		_halluc_timer = maxf(0.0, _halluc_timer - delta)
		var pulse: float = 0.5 + 0.5 * sin(_anim_clock * 6.1) * sin(_anim_clock * 1.9 + 0.7)
		var alpha: float = lerpf(0.09, 0.30, pulse)
		var mix: float = 0.5 + 0.5 * sin(_anim_clock * 0.85)
		var tint: Color = COL_HALLUC_A.lerp(COL_HALLUC_B, mix)
		_halluc_rect.color = Color(tint.r, tint.g, tint.b, alpha)
		_halluc_rect.visible = true
	elif _halluc_rect.visible:
		_halluc_rect.visible = false

	# Damage vignette fade
	if _damage_alpha > 0.0:
		_damage_alpha = maxf(0.0, _damage_alpha - delta / 0.55)
		_damage_rect.color = Color(0.85, 0.06, 0.05, _damage_alpha * 0.5)
		_damage_rect.visible = true
	elif _damage_rect.visible:
		_damage_rect.visible = false

	# Crosshair visibility
	var show_cross: bool = false
	if _get_local_player() != null and _is_player_alive():
		if not _pause_open and not _pause_menu_active() and not GameSession.is_ui_blocked() and str(GameSession.scene_id) != "main_menu":
			show_cross = true
	if _crosshair != null and _crosshair.visible != show_cross:
		_crosshair.visible = show_cross

	# Radio chip animation: local PTT pulses strongly, traffic pulses softly, idle is calm.
	if _radio_panel != null and _radio_panel.visible:
		var bars_active: bool = _radio_state == "tx" or _radio_state == "rx"
		if _radio_state == "tx":
			_radio_label.modulate.a = 0.70 + 0.30 * (0.5 + 0.5 * sin(_anim_clock * 9.0))
			_radio_panel.modulate.a = 1.0
		elif _radio_state == "rx":
			_radio_label.modulate.a = 0.82 + 0.18 * (0.5 + 0.5 * sin(_anim_clock * 4.6))
			_radio_panel.modulate.a = 0.88 + 0.12 * (0.5 + 0.5 * sin(_anim_clock * 3.4))
		else:
			_radio_label.modulate.a = 1.0
			_radio_panel.modulate.a = 1.0
		if _radio_bars != null:
			_radio_bars.active = bars_active
			_radio_bars.traffic = _radio_state == "rx"
			if _radio_state == "tx":
				_radio_bars.color = Color(1.0, 0.80, 0.42, 1.0)
			elif _radio_state == "rx":
				_radio_bars.color = Color(0.62, 0.92, 1.0, 1.0)
			else:
				_radio_bars.color = Color(0.62, 0.70, 0.76, 0.92)
			_radio_bars.phase = _anim_clock
			_radio_bars.queue_redraw()


func _update_subtitles(delta: float) -> void:
	if _sub_timer > 0.0:
		_sub_timer -= delta
		if _sub_timer <= 0.0:
			_sub_timer = 0.0
			_show_next_subtitle()
	elif _sub_current.is_empty() and not _sub_queue.is_empty():
		_show_next_subtitle()


func _show_next_subtitle() -> void:
	if _subtitle_panel == null:
		return
	if _sub_queue.is_empty():
		_sub_current = {}
		_sub_timer = 0.0
		_subtitle_panel.visible = false
		return
	var item: Dictionary = _sub_queue.pop_front()
	_sub_current = item
	_sub_timer = float(item.get("duration", 3.5))
	var speaker: String = str(item.get("speaker", "")).strip_edges()
	if speaker == "":
		_subtitle_speaker.text = ""
		_subtitle_speaker.visible = false
	else:
		_subtitle_speaker.text = speaker.to_upper()
		_subtitle_speaker.add_theme_color_override("font_color", _speaker_color(speaker))
		_subtitle_speaker.visible = true
	_subtitle_text.text = str(item.get("text", ""))
	_subtitle_panel.visible = true


func _speaker_color(speaker: String) -> Color:
	var key: String = speaker.strip_edges().to_lower()
	if key == "":
		return COL_ACCENT
	if key == "mimic" or key.find("mimic") >= 0 or key.find("static") >= 0 or key.find("unknown") >= 0 or key.find("???") >= 0:
		return Color(1.0, 0.40, 0.36, 1.0)
	if key.find("radio") >= 0 or key.find("intercom") >= 0:
		return Color(1.0, 0.78, 0.35, 1.0)
	if key.find("director") >= 0 or key.find("system") >= 0 or key.find("echo") >= 0 or key.find("pa") == 0:
		return Color(0.76, 0.62, 1.0, 1.0)
	var palette: Array[Color] = [
		Color(0.45, 0.9, 1.0, 1.0), Color(0.55, 0.95, 0.65, 1.0), Color(1.0, 0.82, 0.45, 1.0),
		Color(1.0, 0.62, 0.78, 1.0), Color(0.70, 0.78, 1.0, 1.0), Color(1.0, 0.70, 0.50, 1.0),
	]
	return palette[absi(hash(key)) % palette.size()]


func _update_notifications(delta: float) -> void:
	var i: int = 0
	while i < _notifs.size():
		var entry: Dictionary = _notifs[i]
		var t: float = float(entry.get("t", 0.0)) - delta
		entry["t"] = t
		_notifs[i] = entry
		var node_v: Variant = entry.get("node")
		if t <= 0.0 or node_v == null or not is_instance_valid(node_v):
			if node_v != null and is_instance_valid(node_v) and node_v is Node:
				(node_v as Node).queue_free()
			_notifs.remove_at(i)
			continue
		if t < NOTIFICATION_FADE and node_v is CanvasItem:
			(node_v as CanvasItem).modulate.a = clampf(t / NOTIFICATION_FADE, 0.0, 1.0)
		i += 1


# ===========================================================================
# Polling (10 Hz) + signal-driven refreshes
# ===========================================================================

func _poll_state() -> void:
	if not is_inside_tree() or _root == null:
		return
	var player: Node = _get_local_player()
	if player != _bound_player:
		_bind_player(player)
	var scene_id: String = str(GameSession.scene_id)
	_update_zone(scene_id)
	_update_objective(scene_id)
	_update_resources()
	_update_player_state(player)
	_update_hotbar(player)
	_update_team()
	_update_airlock_banner()


func _update_zone(scene_id: String) -> void:
	var text: String = ""
	if scene_id == "hub":
		text = "SURFACE COMMAND HUB"
	elif scene_id == "facility":
		text = "DESCENT — FLOOR %d" % int(GameSession.floor_depth)
	elif scene_id == "airlock":
		text = "AIRLOCK — FLOOR %d CLEARED" % int(GameSession.floor_depth)
	if text != _last_zone_text:
		_last_zone_text = text
		_zone_label.text = text


func _update_objective(scene_id: String) -> void:
	var obj: String = ""
	var root: Variant = GameSession.current_scene_root
	if root != null and is_instance_valid(root) and root is Object and (root as Object).has_method("get_objective_text"):
		var raw: Variant = (root as Object).call("get_objective_text")
		if typeof(raw) == TYPE_STRING:
			obj = str(raw).strip_edges()
	if obj == "":
		if scene_id == "facility":
			obj = "Restore power, sync both consoles and reach the Airlock Elevator."
		elif scene_id == "airlock":
			obj = "Spend Research at the Vending Terminal, Ready up at the Ready Console, then descend."
		elif scene_id == "hub":
			obj = "Prepare at the terminals, then ride the Descent Elevator to begin a run."
	if _objective_label.text != obj:
		_objective_label.text = obj
	_objective_label.visible = obj != ""


func _update_resources() -> void:
	_research_label.text = str(int(GameSession.research_total))
	_scrap_label.text = str(int(GameSession.scrap_total))
	var core: int = 0
	if NetworkManager.has_method("get_core_data"):
		var cv: Variant = NetworkManager.call("get_core_data")
		if typeof(cv) == TYPE_INT or typeof(cv) == TYPE_FLOAT:
			core = int(cv)
	_core_label.text = str(core)


func _update_player_state(player: Node) -> void:
	if player == null:
		_death_overlay.visible = false
		_set_bar(_bar_health, _val_health, 0.0, 100.0, "0 / 100")
		_set_bar(_bar_stamina, _val_stamina, 0.0, 100.0, "0 / 100")
		_set_bar(_bar_battery, _val_battery, 0.0, 100.0, "0%")
		_last_health = -1.0
		_player_halluc = 0.0
		_set_prompt(false, "")
		_radio_has_walkie = false
		_radio_tx_player = false
		_radio_tx_voice = false
		_radio_traffic_until_msec = 0
		_refresh_radio_chip()
		_set_radar(false, [], 0.0)
		_hp_low_state = false
		_bat_low_state = false
		return

	var alive: bool = _is_player_alive(player)
	_death_overlay.visible = not alive

	var max_hp: float = _player_max(player, "max_health", "get_max_health", 100.0)
	var hp: float = clampf(_player_float(player, "health", max_hp), 0.0, max_hp)
	var max_st: float = _player_max(player, "max_stamina", "get_max_stamina", 100.0)
	var st: float = clampf(_player_float(player, "stamina", max_st), 0.0, max_st)
	var max_bat: float = _player_max(player, "max_battery", "get_max_battery", 100.0)
	var bat: float = clampf(_player_float(player, "flashlight_battery", max_bat), 0.0, max_bat)

	_set_bar(_bar_health, _val_health, hp, max_hp, "%d / %d" % [int(ceil(hp)), int(round(max_hp))])
	_set_bar(_bar_stamina, _val_stamina, st, max_st, "%d / %d" % [int(ceil(st)), int(round(max_st))])
	_set_bar(_bar_battery, _val_battery, bat, max_bat, "%d%%" % int(round(bat)))

	# Low-resource value label coloring (only touch theme when state flips).
	var hp_low: bool = alive and max_hp > 0.0 and hp <= max_hp * 0.3
	if hp_low != _hp_low_state:
		_hp_low_state = hp_low
		_val_health.add_theme_color_override("font_color", COL_DANGER if hp_low else Color(1.0, 0.62, 0.58, 1.0))
	var bat_low: bool = alive and max_bat > 0.0 and bat <= max_bat * 0.2
	if bat_low != _bat_low_state:
		_bat_low_state = bat_low
		_val_battery.add_theme_color_override("font_color", COL_DANGER if bat_low else Color(0.55, 0.92, 1.0, 1.0))

	# Damage vignette flash on health drop.
	if _last_health >= 0.0 and hp < _last_health - 0.5:
		flash_damage()
	_last_health = hp

	_player_halluc = maxf(0.0, _player_float(player, "hallucination_time", 0.0))

	# Interaction prompt.
	var prompt: String = ""
	var pv: Variant = player.get("current_prompt")
	if typeof(pv) == TYPE_STRING:
		prompt = str(pv).strip_edges()
	_set_prompt(alive and prompt != "" and not GameSession.is_ui_blocked(), _format_prompt(prompt))

	# Radio chip (M3): local PTT from the player flag and/or VoiceService, optional
	# remote-traffic hooks, and an idle "listening" chip while carrying a walkie-talkie.
	_radio_has_walkie = _player_has_item(player, "walkie_talkie")
	var transmitting: bool = false
	var rv: Variant = player.get("radio_active")
	if typeof(rv) == TYPE_BOOL:
		transmitting = bool(rv)
	_radio_tx_player = transmitting
	var vs_radio: Node = get_node_or_null("/root/VoiceService")
	if vs_radio != null:
		if vs_radio.has_method("is_radio_transmitting"):
			var tv: Variant = vs_radio.call("is_radio_transmitting")
			if typeof(tv) == TYPE_BOOL:
				_radio_tx_voice = bool(tv)
		var mv: Variant = vs_radio.get("mic_available")
		if typeof(mv) == TYPE_BOOL:
			_radio_mic_ok = bool(mv)
	if _radio_traffic_until_msec > 0 and _radio_traffic_until_msec <= Time.get_ticks_msec():
		_radio_traffic_until_msec = 0
	_refresh_radio_chip()

	# Motion sensor pings.
	var sensor_time: float = maxf(0.0, _player_float(player, "motion_sensor_time", 0.0))
	if alive and sensor_time > 0.0:
		_update_radar(player, sensor_time)
	else:
		_set_radar(false, [], 0.0)


func _format_prompt(raw: String) -> String:
	if raw == "":
		return ""
	var low: String = raw.to_lower()
	if low.find("[e]") >= 0 or low.find("(e)") >= 0 or low.find("e)") >= 0 or low.find("[e") >= 0:
		return raw
	return "[E] %s" % raw


func _set_prompt(show: bool, text: String) -> void:
	if _prompt_panel == null:
		return
	_prompt_panel.visible = show and text != ""
	if _prompt_label.text != text:
		_prompt_label.text = text


## True when the player's inventory holds at least one of `item_id` (guarded dynamic access).
func _player_has_item(player: Node, item_id: String) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var inv: Variant = player.get("inventory")
	if inv == null or not (inv is Object):
		return false
	var io: Object = inv as Object
	if io.has_method("has_item"):
		var hv: Variant = io.call("has_item", item_id)
		if typeof(hv) == TYPE_BOOL:
			return bool(hv)
	var sl: Variant = io.get("slots")
	if typeof(sl) == TYPE_ARRAY:
		for entry in (sl as Array):
			if typeof(entry) == TYPE_DICTIONARY and str((entry as Dictionary).get("id", "")) == item_id:
				return true
	return false


func _set_bar(bar: ProgressBar, val_label: Label, value: float, max_value: float, text: String) -> void:
	if bar == null:
		return
	var m: float = maxf(max_value, 0.001)
	if not is_equal_approx(bar.max_value, m):
		bar.max_value = m
	if not is_equal_approx(bar.value, clampf(value, 0.0, m)):
		bar.value = clampf(value, 0.0, m)
	if val_label != null and val_label.text != text:
		val_label.text = text


# ===========================================================================
# Hotbar
# ===========================================================================

func _update_hotbar(player: Node) -> void:
	var slots: Array = []
	var selected: int = -1
	if player != null:
		var sv: Variant = player.get("selected_slot")
		if typeof(sv) == TYPE_INT or typeof(sv) == TYPE_FLOAT:
			selected = int(sv)
		if not _is_player_alive(player):
			selected = -1
		var inv: Variant = player.get("inventory")
		if inv != null and inv is Object:
			var sl: Variant = (inv as Object).get("slots")
			if typeof(sl) == TYPE_ARRAY:
				slots = sl as Array

	var sig_parts: PackedStringArray = PackedStringArray()
	sig_parts.append(str(selected))
	for i in range(4):
		var id_s: String = ""
		var count_s: int = 0
		if i < slots.size() and typeof(slots[i]) == TYPE_DICTIONARY:
			var sd: Dictionary = slots[i] as Dictionary
			id_s = str(sd.get("id", ""))
			var cv: Variant = sd.get("count", 0)
			if typeof(cv) == TYPE_INT or typeof(cv) == TYPE_FLOAT:
				count_s = int(cv)
		sig_parts.append("%s:%d" % [id_s, count_s])
	var sig: String = "|".join(sig_parts)
	if sig == _hotbar_sig:
		return
	_hotbar_sig = sig

	for i in range(4):
		var item_id: String = ""
		var count: int = 0
		if i < slots.size() and typeof(slots[i]) == TYPE_DICTIONARY:
			var sd2: Dictionary = slots[i] as Dictionary
			item_id = str(sd2.get("id", ""))
			var cv2: Variant = sd2.get("count", 0)
			if typeof(cv2) == TYPE_INT or typeof(cv2) == TYPE_FLOAT:
				count = int(cv2)
		var is_sel: bool = i == selected
		var filled: bool = item_id != ""
		if filled:
			var info: Dictionary = _get_item_info(item_id)
			var display_name: String = ""
			if not info.is_empty():
				var nv: Variant = info.get("name", "")
				if nv != null:
					display_name = str(nv)
			if display_name == "":
				display_name = _humanize_id(item_id)
			var item_color: Color = Color(0.55, 0.68, 0.78, 0.85)
			if not info.is_empty():
				var colv: Variant = info.get("color", null)
				if typeof(colv) == TYPE_COLOR:
					item_color = colv as Color
			_slot_panels[i].add_theme_stylebox_override("panel", _slot_style_selected if is_sel else _slot_style_filled)
			_slot_name_labels[i].text = display_name.to_upper()
			_slot_name_labels[i].add_theme_color_override("font_color", Color(0.97, 1.0, 1.0, 1.0) if is_sel else COL_TEXT)
			_slot_count_labels[i].text = ("x%d" % count) if count > 1 else ""
			_slot_bars[i].color = Color(item_color.r, item_color.g, item_color.b, 0.95 if is_sel else 0.72)
		else:
			_slot_panels[i].add_theme_stylebox_override("panel", _slot_style_selected if is_sel else _slot_style_empty)
			_slot_name_labels[i].text = "EMPTY"
			_slot_name_labels[i].add_theme_color_override("font_color", Color(0.66, 0.78, 0.86, 0.9) if is_sel else Color(0.42, 0.50, 0.57, 0.7))
			_slot_count_labels[i].text = ""
			_slot_bars[i].color = Color(0.24, 0.30, 0.35, 0.35)


func _get_item_info(item_id: String) -> Dictionary:
	if item_id == "":
		return {}
	if not _item_db_checked:
		_item_db_checked = true
		if ResourceLoader.exists(ITEM_DB_PATH):
			var res: Resource = load(ITEM_DB_PATH)
			if res != null and res is Script and (res as Script).has_method("get_item"):
				_item_db_script = res as Script
	if _item_db_script == null:
		return {}
	var r: Variant = _item_db_script.call("get_item", item_id)
	if typeof(r) == TYPE_DICTIONARY:
		return r as Dictionary
	return {}


func _humanize_id(item_id: String) -> String:
	var parts: PackedStringArray = item_id.split("_", false)
	var out: PackedStringArray = PackedStringArray()
	for p in parts:
		var s: String = str(p)
		if s.length() > 0:
			out.append(s.substr(0, 1).to_upper() + s.substr(1))
	return " ".join(out)


# ===========================================================================
# Squad list
# ===========================================================================

func _update_team() -> void:
	if _team_box == null:
		return
	var roster: Dictionary = {}
	if NetworkManager.has_method("get_players"):
		var rv: Variant = NetworkManager.call("get_players")
		if typeof(rv) == TYPE_DICTIONARY:
			roster = rv as Dictionary
	var in_airlock: bool = str(GameSession.phase) == "airlock"
	var ready_map: Dictionary = {}
	if in_airlock and GameSession.has_method("get_airlock_status"):
		var st_v: Variant = GameSession.call("get_airlock_status")
		if typeof(st_v) == TYPE_DICTIONARY:
			var st: Dictionary = st_v as Dictionary
			var rm: Variant = st.get("ready", {})
			if typeof(rm) == TYPE_DICTIONARY:
				ready_map = rm as Dictionary
	var ids: Array = roster.keys()
	ids.sort()
	var my_id: int = 1
	if NetworkManager.has_method("get_local_peer_id"):
		var mv: Variant = NetworkManager.call("get_local_peer_id")
		if typeof(mv) == TYPE_INT or typeof(mv) == TYPE_FLOAT:
			my_id = int(mv)

	var sig_parts: PackedStringArray = PackedStringArray()
	sig_parts.append(str(my_id))
	sig_parts.append("1" if in_airlock else "0")
	for pid_v in ids:
		var pid: int = int(pid_v)
		var info_v: Variant = roster.get(pid_v)
		if typeof(info_v) != TYPE_DICTIONARY:
			info_v = roster.get(pid)
		if typeof(info_v) != TYPE_DICTIONARY:
			continue
		var inf: Dictionary = info_v as Dictionary
		var col_v: Variant = inf.get("suit_color", null)
		var col_hex: String = ""
		if typeof(col_v) == TYPE_COLOR:
			col_hex = (col_v as Color).to_html(false)
		sig_parts.append("%d:%s:%s:%s:%s" % [
			pid,
			str(inf.get("name", "")),
			col_hex,
			str(inf.get("alive", true)),
			str(_ready_for(ready_map, pid)),
		])
	var sig: String = "|".join(sig_parts)
	if sig == _team_sig:
		return
	_team_sig = sig

	for ch in _team_box.get_children():
		_team_box.remove_child(ch)
		ch.queue_free()
	_team_count_label.text = "%d / %d" % [ids.size(), GameConfig.MAX_PLAYERS]
	if ids.is_empty():
		_team_box.add_child(_label("No squad data", 11, COL_MUTED))
		return

	for pid_v in ids:
		var pid: int = int(pid_v)
		var raw_v: Variant = roster.get(pid_v)
		if typeof(raw_v) != TYPE_DICTIONARY:
			raw_v = roster.get(pid)
		if typeof(raw_v) != TYPE_DICTIONARY:
			continue
		var inf2: Dictionary = raw_v as Dictionary
		var alive_v: Variant = inf2.get("alive", true)
		var alive: bool = bool(alive_v) if typeof(alive_v) == TYPE_BOOL else true
		var name_text: String = str(inf2.get("name", "")).strip_edges()
		if name_text == "":
			name_text = "Operator"
		if pid == my_id:
			name_text += " (you)"
		var col: Color = Color(0.72, 0.82, 0.88, 1.0)
		var cv: Variant = inf2.get("suit_color", null)
		if typeof(cv) == TYPE_COLOR:
			col = cv as Color
		if not alive:
			col = Color(0.47, 0.51, 0.55, 1.0)

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		var sw := ColorRect.new()
		sw.color = col
		sw.custom_minimum_size = Vector2(6, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sw)
		var nl := _label(name_text, 12, col)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(nl)

		var status: String = ""
		var status_col: Color = COL_MUTED
		if not alive:
			status = "DEAD"
			status_col = Color(0.88, 0.44, 0.40, 1.0)
		elif in_airlock:
			if _ready_for(ready_map, pid):
				status = "READY ✓"
				status_col = COL_OK
			else:
				status = "WAITING"
				status_col = COL_MUTED
		elif pid == 1:
			status = "HOST"
			status_col = Color(0.62, 0.80, 0.90, 1.0)
		if status != "":
			var sl := _label(status, 10, status_col)
			sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(sl)
		_team_box.add_child(row)


func _ready_for(ready_map: Dictionary, pid: int) -> bool:
	var v: Variant = ready_map.get(pid, ready_map.get(str(pid), false))
	return typeof(v) == TYPE_BOOL and bool(v)


# ===========================================================================
# Airlock banner
# ===========================================================================

func _update_airlock_banner() -> void:
	if _airlock_panel == null:
		return
	var in_airlock: bool = str(GameSession.phase) == "airlock" or str(GameSession.scene_id) == "airlock"
	if not in_airlock or not GameSession.has_method("get_airlock_status"):
		_airlock_panel.visible = false
		return
	var st_v: Variant = GameSession.call("get_airlock_status")
	if typeof(st_v) != TYPE_DICTIONARY:
		_airlock_panel.visible = false
		return
	var st: Dictionary = st_v as Dictionary
	var ready_count: int = int(st.get("ready_count", 0))
	var total: int = int(st.get("total", 0))
	var countdown: float = float(st.get("countdown", 0.0))
	var override_used: bool = bool(st.get("override", false))
	var all_ready: bool = bool(st.get("all_ready", false))
	var text: String = ""
	var col: Color = COL_ACCENT
	if countdown > 0.0:
		text = "AIRLOCK SECURED  ·  ALL SURVIVORS READY  ·  DESCENDING IN %d…" % int(ceil(countdown))
		col = COL_OK
	elif all_ready:
		text = "AIRLOCK SECURED  ·  ALL SURVIVORS READY"
		col = COL_OK
	elif override_used:
		text = "AIRLOCK  ·  HOST OVERRIDE USED  ·  READY %d / %d" % [ready_count, total]
		col = COL_WARN
	else:
		text = "AIRLOCK  ·  READY CHECK %d / %d  ·  ALL SURVIVORS MUST READY UP" % [ready_count, total]
		col = COL_ACCENT
	if _airlock_label.text != text:
		_airlock_label.text = text
		_airlock_label.add_theme_color_override("font_color", col)
	_airlock_panel.visible = true


# ===========================================================================
# Motion sensor
# ===========================================================================

func _update_radar(player: Node, sensor_time: float) -> void:
	var pings: Array = []
	if player is Node3D:
		var p3: Node3D = player as Node3D
		var origin: Vector3 = p3.global_position
		var fwd3: Vector3 = -p3.global_transform.basis.z
		var fwd := Vector2(fwd3.x, fwd3.z)
		if fwd.length() < 0.001:
			fwd = Vector2(0.0, -1.0)
		fwd = fwd.normalized()
		var tree: SceneTree = get_tree()
		if tree != null:
			for node in tree.get_nodes_in_group("enemies"):
				if node == null or not is_instance_valid(node) or not (node is Node3D):
					continue
				var e3: Node3D = node as Node3D
				if not e3.is_inside_tree():
					continue
				if _enemy_is_inactive(e3):
					continue
				var to: Vector3 = e3.global_position - origin
				var dist: float = to.length()
				if dist > RADAR_RANGE_M:
					continue
				var flat := Vector2(to.x, to.z)
				var dir := fwd
				if flat.length() > 0.01:
					dir = flat.normalized()
				# 0 rad = straight ahead, positive = to the right (screen space).
				var ang: float = atan2(fwd.x * dir.y - fwd.y * dir.x, fwd.x * dir.x + fwd.y * dir.y)
				pings.append({"angle": ang, "dist": dist})
	_set_radar(true, pings, sensor_time)


func _enemy_is_inactive(enemy: Node3D) -> bool:
	if enemy.has_method("is_alive"):
		var av: Variant = enemy.call("is_alive")
		if typeof(av) == TYPE_BOOL and not bool(av):
			return true
	if enemy.has_method("is_active"):
		var acv: Variant = enemy.call("is_active")
		if typeof(acv) == TYPE_BOOL and not bool(acv):
			return true
	return false


func _set_radar(active: bool, pings: Array, time_left: float) -> void:
	if _radar == null:
		return
	_radar.active = active
	_radar.pings = pings
	_radar.time_left = time_left
	_radar.queue_redraw()


# ===========================================================================
# Small helpers
# ===========================================================================

func _get_local_player() -> Node:
	if not has_node("/root/GameSession"):
		return null
	var p: Node = GameSession.local_player
	if p != null and is_instance_valid(p):
		return p
	return null


func _is_player_alive(player: Node = null) -> bool:
	var p: Node = player
	if p == null:
		p = _get_local_player()
	if p == null:
		return false
	var v: Variant = p.get("alive")
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	return true


func _player_float(player: Node, prop: String, default_value: float) -> float:
	var v: Variant = player.get(prop)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return default_value


func _player_max(player: Node, prop: String, method: String, default_value: float) -> float:
	if player.has_method(method):
		var r: Variant = player.call(method)
		if typeof(r) == TYPE_FLOAT or typeof(r) == TYPE_INT:
			var f: float = float(r)
			if f > 0.0:
				return f
	var v: float = _player_float(player, prop, default_value)
	if v > 0.0:
		return v
	return default_value


func _anchor_rect(c: Control, al: float, at: float, ar: float, ab: float, left: float, top: float, right: float, bottom: float, grow_h: int, grow_v: int) -> void:
	c.anchor_left = al
	c.anchor_top = at
	c.anchor_right = ar
	c.anchor_bottom = ab
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom
	c.grow_horizontal = grow_h
	c.grow_vertical = grow_v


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


func _make_button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 38)
	b.add_theme_font_size_override("font_size", 13)
	var bg: Color = Color(0.10, 0.34, 0.42, 0.98) if primary else Color(0.09, 0.12, 0.145, 0.96)
	var hover: Color = Color(0.13, 0.44, 0.54, 1.0) if primary else Color(0.15, 0.2, 0.23, 0.98)
	var fg: Color = Color(0.93, 0.99, 1.0, 1.0) if primary else COL_TEXT
	b.add_theme_stylebox_override("normal", _sb(bg, COL_ACCENT if primary else Color(0.3, 0.38, 0.44, 0.95), 1, 5, 14, 8))
	b.add_theme_stylebox_override("hover", _sb(hover, COL_ACCENT, 1, 5, 14, 8))
	b.add_theme_stylebox_override("pressed", _sb(bg.darkened(0.15), COL_ACCENT, 1, 5, 14, 8))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_pressed_color", fg)
	return b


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
# Motion sensor radar drawing
# ===========================================================================

class _SensorRadar extends Control:
	var pings: Array = []
	var time_left: float = 0.0
	var active: bool = false

	const RANGE_M := 16.0
	const RADAR_RADIUS := 150.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if not active:
			return
		var c: Vector2 = size * 0.5
		if c.x < 1.0 or c.y < 1.0:
			return
		var font: Font = ThemeDB.fallback_font
		if font == null:
			return
		# Range rings + faint sweep.
		draw_arc(c, RADAR_RADIUS, 0.0, TAU, 72, Color(0.45, 0.9, 1.0, 0.16), 1.0, true)
		draw_arc(c, RADAR_RADIUS * 0.5, 0.0, TAU, 48, Color(0.45, 0.9, 1.0, 0.10), 1.0, true)
		var sweep: float = fposmod(time_left * 2.4, 3.0)
		draw_arc(c, RADAR_RADIUS * 0.99, sweep - 0.45, sweep, 18, Color(0.45, 0.9, 1.0, 0.22), 2.0, true)
		# Contacts.
		for p in pings:
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pd: Dictionary = p as Dictionary
			var ang: float = float(pd.get("angle", 0.0))
			var dist: float = float(pd.get("dist", 0.0))
			var radius: float = 28.0 + (RADAR_RADIUS - 28.0) * clampf(dist / RANGE_M, 0.0, 1.0)
			var pos: Vector2 = c + Vector2(sin(ang), -cos(ang)) * radius
			var col: Color = Color(1.0, 0.42, 0.36, 0.95) if dist < 6.0 else Color(1.0, 0.74, 0.36, 0.92)
			draw_circle(pos, 6.0, Color(col.r, col.g, col.b, 0.22))
			draw_circle(pos, 3.0, col)
			var txt: String = "%dm" % int(round(dist))
			draw_string(font, pos + Vector2(-24.0, 18.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 11, Color(col.r, col.g, col.b, 0.95))
		# Title under the radar ring.
		var title: String = "MOTION SENSOR  ·  %d CONTACT%s  ·  %.1fs" % [pings.size(), "" if pings.size() == 1 else "S", maxf(0.0, time_left)]
		draw_string(font, c + Vector2(-170.0, RADAR_RADIUS + 30.0), title, HORIZONTAL_ALIGNMENT_CENTER, 340.0, 12, Color(0.45, 0.9, 1.0, 0.92))


# ===========================================================================
# Radio level bars for the radio chip (four tiny animated bars, pure _draw)
# ===========================================================================

class _RadioBars extends Control:
	var active: bool = false   # true while transmitting or receiving (animated pseudo-level meter)
	var traffic: bool = false  # true for remote/Mimic traffic (softer animation)
	var color: Color = Color(0.62, 0.70, 0.76, 0.92)
	var phase: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(26, 14)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 4.0 or h < 2.0:
			return
		var bars: int = 4
		var gap: float = 2.0
		var bw: float = (w - gap * float(bars - 1)) / float(bars)
		for i in range(bars):
			var frac: float = 0.2
			if active:
				# Pseudo audio meter: two out-of-phase waves plus a per-bar phase offset.
				var speed: float = 6.0 if not traffic else 4.4
				var a: float = absf(sin(phase * (speed + float(i) * 1.9) + float(i) * 1.3))
				var b: float = absf(sin(phase * 2.9 + float(i) * 0.7))
				frac = 0.2 + 0.8 * clampf(a * 0.65 + b * 0.35, 0.0, 1.0) * (0.85 if traffic else 1.0)
			var bh: float = clampf(h * frac, 2.0, h)
			var x: float = float(i) * (bw + gap)
			var col: Color = color
			col.a = 0.95 if active else 0.42
			draw_rect(Rect2(x, h - bh, bw, bh), col)
		if not active:
			# Flat baseline underneath the idle ticks.
			draw_line(Vector2(0.0, h - 0.5), Vector2(w, h - 0.5), Color(color.r, color.g, color.b, 0.30), 1.0)
