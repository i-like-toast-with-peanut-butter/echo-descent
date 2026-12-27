extends CanvasLayer
## IntroCutscene — first-launch recovery cutscene for the autonomous recon units.
##
## Runs as an autoload (`IntroCutscene="*res://scripts/ui/intro_cutscene.gd"`, layer 120,
## PROCESS_MODE_ALWAYS) or as a standalone runner. On the first start of the game (main
## menu, not headless, no `--no-intro`, NetworkManager.has_seen_intro() false) it plays:
##   black -> boot_commands -> vision_return -> messages -> finished
## Black CRT screen -> Surface Command recovery uplink commands type out -> the uplink
## wakes the unit (`GameSession.host_fresh_lobby`), vision returns with static/tearing
## while the local player's camera rises (`begin_boot_standup`), the recovery team types
## live messages over the Hub, then HUD/HubUI are restored and the unit is online.
##
## Visual language: derelict-bunker CRT, borderless phosphor-green letters with subtle
## glyph scanlines (UIArt.style_message_label), old-TV static/tearing + faint CRT overlay.
## Audio: optional ArtAudio boot ids (fail-soft; headless-safe). Skippable at any time with
## Space / Enter / Esc / left click.
##
## Public API:
##   signal intro_finished(entered_hub: bool)
##   signal phase_changed(phase: String)
##   play_intro(auto_host: bool = true, force: bool = false)
##   skip()
##   is_playing() -> bool
##   get_phase() -> String
##   can_auto_start() -> bool
##   fast_mode: bool, force_host_failure: bool (test/debug knobs)

signal intro_finished(entered_hub: bool)
signal phase_changed(phase: String)

const AUDIO_LIB_PATH := "res://scripts/art/audio_library.gd"

# --- Phase durations (normal speed; scaled by fast_mode) --------------------------------
const DUR_BLACK := 0.9
const BOOT_TYPE_CPS := 58.0
const BOOT_PROGRESS_SEC := 0.72
const DUR_VISION_FADE := 2.8
const DUR_STANDUP := 3.2
const BOOT_STAND_DELAY := 0.9   # stand-up starts this far into the vision fade so the rise is visible
const MSG_TYPE_CPS := 60.0
const DUR_MSG_GAP := 0.14
const DUR_BLOCKED := 1.9
const DUR_FINISH_FADE := 0.55
const DUR_SKIP_HOST_WAIT := 7.0
const HOST_READY_TIMEOUT := 7.0
const AUTOSTART_DELAY := 0.35
const FAST_SCALE := 0.06
const MESSAGE_CURSOR := "_"
const COMMAND_PREFIX := "SURFACE COMMAND:"

const COL_GREEN := Color(0.50, 0.96, 0.56, 1.0)
const COL_GREEN_BRIGHT := Color(0.68, 1.0, 0.72, 1.0)
const COL_GREEN_DIM := Color(0.44, 0.78, 0.50, 0.95)
const COL_AMBER := Color(0.86, 0.70, 0.36, 0.96)
const COL_SHADOW := Color(0.004, 0.012, 0.006, 0.94)

# --- Test / debug knobs ------------------------------------------------------------------
var fast_mode: bool = false          # shorten every timed phase (~0.06x) & type instantly
var force_host_failure: bool = false # simulate UPLINK BLOCKED without touching networking

# --- State -------------------------------------------------------------------------------
var _playing: bool = false
var _skip_requested: bool = false
var _phase: String = "idle"
var _auto_host: bool = true
var _entered_hub: bool = false
var _hud_hidden: bool = false
var _time: float = 0.0
var _built: bool = false

# --- Nodes -------------------------------------------------------------------------------
var _root: Control = null
var _black: ColorRect = null
var _no_signal: Label = null
var _boot_center: CenterContainer = null
var _boot_box: VBoxContainer = null
var _msg_shade: _GradientShade = null
var _msg_anchor: Control = null
var _msg_box: VBoxContainer = null
var _msg_header: Label = null
var _static_bands: _StaticBands = null
var _flash: ColorRect = null
var _blocked_label: Label = null
var _skip_hint: Label = null
var _osd_tag: Label = null
var _crt: ColorRect = null

# --- Boot log / cursor -------------------------------------------------------------------
var _boot_done_lines: Array[String] = []
var _boot_active_text: String = ""
var _cursor_label: Label = null
var _cursor_full: String = ""
var _cursor_n: int = 0
var _cursor_clock: float = 0.0   # local blink clock, reset at the start of every typed line
var _type_tick_spoken: int = 0   # typewriter tick cadence (ui_typing_tick, one per ~4 new chars)
var _type_tick_accum: int = 0
var _type_tick_serial: int = 0
var _static_target: float = 0.0

# --- Messages ----------------------------------------------------------------------------
var _messages_running: bool = false
var _messages_done: bool = false
var _run_id: int = 0
var _msg_done: Array[String] = []
var _msg_active_text: String = ""
var _msg_labels: Array[Label] = []
var _blocked_text: String = ""
var _last_blocked_text: String = ""
var _msg_alpha: float = 1.0

# --- Audio (optional ArtAudio ids, fail-soft) --------------------------------------------
var _audio_checked: bool = false
var _audio_script: Script = null
var _audio_played: Array[String] = []
var _loops: Dictionary = {}   # id -> {"player": AudioStreamPlayer, "base_db": float}


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_built()
	set_process(true)
	call_deferred("_auto_start_check")


func _exit_tree() -> void:
	# Never leave boot audio or hidden HUD behind if the autoload is torn down mid-intro.
	_stop_all_audio()
	if _hud_hidden:
		_hud_hidden = false
		_apply_hud_visibility(false)


