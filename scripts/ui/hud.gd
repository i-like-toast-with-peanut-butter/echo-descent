extends CanvasLayer
## HUD — baseline in-game overlay for hub / facility / airlock (ROADMAP §5.13).
## Instantiated by GameSession as its child and added to group "hud".
## Reads GameSession.local_player / economy / airlock state and NetworkManager
## roster by polling (~10 Hz) plus signals. Never pauses the SceneTree.

const ITEM_DB_PATH := "res://scripts/items/item_database.gd"
const PAUSE_MENU_PATH := "res://scripts/ui/pause_menu.gd"

# Bunker palette (ART_DIRECTION §2.4 via UIArt / ArtTheme): graphite-green HUD plates,
# worn steel borders, bone text, muted amber/rust/moss accents, dim CRT teal readouts.
const COL_ACCENT := UIArt.AMBER
const COL_TEAL := UIArt.TEAL
const COL_TEXT := UIArt.TEXT
const COL_MUTED := UIArt.TEXT_DIM
const COL_DIM := UIArt.TEXT_FAINT
const COL_PANEL := Color(0.043, 0.055, 0.047, 0.82)
const COL_PANEL_SOLID := Color(0.055, 0.067, 0.055, 0.94)
const COL_BORDER := Color(0.290, 0.306, 0.267, 0.85)
const COL_DANGER := UIArt.RUST
const COL_WARN := UIArt.WARNING
const COL_OK := UIArt.MOSS
# Hallucination fallback tint (murky violet <-> sickly moss; used when the shader is unavailable).
const COL_HALLUC_A := Color(0.42, 0.20, 0.52, 1.0)
const COL_HALLUC_B := Color(0.24, 0.36, 0.20, 1.0)
const COL_SELECTED_BORDER := UIArt.AMBER
# Radio / walkie chip colours per state (see _refresh_radio_chip for the state table).
const COL_RADIO_IDLE := Color(0.62, 0.66, 0.58, 0.94)        # "ready": on, equipped, listening
const COL_RADIO_TX := Color(1.0, 0.80, 0.46, 1.0)            # "tx": transmitting / keyed (amber pulse)
const COL_RADIO_RX := Color(0.64, 0.82, 0.74, 1.0)           # "rx": receiving traffic (teal pulse)
const COL_RADIO_MONITOR := Color(0.56, 0.72, 0.64, 0.95)     # "monitoring": on, in pocket, listening
const COL_RADIO_OFF := Color(0.72, 0.52, 0.40, 0.92)         # "off": powered down (rust-muted)
const COL_RADIO_DEAD := Color(0.66, 0.42, 0.34, 0.95)        # "dead": 0% charge (dark rust)
const COL_RADIO_LOW := Color(0.94, 0.62, 0.32, 1.0)          # "low": <= 20% warning (amber/rust)
const COL_RADIO_HINT := Color(0.95, 0.74, 0.40, 1.0)         # "hint_equip": PTT pressed while not equipped
const RADIO_LOW_CHARGE := 20.0
const RADIO_CHARGE_MAX := 100.0

const RADAR_RANGE_M := 16.0
const HOTBAR_WIDTH := 150.0
const HOTBAR_HEIGHT := 60.0
const HALLUC_PEAK := 0.85
const SUBTITLE_MAX_QUEUE := 8
const SUBTITLE_MAX_CHARS := 240       # overlong lines are trimmed at a word boundary
const SUBTITLE_TYPE_CPS := 52.0       # typewriter reveal (chars/sec)
const SUBTITLE_TAIL := 0.45           # extra hold after duration/typing completes
const NOTIFICATION_MAX_CHARS := 190   # keeps wrapped toasts to <= 3 lines at 680 px
const NOTIFICATION_QUEUE_MAX := 6     # waiting notifications (active one not counted)
const NOTIFICATION_TYPE_CPS := 50.0   # typewriter reveal (chars/sec)
const NOTIFICATION_HOLD := 3.6        # plain toast hold after typing completes
const NOTIFICATION_HOLD_COMMAND := 5.4  # Surface Command directive hold after typing completes
const MESSAGE_FADE := 0.3             # fade-out time for borderless messages
const COMMAND_PREFIX := "SURFACE COMMAND:"
const MESSAGE_CURSOR := "_"           # blinking text cursor while typing
const TYPE_TICK_EVERY_CHARS := 4      # ui_typing_tick cadence: one quiet tick per ~4 revealed chars

# --- HUD declutter: top-left body diagram + contextual stamina bar ---
const BODY_STATUS_RECT := Rect2(16.0, 12.0, 140.0, 158.0)   # compact, top-left
const STAMINA_BAR_WIDTH := 200.0
const STAMINA_BAR_HEIGHT := 5.0
const STAMINA_FADE_DELAY := 3.0       # s visible after stamina returns to full / use stops
const STAMINA_FADE_DURATION := 0.5    # s fade-out once the delay expires
const NOTIF_TOP_OFFSET := 74.0        # top-centre feed moved up now the old top plates are gone

# --- Host join-address panel (automatic UPnP): compact, top-right, host only ---
const HOST_JOIN_POLL_INTERVAL := 0.2   # s between get_host_join_info() polls (signals update at once)
const HOST_JOIN_COPIED_HOLD := 1.2     # s the COPY button shows COPIED before reverting
const HOST_JOIN_PANEL_WIDTH := 268.0
const HOST_JOIN_PANEL_TOP := 12.0
const HOST_JOIN_PANEL_RIGHT := 16.0

# --- UI nodes ---
var _root: Control = null
var _halluc_rect: ColorRect = null
var _halluc_mat: ShaderMaterial = null
var _damage_rect: ColorRect = null
var _radar: _SensorRadar = null
var _death_overlay: Control = null
var _death_tint: ColorRect = null
var _death_spectate_label: Label = null
var _death_spectate_sub: Label = null
var _death_respawn_label: Label = null
var _death_channel_label: Label = null
var _death_spectate_active: bool = false
var _death_spec_text: String = ""
var _death_spec_sub: String = ""
var _death_respawn_text: String = ""
var _death_respawn_visible: bool = false
var _death_channel_text: String = ""
var _death_channel_transmitting: bool = false
var _crosshair: Control = null
var _crt_rect: ColorRect = null
var _body_status: _ChassisStatus = null
var _stamina_bar: _StaminaBar = null

# --- Host join-address panel (UPnP): nodes + last applied state / diagnostics ---
var _host_join_panel: PanelContainer = null
var _host_join_title: Label = null
var _host_join_tailnet: Label = null
var _host_join_address: Label = null
var _host_join_status: Label = null
var _host_join_fallback: Label = null
var _host_join_lan: Label = null
var _host_join_hint: Label = null
var _host_join_copy_button: Button = null
var _host_join_info: Dictionary = {}
# Private Tailscale host config (from NetworkManager; guarded; never hardcoded here).
var _host_join_tailnet_on: bool = false
var _host_join_tailnet_host: String = ""
var _host_join_tailnet_address: String = ""
var _host_join_copy_is_tailnet: bool = false
var _host_join_poll_accum: float = 0.0
var _host_join_applied_sig: String = ""
var _host_join_last_state: String = "idle"
var _host_join_forced: bool = false
var _host_join_visible: bool = false
var _host_join_copy_text: String = ""
var _host_join_copy_base_text: String = "COPY IP"
var _host_join_copied_remaining: float = 0.0
var _host_join_copied_ok: bool = true
var _host_join_announce_count: int = 0
var _host_join_first_apply: bool = true   # first visible snapshot per HUD (= scene spawn: no re-announce)
var _last_copied_text: String = ""

# Internal-only mirrors for the legacy HUD update APIs (zone / objective / unit OSD /
# resources moved out of the HUD onto Hub + Airlock world screens). Kept so callers and
# tests that invoke the update methods never crash; nothing here is rendered by the HUD.
var _last_zone_text: String = ""
var _last_objective_text: String = ""
var _unit_osd_text: String = ""
var _last_research: int = 0
var _last_scrap: int = 0
var _last_core: int = 0

var _subtitle_panel: VBoxContainer = null
var _subtitle_speaker: Label = null
var _subtitle_text: Label = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _radio_panel: PanelContainer = null
var _radio_label: Label = null
var _radio_icon: TextureRect = null
var _radio_bars: _RadioBars = null
var _radio_style_idle: StyleBoxFlat = null
var _radio_style_tx: StyleBoxFlat = null
var _radio_style_rx: StyleBoxFlat = null
var _radio_style_off: StyleBoxFlat = null
var _radio_style_monitor: StyleBoxFlat = null
var _radio_style_low: StyleBoxFlat = null

var _hotbar_box: HBoxContainer = null
var _slot_panels: Array[PanelContainer] = []
var _slot_name_labels: Array[Label] = []
var _slot_count_labels: Array[Label] = []
var _slot_sub_labels: Array[Label] = []
var _slot_bars: Array[ColorRect] = []
var _slot_icons: Array[TextureRect] = []
var _slot_style_selected: StyleBoxFlat = null
var _slot_style_filled: StyleBoxFlat = null
var _slot_style_empty: StyleBoxFlat = null

var _team_box: VBoxContainer = null
var _team_count_label: Label = null
var _team_sig: String = ""

var _airlock_panel: PanelContainer = null
var _airlock_label: Label = null
# --- Airlock autosave indicator (reads the slot file written by GameSession's autosave) ---
var _autosave_label: Label = null
var _autosave_slot: int = 0
var _autosave_start_sig: String = ""
var _autosave_last_sig: String = ""
var _autosave_archived: bool = false
var _autosave_state: String = "idle"      # idle | pending | overdue | archived
var _autosave_time_str: String = ""
var _autosave_started_msec: int = 0

var _notif_box: VBoxContainer = null
var _notif_feed: VBoxContainer = null
var _notif_prefix_label: Label = null
var _notif_body_label: Label = null
var _notif_queue: Array[Dictionary] = []
var _notif_active: Dictionary = {}
var _notif_typed: float = 0.0
var _notif_timer: float = 0.0
var _notif_phase: String = "idle"      # idle | typing | holding | fading
var _notif_clock: float = 0.0

var _pause_overlay: Control = null
var _pause_open: bool = false
var _pause_menu: Node = null

# --- Runtime state ---
var _bound_player: Node = null
var _sub_queue: Array[Dictionary] = []
var _sub_current: Dictionary = {}
var _sub_timer: float = 0.0
var _sub_typed: float = 0.0
var _sub_fade: float = 0.0
var _sub_phase: String = "idle"        # idle | typing | holding | fading
var _last_scene_id: String = ""
var _player_seen: bool = false          # a live local player has been bound at least once
var _player_alive_prev: bool = true     # for clearing subtitles on the death transition
var _halluc_timer: float = 0.0
var _halluc_total: float = 0.0
var _player_halluc: float = 0.0
var _anim_clock: float = 0.0
var _damage_alpha: float = 0.0
var _poll_accum: float = 0.0
var _last_health: float = -1.0
var _hotbar_sig: String = ""
var _item_db_script: Script = null
var _item_db_checked: bool = false

# --- Body damage diagram (cosmetic; reads health / max_health only) ---
var _damage_clock: float = 0.0
var _health_ratio_cached: float = 1.0

# --- Contextual stamina bar (hidden when full + unused, 3 s grace then fade) ---
var _stamina_ratio: float = 1.0
var _stamina_alpha: float = 0.0
var _stamina_timer: float = 0.0
var _stamina_fading: bool = false
var _stamina_active: bool = false
var _stamina_prev_ratio: float = -1.0

# --- Motion micro-feedback (Milestone 6.5: deterministic timers, no Tweens) ---
var _slot_pulse: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _slot_pulse_dur: float = UIArt.SLOT_PULSE_DURATION
var _hotbar_prev_ids: Array[String] = ["", "", "", ""]
var _hotbar_prev_counts: Array[int] = [0, 0, 0, 0]
var _hotbar_prev_selected: int = -1
var _hotbar_primed: bool = false
var _radio_flash: float = 0.0
var _radio_flash_prev_on: bool = false
var _radio_flash_prev_charge: int = -1
var _radio_flash_primed: bool = false
var _sub_blink: float = 0.0
# --- Typewriter tick cadence (ui_typing_tick; ticks only for newly revealed characters) ---
var _sub_tick_spoken: int = 0
var _sub_tick_accum: int = 0
var _notif_tick_spoken: int = 0
var _notif_tick_accum: int = 0
var _type_tick_serial: int = 0

# --- Radio indicator state (M3 + walkie power/equip/charge) ---
# _radio_state: "" (hidden) | "dead" | "off" | "tx" | "hint_equip" | "rx" | "low" | "ready" | "monitoring"
# See _refresh_radio_chip() for the priority order and exact chip texts.
var _radio_state: String = ""
var _radio_has_walkie: bool = false
var _radio_walkie_on: bool = false       # local player.walkie_on (guarded read, default false)
var _radio_walkie_equipped: bool = false # local player.walkie_equipped (true only while the walkie slot is active)
var _radio_walkie_charge: float = RADIO_CHARGE_MAX  # local player.walkie_charge 0..100 (guarded read)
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
	# Bunker theme for every Control below the HUDRoot (children inherit it).
	UIArt.apply_theme(self)
	_connect_session_signals()
	_bind_voice_radio_hooks()
	var player: Node = _get_local_player()
	if player != null:
		_bind_player(player)
	_poll_accum = 0.0
	_poll_state()
	# Host join panel: pick up a pending/ready/failed UPnP state immediately on scene spawn.
	_host_join_poll_accum = 0.0
	_poll_host_join(true)


func _exit_tree() -> void:
	# Never leak a UI block if torn down while the pause overlay is open.
	_reset_motion_fx()
	if _pause_open:
		_pause_open = false
		_pop_ui_block()


func _process(delta: float) -> void:
	_anim_clock += delta
	_update_overlays(delta)
	if not _is_motion_paused():
		_update_subtitles(delta)
		_update_notifications(delta)
		_update_motion_fx(delta)
		_update_chassis_motion(delta)
		_update_stamina_context(delta)
	_poll_accum += delta
	if _poll_accum >= 0.1:
		_poll_accum = 0.0
		_poll_state()
	# Host join panel: modest poll for UPnP state changes (signal updates arrive immediately).
	_host_join_poll_accum += delta
	if _host_join_poll_accum >= HOST_JOIN_POLL_INTERVAL:
		_poll_host_join(false)


## True while the pause overlay / pause menu owns the screen: typewriter timers, cursor
## blink and HUD pulses freeze (and were reset on open) so nothing animates or expires
## underneath the pause plate.
func _is_motion_paused() -> bool:
	return _pause_open or _pause_menu_active()


# ===========================================================================
# Public API
# ===========================================================================

func apply_hallucination(duration: float) -> void:
	_halluc_timer = maxf(_halluc_timer, clampf(duration, 0.0, 60.0))
	_halluc_total = maxf(_halluc_total, _halluc_timer)


## Queues a borderless green subtitle line (FIFO, newest wins when the queue is full).
## Lines are typed out character-by-character at SUBTITLE_TYPE_CPS, hold for
## max(duration, time-to-type) + SUBTITLE_TAIL, then fade out over MESSAGE_FADE.
## Empty text is ignored; duration clamps to 0.8..20 s; overlong lines are trimmed at a
## word boundary (<= 240 chars) so the wrapped text always fits above the prompt/hotbar.
func show_subtitle(speaker_name: String, text: String, duration: float = 3.5) -> void:
	var clean: String = _trim_subtitle_text(text)
	if clean == "":
		return
	var dur: float = clampf(duration if duration > 0.0 else 3.5, 0.8, 20.0)
	_sub_queue.append({"speaker": speaker_name, "text": clean, "duration": dur})
	while _sub_queue.size() > SUBTITLE_MAX_QUEUE:
		_sub_queue.pop_front()
	if _sub_phase == "idle" or (_sub_current.is_empty() and _sub_timer <= 0.0 and _sub_fade <= 0.0):
		_show_next_subtitle()


## Active subtitle + queue snapshot for tests / automation:
## {speaker, text, typed, total, phase ("idle"|"typing"|"holding"|"fading"), remaining,
##  queued, visible, cursor (bool), visible_text}.
func get_subtitle_state() -> Dictionary:
	var full: String = str(_sub_current.get("text", ""))
	var typed: int = clampi(int(floor(_sub_typed)), 0, full.length())
	return {
		"speaker": str(_sub_current.get("speaker", "")),
		"text": full,
		"typed": typed,
		"total": full.length(),
		"phase": _sub_phase,
		"remaining": maxf(0.0, _sub_timer),
		"queued": _sub_queue.size(),
		"visible": _subtitle_panel != null and _subtitle_panel.visible,
		"cursor": _subtitle_cursor_visible(),
		"cursor_clock": _sub_blink,
		"visible_text": full.substr(0, typed),
	}


func _subtitle_cursor_visible() -> bool:
	if _sub_phase != "typing" or _is_motion_paused():
		return false
	return UIArt.cursor_blink_on(_sub_blink)


func _trim_subtitle_text(raw: String) -> String:
	var clean: String = raw.strip_edges()
	if clean.length() <= SUBTITLE_MAX_CHARS:
		return clean
	var cut: String = clean.substr(0, SUBTITLE_MAX_CHARS)
	var sp: int = cut.rfind(" ")
	if sp >= SUBTITLE_MAX_CHARS - 40 and sp > 0:
		cut = cut.substr(0, sp)
	return cut.strip_edges() + "…"


## Clears the active subtitle and the whole queue immediately (death / scene changes).
func _clear_all_subtitles() -> void:
	_sub_queue.clear()
	_sub_current = {}
	_sub_timer = 0.0
	_sub_typed = 0.0
	_sub_fade = 0.0
	_sub_phase = "idle"
	_sub_blink = 0.0
	_sub_tick_spoken = 0
	_sub_tick_accum = 0
	_reset_subtitle_alpha()
	if _subtitle_panel != null:
		_subtitle_panel.visible = false
	if _subtitle_text != null:
		_subtitle_text.text = ""
	if _subtitle_speaker != null:
		_subtitle_speaker.text = ""
		_subtitle_speaker.visible = false


func _reset_subtitle_alpha() -> void:
	if _subtitle_text != null:
		_subtitle_text.modulate.a = 1.0
	if _subtitle_speaker != null:
		_subtitle_speaker.modulate.a = 1.0


