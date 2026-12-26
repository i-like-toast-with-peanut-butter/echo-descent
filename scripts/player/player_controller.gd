class_name PlayerController
extends CharacterBody3D
## Player character controller for Echo Descent (ROADMAP §5.10).
##
## The scene root is an empty CharacterBody3D; everything is built at runtime:
##   - local peer: collision capsule, Head, Camera3D, AudioListener3D, interact
##     RayCast3D, camera-mounted flashlight SpotLight3D and an InventoryComponent;
##   - remote peers: a procedural PlayerAvatar (no camera, no collision, no input).
##
## `setup(peer_id, info, is_local)` MUST be called by GameSession before add_child.
## `apply_restore_state(state)` supports being called before or after add_child.

signal prompt_changed(text: String)
signal stats_changed
signal hallucination_started(duration: float)
signal local_player_died

# ---- Movement / feel ------------------------------------------------------
const WALK_SPEED := 4.0
const SPRINT_SPEED := 6.4
const CROUCH_SPEED := 2.2
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.1
const CAPSULE_RADIUS := 0.35
const STAND_EYE_HEIGHT := 1.62
const CROUCH_EYE_HEIGHT := 0.95
const GRAVITY := 24.0
const GROUND_ACCEL := 38.0
const AIR_ACCEL := 12.0
const MOUSE_SENSITIVITY := 0.0022
const PITCH_LIMIT := 1.45
const BASE_FOV := 75.0

# ---- Stamina / battery / flashlight --------------------------------------
const STAMINA_DRAIN := 14.0
const STAMINA_REGEN := 12.0
const STAMINA_REGEN_DELAY := 1.0
const STAMINA_SPRINT_MIN := 1.0
const BATTERY_DRAIN_PER_SEC := 0.5
const BATTERY_RESTORE_PCT := 0.6
const FLASHLIGHT_BASE_RANGE := 14.0
const SPOT_ANGLE := 30.0
const LOW_BATTERY_FRACTION := 0.2

# ---- Interaction / items --------------------------------------------------
const INTERACT_RANGE := 2.8
const DROP_DISTANCE := 1.2
const DROP_HEIGHT := 0.5
const DROP_MIN_Y := 0.35
const STUN_REACH := 2.4
const STUN_CONE_DOT := 0.25
const STUN_COOLDOWN := 1.0
const MOTION_SENSOR_TIME := 25.0
const SPRINT_FOOTSTEP_INTERVAL := 0.42
const SPRINT_FOOTSTEP_LOUDNESS := 0.6
const MAX_HALLUCINATION_TIME := 30.0

# ---- Network --------------------------------------------------------------
const STATE_SEND_INTERVAL := 1.0 / 15.0
const REPORT_INTERVAL := 1.0
const REMOTE_INTERP_SPEED := 14.0
const REMOTE_SNAP_DISTANCE := 10.0
const FLAG_CROUCH := 1
const FLAG_SPRINT := 2
const FLAG_FLASHLIGHT := 4
const FLAG_ALIVE := 8
const FLAG_RADIO := 16
const FLAG_SPEAKING := 32
# Scene-ready handshake (M3): a client's local player announces itself to the host's proxy for
# the same peer; the host only starts streaming remote-state RPCs to peers that are ready and
# still connected, which removes "Node not found" noise while a client is loading a scene.
const READY_PING_INTERVAL := 0.4
const READY_PING_MAX_ATTEMPTS := 40

const DEFAULT_SUIT_COLOR := Color(0.24, 0.46, 0.64, 1.0)
const DEFAULT_KIT := [
	{"id": "flashlight", "count": 1},
	{"id": "walkie_talkie", "count": 1},
	null,
	null,
]

# ---- Public properties (HUD-facing) --------------------------------------
var peer_id: int = 1
var player_uuid: String = ""
var callsign: String = "Operator"
var is_local_player: bool = false
var alive: bool = true
var health: float = 100.0
var max_health: float = 100.0
var stamina: float = 100.0
var max_stamina: float = 100.0
var flashlight_on: bool = false
var flashlight_battery: float = 100.0
var max_battery: float = 100.0
var inventory: InventoryComponent = null
var selected_slot: int = 0
var radio_active: bool = false
var victim: Node = null

var current_prompt: String = ""
var motion_sensor_time: float = 0.0
var hallucination_time: float = 0.0
var crouched: bool = false
var sprinting: bool = false
var suit_color: Color = DEFAULT_SUIT_COLOR
var visor_style: String = "standard"

# ---- Runtime nodes --------------------------------------------------------
var head: Node3D = null
var camera: Camera3D = null
var audio_listener: AudioListener3D = null
var interact_ray: RayCast3D = null
var flashlight: SpotLight3D = null
var avatar: PlayerAvatar = null

var _shape_node: CollisionShape3D = null
var _capsule: CapsuleShape3D = null

# ---- Internal state -------------------------------------------------------
var _setup_called: bool = false
var _info: Dictionary = {}
var _built: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _pending_restore: Dictionary = {}
var _restored: bool = false

var _stamina_regen_delay: float = 0.0
var _sprint_exhausted: bool = false
var _step_timer: float = 0.0
var _stun_cooldown: float = 0.0
var _report_timer: float = 0.0
var _stats_poll_timer: float = 0.0
var _state_send_timer: float = 0.0
var _capture_frame: int = -1
var _interact_target: Node = null
var _low_battery_warned: bool = false
var _camera_fx_active: bool = false
var _halluc_sway_t: float = 0.0

# Remote proxy state
var _net_pos: Vector3 = Vector3.ZERO
var _net_yaw: float = 0.0
var _net_pitch: float = 0.0
var _net_flags: int = FLAG_ALIVE
var _net_health_ratio: float = 1.0
var _net_battery_ratio: float = 1.0
var _has_remote_state: bool = false
var _avatar_rot_y: float = 0.0
var _avatar_pitch: float = 0.0

# Scene-ready handshake state
var _peer_scene_ready: bool = false      # host proxy: this peer's local player node is live
var _client_ready_acked: bool = false    # client local: host proxy acknowledged our ping
var _ready_ping_timer: float = 0.0
var _ready_ping_attempts: int = 0


# ===========================================================================
# Setup / lifecycle
# ===========================================================================

