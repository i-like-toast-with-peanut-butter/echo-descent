class_name BaseTrap
extends Node3D
## Echo Descent — base trap (host-authoritative logic + reliable event replication).
## Owned by EnemiesAndTrapsAgent. Contract: ROADMAP.md §5.12.
##
## Subclasses override `_apply_config()`, `_build()`, `_host_process()`,
## `_refresh_visuals()` and `_handle_trap_event()`. Host runs all logic and mirrors
## state through `_host_broadcast(kind, data)` -> `_rpc_trap_event` (reliable).
## Offline editor/test runs behave as an authoritative host.

@export var display_name: String = "Trap"
@export var trigger_radius: float = 2.0

## Raw configuration dictionary passed to configure().
var config: Dictionary = {}
## Last notification posted/handled locally (useful for headless tests).
var last_notification: String = ""

var _built: bool = false
var _net_events_received: int = 0


# ===========================================================================
# Lifecycle
# ===========================================================================

func _enter_tree() -> void:
	add_to_group("traps")


func _ready() -> void:
	add_to_group("traps")
	_ensure_built()
	# Clients ask the host for a state snapshot once their own node exists (late join / load race).
	if not _is_host() and _can_rpc():
		call_deferred("_client_request_trap_sync")


func _physics_process(delta: float) -> void:
	_ensure_built()
	if not _built:
		return
	if _is_host():
		_host_process(delta)


func configure(cfg: Dictionary) -> void:
	## Stores the config and (re)builds runtime geometry if already in the tree.
	config = cfg.duplicate(true) if cfg != null else {}
	if config.has("name"):
		var name_v: Variant = config.get("name")
		if name_v is String and (name_v as String).strip_edges() != "":
			display_name = (name_v as String).strip_edges()
	if config.has("radius"):
		var rad_v: Variant = config.get("radius")
		if rad_v is float or rad_v is int:
			var rad: float = float(rad_v)
			if is_finite(rad) and rad > 0.0:
				trigger_radius = rad
	_apply_config(config)
	if _built:
		_rebuild()


func _apply_config(_cfg: Dictionary) -> void:
	## Subclass hook: extract config fields. Called before the node enters the tree.
	pass


func _ensure_built() -> void:
	if _built or not is_inside_tree():
		return
	_built = true
	_build()
	_refresh_visuals()


func _rebuild() -> void:
	if not is_inside_tree():
		_built = false
		return
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_built = false
	_ensure_built()


func _build() -> void:
	## Subclass hook: build runtime meshes, collision shapes, audio, particles.
	pass


func _refresh_visuals() -> void:
	## Subclass hook: apply current state to freshly built visuals.
	pass


func _host_process(_delta: float) -> void:
	## Subclass hook: host-only simulation tick (physics process).
	pass


# ===========================================================================
# Events / RPCs
# ===========================================================================

func _handle_trap_event(kind: String, data: Dictionary) -> void:
	## Subclass hook: runs on host (locally) and on clients (via RPC).
	## Subclasses should call `super._handle_trap_event(kind, data)` for shared kinds.
	match kind:
		"notify":
			var text: String = _as_string(data.get("text", ""), "")
			if text != "":
				_post_notification_local(text)
		_:
			pass


func _host_broadcast(kind: String, data: Dictionary = {}) -> void:
	## Host: runs the local handler, then mirrors it reliably to all clients.
	_handle_trap_event(kind, data)
	if _can_rpc():
		rpc("_rpc_trap_event", kind, data)


@rpc("authority", "call_remote", "reliable")
func _rpc_trap_event(kind: String, data: Dictionary) -> void:
	_net_events_received += 1
	_handle_trap_event(kind, data)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_trap_interact(kind: String, data: Dictionary) -> void:
	## Client -> host interaction request. Validates sender then dispatches to the
	## subclass hook `_handle_remote_interact()`.
	if not _is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	_handle_remote_interact(kind, data, sender)


func _handle_remote_interact(_kind: String, _data: Dictionary, _sender: int) -> void:
	## Subclass hook: host-side validation of an interaction requested by a client peer.
	pass