## Drops every active/queued subtitle and notification immediately. Used when the intro
## cutscene hands the HUD back after hiding it (no stale directives from the hub load).
func clear_transient_messages() -> void:
	_clear_all_subtitles()
	_clear_all_notifications()


func _make_phosphor_label(text: String, font_size: int, color: Color, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	UIArt.style_message_label(l, font_size, color, "mono", wrap)
	return l


## Queues a borderless phosphor-green notification (no panel/box). Lines starting with
## "SURFACE COMMAND:" are directives: a tiny amber-green "SURFACE COMMAND //" prefix line
## over the bright green body. Messages are typed out one-by-one (NOTIFICATION_TYPE_CPS),
## held (NOTIFICATION_HOLD / NOTIFICATION_HOLD_COMMAND after typing completes) and faded
## over MESSAGE_FADE. Queued sequentially; the waiting queue caps at NOTIFICATION_QUEUE_MAX.
func post_notification(text: String) -> void:
	var clean: String = _trim_notification_text(text)
	if clean == "" or _notif_box == null:
		return
	var is_command: bool = clean.to_upper().begins_with(COMMAND_PREFIX)
	var body: String = clean.substr(COMMAND_PREFIX.length()).strip_edges() if is_command else clean
	if body == "" and not is_command:
		return
	_notif_queue.append({"body": body, "is_command": is_command})
	while _notif_queue.size() > NOTIFICATION_QUEUE_MAX:
		_notif_queue.pop_front()
	if _notif_phase == "idle":
		_start_next_notification()


## Active notification + queue snapshot for tests / automation:
## {active, text, body, is_command, prefix, typed, total, phase, remaining, queued,
##  cursor, visible_text}.
func get_notification_state() -> Dictionary:
	if _notif_phase == "idle" or _notif_active.is_empty():
		return {
			"active": false, "text": "", "body": "", "is_command": false, "prefix": "",
			"typed": 0, "total": 0, "phase": "idle", "remaining": 0.0,
			"queued": _notif_queue.size(), "cursor": false, "cursor_clock": 0.0,
			"visible_text": "",
		}
	var full: String = str(_notif_active.get("text", ""))
	var body: String = str(_notif_active.get("body", ""))
	var typed: int = clampi(int(floor(_notif_typed)), 0, body.length())
	return {
		"active": true,
		"text": full,
		"body": body,
		"is_command": bool(_notif_active.get("is_command", false)),
		"prefix": str(_notif_active.get("prefix", "")),
		"typed": typed,
		"total": body.length(),
		"phase": _notif_phase,
		"remaining": maxf(0.0, _notif_timer),
		"queued": _notif_queue.size(),
		"cursor": _notif_cursor_visible(),
		"cursor_clock": _notif_clock,
		"visible_text": body.substr(0, typed),
	}


func _notif_cursor_visible() -> bool:
	if _notif_phase != "typing" or _is_motion_paused():
		return false
	return UIArt.cursor_blink_on(_notif_clock)


## Quiet typewriter tick: fired only for newly revealed characters, at most once per
## TYPE_TICK_EVERY_CHARS (a large jump / fast-forward still ticks only once). Never fires
## while paused or for cursor blink alone. Deterministic pitch cycle.
func _accumulate_typing_tick(typed_i: int, subtitle: bool) -> void:
	var spoken: int = _sub_tick_spoken if subtitle else _notif_tick_spoken
	var accum: int = _sub_tick_accum if subtitle else _notif_tick_accum
	var newly: int = typed_i - spoken
	if newly <= 0:
		return
	accum += newly
	spoken = typed_i
	if accum >= TYPE_TICK_EVERY_CHARS:
		accum = 0
		_play_type_tick()
	if subtitle:
		_sub_tick_spoken = spoken
		_sub_tick_accum = accum
	else:
		_notif_tick_spoken = spoken
		_notif_tick_accum = accum


func _play_type_tick() -> void:
	if _is_motion_paused():
		return
	var pitches: Array[float] = [0.97, 1.0, 1.03, 0.99]
	var pitch: float = pitches[_type_tick_serial % pitches.size()]
	_type_tick_serial += 1
	UIArt.play_ui_typing_tick(self, pitch)


func _reset_typing_tick_state() -> void:
	_sub_tick_spoken = 0
	_sub_tick_accum = 0
	_notif_tick_spoken = 0
	_notif_tick_accum = 0


func _start_next_notification() -> void:
	if _notif_queue.is_empty():
		_notif_phase = "idle"
		_notif_active = {}
		_notif_typed = 0.0
		_notif_timer = 0.0
		_notif_tick_spoken = 0
		_notif_tick_accum = 0
		if _notif_prefix_label != null:
			_notif_prefix_label.visible = false
		if _notif_body_label != null:
			_notif_body_label.visible = false
		return
	var item: Dictionary = _notif_queue.pop_front()
	var is_cmd: bool = bool(item.get("is_command", false))
	var body: String = str(item.get("body", ""))
	var prefix: String = "SURFACE COMMAND //" if is_cmd else ""
	_notif_active = {
		"text": (COMMAND_PREFIX + " " + body) if is_cmd else body,
		"body": body,
		"is_command": is_cmd,
		"prefix": prefix,
	}
	_notif_typed = 0.0
	_notif_timer = 0.0
	_notif_clock = 0.0
	_notif_tick_spoken = 0
	_notif_tick_accum = 0
	_notif_phase = "typing"
	if _notif_prefix_label != null:
		_notif_prefix_label.text = prefix
		_notif_prefix_label.visible = is_cmd
	if _notif_body_label != null:
		var bcol: Color = UIArt.PHOSPHOR_BRIGHT if is_cmd else UIArt.PHOSPHOR
		_notif_body_label.add_theme_color_override("font_color", bcol)
		_notif_body_label.add_theme_font_size_override("font_size", 14 if is_cmd else 13)
		_notif_body_label.visible = true
	_render_notification_text()


func _render_notification_text() -> void:
	if _notif_phase == "idle" or _notif_active.is_empty():
		return
	var body: String = str(_notif_active.get("body", ""))
	if _notif_body_label == null:
		return
	var typed: int = clampi(int(floor(_notif_typed)), 0, body.length())
	var txt: String = body.substr(0, typed)
	if _notif_phase == "typing" and _notif_cursor_visible():
		txt += MESSAGE_CURSOR
	if _notif_body_label != null and _notif_body_label.text != txt:
		_notif_body_label.text = txt
	if _notif_body_label != null:
		_notif_body_label.modulate.a = 1.0
	if _notif_prefix_label != null:
		_notif_prefix_label.modulate.a = 1.0


func _clear_all_notifications() -> void:
	_notif_queue.clear()
	_notif_active = {}
	_notif_typed = 0.0
	_notif_timer = 0.0
	_notif_tick_spoken = 0
	_notif_tick_accum = 0
	_notif_phase = "idle"
	if _notif_prefix_label != null:
		_notif_prefix_label.text = ""
		_notif_prefix_label.visible = false
		_notif_prefix_label.modulate.a = 1.0
	if _notif_body_label != null:
		_notif_body_label.text = ""
		_notif_body_label.visible = false
		_notif_body_label.modulate.a = 1.0


func _trim_notification_text(raw: String) -> String:
	var clean: String = raw.strip_edges()
	if clean.length() <= NOTIFICATION_MAX_CHARS:
		return clean
	var cut: String = clean.substr(0, NOTIFICATION_MAX_CHARS)
	var sp: int = cut.rfind(" ")
	if sp >= NOTIFICATION_MAX_CHARS - 30 and sp > 0:
		cut = cut.substr(0, sp)
	return cut.strip_edges() + "…"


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


## Radio / walkie chip state for tests / automation:
##   "hidden"     - no local player, player dead, or no Walkie-Talkie in the inventory
##   "dead"       - walkie charge is 0% (must be recharged with a Battery Pack)
##   "off"        - walkie carried but powered OFF (charge > 0%)
##   "tx"         - walkie ON + equipped and keyed (local PTT or VoiceService radio_state_changed)
##   "hint_equip" - walkie ON, V held, but the walkie slot is not equipped (PTT gated)
##   "rx"         - walkie ON and remote/Mimic radio traffic is heard (any hotbar slot)
##   "low"        - walkie ON and charge <= 20% (not transmitting)
##   "ready"      - walkie ON + equipped, listening ("RADIO READY")
##   "monitoring" - walkie ON but not equipped, listening in the pocket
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
	# Core Data awards / meta purchases arrive through NetworkManager.profile_updated:
	# refresh the resource row immediately instead of waiting for the next poll tick.
	var nm: Node = get_node_or_null("/root/NetworkManager")
	if nm != null:
		_connect_obj_signal(nm, "profile_updated", "_on_profile_updated_hud")
		# Automatic UPnP mapping status (NetworkManager contract). Guarded: the signal may be
		# absent on older network builds; polling covers that case.
		_connect_obj_signal(nm, "upnp_status_changed", "_on_upnp_status_changed")


func _on_profile_updated_hud(_profile: Dictionary) -> void:
	# Resources no longer render in the HUD (Hub/Airlock wall screens own them); keep the
	# internal mirrors fresh so the legacy update APIs stay callable and consistent.
	_update_resources()
	_update_unit_osd()


func _on_local_player_spawned(player: Node) -> void:
	# New scene / new unit: never carry stale messages across the transition.
	_clear_all_subtitles()
	_clear_all_notifications()
	_player_seen = player != null
	_player_alive_prev = true
	_bind_player(player)
	_last_health = -1.0
	_poll_state()


func _on_session_subtitle(speaker_name: String, text: String, duration: float) -> void:
	show_subtitle(speaker_name, text, duration)


func _on_session_notification(text: String) -> void:
	post_notification(text)


func _on_economy_changed(research: int, scrap: int) -> void:
	# HUD shows no economy read-out any more (resources live on Hub/Airlock world screens).
	_last_research = research
	_last_scrap = scrap


func _on_run_upgrades_changed(_upgrades: Dictionary) -> void:
	_poll_state()


func _on_airlock_state_changed(_state: Dictionary) -> void:
	_update_team()
	_update_airlock_banner()


func _on_phase_changed(_phase: String) -> void:
	# Phase changes coincide with scene transitions (hub -> facility -> airlock -> menu):
	# drop any active/queued message so captions/directives never bleed into the next scene.
	_clear_all_subtitles()
	_clear_all_notifications()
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
	# Fresh bind = fresh motion trackers (first hotbar/radio update only primes) and a
	# fresh stamina context / hidden body diagram until the first poll reads the new unit.
	_reset_motion_fx()
	_hotbar_sig = ""
	_hotbar_primed = false
	_hotbar_prev_selected = -1
	_hotbar_prev_ids = ["", "", "", ""]
	_hotbar_prev_counts = [0, 0, 0, 0]
	_radio_flash_primed = false
	_radio_flash_prev_charge = -1
	_reset_stamina_context()
	_damage_clock = 0.0
	_hide_body_status()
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


## Recomputes the walkie / radio chip from the cached player state and restyles it.
## Priority (highest first):
##   hidden (dead / no Walkie-Talkie in inventory)
##   dead (0% charge) > off (powered down)
##   tx (ON + equipped + keyed) > hint_equip (ON, V held, not equipped)
##   rx (ON, remote/Mimic traffic heard) > low (ON, <= 20%) > ready (ON + equipped) / monitoring (ON, pocketed)
## Texts (percentages are the rounded 0..100 charge; "  ·  " matches the HUD read-out style):
##   dead        "WALKIE DEAD  ·  USE BATTERY PACK + USE TO POWER ON"
##   off         "WALKIE OFF  ·  84%  ·  USE TO POWER ON"
##   tx          "RADIO TRANSMITTING  ·  LIVE CHANNEL" | "RADIO KEYED  ·  NO MICROPHONE"
##               (+ "  ·  14%" appended while charge is low)
##   hint_equip  "EQUIP WALKIE + HOLD V TO REPLY"
##   rx          "RADIO TRAFFIC  ·  RECEIVING  ·  82%"
##   low         "WALKIE LOW  ·  14%  ·  CHARGE WITH BATTERY PACK"
##   ready       "RADIO READY  ·  82%  ·  HOLD V TO TALK"
##   monitoring  "RADIO MONITORING  ·  82%  ·  EQUIP + HOLD V TO REPLY"
func _refresh_radio_chip() -> void:
	if _radio_panel == null:
		return
	var alive: bool = _get_local_player() != null and _is_player_alive()
	var now_msec: int = Time.get_ticks_msec()
	var traffic: bool = alive and (_radio_traffic_until_msec > now_msec or _poll_voice_radio_traffic())
	var pct: int = clampi(int(round(_radio_walkie_charge)), 0, int(RADIO_CHARGE_MAX))
	var on: bool = _radio_walkie_on
	var equipped: bool = _radio_walkie_equipped
	var charge: float = clampf(_radio_walkie_charge, 0.0, RADIO_CHARGE_MAX)
	var low: bool = on and charge <= RADIO_LOW_CHARGE and charge > 0.0
	# PTT key state (used only for the gated "equip your walkie" hint).
	var ptt_held: bool = false
	if alive and InputMap.has_action("radio_transmit") and Input.is_action_pressed("radio_transmit"):
		ptt_held = true
	# Transmitting requires the walkie to be ON and in the active hotbar slot.
	var transmitting: bool = alive and _radio_has_walkie and on and equipped and (_radio_tx_player or _radio_tx_voice)
	var state: String = ""
	var text: String = ""
	var color: Color = COL_RADIO_IDLE
	if alive and _radio_has_walkie:
		if charge <= 0.0:
			state = "dead"
			text = "WALKIE DEAD  ·  USE BATTERY PACK + USE TO POWER ON"
			color = COL_RADIO_DEAD
		elif not on:
			state = "off"
			text = "WALKIE OFF  ·  %d%%  ·  USE TO POWER ON" % pct
			color = COL_RADIO_OFF
		elif transmitting:
			state = "tx"
			if _radio_mic_ok:
				text = "RADIO TRANSMITTING  ·  LIVE CHANNEL"
			else:
				text = "RADIO KEYED  ·  NO MICROPHONE"
			if low:
				text += "  ·  %d%%" % pct
			color = COL_RADIO_TX
		elif ptt_held and not equipped:
			# PTT while the walkie sits in the pocket: show how to reply instead of transmitting.
			state = "hint_equip"
			text = "EQUIP WALKIE + HOLD V TO REPLY"
			color = COL_RADIO_HINT
		elif traffic:
			state = "rx"
			text = "RADIO TRAFFIC  ·  RECEIVING  ·  %d%%" % pct
			color = COL_RADIO_RX
		elif low:
			state = "low"
			text = "WALKIE LOW  ·  %d%%  ·  CHARGE WITH BATTERY PACK" % pct
			color = COL_RADIO_LOW
		elif equipped:
			state = "ready"
			text = "RADIO READY  ·  %d%%  ·  HOLD V TO TALK" % pct
			color = COL_RADIO_IDLE
		else:
			state = "monitoring"
			text = "RADIO MONITORING  ·  %d%%  ·  EQUIP + HOLD V TO REPLY" % pct
			color = COL_RADIO_MONITOR
	_radio_state = state
	if state == "":
		if _radio_panel.visible:
			_radio_panel.visible = false
		return
	if not _radio_panel.visible:
		_radio_panel.visible = true
	var cur_col: Color = _radio_label.get_theme_color("font_color")
	if _radio_label.text != text or not cur_col.is_equal_approx(color):
		_radio_label.text = text
		_radio_label.add_theme_color_override("font_color", color)
	if _radio_icon != null:
		_radio_icon.modulate = Color(color.r, color.g, color.b, 0.95)
	_radio_panel.add_theme_stylebox_override("panel", _radio_box_for_state(state))
	if _radio_bars != null:
		_radio_bars.color = _radio_color_for_state(state)
		_radio_bars.active = state == "tx" or state == "rx"
		_radio_bars.traffic = state == "rx"


func _radio_color_for_state(state: String) -> Color:
	match state:
		"tx":
			return COL_RADIO_TX
		"rx":
			return COL_RADIO_RX
		"low":
			return COL_RADIO_LOW
		"hint_equip":
			return COL_RADIO_HINT
		"dead":
			return COL_RADIO_DEAD
		"off":
			return COL_RADIO_OFF
		"monitoring":
			return COL_RADIO_MONITOR
		_:
			return COL_RADIO_IDLE


func _radio_box_for_state(state: String) -> StyleBoxFlat:
	match state:
		"tx", "hint_equip":
			return _radio_style_tx
		"rx":
			return _radio_style_rx
		"off", "dead":
			return _radio_style_off
		"low":
			return _radio_style_low
		"monitoring":
			return _radio_style_monitor
		_:
			return _radio_style_idle


# ===========================================================================
# UI construction
# ===========================================================================

func _build_ui() -> void:
	# Hotbar slot plates: selected = amber lamp plate, filled = graphite plate, empty = recessed.
	_slot_style_selected = _sb(UIArt.AMBER_BG, COL_SELECTED_BORDER, 2, 2, 8, 7, true)
	_slot_style_filled = _sb(Color(0.066, 0.078, 0.066, 0.88), Color(0.290, 0.306, 0.267, 0.88), 1, 2, 8, 7, false)
	_slot_style_empty = _sb(Color(0.043, 0.050, 0.043, 0.62), Color(0.227, 0.239, 0.204, 0.60), 1, 2, 8, 7, false)

	_root = Control.new()
	_root.name = "HUDRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 1) Damage vignette.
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

	# 5) Top-left: body damage diagram (replaces the old zone/objective plate).
	_build_body_status()

	# (6 + 7 removed: resources / health-stamina-battery bars / controls hint were HUD clutter.
	#  Resources + objective + controls now live on the Hub/Airlock world screens, damage is
	#  shown by the body diagram and stamina by the contextual bottom-centre bar.)

	# 8) Bottom-center: subtitles, prompt, radio, stamina bar, hotbar.
	_build_bottom_center()

	# 9) Bottom-right: squad.
	_build_team_panel()

	# 9b) Top-right: host-only UPnP join-address panel (hidden for clients / idle).
	_build_host_join_panel()

	# 10) Airlock banner (top-center).
	_build_airlock_banner()

	# 11) Borderless phosphor-green notification feed (top-centre; moved up now the old top
	#     plates are gone, still clear of the top-left body diagram and the Airlock banner).
	_notif_box = VBoxContainer.new()
	_notif_box.name = "Notifications"
	_notif_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notif_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_notif_box.add_theme_constant_override("separation", 5)
	_root.add_child(_notif_box)
	_anchor_rect(_notif_box, 0.5, 0.0, 0.5, 0.0, -340.0, NOTIF_TOP_OFFSET, 340.0, NOTIF_TOP_OFFSET + 192.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)
	_notif_feed = VBoxContainer.new()
	_notif_feed.name = "NotificationFeed"
	_notif_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notif_feed.add_theme_constant_override("separation", 0)
	_notif_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notif_box.add_child(_notif_feed)
	_notif_prefix_label = _make_phosphor_label("", 10, UIArt.PHOSPHOR_AMBER, false)
	_notif_prefix_label.name = "NotificationPrefix"
	_notif_prefix_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notif_prefix_label.visible = false
	_notif_feed.add_child(_notif_prefix_label)
	_notif_body_label = _make_phosphor_label("", 13, UIArt.PHOSPHOR, true)
	_notif_body_label.name = "NotificationText"
	_notif_body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notif_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notif_body_label.visible = false
	_notif_feed.add_child(_notif_body_label)

	# 12) Crosshair.
	_build_crosshair()

	# 13) Hallucination post effect (top-most normal child: the gas warps the whole read-out).
	_build_hallucination_overlay()

	# 14) Fallback pause overlay, used only if scripts/ui/pause_menu.gd is unavailable.
	#     The real PauseMenu (CanvasLayer 30) is instantiated lazily on the first Esc.
	_build_pause_overlay()

	# 15) Subtle CRT scanline / grain / vignette overlay (pure ambience, ignores the mouse).
	_build_crt_overlay()

	# 16) Death / spectate overlay is drawn above every other HUD plate (hotbar, team, prompt,
	#     notifications) so the spectate target, reboot countdown and dead-channel line stay
	#     readable over the living squad's HUD.
	if _death_overlay != null and _death_overlay.get_parent() == _root:
		_root.move_child(_death_overlay, _root.get_child_count() - 1)


## Full-rect hallucination overlay: ArtMaterials.make_hallucination() shader when available
## (warp + chroma split + violet/moss bands, driven by `intensity`), else a pulsing tint.
func _build_hallucination_overlay() -> void:
	_halluc_rect = ColorRect.new()
	_halluc_rect.name = "HallucinationOverlay"
	_halluc_mat = UIArt.hallucination_material()
	if _halluc_mat != null:
		_halluc_mat.set_shader_parameter("intensity", 0.0)
		_halluc_rect.material = _halluc_mat
		_halluc_rect.color = Color(1.0, 1.0, 1.0, 1.0)
	else:
		_halluc_rect.color = Color(COL_HALLUC_A.r, COL_HALLUC_A.g, COL_HALLUC_A.b, 0.0)
	_halluc_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_halluc_rect.visible = false
	_root.add_child(_halluc_rect)
	_halluc_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _build_crt_overlay() -> void:
	# Tuned "hud" CRT preset: soft scanlines + light grain + gentle vignette (never murky).
	_crt_rect = UIArt.crt_overlay_rect(0.33, "CrtOverlay", "hud")
	if _crt_rect == null:
		return
	_root.add_child(_crt_rect)
	_crt_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_crt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Attaches a lightweight rivet/hairline trim follower to a HUD panel (old-equipment feel).
func _add_panel_trim(panel: Control) -> void:
	if panel == null or _root == null:
		return
	var trim := _PanelTrim.new()
	trim.name = "Trim_" + str(panel.name)
	trim.target = panel
	trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(trim)


func _build_death_overlay() -> void:
	# Dead players keep watching the living squad: the overlay is now a light tint with a
	# compact top header and a bottom spectate / dead-channel / reboot panel so the
	# spectator camera view stays readable. Mouse input is ignored throughout.
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_overlay.visible = false
	_root.add_child(_death_overlay)
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_death_tint = ColorRect.new()
	_death_tint.name = "DeathTint"
	_death_tint.color = Color(0.095, 0.018, 0.014, 0.16)
	_death_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_overlay.add_child(_death_tint)
	_death_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# --- Top: compact UNIT LOST header ---
	var top_box := VBoxContainer.new()
	top_box.name = "DeathHeader"
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	top_box.add_theme_constant_override("separation", 2)
	_death_overlay.add_child(top_box)
	_anchor_rect(top_box, 0.5, 0.0, 0.5, 0.0, -430.0, 16.0, 430.0, 132.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)

	var header_row := HBoxContainer.new()
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	header_row.add_theme_constant_override("separation", 10)
	top_box.add_child(header_row)
	var skull: TextureRect = UIArt.icon_rect("skull", 34.0, Color(0.86, 0.44, 0.30, 1.0))
	skull.name = "DeathSkull"
	skull.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(skull)
	var title := _label("UNIT LOST", 32, Color(0.86, 0.44, 0.30, 1.0), false, "display_bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	title.add_theme_constant_override("shadow_outline_size", 8)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 2)
	header_row.add_child(title)

	var sub := _label("CHASSIS OFFLINE  ·  TELEMETRY ARCHIVED  ·  AWAITING RECOVERY AT AIRLOCK", 11, Color(0.78, 0.74, 0.66, 0.92), false, "mono")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_box.add_child(sub)

	# --- Bottom: spectate target, dead channel, reboot countdown + notes ---
	var panel := PanelContainer.new()
	panel.name = "DeathInfoPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIArt.style_panel(panel, "inset")
	_death_overlay.add_child(panel)
	_anchor_rect(panel, 0.5, 1.0, 0.5, 1.0, -430.0, -184.0, 430.0, -10.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

	var box := VBoxContainer.new()
	box.name = "DeathInfoBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	_death_spectate_label = _label("SPECTATING", 20, COL_ACCENT, false, "display_bold")
	_death_spectate_label.name = "SpectateLabel"
	_death_spectate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_death_spectate_label)

	_death_spectate_sub = _label("A / D  ·  MOUSE WHEEL  SWITCH UNIT  ·  MOUSE  LOOK  ·  ESC  FIELD TERMINAL", 10, COL_MUTED, false, "mono")
	_death_spectate_sub.name = "SpectateSubLabel"
	_death_spectate_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_death_spectate_sub)

	_death_respawn_label = _label("", 14, COL_WARN, false, "mono")
	_death_respawn_label.name = "RespawnLabel"
	_death_respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_respawn_label.visible = false
	box.add_child(_death_respawn_label)

	_death_channel_label = _label("DEAD CHANNEL  ·  SPEAK OR HOLD V  ·  ONLY DEAD UNITS HEAR YOU", 12, UIArt.PHOSPHOR, false, "mono")
	_death_channel_label.name = "DeadChannelLabel"
	_death_channel_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_death_channel_label)

	var warn := _label("Await recovery at the Airlock. Dead units' voices can still be used by the Mimic.", 12, Color(0.79, 0.83, 0.66, 1.0))
	warn.name = "DeathWarnLabel"
	warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(warn)

	var hint := _label("This chassis is down; the squad's recorders still hear the things wearing your voice.", 10, COL_DIM)
	hint.name = "DeathHintLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