## Called by GameSession BEFORE add_child. `info` = {peer_id, uuid, name, suit_color, visor, alive}.
func setup(p_peer_id: int, info: Dictionary, p_is_local: bool) -> void:
	_setup_called = true
	peer_id = p_peer_id
	is_local_player = p_is_local
	_info = info.duplicate(true) if info != null else {}
	player_uuid = str(_info.get("uuid", ""))
	var nm := str(_info.get("name", "")).strip_edges()
	if nm == "":
		nm = "Operator %d" % peer_id
	callsign = nm
	suit_color = _to_color(_info.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
	visor_style = str(_info.get("visor", "standard"))
	if not is_local_player:
		alive = bool(_info.get("alive", true))
	if _built and avatar != null and is_instance_valid(avatar):
		avatar.configure({"name": callsign, "suit_color": suit_color, "visor": visor_style})


func _ready() -> void:
	if not _setup_called:
		# Running scenes/player.tscn directly (editor/F6): behave as the local player.
		_setup_called = true
		is_local_player = true
		peer_id = 1
		if has_node("/root/NetworkManager") and NetworkManager.has_method("get_local_info"):
			var li = NetworkManager.get_local_info()
			if li is Dictionary:
				_info = (li as Dictionary).duplicate(true)
		if _info.has("peer_id"):
			peer_id = int(_info.get("peer_id", 1))
		player_uuid = str(_info.get("uuid", ""))
		var nm := str(_info.get("name", "")).strip_edges()
		callsign = nm if nm != "" else "Operator"
		suit_color = _to_color(_info.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
		visor_style = str(_info.get("visor", "standard"))
	_build_runtime()
	_built = true
	if is_local_player:
		_initialize_local()
	else:
		_initialize_remote()


func _exit_tree() -> void:
	if is_local_player and has_node("/root/VoiceService") and VoiceService.has_method("request_radio_transmit"):
		VoiceService.request_radio_transmit(false)


func _build_runtime() -> void:
	add_to_group("players")
	set_multiplayer_authority(1)
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.25
	up_direction = Vector3.UP

	# Collision capsule (height 1.8 standing, 1.1 crouched, radius 0.35).
	_capsule = CapsuleShape3D.new()
	_capsule.radius = CAPSULE_RADIUS
	_capsule.height = STAND_HEIGHT
	_shape_node = CollisionShape3D.new()
	_shape_node.name = "Collision"
	_shape_node.shape = _capsule
	_shape_node.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)
	add_child(_shape_node)

	# Head pivot (camera for local, look rotation for remote avatar).
	head = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, STAND_EYE_HEIGHT, 0.0)
	add_child(head)

	if is_local_player:
		collision_layer = GameConfig.COLLISION_PLAYER
		collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
		add_to_group("local_player")
		_build_local_nodes()
	else:
		collision_layer = 0
		collision_mask = 0
		_shape_node.disabled = true
		_build_remote_avatar()


func _build_local_nodes() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = BASE_FOV
	camera.near = 0.05
	camera.far = 160.0
	camera.current = true
	head.add_child(camera)

	audio_listener = AudioListener3D.new()
	audio_listener.name = "Listener"
	camera.add_child(audio_listener)
	audio_listener.make_current()

	interact_ray = RayCast3D.new()
	interact_ray.name = "InteractRay"
	interact_ray.target_position = Vector3(0.0, 0.0, -INTERACT_RANGE)
	interact_ray.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT
	interact_ray.collide_with_areas = true
	interact_ray.collide_with_bodies = true
	interact_ray.enabled = true
	camera.add_child(interact_ray)
	interact_ray.add_exception(self)

	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.position = Vector3(0.18, -0.12, -0.06)
	flashlight.spot_range = FLASHLIGHT_BASE_RANGE
	flashlight.spot_angle = SPOT_ANGLE
	flashlight.spot_angle_attenuation = 0.65
	flashlight.spot_attenuation = 0.9
	flashlight.light_energy = 3.2
	flashlight.light_color = Color(1.0, 0.95, 0.82, 1.0)
	flashlight.shadow_enabled = false
	flashlight.visible = false
	camera.add_child(flashlight)

	inventory = InventoryComponent.new()
	inventory.name = "Inventory"
	add_child(inventory)
	inventory.changed.connect(_on_inventory_changed)
	inventory.slot_changed.connect(_on_inventory_slot_changed)


func _build_remote_avatar() -> void:
	avatar = PlayerAvatar.new()
	avatar.name = "Avatar"
	avatar.configure({"name": callsign, "suit_color": suit_color, "visor": visor_style, "alive": alive})
	add_child(avatar)
	avatar.set_first_person(false)
	avatar.set_alive(alive)


func _initialize_local() -> void:
	_yaw = rotation.y
	_pitch = 0.0
	max_health = get_max_health()
	max_stamina = get_max_stamina()
	max_battery = get_max_battery()
	health = max_health
	stamina = max_stamina
	flashlight_battery = max_battery
	alive = true
	flashlight_on = false
	radio_active = false
	_apply_light_range()
	_apply_local_light()

	# Default kit (flashlight + walkie_talkie) unless a restore state supplies one.
	if not _pending_restore.is_empty():
		var st: Dictionary = _pending_restore
		_pending_restore = {}
		_restored = false
		apply_restore_state(st)
	elif not _restored:
		inventory.from_array(_default_kit())
		_restored = true

	# Refresh maxima when upgrades / meta progression change.
	if has_node("/root/GameSession") and GameSession.has_signal("run_upgrades_changed"):
		if not GameSession.run_upgrades_changed.is_connected(_on_upgrades_changed):
			GameSession.run_upgrades_changed.connect(_on_upgrades_changed)
	if has_node("/root/NetworkManager") and NetworkManager.has_signal("profile_updated"):
		if not NetworkManager.profile_updated.is_connected(_on_profile_updated):
			NetworkManager.profile_updated.connect(_on_profile_updated)

	if not _is_ui_blocked():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	_report_now()
	stats_changed.emit()
	# Online client: tell the host's proxy for this peer that our scene node is live.
	if _net_online() and not _is_host():
		_send_scene_ready_ping()


func _initialize_remote() -> void:
	set_process(false)
	if avatar != null and is_instance_valid(avatar):
		avatar.set_first_person(false)
		avatar.set_alive(alive)
		avatar.set_flashlight(false, get_light_range())
		avatar.set_radio_indicator(false)
		avatar.set_crouched(false)


# ===========================================================================
# Restore state
# ===========================================================================

