class_name WorldItem
extends Area3D
## Pickable world item (ROADMAP §5.10).
##
## Layer-2 interactable Area3D built entirely at runtime. Must be configured with
## `setup(item_id, count)` before `add_child`; may also be re-configured after.
## The node name is assigned by the spawner (facility / GameSession) before
## add_child and is NEVER changed here, so RPC node paths match on every peer.
##
## Pickup flow:
##   local interact(player) -> pre-check own inventory -> host RPC `_rpc_req_pickup(pos)`
##   host validates sender, distance, alive -> currency: GameSession.add_run_currency
##     / normal item: capacity check + GameSession.grant_item_to_peer
##   -> `_rpc_remove(picked_by)` (authority, call_remote, call_local, reliable).
##
## Auto-bank currency amount: the item `count` IS the currency amount
## (e.g. count = 20 -> +20 Research Data, count = 9 -> +9 Scrap). When count <= 0
## the defaults from ItemDatabase.DEFAULT_CURRENCY_AMOUNTS are used (20 / 8).

const MAX_PICKUP_DISTANCE := 3.5
## Ground-rest loot (no floating / bobbing / spinning). The node origin rests REST_HEIGHT above
## the floor surface; the visual root sits at the node origin (FLOAT_HEIGHT kept as the legacy
## name for the visual-root base offset and is now 0).
const FLOAT_HEIGHT := 0.0
const REST_HEIGHT := 0.02                 # node origin above the floor surface it rests on
const FALLBACK_REST_MIN_Y := 0.03         # safe low rest height when the floor raycast finds nothing
const FALLBACK_REST_MAX_Y := 0.06
const COLLISION_RADIUS := 0.45            # low ground-level pickup cylinder (not a tall column)
const COLLISION_HEIGHT := 0.75            # spans y 0..0.75 (centre 0.375): looking down at loot hits it
const SETTLE_RAY_UP := 0.5                # downward settle ray starts this far above the item
const SETTLE_RAY_DOWN := 2.5              # ...and reaches 2.0 m below it
const SETTLE_MAX_ATTEMPTS := 12           # physics ticks to retry while the floor is not flushed yet
## No world-space labels / floating tags: items are pure resting 3D models on the floor. The HUD
## prompt "(E) Pick up X" (get_interact_prompt via the interact ray) is the only naming.

# Art pack (Blender GLB pickups, ART_DIRECTION §11.1). Loaded dynamically and fails soft:
# when unavailable the procedural primitive icon (also resting on the floor) is built instead.
const ART_LIBRARY_PATH := "res://scripts/art/asset_library.gd"
const ART_TARGET_MAX_DIM := 0.46   # legacy default footprint (longest model axis, metres)
const ART_MIN_SCALE := 0.9
const ART_MAX_SCALE := 2.2

## Per-item ground rest pose applied to the pickup model / primitive icon: euler rotation in
## degrees (after centring + scaling) and target longest dimension in metres (0.26-0.56 m
## footprints). Items lie naturally on the floor: walkie / battery / motion sensor / data pad on
## their back, keycard flat, stun baton along the floor, power cell upright, scrap as a low pile.
## The pose pass then drops the model so its lowest vertex sits exactly at the node origin plane
## (nothing sinks below the floor) and centres its footprint on the pickup collider.
const REST_POSES := {
	"walkie_talkie": {"rot": Vector3(90.0, 28.0, 0.0), "size": 0.42},
	"battery_pack": {"rot": Vector3(90.0, 22.0, 0.0), "size": 0.40},
	"power_cell": {"rot": Vector3(0.0, 35.0, 0.0), "size": 0.42},
	"keycard": {"rot": Vector3(0.0, -24.0, 0.0), "size": 0.28},
	"stun_baton": {"rot": Vector3(0.0, 32.0, 0.0), "size": 0.54},
	"motion_sensor": {"rot": Vector3(90.0, -18.0, 0.0), "size": 0.36},
	"research_data": {"rot": Vector3(90.0, 38.0, 0.0), "size": 0.34},
	"scrap": {"rot": Vector3(0.0, 42.0, 0.0), "size": 0.36},
}
const REST_POSE_DEFAULT := {"rot": Vector3.ZERO, "size": 0.40}

