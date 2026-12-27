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
const FLOAT_HEIGHT := 0.5
const BOB_AMPLITUDE := 0.065
const SPIN_SPEED := 1.35
const COLLISION_RADIUS := 0.45
const COLLISION_HEIGHT := 1.7
const ARC_GRAVITY := 18.0

# Art pack (Blender GLB pickups, ART_DIRECTION §11.1). Loaded dynamically and fails soft:
# when unavailable the procedural primitive icon + halo ring are built instead.
const ART_LIBRARY_PATH := "res://scripts/art/asset_library.gd"
const ART_TARGET_MAX_DIM := 0.46   # longest model axis after legibility scaling (metres)
const ART_MIN_SCALE := 0.9
const ART_MAX_SCALE := 2.2

static var _art_lib_cache: Script = null
static var _art_lib_checked: bool = false

var item_id: String = ""
var count: int = 1

var _meta: Dictionary = {}
var _picked: bool = false
var _built: bool = false
var _visual_root: Node3D = null
var _spinner: Node3D = null
var _label: Label3D = null
var _shape: CollisionShape3D = null
var _art_model: Node3D = null

var _spawn_velocity: Vector3 = Vector3.ZERO
var _has_arc: bool = false
var _arc_offset: Vector3 = Vector3.ZERO
var _anim_time: float = 0.0
var _bob_phase: float = 0.0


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


## Optional launch velocity for dropped items. The visual arcs and settles at the
## item's origin; gameplay collision stays at the node origin.
func set_spawn_velocity(velocity: Vector3) -> void:
	_spawn_velocity = velocity
	_arc_offset = Vector3.ZERO
	_has_arc = velocity.length_squared() > 0.01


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
	_bob_phase = float(absi(hash(str(get_path()))) % 628) * 0.01
	_build_visuals()


func _process(delta: float) -> void:
	if _picked or not _built:
		return
	_anim_time += delta
	_update_visual_transform()


func _physics_process(delta: float) -> void:
	if _picked or not _built:
		return
	if _has_arc:
		_spawn_velocity.y -= ARC_GRAVITY * delta
		_arc_offset += _spawn_velocity * delta
		if _arc_offset.y <= 0.0:
			_arc_offset.y = 0.0
			_has_arc = false
	if _spinner != null:
		_spinner.rotate_y(SPIN_SPEED * delta)


func _update_visual_transform() -> void:
	if _visual_root == null:
		return
	var bob: float = sin(_anim_time * 2.2 + _bob_phase) * BOB_AMPLITUDE
	_visual_root.position = Vector3(_arc_offset.x, FLOAT_HEIGHT + _arc_offset.y + bob, _arc_offset.z)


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
	if _label != null and is_instance_valid(_label):
		_label.visible = false
	queue_free()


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
	_spinner = null
	_label = null
	_shape = null
	_art_model = null


func _rebuild_visuals() -> void:
	_clear_children()
	_built = false
	_build_visuals()
	_update_visual_transform()


func _build_visuals() -> void:
	if _built:
		return
	_built = true
	var meta: Dictionary = _meta if not _meta.is_empty() else ItemDatabase.get_item(item_id)
	var col: Color = Color(0.7, 0.7, 0.72, 1.0)
	var display_name := item_id.capitalize()
	if not meta.is_empty():
		var c = meta.get("color", col)
		if c is Color:
			col = c
		display_name = str(meta.get("name", display_name))

	# Visual root floats / bobs above the node origin.
	_visual_root = Node3D.new()
	_visual_root.name = "Visuals"
	_visual_root.position = Vector3(0.0, FLOAT_HEIGHT, 0.0)
	add_child(_visual_root)

	# Pickup collider (the node's own Area3D shape): a generous column from the floor
	# up past eye level so both looking down at loot and looking straight ahead works.
	var cyl := CylinderShape3D.new()
	cyl.radius = COLLISION_RADIUS
	cyl.height = COLLISION_HEIGHT
	_shape = CollisionShape3D.new()
	_shape.name = "PickupShape"
	_shape.shape = cyl
	_shape.position = Vector3(0.0, COLLISION_HEIGHT * 0.5, 0.0)
	add_child(_shape)

	# Rotating icon cluster.
	_spinner = Node3D.new()
	_spinner.name = "Spinner"
	_visual_root.add_child(_spinner)

	# Preferred visual: Blender art-pack pickup model (origin at the visual centre, carries its
	# own emissive accent). The primitive icon + halo ring are the fallback only.
	_art_model = _create_item_art(item_id)
	if _art_model != null:
		_spinner.add_child(_art_model)
		_fit_art_model(_art_model)
	else:
		var glow_col := col.lightened(0.25)
		var body_mat := _make_mat(col, 0.35, 0.15, glow_col, 0.55)
		var dark_mat := _make_mat(col.darkened(0.55), 0.55, 0.4)
		var hot_mat := _make_mat(glow_col, 0.2, 0.1, glow_col, 1.8)
		_build_icon(item_id, body_mat, dark_mat, hot_mat)

		# Soft halo ring beneath the icon so loot reads in the dark (fallback path only).
		var ring := TorusMesh.new()
		ring.inner_radius = 0.2
		ring.outer_radius = 0.25
		ring.rings = 20
		ring.ring_segments = 6
		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "GlowRing"
		ring_mi.mesh = ring
		ring_mi.material_override = _make_mat(glow_col.darkened(0.5), 0.4, 0.0, glow_col, 1.1)
		ring_mi.position = Vector3(0.0, -0.3, 0.0)
		ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_spinner.add_child(ring_mi)

	# Floating name label.
	_label = Label3D.new()
	_label.name = "ItemLabel"
	var label_text := display_name
	if count > 1 and not bool(meta.get("auto_bank", false)):
		label_text = "%s  x%d" % [display_name, count]
	_label.text = label_text
	_label.font_size = 40
	_label.pixel_size = 0.0036
	_label.modulate = col.lightened(0.4)
	_label.outline_size = 12
	_label.outline_modulate = Color(0.02, 0.03, 0.05, 0.95)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.shaded = false
	_label.no_depth_test = false
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector3(0.0, 0.46, 0.0)
	_visual_root.add_child(_label)

	_anim_time = 0.0
	_update_visual_transform()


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