## Restores saved run state. Local player: inventory / health (>= 50) / battery.
## Supported before or after add_child. Host proxies ignore the inventory.
func apply_restore_state(state: Dictionary) -> void:
	if state == null or state.is_empty():
		return
	if not is_local_player:
		return
	if not _built or inventory == null:
		_pending_restore = state.duplicate(true)
		_restored = true
		return
	max_health = get_max_health()
	max_stamina = get_max_stamina()
	max_battery = get_max_battery()
	var raw_inv = state.get("inventory", null)
	if raw_inv is Array:
		inventory.from_array(raw_inv as Array)
	elif inventory.count_item("flashlight") == 0 and inventory.count_item("walkie_talkie") == 0:
		inventory.from_array(_default_kit())
	var raw_health: float = float(state.get("health", max_health))
	health = clampf(raw_health, 50.0, max_health)
	var raw_battery: float = float(state.get("battery", max_battery))
	flashlight_battery = clampf(raw_battery, 0.0, max_battery)
	stamina = max_stamina
	alive = true
	crouched = false
	sprinting = false
	_sprint_exhausted = false
	_stamina_regen_delay = 0.0
	flashlight_on = false
	radio_active = false
	motion_sensor_time = 0.0
	hallucination_time = 0.0
	_low_battery_warned = false
	_restored = true
	# If the previously selected hotbar slot is empty after restoring, focus the first carried item.
	if inventory.get_slot(selected_slot).is_empty():
		for i in InventoryComponent.SLOT_COUNT:
			if not inventory.get_slot(i).is_empty():
				selected_slot = i
				break
	_apply_crouch_geometry()
	_apply_light_range()
	_apply_local_light()
	if _net_online():
		if has_node("/root/GameSession") and GameSession.has_method("report_local_alive"):
			GameSession.report_local_alive(true)
	_report_now()
	stats_changed.emit()


# ===========================================================================
# Stats (meta + run upgrade aware)
# ===========================================================================

func get_max_health() -> float:
	var add := 0.0
	var meta: Dictionary = _meta_bonuses()
	add += float(meta.get("max_health_add", 0.0))
	var run: Dictionary = _run_bonuses()
	add += float(run.get("max_health_add", 0.0))
	return 100.0 + add


func get_max_stamina() -> float:
	var add := 0.0
	var meta: Dictionary = _meta_bonuses()
	add += float(meta.get("stamina_add", 0.0))
	var run: Dictionary = _run_bonuses()
	add += float(run.get("max_stamina_add", 0.0))
	return 100.0 + add


func get_max_battery() -> float:
	var mult := 1.0
	var meta: Dictionary = _meta_bonuses()
	mult *= float(meta.get("battery_mult", 1.0))
	var run: Dictionary = _run_bonuses()
	mult *= float(run.get("battery_mult", 1.0))
	return 100.0 * maxf(0.1, mult)


func get_light_range() -> float:
	var mult := 1.0
	var run: Dictionary = _run_bonuses()
	mult = float(run.get("flashlight_range_mult", 1.0))
	return FLASHLIGHT_BASE_RANGE * maxf(0.1, mult)


func _stamina_regen_mult() -> float:
	var run: Dictionary = _run_bonuses()
	return float(run.get("stamina_regen_mult", 1.0))


func _meta_bonuses() -> Dictionary:
	if is_inside_tree() and has_node("/root/NetworkManager") and NetworkManager.has_method("get_meta_bonuses"):
		var mb = NetworkManager.get_meta_bonuses()
		if mb is Dictionary:
			return mb as Dictionary
	return {}


func _run_bonuses() -> Dictionary:
	if is_inside_tree() and has_node("/root/GameSession") and GameSession.has_method("get_upgrade_bonuses"):
		var rb = GameSession.get_upgrade_bonuses()
		if rb is Dictionary:
			return rb as Dictionary
	return {}


func _on_upgrades_changed(_upgrades: Dictionary) -> void:
	_refresh_max_stats()


func _on_profile_updated(_profile: Dictionary) -> void:
	_refresh_max_stats()


## Recomputes maxima; preserves current ratios (so +max health at full HP heals the gain).
func _refresh_max_stats() -> void:
	if not is_local_player:
		return
	var new_hp: float = get_max_health()
	var new_st: float = get_max_stamina()
	var new_bat: float = get_max_battery()
	var changed := false
	if not is_equal_approx(new_hp, max_health):
		if max_health > 0.0:
			health = clampf(health / max_health * new_hp, 0.0, new_hp)
		max_health = new_hp
		changed = true
	if not is_equal_approx(new_st, max_stamina):
		if max_stamina > 0.0:
			stamina = clampf(stamina / max_stamina * new_st, 0.0, new_st)
		max_stamina = new_st
		changed = true
	if not is_equal_approx(new_bat, max_battery):
		if max_battery > 0.0:
			flashlight_battery = clampf(flashlight_battery / max_battery * new_bat, 0.0, new_bat)
		max_battery = new_bat
		changed = true
	if changed:
		_apply_light_range()
		_apply_local_light()
		stats_changed.emit()
		_report_now()


# ===========================================================================
# Frame updates
# ===========================================================================

func _process(delta: float) -> void:
	if not _built or not is_local_player:
		return
	_update_head_and_camera(delta)
	_update_hallucination(delta)
	_stats_poll_timer += delta
	if _stats_poll_timer >= 0.3:
		_stats_poll_timer = 0.0
		_refresh_max_stats()
	_update_radio()
	_update_scene_ready_ping(delta)
	if alive and not _is_ui_blocked():
		_handle_action_input()


func _physics_process(delta: float) -> void:
	if not _built:
		return
	if is_local_player:
		_stun_cooldown = maxf(0.0, _stun_cooldown - delta)
		motion_sensor_time = maxf(0.0, motion_sensor_time - delta)
		if alive:
			_update_stamina(delta)
			_update_movement(delta)
			_update_flashlight_battery(delta)
			_update_footsteps(delta)
			_update_interact_ray()
		else:
			velocity = Vector3.ZERO
			_interact_target = null
			_set_prompt("")
		_report_timer += delta
		if _report_timer >= REPORT_INTERVAL:
			_report_timer = 0.0
			_report_now()
		if _net_online():
			_state_send_timer += delta
			if _state_send_timer >= STATE_SEND_INTERVAL:
				_state_send_timer = 0.0
				_send_local_state()
	else:
		_update_remote_proxy(delta)


func _handle_action_input() -> void:
	# Hotbar 1-4
	var slot_actions: Array[String] = ["slot_1", "slot_2", "slot_3", "slot_4"]
	for i in slot_actions.size():
		if InputMap.has_action(slot_actions[i]) and Input.is_action_just_pressed(slot_actions[i]):
			if selected_slot != i:
				selected_slot = i
				stats_changed.emit()
	# Flashlight toggle (F)
	if Input.is_action_just_pressed("flashlight"):
		_toggle_flashlight()
	# Use selected item (Left Click / use_item). Skip the click that only captured the mouse.
	if Input.is_action_just_pressed("use_item"):
		if _capture_frame != Engine.get_process_frames():
			use_selected_item()
	# Interact (E)
	if Input.is_action_just_pressed("interact"):
		_try_interact()
	# Drop (G)
	if Input.is_action_just_pressed("drop_item"):
		request_drop_selected()