static var _art_lib_cache: Script = null
static var _art_lib_checked: bool = false

var item_id: String = ""
var count: int = 1

var _meta: Dictionary = {}
var _picked: bool = false
var _built: bool = false
var _visual_root: Node3D = null
var _pose_root: Node3D = null            # static rest-pose container (art model or primitive icon)
## (Removed) world item name label. Kept as an always-null legacy field for null-safe callers
## (`get("_label")` -> null); nothing creates a Label3D on a world item.
var _label: Label3D = null
var _shape: CollisionShape3D = null
var _art_model: Node3D = null

var _spawn_velocity: Vector3 = Vector3.ZERO
var _settle_pending: bool = false
var _settle_attempts: int = 0
var _ground_hit: bool = false            # last settle found a real floor surface


# ---------------------------------------------------------------------------
# Configuration (before add_child)
# ---------------------------------------------------------------------------

func setup(p_item_id: String, p_count: int = 1) -> void:
	item_id = p_item_id
	var c: int = p_count
	if c < 1:
		c = ItemDatabase.get_currency_amount(p_item_id, 0)
		if c < 1:
			c = 1
	count = mini(c, 999)
	_meta = ItemDatabase.get_item(item_id)
	if _built and is_inside_tree():
		_rebuild_visuals()


func get_item_id() -> String:
	return item_id


func get_count() -> int:
	return count


func is_picked() -> bool:
	return _picked


## Spawn velocity is accepted for drop-spawner compatibility (GameSession passes it); ground loot
## no longer arcs, bobs or spins - the item is settled onto the floor under its spawn position
## and then stays perfectly still.
func set_spawn_velocity(velocity: Vector3) -> void:
	_spawn_velocity = velocity
	if _built and is_inside_tree() and not _picked:
		_request_settle()


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	collision_layer = GameConfig.COLLISION_INTERACT
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false
	add_to_group("world_items")
	add_to_group("interactables")
	set_multiplayer_authority(1)
	if _meta.is_empty():
		_meta = ItemDatabase.get_item(item_id)
	_build_visuals()
	_request_settle()


## No `_process`: items are completely static on the ground (no bob / spin / label polling).
## `_physics_process` only retries the floor settle while it is still pending.
func _physics_process(_delta: float) -> void:
	if _picked or not _built:
		return
	if _settle_pending:
		settle_to_ground()


# ---------------------------------------------------------------------------
# Ground rest (settle to floor, no floating)
# ---------------------------------------------------------------------------

func _request_settle() -> void:
	_settle_pending = true
	_settle_attempts = 0
	# Deferred so the spawner's position assignment right after add_child (drops) and the
	# physics space are in place before the downward floor raycast runs.
	call_deferred("_deferred_settle")


func _deferred_settle() -> void:
	if _picked or not _built or not is_inside_tree():
		return
	settle_to_ground()


## Settles the item onto the floor directly below its current position: downward raycast on the
## world layer (1) from SETTLE_RAY_UP above the node down to 2.0 m below it. On a hit the node
## origin is placed REST_HEIGHT above the surface. With no floor hit (no geometry yet, or a pure
## logic test) the node keeps a safe low rest height (FALLBACK_REST_MIN_Y..FALLBACK_REST_MAX_Y)
## and retries for a few physics ticks in case the floor collision was just added.
## Returns true when a floor surface was hit.
func settle_to_ground() -> bool:
	_settle_pending = false
	if not is_inside_tree():
		_settle_pending = true
		return false
	var origin: Vector3 = global_position
	var from: Vector3 = origin + Vector3(0.0, SETTLE_RAY_UP, 0.0)
	var to: Vector3 = origin - Vector3(0.0, SETTLE_RAY_DOWN, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, GameConfig.COLLISION_WORLD)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space != null:
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit.get("position", Vector3.ZERO) as Vector3
			global_position.y = hit_pos.y + REST_HEIGHT
			_settle_attempts = 0
			_ground_hit = true
			return true
	# No floor found: low safe rest height near the requested spot (never floating in mid-air).
	_settle_attempts += 1
	if _settle_attempts < SETTLE_MAX_ATTEMPTS:
		_settle_pending = true
	_ground_hit = false
	global_position.y = clampf(origin.y, FALLBACK_REST_MIN_Y, FALLBACK_REST_MAX_Y)
	return false