## Refreshes the dead overlay's spectate target / reboot countdown / dead-channel line from
## the local player, GameSession and VoiceService (all guarded; safe with test doubles).
func _refresh_death_overlay_runtime(player_arg: Node = null, _alive_override: Variant = null) -> void:
	if _death_overlay == null or not _death_overlay.visible:
		return
	var player: Node = player_arg if player_arg != null else _get_local_player()
	var spec: Dictionary = {}
	if player != null and is_instance_valid(player) and player.has_method("get_spectate_state"):
		var sv: Variant = player.call("get_spectate_state")
		if sv is Dictionary:
			spec = sv
	var active: bool = bool(spec.get("active", false)) and bool(spec.get("spectating", false))
	var target_name: String = str(spec.get("target_name", "")).strip_edges()
	var target_count: int = int(spec.get("target_count", 0))
	var target_peer: int = int(spec.get("target_peer", 0))
	var spectate_text := ""
	var sub_text := ""
	if active:
		spectate_text = "SPECTATING  %s" % target_name.to_upper()
		if target_count > 1:
			var idx: int = -1
			var tv: Variant = spec.get("targets", [])
			if tv is Array:
				idx = (tv as Array).find(target_peer)
			if idx >= 0:
				spectate_text += "  ·  UNIT %d / %d" % [idx + 1, target_count]
			else:
				spectate_text += "  ·  %d UNITS" % target_count
		sub_text = "A / D or MOUSE WHEEL switch unit  ·  MOUSE look  ·  ESC field terminal"
	else:
		spectate_text = "NO LIVING UNITS  ·  AWAITING EMERGENCY REBOOT"
		sub_text = "ESC field terminal"
	var respawn_text := ""
	var respawn_visible := false
	if is_instance_valid(GameSession) and GameSession.has_method("get_squad_respawn_state"):
		var rs_v: Variant = GameSession.call("get_squad_respawn_state")
		if rs_v is Dictionary:
			var rs: Dictionary = rs_v
			if bool(rs.get("pending", false)):
				respawn_visible = true
				respawn_text = "EMERGENCY REBOOT IN %d s  ·  ALL UNITS REDEPLOY AT ENTRY" % maxi(1, int(rs.get("seconds", 1)))
	var channel_text := "DEAD CHANNEL  ·  SPEAK OR HOLD V  ·  ONLY DEAD UNITS HEAR YOU"
	var channel_tx: bool = false
	if is_instance_valid(VoiceService) and VoiceService.has_method("get_dead_voice_state"):
		var dv: Variant = VoiceService.call("get_dead_voice_state")
		if dv is Dictionary:
			channel_tx = bool((dv as Dictionary).get("transmitting", false)) or bool((dv as Dictionary).get("vad_active", false))
	if channel_tx:
		channel_text = "DEAD CHANNEL  ·  TRANSMITTING  ·  ONLY DEAD UNITS HEAR YOU"
	if _death_tint != null:
		_death_tint.color = Color(0.095, 0.018, 0.014, 0.12 if active else 0.42)
	if _death_spectate_label != null and _death_spectate_label.text != spectate_text:
		_death_spectate_label.text = spectate_text
	if _death_spectate_sub != null and _death_spectate_sub.text != sub_text:
		_death_spectate_sub.text = sub_text
	if _death_respawn_label != null:
		_death_respawn_label.visible = respawn_visible
		if _death_respawn_label.text != respawn_text:
			_death_respawn_label.text = respawn_text
	if _death_channel_label != null:
		if _death_channel_label.text != channel_text:
			_death_channel_label.text = channel_text
		_death_channel_label.add_theme_color_override("font_color", UIArt.PHOSPHOR_AMBER if channel_tx else UIArt.PHOSPHOR)
	_death_spectate_active = active
	_death_spec_text = spectate_text
	_death_spec_sub = sub_text
	_death_respawn_text = respawn_text
	_death_respawn_visible = respawn_visible
	_death_channel_text = channel_text
	_death_channel_transmitting = channel_tx


## Dead-overlay diagnostics for tests / automation.
func get_spectate_ui_state() -> Dictionary:
	return {
		"visible": _death_overlay != null and _death_overlay.visible,
		"spectating": _death_spectate_active,
		"spectate_text": _death_spec_text,
		"spectate_sub": _death_spec_sub,
		"respawn_text": _death_respawn_text,
		"respawn_visible": _death_respawn_visible,
		"dead_channel_text": _death_channel_text,
		"dead_channel_transmitting": _death_channel_transmitting,
	}


func _build_body_status() -> void:
	# Compact pure-visual top-left robot damage diagram (replaces the old zone / objective
	# plate). Reads health / max_health only; never touches gameplay state.
	_body_status = _ChassisStatus.new()
	_body_status.name = "BodyStatus"
	_body_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_status.visible = false
	_root.add_child(_body_status)
	_anchor_rect(_body_status, 0.0, 0.0, 0.0, 0.0, BODY_STATUS_RECT.position.x, BODY_STATUS_RECT.position.y, BODY_STATUS_RECT.end.x, BODY_STATUS_RECT.end.y, Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)
	_body_status.set_health_ratio(1.0)


## Updates the cosmetic body diagram from a 0..1 health ratio (HUD poll, death/revive, tests).
func _update_chassis_damage(ratio: float) -> void:
	_health_ratio_cached = clampf(ratio, 0.0, 1.0)
	if _body_status != null:
		_body_status.set_health_ratio(_health_ratio_cached)


## Deterministic test / automation driver for the body diagram: sets the health ratio and
## shows the diagram so each damage state can be inspected without a live player.
func set_health_ratio(ratio: float) -> void:
	_update_chassis_damage(ratio)
	if _body_status != null:
		_body_status.visible = true


func _hide_body_status() -> void:
	if _body_status == null:
		return
	_body_status.visible = false
	_body_status.set_health_ratio(1.0)
	_health_ratio_cached = 1.0


## True while the top-left body diagram is on screen (hidden with no bound local player /
## on scene changes; stays visible in the dead state over the death overlay).
func is_body_diagram_visible() -> bool:
	return _body_status != null and _body_status.visible and _body_status.is_visible_in_tree()


## Snapshot of the body diagram: {ratio, state, color, parts_damaged, visible, label, pulse}.
func get_damage_state() -> Dictionary:
	if _body_status == null:
		return {
			"ratio": 0.0, "state": "dead", "color": Color(0.32, 0.30, 0.28, 0.0),
			"parts_damaged": [], "visible": false, "label": "", "pulse": 0.0,
		}
	var st: Dictionary = _body_status.get_damage_state() as Dictionary
	st["visible"] = is_body_diagram_visible()
	return st


## Critical-state pulse / spark clock: advances only while the HUD runs and is not paused,
## so the damaged segments flicker deterministically and freeze underneath the pause plate.
func _update_chassis_motion(delta: float) -> void:
	if _body_status == null or not _body_status.visible:
		return
	if _body_status.state == _ChassisStatus.STATE_CRITICAL:
		_damage_clock += delta
		_body_status.set_motion_clock(_damage_clock)


## Contextual stamina bar. Reads player stamina / sprinting with guarded access, updates the
## slim bottom-centre bar and manages the 3.0 s grace timer + ~0.5 s fade:
##  - hidden (alpha 0) while stamina is full and unused
##  - visible immediately whenever stamina drops / is below max / sprinting is active
##  - stays visible (timer held at STAMINA_FADE_DELAY) while stamina is below max
##  - full + idle: counts down 3.0 s, then fades alpha to 0 over STAMINA_FADE_DURATION
##  - any new use during the fade snaps alpha back to 1 and restarts the delay
##  - frozen while paused; hides immediately on death; resets on player bind / unbind.
func _update_stamina_context(delta: float) -> void:
	if _is_motion_paused():
		return
	var player: Node = _get_local_player()
	if player == null or not is_instance_valid(player) or not _is_player_alive(player):
		var was_shown: bool = _stamina_active or _stamina_alpha > 0.0 or (_stamina_bar != null and _stamina_bar.visible)
		_stamina_prev_ratio = -1.0
		_stamina_timer = 0.0
		_stamina_fading = false
		_stamina_active = false
		_stamina_ratio = 1.0
		_stamina_alpha = 0.0
		if was_shown:
			_apply_stamina_bar(true)
		return
	var max_st: float = _player_max(player, "max_stamina", "get_max_stamina", 100.0)
	var st: float = clampf(_player_float(player, "stamina", max_st), 0.0, max_st)
	var ratio: float = clampf(st / maxf(max_st, 0.001), 0.0, 1.0)
	var sprinting: bool = false
	var sp_v: Variant = player.get("sprinting")
	if typeof(sp_v) == TYPE_BOOL:
		sprinting = bool(sp_v)
	elif player.has_method("is_sprinting"):
		var sp_m: Variant = player.call("is_sprinting")
		sprinting = typeof(sp_m) == TYPE_BOOL and bool(sp_m)
	var full: bool = ratio >= 0.9995
	var dropped: bool = _stamina_prev_ratio >= 0.0 and ratio < _stamina_prev_ratio - 0.0005
	var using: bool = sprinting or dropped or not full
	_stamina_prev_ratio = ratio
	_stamina_ratio = ratio
	if using:
		_stamina_timer = STAMINA_FADE_DELAY
		_stamina_fading = false
		_stamina_active = true
		_stamina_alpha = 1.0
	elif _stamina_active:
		var dt: float = maxf(0.0, delta)
		if dt > 0.0:
			var fade_dt: float = 0.0
			if not _stamina_fading:
				var prev_t: float = _stamina_timer
				_stamina_timer = maxf(0.0, _stamina_timer - dt)
				if _stamina_timer <= 0.0:
					_stamina_fading = true
					fade_dt = clampf(dt - prev_t, 0.0, dt)
			else:
				fade_dt = dt
			if _stamina_fading and fade_dt > 0.0:
				_stamina_alpha = maxf(0.0, _stamina_alpha - fade_dt / STAMINA_FADE_DURATION)
			if _stamina_alpha <= 0.0001:
				_stamina_alpha = 0.0
				_stamina_fading = false
				_stamina_active = false
				_stamina_timer = 0.0
	_apply_stamina_bar(false)


## Pushes the stamina state onto the slim custom-drawn bar (alpha, visibility, fill).
func _apply_stamina_bar(force_redraw: bool = false) -> void:
	if _stamina_bar == null or not is_instance_valid(_stamina_bar):
		return
	var show: bool = _stamina_alpha > 0.0001
	if _stamina_bar.visible != show:
		_stamina_bar.visible = show
		force_redraw = true
	_stamina_bar.modulate = Color(1.0, 1.0, 1.0, clampf(_stamina_alpha, 0.0, 1.0))
	_stamina_bar.set_ratio(_stamina_ratio)
	if force_redraw and show:
		_stamina_bar.queue_redraw()


## Resets the contextual stamina bar to its hidden default (player bind / scene / unbind).
func _reset_stamina_context() -> void:
	_stamina_prev_ratio = -1.0
	_stamina_ratio = 1.0
	_stamina_alpha = 0.0
	_stamina_timer = 0.0
	_stamina_fading = false
	_stamina_active = false
	_apply_stamina_bar(true)