func _unhandled_input(event: InputEvent) -> void:
	if not _built or not is_local_player:
		return
	if event is InputEventMouseMotion:
		if not alive or _is_ui_blocked():
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		var mm: InputEventMouseMotion = event
		apply_look_delta(mm.relative)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if not alive or _is_ui_blocked():
				return
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_capture_frame = Engine.get_process_frames()
				get_viewport().set_input_as_handled()


## Applies a mouse-look delta (pixels). Public so tests/tools can drive look without OS mouse capture.
func apply_look_delta(relative: Vector2) -> void:
	if not is_local_player:
		return
	_yaw = wrapf(_yaw - relative.x * MOUSE_SENSITIVITY, -PI, PI)
	_pitch = clampf(_pitch - relative.y * MOUSE_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
	rotation.y = _yaw
	if head != null and is_instance_valid(head):
		head.rotation.x = _pitch


func _update_head_and_camera(delta: float) -> void:
	if head == null or not is_instance_valid(head):
		return
	var target_eye: float = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
	head.position.y = lerpf(head.position.y, target_eye, clampf(delta * 14.0, 0.0, 1.0))
	head.rotation.x = _pitch


# ===========================================================================
# Movement / stamina / crouch
# ===========================================================================

func _update_stamina(delta: float) -> void:
	if sprinting:
		return
	if _stamina_regen_delay > 0.0:
		_stamina_regen_delay = maxf(0.0, _stamina_regen_delay - delta)
		return
	if stamina < max_stamina:
		var regen: float = STAMINA_REGEN * maxf(0.1, _stamina_regen_mult())
		stamina = minf(max_stamina, stamina + regen * delta)


func _update_movement(delta: float) -> void:
	var blocked: bool = _is_ui_blocked()
	var ix := 0.0
	var iy := 0.0
	if not blocked:
		ix = Input.get_axis("move_left", "move_right")
		iy = Input.get_axis("move_forward", "move_back")
		var want_crouch: bool = Input.is_action_pressed("crouch")
		if want_crouch and not crouched:
			_set_crouched(true)
		elif not want_crouch and crouched and _can_stand():
			_set_crouched(false)
	var input_vec := Vector2(ix, iy)
	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()
	var moving: bool = input_vec.length() > 0.05

	var sprint_held: bool = Input.is_action_pressed("sprint")
	if _sprint_exhausted:
		# Fully drained: wait for a 20% stamina buffer (or releasing Sprint) before sprinting again.
		if stamina >= max_stamina * 0.2 or not sprint_held:
			_sprint_exhausted = false
	var want_sprint: bool = (not blocked) and sprint_held and moving and (not crouched) and stamina > STAMINA_SPRINT_MIN and not _sprint_exhausted
	if want_sprint:
		stamina = maxf(0.0, stamina - STAMINA_DRAIN * delta)
		_stamina_regen_delay = STAMINA_REGEN_DELAY
		if stamina <= 0.0:
			_sprint_exhausted = true
	var now_sprinting: bool = want_sprint and stamina > 0.0 and not _sprint_exhausted
	if now_sprinting != sprinting:
		sprinting = now_sprinting
		stats_changed.emit()
	else:
		sprinting = now_sprinting

	var speed: float = WALK_SPEED
	if sprinting:
		speed = SPRINT_SPEED
	elif crouched:
		speed = CROUCH_SPEED
	var yaw_basis := Basis(Vector3.UP, _yaw)
	var move_dir: Vector3 = yaw_basis.x * input_vec.x + yaw_basis.z * input_vec.y
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	var target_h: Vector3 = move_dir * speed
	var accel: float = GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = move_toward(velocity.x, target_h.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_h.z, accel * delta)
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()


func _update_footsteps(delta: float) -> void:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if sprinting and is_on_floor() and horiz_speed > 0.8:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = SPRINT_FOOTSTEP_INTERVAL
			if has_node("/root/VoiceService") and VoiceService.has_method("report_noise"):
				VoiceService.report_noise(SPRINT_FOOTSTEP_LOUDNESS, global_position, "footstep")
	else:
		_step_timer = 0.0


func is_crouched() -> bool:
	return crouched


func _set_crouched(value: bool) -> void:
	if crouched == value:
		return
	crouched = value
	if is_local_player:
		_apply_crouch_geometry()
	elif avatar != null and is_instance_valid(avatar):
		avatar.set_crouched(crouched)
	stats_changed.emit()


func _apply_crouch_geometry() -> void:
	if _capsule != null:
		_capsule.height = CROUCH_HEIGHT if crouched else STAND_HEIGHT
	if _shape_node != null:
		_shape_node.position.y = _capsule.height * 0.5 if _capsule != null else (CROUCH_HEIGHT if crouched else STAND_HEIGHT) * 0.5
	if head != null and is_instance_valid(head):
		head.position.y = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT


## True when there is room to stand up (no world/door geometry above the crouched capsule).
func _can_stand() -> bool:
	if not is_inside_tree():
		return true
	var world: World3D = get_world_3d()
	if world == null:
		return true
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return true
	var test := CapsuleShape3D.new()
	test.radius = CAPSULE_RADIUS - 0.02
	test.height = STAND_HEIGHT - 0.06
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = test
	params.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, STAND_HEIGHT * 0.5 + 0.03, 0.0))
	params.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]
	var hits: Array[Dictionary] = space.intersect_shape(params, 1)
	return hits.is_empty()


# ===========================================================================
# Flashlight / battery
# ===========================================================================

func _toggle_flashlight() -> void:
	if not is_local_player or not alive:
		return
	if not flashlight_on:
		if flashlight_battery <= 0.0:
			_notify("Flashlight battery is dead. Use a battery pack.")
			return
		flashlight_on = true
	else:
		flashlight_on = false
	_apply_local_light()
	stats_changed.emit()


func _apply_local_light() -> void:
	if flashlight == null or not is_instance_valid(flashlight):
		return
	flashlight.spot_range = get_light_range()
	flashlight.visible = flashlight_on and alive and flashlight_battery > 0.0


func _apply_light_range() -> void:
	if flashlight != null and is_instance_valid(flashlight):
		flashlight.spot_range = get_light_range()


## True only when switched on, alive and battery remains. Also reflects the synced
## state on remote proxies (host AI checks clients' flashlights through proxies).
func is_flashlight_active() -> bool:
	return flashlight_on and flashlight_battery > 0.0 and alive