## True when the last settle found a real floor surface below the item.
func has_ground_hit() -> bool:
	return _ground_hit


# ---------------------------------------------------------------------------
# Labels (removed): no world-space tags, kept as null-safe no-op API for callers/tests
# ---------------------------------------------------------------------------

## Legacy API: world item name labels were removed, so the label opacity is always 0.
func get_label_alpha() -> float:
	return 0.0


## Legacy API: a world item never draws a floating label (the HUD prompt names it when aimed at).
func is_label_visible() -> bool:
	return false


# ---------------------------------------------------------------------------
# Interaction
# ---------------------------------------------------------------------------

## Prompt shown by the local PlayerController raycast. `(E) Pick up ...`, or an
## "Inventory Full" variant when the player's own hotbar cannot take the stack.
func get_interact_prompt(player: Node = null) -> String:
	if _picked:
		return ""
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return ""
	var amount: int = count
	if bool(meta.get("auto_bank", false)):
		var kind := ItemDatabase.get_currency_kind(item_id)
		if kind == "research":
			return "(E) Pick up %d Research Data" % amount
		return "(E) Pick up %d Scrap" % amount
	var display_name := str(meta.get("name", item_id))
	if not _player_can_carry(player):
		return "(E) Pick up %s (Inventory Full)" % display_name
	if amount > 1:
		return "(E) Pick up %s x%d" % [display_name, amount]
	return "(E) Pick up %s" % display_name


## Called by the local PlayerController when the player presses Interact.
func interact(player: Node = null) -> void:
	if _picked:
		return
	if player == null or not is_instance_valid(player):
		return
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	# Only the local owner may initiate a pickup from its own controller.
	if player is PlayerController and not bool((player as PlayerController).alive):
		return
	if not bool(meta.get("auto_bank", false)):
		if not _player_can_carry(player):
			_notify("Inventory Full")
			return
	var player_pos: Vector3 = global_position
	if player is Node3D:
		player_pos = (player as Node3D).global_position
	_request_pickup(player_pos)


## Returns true when the player has room for the full stack (or the item auto-banks).
func _player_can_carry(player: Node) -> bool:
	if player == null or not is_instance_valid(player):
		return true
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	if meta.is_empty() or bool(meta.get("auto_bank", false)):
		return true
	var inv: InventoryComponent = null
	var raw_inv = player.get("inventory")
	if raw_inv is InventoryComponent:
		inv = raw_inv as InventoryComponent
	if inv == null:
		return true
	return inv.can_add(item_id, count)


func _request_pickup(player_pos: Vector3) -> void:
	# Online host handles immediately; online clients route to the host; offline
	# editor runs fall back to the local host-path handler.
	if _net_online() and not _net_is_host():
		rpc_id(1, "_rpc_req_pickup", player_pos)
	else:
		_rpc_req_pickup(player_pos)