func _client_request_trap_sync() -> void:
	if _is_host() or not _can_rpc():
		return
	rpc_id(1, "_rpc_req_trap_sync")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_trap_sync() -> void:
	## Client -> host: "my trap node is ready, send me your current replicated state".
	if not _is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	_send_sync_to_peer(sender)


func _send_sync_to_peer(_peer_id: int) -> void:
	## Subclass hook: send the current replicated snapshot to one freshly loaded client.
	pass


@rpc("authority", "call_remote", "reliable")
func _rpc_trap_notify(text: String) -> void:
	_post_notification_local(text)


# ===========================================================================
# Notifications
# ===========================================================================

func _post_notification_local(text: String) -> void:
	if text == "":
		return
	last_notification = text
	var gs: Node = _autoload_node("GameSession")
	if gs != null and gs.has_method("post_notification"):
		gs.call("post_notification", text)


func _notify_peer(peer_id: int, text: String) -> void:
	## Host: notify one operator (peer_id <= 0 / local peer -> local notification).
	if text == "":
		return
	if not _is_host():
		_post_notification_local(text)
		return
	if peer_id <= 0 or peer_id == _local_peer_id() or not _can_rpc():
		_post_notification_local(text)
		return
	rpc_id(peer_id, "_rpc_trap_notify", text)


func _notify_all(text: String) -> void:
	## Host: notify every peer (uses GameSession.notify_all when present).
	if text == "" or not _is_host():
		return
	var gs: Node = _autoload_node("GameSession")
	if gs != null and gs.has_method("notify_all"):
		gs.call("notify_all", text)
		return
	_host_broadcast("notify", {"text": text})


# ===========================================================================
# Host / network detection
# ===========================================================================

func _is_online() -> bool:
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not nm.has_method("is_online"):
		return false
	var v: Variant = nm.call("is_online")
	return v is bool and bool(v)


func _is_host() -> bool:
	## Offline (no NetworkManager / not online) behaves as local host.
	if not _is_online():
		return true
	var nm: Node = _autoload_node("NetworkManager")
	if nm != null and nm.has_method("is_host"):
		var v: Variant = nm.call("is_host")
		if v is bool:
			return bool(v)
	return true


func _can_rpc() -> bool:
	if not is_inside_tree():
		return false
	if not _is_online():
		return false
	return multiplayer.has_multiplayer_peer()


func _local_peer_id() -> int:
	var nm: Node = _autoload_node("NetworkManager")
	if nm != null and nm.has_method("get_local_peer_id"):
		return int(nm.call("get_local_peer_id"))
	return 1