func _update_flashlight_battery(delta: float) -> void:
	if not is_local_player:
		return
	if not flashlight_on:
		return
	if flashlight_battery <= 0.0:
		flashlight_on = false
		_apply_local_light()
		stats_changed.emit()
		_report_now()
		return
	flashlight_battery = maxf(0.0, flashlight_battery - BATTERY_DRAIN_PER_SEC * delta)
	var ratio: float = flashlight_battery / maxf(1.0, max_battery)
	if ratio <= LOW_BATTERY_FRACTION and not _low_battery_warned:
		_low_battery_warned = true
		_notify("Flashlight battery low.")
		_report_now()
	elif ratio > LOW_BATTERY_FRACTION + 0.1:
		_low_battery_warned = false
	if flashlight_battery <= 0.0:
		flashlight_battery = 0.0
		flashlight_on = false
		_apply_local_light()
		stats_changed.emit()
		_report_now()
		_notify("Flashlight battery depleted.")


# ===========================================================================
# Hotbar / item use
# ===========================================================================

func _on_inventory_changed() -> void:
	stats_changed.emit()
	_report_now()


func _on_inventory_slot_changed(_index: int, _item: Dictionary) -> void:
	stats_changed.emit()


## Uses the currently selected hotbar slot (Left Click / use_item).
func use_selected_item() -> void:
	if not is_local_player or not alive or _is_ui_blocked():
		return
	if inventory == null:
		return
	var entry: Dictionary = inventory.get_slot(selected_slot)
	if entry.is_empty():
		return
	var item_id := str(entry.get("id", ""))
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	var kind := str(meta.get("use_kind", ""))
	match kind:
		"toggle_flashlight":
			_toggle_flashlight()
		"battery":
			_use_battery_pack()
		"stun":
			if _stun_cooldown > 0.0:
				return
			request_stun_attack()
		"motion_sensor":
			_use_motion_sensor()
		"none_walkie":
			_notify("Hold V to transmit on the radio.")
		"none_power_cell":
			_notify("Power Cells are inserted at the Airlock Elevator.")
		"none_keycard":
			_notify("Keycards open Supply Caches.")
		_:
			return


func _use_battery_pack() -> void:
	if flashlight_battery >= max_battery - 0.5:
		_notify("Flashlight battery is already full.")
		return
	if inventory == null:
		return
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, 1)
	if removed.is_empty():
		return
	flashlight_battery = minf(max_battery, flashlight_battery + max_battery * BATTERY_RESTORE_PCT)
	if flashlight_battery / maxf(1.0, max_battery) > LOW_BATTERY_FRACTION + 0.1:
		_low_battery_warned = false
	_apply_local_light()
	_notify("Battery pack used: flashlight battery +60%.")
	stats_changed.emit()
	_report_now()


func _use_motion_sensor() -> void:
	if inventory == null:
		return
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, 1)
	if removed.is_empty():
		return
	motion_sensor_time = MOTION_SENSOR_TIME
	_notify("Motion sensor active: tracking enemy movement for 25s.")
	stats_changed.emit()


## Local use of the stun baton: stuns the nearest enemy in a 2.4 m forward cone
## (dot > 0.25) for 5 s. 1.0 s cooldown between swings.
func request_stun_attack() -> void:
	if not is_local_player or not alive:
		return
	if _stun_cooldown > 0.0:
		return
	_stun_cooldown = STUN_COOLDOWN
	var look_dir: Vector3 = get_look_direction()
	var fwd := Vector3(look_dir.x, 0.0, look_dir.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var best: Node3D = null
	var best_dist := INF
	if is_inside_tree():
		var candidates: Array[Node] = get_tree().get_nodes_in_group("enemies")
		for node in candidates:
			if node == null or not is_instance_valid(node) or not (node is Node3D):
				continue
			var enemy: Node3D = node as Node3D
			var to: Vector3 = enemy.global_position - global_position
			var dist: float = to.length()
			if dist > STUN_REACH:
				continue
			var flat := Vector3(to.x, 0.0, to.z)
			var flat_len: float = flat.length()
			var dot := 1.0
			if flat_len > 0.001:
				dot = fwd.dot(flat / flat_len)
			if dot <= STUN_CONE_DOT:
				continue
			if dist < best_dist:
				best_dist = dist
				best = enemy
	if best != null:
		if best.has_method("request_stun"):
			best.call("request_stun", peer_id, global_position, look_dir, STUN_REACH)
		_notify("Stun baton discharged!")
	else:
		_notify("Stun baton missed: no enemy in range.")
	stats_changed.emit()


# ===========================================================================
# Drop
# ===========================================================================

## Position where a dropped item should spawn: 1.2 m ahead of the player at foot
## height + 0.5 m (never below y = 0.35).
func get_drop_position() -> Vector3:
	var dir: Vector3 = get_look_direction()
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
	if dir.length_squared() < 0.0001:
		dir = Vector3(0.0, 0.0, -1.0)
	dir = dir.normalized()
	var pos: Vector3 = global_position + dir * DROP_DISTANCE + Vector3(0.0, DROP_HEIGHT, 0.0)
	pos.y = maxf(pos.y, DROP_MIN_Y)
	return pos


## Drops the selected stack (G) as a networked WorldItem via GameSession (host spawns).
func request_drop_selected() -> void:
	if not is_local_player or not alive or _is_ui_blocked():
		return
	if inventory == null:
		return
	var entry: Dictionary = inventory.get_slot(selected_slot)
	if entry.is_empty():
		return
	var item_id := str(entry.get("id", ""))
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty() or bool(meta.get("auto_bank", false)):
		return
	var count := int(entry.get("count", 0))
	if count <= 0:
		return
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, count)
	if removed.is_empty():
		return
	var removed_count := int(removed.get("count", 1))
	var pos: Vector3 = get_drop_position()
	if has_node("/root/GameSession") and GameSession.has_method("request_drop_item"):
		GameSession.request_drop_item(item_id, removed_count, pos)
	_notify("Dropped %s." % str(meta.get("name", item_id)))


# ===========================================================================
# Interact ray / prompt
# ===========================================================================

func _update_interact_ray() -> void:
	if interact_ray == null or not is_instance_valid(interact_ray):
		return
	if _is_ui_blocked():
		_interact_target = null
		_set_prompt("")
		return
	interact_ray.force_raycast_update()
	var target: Node = null
	if interact_ray.is_colliding():
		var collider: Object = interact_ray.get_collider()
		target = _resolve_interactable(collider)
	_interact_target = target
	if target != null:
		var text := ""
		if target.has_method("get_interact_prompt"):
			var raw = target.call("get_interact_prompt", self)
			if raw != null:
				text = str(raw)
		elif target.has_method("interact"):
			text = "(E) Interact"
		_set_prompt(text)
	else:
		_set_prompt("")