# ---------------------------------------------------------------------------
# Networked pickup (host authoritative)
# ---------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_pickup(player_pos: Vector3) -> void:
	if _picked or not is_inside_tree():
		return
	# Online clients must never run the host pickup logic; offline solo/editor runs do.
	if _net_online() and not _net_is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		# Direct (non-RPC) call on the host: the requester is the local peer.
		sender = _local_peer_id()
	if item_id == "" or count <= 0:
		return
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	# --- Validate sender ---
	var roster: Dictionary = _get_roster()
	var sender_id := sender
	if not roster.is_empty():
		if not roster.has(sender_id):
			return
		var info = roster[sender_id]
		if info is Dictionary and not bool((info as Dictionary).get("alive", true)):
			return
	# --- Validate player node / distance / alive ---
	var sender_node: Node = _get_player_node(sender_id)
	var sender_pos: Vector3 = player_pos
	var sender_alive := true
	if sender_node != null and is_instance_valid(sender_node):
		if sender_node is Node3D:
			sender_pos = (sender_node as Node3D).global_position
		var alive_val = sender_node.get("alive")
		if alive_val != null:
			sender_alive = bool(alive_val)
	if not sender_alive:
		return
	var cached: Dictionary = _get_cached_state(sender_id)
	if not cached.is_empty() and not bool(cached.get("alive", true)):
		return
	if sender_node == null or not is_instance_valid(sender_node):
		# No live player node: only accept a direct local (host/offline) request
		# that is plausibly close; remote requests without a node are rejected.
		var remote_sender: int = multiplayer.get_remote_sender_id()
		if remote_sender > 0:
			return
	if not _is_finite_vec(sender_pos):
		return
	if sender_pos.distance_to(global_position) > MAX_PICKUP_DISTANCE:
		return

	# --- Currency pickups auto-bank ---
	if bool(meta.get("auto_bank", false)):
		var kind := ItemDatabase.get_currency_kind(item_id)
		var amount: int = ItemDatabase.get_currency_amount(item_id, count)
		if kind != "" and amount > 0:
			_add_run_currency(kind, amount)
		_finish_pickup(sender_id)
		return

	# --- Normal items: capacity check against the sender's cached inventory ---
	var source_inv: Array = []
	var raw_inv = cached.get("inventory", null)
	if raw_inv is Array and not (raw_inv as Array).is_empty():
		source_inv = (raw_inv as Array).duplicate(true)
	elif sender_node != null and is_instance_valid(sender_node):
		var node_inv = sender_node.get("inventory")
		if node_inv != null and node_inv.has_method("to_array"):
			var arr = node_inv.to_array()
			if arr is Array:
				source_inv = (arr as Array).duplicate(true)
	if not source_inv.is_empty():
		var tmp := InventoryComponent.new()
		var leftover := -1
		add_child(tmp)
		tmp.from_array(source_inv)
		leftover = tmp.add_item(item_id, count)
		tmp.queue_free()
		if leftover > 0:
			_deny_pickup(sender_id, "Inventory Full")
			return

	# --- Grant + consume ---
	if not _grant_to_peer(sender_id, item_id, count):
		return
	_finish_pickup(sender_id)


func _finish_pickup(picked_by: int) -> void:
	if _picked:
		return
	if _net_is_host() and _net_online():
		# call_local: the broadcast removes the item on the host as well as every client.
		rpc("_rpc_remove", picked_by)
	else:
		_rpc_remove(picked_by)


func _deny_pickup(peer_id: int, reason: String) -> void:
	if peer_id == _local_peer_id():
		_notify(reason)
		return
	if _net_is_host() and _net_online() and is_inside_tree() and multiplayer.get_peers().has(peer_id):
		rpc_id(peer_id, "_rpc_pickup_denied", reason)


@rpc("authority", "call_local", "reliable")
func _rpc_pickup_denied(reason: String) -> void:
	_notify(reason)


@rpc("authority", "call_local", "reliable")
func _rpc_remove(picked_by: int) -> void:
	if _picked:
		return
	_picked = true
	set_process(false)
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	monitorable = false
	remove_from_group("interactables")
	remove_from_group("world_items")
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.visible = false
	_play_local_pickup_cue(picked_by)
	queue_free()


## Local pickup confirmation cue (Milestone 6.5 audio): only the peer that picked the stack up
## plays `item_pickup`, exactly once. The call_local `_rpc_remove` is the single confirmation
## that reaches the picking owner for both normal items (grant path) and auto-banked currency,
## so request + confirm never double up and other peers / remote proxies stay silent.
func _play_local_pickup_cue(picked_by: int) -> void:
	if picked_by != _local_peer_id():
		return
	if not is_inside_tree():
		return
	var lp: Node = _get_player_node(picked_by)
	if lp == null or not is_instance_valid(lp):
		var locals: Array = get_tree().get_nodes_in_group("local_player")
		if not locals.is_empty():
			lp = locals[0]
	if lp != null and is_instance_valid(lp) and lp.has_method("play_audio_cue"):
		lp.call("play_audio_cue", "item_pickup")