func _process(delta: float) -> void:
	_time += delta
	_cursor_clock += delta
	if _cursor_label != null and is_instance_valid(_cursor_label):
		var blink: bool = UIArt.cursor_blink_on(_cursor_clock)
		_cursor_label.text = _cursor_full.substr(0, _cursor_n) + (MESSAGE_CURSOR if blink else "")
	if _static_bands != null:
		var cur: float = _static_bands.strength
		if _static_target > cur:
			_static_bands.strength = minf(_static_target, cur + delta * 5.0)
		else:
			_static_bands.strength = maxf(_static_target, cur - delta * 3.4)
	if _playing and _hud_hidden and _root != null and _root.visible:
		_apply_hud_visibility(true)
	# Idle: keep the layer inert and invisible.
	if not _playing and _root != null and _root.visible:
		_root.visible = false


# ===========================================================================
# Public API
# ===========================================================================

func is_playing() -> bool:
	return _playing


func get_phase() -> String:
	return _phase


## True only when the auto-start rules all pass: windowed, main menu is the current
## scene, no `--no-intro` user arg, and NetworkManager.has_seen_intro() is false.
func can_auto_start() -> bool:
	var tree: SceneTree = get_tree()
	var path: String = ""
	if tree != null and tree.current_scene != null:
		path = str(tree.current_scene.scene_file_path)
	return is_auto_start_allowed(
		DisplayServer.get_name(),
		OS.get_cmdline_user_args(),
		_seen_intro(),
		path,
		OS.get_cmdline_args().has("--no-intro")
	)


## Pure auto-start rule (unit-testable): never headless, never with `--no-intro`, never
## once seen, and only when the current scene is the main menu.
static func is_auto_start_allowed(display_name: String, user_args: PackedStringArray, seen: bool, scene_path: String, engine_no_intro: bool = false) -> bool:
	if display_name == "headless":
		return false
	if engine_no_intro or user_args.has("--no-intro"):
		return false
	if seen:
		return false
	if scene_path == "" or not scene_path.ends_with("main_menu.tscn"):
		return false
	return true


## Starts the intro cutscene. `force` ignores the has-seen-intro flag (Replay Intro).
## `auto_host` starts a local host lobby (GameConfig.DEFAULT_PORT) when not already in
## the Hub, so the vision returns straight into the Surface Command Hub.
func play_intro(auto_host: bool = true, force: bool = false) -> void:
	if _playing:
		return
	if not force and _seen_intro():
		return
	_ensure_built()
	_auto_host = auto_host
	_playing = true
	_run_id += 1
	_skip_requested = false
	_entered_hub = false
	_hud_hidden = false
	_time = 0.0
	_phase = "black"
	_reset_transient_state()
	_root.visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_enter_black_phase()
	phase_changed.emit(_phase)
	_run_intro()


## Skip request: handled at the next frame by the running cutscene coroutine, which
## restores any HUD/host state, marks the intro seen and emits intro_finished.
func skip() -> void:
	if not _playing:
		return
	_skip_requested = true


# --- Test / automation helpers -----------------------------------------------------------

func get_boot_log_text() -> String:
	var parts: Array[String] = []
	for s in _boot_done_lines:
		parts.append(s)
	if _boot_active_text != "":
		parts.append(_boot_active_text)
	return "\n".join(parts)


func get_messages_text() -> String:
	var parts: Array[String] = []
	for s in _msg_done:
		parts.append(s)
	if _msg_active_text != "":
		parts.append(_msg_active_text)
	return "\n".join(parts)


func get_blocked_text() -> String:
	return _blocked_text


## Last "UPLINK BLOCKED ..." message shown on host failure (kept for tests/reporting
## after the brief on-screen notice has faded).
func get_last_blocked_text() -> String:
	return _last_blocked_text


## "[####------]  40%" style progress line (10 blocks, 3-char percent).
func _progress_text(pct: float) -> String:
	var p: float = clampf(pct, 0.0, 1.0)
	var filled: int = clampi(int(round(p * 10.0)), 0, 10)
	return "[%s%s] %3d%%" % ["#".repeat(filled), "-".repeat(10 - filled), int(round(p * 100.0))]


func is_cursor_active() -> bool:
	return _cursor_label != null


## Local blink clock of the currently typed line (0 when a line starts) and the shared
## UIArt blink state for tests.
func get_cursor_clock() -> float:
	return _cursor_clock


func is_cursor_blink_on() -> bool:
	return UIArt.cursor_blink_on(_cursor_clock)


func get_played_sound_ids() -> Array[String]:
	var out: Array[String] = []
	for s in _audio_played:
		out.append(s)
	return out


func get_active_loop_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _loops.keys():
		out.append(str(k))
	return out


func get_audio_player_count() -> int:
	var n: int = 0
	for ch in get_children():
		if ch is AudioStreamPlayer:
			n += 1
	for k in _loops.keys():
		var entry: Dictionary = _loops[k] as Dictionary
		var p: Variant = entry.get("player")
		if p != null and is_instance_valid(p) and not (p as Node).is_queued_for_deletion():
			n += 1
	return n


func is_audio_library_available() -> bool:
	return _audio() != null


func get_timings() -> Dictionary:
	return {
		"black": DUR_BLACK * _scale(),
		"boot_cps": BOOT_TYPE_CPS,
		"progress": BOOT_PROGRESS_SEC * _scale(),
		"vision_fade": DUR_VISION_FADE * _scale(),
		"standup": DUR_STANDUP * _scale(),
		"message_cps": MSG_TYPE_CPS,
		"finish_fade": DUR_FINISH_FADE * _scale(),
	}


# ===========================================================================
# Auto-start (autoload mode)
# ===========================================================================

func _auto_start_check() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Wait briefly for the main scene to exist (autoloads _ready before the scene tree).
	var tries: int = 0
	while get_tree() != null and get_tree().current_scene == null and tries < 180:
		await get_tree().process_frame
		tries += 1
	if not can_auto_start():
		return
	# Short settle delay, then re-check (a `--no-intro` run or a direct scene launch skips).
	var waited: float = 0.0
	while waited < AUTOSTART_DELAY:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if not can_auto_start():
		return
	play_intro(true, false)