## Contextual stamina diagnostics for tests / automation:
## {visible, alpha, timer, ratio, fading, active, color, delay, fade_duration}.
func get_stamina_visibility() -> Dictionary:
	var col: Color = _stamina_bar.fill_color if _stamina_bar != null and is_instance_valid(_stamina_bar) else _StaminaBar.COL_FILL
	return {
		"visible": _stamina_bar != null and _stamina_bar.visible and _stamina_alpha > 0.0001,
		"alpha": _stamina_alpha,
		"timer": _stamina_timer,
		"ratio": _stamina_ratio,
		"fading": _stamina_fading,
		"active": _stamina_active,
		"color": col,
		"delay": STAMINA_FADE_DELAY,
		"fade_duration": STAMINA_FADE_DURATION,
	}



# ===========================================================================
# Host join-address panel (automatic UPnP; compact top-right, host only)
# ===========================================================================

func _build_host_join_panel() -> void:
	# Small CRT-phosphor read-out for the host: shows the automatic UPnP state and the
	# address friends should join (public IP:port). Only the COPY button takes mouse input;
	# the panel and labels ignore the mouse so they never block clicks.
	_host_join_panel = PanelContainer.new()
	_host_join_panel.name = "HostJoinPanel"
	_host_join_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host_join_panel.visible = false
	_host_join_panel.add_theme_stylebox_override("panel", _sb(Color(0.030, 0.045, 0.036, 0.78), Color(0.42, 0.62, 0.48, 0.52), 1, 3, 10, 7, false))
	_root.add_child(_host_join_panel)
	_anchor_rect(_host_join_panel, 1.0, 0.0, 1.0, 0.0, -(HOST_JOIN_PANEL_WIDTH + HOST_JOIN_PANEL_RIGHT), HOST_JOIN_PANEL_TOP, -HOST_JOIN_PANEL_RIGHT, HOST_JOIN_PANEL_TOP, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_END)
	var box := VBoxContainer.new()
	box.name = "HostJoinBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	_host_join_panel.add_child(box)
	_host_join_title = _label("HOSTING", 10, UIArt.PHOSPHOR_AMBER, false, "mono")
	_host_join_title.name = "HostJoinTitle"
	box.add_child(_host_join_title)
	# Private Tailscale launcher support: bright line shown in pending / ready / failed.
	_host_join_tailnet = _label("", 13, UIArt.PHOSPHOR_BRIGHT, false, "mono")
	_host_join_tailnet.name = "HostJoinTailnet"
	_host_join_tailnet.add_theme_color_override("font_outline_color", UIArt.PHOSPHOR_SHADOW)
	_host_join_tailnet.add_theme_constant_override("outline_size", 4)
	_host_join_tailnet.clip_text = true
	_host_join_tailnet.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_host_join_tailnet.visible = false
	box.add_child(_host_join_tailnet)
	_host_join_address = _label("", 15, UIArt.PHOSPHOR_BRIGHT, false, "mono")
	_host_join_address.name = "HostJoinAddress"
	_host_join_address.add_theme_color_override("font_outline_color", UIArt.PHOSPHOR_SHADOW)
	_host_join_address.add_theme_constant_override("outline_size", 4)
	_host_join_address.clip_text = true
	_host_join_address.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_host_join_address.visible = false
	box.add_child(_host_join_address)
	_host_join_status = _label("", 10, UIArt.PHOSPHOR_DIM, true)
	_host_join_status.name = "HostJoinStatus"
	box.add_child(_host_join_status)
	_host_join_fallback = _label("", 10, COL_WARN, true)
	_host_join_fallback.name = "HostJoinFallback"
	_host_join_fallback.visible = false
	box.add_child(_host_join_fallback)
	_host_join_lan = _label("", 10, UIArt.PHOSPHOR_DIM, false, "mono")
	_host_join_lan.name = "HostJoinLan"
	_host_join_lan.clip_text = true
	_host_join_lan.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_host_join_lan.visible = false
	box.add_child(_host_join_lan)
	_host_join_hint = _label("", 10, UIArt.PHOSPHOR_DIM, true)
	_host_join_hint.name = "HostJoinHint"
	_host_join_hint.visible = false
	box.add_child(_host_join_hint)
	_host_join_copy_button = Button.new()
	_host_join_copy_button.name = "HostJoinCopyButton"
	_host_join_copy_button.text = "COPY IP"
	_host_join_copy_button.focus_mode = Control.FOCUS_NONE
	_host_join_copy_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_host_join_copy_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_host_join_copy_button.custom_minimum_size = Vector2(84, 22)
	_host_join_copy_button.visible = false
	_host_join_copy_button.tooltip_text = "Copy the public IP address to the clipboard."
	UIArt.style_button(_host_join_copy_button, "ghost")
	UIArt.set_button_font_size(_host_join_copy_button, 11)
	_host_join_copy_button.pressed.connect(_on_host_join_copy_pressed)
	box.add_child(_host_join_copy_button)


func _host_join_network() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _nm_is_host() -> bool:
	var nm: Node = _host_join_network()
	if nm == null or not nm.has_method("is_host"):
		return false
	var hv: Variant = nm.call("is_host")
	return typeof(hv) == TYPE_BOOL and bool(hv)


func _host_join_empty_info() -> Dictionary:
	return {
		"state": "idle", "port": 0, "mode": "", "mapped": false,
		"external_ip": "", "lan_ip": "", "join_address": "", "lan_address": "",
		"cgnat": false, "gateway": "", "error": "", "result": "",
	}


## Defensive normalisation of NetworkManager.get_host_join_info() / upnp_status_changed
## payloads: every key present with a safe default; join/lan addresses derived from the IPs
## + port when the backend only provided the raw fields.
func _normalize_host_join_info(raw: Variant) -> Dictionary:
	var info: Dictionary = _host_join_empty_info()
	if typeof(raw) != TYPE_DICTIONARY:
		return info
	var d: Dictionary = raw as Dictionary
	var state: String = str(d.get("state", "idle")).strip_edges().to_lower()
	if state == "":
		state = "idle"
	info["state"] = state
	var pv: Variant = d.get("port", 0)
	var port: int = 0
	if typeof(pv) == TYPE_INT or typeof(pv) == TYPE_FLOAT:
		port = int(pv)
	info["port"] = port
	info["mode"] = str(d.get("mode", "")).strip_edges().to_lower()
	var mv: Variant = d.get("mapped", false)
	info["mapped"] = typeof(mv) == TYPE_BOOL and bool(mv)
	var ext: String = str(d.get("external_ip", "")).strip_edges()
	var lan: String = str(d.get("lan_ip", "")).strip_edges()
	var join_addr: String = str(d.get("join_address", "")).strip_edges()
	var lan_addr: String = str(d.get("lan_address", "")).strip_edges()
	if join_addr == "" and ext != "":
		join_addr = ("%s:%d" % [ext, port]) if port > 0 else ext
	if lan_addr == "" and lan != "":
		lan_addr = ("%s:%d" % [lan, port]) if port > 0 else lan
	info["external_ip"] = ext
	info["lan_ip"] = lan
	info["join_address"] = join_addr
	info["lan_address"] = lan_addr
	var cgv: Variant = d.get("cgnat", false)
	info["cgnat"] = typeof(cgv) == TYPE_BOOL and bool(cgv)
	info["gateway"] = str(d.get("gateway", ""))
	info["error"] = str(d.get("error", ""))
	info["result"] = str(d.get("result", ""))
	return info


func _host_join_ip_part(address: String) -> String:
	var a: String = address.strip_edges()
	if a == "":
		return ""
	if a.begins_with("["):
		var close_i: int = a.find("]")
		if close_i > 0:
			return a.substr(1, close_i - 1)
		return a
	var idx: int = a.rfind(":")
	if idx > 0 and a.find(":") == idx:
		return a.substr(0, idx)
	return a


## Reads the current UPnP / join-address snapshot from NetworkManager (null-safe, works with
## either get_host_join_info() or the older get_upnp_status() name). Returns idle when the
## local peer is not the host so clients / menus never show the panel.
func _query_host_join_info() -> Dictionary:
	var nm: Node = _host_join_network()
	if nm == null:
		return _host_join_empty_info()
	var raw: Variant = {}
	if nm.has_method("get_host_join_info"):
		raw = nm.call("get_host_join_info")
	elif nm.has_method("get_upnp_status"):
		raw = nm.call("get_upnp_status")
	var info: Dictionary = _normalize_host_join_info(raw)
	if not _nm_is_host():
		info["state"] = "idle"
		info["mode"] = ""
	return info


func _host_join_should_show(info: Dictionary, forced: bool) -> bool:
	var state: String = str(info.get("state", "idle"))
	if state == "" or state == "idle":
		return false
	var mode: String = str(info.get("mode", ""))
	if mode != "" and mode != "hosting":
		return false
	if forced:
		return true
	if not _nm_is_host():
		return false
	return mode == "hosting" or state != "idle"


func _host_join_tailnet_snapshot() -> Dictionary:
	# Reads the private tailnet host config from NetworkManager (guarded API; "" when absent).
	return UIArt.tailnet_snapshot(_host_join_network())


func _host_join_signature(info: Dictionary, tailnet: Dictionary) -> String:
	return "%s|%d|%s|%s|%s|%s|%s|%s|%s|%s|tn|%s|%s|%s" % [
		str(info.get("state", "")), int(info.get("port", 0)),
		str(info.get("join_address", "")), str(info.get("lan_address", "")),
		str(info.get("external_ip", "")), str(info.get("lan_ip", "")),
		"1" if bool(info.get("cgnat", false)) else "0",
		str(info.get("mode", "")), str(info.get("error", "")), str(info.get("result", "")),
		"1" if bool(tailnet.get("configured", false)) else "0",
		str(tailnet.get("host", "")), str(tailnet.get("address", "")),
	]


## Applies a UPnP join-info snapshot to the HUD panel. Called by the NetworkManager signal
## and the throttled poll. `force=true` bypasses NetworkManager (tests / automation) and
## pins the state until _clear_host_join_forced() is called. The tailnet host config is
## always read fresh from NetworkManager so a hook change refreshes via signature / poll.
func _apply_host_join_info(info: Variant, force: bool = false) -> void:
	if force:
		_host_join_forced = true
	var norm: Dictionary = _normalize_host_join_info(info)
	var tn: Dictionary = _host_join_tailnet_snapshot()
	_host_join_tailnet_on = bool(tn.get("configured", false))
	_host_join_tailnet_host = str(tn.get("host", ""))
	_host_join_tailnet_address = str(tn.get("address", ""))
	var show: bool = _host_join_should_show(norm, force)
	if not show:
		_host_join_info = norm
		_host_join_visible = false
		_host_join_applied_sig = ""
		_host_join_last_state = "idle"
		_host_join_copy_is_tailnet = false
		_reset_host_join_copied()
		if _host_join_panel != null:
			_host_join_panel.visible = false
		return
	var sig: String = _host_join_signature(norm, tn)
	_host_join_info = norm
	if sig == _host_join_applied_sig and _host_join_visible and _host_join_panel != null and _host_join_panel.visible:
		# Same-state poll: keep the rendered labels (including COPIED feedback) untouched.
		return
	_host_join_applied_sig = sig
	_host_join_visible = true
	var first_snapshot: bool = _host_join_first_apply
	_host_join_first_apply = false
	var state: String = str(norm.get("state", ""))
	var prev_state: String = _host_join_last_state
	if state != prev_state:
		_reset_host_join_copied()
	_host_join_last_state = state
	_render_host_join(norm)
	if state != prev_state:
		# The first visible snapshot after a HUD spawn (scene change hub -> facility -> airlock)
		# is not a live transition: show the panel but don't re-post the ready/failed toast.
		var spawn_snapshot: bool = first_snapshot and (state == "ready" or state == "failed")
		if not spawn_snapshot:
			_announce_host_join_transition(prev_state, norm)


func _set_host_join_color(label: Label, color: Color) -> void:
	if label != null:
		label.add_theme_color_override("font_color", color)


func _render_host_join(info: Dictionary) -> void:
	if _host_join_panel == null:
		return
	_host_join_panel.visible = true
	var state: String = str(info.get("state", ""))
	var port: int = int(info.get("port", 0))
	var lan_addr: String = str(info.get("lan_address", ""))
	var lan_ip: String = str(info.get("lan_ip", ""))
	var hosting_txt: String = ("HOSTING UDP %d" % port) if port > 0 else "HOSTING"
	var tn_on: bool = _host_join_tailnet_on and _host_join_tailnet_address != "" and _host_join_tailnet_host != ""
	var tn_host: String = _host_join_tailnet_host
	var tn_addr: String = _host_join_tailnet_address
	var tn_hint: String = "Tailscale friends: JOIN GAME (host pre-filled) · others: public/LAN"
	# Reset optional lines; each state reveals what it needs.
	_host_join_tailnet.text = ""
	_host_join_tailnet.visible = false
	_host_join_address.text = ""
	_host_join_address.visible = false
	_host_join_fallback.text = ""
	_host_join_fallback.visible = false
	_host_join_lan.text = ""
	_host_join_lan.visible = false
	_host_join_hint.text = ""
	_host_join_hint.visible = false
	_host_join_copy_text = ""
	_host_join_copy_base_text = "COPY IP"
	_host_join_copy_is_tailnet = false
	_host_join_copy_button.visible = false
	_host_join_copy_button.disabled = true
	if tn_on:
		# Private Tailscale host config: shown in pending / ready / failed (friends with the
		# friend-only launcher use this address regardless of UPnP).
		_host_join_tailnet.text = "TAILNET " + tn_addr
		_host_join_tailnet.visible = true
		_set_host_join_color(_host_join_tailnet, UIArt.PHOSPHOR_BRIGHT)
	var tip: String = ""
	match state:
		"pending":
			_host_join_title.text = hosting_txt
			_set_host_join_color(_host_join_title, UIArt.PHOSPHOR_AMBER)
			_set_host_join_color(_host_join_status, UIArt.PHOSPHOR_DIM)
			_host_join_status.text = "REQUESTING ROUTER PORT (UPnP)..."
			if lan_addr != "":
				_host_join_lan.text = "LAN " + lan_addr
				_host_join_lan.visible = true
			if tn_on:
				_host_join_copy_text = tn_host
				_host_join_copy_base_text = "COPY TAILNET IP"
				_host_join_copy_is_tailnet = true
				_host_join_copy_button.tooltip_text = "Copy the tailnet host %s (UDP %d). Tailscale friends: JOIN GAME (host pre-filled). F9 also copies." % [tn_host, port]
				_host_join_copy_button.disabled = false
				_host_join_copy_button.visible = true
			tip = "Asking your router (UPnP) to open UDP %d automatically..." % port
		"ready":
			var addr: String = str(info.get("join_address", ""))
			var ext_ip: String = str(info.get("external_ip", ""))
			var copy_ip: String = ext_ip
			if copy_ip == "" and addr != "":
				copy_ip = _host_join_ip_part(addr)
			_host_join_title.text = "FRIEND JOINS"
			_set_host_join_color(_host_join_title, UIArt.PHOSPHOR_BRIGHT)
			_set_host_join_color(_host_join_status, UIArt.PHOSPHOR_DIM)
			if addr != "":
				_host_join_address.text = "PUBLIC " + addr
				_host_join_address.visible = true
			_host_join_status.text = ("UPnP PORT MAPPED · UDP %d" % port) if port > 0 else "UPnP PORT MAPPED"
			if lan_addr != "" and lan_addr != addr:
				_host_join_lan.text = "LAN " + lan_addr
				_host_join_lan.visible = true
			if tn_on:
				# Tailscale friends use the tailnet host; COPY / F9 target the tailnet host.
				_host_join_copy_text = tn_host
				_host_join_copy_base_text = "COPY TAILNET IP"
				_host_join_copy_is_tailnet = true
				_host_join_copy_button.tooltip_text = "Copy the tailnet host %s (UDP %d). Tailscale friends: JOIN GAME (host pre-filled). F9 also copies." % [tn_host, port]
				_host_join_copy_button.disabled = false
				_host_join_copy_button.visible = true
				_host_join_hint.text = tn_hint + " · F9 copies"
				_set_host_join_color(_host_join_hint, UIArt.PHOSPHOR_DIM)
				_host_join_hint.visible = true
				tip = "Tailscale friends: JOIN GAME (host pre-filled). Others: public %s UDP %d." % [addr if addr != "" else copy_ip, port]
			else:
				if copy_ip != "":
					_host_join_copy_text = copy_ip
					_host_join_copy_base_text = "COPY IP"
					_host_join_copy_button.tooltip_text = "Copy the public IP %s to the clipboard (port UDP %d). F9 also copies." % [copy_ip, port]
					_host_join_copy_button.disabled = false
					_host_join_copy_button.visible = true
				_host_join_hint.text = ("COPY IP or F9 - friends: Join Game -> IP + UDP %d" % port) if port > 0 else "COPY IP or F9 - friends: Join Game -> IP + UDP port"
				_set_host_join_color(_host_join_hint, UIArt.PHOSPHOR_DIM)
				_host_join_hint.visible = true
				tip = "Friends: Join Game -> enter %s and UDP %d. F9 copies the IP." % [copy_ip if copy_ip != "" else addr, port]
		"failed":
			_host_join_title.text = hosting_txt
			_set_host_join_color(_host_join_title, UIArt.PHOSPHOR_AMBER)
			_set_host_join_color(_host_join_status, COL_DANGER)
			_host_join_status.text = "UPnP UNAVAILABLE"
			if tn_on:
				# Tailnet host works regardless of UPnP: calm, non-alarming wording.
				if bool(info.get("cgnat", false)):
					_host_join_fallback.text = "ISP NAT detected · TAILNET address works (Tailscale)"
				else:
					_host_join_fallback.text = "UPnP unavailable · use TAILNET address above (Tailscale friends)"
				_set_host_join_color(_host_join_fallback, UIArt.PHOSPHOR)
				_host_join_fallback.visible = true
			elif bool(info.get("cgnat", false)):
				_host_join_fallback.text = "ISP NAT DETECTED · VPN OR PORT FORWARD NEEDED"
				_set_host_join_color(_host_join_fallback, COL_WARN)
				_host_join_fallback.visible = true
			elif lan_addr == "":
				_host_join_fallback.text = "USE VPN OR PORT FORWARD"
				_set_host_join_color(_host_join_fallback, COL_WARN)
				_host_join_fallback.visible = true
			if lan_addr != "":
				_host_join_lan.text = "LAN " + lan_addr
				_host_join_lan.visible = true
			if tn_on:
				_host_join_copy_text = tn_host
				_host_join_copy_base_text = "COPY TAILNET IP"
				_host_join_copy_is_tailnet = true
				_host_join_copy_button.tooltip_text = "Copy the tailnet host %s (UDP %d). Tailscale friends: JOIN GAME (host pre-filled). F9 also copies." % [tn_host, port]
				_host_join_copy_button.disabled = false
				_host_join_copy_button.visible = true
			elif lan_addr != "" and lan_ip != "":
				_host_join_copy_text = lan_ip
				_host_join_copy_base_text = "COPY LAN IP"
				_host_join_copy_button.tooltip_text = "Copy the LAN IP %s to the clipboard (port UDP %d)." % [lan_ip, port]
				_host_join_copy_button.disabled = false
				_host_join_copy_button.visible = true
			if tn_on:
				_host_join_hint.text = tn_hint + " · F9 copies"
			else:
				_host_join_hint.text = ("Friends: Join Game -> enter address + UDP %d" % port) if port > 0 else "Friends: Join Game -> enter address + UDP port"
			_set_host_join_color(_host_join_hint, UIArt.PHOSPHOR_DIM)
			_host_join_hint.visible = true
			var err: String = str(info.get("error", "")).strip_edges()
			var res: String = str(info.get("result", "")).strip_edges()
			if tn_on:
				tip = "Tailscale friends: JOIN GAME (host pre-filled, %s). %s" % [tn_addr, ("UPnP: " + err) if err != "" else "Use the tailnet address if UPnP is unavailable."]
			elif err != "":
				tip = "UPnP error: " + err
			elif res != "":
				tip = "UPnP: " + res
			else:
				tip = "UPnP unavailable - use a VPN or forward UDP %d on your router." % port
		_:
			_host_join_title.text = hosting_txt
			_set_host_join_color(_host_join_title, UIArt.PHOSPHOR_AMBER)
			_set_host_join_color(_host_join_status, UIArt.PHOSPHOR_DIM)
			_host_join_status.text = state.to_upper()
	_host_join_panel.tooltip_text = tip
	_host_join_status.tooltip_text = tip
	_host_join_copy_button.text = _host_join_copy_label()