# ---------------------------------------------------------------------------
# Guarded service helpers
# ---------------------------------------------------------------------------

func _net_is_host() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_host") and NetworkManager.is_host()


func _net_online() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_online") and NetworkManager.is_online()


func _local_peer_id() -> int:
	if is_inside_tree() and has_node("/root/NetworkManager") and NetworkManager.has_method("get_local_peer_id"):
		return int(NetworkManager.get_local_peer_id())
	return 1


func _get_roster() -> Dictionary:
	if is_inside_tree() and has_node("/root/NetworkManager") and NetworkManager.has_method("get_players"):
		var r = NetworkManager.get_players()
		if r is Dictionary:
			return r
	return {}


func _gs_has(method_name: String) -> bool:
	return is_inside_tree() and has_node("/root/GameSession") and GameSession.has_method(method_name)


func _notify(text: String) -> void:
	if _gs_has("post_notification"):
		GameSession.post_notification(text)


func _get_cached_state(peer_id: int) -> Dictionary:
	if not _gs_has("get_cached_state"):
		return {}
	var raw = GameSession.get_cached_state(peer_id)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func _add_run_currency(kind: String, amount: int) -> void:
	if _gs_has("add_run_currency"):
		GameSession.add_run_currency(kind, amount)


func _grant_to_peer(peer_id: int, item_id: String, amount: int) -> bool:
	if not _gs_has("grant_item_to_peer"):
		return false
	GameSession.grant_item_to_peer(peer_id, item_id, amount)
	return true


func _get_player_node(peer_id: int) -> Node:
	if not is_inside_tree() or not has_node("/root/GameSession"):
		return null
	var nodes = GameSession.get("player_nodes")
	if nodes is Dictionary:
		var n = (nodes as Dictionary).get(peer_id, null)
		if n != null and is_instance_valid(n) and n is Node:
			return n as Node
	return null