## First hit must be an interactable on layer 2 (world geometry blocks the ray);
## climbs up to 2 parents looking for a node with `interact`.
func _resolve_interactable(obj: Object) -> Node:
	if obj == null or not (obj is Node):
		return null
	if obj is CollisionObject3D:
		var co: CollisionObject3D = obj as CollisionObject3D
		if (co.collision_layer & GameConfig.COLLISION_INTERACT) == 0:
			return null
	var cur: Node = obj as Node
	for _depth in 3:
		if cur == null:
			break
		if cur.has_method("interact"):
			return cur
		cur = cur.get_parent()
	return null


func _set_prompt(text: String) -> void:
	if current_prompt == text:
		return
	current_prompt = text
	prompt_changed.emit(text)


func _try_interact() -> void:
	if not is_local_player or not alive or _is_ui_blocked():
		return
	if _interact_target == null or not is_instance_valid(_interact_target):
		return
	interact_with(_interact_target)


## Calls `interact(self)` on a world item / interactable.
func interact_with(target: Object) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target is Node and (target as Node).has_method("interact"):
		(target as Node).call("interact", self)


func get_interaction_prompt() -> String:
	return current_prompt


func get_interact_prompt() -> String:
	return current_prompt


# ===========================================================================
# Look helpers
# ===========================================================================

func get_look_origin() -> Vector3:
	if camera != null and is_instance_valid(camera):
		return camera.global_position
	var eye_h: float = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
	return global_position + Vector3(0.0, eye_h, 0.0)


func get_look_direction() -> Vector3:
	if camera != null and is_instance_valid(camera):
		var d: Vector3 = -camera.global_transform.basis.z
		if d.length_squared() > 0.0001:
			return d.normalized()
	var yaw_val: float = _yaw
	var pitch_val: float = _pitch
	if not is_local_player:
		yaw_val = _avatar_rot_y
		pitch_val = _avatar_pitch
	var b: Basis = Basis(Vector3.UP, yaw_val) * Basis(Vector3.RIGHT, pitch_val)
	return (b * Vector3(0.0, 0.0, -1.0)).normalized()


# ===========================================================================
# Radio / voice context
# ===========================================================================

func _update_radio() -> void:
	if not is_local_player:
		return
	var has_walkie: bool = inventory != null and inventory.has_item("walkie_talkie")
	var want_radio: bool = false
	if alive and has_walkie and InputMap.has_action("radio_transmit"):
		want_radio = Input.is_action_pressed("radio_transmit")
	if want_radio != radio_active:
		radio_active = want_radio
		stats_changed.emit()
	if has_node("/root/VoiceService"):
		if VoiceService.has_method("set_local_player_context"):
			VoiceService.set_local_player_context(peer_id, global_position, alive, has_walkie)
		if VoiceService.has_method("request_radio_transmit"):
			VoiceService.request_radio_transmit(radio_active)


# ===========================================================================
# Hallucination / camera effects
# ===========================================================================

## Host-routed hallucination (host only).
func apply_hallucination_from_host(duration: float) -> void:
	if not _is_host():
		return
	var d: float = clampf(duration, 0.0, MAX_HALLUCINATION_TIME)
	if d <= 0.0:
		return
	if is_local_player:
		apply_hallucination_local(d)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_hallucinate", d)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_hallucinate(duration: float) -> void:
	if not is_local_player:
		return
	apply_hallucination_local(duration)


## Owner-side hallucination: camera FOV/roll sway, HUD overlay and phantom whispers.
func apply_hallucination_local(duration: float) -> void:
	if not is_local_player or not alive:
		return
	var d: float = clampf(duration, 0.0, MAX_HALLUCINATION_TIME)
	if d <= 0.0:
		return
	hallucination_time = maxf(hallucination_time, d)
	_camera_fx_active = true
	_halluc_sway_t = 0.0
	hallucination_started.emit(hallucination_time)
	if is_inside_tree():
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("apply_hallucination"):
			hud.call("apply_hallucination", hallucination_time)
	if has_node("/root/VoiceService") and VoiceService.has_method("play_phantom_whisper"):
		VoiceService.play_phantom_whisper(hallucination_time)


func _update_hallucination(delta: float) -> void:
	if hallucination_time > 0.0:
		hallucination_time = maxf(0.0, hallucination_time - delta)
		_halluc_sway_t += delta
		if camera != null and is_instance_valid(camera):
			var fade: float = clampf(hallucination_time / 0.6, 0.0, 1.0)
			camera.fov = BASE_FOV + sin(_halluc_sway_t * 3.3) * 5.5 * fade
			camera.rotation.z = sin(_halluc_sway_t * 4.1) * 0.045 * fade
			camera.rotation.x = sin(_halluc_sway_t * 2.6) * 0.018 * fade
			camera.position.y = sin(_halluc_sway_t * 5.3) * 0.03 * fade
		if hallucination_time <= 0.0:
			_reset_camera_effects()
	elif _camera_fx_active:
		_reset_camera_effects()


func _reset_camera_effects() -> void:
	_camera_fx_active = false
	if camera != null and is_instance_valid(camera):
		camera.fov = BASE_FOV
		camera.rotation = Vector3.ZERO
		camera.position = Vector3.ZERO


# ===========================================================================
# Damage / heal / death (host-routed, owner-applied)
# ===========================================================================

## Host only. Applies damage to the owner of this player node (RPC routed if remote).
func apply_damage_from_host(amount: float, source_name: String = "Unknown") -> void:
	if not _is_host():
		return
	if not alive:
		return
	var dmg: float = maxf(0.0, amount)
	if dmg <= 0.0:
		return
	if is_local_player:
		_apply_damage_local(dmg, source_name)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_damage", dmg, source_name)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_damage(amount: float, source_name: String) -> void:
	if not is_local_player:
		return
	_apply_damage_local(maxf(0.0, amount), source_name)


func _apply_damage_local(amount: float, source_name: String) -> void:
	if not is_local_player or not alive:
		return
	health = maxf(0.0, health - maxf(0.0, amount))
	stats_changed.emit()
	if health <= 0.0:
		_die_local(source_name)
	else:
		_report_now()


## Host only. Routes healing to the owner; capped at max health. Never revives.
func heal_from_host(amount: float) -> void:
	if not _is_host():
		return
	var amt: float = maxf(0.0, amount)
	if amt <= 0.0:
		return
	if is_local_player:
		heal_local(amt)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_heal", amt)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_heal(amount: float) -> void:
	if not is_local_player:
		return
	heal_local(amount)


## Owner only. Adds health up to the current max; dead players stay dead until restored.
func heal_local(amount: float) -> void:
	if not is_local_player or not alive:
		return
	var amt: float = maxf(0.0, amount)
	if amt <= 0.0:
		return
	var cap: float = get_max_health()
	max_health = cap
	health = clampf(health + amt, 0.0, cap)
	stats_changed.emit()
	_report_now()