func _host_join_copy_label() -> String:
	if _host_join_copied_remaining <= 0.0:
		return _host_join_copy_base_text
	return "COPIED" if _host_join_copied_ok else "COPY FAILED"


## Posts ONE green HUD notification when the UPnP outcome transitions into ready / failed
## (never on same-state polls). Pending/idle transitions stay silent. With a private tailnet
## host configured, UPnP failure uses a short neutral toast (Tailscale friends still join).
func _announce_host_join_transition(prev_state: String, info: Dictionary) -> void:
	var state: String = str(info.get("state", ""))
	if state == prev_state:
		return
	var port: int = int(info.get("port", 0))
	var msg: String = ""
	if state == "ready":
		var addr: String = str(info.get("join_address", ""))
		if addr == "":
			return
		msg = "UPnP ready - friends join at %s" % addr
	elif state == "failed":
		if _host_join_tailnet_on and _host_join_tailnet_address != "":
			msg = "UPnP unavailable - Tailscale friends can still join (host pre-filled)"
		elif bool(info.get("cgnat", false)):
			msg = "UPnP unavailable (ISP NAT) - use VPN or port forward (UDP %d)" % port
		else:
			msg = "UPnP unavailable - use VPN or port forward (UDP %d)" % port
	else:
		return
	_host_join_announce_count += 1
	post_notification(msg)
## Throttled pump for the host panel: polls NetworkManager every HOST_JOIN_POLL_INTERVAL
## (and immediately on force / signal). A test-forced state pins the panel until cleared.
func _poll_host_join(force: bool = false) -> void:
	if _host_join_forced:
		_host_join_poll_accum = 0.0
		return
	if not force and _host_join_poll_accum < HOST_JOIN_POLL_INTERVAL:
		return
	_host_join_poll_accum = 0.0
	_apply_host_join_info(_query_host_join_info(), false)


## NetworkManager.upnp_status_changed sink (guarded signal hook).
func _on_upnp_status_changed(info: Variant = null) -> void:
	if _host_join_forced:
		return
	_host_join_poll_accum = 0.0
	if typeof(info) == TYPE_DICTIONARY:
		_apply_host_join_info(info, false)
	else:
		_poll_host_join(true)


func _reset_host_join_copied() -> void:
	_host_join_copied_remaining = 0.0
	_host_join_copied_ok = true


## COPY / COPIED button feedback: reverts to the base label after HOST_JOIN_COPIED_HOLD.
func _update_host_join_copied(delta: float) -> void:
	if _host_join_copied_remaining <= 0.0:
		return
	if _is_motion_paused():
		return
	_host_join_copied_remaining = maxf(0.0, _host_join_copied_remaining - maxf(0.0, delta))
	if _host_join_copied_remaining <= 0.0 and _host_join_copy_button != null:
		_host_join_copy_button.text = _host_join_copy_base_text
		_host_join_copy_button.modulate = Color.WHITE


## Clipboard abstraction: records the copied text for tests / diagnostics; the real
## DisplayServer clipboard call is skipped on headless / dummy displays.
func _copy_to_clipboard(text: String) -> bool:
	var clean: String = text.strip_edges()
	if clean == "":
		return false
	_last_copied_text = clean
	var ds: String = DisplayServer.get_name()
	if ds != "" and ds != "headless":
		DisplayServer.clipboard_set(clean)
	return true


func _on_host_join_copy_pressed() -> void:
	if _host_join_copy_text == "":
		return
	var ok: bool = _copy_to_clipboard(_host_join_copy_text)
	_host_join_copied_ok = ok
	_host_join_copied_remaining = HOST_JOIN_COPIED_HOLD if ok else 0.0
	if _host_join_copy_button != null:
		_host_join_copy_button.text = "COPIED" if ok else "COPY FAILED"
		_host_join_copy_button.modulate = Color(0.78, 1.0, 0.80, 1.0) if ok else Color(1.0, 0.62, 0.48, 1.0)


## F9 hotkey: copies the displayed join IP while the HostJoinPanel is showing (works even
## while the gameplay mouse is captured; the COPY button works when the cursor is free).
func _host_join_copy_hotkey() -> bool:
	if not _host_join_visible or _host_join_panel == null or not _host_join_panel.visible:
		return false
	if _host_join_copy_text == "":
		return false
	UIArt.play_ui_sfx(self, "ui_click")
	_on_host_join_copy_pressed()
	return true


## Diagnostics: last applied join info + rendered texts + copy/announce bookkeeping.
func get_host_join_info_state() -> Dictionary:
	var out: Dictionary = _host_join_info.duplicate(true)
	out["visible"] = _host_join_panel != null and _host_join_panel.visible
	out["title"] = _host_join_title.text if _host_join_title != null else ""
	out["address"] = _host_join_address.text if _host_join_address != null else ""
	out["status"] = _host_join_status.text if _host_join_status != null else ""
	out["fallback"] = _host_join_fallback.text if _host_join_fallback != null else ""
	out["lan"] = _host_join_lan.text if _host_join_lan != null else ""
	out["hint"] = _host_join_hint.text if _host_join_hint != null else ""
	out["copy_label"] = _host_join_copy_button.text if _host_join_copy_button != null else ""
	out["copy_visible"] = _host_join_copy_button != null and _host_join_copy_button.visible
	out["copy_text"] = _host_join_copy_text
	out["copy_is_tailnet"] = _host_join_copy_is_tailnet
	out["tailnet"] = _host_join_tailnet_on
	out["tailnet_host"] = _host_join_tailnet_host
	out["tailnet_address"] = _host_join_tailnet_address
	out["tailnet_text"] = _host_join_tailnet.text if _host_join_tailnet != null else ""
	out["tailnet_visible"] = _host_join_tailnet != null and _host_join_tailnet.visible
	out["copied_remaining"] = _host_join_copied_remaining
	out["copied_ok"] = _host_join_copied_ok
	out["last_copied"] = _last_copied_text
	out["announce_count"] = _host_join_announce_count
	out["forced"] = _host_join_forced
	out["poll_interval"] = HOST_JOIN_POLL_INTERVAL
	return out


func get_last_copied_text() -> String:
	return _last_copied_text


## Releases a test-forced HostJoinPanel state (the next signal / poll reads NetworkManager).
func _clear_host_join_forced() -> void:
	_host_join_forced = false
	_host_join_poll_accum = 0.0

func _build_bottom_center() -> void:

	var col := VBoxContainer.new()
	col.name = "BottomCenter"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 6)
	_root.add_child(col)
	_anchor_rect(col, 0.5, 1.0, 0.5, 1.0, -320.0, -244.0, 320.0, -10.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

	# Subtitles: borderless phosphor-green CRT letters (dim speaker prefix line + typed body).
	# No panel/stylebox/background - only plain mono text with a dark outline for legibility.
	_subtitle_panel = VBoxContainer.new()
	_subtitle_panel.name = "SubtitlePanel"
	_subtitle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_panel.visible = false
	_subtitle_panel.add_theme_constant_override("separation", 1)
	_subtitle_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_subtitle_panel)
	_subtitle_speaker = _make_phosphor_label("", 11, UIArt.PHOSPHOR_AMBER, false)
	_subtitle_speaker.name = "SubtitleSpeaker"
	_subtitle_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_speaker.visible = false
	_subtitle_panel.add_child(_subtitle_speaker)
	_subtitle_text = _make_phosphor_label("", 17, UIArt.PHOSPHOR_BRIGHT, true)
	_subtitle_text.name = "SubtitleText"
	_subtitle_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subtitle_panel.add_child(_subtitle_text)

	# Interaction prompt (amber-keyed inset strip)
	_prompt_panel = PanelContainer.new()
	_prompt_panel.name = "PromptPanel"
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.visible = false
	_prompt_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt_panel.add_theme_stylebox_override("panel", _sb(Color(0.043, 0.050, 0.043, 0.90), Color(COL_WARN.r, COL_WARN.g, COL_WARN.b, 0.65), 1, 2, 14, 5, true))
	col.add_child(_prompt_panel)
	_prompt_label = _label("", 14, Color(1.0, 0.91, 0.72, 1.0), false, "display_semibold")
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_panel.add_child(_prompt_label)

	# Radio / walkie chip (M3+): off/dead, monitoring, low, ready, tx/hint, rx traffic.
	_radio_style_idle = _sb(Color(0.043, 0.055, 0.047, 0.82), Color(0.290, 0.306, 0.267, 0.78), 1, 2, 10, 3, true)
	_radio_style_tx = _sb(Color(0.200, 0.145, 0.062, 0.92), Color(0.95, 0.70, 0.36, 0.85), 1, 2, 10, 3, true)
	_radio_style_rx = _sb(Color(0.055, 0.082, 0.071, 0.90), Color(0.50, 0.68, 0.60, 0.80), 1, 2, 10, 3, true)
	_radio_style_off = _sb(Color(0.043, 0.046, 0.041, 0.84), Color(0.58, 0.36, 0.26, 0.72), 1, 2, 10, 3, true)
	_radio_style_monitor = _sb(Color(0.043, 0.058, 0.051, 0.86), Color(0.42, 0.58, 0.50, 0.78), 1, 2, 10, 3, true)
	_radio_style_low = _sb(Color(0.140, 0.095, 0.050, 0.92), Color(0.94, 0.62, 0.32, 0.85), 1, 2, 10, 3, true)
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
	_radio_icon = UIArt.icon_rect("radio", 15.0, Color(COL_RADIO_IDLE.r, COL_RADIO_IDLE.g, COL_RADIO_IDLE.b, 0.95))
	_radio_icon.name = "RadioIcon"
	radio_row.add_child(_radio_icon)
	_radio_bars = _RadioBars.new()
	_radio_bars.name = "RadioBars"
	_radio_bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	radio_row.add_child(_radio_bars)
	_radio_label = _label("RADIO READY  ·  HOLD V TO TALK", 12, COL_RADIO_IDLE, false, "mono")
	_radio_label.name = "RadioLabel"
	radio_row.add_child(_radio_label)

	# Contextual stamina bar: slim, no numbers. Sits in the stack just above the hotbar
	# (below the radio chip / prompt / subtitles, so nothing overlaps); hidden until used.
	_stamina_bar = _StaminaBar.new()
	_stamina_bar.name = "StaminaBar"
	_stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_bar.custom_minimum_size = Vector2(STAMINA_BAR_WIDTH, STAMINA_BAR_HEIGHT)
	_stamina_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stamina_bar.visible = false
	col.add_child(_stamina_bar)

	# Hotbar (4 bunker item slots: index, item icon, name, count, wear strip)
	_hotbar_box = HBoxContainer.new()
	_hotbar_box.name = "Hotbar"
	_hotbar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotbar_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_hotbar_box.add_theme_constant_override("separation", 8)
	col.add_child(_hotbar_box)
	_slot_icons.clear()
	_slot_sub_labels.clear()
	for i in range(4):
		var panel := PanelContainer.new()
		panel.name = "Slot%d" % (i + 1)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.custom_minimum_size = Vector2(HOTBAR_WIDTH, HOTBAR_HEIGHT)
		panel.size_flags_vertical = Control.SIZE_SHRINK_END
		panel.add_theme_stylebox_override("panel", _slot_style_empty)
		# Faint CRT glass backing behind the slot read-out (content stays crisp above it).
		UIArt.apply_crt_glass(panel, 0.05)
		_hotbar_box.add_child(panel)
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 4)
		panel.add_child(v)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 4)
		v.add_child(top)
		var num := _label(str(i + 1), 11, COL_MUTED, false, "mono")
		num.custom_minimum_size = Vector2(8, 0)
		top.add_child(num)
		var slot_icon: TextureRect = UIArt.icon_rect("", 16.0, COL_TEXT)
		slot_icon.name = "SlotIcon%d" % (i + 1)
		slot_icon.custom_minimum_size = Vector2(16, 16)
		top.add_child(slot_icon)
		var name_l := _label("EMPTY", 10, COL_DIM, false, "mono")
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		top.add_child(name_l)
		var count_l := _label("", 11, COL_ACCENT, false, "mono")
		count_l.custom_minimum_size = Vector2(22, 0)
		count_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(count_l)
		# Second read-out line (reserved for every slot so all four plates keep the same height):
		# the Walkie-Talkie slot shows "PWR 82%  ·  ON/OFF" here.
		var sub_l := _label("", 9, COL_DIM, false, "mono")
		sub_l.name = "SlotSub%d" % (i + 1)
		sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_l.custom_minimum_size = Vector2(0, 12)
		sub_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sub_l.clip_text = true
		sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(sub_l)
		var strip := ColorRect.new()
		strip.color = Color(0.227, 0.239, 0.204, 0.55)
		strip.custom_minimum_size = Vector2(0, 4)
		strip.size_flags_vertical = Control.SIZE_SHRINK_END
		strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(strip)
		_slot_panels.append(panel)
		_slot_name_labels.append(name_l)
		_slot_count_labels.append(count_l)
		_slot_sub_labels.append(sub_l)
		_slot_bars.append(strip)
		_slot_icons.append(slot_icon)


func _build_team_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "TeamPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIArt.style_crt_screen(panel, "hud", 0.075, 3)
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
	var title := _label("SQUAD", 12, COL_ACCENT, false, "display_bold")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	# Tiny OSD tag ("SIG" = squad channel) in low-opacity mono, right of the header.
	var team_osd := _label("SIG", 9, Color(0.50, 0.62, 0.55, 0.50), false, "mono")
	team_osd.name = "TeamOsdLabel"
	team_osd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(team_osd)
	_team_count_label = _label("0 / 8", 10, COL_MUTED, false, "mono")
	head.add_child(_team_count_label)
	_team_box = VBoxContainer.new()
	_team_box.name = "TeamList"
	_team_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_team_box.add_theme_constant_override("separation", 3)
	box.add_child(_team_box)
	_add_panel_trim(panel)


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
	_airlock_panel.add_theme_stylebox_override("panel", _sb(Color(0.055, 0.067, 0.055, 0.92), Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.75), 1, 2, 14, 7, true))
	holder.add_child(_airlock_panel)
	var bcol := VBoxContainer.new()
	bcol.name = "AirlockBannerBox"
	bcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bcol.add_theme_constant_override("separation", 1)
	_airlock_panel.add_child(bcol)
	_airlock_label = _label("AIRLOCK", 12, COL_TEAL, false, "mono")
	_airlock_label.name = "AirlockBannerLabel"
	_airlock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(_airlock_label)
	# Subtle borderless green CRT line under the airlock status:
	# "AUTOSAVE // SLOT N STANDING BY" -> "AUTOSAVE // SLOT N ARCHIVED  ·  HH:MM:SS UTC".
	_autosave_label = _make_phosphor_label("", 10, UIArt.PHOSPHOR_DIM, false)
	_autosave_label.name = "AutosaveStatusLabel"
	_autosave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_autosave_label.visible = false
	bcol.add_child(_autosave_label)