# ===========================================================================
# UI construction (borderless green CRT letters, no boxes)
# ===========================================================================

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS

	_root = Control.new()
	_root.name = "IntroRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 1) Pure black CRT screen (also the vision fade curtain).
	_black = ColorRect.new()
	_black.name = "IntroBlack"
	_black.color = Color(0.0, 0.0, 0.0, 1.0)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_black)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 2) "NO SIGNAL" flicker (black phase only).
	_no_signal = _make_label("NO SIGNAL", 18, COL_GREEN_DIM)
	_no_signal.name = "NoSignalLabel"
	_no_signal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_no_signal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_no_signal.visible = false
	_root.add_child(_no_signal)
	_no_signal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 3) Boot command log: centred column of plain green mono lines (no panel/box).
	_boot_center = CenterContainer.new()
	_boot_center.name = "BootCenter"
	_boot_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boot_center.visible = false
	_root.add_child(_boot_center)
	_boot_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boot_box = VBoxContainer.new()
	_boot_box.name = "BootLog"
	_boot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Fixed column width so single-line command rows never re-wrap or shift while typing.
	_boot_box.custom_minimum_size = Vector2(660.0, 0.0)
	_boot_box.add_theme_constant_override("separation", 6)
	_boot_center.add_child(_boot_box)

	# 4) Recovery-team messages over the Hub view: soft local gradient shade + plain letters.
	_msg_shade = _GradientShade.new()
	_msg_shade.name = "MessageShade"
	_msg_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg_shade.visible = false
	_root.add_child(_msg_shade)
	_msg_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_msg_anchor = Control.new()
	_msg_anchor.name = "MessageAnchor"
	_msg_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg_anchor.visible = false
	_root.add_child(_msg_anchor)
	_msg_anchor.anchor_left = 0.5
	_msg_anchor.anchor_top = 1.0
	_msg_anchor.anchor_right = 0.5
	_msg_anchor.anchor_bottom = 1.0
	_msg_anchor.offset_left = -470.0
	_msg_anchor.offset_right = 470.0
	_msg_anchor.offset_top = -360.0
	_msg_anchor.offset_bottom = -56.0
	_msg_anchor.grow_vertical = Control.GROW_DIRECTION_BEGIN

	_msg_box = VBoxContainer.new()
	_msg_box.name = "MessageFeed"
	_msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg_box.alignment = BoxContainer.ALIGNMENT_END
	_msg_box.add_theme_constant_override("separation", 7)
	_msg_anchor.add_child(_msg_box)
	_msg_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_msg_header = _make_label("SURFACE COMMAND // RECOVERY TEAM — LIVE LINK", 12, COL_AMBER)
	_msg_header.name = "IntroMessageHeader"
	_msg_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg_header.visible = false
	_msg_box.add_child(_msg_header)

	# 5) Old-TV static bands + brief bright flash (vision return).
	_static_bands = _StaticBands.new()
	_static_bands.name = "StaticBands"
	_static_bands.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_static_bands)
	_static_bands.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_flash = ColorRect.new()
	_flash.name = "VisionFlash"
	_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 6) Blocked / host-failure message line (borderless amber-green).
	_blocked_label = _make_label("", 16, COL_AMBER)
	_blocked_label.name = "BlockedLabel"
	_blocked_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_blocked_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_blocked_label.visible = false
	_root.add_child(_blocked_label)
	_blocked_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 7) Minimal OSD chrome (tiny dim green mono).
	_osd_tag = _make_label("SURFACE COMMAND // EMERGENCY RECOVERY UPLINK  ·  BUNKER 07", 10, Color(0.42, 0.74, 0.48, 0.62))
	_osd_tag.name = "IntroOsdTag"
	_root.add_child(_osd_tag)
	_osd_tag.anchor_left = 0.0
	_osd_tag.anchor_top = 0.0
	_osd_tag.anchor_right = 0.0
	_osd_tag.anchor_bottom = 0.0
	_osd_tag.offset_left = 28.0
	_osd_tag.offset_top = 20.0
	_osd_tag.offset_right = 720.0
	_osd_tag.offset_bottom = 42.0

	_skip_hint = _make_label("SPACE / ENTER / CLICK — SKIP", 10, Color(0.42, 0.74, 0.48, 0.55))
	_skip_hint.name = "SkipHint"
	_skip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_skip_hint)
	_skip_hint.anchor_left = 1.0
	_skip_hint.anchor_top = 1.0
	_skip_hint.anchor_right = 1.0
	_skip_hint.anchor_bottom = 1.0
	_skip_hint.offset_left = -360.0
	_skip_hint.offset_top = -42.0
	_skip_hint.offset_right = -26.0
	_skip_hint.offset_bottom = -20.0

	# 8) Restrained full-screen CRT overlay (same look as menus; purely atmospheric).
	_crt = UIArt.crt_overlay_rect(0.46, "IntroCrtOverlay", "menu")
	if _crt != null:
		_root.add_child(_crt)
		_crt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_crt.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _make_label(text: String, font_size: int, color: Color, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	UIArt.style_message_label(l, font_size, color, "mono", wrap)
	return l


# ===========================================================================
# Input (skip: Space / Enter / Esc / left click)
# ===========================================================================

func _input(event: InputEvent) -> void:
	if not _playing:
		return
	var do_skip: bool = false
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			var kc: int = ke.keycode
			if kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_ESCAPE:
				do_skip = true
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			do_skip = true
	if do_skip:
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		skip()


# ===========================================================================
# Cutscene flow
# ===========================================================================

func _run_intro() -> void:
	# --- 1) black ---
	if not await _wait(DUR_BLACK):
		await _handle_skip()
		return
	# --- 2) boot commands ---
	_enter_boot_phase()
	_set_phase("boot_commands")
	if not await _run_boot_commands():
		await _handle_skip()
		return
	# --- 3) vision return ---
	_set_phase("vision_return")
	_exit_boot_phase()
	var already_in_hub: bool = _is_hub_ready()
	var need_host: bool = _auto_host and not already_in_hub
	if need_host and force_host_failure:
		await _run_blocked_fallback()
		return
	if need_host:
		var host_ok: bool = _start_host()
		if not host_ok:
			await _run_blocked_fallback()
			return
		var ready: bool = await _wait_hub_ready(HOST_READY_TIMEOUT)
		if not ready:
			_restore_menu_if_possible()
			_set_phase("finishing")
			_stop_all_audio()
			_finalize(false)
			return
		# Hub loaded while the black curtain is still up.
		if _skip_requested:
			await _handle_skip()
			return
	var in_hub: bool = _is_hub_ready()
	# UX (borderless messages) can run over the menu or Hub; only Hub gets the stand-up.
	if in_hub:
		_apply_hud_visibility(true)
		_hud_hidden = true
		_clear_hud_messages()
	# Degauss + raised static bed at fade-in start.
	_play_one_shot("boot_crt_degauss", -8.0, 1.0)
	_prime_loops_for_vision()
	_exit_boot_phase()
	_enter_vision_visuals(in_hub)
	_set_phase("messages")
	# The servo stand-up (camera rises 0.30 -> 1.68 m) starts BOOT_STAND_DELAY seconds into
	# the fade, with its servo cue, so the rise is actually visible once the grid resolves.
	if in_hub:
		_start_standup_cue(_get_local_player())
	# Fire-and-forget coroutine (runs concurrently with the vision fade); completion is
	# tracked via _messages_done so the fade and the transcript overlap.
	_run_messages()
	# Fade the black curtain out over the live scene with tearing bursts + one soft flash.
	var fade_ok: bool = await _run_vision_fade()
	if not fade_ok:
		await _handle_skip()
		return
	# Wait for the recovery-team messages to finish typing (abortable via skip).
	while not _messages_done and not _skip_requested:
		await get_tree().process_frame
	if _skip_requested:
		await _handle_skip()
		return
	# --- 4) finish ---
	_set_phase("finishing")
	await _finish_flow(in_hub)


func _enter_black_phase() -> void:
	_black.color = Color(0.0, 0.0, 0.0, 1.0)
	_black.visible = true
	_no_signal.visible = true
	_boot_center.visible = false
	_msg_shade.visible = false
	_msg_anchor.visible = false
	_blocked_label.visible = false
	_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	_clear_boot_box()
	_static_target = 0.10
	_reset_messages_ui()
	# Old-computer power-on: relay click, PSU hum + static bed start; fan ramps on next.
	_play_one_shot("boot_relay_click", -8.0, 1.0)
	_start_loop("boot_psu_hum", -12.0)
	_start_loop("boot_static_bed", -16.0)


func _enter_boot_phase() -> void:
	_no_signal.visible = false
	_boot_center.visible = true
	_static_target = 0.10


func _exit_boot_phase() -> void:
	_boot_center.visible = false
	_cursor_label = null
	# The boot rows stay in the hidden box until the next play_intro() so the finished
	# transcript can still be inspected (get_boot_log_text / tests / replay).


func _run_boot_commands() -> bool:
	var rid: int = _run_id
	_boot_done_lines.clear()
	_boot_active_text = ""
	_clear_boot_box()
	_play_one_shot("boot_fan_spinup", -9.0, 1.0)
	var lines: Array = _boot_lines()
	for item_v in lines:
		if _skip_requested or rid != _run_id:
			return false
		var item: Dictionary = item_v as Dictionary
		if bool(item.get("progress", false)):
			if not await _run_boot_progress(float(item.get("dur", BOOT_PROGRESS_SEC)), rid):
				return false
			if not await _wait(float(item.get("pause", 0.12)), rid):
				return false
			continue
		var txt: String = str(item.get("text", ""))
		var col: Color = item.get("color", COL_GREEN) as Color
		var sfx_id: String = str(item.get("sfx", ""))
		if sfx_id != "":
			_play_one_shot(sfx_id, float(item.get("db", -10.0)), 1.0)
		var lbl: Label = _make_label("", 16, col, false)
		lbl.name = "BootLine"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lbl.custom_minimum_size = Vector2(660.0, 0.0)
		lbl.clip_text = false
		_boot_box.add_child(lbl)
		_boot_active_text = txt
		if not await _type_into(lbl, txt, BOOT_TYPE_CPS, rid):
			return false
		_boot_active_text = ""
		_boot_done_lines.append(txt)
		if not await _wait(float(item.get("pause", 0.12)), rid):
			return false
	return true


func _boot_lines() -> Array:
	var cs: String = _callsign().to_upper()
	return [
		{"text": "SURFACE COMMAND // EMERGENCY RECOVERY UPLINK", "color": COL_AMBER, "pause": 0.22, "sfx": "boot_relay_click", "db": -12.0},
		{"text": "> locating lost recon units ... BUNKER 07 — SEALED", "color": COL_GREEN_DIM, "pause": 0.16, "sfx": "boot_drive_seek", "db": -9.0},
		{"text": "> relay signal: DEGRADED (flood / moss damage)", "color": COL_GREEN_DIM, "pause": 0.16},
		{"text": "> waking unit %s ..." % cs, "color": COL_GREEN, "pause": 0.2},
		{"text": "> chassis bus ..... OK", "color": COL_GREEN_BRIGHT, "pause": 0.12, "sfx": "boot_post_beep", "db": -11.0},
		{"text": "> recorder pack .. OK", "color": COL_GREEN_BRIGHT, "pause": 0.12, "sfx": "boot_post_beep", "db": -11.0},
		{"text": "> chest lamp ..... OK", "color": COL_GREEN_BRIGHT, "pause": 0.12},
		{"text": "> optic feed ..... NO SIGNAL", "color": COL_AMBER, "pause": 0.16, "sfx": "boot_post_beep", "db": -11.0},
		{"text": "> restoring optical feed ...", "color": COL_GREEN, "pause": 0.12, "sfx": "boot_tape_rewind", "db": -9.0},
		{"progress": true, "dur": BOOT_PROGRESS_SEC, "pause": 0.16},
		{"text": "> optical link ..... ONLINE", "color": COL_GREEN_BRIGHT, "pause": 0.28},
	]


func _run_boot_progress(dur: float, rid: int = -1) -> bool:
	var lbl: Label = _make_label("", 16, COL_GREEN_BRIGHT, false)
	lbl.name = "BootLine"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.custom_minimum_size = Vector2(660.0, 0.0)
	lbl.clip_text = false
	_boot_box.add_child(lbl)
	_boot_active_text = _progress_text(0.0)
	var total: float = maxf(0.0, dur * _scale())
	var t: float = 0.0
	if fast_mode or total <= 0.001:
		lbl.text = _progress_text(1.0)
		_boot_active_text = ""
		_boot_done_lines.append(lbl.text)
		return not _skip_requested
	while t < total:
		if _skip_requested or (rid >= 0 and rid != _run_id):
			return false
		await get_tree().process_frame
		t += get_process_delta_time()
		var pct: float = clampf(t / total, 0.0, 1.0)
		lbl.text = _progress_text(pct)
		_boot_active_text = lbl.text
		await get_tree().process_frame
	lbl.text = _progress_text(1.0)
	_boot_active_text = ""
	_boot_done_lines.append(lbl.text)
	return true


func _run_blocked_fallback() -> void:
	# Host could not bind the uplink port: show a brief message, then fall back to the menu.
	_blocked_text = "UPLINK BLOCKED — PORT %d UNAVAILABLE" % _default_port()
	_last_blocked_text = _blocked_text
	_blocked_label.text = _blocked_text
	_blocked_label.visible = true
	_black.color = Color(0.0, 0.0, 0.0, 0.92)
	_static_target = 0.16
	await _wait(DUR_BLOCKED)
	_blocked_label.visible = false
	_blocked_text = ""
	_set_phase("finishing")
	_stop_all_audio()
	_finalize(false)


func _enter_vision_visuals(in_hub: bool) -> void:
	_boot_center.visible = false
	_no_signal.visible = false
	if in_hub:
		_msg_shade.visible = true
		_msg_anchor.visible = true
	else:
		# No engine Hub to reveal (auto_host off): still run the static/message moment
		# over the current screen so the cutscene completes coherently.
		_msg_shade.visible = true
		_msg_anchor.visible = true
	_black.visible = true
	_black.color = Color(0.0, 0.0, 0.0, 1.0)
	_static_target = 0.45


func _run_vision_fade() -> bool:
	var total: float = maxf(0.02, DUR_VISION_FADE * _scale())
	var t: float = 0.0
	_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	while t < total:
		if _skip_requested:
			return false
		await get_tree().process_frame
		t += get_process_delta_time()
		var k: float = clampf(t / total, 0.0, 1.0)
		# Curtain lifts in stages with tearing bursts: gentle start, clears before the end
		# so the servo rise (started BOOT_STAND_DELAY in) is visible through the reveal.
		var lift: float = smoothstep(0.0, 1.0, pow(k, 1.25))
		_black.color = Color(0.0, 0.0, 0.0, clampf(1.0 - lift, 0.0, 1.0))
		# Static bursts early and around the dissolve edge.
		var burst: float = 0.42 * exp(-pow((k - 0.16) / 0.10, 2.0)) + 0.55 * exp(-pow((k - 0.52) / 0.09, 2.0)) + 0.18 * (1.0 - k)
		_static_target = clampf(burst + 0.08, 0.06, 0.85)
		# One soft green-white flash near the dissolve edge (not harsh).
		var flash_a: float = 0.24 * exp(-pow((k - 0.56) / 0.055, 2.0))
		_flash.color = Color(0.82, 1.0, 0.86, flash_a)
		if k > 0.78:
			# Loops subside as vision resolves.
			_set_loop_db("boot_static_bed", lerpf(-16.0, -24.0, (k - 0.78) / 0.22))
	_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	_black.visible = false
	_static_target = 0.07
	return true


# --- Recovery-team messages --------------------------------------------------------------

func _wake_messages() -> Array[String]:
	var cs: String = _callsign()
	return [
		"%s, can you read us? We finally got a line through the static." % cs,
		"You were left behind when Bunker 07 sealed. We thought every unit down there was gone.",
		"We're bringing your optics back one by one. Stand up when the grid resolves.",
		"Record everything: voices, layouts, what is still moving. Even if your chassis fails, your recorder pack keeps transmitting.",
	]


func _reset_messages_ui() -> void:
	_msg_done.clear()
	_msg_active_text = ""
	_msg_labels.clear()
	_messages_running = false
	_messages_done = false
	_msg_alpha = 1.0
	_cursor_label = null
	if _msg_header != null:
		_msg_header.visible = false
		_msg_header.modulate.a = 1.0
	if _msg_box != null:
		for ch in _msg_box.get_children():
			if ch == _msg_header:
				continue
			_msg_box.remove_child(ch)
			ch.queue_free()


func _run_messages() -> void:
	var rid: int = _run_id
	await _run_messages_core(rid)
	if rid == _run_id:
		_messages_done = true
		_messages_running = false


func _run_messages_core(rid: int) -> void:
	_messages_running = true
	_msg_header.visible = true
	_msg_header.modulate.a = 1.0
	# Brief pause while the static clears, then the uplink chirp as the live link opens.
	if not await _wait(0.35, rid):
		return
	if rid != _run_id:
		return
	_play_one_shot("boot_uplink_chirp", -10.0, 1.0)
	var msgs: Array[String] = _wake_messages()
	for i in range(msgs.size()):
		if _skip_requested or rid != _run_id:
			return
		var txt: String = msgs[i]
		var lbl: Label = _make_label("", 15, COL_GREEN_BRIGHT if i == msgs.size() - 1 else COL_GREEN)
		lbl.name = "WakeMessage"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_msg_box.add_child(lbl)
		_msg_labels.append(lbl)
		_msg_active_text = txt
		if not await _type_into(lbl, txt, MSG_TYPE_CPS, rid):
			return
		_msg_active_text = ""
		_msg_done.append(txt)
		# Keep the transcript compact: fade older lines to a dimmer green when a 4th arrives.
		if _msg_done.size() >= 3:
			for j in range(_msg_labels.size() - 1):
				var old_lbl: Label = _msg_labels[j]
				if old_lbl != null and is_instance_valid(old_lbl):
					old_lbl.add_theme_color_override("font_color", COL_GREEN_DIM)
		if i < msgs.size() - 1:
			if not await _wait(DUR_MSG_GAP, rid):
				return
	if rid == _run_id:
		_messages_running = false


# ===========================================================================
# Finish / skip
# ===========================================================================

func _finish_flow(entered_hub: bool) -> void:
	# Fade messages + audio loops together over ~0.55 s (very short in fast mode / on skip).
	var dur: float = maxf(0.02, DUR_FINISH_FADE * _scale())
	var t: float = 0.0
	while t < dur:
		if _skip_requested:
			break
		await get_tree().process_frame
		t += get_process_delta_time()
		var a: float = clampf(1.0 - t / dur, 0.0, 1.0)
		_set_msg_alpha(a)
		_scale_loop_volume(a)
	_stop_all_audio()
	_finalize(entered_hub)


func _handle_skip() -> void:
	if not _playing:
		return
	# Skip: drop audio + overlay immediately, then make sure we end up in the Hub if hosted
	# (or requested to host), restoring menu/HUD state cleanly.
	_cursor_label = null
	_messages_running = false
	_stop_all_audio()
	_black.visible = false
	_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	_apply_hud_visibility(false)
	_hud_hidden = false
	_root.visible = false
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var entered: bool = false
	if _is_hub_ready():
		entered = true
	elif _auto_host and not force_host_failure:
		# The skip request has been consumed; wait for the uplink without aborting on it.
		_skip_requested = false
		if _start_host():
			var ok: bool = await _wait_hub_ready(DUR_SKIP_HOST_WAIT)
			entered = ok
			if not ok:
				_restore_menu_if_possible()
		else:
			entered = false
	_ensure_boot_ended(true)
	_stop_all_audio()
	_finalize(entered)


func _finalize(entered_hub: bool) -> void:
	_cursor_label = null
	_messages_running = false
	_boot_active_text = ""
	_msg_active_text = ""
	_skip_requested = false
	_run_id += 1
	_hud_hidden = false
	if _root != null:
		_root.visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _black != null:
		_black.visible = true
		_black.color = Color(0.0, 0.0, 0.0, 1.0)
	if _flash != null:
		_flash.color = Color(0.82, 1.0, 0.86, 0.0)
	if _static_bands != null:
		_static_bands.strength = 0.0
	_static_target = 0.0
	_apply_hud_visibility(false)
	_ensure_boot_ended(true)
	_mark_seen()
	_phase = "finished"
	_playing = false
	phase_changed.emit("finished")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if entered_hub:
		# Drop anything the hub queued while hidden (e.g. its own entry directive) so the
		# post-boot instruction appears exactly once, after the recovery-team transcript.
		_clear_hud_messages()
		_post_boot_notification()
	intro_finished.emit(entered_hub)


func _reset_transient_state() -> void:
	_boot_done_lines.clear()
	_boot_active_text = ""
	_msg_done.clear()
	_msg_active_text = ""
	_blocked_text = ""
	_last_blocked_text = ""
	_cursor_label = null
	_cursor_clock = 0.0
	_type_tick_spoken = 0
	_type_tick_accum = 0
	_audio_played.clear()
	_clear_boot_box()
	_reset_messages_ui()


func _clear_boot_box() -> void:
	if _boot_box == null:
		return
	for ch in _boot_box.get_children():
		_boot_box.remove_child(ch)
		ch.queue_free()


func _set_msg_alpha(a: float) -> void:
	_msg_alpha = clampf(a, 0.0, 1.0)
	if _msg_header != null:
		_msg_header.modulate.a = _msg_alpha
	for lbl in _msg_labels:
		if lbl != null and is_instance_valid(lbl):
			lbl.modulate.a = _msg_alpha
	if _msg_shade != null:
		_msg_shade.modulate.a = _msg_alpha


# ===========================================================================
# Text typing (one-by-one reveal + blinking cursor)
# ===========================================================================

func _type_into(label: Label, text: String, cps: float, rid: int = -1) -> bool:
	if label == null:
		return not _skip_requested
	_type_tick_spoken = 0
	_type_tick_accum = 0
	if fast_mode or text.length() == 0:
		label.text = text
		_cursor_label = null
		_cursor_clock = 0.0
		return not _skip_requested
	_cursor_label = label
	_cursor_full = text
	_cursor_n = 0
	_cursor_clock = 0.0
	label.text = MESSAGE_CURSOR
	var t: float = 0.0
	var n: int = text.length()
	while _cursor_n < n:
		if _skip_requested or (rid >= 0 and rid != _run_id):
			return false
		await get_tree().process_frame
		t += get_process_delta_time()
		_cursor_n = clampi(int(t * cps), 0, n)
		# Quiet typewriter tick for newly revealed characters (never on cursor blink alone).
		var newly: int = _cursor_n - _type_tick_spoken
		if newly > 0:
			_type_tick_spoken = _cursor_n
			_type_tick_accum += newly
			if _type_tick_accum >= 4:
				_type_tick_accum = 0
				_play_intro_type_tick()
	# Finished: drop the cursor and render the full line.
	_cursor_label = null
	label.text = text
	return not _skip_requested


## ui_typing_tick through the shared UI audio helper (deterministic pitch cycle). The player
## is a child of this cutscene layer, so _stop_all_audio() / skip frees it with the boot cues.
func _play_intro_type_tick() -> void:
	if not _playing or _skip_requested:
		return
	var pitches: Array[float] = [0.97, 1.0, 1.03, 0.99]
	var pitch: float = pitches[_type_tick_serial % pitches.size()]
	_type_tick_serial += 1
	UIArt.play_ui_typing_tick(self, pitch)


# ===========================================================================
# Timed waits (abortable by skip)
# ===========================================================================

func _scale() -> float:
	return FAST_SCALE if fast_mode else 1.0


func _wait(sec: float, rid: int = -1) -> bool:
	var total: float = maxf(0.0, sec * _scale())
	if total <= 0.0001:
		return not _skip_requested and (rid < 0 or rid == _run_id)
	var t: float = 0.0
	while t < total:
		if _skip_requested or (rid >= 0 and rid != _run_id):
			return false
		await get_tree().process_frame
		t += get_process_delta_time()
	return not _skip_requested and (rid < 0 or rid == _run_id)


func _wait_hub_ready(timeout: float) -> bool:
	var t: float = 0.0
	while t < timeout:
		if _is_hub_ready():
			return true
		if _skip_requested:
			# A skip during the host wait stops waiting; _handle_skip decides the fallback.
			return _is_hub_ready()
		await get_tree().process_frame
		t += get_process_delta_time()
	return _is_hub_ready()


# ===========================================================================
# Host / game hooks (all guarded - cutscene works without them)
# ===========================================================================

func _gs() -> Node:
	return get_node_or_null("/root/GameSession")


func _nm() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _seen_intro() -> bool:
	var nm: Node = _nm()
	if nm != null and nm.has_method("has_seen_intro"):
		var v: Variant = nm.call("has_seen_intro")
		return typeof(v) == TYPE_BOOL and bool(v)
	return false


func _mark_seen() -> void:
	var nm: Node = _nm()
	if nm != null and nm.has_method("mark_intro_seen"):
		nm.call("mark_intro_seen")


func _callsign() -> String:
	var nm: Node = _nm()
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
	return "R-07"


func _default_port() -> int:
	return int(GameConfig.DEFAULT_PORT)


func _is_hub_ready() -> bool:
	var gs: Node = _gs()
	if gs == null:
		return false
	if str(gs.get("phase")) != "hub":
		return false
	var csr: Variant = gs.get("current_scene_root")
	var lp: Variant = gs.get("local_player")
	return csr != null and is_instance_valid(csr) and lp != null and is_instance_valid(lp) and lp is Node


func _get_local_player() -> Node:
	var gs: Node = _gs()
	if gs == null:
		return null
	var lp: Variant = gs.get("local_player")
	if lp != null and is_instance_valid(lp) and lp is Node:
		return lp as Node
	return null


func _start_host() -> bool:
	var gs: Node = _gs()
	if gs == null or not gs.has_method("host_fresh_lobby"):
		return false
	var rv: Variant = gs.call("host_fresh_lobby", _default_port())
	return typeof(rv) == TYPE_BOOL and bool(rv)


func _restore_menu_if_possible() -> void:
	var gs: Node = _gs()
	if gs == null:
		return
	var nm: Node = _nm()
	if nm != null and nm.has_method("is_online") and bool(nm.call("is_online")):
		if gs.has_method("host_return_to_menu"):
			gs.call("host_return_to_menu")


func _standup_duration() -> float:
	if fast_mode:
		return 0.15
	return DUR_STANDUP


## Kicks off the delayed stand-up + servo cue, abortable by skip / a newer run.
func _start_standup_cue(lp: Node) -> void:
	var rid: int = _run_id
	await _run_standup_cue(lp, rid)


func _run_standup_cue(lp: Node, rid: int) -> void:
	if not await _wait(BOOT_STAND_DELAY, rid):
		return
	if lp == null or not is_instance_valid(lp) or not lp.has_method("begin_boot_standup"):
		# Older player without the boot hook: keep the servo cue, skip the camera rise.
		_play_one_shot("boot_servo_stand", -10.0, 1.0)
		return
	_play_one_shot("boot_servo_stand", -8.0, 1.0)
	lp.call("begin_boot_standup", _standup_duration())


func _ensure_boot_ended(force: bool) -> void:
	var lp: Node = _get_local_player()
	if lp == null:
		return
	var active: bool = false
	if lp.has_method("is_boot_sequence_active"):
		var av: Variant = lp.call("is_boot_sequence_active")
		active = typeof(av) == TYPE_BOOL and bool(av)
	if (force or active) and lp.has_method("end_boot_standup"):
		lp.call("end_boot_standup")


func _post_boot_notification() -> void:
	var gs: Node = _gs()
	if gs == null or not gs.has_method("post_notification"):
		return
	gs.call("post_notification", "SURFACE COMMAND: Recon unit %s online. Prepare at the terminals, then descend." % _callsign())


func _get_hud() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var list: Array[Node] = tree.get_nodes_in_group("hud")
	for n in list:
		if n != null and is_instance_valid(n):
			return n
	return null


func _clear_hud_messages() -> void:
	var h: Node = _get_hud()
	if h != null and h.has_method("clear_transient_messages"):
		h.call("clear_transient_messages")


func _apply_hud_visibility(hidden: bool) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for grp in ["hud", "hub_ui"]:
		for n in tree.get_nodes_in_group(grp):
			if n == null or not is_instance_valid(n):
				continue
			if n is CanvasLayer:
				(n as CanvasLayer).visible = not hidden
			elif n is CanvasItem:
				(n as CanvasItem).visible = not hidden


func _set_phase(p: String) -> void:
	if _phase == p:
		return
	_phase = p
	phase_changed.emit(p)


# ===========================================================================
# Boot audio (optional ArtAudio ids; fail-soft, headless-safe)
# ===========================================================================

func _audio() -> Script:
	if _audio_checked:
		return _audio_script
	_audio_checked = true
	if ResourceLoader.exists(AUDIO_LIB_PATH):
		var res: Resource = load(AUDIO_LIB_PATH)
		if res is Script:
			var sc: Script = res as Script
			if sc.has_method("stream") and sc.has_method("play_one_shot") and sc.has_method("has_sound"):
				_audio_script = sc
	return _audio_script


func _audio_has(id: String) -> bool:
	var a: Script = _audio()
	if a == null:
		return false
	var v: Variant = a.call("has_sound", id)
	return typeof(v) == TYPE_BOOL and bool(v)


func _play_one_shot(id: String, db: float = -10.0, pitch: float = 1.0) -> void:
	_audio_played.append(id)
	var a: Script = _audio()
	if a == null or not _audio_has(id):
		return
	a.call("play_one_shot", self, id, db, pitch)


func _start_loop(id: String, db: float = -12.0) -> void:
	if _loops.has(id):
		_set_loop_db(id, db)
		return
	_audio_played.append(id)
	var a: Script = _audio()
	if a == null or not _audio_has(id):
		return
	var sv: Variant = a.call("stream", id)
	if not (sv is AudioStream):
		return
	var stream_res: AudioStream = (sv as AudioStream).duplicate() as AudioStream
	if stream_res == null:
		stream_res = sv as AudioStream
	_enable_loop(stream_res)
	var p := AudioStreamPlayer.new()
	p.name = "BootLoop_" + id
	p.stream = stream_res
	p.volume_db = clampf(db, -60.0, 0.0)
	p.bus = &"Master"
	if fast_mode:
		p.volume_db = clampf(db - 6.0, -60.0, 0.0)
	add_child(p)
	p.play()
	_loops[id] = {"player": p, "base_db": db}


func _enable_loop(stream_res: AudioStream) -> void:
	if stream_res == null:
		return
	if stream_res is AudioStreamWAV:
		var wav: AudioStreamWAV = stream_res as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * float(maxi(1, wav.mix_rate))))
	elif stream_res is AudioStreamOggVorbis:
		(stream_res as AudioStreamOggVorbis).loop = true
	elif stream_res is AudioStreamMP3:
		(stream_res as AudioStreamMP3).loop = true