func _autoload_node(aname: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var root_node: Window = (loop as SceneTree).root
		if root_node != null:
			return root_node.get_node_or_null(aname)
	return null


# ===========================================================================
# Player helpers
# ===========================================================================

func _is_player_alive(p: Node) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	var av: Variant = p.get("alive")
	if av is bool:
		return bool(av)
	return true


func _living_players() -> Array[Node]:
	var out: Array[Node] = []
	if not is_inside_tree():
		return out
	for n in get_tree().get_nodes_in_group("players"):
		if n == null or not is_instance_valid(n) or not (n is Node3D):
			continue
		if _is_player_alive(n):
			out.append(n)
	return out


func _peer_of(p: Node) -> int:
	if p == null or not is_instance_valid(p):
		return 0
	var pid: Variant = p.get("peer_id")
	if pid is int:
		return int(pid)
	if pid is float:
		return int(pid)
	return 0


func _get_player_by_peer(peer_id: int) -> Node:
	if peer_id <= 0 or not is_inside_tree():
		return null
	for n in get_tree().get_nodes_in_group("players"):
		if n == null or not is_instance_valid(n):
			continue
		if _peer_of(n) == peer_id:
			return n
	return null


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ===========================================================================
# Geometry / audio helpers
# ===========================================================================

func _world_to_local(world_pos: Vector3) -> Vector3:
	## Child nodes are placed in world coordinates converted relative to this trap.
	var origin: Vector3 = global_position if is_inside_tree() else position
	return world_pos - origin


func _make_material(color: Color, emission: Color = Color(0.0, 0.0, 0.0), emission_energy: float = 0.0, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


func _add_box_mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, mesh_name: String = "Box") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_cylinder_mesh(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, mesh_name: String = "Cylinder") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_sphere_mesh(parent: Node3D, radius: float, pos: Vector3, mat: Material, mesh_name: String = "Sphere") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _create_audio_player(local_pos: Vector3, max_distance: float = 24.0, unit_size: float = 4.0) -> AudioStreamPlayer3D:
	## Headless-safe 3D one-shot player. Returns null when headless.
	if GameConfig.is_headless():
		return null
	var p := AudioStreamPlayer3D.new()
	p.name = "TrapAudio"
	p.position = local_pos
	p.max_distance = max_distance
	p.unit_size = unit_size
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.max_db = 3.0
	add_child(p)
	return p


func _play_audio(player: AudioStreamPlayer3D, stream: AudioStreamWAV) -> void:
	if player == null or not is_instance_valid(player) or stream == null:
		return
	if not player.is_inside_tree():
		return
	player.stream = stream
	player.play()


func _make_tone_stream(duration: float, freq_start: float, freq_end: float, volume: float = 0.45, noise_mix: float = 0.0, sample_rate: int = 16000) -> AudioStreamWAV:
	## Procedural one-shot tone/noise burst (PCM16 mono). Returns null when headless.
	if GameConfig.is_headless() or duration <= 0.0:
		return null
	var count: int = int(duration * float(sample_rate))
	if count <= 0:
		return null
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EED
	var phase: float = 0.0
	var mix: float = clampf(noise_mix, 0.0, 1.0)
	for i in count:
		var t: float = float(i) / float(count)
		var freq: float = lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(sample_rate)
		var attack: float = minf(1.0, t * 40.0)
		var env: float = (1.0 - t) * (1.0 - t) * attack
		var s: float = sin(phase) * (1.0 - mix) + rng.randf_range(-1.0, 1.0) * mix
		s = clampf(s * env * volume, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = data
	return stream


func _make_noise_stream(duration: float, volume: float = 0.28, sample_rate: int = 16000) -> AudioStreamWAV:
	## Procedural hiss: noise with a smooth swell in/out envelope. Null when headless.
	if GameConfig.is_headless() or duration <= 0.0:
		return null
	var count: int = int(duration * float(sample_rate))
	if count <= 0:
		return null
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xA11CE
	var last: float = 0.0
	for i in count:
		var t: float = float(i) / float(count)
		var env: float = sin(t * PI)
		env = env * env
		var white: float = rng.randf_range(-1.0, 1.0)
		last = lerpf(last, white, 0.45)  # gentle low-pass so it sounds like gas, not static
		var s: float = clampf(last * env * volume, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = data
	return stream


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var pos: Vector3 = global_position if is_inside_tree() else position
	return {
		"display_name": display_name,
		"trigger_radius": trigger_radius,
		"position": pos,
		"built": _built,
		"host": _is_host(),
		"events_received": _net_events_received,
		"last_notification": last_notification,
	}


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Read the warning lights before you step past them.",
		"Keep a teammate nearby so someone can help when a trap springs.",
	]
	return {
		"name": "Unclassified Hazard",
		"category": "trap",
		"lore": "A facility hazard that has not been catalogued by the Field Manual. Treat every red light, loose grate and odd hum as a warning until proven otherwise.",
		"survival_tips": tips,
	}


func _get_bestiary_entry() -> Dictionary:
	return get_bestiary_entry()


# ===========================================================================
# Variant safety helpers
# ===========================================================================

static func _as_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float:
		return int(value)
	if value is bool:
		return 1 if bool(value) else 0
	return fallback


static func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is float or value is int:
		return float(value)
	return fallback


static func _as_bool(value: Variant, fallback: bool = false) -> bool:
	if value is bool:
		return bool(value)
	if value is int or value is float:
		return float(value) != 0.0
	return fallback


static func _as_string(value: Variant, fallback: String = "") -> String:
	if value is String:
		return value as String
	if value is StringName:
		return str(value)
	return fallback


static func _as_vec3(value: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Vector2:
		var v2: Vector2 = value as Vector2
		return Vector3(v2.x, 0.0, v2.y)
	return fallback


static func _as_color(value: Variant, fallback: Color = Color(0.25, 0.4, 0.62)) -> Color:
	if value is Color:
		return value as Color
	if value is String and (value as String) != "":
		return Color.from_string(value as String, fallback)
	return fallback