func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_crosshair)
	_anchor_rect(_crosshair, 0.5, 0.5, 0.5, 0.5, -22.0, -22.0, 22.0, 22.0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)

	var dot := ColorRect.new()
	dot.color = Color(0.90, 0.88, 0.80, 0.86)
	dot.position = Vector2(20.0, 20.0)
	dot.size = Vector2(4.0, 4.0)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(dot)
	var tick_col := Color(0.85, 0.82, 0.72, 0.58)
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
	dim.color = Color(0.018, 0.024, 0.020, 0.84)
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
	UIArt.style_panel(frame, "dialog")
	center.add_child(frame)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	frame.add_child(box)

	var title := _label("PAUSED", 34, COL_ACCENT, false, "display_bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var note := _label("The descent keeps moving — Echo Descent never pauses the simulation in co-op. Your squad is still out there.", 13, COL_MUTED, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)

	var rule := ColorRect.new()
	rule.color = Color(0.290, 0.306, 0.267, 0.55)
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
		["F", "Toggle chest lamp"],
		["E", "Interact / pick up"],
		["LMB", "Use hotbar item"],
		["G", "Drop selected item"],
		["1 – 4", "Select hotbar slot"],
		["V (hold)", "Radio push-to-talk"],
		["Esc", "Resume"],
	]
	for pair_v in controls:
		var pair: Array = pair_v as Array
		var k := _label(str(pair[0]), 12, COL_ACCENT, false, "mono")
		k.custom_minimum_size = Vector2(96, 0)
		grid.add_child(k)
		grid.add_child(_label(str(pair[1]), 12, Color(0.80, 0.78, 0.70, 1.0)))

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
	# F9 copies the host join IP while the HostJoinPanel is showing (no cursor needed).
	if event is InputEventKey and (event as InputEventKey).pressed and not event.is_action_pressed("pause"):
		var ke: InputEventKey = event as InputEventKey
		if ke.keycode == KEY_F9 or ke.physical_keycode == KEY_F9:
			if _host_join_copy_hotkey():
				if get_viewport() != null:
					get_viewport().set_input_as_handled()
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
		_on_pause_motion_pause()
		_pause_menu_open()
		return
	# 5) Last-resort inline fallback.
	_on_pause_motion_pause()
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
	# Hallucination overlay: shader driven by an attack/release intensity envelope
	# (peak 0.85), or a pulsing violet/moss tint when the shader is unavailable.
	var total_halluc: float = maxf(_halluc_timer, _player_halluc)
	if total_halluc > 0.01:
		_halluc_timer = maxf(0.0, _halluc_timer - delta)
		_halluc_total = maxf(_halluc_total, total_halluc)
		var elapsed: float = maxf(0.0, _halluc_total - total_halluc)
		var env: float = minf(clampf((elapsed + 0.05) / 0.3, 0.0, 1.0), clampf(total_halluc / 0.7, 0.0, 1.0))
		if _halluc_mat != null:
			_halluc_mat.set_shader_parameter("intensity", HALLUC_PEAK * env)
		else:
			var pulse: float = 0.5 + 0.5 * sin(_anim_clock * 6.1) * sin(_anim_clock * 1.9 + 0.7)
			var alpha: float = lerpf(0.09, 0.30, pulse) * env
			var mix: float = 0.5 + 0.5 * sin(_anim_clock * 0.85)
			var tint: Color = COL_HALLUC_A.lerp(COL_HALLUC_B, mix)
			_halluc_rect.color = Color(tint.r, tint.g, tint.b, alpha)
		_halluc_rect.visible = true
	else:
		_halluc_timer = 0.0
		_halluc_total = 0.0
		if _halluc_rect.visible:
			_halluc_rect.visible = false
			if _halluc_mat != null:
				_halluc_mat.set_shader_parameter("intensity", 0.0)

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

	# Radio / walkie chip animation: PTT pulses strongly, traffic pulses softly, low/hint glow.
	# Chip-change flash decays here too (skipped while paused so it resumes cleanly).
	var radio_flash_k: float = 0.0
	if _radio_flash > 0.0 and not _is_motion_paused():
		_radio_flash = maxf(0.0, _radio_flash - delta)
		radio_flash_k = UIArt.pulse_bell(_radio_flash, UIArt.RADIO_FLASH_DURATION)
	if _radio_panel != null and _radio_panel.visible:
		var bars_active: bool = _radio_state == "tx" or _radio_state == "rx"
		match _radio_state:
			"tx":
				_radio_label.modulate.a = 0.70 + 0.30 * (0.5 + 0.5 * sin(_anim_clock * 9.0))
				_radio_panel.modulate.a = 1.0
			"rx":
				_radio_label.modulate.a = 0.82 + 0.18 * (0.5 + 0.5 * sin(_anim_clock * 4.6))
				_radio_panel.modulate.a = 0.88 + 0.12 * (0.5 + 0.5 * sin(_anim_clock * 3.4))
			"low":
				_radio_label.modulate.a = 0.80 + 0.20 * (0.5 + 0.5 * sin(_anim_clock * 3.2))
				_radio_panel.modulate.a = 1.0
			"hint_equip":
				_radio_label.modulate.a = 0.74 + 0.26 * (0.5 + 0.5 * sin(_anim_clock * 7.0))
				_radio_panel.modulate.a = 1.0
			_:
				_radio_label.modulate.a = 1.0
				_radio_panel.modulate.a = 1.0
		_apply_radio_flash(radio_flash_k)
		if _radio_bars != null:
			_radio_bars.active = bars_active
			_radio_bars.traffic = _radio_state == "rx"
			_radio_bars.color = _radio_color_for_state(_radio_state)
			_radio_bars.phase = _anim_clock
			_radio_bars.queue_redraw()
	elif _radio_panel != null:
		_apply_radio_flash(radio_flash_k)

	# Host join panel: COPY / COPIED button feedback timeout.
	_update_host_join_copied(delta)

	# Dead overlay dynamic text (spectated unit, reboot countdown, dead-channel activity).
	if _death_overlay != null and _death_overlay.visible:
		_refresh_death_overlay_runtime()


func _update_subtitles(delta: float) -> void:
	match _sub_phase:
		"typing":
			var full: String = str(_sub_current.get("text", ""))
			_sub_typed += SUBTITLE_TYPE_CPS * delta
			_sub_blink += delta
			var total: int = full.length()
			var typed_i: int = clampi(int(floor(_sub_typed)), 0, total)
			_accumulate_typing_tick(typed_i, true)
			var shown: String = full.substr(0, typed_i)
			if _subtitle_cursor_visible():
				shown += MESSAGE_CURSOR
			if _subtitle_text != null and _subtitle_text.text != shown:
				_subtitle_text.text = shown
			if _sub_typed >= float(total):
				_sub_typed = float(total)
				_sub_phase = "holding"
				# Hold = max(configured duration, time-to-type) + short tail, after typing completes.
				var type_time: float = float(total) / maxf(SUBTITLE_TYPE_CPS, 1.0)
				var dur: float = float(_sub_current.get("duration", 3.5))
				_sub_timer = maxf(maxf(dur, type_time) + SUBTITLE_TAIL - type_time, 0.05)
				if _subtitle_text != null:
					_subtitle_text.text = full
		"holding":
			_sub_timer -= delta
			if _sub_timer <= 0.0:
				_sub_timer = 0.0
				_sub_fade = MESSAGE_FADE
				_sub_phase = "fading"
		"fading":
			_sub_fade -= delta
			var a: float = clampf(_sub_fade / maxf(MESSAGE_FADE, 0.001), 0.0, 1.0)
			if _subtitle_text != null:
				_subtitle_text.modulate.a = a
			if _subtitle_speaker != null:
				_subtitle_speaker.modulate.a = a
			if _sub_fade <= 0.0:
				_sub_fade = 0.0
				_reset_subtitle_alpha()
				_show_next_subtitle()
		_:
			if not _sub_queue.is_empty():
				_show_next_subtitle()


func _show_next_subtitle() -> void:
	if _subtitle_panel == null:
		return
	if _sub_queue.is_empty():
		_sub_current = {}
		_sub_timer = 0.0
		_sub_typed = 0.0
		_sub_fade = 0.0
		_sub_phase = "idle"
		_sub_blink = 0.0
		_sub_tick_spoken = 0
		_sub_tick_accum = 0
		_reset_subtitle_alpha()
		_subtitle_panel.visible = false
		return
	var item: Dictionary = _sub_queue.pop_front()
	_sub_current = item
	_sub_timer = 0.0
	_sub_typed = 0.0
	_sub_fade = 0.0
	_sub_phase = "typing"
	_sub_blink = 0.0
	_sub_tick_spoken = 0
	_sub_tick_accum = 0
	_reset_subtitle_alpha()
	var speaker: String = str(item.get("speaker", "")).strip_edges()
	if _subtitle_speaker != null:
		if speaker == "":
			_subtitle_speaker.text = ""
			_subtitle_speaker.visible = false
		else:
			_subtitle_speaker.text = speaker.to_upper() + " //"
			_subtitle_speaker.add_theme_color_override("font_color", _speaker_color(speaker))
			_subtitle_speaker.visible = true
	if _subtitle_text != null:
		_subtitle_text.text = MESSAGE_CURSOR if _subtitle_cursor_visible() else ""
	if _subtitle_panel != null:
		_subtitle_panel.visible = true


func _speaker_color(speaker: String) -> Color:
	# Dim accent prefix for borderless green subtitles (amber-gray / dim green family).
	var key: String = speaker.strip_edges().to_lower()
	if key == "":
		return UIArt.PHOSPHOR_DIM
	if key == "mimic" or key.find("mimic") >= 0 or key.find("static") >= 0 or key.find("unknown") >= 0 or key.find("???") >= 0:
		return Color(0.84, 0.62, 0.36, 0.95)
	if key.find("radio") >= 0 or key.find("intercom") >= 0:
		return Color(0.82, 0.72, 0.42, 0.95)
	if key.find("director") >= 0 or key.find("system") >= 0 or key.find("echo") >= 0 or key.find("pa") == 0:
		return Color(0.48, 0.74, 0.56, 0.95)
	return UIArt.PHOSPHOR_DIM


func _update_notifications(delta: float) -> void:
	_notif_clock += delta
	match _notif_phase:
		"idle":
			if not _notif_queue.is_empty():
				_start_next_notification()
		"typing":
			var body: String = str(_notif_active.get("body", ""))
			_notif_typed += NOTIFICATION_TYPE_CPS * delta
			var total: int = body.length()
			var typed_now: int = clampi(int(floor(_notif_typed)), 0, total)
			_accumulate_typing_tick(typed_now, false)
			if _notif_typed >= float(total):
				_notif_typed = float(total)
				_notif_phase = "holding"
				_notif_timer = NOTIFICATION_HOLD_COMMAND if bool(_notif_active.get("is_command", false)) else NOTIFICATION_HOLD
			_render_notification_text()
		"holding":
			_notif_timer -= delta
			if _notif_timer <= 0.0:
				_notif_phase = "fading"
				_notif_timer = MESSAGE_FADE
		"fading":
			_notif_timer -= delta
			var a: float = clampf(_notif_timer / maxf(MESSAGE_FADE, 0.001), 0.0, 1.0)
			if _notif_prefix_label != null:
				_notif_prefix_label.modulate.a = a
			if _notif_body_label != null:
				_notif_body_label.modulate.a = a
			if _notif_timer <= 0.0:
				_start_next_notification()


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
	# Keep the motion trackers valid if the bound player was freed underneath us.
	if _bound_player != null and not is_instance_valid(_bound_player):
		_bound_player = null
		_hotbar_primed = false
		_radio_flash_primed = false
		_reset_stamina_context()
		_hide_body_status()
	# Scene transition: captions belong to the scene that raised them.
	if scene_id != _last_scene_id:
		if _last_scene_id != "":
			_clear_all_subtitles()
			_clear_all_notifications()
		_last_scene_id = scene_id
		_reset_autosave_tracking()
		_reset_stamina_context()
	_update_zone(scene_id)
	_update_objective(scene_id)
	_update_unit_osd()
	_update_resources()
	_update_player_state(player)
	_update_hotbar(player)
	_update_team()
	_update_airlock_banner()


## Legacy zone update: the HUD no longer renders a zone plate (zones/objectives live on
## the Hub/Airlock world screens). Stores the text internally only; safe for callers/tests.
func _update_zone(scene_id: String) -> void:
	var text: String = ""
	if scene_id == "hub":
		text = "SURFACE COMMAND HUB"
	elif scene_id == "facility":
		text = "DESCENT — FLOOR %d" % int(GameSession.floor_depth)
	elif scene_id == "airlock":
		text = "AIRLOCK — FLOOR %d CLEARED" % int(GameSession.floor_depth)
	_last_zone_text = text


## Legacy objective update: reads the scene objective (or the scene fallback) and keeps it
## internally only - nothing renders on the HUD any more (objective is on the wall screens).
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
	_last_objective_text = obj


## Callsign of the local recon unit (guarded reads; defaults to "RECON UNIT").
func _local_callsign() -> String:
	var nm: Node = get_node_or_null("/root/NetworkManager")
	if nm != null:
		if nm.has_method("get_local_info"):
			var li: Variant = nm.call("get_local_info")
			if typeof(li) == TYPE_DICTIONARY:
				var n: String = str((li as Dictionary).get("name", "")).strip_edges()
				if n != "":
					return n
		var pv: Variant = nm.get("profile")
		if typeof(pv) == TYPE_DICTIONARY:
			var n2: String = str((pv as Dictionary).get("name", "")).strip_edges()
			if n2 != "":
				return n2
	return "RECON UNIT"


## Legacy OSD unit tag: stored internally only (the directive plate was removed).
func _update_unit_osd() -> void:
	_unit_osd_text = "UNIT %s  ·  AUTONOMOUS" % _local_callsign().to_upper()


## Legacy resource refresh: mirrors economy values internally only - the HUD has no
## resource plate any more (Research / Scrap / Core Data live on Hub/Airlock screens).
func _update_resources() -> void:
	_last_research = int(GameSession.research_total)
	_last_scrap = int(GameSession.scrap_total)
	var core: int = 0
	if NetworkManager.has_method("get_core_data"):
		var cv: Variant = NetworkManager.call("get_core_data")
		if typeof(cv) == TYPE_INT or typeof(cv) == TYPE_FLOAT:
			core = int(cv)
	_last_core = core


## Reads the local player's walkie state with guarded property access so the HUD keeps
## working (defaults: OFF, not equipped, 100% charge) if the player script lacks the fields.
func _read_walkie_state(player: Node) -> void:
	if player == null or not is_instance_valid(player):
		_radio_walkie_on = false
		_radio_walkie_equipped = false
		_radio_walkie_charge = RADIO_CHARGE_MAX
		_radio_flash_primed = false
		_radio_flash_prev_charge = -1
		return
	var on_v: Variant = player.get("walkie_on")
	if typeof(on_v) == TYPE_BOOL:
		_radio_walkie_on = bool(on_v)
	elif player.has_method("is_walkie_on"):
		var ov: Variant = player.call("is_walkie_on")
		_radio_walkie_on = typeof(ov) == TYPE_BOOL and bool(ov)
	else:
		_radio_walkie_on = false
	var eq_v: Variant = player.get("walkie_equipped")
	if typeof(eq_v) == TYPE_BOOL:
		_radio_walkie_equipped = bool(eq_v)
	elif player.has_method("is_walkie_equipped"):
		var ev: Variant = player.call("is_walkie_equipped")
		_radio_walkie_equipped = typeof(ev) == TYPE_BOOL and bool(ev)
	else:
		# Fallback for player scripts without the property: equipped = walkie slot selected.
		_radio_walkie_equipped = _selected_slot_holds(player, "walkie_talkie")
	var ch_v: Variant = player.get("walkie_charge")
	if typeof(ch_v) == TYPE_FLOAT or typeof(ch_v) == TYPE_INT:
		_radio_walkie_charge = clampf(float(ch_v), 0.0, RADIO_CHARGE_MAX)
	elif player.has_method("get_walkie_charge_ratio"):
		var rv: Variant = player.call("get_walkie_charge_ratio")
		if typeof(rv) == TYPE_FLOAT or typeof(rv) == TYPE_INT:
			_radio_walkie_charge = clampf(float(rv) * RADIO_CHARGE_MAX, 0.0, RADIO_CHARGE_MAX)
		else:
			_radio_walkie_charge = RADIO_CHARGE_MAX
	else:
		_radio_walkie_charge = RADIO_CHARGE_MAX
	# Subtle chip flash when the walkie powers on/off or its charge percentage changes
	# (primed on the first read so spawning the HUD never flashes).
	var charge_i: int = int(round(_radio_walkie_charge))
	if _radio_flash_primed:
		if _radio_walkie_on != _radio_flash_prev_on or charge_i != _radio_flash_prev_charge:
			_radio_flash = UIArt.RADIO_FLASH_DURATION
	_radio_flash_primed = true
	_radio_flash_prev_on = _radio_walkie_on
	_radio_flash_prev_charge = charge_i


## True when the player's currently selected hotbar slot holds `item_id` (guarded reads).
func _selected_slot_holds(player: Node, item_id: String) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var sv: Variant = player.get("selected_slot")
	if typeof(sv) != TYPE_INT and typeof(sv) != TYPE_FLOAT:
		return false
	var idx: int = int(sv)
	var inv: Variant = player.get("inventory")
	if inv == null or not (inv is Object):
		return false
	var io: Object = inv as Object
	var sl: Variant = io.get("slots")
	if typeof(sl) == TYPE_ARRAY:
		var slots: Array = sl as Array
		if idx >= 0 and idx < slots.size() and typeof(slots[idx]) == TYPE_DICTIONARY:
			return str((slots[idx] as Dictionary).get("id", "")) == item_id
	if io.has_method("get_slot"):
		var entry: Variant = io.call("get_slot", idx)
		if typeof(entry) == TYPE_DICTIONARY:
			return str((entry as Dictionary).get("id", "")) == item_id
	return false


func _update_player_state(player: Node) -> void:
	if player == null:
		# Local player disappeared (scene teardown / disconnect): drop stale captions.
		if _player_seen:
			_player_seen = false
			_player_alive_prev = true
			_clear_all_subtitles()
		_death_overlay.visible = false
		_last_health = -1.0
		_player_halluc = 0.0
		_hide_body_status()
		_reset_stamina_context()
		_set_prompt(false, "")
		_radio_has_walkie = false
		_radio_walkie_on = false
		_radio_walkie_equipped = false
		_radio_walkie_charge = RADIO_CHARGE_MAX
		_radio_tx_player = false
		_radio_tx_voice = false
		_radio_traffic_until_msec = 0
		_refresh_radio_chip()
		_set_radar(false, [], 0.0)
		return

	var alive: bool = _is_player_alive(player)
	_player_seen = true
	if not alive and _player_alive_prev:
		# Death transition: clear the active caption + queue immediately.
		_clear_all_subtitles()
	_player_alive_prev = alive
	_death_overlay.visible = not alive
	if not alive:
		_refresh_death_overlay_runtime(player)

	# Top-left body damage diagram (purely visual: reads health / max_health, never writes).
	var max_hp: float = _player_max(player, "max_health", "get_max_health", 100.0)
	var hp: float = clampf(_player_float(player, "health", max_hp), 0.0, max_hp)
	var hp_ratio: float = clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	if _body_status != null:
		_body_status.visible = true
		_update_chassis_damage(0.0 if not alive else hp_ratio)

	# Damage vignette flash on health drop.
	if alive and _last_health >= 0.0 and hp < _last_health - 0.5:
		flash_damage()
	_last_health = hp

	_player_halluc = maxf(0.0, _player_float(player, "hallucination_time", 0.0))

	# Contextual stamina bar (reads stamina / sprinting; timers only advance in _process).
	_update_stamina_context(0.0)

	# Interaction prompt.
	var prompt: String = ""
	var pv: Variant = player.get("current_prompt")
	if typeof(pv) == TYPE_STRING:
		prompt = str(pv).strip_edges()
	_set_prompt(alive and prompt != "" and not GameSession.is_ui_blocked(), _format_prompt(prompt))

	# Radio / walkie chip: inventory possession, walkie power/equip/charge (guarded property
	# reads, polling each 10 Hz tick), local PTT from the player flag and/or VoiceService,
	# and optional remote-traffic hooks.
	_radio_has_walkie = _player_has_item(player, "walkie_talkie")
	if not _radio_has_walkie and player.has_method("has_walkie"):
		var hw_v: Variant = player.call("has_walkie")
		if typeof(hw_v) == TYPE_BOOL and bool(hw_v):
			_radio_has_walkie = true
	_read_walkie_state(player)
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