func _set_loop_db(id: String, db: float) -> void:
	if not _loops.has(id):
		return
	var entry: Dictionary = _loops[id] as Dictionary
	entry["base_db"] = db
	_loops[id] = entry
	var p: AudioStreamPlayer = entry.get("player") as AudioStreamPlayer
	if p != null and is_instance_valid(p):
		p.volume_db = clampf(db, -60.0, 0.0)


func _scale_loop_volume(a: float) -> void:
	var k: float = clampf(a, 0.0, 1.0)
	for id_v in _loops.keys():
		var entry: Dictionary = _loops[id_v] as Dictionary
		var p: AudioStreamPlayer = entry.get("player") as AudioStreamPlayer
		if p != null and is_instance_valid(p):
			var base_db: float = float(entry.get("base_db", -12.0))
			p.volume_db = clampf(base_db + linear_to_db(maxf(k, 0.0001)), -80.0, 0.0)


func _prime_loops_for_vision() -> void:
	# Static bed swells briefly when vision returns, hum/fan keep running underneath.
	if _loops.has("boot_static_bed"):
		_set_loop_db("boot_static_bed", -9.0)
	if _loops.has("boot_psu_hum"):
		_set_loop_db("boot_psu_hum", -14.0)


## Stops and frees every boot audio player immediately (skip, finish, host-fail, teardown).
func _stop_all_audio() -> void:
	for id_v in _loops.keys():
		var entry: Dictionary = _loops[id_v] as Dictionary
		var p: AudioStreamPlayer = entry.get("player") as AudioStreamPlayer
		if p != null and is_instance_valid(p):
			p.stop()
			p.queue_free()
	_loops.clear()
	# One-shot players created by ArtAudio.play_one_shot(self, ...) are children of this node.
	for ch in get_children():
		if ch is AudioStreamPlayer:
			var asp: AudioStreamPlayer = ch as AudioStreamPlayer
			asp.stop()
			asp.queue_free()