## Host only. Routes an item grant to the owner (inventory / currency).
func grant_item_from_host(item_id: String, count: int = 1) -> void:
	if not _is_host():
		return
	if item_id == "" or count <= 0:
		return
	if ItemDatabase.get_item(item_id).is_empty():
		return
	var c: int = mini(count, 999)
	if is_local_player:
		_grant_item_local(item_id, c)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_grant_item", item_id, c)


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_item(item_id: String, count: int) -> void:
	if not is_local_player:
		return
	_grant_item_local(item_id, count)


func _grant_item_local(item_id: String, count: int) -> void:
	if not is_local_player or inventory == null or count <= 0:
		return
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	if not alive:
		return
	if bool(meta.get("auto_bank", false)):
		var kind := ItemDatabase.get_currency_kind(item_id)
		if kind != "" and has_node("/root/GameSession"):
			GameSession.add_run_currency(kind, count)
		return
	var leftover: int = inventory.add_item(item_id, count)
	if leftover > 0:
		_notify("Inventory Full")
	stats_changed.emit()


func _die_local(source_name: String) -> void:
	if not alive:
		return
	alive = false
	health = 0.0
	flashlight_on = false
	radio_active = false
	sprinting = false
	crouched = false
	velocity = Vector3.ZERO
	if _capsule != null:
		_capsule.height = STAND_HEIGHT
	if _shape_node != null:
		_shape_node.position.y = STAND_HEIGHT * 0.5
	_interact_target = null
	_set_prompt("")
	hallucination_time = 0.0
	_reset_camera_effects()
	_apply_local_light()
	# Drop every carried stack as a world item (host spawns + replicates).
	if inventory != null:
		for i in InventoryComponent.SLOT_COUNT:
			var entry: Dictionary = inventory.get_slot(i)
			if entry.is_empty():
				continue
			var item_id := str(entry.get("id", ""))
			if item_id == "":
				continue
			var removed: Dictionary = inventory.remove_from_slot(i, -1)
			if removed.is_empty():
				continue
			var ang: float = float(i) * (PI * 0.5) + 0.6
			var pos := Vector3(
				global_position.x + cos(ang) * 0.9,
				maxf(global_position.y + 0.45, DROP_MIN_Y),
				global_position.z + sin(ang) * 0.9
			)
			if has_node("/root/GameSession") and GameSession.has_method("request_drop_item"):
				GameSession.request_drop_item(item_id, int(removed.get("count", 1)), pos)
	if _net_online() and has_node("/root/GameSession") and GameSession.has_method("report_local_alive"):
		GameSession.report_local_alive(false)
	_report_now()
	stats_changed.emit()
	if source_name != "":
		_notify("You were killed by %s." % source_name)
	local_player_died.emit()
	if has_node("/root/VoiceService") and VoiceService.has_method("request_radio_transmit"):
		VoiceService.request_radio_transmit(false)


func _report_now() -> void:
	if not is_local_player or inventory == null:
		return
	if has_node("/root/GameSession") and GameSession.has_method("report_player_state"):
		_report_timer = 0.0
		GameSession.report_player_state(inventory.to_array(), health, flashlight_battery)


func _notify(text: String) -> void:
	if has_node("/root/GameSession") and GameSession.has_method("post_notification"):
		GameSession.post_notification(text)


# ===========================================================================
# Network state sync (15 Hz owner -> host -> clients)
# ===========================================================================

func build_state_flags() -> int:
	var f := 0
	if crouched:
		f |= FLAG_CROUCH
	if sprinting:
		f |= FLAG_SPRINT
	if is_flashlight_active():
		f |= FLAG_FLASHLIGHT
	if alive:
		f |= FLAG_ALIVE
	if radio_active and alive:
		f |= FLAG_RADIO
	return f


func _send_local_state() -> void:
	if not is_local_player or not _net_online():
		return
	var flags: int = build_state_flags()
	var hr: float = clampf(health / maxf(1.0, max_health), 0.0, 1.0)
	var br: float = clampf(flashlight_battery / maxf(1.0, max_battery), 0.0, 1.0)
	var pos: Vector3 = global_position
	var yaw_val: float = _yaw
	var pitch_val: float = _pitch
	var hl: float = hallucination_time
	if _is_host():
		# Host owns peer 1: send own state only to peers whose scene is loaded and ready.
		var targets: Array[int] = _ready_relay_peers(peer_id)
		for target_pid in targets:
			rpc_id(target_pid, "_rpc_apply_remote_state", peer_id, pos, yaw_val, pitch_val, flags, hr, br, hl)
	else:
		rpc_id(1, "_rpc_submit_state", pos, yaw_val, pitch_val, flags, hr, br, hl)


## Owner -> server (host). The node path identifies the sender; the payload is validated.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_submit_state(pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if not _is_host():
		return
	if is_local_player:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or sender != peer_id:
		return
	var roster: Dictionary = _get_roster()
	if not roster.is_empty() and not roster.has(sender):
		return
	if not _is_valid_state(pos, yaw_val, pitch_val, health_ratio, battery_ratio, halluc):
		return
	apply_remote_state(sender, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)
	# Relay to every other client whose scene is ready (never back to the sender or unready peers).
	var targets: Array[int] = _ready_relay_peers(sender)
	for target_pid in targets:
		rpc_id(target_pid, "_rpc_apply_remote_state", sender, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)


# ---- Scene-ready handshake -------------------------------------------------

## True when this node may receive/send relayed gameplay RPCs for its peer
## (always true for the local player; on host proxies only after the client's ping).
func is_scene_ready() -> bool:
	if is_local_player:
		return true
	return _peer_scene_ready


## Host proxy: true when the owning client is connected, in the roster, has acknowledged
## its scene node, and we are actually online. Used before routing reliable owner RPCs.
func _owner_rpc_allowed() -> bool:
	if is_local_player:
		return true
	if not is_inside_tree() or not _net_online() or not _is_host():
		return false
	if not _peer_scene_ready:
		return false
	return multiplayer.get_peers().has(peer_id)


## Client -> host: "my local player node for this scene is live". Arrives on the host's
## proxy for the same peer; the host flags the proxy ready and acks so the client stops pinging.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_scene_ready() -> void:
	if not _is_host() or is_local_player or peer_id == 1:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or sender != peer_id:
		return
	if not _get_roster().has(sender):
		return
	_peer_scene_ready = true
	rpc_id(sender, "_rpc_scene_ready_ack")


## Host -> client: acknowledgement of `_rpc_client_scene_ready`.
@rpc("authority", "call_remote", "reliable")
func _rpc_scene_ready_ack() -> void:
	if not is_local_player:
		return
	_client_ready_acked = true