# ===========================================================================
# Hotbar
# ===========================================================================

func _update_hotbar(player: Node) -> void:
	# Walkie power/equip/charge feed the Walkie-Talkie slot read-out; re-read with guarded
	# property access so a direct call (tests / signal refresh) sees the latest values.
	if player != null and is_instance_valid(player):
		_read_walkie_state(player)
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
	# Include the walkie read-out so power toggles, draining charge and equip changes repaint.
	sig_parts.append("W%d:%d:%d" % [1 if _radio_walkie_on else 0, int(round(_radio_walkie_charge)), 1 if _radio_walkie_equipped else 0])
	var new_ids: Array[String] = ["", "", "", ""]
	var new_counts: Array[int] = [0, 0, 0, 0]
	for i in range(4):
		var id_s: String = ""
		var count_s: int = 0
		if i < slots.size() and typeof(slots[i]) == TYPE_DICTIONARY:
			var sd: Dictionary = slots[i] as Dictionary
			id_s = str(sd.get("id", ""))
			var cv: Variant = sd.get("count", 0)
			if typeof(cv) == TYPE_INT or typeof(cv) == TYPE_FLOAT:
				count_s = int(cv)
		new_ids[i] = id_s
		new_counts[i] = count_s
		sig_parts.append("%s:%d" % [id_s, count_s])
	var sig: String = "|".join(sig_parts)
	if sig == _hotbar_sig:
		return
	_hotbar_sig = sig
	# Motion: equip/select pulses the newly selected slot; pickup / use / drop pulses every
	# slot whose item id or count changed. The first update after binding only primes the
	# trackers, so spawning the HUD never flashes every slot.
	if _hotbar_primed:
		if selected >= 0 and selected < 4 and selected != _hotbar_prev_selected:
			_trigger_slot_pulse(selected)
		for i in range(4):
			if new_ids[i] != _hotbar_prev_ids[i] or new_counts[i] != _hotbar_prev_counts[i]:
				_trigger_slot_pulse(i)
	else:
		_hotbar_primed = true
	_hotbar_prev_ids = new_ids
	_hotbar_prev_counts = new_counts
	_hotbar_prev_selected = selected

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
			_slot_name_labels[i].add_theme_color_override("font_color", Color(0.98, 0.93, 0.80, 1.0) if is_sel else COL_TEXT)
			_slot_count_labels[i].text = ("x%d" % count) if count > 1 else ""
			_slot_bars[i].color = Color(item_color.r, item_color.g, item_color.b, 0.95 if is_sel else 0.72)
			# Walkie-Talkie slot: live charge + power read-out on the second line.
			var sub_text: String = ""
			var sub_col: Color = COL_DIM
			if item_id == "walkie_talkie":
				var wpct: int = clampi(int(round(_radio_walkie_charge)), 0, int(RADIO_CHARGE_MAX))
				if _radio_walkie_charge <= 0.0:
					sub_text = "PWR %d%%  ·  OFF" % wpct
					sub_col = COL_RADIO_DEAD
				elif _radio_walkie_on:
					sub_text = "PWR %d%%  ·  ON" % wpct
					sub_col = COL_RADIO_LOW if _radio_walkie_charge <= RADIO_LOW_CHARGE else COL_RADIO_MONITOR
				else:
					sub_text = "PWR %d%%  ·  OFF" % wpct
					sub_col = COL_RADIO_OFF
			if i < _slot_sub_labels.size() and _slot_sub_labels[i] != null:
				_slot_sub_labels[i].text = sub_text
				_slot_sub_labels[i].add_theme_color_override("font_color", sub_col if sub_text != "" else COL_DIM)
			if i < _slot_icons.size() and _slot_icons[i] != null:
				var tex: Texture2D = UIArt.item_icon(item_id)
				_slot_icons[i].texture = tex
				_slot_icons[i].visible = tex != null
				_slot_icons[i].modulate = Color(1.0, 0.97, 0.90, 1.0) if is_sel else Color(0.84, 0.82, 0.74, 1.0)
		else:
			_slot_panels[i].add_theme_stylebox_override("panel", _slot_style_selected if is_sel else _slot_style_empty)
			_slot_name_labels[i].text = "EMPTY"
			_slot_name_labels[i].add_theme_color_override("font_color", Color(0.82, 0.75, 0.58, 0.95) if is_sel else Color(0.478, 0.467, 0.420, 0.80))
			_slot_count_labels[i].text = ""
			_slot_bars[i].color = Color(0.227, 0.239, 0.204, 0.50)
			if i < _slot_sub_labels.size() and _slot_sub_labels[i] != null:
				_slot_sub_labels[i].text = ""
			if i < _slot_icons.size() and _slot_icons[i] != null:
				_slot_icons[i].texture = null
				_slot_icons[i].visible = false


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
		var col: Color = Color(0.80, 0.78, 0.70, 1.0)
		var cv: Variant = inf2.get("suit_color", null)
		if typeof(cv) == TYPE_COLOR:
			col = cv as Color
		if not alive:
			col = Color(0.45, 0.44, 0.39, 1.0)

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		var sw := ColorRect.new()
		sw.color = col
		sw.custom_minimum_size = Vector2(6, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sw)
		if not alive:
			# Dead operators get a small rust skull marker in the squad read-out.
			var skull: TextureRect = UIArt.icon_rect("skull", 12.0, Color(0.88, 0.48, 0.32, 1.0))
			skull.name = "DeadIcon"
			row.add_child(skull)
		var nl := _label(name_text, 12, col)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(nl)

		var status: String = ""
		var status_col: Color = COL_MUTED
		if not alive:
			status = "DEAD"
			status_col = Color(0.88, 0.48, 0.32, 1.0)
		elif in_airlock:
			if _ready_for(ready_map, pid):
				status = "READY ✓"
				status_col = COL_OK
			else:
				status = "WAITING"
				status_col = COL_MUTED
		elif pid == 1:
			status = "HOST"
			status_col = Color(0.62, 0.78, 0.70, 1.0)
		if status != "":
			var sl := _label(status, 10, status_col, false, "mono")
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
		_update_autosave_feedback(false)
		return
	var st_v: Variant = GameSession.call("get_airlock_status")
	if typeof(st_v) != TYPE_DICTIONARY:
		_airlock_panel.visible = false
		_update_autosave_feedback(false)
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
	_update_autosave_feedback(true)


# ===========================================================================
# Airlock autosave indicator (pure UI read of the slot file GameSession writes)
# ===========================================================================

func _reset_autosave_tracking() -> void:
	_autosave_slot = 0
	_autosave_start_sig = ""
	_autosave_last_sig = ""
	_autosave_archived = false
	_autosave_state = "idle"
	_autosave_time_str = ""
	_autosave_started_msec = 0
	if _autosave_label != null:
		_autosave_label.visible = false


func _autosave_slot_path(slot: int) -> String:
	if SaveManager != null and SaveManager.has_method("slot_path"):
		var pv: Variant = SaveManager.call("slot_path", slot)
		if typeof(pv) == TYPE_STRING and str(pv) != "":
			return str(pv)
	return "user://saves/run_slot_%d.json" % slot


## Cheap content signature of a slot file (mtime + length + text hash) or "" when missing.
func _autosave_signature(slot: int) -> String:
	var path: String = _autosave_slot_path(slot)
	if path == "" or not FileAccess.file_exists(path):
		return ""
	var mt: int = FileAccess.get_modified_time(path)
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "m:%d" % mt
	var txt: String = f.get_as_text()
	f.close()
	return "%d:%d:%d" % [mt, txt.length(), txt.hash()]


## Shows the Airlock autosave state for GameSession.active_slot without touching save/core:
##   pending  -> "AUTOSAVE // SLOT N STANDING BY" (dim green, first ~2.5 s)
##   overdue  -> "AUTOSAVE // SLOT N PENDING — AWAITING SAVE WRITE" (amber, if no write lands)
##   archived -> "AUTOSAVE // SLOT N ARCHIVED  ·  HH:MM:SS UTC" (green; slot file changed on disk)
## The archived time refreshes when a later autosave (e.g. after a vending purchase) rewrites it.
func _update_autosave_feedback(in_airlock: bool) -> void:
	if _autosave_label == null:
		return
	if not in_airlock:
		_reset_autosave_tracking()
		return
	var slot: int = clampi(int(GameSession.active_slot), 1, 3)
	if _autosave_slot != slot:
		_autosave_slot = slot
		_autosave_start_sig = _autosave_signature(slot)
		_autosave_last_sig = _autosave_start_sig
		_autosave_archived = false
		_autosave_time_str = ""
		_autosave_started_msec = Time.get_ticks_msec()
	var sig: String = _autosave_signature(slot)
	if sig != "" and sig != _autosave_start_sig:
		_autosave_archived = true
		if sig != _autosave_last_sig:
			_autosave_last_sig = sig
			var mt: int = FileAccess.get_modified_time(_autosave_slot_path(slot))
			_autosave_time_str = (Time.get_time_string_from_unix_time(mt) + " UTC") if mt > 0 else ""
	var elapsed: float = float(Time.get_ticks_msec() - _autosave_started_msec) / 1000.0
	if _autosave_archived:
		_autosave_state = "archived"
		var suffix: String = ("  ·  " + _autosave_time_str) if _autosave_time_str != "" else ""
		_autosave_label.text = "AUTOSAVE // SLOT %d ARCHIVED%s" % [slot, suffix]
		_autosave_label.add_theme_color_override("font_color", UIArt.PHOSPHOR)
	elif elapsed >= 2.5:
		_autosave_state = "overdue"
		_autosave_label.text = "AUTOSAVE // SLOT %d PENDING — AWAITING SAVE WRITE" % slot
		_autosave_label.add_theme_color_override("font_color", UIArt.PHOSPHOR_AMBER)
	else:
		_autosave_state = "pending"
		_autosave_label.text = "AUTOSAVE // SLOT %d STANDING BY" % slot
		_autosave_label.add_theme_color_override("font_color", UIArt.PHOSPHOR_DIM)
	_autosave_label.visible = true


## Snapshot for tests / automation:
## {state, slot, archived, text, saved_at, label_visible}.
func get_autosave_status() -> Dictionary:
	return {
		"state": _autosave_state,
		"slot": _autosave_slot,
		"archived": _autosave_archived,
		"text": _autosave_label.text if _autosave_label != null else "",
		"saved_at": _autosave_time_str,
		"label_visible": _autosave_label != null and _autosave_label.visible,
	}


# ===========================================================================
# Motion micro-feedback (Milestone 6.5: deterministic timers, no Tween nodes)
# ===========================================================================

func _trigger_slot_pulse(index: int) -> void:
	if index < 0 or index >= _slot_pulse.size():
		return
	_slot_pulse[index] = _slot_pulse_dur


func _reset_slot_panel_fx(panel: Control) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	panel.scale = Vector2.ONE
	panel.modulate = Color.WHITE


## Applies the bright tint of the walkie-chip change flash while preserving the per-state
## alpha computed in _update_overlays (0 = exact white).
func _apply_radio_flash(flash_k: float) -> void:
	if _radio_panel == null or not is_instance_valid(_radio_panel):
		return
	var f: float = clampf(flash_k, 0.0, 1.0)
	var pa: float = _radio_panel.modulate.a
	var la: float = _radio_label.modulate.a if _radio_label != null and is_instance_valid(_radio_label) else 1.0
	var r: float = 1.0 + 0.35 * f
	var g: float = 1.0 + 0.35 * f
	var b: float = 1.0 + 0.22 * f
	_radio_panel.modulate = Color(r, g, b, pa)
	if _radio_label != null and is_instance_valid(_radio_label):
		_radio_label.modulate = Color(r, g, b, la)


## Clears every transient HUD micro-animation back to its exact idle state (no drift).
func _reset_motion_fx() -> void:
	for i in range(_slot_pulse.size()):
		_slot_pulse[i] = 0.0
	for i in range(_slot_panels.size()):
		_reset_slot_panel_fx(_slot_panels[i] as Control)
	_radio_flash = 0.0
	_apply_radio_flash(0.0)


## Opening the pause overlay: clear transient motion and restart the typewriter cursors
## cleanly (typewriter timers freeze while paused — see _is_motion_paused()).
func _on_pause_motion_pause() -> void:
	_reset_motion_fx()
	_sub_blink = 0.0
	_notif_clock = 0.0


func _update_motion_fx(delta: float) -> void:
	# Hotbar slot pulses: short bright scale bell around the centre (0.22 s).
	for i in range(_slot_pulse.size()):
		var rem: float = _slot_pulse[i]
		var panel: Control = null
		if i < _slot_panels.size():
			panel = _slot_panels[i] as Control
		if rem > 0.0:
			rem = maxf(0.0, rem - delta)
			_slot_pulse[i] = rem
			if panel != null and is_instance_valid(panel):
				if rem <= 0.0:
					_reset_slot_panel_fx(panel)
				else:
					var bell: float = UIArt.pulse_bell(rem, _slot_pulse_dur)
					if panel.size.x > 1.0 and panel.size.y > 1.0:
						panel.pivot_offset = panel.size * 0.5
					panel.scale = Vector2.ONE * (1.0 + 0.045 * bell)
					panel.modulate = Color(1.0 + 0.40 * bell, 1.0 + 0.40 * bell, 1.0 + 0.26 * bell, 1.0)
		elif panel != null and is_instance_valid(panel) and (panel.scale != Vector2.ONE or panel.modulate != Color.WHITE):
			_reset_slot_panel_fx(panel)


## Motion snapshot for tests / automation: pulse timers + transforms, radio flash timers,
## typewriter blink clocks and the pause freeze flag. (Battery-bar flash was removed with
## the old vitals plate; the contextual stamina bar has its own get_stamina_visibility().)
func get_motion_state() -> Dictionary:
	var pulses: Array = []
	for i in range(_slot_pulse.size()):
		pulses.append(_slot_pulse[i])
	var scales: Array = []
	var mods: Array = []
	for i in range(_slot_panels.size()):
		var p: Control = _slot_panels[i] as Control
		scales.append(p.scale if p != null and is_instance_valid(p) else Vector2.ONE)
		mods.append(p.modulate if p != null and is_instance_valid(p) else Color.WHITE)
	return {
		"slot_pulse": pulses,
		"slot_pulse_duration": _slot_pulse_dur,
		"slot_scales": scales,
		"slot_modulates": mods,
		"radio_flash": _radio_flash,
		"radio_panel_modulate": _radio_panel.modulate if _radio_panel != null and is_instance_valid(_radio_panel) else Color.WHITE,
		"radio_label_modulate": _radio_label.modulate if _radio_label != null and is_instance_valid(_radio_label) else Color.WHITE,
		"sub_blink": _sub_blink,
		"notif_blink": _notif_clock,
		"paused": _is_motion_paused(),
		"hotbar_primed": _hotbar_primed,
		"type_tick_serial": _type_tick_serial,
		"sub_tick_accum": _sub_tick_accum,
		"notif_tick_accum": _notif_tick_accum,
	}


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


func _make_button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 38)
	UIArt.set_button_font_size(b, 13)
	UIArt.style_button(b, "primary" if primary else "default")
	return b


func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: int = 12, pad_y: int = 8, heavy: bool = false) -> StyleBoxFlat:
	# Boxy stamped-steel plate via UIArt (2 px corners, optional heavy bevel on top/left).
	return UIArt.box(bg, border, border_w, mini(radius, 3), pad_x, pad_y, heavy)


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
		var font: Font = UIArt.font("mono")
		if font == null:
			return
		# Range rings + faint sweep (dim CRT-teal phosphor, no neon cyan).
		var teal: Color = UIArt.TEAL
		draw_arc(c, RADAR_RADIUS, 0.0, TAU, 72, Color(teal.r, teal.g, teal.b, 0.22), 1.0, true)
		draw_arc(c, RADAR_RADIUS * 0.5, 0.0, TAU, 48, Color(teal.r, teal.g, teal.b, 0.13), 1.0, true)
		var sweep: float = fposmod(time_left * 2.4, 3.0)
		draw_arc(c, RADAR_RADIUS * 0.99, sweep - 0.45, sweep, 18, Color(teal.r, teal.g, teal.b, 0.32), 2.0, true)
		# Contacts (close = rust, far = faded amber).
		for p in pings:
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pd: Dictionary = p as Dictionary
			var ang: float = float(pd.get("angle", 0.0))
			var dist: float = float(pd.get("dist", 0.0))
			var radius: float = 28.0 + (RADAR_RADIUS - 28.0) * clampf(dist / RANGE_M, 0.0, 1.0)
			var pos: Vector2 = c + Vector2(sin(ang), -cos(ang)) * radius
			var col: Color = Color(0.95, 0.50, 0.34, 0.95) if dist < 6.0 else Color(0.90, 0.70, 0.34, 0.92)
			draw_circle(pos, 6.0, Color(col.r, col.g, col.b, 0.22))
			draw_circle(pos, 3.0, col)
			var txt: String = "%dm" % int(round(dist))
			draw_string(font, pos + Vector2(-24.0, 18.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 12, Color(col.r, col.g, col.b, 0.95))
		# Title under the radar ring.
		var title: String = "MOTION SENSOR  ·  %d CONTACT%s  ·  %.1fs" % [pings.size(), "" if pings.size() == 1 else "S", maxf(0.0, time_left)]
		draw_string(font, c + Vector2(-170.0, RADAR_RADIUS + 30.0), title, HORIZONTAL_ALIGNMENT_CENTER, 340.0, 13, Color(teal.r, teal.g, teal.b, 0.95))


# ===========================================================================
# Radio level bars for the radio chip (four tiny animated bars, pure _draw)
# ===========================================================================

class _RadioBars extends Control:
	var active: bool = false   # true while transmitting or receiving (animated pseudo-level meter)
	var traffic: bool = false  # true for remote/Mimic traffic (softer animation)
	var color: Color = Color(0.62, 0.66, 0.58, 0.94)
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


# ===========================================================================
# Old-equipment panel trim: four tiny rivets + a faint top hairline
# ===========================================================================

class _PanelTrim extends Control:
	## Follows a HUD panel's rectangle and draws tiny screw/rivet dots in the four corners
	## plus a faint lit hairline along the top inner edge. Pure _draw, mouse-transparent.
	var target: Control = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_delta: float) -> void:
		if target == null or not is_instance_valid(target):
			return
		if position != target.position or size != target.size:
			position = target.position
			size = target.size
			queue_redraw()

	func _draw() -> void:
		if size.x < 24.0 or size.y < 18.0:
			return
		var steel := Color(0.62, 0.60, 0.50, 0.55)
		var dark := Color(0.04, 0.05, 0.04, 0.80)
		var pts: Array[Vector2] = [
			Vector2(6.5, 6.5), Vector2(size.x - 6.5, 6.5),
			Vector2(6.5, size.y - 6.5), Vector2(size.x - 6.5, size.y - 6.5),
		]
		for p in pts:
			draw_circle(p, 1.8, dark)
			draw_circle(p, 1.05, steel)
		draw_line(Vector2(10.0, 2.0), Vector2(size.x - 10.0, 2.0), Color(0.74, 0.72, 0.60, 0.10), 1.0)