# ===========================================================================
# Lightweight drawing helpers (static bands + soft local gradient shade)
# ===========================================================================

class _StaticBands extends Control:
	## Old-TV static: sparse horizontal noise bands + a couple of bright tear lines.
	## Cheap _draw (no shader/screen texture); only redraws while strength > 0.
	var strength: float = 0.0
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if strength > 0.002:
			_t += delta
			queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if strength <= 0.002 or w < 8.0 or h < 8.0:
			return
		var s: float = clampf(strength, 0.0, 1.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7919 + int(_t * 24.0)
		var n: int = int(lerpf(8.0, 44.0, s))
		for i in range(n):
			var y: float = rng.randf_range(0.0, h)
			var bh: float = rng.randf_range(1.0, 5.0)
			var a: float = rng.randf_range(0.03, 0.20) * s
			draw_rect(Rect2(0.0, y, w, bh), Color(0.60, 0.92, 0.66, a))
		for j in range(3):
			var ty: float = rng.randf_range(0.0, h)
			draw_rect(Rect2(0.0, ty, w, 1.0), Color(0.82, 1.0, 0.86, 0.26 * s))
		# Subtle rolling dark band (vertical hold drift).
		var roll_y: float = fposmod(_t * 90.0, h + 80.0) - 40.0
		draw_rect(Rect2(0.0, roll_y, w, 26.0), Color(0.0, 0.0, 0.0, 0.10 * s))


class _GradientShade extends Control:
	## Soft localized dark gradient behind the recovery-team messages over the Hub view.
	## Not a box: alpha falls off to zero at the top and sides.
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 8.0 or h < 8.0:
			return
		var top: float = h * 0.52
		var clear := Color(0.0, 0.012, 0.004, 0.0)
		var mid := Color(0.0, 0.014, 0.005, 0.46)
		var deep := Color(0.0, 0.014, 0.005, 0.74)
		draw_polygon(
			PackedVector2Array([Vector2(0.0, top), Vector2(w, top), Vector2(w, h), Vector2(0.0, h)]),
			PackedColorArray([clear, clear, deep, deep])
		)
		var q: float = h * 0.74
		draw_polygon(
			PackedVector2Array([Vector2(0.0, q), Vector2(w, q), Vector2(w, h), Vector2(0.0, h)]),
			PackedColorArray([clear, clear, deep, deep])
		)
		# Soft horizontal feather: narrow dark column in the lower-centre third.
		var lx: float = w * 0.16
		var rx: float = w * 0.84
		draw_polygon(
			PackedVector2Array([Vector2(lx, top), Vector2(rx, top), Vector2(rx, h), Vector2(lx, h)]),
			PackedColorArray([clear, clear, mid, mid])
		)