func _send_scene_ready_ping() -> void:
	if not _net_online() or _is_host():
		return
	_ready_ping_timer = READY_PING_INTERVAL
	_ready_ping_attempts += 1
	rpc_id(1, "_rpc_client_scene_ready")


func _update_scene_ready_ping(delta: float) -> void:
	if not is_local_player or _client_ready_acked:
		return
	if not _net_online() or _is_host():
		return
	if _ready_ping_attempts >= READY_PING_MAX_ATTEMPTS:
		return
	_ready_ping_timer -= delta
	if _ready_ping_timer <= 0.0:
		_send_scene_ready_ping()


## Pure peer filter (unit-testable): picks connected peers (> 1, != exclude) whose player
## node exists and reports `is_scene_ready()`.
func _collect_ready_relay_peers(nodes: Dictionary, connected: PackedInt32Array, exclude_peer: int) -> Array[int]:
	var out: Array[int] = []
	for pid_v in nodes.keys():
		var pid: int = int(pid_v)
		if pid <= 1 or pid == exclude_peer:
			continue
		if not connected.has(pid):
			continue
		var n = nodes[pid_v]
		if n == null or not is_instance_valid(n) or not (n is Node):
			continue
		var nn: Node = n as Node
		if nn == self:
			continue
		if nn.has_method("is_scene_ready") and bool(nn.call("is_scene_ready")):
			out.append(pid)
	out.sort()
	return out


## Host only: peers that are still connected and have finished loading the current scene.
func _ready_relay_peers(exclude_peer: int) -> Array[int]:
	if not is_inside_tree() or not _is_host():
		return []
	var nodes: Dictionary = {}
	if has_node("/root/GameSession"):
		var raw_nodes = GameSession.get("player_nodes")
		if raw_nodes is Dictionary:
			nodes = raw_nodes as Dictionary
	if nodes.is_empty():
		return []
	var connected: PackedInt32Array = multiplayer.get_peers()
	if connected.is_empty():
		return []
	return _collect_ready_relay_peers(nodes, connected, exclude_peer)


## Server -> clients. Arrives on the node whose path matches the sender's node.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_apply_remote_state(state_peer: int, pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if is_local_player:
		return
	if state_peer != peer_id:
		return
	if not _is_valid_state(pos, yaw_val, pitch_val, health_ratio, battery_ratio, halluc):
		return
	apply_remote_state(state_peer, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)


## Applies a received state packet to a remote proxy (host relay and clients).
func apply_remote_state(_state_peer: int, pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if is_local_player:
		return
	var first: bool = not _has_remote_state
	_has_remote_state = true
	_net_pos = pos
	_net_yaw = wrapf(yaw_val, -PI, PI)
	_net_pitch = clampf(pitch_val, -PITCH_LIMIT, PITCH_LIMIT)
	_net_flags = flags
	_net_health_ratio = clampf(health_ratio, 0.0, 1.0)
	_net_battery_ratio = clampf(battery_ratio, 0.0, 1.0)
	hallucination_time = clampf(halluc, 0.0, MAX_HALLUCINATION_TIME)
	var now_alive: bool = (flags & FLAG_ALIVE) != 0
	var now_crouched: bool = (flags & FLAG_CROUCH) != 0
	var now_light: bool = ((flags & FLAG_FLASHLIGHT) != 0) and _net_battery_ratio > 0.0 and now_alive
	var now_radio: bool = ((flags & FLAG_RADIO) != 0) and now_alive
	alive = now_alive
	crouched = now_crouched
	sprinting = (flags & FLAG_SPRINT) != 0
	flashlight_on = now_light
	radio_active = now_radio
	max_health = get_max_health()
	max_battery = get_max_battery()
	health = max_health * _net_health_ratio
	flashlight_battery = max_battery * _net_battery_ratio
	if first:
		global_position = _net_pos
		_avatar_rot_y = _net_yaw
		_avatar_pitch = _net_pitch
	if avatar != null and is_instance_valid(avatar):
		avatar.set_alive(alive)
		avatar.set_crouched(crouched)
		avatar.set_flashlight(flashlight_on, get_light_range())
		avatar.set_radio_indicator(radio_active)
		if first:
			avatar.rotation.y = _avatar_rot_y
			avatar.set_look_pitch(_avatar_pitch)


func _update_remote_proxy(delta: float) -> void:
	if avatar == null or not is_instance_valid(avatar):
		return
	if not _has_remote_state:
		return
	var w: float = clampf(delta * REMOTE_INTERP_SPEED, 0.0, 1.0)
	if global_position.distance_to(_net_pos) > REMOTE_SNAP_DISTANCE:
		global_position = _net_pos
	else:
		global_position = global_position.lerp(_net_pos, w)
	_avatar_rot_y = lerp_angle(_avatar_rot_y, _net_yaw, w)
	_avatar_pitch = lerpf(_avatar_pitch, _net_pitch, w)
	avatar.rotation.y = _avatar_rot_y
	avatar.set_look_pitch(_avatar_pitch)


func _is_valid_state(pos: Vector3, yaw_val: float, pitch_val: float, hr: float, br: float, halluc: float) -> bool:
	if not is_finite(pos.x) or not is_finite(pos.y) or not is_finite(pos.z):
		return false
	if absf(pos.x) > 5000.0 or absf(pos.z) > 5000.0 or absf(pos.y) > 2000.0:
		return false
	if not is_finite(yaw_val) or not is_finite(pitch_val):
		return false
	if not is_finite(hr) or not is_finite(br) or not is_finite(halluc):
		return false
	return true


# ===========================================================================
# Guarded service helpers
# ===========================================================================

func _is_host() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_host") and NetworkManager.is_host()


func _net_online() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_online") and NetworkManager.is_online()


func _is_ui_blocked() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/GameSession") and GameSession.has_method("is_ui_blocked") and GameSession.is_ui_blocked()


func _get_roster() -> Dictionary:
	if not is_inside_tree():
		return {}
	if has_node("/root/NetworkManager") and NetworkManager.has_method("get_players"):
		var r = NetworkManager.get_players()
		if r is Dictionary:
			return r as Dictionary
	return {}


func _default_kit() -> Array:
	if is_inside_tree() and has_node("/root/GameSession"):
		var kit = GameSession.get("DEFAULT_INVENTORY")
		if kit is Array and not (kit as Array).is_empty():
			return (kit as Array).duplicate(true)
	return DEFAULT_KIT.duplicate(true)


func _to_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		var s: String = value
		if s != "" and Color.html_is_valid(s):
			return Color.html(s)
	return fallback