# ===========================================================================
# Top-left body damage diagram (self-drawn, cosmetic, pure _draw)
# ===========================================================================

## Front-view recon-robot silhouette drawn from vector shapes. Purely cosmetic: the HUD feeds
## it health / max_health and it maps the ratio to one of five damage states:
##   intact  >= 0.85  cool bone/green-grey, clean
##   light   >= 0.60  amber, arms scuffed/tinted
##   heavy   >= 0.30  rust/orange, torso + helmet cracks, one arm dimmed
##   critical > 0.0   red, broken/flickering segments + pulsing sparks (clock driven)
##   dead    <= 0.0   dark, collapsed silhouette, no pulse
class _ChassisStatus extends Control:
	const STATE_INTACT := "intact"
	const STATE_LIGHT := "light"
	const STATE_HEAVY := "heavy"
	const STATE_CRITICAL := "critical"
	const STATE_DEAD := "dead"
	const LIGHT_RATIO := 0.85
	const HEAVY_RATIO := 0.60
	const CRITICAL_RATIO := 0.30
	const COL_INTACT := Color(0.74, 0.82, 0.72, 0.96)
	const COL_LIGHT := Color(0.851, 0.643, 0.255, 0.98)
	const COL_HEAVY := Color(0.80, 0.42, 0.24, 0.98)
	const COL_CRITICAL := Color(0.92, 0.25, 0.19, 1.0)
	const COL_DEAD := Color(0.32, 0.30, 0.28, 0.88)
	const COL_BONE := Color(0.74, 0.82, 0.72, 0.96)
	const COL_OPTIC := Color(0.80, 0.98, 0.84, 0.98)
	const COL_OUTLINE := Color(0.02, 0.03, 0.025, 0.88)

	var ratio: float = 1.0
	var state: String = STATE_INTACT
	var color: Color = COL_INTACT
	var parts_damaged: Array = []
	var clock: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(140.0, 158.0)

	static func state_for(ratio_in: float) -> String:
		var r: float = clampf(ratio_in, 0.0, 1.0)
		if r <= 0.0:
			return STATE_DEAD
		if r >= LIGHT_RATIO:
			return STATE_INTACT
		if r >= HEAVY_RATIO:
			return STATE_LIGHT
		if r >= CRITICAL_RATIO:
			return STATE_HEAVY
		return STATE_CRITICAL

	static func color_for(state_in: String) -> Color:
		match state_in:
			STATE_LIGHT:
				return COL_LIGHT
			STATE_HEAVY:
				return COL_HEAVY
			STATE_CRITICAL:
				return COL_CRITICAL
			STATE_DEAD:
				return COL_DEAD
			_:
				return COL_INTACT

	static func parts_for(state_in: String) -> Array:
		match state_in:
			STATE_LIGHT:
				return ["left_arm", "right_arm"]
			STATE_HEAVY:
				return ["left_arm", "right_arm", "torso", "head"]
			STATE_CRITICAL:
				return ["left_arm", "right_arm", "left_leg", "right_leg", "torso", "head", "pelvis"]
			STATE_DEAD:
				return ["left_arm", "right_arm", "left_leg", "right_leg", "torso", "head", "pelvis"]
			_:
				return []

	func set_health_ratio(r: float) -> void:
		var nr: float = clampf(r, 0.0, 1.0)
		var ns: String = state_for(nr)
		var nc: Color = color_for(ns)
		if absf(nr - ratio) < 0.0001 and ns == state and nc == color:
			return
		ratio = nr
		state = ns
		color = nc
		parts_damaged = parts_for(ns)
		queue_redraw()

	func set_motion_clock(t: float) -> void:
		clock = t
		if state == STATE_CRITICAL:
			queue_redraw()

	func _pulse_amount() -> float:
		if state != STATE_CRITICAL:
			return 0.0
		return 0.5 + 0.5 * sin(clock * 7.0)

	func _label_text() -> String:
		return "CHASSIS %d%%" % int(round(ratio * 100.0))

	func get_damage_state() -> Dictionary:
		return {
			"ratio": ratio,
			"state": state,
			"color": color,
			"color_hex": color.to_html(false),
			"parts_damaged": parts_damaged.duplicate(),
			"label": _label_text(),
			"visible": visible and is_visible_in_tree(),
			"pulse": _pulse_amount(),
		}

	func _part_color(part: String) -> Color:
		if parts_damaged.has(part):
			return color
		return COL_BONE

	func _seg(a: Vector2, b: Vector2, width: float, col: Color) -> void:
		var ow: float = width + 3.0
		draw_line(a, b, COL_OUTLINE, ow, true)
		draw_circle(a, ow * 0.5, COL_OUTLINE)
		draw_circle(b, ow * 0.5, COL_OUTLINE)
		draw_line(a, b, col, width, true)
		draw_circle(a, width * 0.5, col)
		draw_circle(b, width * 0.5, col)

	func _poly(pts: Array, col: Color) -> void:
		var arr := PackedVector2Array()
		for p in pts:
			arr.append(p as Vector2)
		draw_colored_polygon(arr, col)
		var closed := PackedVector2Array(arr)
		closed.append(arr[0])
		draw_polyline(closed, COL_OUTLINE, 2.0, true)

	func _spark(pos: Vector2, k: float) -> void:
		var c := Color(1.0, 0.84, 0.52, 0.92 * k)
		draw_circle(pos, 2.8, Color(c.r, c.g, c.b, 0.30 * k))
		draw_line(pos + Vector2(-4.0, 0.0), pos + Vector2(4.0, 0.0), c, 1.4, true)
		draw_line(pos + Vector2(0.0, -4.0), pos + Vector2(0.0, 4.0), c, 1.4, true)

	func _draw() -> void:
		var w: float = maxf(size.x, 140.0)
		var h: float = maxf(size.y, 158.0)
		var cx: float = w * 0.5
		# Subtle dark halo behind the silhouette so it reads over lit corridors (no panel).
		draw_circle(Vector2(cx, 76.0), 60.0, Color(0.01, 0.015, 0.012, 0.10))
		draw_circle(Vector2(cx, 76.0), 44.0, Color(0.01, 0.015, 0.012, 0.10))
		if state == STATE_DEAD:
			# Collapsed silhouette: squashed + slumped, dark, no pulse/sparks.
			draw_set_transform(Vector2(cx, 138.0), -0.16, Vector2(1.04, 0.58))
			_draw_silhouette(cx)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			_draw_silhouette(cx)
		var font: Font = UIArt.font("mono")
		if font == null:
			return
		var txt: String = _label_text()
		var fsize: int = 12
		var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		var tx: float = cx - tw * 0.5
		var ty: float = h - 3.0
		var lcol: Color = color
		lcol.a = 0.95
		draw_string_outline(font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, Color(0.01, 0.015, 0.012, 0.86))
		draw_string(font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, lcol)
		# Broken-segment glint on the optic at peak pulse (critical only).
		if state == STATE_CRITICAL:
			var pulse: float = _pulse_amount()
			draw_circle(Vector2(cx - 12.0, 21.0), 1.6, Color(1.0, 0.62, 0.42, 0.25 + 0.6 * pulse))

	func _draw_silhouette(cx: float) -> void:
		var crit: bool = state == STATE_CRITICAL
		var heavy: bool = state == STATE_HEAVY
		var pulse: float = _pulse_amount() if crit else 0.0
		var flick_on: bool = true
		if crit:
			flick_on = fposmod(clock * 5.5, 1.0) < 0.62
		# --- Legs ---
		var leg_col: Color = _part_color("left_leg")
		var lhip := Vector2(cx - 8.0, 96.0)
		var lknee := Vector2(cx - 10.0, 118.0)
		var lankle := Vector2(cx - 13.0, 134.0)
		_seg(lhip, lknee, 10.0, leg_col)
		if crit:
			# Broken shin: only the upper half of the left leg is attached.
			_seg(lknee, Vector2(lknee.x - 1.5, lknee.y + 7.0), 9.5, leg_col)
			var spark_k: float = 0.35 + 0.65 * pulse
			draw_circle(lknee + Vector2(0.0, 8.5), 2.6, Color(1.0, 0.84, 0.52, spark_k))
		else:
			_seg(lknee, lankle, 10.0, leg_col)
			_seg(lankle, Vector2(cx - 22.0, 136.0), 6.0, leg_col)
		var rleg_col: Color = _part_color("right_leg")
		if heavy and not parts_damaged.has("right_leg"):
			rleg_col = rleg_col.darkened(0.28)
			rleg_col.a = 0.80
		var rhip := Vector2(cx + 8.0, 96.0)
		var rknee := Vector2(cx + 10.0, 118.0)
		var rankle := Vector2(cx + 13.0, 134.0)
		_seg(rhip, rknee, 10.0, rleg_col)
		_seg(rknee, rankle, 10.0, rleg_col)
		_seg(rankle, Vector2(cx + 22.0, 136.0), 6.0, rleg_col)
		# --- Arms ---
		var larm_col: Color = _part_color("left_arm")
		_seg(Vector2(cx - 26.0, 46.0), Vector2(cx - 35.0, 64.0), 8.5, larm_col)
		_seg(Vector2(cx - 35.0, 64.0), Vector2(cx - 33.0, 84.0), 7.5, larm_col)
		var rarm_col: Color = _part_color("right_arm")
		if heavy and not crit:
			# Heavy damage dims one arm.
			rarm_col = rarm_col.darkened(0.34)
			rarm_col.a = 0.58
		elif state == STATE_LIGHT:
			rarm_col.a = 0.86
		var r_elbow := Vector2(cx + 35.0, 64.0)
		var r_hand := Vector2(cx + 33.0, 84.0)
		_seg(Vector2(cx + 26.0, 46.0), r_elbow, 8.5, rarm_col)
		if crit:
			# Detached forearm dangles outwards and flickers with the clock.
			r_elbow = Vector2(cx + 38.0, 66.0)
			r_hand = Vector2(cx + 42.0, 84.0)
		if flick_on or not crit:
			_seg(r_elbow, r_hand, 7.5, rarm_col)
		# --- Pelvis ---
		_poly([Vector2(cx - 13.0, 84.0), Vector2(cx + 13.0, 84.0), Vector2(cx + 11.0, 96.0), Vector2(cx - 11.0, 96.0)], _part_color("pelvis"))
		draw_line(Vector2(cx, 87.0), Vector2(cx, 95.0), COL_OUTLINE, 2.0)
		# --- Torso / chassis ---
		_poly([Vector2(cx - 22.0, 40.0), Vector2(cx + 22.0, 40.0), Vector2(cx + 24.0, 48.0), Vector2(cx + 18.0, 76.0), Vector2(cx + 10.0, 82.0), Vector2(cx - 10.0, 82.0), Vector2(cx - 18.0, 76.0), Vector2(cx - 24.0, 48.0)], _part_color("torso"))
		var core_col: Color = COL_OPTIC
		if state == STATE_DEAD:
			core_col = COL_DEAD.darkened(0.15)
		elif crit:
			core_col = Color(1.0, 0.52, 0.36, 0.55 + 0.45 * pulse)
		elif parts_damaged.has("torso"):
			core_col = color.lightened(0.35)
		if crit:
			draw_circle(Vector2(cx, 56.0), 11.0 + 3.0 * pulse, Color(color.r, color.g, color.b, 0.22 + 0.18 * pulse))
		draw_circle(Vector2(cx, 56.0), 5.0, core_col)
		draw_line(Vector2(cx - 11.0, 69.0), Vector2(cx - 2.0, 69.0), COL_OUTLINE, 2.5)
		draw_line(Vector2(cx + 2.0, 69.0), Vector2(cx + 11.0, 69.0), COL_OUTLINE, 2.5)
		# --- Neck + helmet + optic ---
		var head_col: Color = _part_color("head")
		draw_rect(Rect2(cx - 6.0, 34.0, 12.0, 6.0), head_col)
		_poly([Vector2(cx - 17.0, 34.0), Vector2(cx - 18.0, 18.0), Vector2(cx - 12.0, 9.0), Vector2(cx + 12.0, 9.0), Vector2(cx + 18.0, 18.0), Vector2(cx + 17.0, 34.0)], head_col)
		draw_line(Vector2(cx + 8.0, 12.0), Vector2(cx + 15.0, 2.0), COL_OUTLINE, 3.6, true)
		draw_line(Vector2(cx + 8.0, 12.0), Vector2(cx + 15.0, 2.0), head_col, 1.8, true)
		draw_circle(Vector2(cx + 15.0, 2.0), 2.4, head_col)
		var visor_col: Color = COL_OPTIC
		if state == STATE_DEAD:
			visor_col = COL_DEAD.darkened(0.15)
		elif crit:
			visor_col = Color(1.0, 0.46, 0.32, 0.35 + 0.65 * (1.0 if flick_on else 0.35))
		draw_line(Vector2(cx - 11.0, 21.0), Vector2(cx + 11.0, 21.0), COL_OUTLINE, 7.5, true)
		draw_line(Vector2(cx - 10.0, 21.0), Vector2(cx + 10.0, 21.0), visor_col, 4.0, true)
		# --- Damage overlays: scuffs / cracks / sparks ---
		if state == STATE_LIGHT or heavy or crit:
			draw_line(Vector2(cx - 37.0, 60.0), Vector2(cx - 33.0, 65.0), COL_OUTLINE, 1.8, true)
			draw_line(Vector2(cx - 33.0, 72.0), Vector2(cx - 36.5, 76.0), COL_OUTLINE, 1.8, true)
			draw_line(Vector2(cx + 33.0, 64.0), Vector2(cx + 37.0, 68.0), COL_OUTLINE, 1.8, true)
		if heavy or crit:
			draw_polyline(PackedVector2Array([Vector2(cx - 9.0, 43.0), Vector2(cx - 3.0, 51.0), Vector2(cx - 8.0, 58.0), Vector2(cx - 1.0, 65.0)]), COL_OUTLINE, 2.0, true)
			draw_polyline(PackedVector2Array([Vector2(cx + 5.0, 47.0), Vector2(cx + 10.0, 55.0), Vector2(cx + 6.0, 61.0)]), COL_OUTLINE, 1.8, true)
			draw_polyline(PackedVector2Array([Vector2(cx + 4.0, 13.0), Vector2(cx + 1.0, 20.0), Vector2(cx + 6.0, 26.0)]), COL_OUTLINE, 2.0, true)
			draw_line(Vector2(cx - 16.0, 25.0), Vector2(cx - 12.0, 29.0), COL_OUTLINE, 1.6, true)
		if crit:
			draw_polyline(PackedVector2Array([Vector2(cx + 2.0, 86.0), Vector2(cx - 2.0, 91.0), Vector2(cx + 3.0, 95.0)]), COL_OUTLINE, 1.8, true)
			draw_line(Vector2(cx + 7.0, 102.0), Vector2(cx + 13.0, 108.0), COL_OUTLINE, 1.8, true)
			if pulse > 0.42:
				var sk: float = 0.35 + 0.65 * pulse
				_spark(Vector2(cx - 35.0, 64.0), sk)
				_spark(Vector2(cx + 36.5, 67.0), sk)
				if pulse > 0.72:
					_spark(Vector2(cx + 10.0, 118.0), sk)


# ===========================================================================
# Contextual stamina bar (slim, no numbers, custom-drawn)
# ===========================================================================

class _StaminaBar extends Control:
	const COL_TRACK := Color(0.02, 0.03, 0.025, 0.62)
	const COL_BORDER := Color(0.36, 0.40, 0.33, 0.55)
	const COL_FILL := Color(0.576, 0.631, 0.373, 0.96)      # UIArt.MOSS
	const COL_WARN := Color(0.851, 0.643, 0.255, 0.98)      # amber
	const COL_LOW := Color(0.88, 0.36, 0.24, 0.98)          # rust/red
	const LOW_THRESHOLD := 0.35
	const CRIT_THRESHOLD := 0.15

	var ratio: float = 1.0
	var fill_color: Color = COL_FILL

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(200.0, 5.0)

	func set_ratio(r: float) -> void:
		var nr: float = clampf(r, 0.0, 1.0)
		var nc: Color = COL_FILL
		if nr <= CRIT_THRESHOLD:
			nc = COL_LOW
		elif nr <= LOW_THRESHOLD:
			nc = COL_WARN
		if absf(nr - ratio) > 0.0001 or nc != fill_color:
			ratio = nr
			fill_color = nc
			queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 8.0 or h < 2.0:
			return
		draw_rect(Rect2(0.0, 0.0, w, h), COL_TRACK)
		draw_rect(Rect2(0.0, 0.0, w, h), COL_BORDER, false, 1.0)
		var inner_w: float = maxf(0.0, (w - 2.0) * ratio)
		if inner_w > 0.5:
			draw_rect(Rect2(1.0, 1.0, inner_w, maxf(1.0, h - 2.0)), fill_color)