## Scales the pickup model so its longest axis reads at ~0.46 m and centres it on the spinner
## axis (models are authored at item scale with their origin at the visual centre).
func _fit_art_model(model: Node3D) -> void:
	var state: Dictionary = {"has": false, "box": AABB()}
	_collect_art_aabb(model, Transform3D.IDENTITY, state)
	if not bool(state.get("has", false)):
		return
	var box: AABB = state["box"] as AABB
	var max_dim: float = maxf(box.size.x, maxf(box.size.y, box.size.z))
	if max_dim <= 0.001:
		return
	var s: float = clampf(ART_TARGET_MAX_DIM / max_dim, ART_MIN_SCALE, ART_MAX_SCALE)
	var center: Vector3 = box.get_center()
	model.scale = Vector3(s, s, s)
	model.position = -center * s


func _collect_art_aabb(node: Node, xform: Transform3D, state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var a: AABB = xform * mi.get_aabb()
			if bool(state.get("has", false)):
				state["box"] = (state["box"] as AABB).merge(a)
			else:
				state["box"] = a
				state["has"] = true
	for c in node.get_children():
		if c is Node3D:
			_collect_art_aabb(c, xform * (c as Node3D).transform, state)


## True when the Blender pickup model is driving the visuals (false = primitive fallback).
func is_using_art_model() -> bool:
	return _art_model != null and is_instance_valid(_art_model)


func get_art_model() -> Node3D:
	return _art_model


func _build_icon(id: String, body_mat: Material, dark_mat: Material, hot_mat: Material) -> void:
	match id:
		"flashlight":
			_add_mesh(_spinner, _cylinder_mesh(0.055, 0.055, 0.3), Vector3.ZERO, body_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "LampBody")
			_add_mesh(_spinner, _cylinder_mesh(0.078, 0.05, 0.09), Vector3(0.16, 0.0, 0.0), dark_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "LampHead")
			_add_mesh(_spinner, _box_mesh(Vector3(0.02, 0.085, 0.085)), Vector3(0.208, 0.0, 0.0), hot_mat, Vector3.ZERO, "LampLens")
		"walkie_talkie":
			_add_mesh(_spinner, _box_mesh(Vector3(0.13, 0.3, 0.085)), Vector3.ZERO, body_mat, Vector3.ZERO, "Handset")
			_add_mesh(_spinner, _box_mesh(Vector3(0.08, 0.09, 0.03)), Vector3(0.0, 0.07, 0.05), dark_mat, Vector3.ZERO, "Speaker")
			_add_mesh(_spinner, _cylinder_mesh(0.012, 0.012, 0.2), Vector3(0.045, 0.24, 0.0), dark_mat, Vector3.ZERO, "Antenna")
			_add_mesh(_spinner, _box_mesh(Vector3(0.05, 0.04, 0.03)), Vector3(-0.02, -0.06, 0.052), hot_mat, Vector3.ZERO, "Led")
		"battery_pack":
			_add_mesh(_spinner, _cylinder_mesh(0.085, 0.085, 0.25), Vector3.ZERO, body_mat, Vector3.ZERO, "Cell")
			_add_mesh(_spinner, _cylinder_mesh(0.035, 0.035, 0.05), Vector3(0.0, 0.15, 0.0), dark_mat, Vector3.ZERO, "Terminal")
			_add_mesh(_spinner, _cylinder_mesh(0.089, 0.089, 0.04), Vector3(0.0, 0.03, 0.0), hot_mat, Vector3.ZERO, "ChargeBand")
		"power_cell":
			_add_mesh(_spinner, _cylinder_mesh(0.115, 0.115, 0.32), Vector3.ZERO, dark_mat, Vector3.ZERO, "CellCore")
			_add_mesh(_spinner, _box_mesh(Vector3(0.25, 0.075, 0.25)), Vector3(0.0, 0.09, 0.0), hot_mat, Vector3.ZERO, "StripeA")
			_add_mesh(_spinner, _box_mesh(Vector3(0.25, 0.075, 0.25)), Vector3(0.0, -0.09, 0.0), hot_mat, Vector3.ZERO, "StripeB")
			_add_mesh(_spinner, _cylinder_mesh(0.045, 0.045, 0.07), Vector3(0.0, 0.19, 0.0), body_mat, Vector3.ZERO, "Cap")
		"keycard":
			_add_mesh(_spinner, _box_mesh(Vector3(0.27, 0.025, 0.18)), Vector3.ZERO, body_mat, Vector3(0.0, 0.0, deg_to_rad(25.0)), "Card")
			_add_mesh(_spinner, _box_mesh(Vector3(0.25, 0.03, 0.045)), Vector3(0.0, 0.0, 0.0), dark_mat, Vector3(0.0, 0.0, deg_to_rad(25.0)), "MagneticStripe")
			_add_mesh(_spinner, _box_mesh(Vector3(0.06, 0.032, 0.06)), Vector3(-0.05, 0.0, 0.03), hot_mat, Vector3(0.0, 0.0, deg_to_rad(25.0)), "Chip")
		"stun_baton":
			_add_mesh(_spinner, _cylinder_mesh(0.032, 0.032, 0.52), Vector3.ZERO, dark_mat, Vector3(0.0, 0.0, deg_to_rad(40.0)), "Rod")
			_add_mesh(_spinner, _cylinder_mesh(0.045, 0.045, 0.15), Vector3(-0.150, -0.128, 0.0), body_mat, Vector3(0.0, 0.0, deg_to_rad(40.0)), "Grip")
			_add_mesh(_spinner, _sphere_mesh(0.065), Vector3(0.175, 0.148, 0.0), hot_mat, Vector3.ZERO, "ArcTip")
		"motion_sensor":
			_add_mesh(_spinner, _box_mesh(Vector3(0.24, 0.16, 0.13)), Vector3.ZERO, dark_mat, Vector3.ZERO, "TrackerBody")
			_add_mesh(_spinner, _sphere_mesh(0.085), Vector3(0.0, 0.085, 0.0), hot_mat, Vector3.ZERO, "Dome")
			_add_mesh(_spinner, _cylinder_mesh(0.012, 0.012, 0.16), Vector3(0.085, 0.14, 0.0), body_mat, Vector3.ZERO, "StubAntenna")
		"research_data":
			_add_mesh(_spinner, _box_mesh(Vector3(0.24, 0.3, 0.035)), Vector3.ZERO, dark_mat, Vector3(0.0, 0.0, 0.0), "Datapad")
			_add_mesh(_spinner, _box_mesh(Vector3(0.19, 0.22, 0.045)), Vector3(0.0, 0.0, 0.0), body_mat, Vector3.ZERO, "ScreenGlass")
			_add_mesh(_spinner, _box_mesh(Vector3(0.14, 0.03, 0.055)), Vector3(0.0, 0.055, 0.0), hot_mat, Vector3.ZERO, "DataLineA")
			_add_mesh(_spinner, _box_mesh(Vector3(0.1, 0.03, 0.055)), Vector3(-0.02, 0.0, 0.0), hot_mat, Vector3.ZERO, "DataLineB")
			_add_mesh(_spinner, _box_mesh(Vector3(0.13, 0.03, 0.055)), Vector3(0.005, -0.055, 0.0), hot_mat, Vector3.ZERO, "DataLineC")
		"scrap":
			_add_mesh(_spinner, _box_mesh(Vector3(0.24, 0.12, 0.19)), Vector3(0.0, -0.03, 0.0), body_mat, Vector3(0.0, 0.0, deg_to_rad(12.0)), "PlateA")
			_add_mesh(_spinner, _box_mesh(Vector3(0.17, 0.11, 0.14)), Vector3(0.05, 0.08, 0.04), dark_mat, Vector3(0.0, deg_to_rad(35.0), deg_to_rad(-22.0)), "PlateB")
			_add_mesh(_spinner, _cylinder_mesh(0.03, 0.03, 0.28), Vector3(-0.04, 0.09, -0.02), hot_mat, Vector3(0.0, 0.0, deg_to_rad(62.0)), "Pipe")
		_:
			_add_mesh(_spinner, _box_mesh(Vector3(0.26, 0.26, 0.26)), Vector3.ZERO, body_mat, Vector3.ZERO, "FallbackCube")
			_add_mesh(_spinner, _sphere_mesh(0.07), Vector3(0.0, 0.2, 0.0), hot_mat, Vector3.ZERO, "FallbackCore")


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