func _is_finite_vec(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


# ---------------------------------------------------------------------------
# Runtime visuals
# ---------------------------------------------------------------------------

func _clear_children() -> void:
	# Note: children are only queue_free()d (not remove_child()d first) to avoid a
	# noisy null-mesh error from Godot's headless dummy renderer.
	for child in get_children():
		if child is Node3D:
			(child as Node3D).visible = false
		child.queue_free()
	_visual_root = null
	_pose_root = null
	_label = null
	_shape = null
	_art_model = null
	_ground_hit = false
	_settle_pending = false


func _rebuild_visuals() -> void:
	_clear_children()
	_built = false
	_build_visuals()
	_request_settle()


func _build_visuals() -> void:
	if _built:
		return
	_built = true
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	var col: Color = Color(0.7, 0.7, 0.72, 1.0)
	if not meta.is_empty():
		var c = meta.get("color", col)
		if c is Color:
			col = c

	# Visual root rests at the node origin (FLOAT_HEIGHT == 0): no floating, no bob, no spin.
	_visual_root = Node3D.new()
	_visual_root.name = "Visuals"
	_visual_root.position = Vector3(0.0, FLOAT_HEIGHT, 0.0)
	add_child(_visual_root)

	# Pickup collider (the node's own Area3D shape): a low ground-level cylinder resting on the
	# floor (top ~0.75 m) so the interact ray hits when looking down at the loot, while standing
	# at eye level does not catch it like the old tall column did.
	var cyl := CylinderShape3D.new()
	cyl.radius = COLLISION_RADIUS
	cyl.height = COLLISION_HEIGHT
	_shape = CollisionShape3D.new()
	_shape.name = "PickupShape"
	_shape.shape = cyl
	_shape.position = Vector3(0.0, COLLISION_HEIGHT * 0.5, 0.0)
	add_child(_shape)

	# Static rest-pose container (no rotation / bob animation - the item lies still on the floor).
	_pose_root = Node3D.new()
	_pose_root.name = "RestPose"
	_visual_root.add_child(_pose_root)

	# Preferred visual: Blender art-pack pickup model (its own baked accents only - this code adds
	# no glow, halo ring, emissive discs or lights). Primitive icon fallback if art is unavailable.
	_art_model = _create_item_art(item_id)
	if _art_model != null:
		_pose_root.add_child(_art_model)
		_apply_rest_pose(_art_model)
	else:
		var body_mat := _make_mat(col, 0.45, 0.15)
		var dark_mat := _make_mat(col.darkened(0.55), 0.55, 0.4)
		var hot_mat := _make_mat(col.lightened(0.14), 0.3, 0.1)
		_build_icon(item_id, body_mat, dark_mat, hot_mat)
		_apply_rest_pose(_pose_root)
	# No floating label / billboard of any kind: the item is just its resting 3D model. Naming
	# comes from the HUD prompt "(E) Pick up X" when the interact ray is aimed at it.


# ---------------------------------------------------------------------------
# Art pack pickup models (dynamic, cached, fail soft)
# ---------------------------------------------------------------------------

static func _art_lib() -> Script:
	if not _art_lib_checked:
		_art_lib_checked = true
		if ResourceLoader.exists(ART_LIBRARY_PATH):
			var res: Resource = load(ART_LIBRARY_PATH)
			if res is Script:
				_art_lib_cache = res as Script
	return _art_lib_cache


func _create_item_art(p_item_id: String) -> Node3D:
	if p_item_id == "":
		return null
	var lib: Script = _art_lib()
	if lib == null:
		return null
	var raw: Variant = lib.item_model(p_item_id)
	if not (raw is Node3D):
		return null
	var model: Node3D = raw as Node3D
	model.position = Vector3.ZERO
	model.rotation = Vector3.ZERO
	model.scale = Vector3.ONE
	return model


## Per-item ground rest pose (see REST_POSES): {"rot": Vector3 (degrees), "size": target longest
## axis in metres}. Unknown ids get a neutral flat-ish default.
func get_rest_pose() -> Dictionary:
	var def: Dictionary = REST_POSES.get(item_id, REST_POSE_DEFAULT) as Dictionary
	return {"rot": def.get("rot", Vector3.ZERO), "size": float(def.get("size", ART_TARGET_MAX_DIM))}


## Puts a pickup model / primitive icon cluster into its ground rest pose: scales it so its
## longest axis matches the per-item `size` (0.26-0.56 m), rotates it to the per-item rest
## rotation (lying flat / upright as appropriate), centres its footprint on the node origin and
## drops it so the lowest vertex sits exactly at y = 0 in the visual-root frame. With the node
## origin resting REST_HEIGHT above the floor, nothing sinks below the floor and models sit at
## ~0.02 m above it.
func _apply_rest_pose(pose: Node3D) -> void:
	if pose == null or not is_instance_valid(pose):
		return
	var def: Dictionary = REST_POSES.get(item_id, REST_POSE_DEFAULT) as Dictionary
	var state: Dictionary = {"has": false, "box": AABB()}
	_collect_art_aabb(pose, pose.transform, state)
	if not bool(state.get("has", false)):
		return
	var box: AABB = state["box"] as AABB
	var max_dim: float = maxf(box.size.x, maxf(box.size.y, box.size.z))
	if max_dim <= 0.001:
		return
	var target: float = float(def.get("size", ART_TARGET_MAX_DIM))
	var s: float = clampf(target / max_dim, ART_MIN_SCALE, ART_MAX_SCALE)
	var center: Vector3 = box.get_center()
	pose.scale = Vector3(s, s, s)
	pose.position = -center * s
	var rot_deg: Vector3 = def.get("rot", Vector3.ZERO) as Vector3
	pose.rotation = rot_deg * (PI / 180.0)
	# Rotated + scaled AABB in the visual-root frame -> centre the footprint, rest the bottom at 0.
	var state2: Dictionary = {"has": false, "box": AABB()}
	_collect_art_aabb(pose, pose.transform, state2)
	if not bool(state2.get("has", false)):
		return
	var rbox: AABB = state2["box"] as AABB
	var rcenter: Vector3 = rbox.get_center()
	pose.position += Vector3(-rcenter.x, -rbox.position.y, -rcenter.z)


## Collects the combined AABB (in the root frame) of every mesh under `node`. `xform` maps
## `node`'s local space into that frame (include the node's own transform).
func _collect_art_aabb(node: Node, xform: Transform3D, state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var local_box: AABB = _mesh_aabb_local(mi.mesh)
			if local_box.size.length_squared() > 0.0:
				var a: AABB = xform * local_box
				if bool(state.get("has", false)):
					state["box"] = (state["box"] as AABB).merge(a)
				else:
					state["box"] = a
					state["has"] = true
	for c in node.get_children():
		if c is Node3D:
			_collect_art_aabb(c, xform * (c as Node3D).transform, state)


## Mesh AABB computed from the vertex arrays (works for imported GLB meshes and primitives, and
## never touches the rendering server - the headless dummy renderer has no mesh there).
func _mesh_aabb_local(mesh: Mesh) -> AABB:
	if mesh == null:
		return AABB()
	var has_box := false
	var box := AABB()
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (verts is PackedVector3Array):
			continue
		for v in (verts as PackedVector3Array):
			if not has_box:
				box = AABB(v, Vector3.ZERO)
				has_box = true
			else:
				box = box.expand(v)
	return box if has_box else AABB()


## World-space bounds of the resting visual (model / primitive icon, excluding the nameplate).
## Read-only diagnostics for tests: bottom sits REST_HEIGHT above the floor, footprint centred.
func get_visual_world_aabb() -> AABB:
	if _pose_root == null or not is_instance_valid(_pose_root) or not is_inside_tree():
		return AABB()
	var state: Dictionary = {"has": false, "box": AABB()}
	# pose_root local -> world
	_collect_art_aabb(_pose_root, _pose_root.global_transform, state)
	if not bool(state.get("has", false)):
		return AABB()
	return state["box"] as AABB


## True when the Blender pickup model is driving the visuals (false = primitive fallback).
func is_using_art_model() -> bool:
	return _art_model != null and is_instance_valid(_art_model)


func get_art_model() -> Node3D:
	return _art_model


func _build_icon(id: String, body_mat: Material, dark_mat: Material, hot_mat: Material) -> void:
	match id:
		"walkie_talkie":
			_add_mesh(_pose_root, _box_mesh(Vector3(0.13, 0.3, 0.085)), Vector3.ZERO, body_mat, Vector3.ZERO, "Handset")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.08, 0.09, 0.03)), Vector3(0.0, 0.07, 0.05), dark_mat, Vector3.ZERO, "Speaker")
			_add_mesh(_pose_root, _cylinder_mesh(0.012, 0.012, 0.2), Vector3(0.045, 0.24, 0.0), dark_mat, Vector3.ZERO, "Antenna")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.05, 0.04, 0.03)), Vector3(-0.02, -0.06, 0.052), hot_mat, Vector3.ZERO, "Led")
		"battery_pack":
			_add_mesh(_pose_root, _cylinder_mesh(0.085, 0.085, 0.25), Vector3.ZERO, body_mat, Vector3.ZERO, "Cell")
			_add_mesh(_pose_root, _cylinder_mesh(0.035, 0.035, 0.05), Vector3(0.0, 0.15, 0.0), dark_mat, Vector3.ZERO, "Terminal")
			_add_mesh(_pose_root, _cylinder_mesh(0.089, 0.089, 0.04), Vector3(0.0, 0.03, 0.0), hot_mat, Vector3.ZERO, "ChargeBand")
		"power_cell":
			_add_mesh(_pose_root, _cylinder_mesh(0.115, 0.115, 0.32), Vector3.ZERO, dark_mat, Vector3.ZERO, "CellCore")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.25, 0.075, 0.25)), Vector3(0.0, 0.09, 0.0), hot_mat, Vector3.ZERO, "StripeA")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.25, 0.075, 0.25)), Vector3(0.0, -0.09, 0.0), hot_mat, Vector3.ZERO, "StripeB")
			_add_mesh(_pose_root, _cylinder_mesh(0.045, 0.045, 0.07), Vector3(0.0, 0.19, 0.0), body_mat, Vector3.ZERO, "Cap")
		"keycard":
			# Flies flat in the XZ plane (yaw only) so the primitive card lies on the floor.
			_add_mesh(_pose_root, _box_mesh(Vector3(0.27, 0.025, 0.18)), Vector3.ZERO, body_mat, Vector3(0.0, deg_to_rad(25.0), 0.0), "Card")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.25, 0.03, 0.045)), Vector3(0.0, 0.0, 0.0), dark_mat, Vector3(0.0, deg_to_rad(25.0), 0.0), "MagneticStripe")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.06, 0.032, 0.06)), Vector3(-0.05, 0.0, 0.03), hot_mat, Vector3(0.0, deg_to_rad(25.0), 0.0), "Chip")
		"stun_baton":
			# Rod lies along the floor (axis in the XZ plane) - low profile, no standing baton.
			_add_mesh(_pose_root, _cylinder_mesh(0.032, 0.032, 0.52), Vector3(0.0, 0.035, 0.0), dark_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "Rod")
			_add_mesh(_pose_root, _cylinder_mesh(0.045, 0.045, 0.15), Vector3(-0.19, 0.035, 0.0), body_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "Grip")
			_add_mesh(_pose_root, _sphere_mesh(0.055), Vector3(0.245, 0.035, 0.0), hot_mat, Vector3.ZERO, "ArcTip")
		"motion_sensor":
			_add_mesh(_pose_root, _box_mesh(Vector3(0.24, 0.16, 0.13)), Vector3.ZERO, dark_mat, Vector3.ZERO, "TrackerBody")
			_add_mesh(_pose_root, _sphere_mesh(0.085), Vector3(0.0, 0.085, 0.0), hot_mat, Vector3.ZERO, "Dome")
			_add_mesh(_pose_root, _cylinder_mesh(0.012, 0.012, 0.16), Vector3(0.085, 0.14, 0.0), body_mat, Vector3.ZERO, "StubAntenna")
		"research_data":
			_add_mesh(_pose_root, _box_mesh(Vector3(0.24, 0.3, 0.035)), Vector3.ZERO, dark_mat, Vector3(0.0, 0.0, 0.0), "Datapad")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.19, 0.22, 0.045)), Vector3(0.0, 0.0, 0.0), body_mat, Vector3.ZERO, "ScreenGlass")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.14, 0.03, 0.055)), Vector3(0.0, 0.055, 0.0), hot_mat, Vector3.ZERO, "DataLineA")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.1, 0.03, 0.055)), Vector3(-0.02, 0.0, 0.0), hot_mat, Vector3.ZERO, "DataLineB")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.13, 0.03, 0.055)), Vector3(0.005, -0.055, 0.0), hot_mat, Vector3.ZERO, "DataLineC")
		"scrap":
			_add_mesh(_pose_root, _box_mesh(Vector3(0.24, 0.12, 0.19)), Vector3(0.0, -0.03, 0.0), body_mat, Vector3(0.0, 0.0, deg_to_rad(12.0)), "PlateA")
			_add_mesh(_pose_root, _box_mesh(Vector3(0.17, 0.11, 0.14)), Vector3(0.05, 0.08, 0.04), dark_mat, Vector3(0.0, deg_to_rad(35.0), deg_to_rad(-22.0)), "PlateB")
			_add_mesh(_pose_root, _cylinder_mesh(0.03, 0.03, 0.28), Vector3(-0.04, 0.09, -0.02), hot_mat, Vector3(0.0, 0.0, deg_to_rad(62.0)), "Pipe")
		_:
			_add_mesh(_pose_root, _box_mesh(Vector3(0.26, 0.26, 0.26)), Vector3.ZERO, body_mat, Vector3.ZERO, "FallbackCube")
			_add_mesh(_pose_root, _sphere_mesh(0.07), Vector3(0.0, 0.2, 0.0), hot_mat, Vector3.ZERO, "FallbackCore")


func _make_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _box_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _sphere_mesh(radius: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	return sm


func _cylinder_mesh(top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = height
	cm.radial_segments = 10
	return cm


func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mi_name: String = "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mi_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
