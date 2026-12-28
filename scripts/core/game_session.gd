extends Node
## Echo Descent — central session orchestrator (Lead-owned).
## Owns scene transition, run state, economy, airlock flow, player spawning and UI glue.
## All cross-system wiring passes through this autoload and the contracts in ROADMAP.md.

signal scene_changed(scene_id: String, payload: Dictionary)
signal local_player_spawned(player: Node)
signal players_changed()
signal terminal_requested(terminal_type: String, player: Node)
signal subtitle_shown(speaker_name: String, text: String, duration: float)
signal notification_posted(text: String)
signal economy_changed(research: int, scrap: int)
signal run_upgrades_changed(upgrades: Dictionary)
signal phase_changed(phase: String)
signal airlock_state_changed(state: Dictionary)
signal squad_respawn_changed(state: Dictionary)

const SCENE_PATHS := {
	"main_menu": "res://scenes/main_menu.tscn",
	"hub": "res://scenes/hub.tscn",
	"facility": "res://scenes/facility.tscn",
	"airlock": "res://scenes/airlock.tscn",
}
const PLAYER_SCENE_PATH := "res://scenes/player.tscn"
const HUD_SCRIPT_PATH := "res://scripts/ui/hud.gd"
const HUB_UI_SCRIPT_PATH := "res://scripts/ui/hub_ui.gd"
const AIRLOCK_UI_SCRIPT_PATH := "res://scripts/ui/airlock_ui.gd"
const WORLD_ITEM_SCRIPT_PATH := "res://scripts/items/world_item.gd"

const VENDING_OFFERINGS := [
	{
		"id": "flashlight_overcharge", "name": "Halide Overcharge",
		"desc": "+20% battery capacity and +15% flashlight range per level.",
		"costs": [55, 90], "max_level": 2,
	},
	{
		"id": "suit_plating", "name": "Suit Plating",
		"desc": "+30 maximum health per level. Repairs 30 health to everyone on purchase.",
		"costs": [50, 85], "max_level": 2,
	},
	{
		"id": "runner_serum", "name": "Runner's Serum",
		"desc": "+25 maximum stamina and +20% stamina regeneration per level.",
		"costs": [45, 75], "max_level": 2,
	},
	{
		"id": "med_gel", "name": "Med-Gel Infusion",
		"desc": "Heals every survivor to full health. Repeatable.",
		"costs": [25], "max_level": 0,
	},
	{
		"id": "convert_scrap", "name": "Recycle Scrap",
		"desc": "Convert 5 Scrap into 12 Research Data.",
		"costs": [], "max_level": 0,
	},
]

const DEFAULT_INVENTORY := [
	{"id": "walkie_talkie", "count": 1},
	null,
	null,
	null,
]

# ---- Public session state -------------------------------------------------
var scene_id: String = "main_menu"
var phase: String = "menu"
var run_active: bool = false
var run_seed: int = 0
var floor_depth: int = 0
var active_slot: int = 1
var research_total: int = 0
var scrap_total: int = 0
var run_upgrades: Dictionary = {}
var core_awarded_floor: int = 0
var current_scene_root: Node = null
var local_player: Node = null
var player_nodes: Dictionary = {}
var spawn_transforms: Array = []

# ---- Host-authoritative caches / flow ------------------------------------
var peer_states: Dictionary = {}          # host: peer_id -> {inventory, health, battery, alive}
var pending_player_states: Dictionary = {} # uuid -> {inventory, health, battery}
var airlock_ready: Dictionary = {}        # peer_id -> bool (synced snapshot)
var airlock_countdown: float = -1.0       # seconds, synced snapshot
var airlock_override_used: bool = false

# ---- Emergency squad reboot (all units dead -> respawn) --------------------
## Host-authoritative: when every roster member is dead during an active run, a short
## countdown starts and the whole squad reboots at the scene's spawn ring with a fresh
## default kit, 50 health and 50 battery. Dropped items stay where they fell.
const SQUAD_RESPAWN_HEALTH := 50.0
const SQUAD_RESPAWN_BATTERY := 50.0
const SQUAD_RESPAWN_DEFAULT_DELAY := 5.0
var squad_respawn_delay: float = SQUAD_RESPAWN_DEFAULT_DELAY
var squad_respawn_pending: bool = false
var squad_respawn_remaining: float = 0.0
var squad_respawn_count: int = 0
var _squad_respawn_seq: int = 0
var _squad_respawn_last_bucket: int = -1

# ---- Internal UI / scene plumbing ----------------------------------------
var _players_container: Node = null
var _world_items_container: Node = null
var _hud: Node = null
var _scene_ui: Node = null
var _ui_block_count: int = 0
var _scene_revision: int = 0
var _pending_players_by_peer: Dictionary = {}
var _last_transition_payload: Dictionary = {}
var _queued_notifications: Array[String] = []
var _known_roster_ids: Array = []
var _autosave_token: int = 0
var _drop_counter: int = 0
var _last_countdown_bucket: int = -1
var _ready_for_players: bool = false
var _peer_sync_inflight: Dictionary = {}
var _suppress_connection_closed: bool = false

const INPUT_FALLBACK := {
	"move_forward": [KEY_W],
	"move_back": [KEY_S],
	"move_left": [KEY_A],
	"move_right": [KEY_D],
	"sprint": [KEY_SHIFT],
	"crouch": [KEY_CTRL, KEY_C],
	"flashlight": [KEY_F],
	"interact": [KEY_E],
	"drop_item": [KEY_G],
	"slot_1": [KEY_1],
	"slot_2": [KEY_2],
	"slot_3": [KEY_3],
	"slot_4": [KEY_4],
	"radio_transmit": [KEY_V],
	"pause": [KEY_ESCAPE],
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_input_actions()
	if has_node("/root/NetworkManager"):
		if not NetworkManager.roster_updated.is_connected(_on_roster_updated):
			NetworkManager.roster_updated.connect(_on_roster_updated)
		if not NetworkManager.connection_closed.is_connected(_on_connection_closed):
			NetworkManager.connection_closed.connect(_on_connection_closed)
	_known_roster_ids = NetworkManager.get_players().keys() if has_node("/root/NetworkManager") else []
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _ensure_input_actions() -> void:
	for action in INPUT_FALLBACK.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if InputMap.action_get_events(action).is_empty():
			for key in INPUT_FALLBACK[action]:
				var ev := InputEventKey.new()
				ev.physical_keycode = key
				InputMap.action_add_event(action, ev)
	if not InputMap.has_action("use_item"):
		InputMap.add_action("use_item")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("use_item", mb)


func _process(delta: float) -> void:
	# Emergency squad reboot countdown (host drives; clients receive synced snapshots).
	if squad_respawn_pending and NetworkManager.is_host():
		squad_respawn_remaining = maxf(0.0, squad_respawn_remaining - delta)
		var respawn_bucket := int(ceil(squad_respawn_remaining))
		if respawn_bucket != _squad_respawn_last_bucket:
			_squad_respawn_last_bucket = respawn_bucket
			_broadcast_squad_respawn_state()
			_squad_respawn_emit_state()
		if squad_respawn_remaining <= 0.0:
			_host_squad_respawn()
	if phase != "airlock":
		return
	if not NetworkManager.is_host():
		return
	if airlock_countdown < 0.0:
		return
	airlock_countdown = maxf(0.0, airlock_countdown - delta)
	var bucket := int(ceil(airlock_countdown))
	if bucket != _last_countdown_bucket:
		_last_countdown_bucket = bucket
		_broadcast_airlock_state()
	if airlock_countdown <= 0.0:
		airlock_countdown = -1.0
		_last_countdown_bucket = -1
		host_next_floor()


# ===========================================================================
# Host-side run flow
# ===========================================================================

func host_fresh_lobby(port: int = GameConfig.DEFAULT_PORT) -> bool:
	if not NetworkManager.host_game(port):
		post_notification("Could not host on port %d." % port)
		return false
	_reset_local_run_state()
	_reset_airlock_state()
	_known_roster_ids = NetworkManager.get_players().keys()
	_init_host_peer_states()
	active_slot = 1
	_set_phase("hub")
	_last_transition_payload = {"fresh": true}
	_change_scene_local("hub", {"fresh": true})
	return true


func host_start_descent(seed_override: int = 0) -> bool:
	if not NetworkManager.is_host():
		post_notification("Only the host can start a descent.")
		return false
	if phase != "hub":
		post_notification("Return to the Surface Command Hub before starting a new descent.")
		return false
	var new_seed := seed_override
	if new_seed == 0:
		new_seed = int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_usec()) ^ (randi() & 0x7fffffff)
		if new_seed < 0:
			new_seed = -new_seed
		new_seed = (new_seed % 2000000000) + 1
	run_active = true
	run_seed = new_seed
	floor_depth = 1
	research_total = 0
	scrap_total = 0
	run_upgrades = {}
	core_awarded_floor = 0
	_autosave_token += 1
	_reset_airlock_state()
	pending_player_states = {}
	_pending_players_by_peer.clear()
	_queued_notifications.clear()
	peer_states.clear()
	_init_host_peer_states()
	_emit_economy()
	_emit_upgrades()
	var payload := {
		"seed": run_seed,
		"floor": floor_depth,
		"fresh": true,
		"research": research_total,
		"scrap": scrap_total,
		"upgrades": run_upgrades.duplicate(true),
		"core_awarded_floor": core_awarded_floor,
		"active_slot": active_slot,
	}
	_transition_host("facility", payload)
	return true


func host_load_saved_run(slot: int) -> bool:
	if not NetworkManager.is_host():
		post_notification("Only the host can load a saved run.")
		return false
	if phase != "hub":
		post_notification("Saved runs can only be loaded from the Surface Hub elevator.")
		return false
	var state: Dictionary = SaveManager.load_run(slot)
	if state.is_empty():
		post_notification("Slot %d has no valid saved run." % slot)
		return false
	var restored_seed := int(state.get("seed", 0))
	var restored_floor := int(state.get("floor_depth", 1))
	if restored_seed == 0 or restored_floor < 1:
		post_notification("Slot %d contains an invalid run." % slot)
		return false
	run_active = true
	active_slot = slot
	_autosave_token += 1
	_reset_airlock_state()
	_queued_notifications.clear()
	_apply_restore_to_memory(state)
	var payload := {
		"restore": state.duplicate(true),
		"award": 0,
		"from_facility": false,
		"loaded_slot": slot,
	}
	_transition_host("airlock", payload)
	return true


func facility_request_airlock() -> void:
	if not NetworkManager.is_host() or phase != "facility":
		return
	var restore := _build_run_state_json()
	var award := 20 + 10 * floor_depth
	core_awarded_floor = floor_depth
	restore["core_awarded_floor"] = core_awarded_floor
	var payload := {"restore": restore, "award": award, "from_facility": true}
	_transition_host("airlock", payload)


func host_next_floor() -> void:
	if not NetworkManager.is_host() or phase != "airlock":
		return
	_autosave_token += 1
	floor_depth += 1
	run_seed = _derive_seed(run_seed, floor_depth)
	var restore := _build_run_state_json()
	restore["seed"] = run_seed
	restore["floor_depth"] = floor_depth
	restore["core_awarded_floor"] = core_awarded_floor
	var payload := {
		"seed": run_seed,
		"floor": floor_depth,
		"restore": restore,
		"active_slot": active_slot,
	}
	_reset_airlock_state()
	_transition_host("facility", payload)


func host_force_descent() -> void:
	if not NetworkManager.is_host():
		post_notification("Only the host can override the airlock.")
		return
	if phase != "airlock":
		return
	airlock_override_used = true
	_autosave_token += 1
	airlock_countdown = -1.0
	_last_countdown_bucket = -1
	host_next_floor()


func host_return_to_menu() -> void:
	if not NetworkManager.is_host():
		return
	_autosave_token += 1
	_suppress_connection_closed = true
	NetworkManager.leave_game()
	_known_roster_ids = []
	_reset_local_run_state()
	_set_phase("menu")
	_change_scene_local("main_menu", {})
	_release_connection_closed_suppression()


func client_return_to_menu() -> void:
	_autosave_token += 1
	_suppress_connection_closed = true
	if NetworkManager.is_online():
		NetworkManager.leave_game()
	_known_roster_ids = []
	_reset_local_run_state()
	_set_phase("menu")
	_change_scene_local("main_menu", {})
	_release_connection_closed_suppression()


func _release_connection_closed_suppression() -> void:
	await get_tree().process_frame
	_suppress_connection_closed = false


func request_host_override() -> void:
	if not NetworkManager.is_host():
		post_notification("Only the host can use the override.")
		return
	host_force_descent()


# ===========================================================================
# Airlock ready-check
# ===========================================================================

func request_ready_toggle() -> void:
	if phase != "airlock" or not NetworkManager.is_online():
		return
	var my_id := NetworkManager.get_local_peer_id()
	var desired := not bool(airlock_ready.get(my_id, false))
	if NetworkManager.is_host():
		_host_set_ready(my_id, desired)
	else:
		rpc_id(1, "_rpc_req_ready", desired)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_ready(ready: bool) -> void:
	if not NetworkManager.is_host() or phase != "airlock":
		return
	var sender := multiplayer.get_remote_sender_id()
	_host_set_ready(sender, ready)


func _host_set_ready(peer_id: int, ready: bool) -> void:
	if not NetworkManager.is_host() or phase != "airlock":
		return
	var roster := NetworkManager.get_players()
	if not roster.has(peer_id):
		return
	airlock_ready[peer_id] = ready
	_after_airlock_ready_change()


func _after_airlock_ready_change() -> void:
	if not NetworkManager.is_host() or phase != "airlock":
		return
	if _all_peers_ready():
		if airlock_countdown < 0.0:
			airlock_countdown = 3.0
			_last_countdown_bucket = 3
	else:
		airlock_countdown = -1.0
		_last_countdown_bucket = -1
	_broadcast_airlock_state()
	_schedule_autosave()


func _all_peers_ready() -> bool:
	var roster := NetworkManager.get_players()
	if roster.is_empty():
		return false
	for pid in roster.keys():
		if not bool(airlock_ready.get(pid, false)):
			return false
	return true


func get_airlock_status() -> Dictionary:
	var roster := NetworkManager.get_players()
	var ready_copy: Dictionary = {}
	var ready_count := 0
	for pid in roster.keys():
		var r := bool(airlock_ready.get(pid, false))
		ready_copy[pid] = r
		if r:
			ready_count += 1
	return {
		"ready": ready_copy,
		"ready_count": ready_count,
		"total": roster.size(),
		"countdown": maxf(0.0, airlock_countdown),
		"override": airlock_override_used,
		"all_ready": ready_count == roster.size() and roster.size() > 0,
	}


func is_local_ready() -> bool:
	var my_id := NetworkManager.get_local_peer_id()
	return bool(airlock_ready.get(my_id, false))


func _broadcast_airlock_state() -> void:
	if not NetworkManager.is_host():
		return
	var state := get_airlock_status()
	_apply_airlock_state(state)
	rpc("_rpc_airlock_state", state)


@rpc("authority", "call_remote", "reliable")
func _rpc_airlock_state(state: Dictionary) -> void:
	_apply_airlock_state(state)


func _apply_airlock_state(state: Dictionary) -> void:
	airlock_ready = state.get("ready", {}).duplicate(true)
	airlock_countdown = float(state.get("countdown", -1.0))
	if airlock_countdown <= 0.0:
		airlock_countdown = -1.0
	airlock_override_used = bool(state.get("override", false))
	airlock_state_changed.emit(get_airlock_status())


func _reset_airlock_state() -> void:
	airlock_ready.clear()
	airlock_countdown = -1.0
	airlock_override_used = false
	_last_countdown_bucket = -1


# ===========================================================================
# Economy, vending and upgrades
# ===========================================================================

func add_run_currency(kind: String, amount: int) -> void:
	if amount <= 0:
		return
	if NetworkManager.is_host():
		_host_add_currency(kind, amount)
	elif NetworkManager.is_online():
		rpc_id(1, "_rpc_req_add_currency", kind, amount)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_add_currency(kind: String, amount: int) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.get_players().has(sender):
		return
	_host_add_currency(kind, clampi(amount, 1, 500))


func _host_add_currency(kind: String, amount: int) -> void:
	if kind == "research":
		research_total += amount
	elif kind == "scrap":
		scrap_total += amount
	else:
		return
	_broadcast_economy()
	_schedule_autosave()


func _emit_economy() -> void:
	economy_changed.emit(research_total, scrap_total)


func _emit_upgrades() -> void:
	run_upgrades_changed.emit(run_upgrades.duplicate(true))


func _apply_economy(upgrades: Dictionary, research: int, scrap: int) -> void:
	run_upgrades = upgrades.duplicate(true)
	research_total = maxi(0, research)
	scrap_total = maxi(0, scrap)
	_emit_economy()
	_emit_upgrades()


func _broadcast_economy() -> void:
	if not NetworkManager.is_host():
		return
	_emit_economy()
	_emit_upgrades()
	rpc("_rpc_run_economy", run_upgrades, research_total, scrap_total)


@rpc("authority", "call_remote", "reliable")
func _rpc_run_economy(upgrades: Dictionary, research: int, scrap: int) -> void:
	_apply_economy(upgrades, research, scrap)


func get_upgrade_bonuses() -> Dictionary:
	var overcharge := int(run_upgrades.get("flashlight_overcharge", 0))
	var plating := int(run_upgrades.get("suit_plating", 0))
	var serum := int(run_upgrades.get("runner_serum", 0))
	return {
		"max_health_add": 30.0 * plating,
		"max_stamina_add": 25.0 * serum,
		"stamina_regen_mult": 1.0 + 0.2 * serum,
		"battery_mult": 1.0 + 0.2 * overcharge,
		"flashlight_range_mult": 1.0 + 0.15 * overcharge,
	}


func get_vending_offerings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in VENDING_OFFERINGS:
		var id := str(entry["id"])
		var level := int(run_upgrades.get(id, 0))
		var max_level := int(entry["max_level"])
		var item := {
			"id": id,
			"name": str(entry["name"]),
			"desc": str(entry["desc"]),
			"level": level,
			"max_level": max_level,
			"is_heal": id == "med_gel",
			"is_convert": id == "convert_scrap",
			"cost": 0,
			"cost_kind": "research",
			"maxed": false,
			"available": false,
		}
		if id == "convert_scrap":
			item["cost"] = 5
			item["cost_kind"] = "scrap"
			item["available"] = scrap_total >= 5
		elif id == "med_gel":
			item["cost"] = 25
			item["available"] = research_total >= 25
		else:
			if level >= max_level:
				item["maxed"] = true
				item["available"] = false
				var costs: Array = entry["costs"]
				item["cost"] = int(costs[costs.size() - 1])
			else:
				var costs2: Array = entry["costs"]
				var next_cost := int(costs2[level])
				item["cost"] = next_cost
				item["available"] = research_total >= next_cost
		out.append(item)
	return out


func request_purchase(offer_id: String) -> void:
	if NetworkManager.is_host():
		_host_purchase(offer_id, NetworkManager.get_local_peer_id())
	elif NetworkManager.is_online():
		rpc_id(1, "_rpc_req_purchase", offer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_purchase(offer_id: String) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.get_players().has(sender):
		return
	_host_purchase(offer_id, sender)


func _find_offering(offer_id: String) -> Dictionary:
	for entry in VENDING_OFFERINGS:
		if str(entry["id"]) == offer_id:
			return entry
	return {}


func _host_purchase(offer_id: String, requester_peer: int) -> void:
	if not NetworkManager.is_host():
		return
	var entry := _find_offering(offer_id)
	if entry.is_empty():
		_notify_peer(requester_peer, "Unknown vending option.")
		return
	if offer_id == "convert_scrap":
		if scrap_total < 5:
			_notify_peer(requester_peer, "Recycle Scrap needs 5 Scrap.")
			return
		var new_upgrades := run_upgrades.duplicate(true)
		_apply_economy(new_upgrades, research_total + 12, scrap_total - 5)
		_broadcast_economy()
		_schedule_autosave()
		return
	if offer_id == "med_gel":
		if research_total < 25:
			_notify_peer(requester_peer, "Not enough Research Data for Med-Gel Infusion.")
			return
		var same_upgrades := run_upgrades.duplicate(true)
		_apply_economy(same_upgrades, research_total - 25, scrap_total)
		_broadcast_economy()
		_apply_heal_all(9999.0)
		_schedule_autosave()
		return
	var level := int(run_upgrades.get(offer_id, 0))
	var max_level := int(entry.get("max_level", 0))
	if level >= max_level:
		_notify_peer(requester_peer, "Already at maximum level.")
		return
	var costs: Array = entry.get("costs", [])
	if level >= costs.size():
		return
	var cost := int(costs[level])
	if research_total < cost:
		_notify_peer(requester_peer, "Not enough Research Data.")
		return
	var updates := run_upgrades.duplicate(true)
	updates[offer_id] = level + 1
	_apply_economy(updates, research_total - cost, scrap_total)
	_broadcast_economy()
	if offer_id == "suit_plating":
		_apply_heal_all(30.0)
	notify_all("%s upgraded to level %d." % [str(entry["name"]), level + 1])
	_schedule_autosave()


func _notify_peer(peer_id: int, text: String) -> void:
	if peer_id == NetworkManager.get_local_peer_id():
		post_notification(text)
		return
	if NetworkManager.is_host():
		rpc_id(peer_id, "_rpc_notify", text)


func _apply_heal_all(amount: float) -> void:
	if not NetworkManager.is_host():
		return
	_heal_local_player(amount)
	rpc("_rpc_heal_all", amount)


@rpc("authority", "call_remote", "reliable")
func _rpc_heal_all(amount: float) -> void:
	_heal_local_player(amount)


func _heal_local_player(amount: float) -> void:
	if local_player != null and is_instance_valid(local_player) and local_player.has_method("heal_local"):
		local_player.heal_local(amount)


# ===========================================================================
# Player state plumbing / drops / grants
# ===========================================================================

func _default_peer_state() -> Dictionary:
	return {
		"inventory": DEFAULT_INVENTORY.duplicate(true),
		"health": 100.0,
		"battery": 100.0,
		"alive": true,
		"walkie_on": false,
		"walkie_charge": 100.0,
	}


func report_walkie_state(walkie_on: bool, walkie_charge: float) -> void:
	if not NetworkManager.is_online():
		return
	var powered: bool = bool(walkie_on)
	var charge: float = clampf(walkie_charge, 0.0, 100.0)
	if NetworkManager.is_host():
		var my_id := NetworkManager.get_local_peer_id()
		var state: Dictionary = peer_states.get(my_id, _default_peer_state())
		state["walkie_on"] = powered
		state["walkie_charge"] = charge
		peer_states[my_id] = state
	else:
		rpc_id(1, "_rpc_report_walkie_state", powered, charge)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_walkie_state(walkie_on: bool, walkie_charge: float) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.get_players().has(sender):
		return
	var state: Dictionary = peer_states.get(sender, _default_peer_state())
	state["walkie_on"] = bool(walkie_on)
	state["walkie_charge"] = clampf(walkie_charge, 0.0, 100.0)
	peer_states[sender] = state


func _init_host_peer_states() -> void:
	if not NetworkManager.is_host():
		return
	var roster := NetworkManager.get_players()
	for pid in roster.keys():
		if not peer_states.has(pid):
			peer_states[pid] = _default_peer_state()
	for pid in peer_states.keys():
		if not roster.has(pid):
			peer_states.erase(pid)


func report_player_state(inv: Array, health: float, battery: float) -> void:
	if not NetworkManager.is_online():
		return
	if NetworkManager.is_host():
		var my_id := NetworkManager.get_local_peer_id()
		var state: Dictionary = peer_states.get(my_id, _default_peer_state())
		state["inventory"] = inv.duplicate(true)
		state["health"] = clampf(health, 0.0, 1000.0)
		state["battery"] = clampf(battery, 0.0, 1000.0)
		state["alive"] = bool(state.get("alive", true))
		peer_states[my_id] = state
	else:
		rpc_id(1, "_rpc_report_player_state", inv, health, battery)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_player_state(inv: Array, health: float, battery: float) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.get_players().has(sender):
		return
	var state: Dictionary = peer_states.get(sender, _default_peer_state())
	state["inventory"] = inv.duplicate(true)
	state["health"] = clampf(health, 0.0, 1000.0)
	state["battery"] = clampf(battery, 0.0, 1000.0)
	state["alive"] = bool(state.get("alive", true))
	peer_states[sender] = state


func report_local_alive(alive: bool) -> void:
	if not NetworkManager.is_online():
		return
	if NetworkManager.is_host():
		_host_set_peer_alive(NetworkManager.get_local_peer_id(), alive)
	else:
		rpc_id(1, "_rpc_report_alive", alive)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_alive(alive: bool) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if NetworkManager.get_players().has(sender):
		_host_set_peer_alive(sender, alive)


func _host_set_peer_alive(peer_id: int, alive: bool) -> void:
	var state: Dictionary = peer_states.get(peer_id, _default_peer_state())
	state["alive"] = alive
	if not alive:
		state["health"] = 0.0
	peer_states[peer_id] = state
	NetworkManager.set_player_alive(peer_id, alive)
	if phase == "airlock":
		# A dead player cannot hold up the airlock; re-evaluate readiness totals.
		_after_airlock_ready_change()
	if NetworkManager.is_host():
		_host_check_squad_wipe()


# ===========================================================================
# Emergency squad reboot (all units dead -> respawn)
# ===========================================================================

## Snapshot for HUD / tests.
func get_squad_respawn_state() -> Dictionary:
	return {
		"pending": squad_respawn_pending,
		"remaining": squad_respawn_remaining,
		"seconds": int(ceil(maxf(0.0, squad_respawn_remaining))) if squad_respawn_pending else 0,
		"count": squad_respawn_count,
		"seq": _squad_respawn_seq,
		"delay": squad_respawn_delay,
	}


## Pure helper: true when the roster is non-empty and every registered player is dead.
static func roster_all_dead(roster: Dictionary) -> bool:
	if roster.is_empty():
		return false
	for pid in roster.keys():
		var info_v: Variant = roster[pid]
		if info_v is Dictionary and bool((info_v as Dictionary).get("alive", true)):
			return false
	return true


func _host_all_players_dead() -> bool:
	if not NetworkManager.is_host():
		return false
	return roster_all_dead(NetworkManager.get_players())


## Host: start / cancel / finish the all-dead squad reboot. Called whenever a peer's alive
## state changes, the roster changes, or the countdown expires.
func _host_check_squad_wipe() -> void:
	if not NetworkManager.is_host():
		return
	var all_dead: bool = _host_all_players_dead()
	if all_dead and not squad_respawn_pending and run_active and scene_id in ["facility", "airlock", "hub"]:
		_host_start_squad_respawn_countdown()
	elif not all_dead and squad_respawn_pending:
		_host_cancel_squad_respawn()


func _host_start_squad_respawn_countdown() -> void:
	squad_respawn_pending = true
	squad_respawn_remaining = maxf(0.1, squad_respawn_delay)
	_squad_respawn_seq += 1
	_squad_respawn_last_bucket = int(ceil(squad_respawn_remaining))
	_broadcast_squad_respawn_state()
	_squad_respawn_emit_state()
	notify_all("ALL UNITS DOWN — EMERGENCY REBOOT IN %d s" % int(ceil(squad_respawn_remaining)))


func _host_cancel_squad_respawn() -> void:
	if not squad_respawn_pending:
		return
	squad_respawn_pending = false
	squad_respawn_remaining = 0.0
	_squad_respawn_seq += 1
	_squad_respawn_last_bucket = -1
	_broadcast_squad_respawn_state()
	_squad_respawn_emit_state()


func _squad_respawn_emit_state() -> void:
	squad_respawn_changed.emit(get_squad_respawn_state())


func _broadcast_squad_respawn_state() -> void:
	if not NetworkManager.is_host():
		return
	rpc("_rpc_squad_respawn_state", squad_respawn_pending, squad_respawn_remaining, _squad_respawn_seq)


@rpc("authority", "call_remote", "reliable")
func _rpc_squad_respawn_state(pending: bool, remaining: float, seq: int) -> void:
	if NetworkManager.is_host():
		return
	if seq < _squad_respawn_seq:
		return
	_squad_respawn_seq = seq
	squad_respawn_pending = pending
	squad_respawn_remaining = maxf(0.0, remaining) if pending else 0.0
	_squad_respawn_emit_state()


## Host: revive every registered player at the spawn ring with a fresh chassis. Items they
## dropped on death stay where they fell; host peer cache is reset for saves / late joins.
func _host_squad_respawn() -> void:
	if not NetworkManager.is_host() or not squad_respawn_pending:
		return
	if not _host_all_players_dead() or not run_active or scene_id not in ["facility", "airlock", "hub"]:
		_host_cancel_squad_respawn()
		return
	squad_respawn_pending = false
	squad_respawn_remaining = 0.0
	squad_respawn_count += 1
	_squad_respawn_seq += 1
	_squad_respawn_last_bucket = -1
	var roster: Dictionary = NetworkManager.get_players()
	var sorted_ids: Array = roster.keys()
	sorted_ids.sort()
	var spawns: Dictionary = {}
	var spawn_count: int = spawn_transforms.size()
	for i in sorted_ids.size():
		var pid: int = int(sorted_ids[i])
		var xf: Transform3D = Transform3D.IDENTITY
		if spawn_count > 0:
			xf = spawn_transforms[i % spawn_count]
		spawns[pid] = xf
		var st: Dictionary = (peer_states.get(pid, _default_peer_state()) as Dictionary).duplicate(true)
		st["alive"] = true
		st["health"] = SQUAD_RESPAWN_HEALTH
		st["battery"] = SQUAD_RESPAWN_BATTERY
		st["inventory"] = DEFAULT_INVENTORY.duplicate(true)
		st["walkie_on"] = false
		st["walkie_charge"] = 100.0
		peer_states[pid] = st
	NetworkManager.set_all_players_alive(true)
	var restore: Dictionary = {
		"inventory": DEFAULT_INVENTORY.duplicate(true),
		"health": SQUAD_RESPAWN_HEALTH,
		"battery": SQUAD_RESPAWN_BATTERY,
		"walkie_charge": 100.0,
		"walkie_on": false,
	}
	_broadcast_squad_respawn_state()
	_squad_respawn_emit_state()
	_apply_squad_respawn_local(spawns, restore)
	rpc("_rpc_squad_respawn", spawns, restore)
	notify_all("EMERGENCY REBOOT COMPLETE — CHASSIS RESTORED")


@rpc("authority", "call_remote", "reliable")
func _rpc_squad_respawn(spawns: Dictionary, restore: Dictionary) -> void:
	if NetworkManager.is_host():
		return
	_squad_respawn_emit_state()
	_apply_squad_respawn_local(spawns, restore)


func _apply_squad_respawn_local(spawns: Dictionary, restore: Dictionary) -> void:
	var local_id: int = NetworkManager.get_local_peer_id()
	var spawn_xf: Transform3D = Transform3D.IDENTITY
	var has_spawn: bool = false
	if spawns.has(local_id):
		var sv: Variant = spawns[local_id]
		if sv is Transform3D:
			spawn_xf = sv as Transform3D
			has_spawn = true
	if local_player == null or not is_instance_valid(local_player):
		return
	if not local_player.has_method("respawn_from_squad"):
		return
	if not has_spawn and spawn_transforms.size() > 0:
		spawn_xf = spawn_transforms[0]
	local_player.call("respawn_from_squad", spawn_xf, restore.duplicate(true))


func _reset_squad_respawn_state() -> void:
	squad_respawn_pending = false
	squad_respawn_remaining = 0.0
	_squad_respawn_last_bucket = -1


func get_cached_state(peer_id: int) -> Dictionary:
	return peer_states.get(peer_id, {}).duplicate(true)


func grant_item_to_peer(peer_id: int, item_id: String, count: int = 1) -> void:
	if not NetworkManager.is_host():
		return
	var target: Node = player_nodes.get(peer_id, null)
	if target == null or not is_instance_valid(target):
		return
	if target.has_method("grant_item_from_host"):
		target.grant_item_from_host(item_id, count)


func _inventory_for_peer(peer_id: int) -> Array:
	var st: Dictionary = peer_states.get(peer_id, {})
	var inv = st.get("inventory", null)
	if inv is Array and not (inv as Array).is_empty():
		return (inv as Array).duplicate(true)
	if peer_id == NetworkManager.get_local_peer_id() and local_player != null and is_instance_valid(local_player):
		var local_inv = local_player.get("inventory")
		if local_inv != null and local_inv.has_method("to_array"):
			return local_inv.to_array()
	return DEFAULT_INVENTORY.duplicate(true)


func _build_run_state_json() -> Dictionary:
	var roster := NetworkManager.get_players()
	var players := {}
	for pid in roster.keys():
		var info: Dictionary = roster[pid]
		var uuid := str(info.get("uuid", "unknown_%d" % pid))
		var st: Dictionary = peer_states.get(pid, {})
		var health := float(st.get("health", 50.0))
		if health < 50.0:
			health = 50.0
		var battery := clampf(float(st.get("battery", 100.0)), 0.0, 1000.0)
		var inv := _inventory_for_peer(pid)
		if _inventory_is_empty(inv):
			# Survivors who died and lost everything receive an emergency kit at the Airlock.
			inv = DEFAULT_INVENTORY.duplicate(true)
		players[uuid] = {
			"peer_id": pid,
			"name": str(info.get("name", "Operator")),
			"inventory": _json_safe(inv),
			"health": health,
			"battery": battery,
			"walkie_on": bool(st.get("walkie_on", false)),
			"walkie_charge": clampf(float(st.get("walkie_charge", 100.0)), 0.0, 100.0),
		}
	return {
		"version": 1,
		"seed": run_seed,
		"floor_depth": floor_depth,
		"active_slot": active_slot,
		"research": research_total,
		"scrap": scrap_total,
		"upgrades": run_upgrades.duplicate(true),
		"core_awarded_floor": core_awarded_floor,
		"saved_at": Time.get_datetime_string_from_system(true),
		"players": players,
	}


func _inventory_is_empty(inv: Array) -> bool:
	for slot in inv:
		if slot is Dictionary and not (slot as Dictionary).is_empty():
			var cnt := int((slot as Dictionary).get("count", 0))
			if cnt > 0:
				return false
	return true


func _json_safe(value: Variant) -> Variant:
	var text := JSON.stringify(value)
	var parsed = JSON.parse_string(text)
	if parsed == null:
		return value
	return parsed


func _schedule_autosave() -> void:
	if not NetworkManager.is_host():
		return
	if scene_id != "airlock" or phase != "airlock":
		return
	_autosave_token += 1
	var token := _autosave_token
	await get_tree().create_timer(0.8).timeout
	if token != _autosave_token:
		return
	if not NetworkManager.is_host() or scene_id != "airlock" or phase != "airlock":
		return
	var state := _build_run_state_json()
	var ok := SaveManager.save_run(active_slot, state)
	if not ok:
		post_notification("Warning: autosave to slot %d failed." % active_slot)


func request_drop_item(item_id: String, count: int, drop_position: Vector3) -> void:
	if item_id == "" or count <= 0:
		return
	if NetworkManager.is_host():
		host_spawn_world_item(item_id, count, drop_position)
	elif NetworkManager.is_online():
		rpc_id(1, "_rpc_req_drop", item_id, count, drop_position)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_drop(item_id: String, count: int, drop_position: Vector3) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	var roster := NetworkManager.get_players()
	if not roster.has(sender):
		return
	var st: Dictionary = peer_states.get(sender, {})
	if not bool(st.get("alive", true)):
		return
	var pos := drop_position
	var sender_node: Node = player_nodes.get(sender, null)
	if sender_node != null and is_instance_valid(sender_node) and sender_node is Node3D:
		var origin: Vector3 = (sender_node as Node3D).global_position
		if origin.distance_to(pos) > 6.0:
			pos = origin + Vector3(0.0, 0.5, 0.0)
	host_spawn_world_item(item_id, clampi(count, 1, 10), Vector3(pos.x, maxf(pos.y, 0.35), pos.z))


func host_spawn_world_item(item_id: String, count: int, position: Vector3, initial_velocity: Vector3 = Vector3.ZERO, drop_id: String = "") -> void:
	if not NetworkManager.is_host():
		return
	var id := drop_id
	if id == "":
		_drop_counter += 1
		id = "%d_%d_%d" % [Time.get_ticks_msec(), NetworkManager.get_local_peer_id(), _drop_counter]
	_create_dropped_item(id, item_id, count, position, initial_velocity)
	rpc("_rpc_spawn_world_item", id, item_id, count, position, initial_velocity)


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_world_item(drop_id: String, item_id: String, count: int, position: Vector3, initial_velocity: Vector3) -> void:
	_create_dropped_item(drop_id, item_id, count, position, initial_velocity)


func _create_dropped_item(drop_id: String, item_id: String, count: int, position: Vector3, initial_velocity: Vector3) -> void:
	if _world_items_container == null or not is_instance_valid(_world_items_container):
		return
	if not ResourceLoader.exists(WORLD_ITEM_SCRIPT_PATH):
		return
	var script: Script = load(WORLD_ITEM_SCRIPT_PATH)
	if script == null:
		return
	var wi = script.new()
	if wi == null:
		return
	wi.name = "drop_" + drop_id
	if wi.has_method("setup"):
		wi.setup(item_id, count)
	if wi.has_method("set_spawn_velocity"):
		wi.set_spawn_velocity(initial_velocity)
	if wi.has_method("set_multiplayer_authority"):
		wi.set_multiplayer_authority(1)
	_world_items_container.add_child(wi)
	if wi is Node3D:
		(wi as Node3D).position = position


# ===========================================================================
# Scene transitions / registration
# ===========================================================================

func _set_phase(new_phase: String) -> void:
	if phase == new_phase:
		return
	phase = new_phase
	phase_changed.emit(phase)


func _transition_host(target: String, payload: Dictionary) -> void:
	if not NetworkManager.is_host():
		return
	_autosave_token += 1
	_change_scene_local(target, payload)
	for pid in NetworkManager.get_players().keys():
		if int(pid) == 1:
			continue
		rpc_id(int(pid), "_rpc_go_scene", target, payload)


@rpc("authority", "call_remote", "reliable")
func _rpc_go_scene(target: String, payload: Dictionary) -> void:
	_change_scene_local(target, payload)


func _change_scene_local(target: String, payload: Dictionary) -> void:
	if not SCENE_PATHS.has(target):
		push_error("GameSession: unknown scene '%s'" % target)
		return
	_scene_revision += 1
	var rev := _scene_revision
	_autosave_token += 1
	_cleanup_overlays()
	_ready_for_players = false
	player_nodes.clear()
	local_player = null
	_players_container = null
	_world_items_container = null
	_ui_block_count = 0
	_queued_notifications.clear()
	_reset_squad_respawn_state()
	_last_transition_payload = payload.duplicate(true)
	_apply_scene_payload_local(target, payload)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	var err := get_tree().change_scene_to_file(str(SCENE_PATHS[target]))
	if err != OK:
		push_error("GameSession: failed to load scene '%s' (%d)" % [target, err])
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if rev != _scene_revision:
		return
	if phase == "airlock":
		# Every peer flushes locally harvested voice clips for Airlock batch transcription.
		if has_node("/root/VoicePool") and VoicePool.has_method("begin_airlock_harvest"):
			VoicePool.begin_airlock_harvest()
	if phase == "airlock" and NetworkManager.is_host():
		_broadcast_airlock_state()
		_after_airlock_ready_change_on_enter()
		_schedule_autosave()
	_queue_scene_directive()
	for _i in _queued_notifications.size():
		post_notification(_queued_notifications[_i])
	_queued_notifications.clear()
	scene_changed.emit(scene_id, payload.duplicate(true))


func _queue_scene_directive() -> void:
	# Surface Command feeds direct instructions to each autonomous recon unit's screen.
	var callsign := str(NetworkManager.get_local_info().get("name", "Recon Unit"))
	match phase:
		"hub":
			_queued_notifications.append("SURFACE COMMAND: Recon unit %s online. Prepare at the terminals, then descend." % callsign)
		"facility":
			var required := clampi(2 + floor_depth / 2, 2, 4)
			if current_scene_root != null and is_instance_valid(current_scene_root):
				var req_v: Variant = current_scene_root.get("power_cells_required")
				if req_v is int or req_v is float:
					required = int(req_v)
			_queued_notifications.append("SURFACE COMMAND: Recover %d Power Cells, sync both consoles, and reach the Airlock. Transmit all findings before unit loss." % required)
		"airlock":
			_queued_notifications.append("SURFACE COMMAND: Telemetry received. Re-arm, resupply, and await the next directive.")


func _after_airlock_ready_change_on_enter() -> void:
	if not NetworkManager.is_host() or phase != "airlock":
		return
	airlock_countdown = -1.0
	_last_countdown_bucket = -1
	_broadcast_airlock_state()


func _apply_scene_payload_local(target: String, payload: Dictionary) -> void:
	match target:
		"main_menu":
			scene_id = "main_menu"
			run_active = false
			_reset_local_run_state()
			_set_phase("menu")
			current_scene_root = null
		"hub":
			scene_id = "hub"
			run_active = false
			current_scene_root = null
			if bool(payload.get("fresh", false)):
				_reset_local_run_state()
			else:
				pending_player_states = {}
				_pending_players_by_peer.clear()
			if NetworkManager.is_host():
				if bool(payload.get("fresh", false)):
					_init_host_peer_states()
				else:
					_ensure_host_peer_states_for_roster()
			_reset_airlock_state()
			_set_phase("hub")
		"facility":
			scene_id = "facility"
			run_active = true
			current_scene_root = null
			if payload.has("active_slot"):
				active_slot = int(payload["active_slot"])
			if bool(payload.get("fresh", false)):
				run_seed = int(payload.get("seed", run_seed))
				floor_depth = int(payload.get("floor", 1))
				_apply_economy(payload.get("upgrades", {}), int(payload.get("research", 0)), int(payload.get("scrap", 0)))
				core_awarded_floor = int(payload.get("core_awarded_floor", 0))
				pending_player_states = {}
				_pending_players_by_peer.clear()
				if NetworkManager.is_host():
					_init_host_peer_states()
			else:
				run_seed = int(payload.get("seed", run_seed))
				floor_depth = int(payload.get("floor", floor_depth))
				if payload.has("restore"):
					_apply_restore_payload(payload["restore"])
				elif NetworkManager.is_host():
					_ensure_host_peer_states_for_roster()
			_reset_airlock_state()
			_set_phase("facility")
		"airlock":
			scene_id = "airlock"
			run_active = true
			current_scene_root = null
			if payload.has("active_slot") and not payload.has("restore"):
				active_slot = int(payload["active_slot"])
			if payload.has("restore"):
				_apply_restore_payload(payload["restore"])
			elif NetworkManager.is_host():
				_ensure_host_peer_states_for_roster()
			if bool(payload.get("from_facility", false)):
				var award := int(payload.get("award", 0))
				core_awarded_floor = maxi(core_awarded_floor, floor_depth)
				if award > 0:
					NetworkManager.add_core_data(award)
					_queued_notifications.append("Core Data extracted: +%d" % award)
				if NetworkManager.is_host():
					for pid in NetworkManager.get_players().keys():
						NetworkManager.set_player_alive(int(pid), true)
						if peer_states.has(pid):
							peer_states[pid]["alive"] = true
							peer_states[pid]["health"] = maxf(50.0, float(peer_states[pid].get("health", 50.0)))
			_reset_airlock_state()
			if NetworkManager.is_host():
				_ensure_host_peer_states_for_roster()
				for pid in NetworkManager.get_players().keys():
					airlock_ready[int(pid)] = false
			_set_phase("airlock")


func _ensure_host_peer_states_for_roster() -> void:
	if not NetworkManager.is_host():
		return
	var roster := NetworkManager.get_players()
	for pid in roster.keys():
		if not peer_states.has(pid):
			peer_states[pid] = _default_peer_state()
	for pid in peer_states.keys():
		if not roster.has(pid):
			peer_states.erase(pid)


func _apply_restore_to_memory(restore: Dictionary) -> void:
	if restore.is_empty():
		return
	if restore.has("seed"):
		run_seed = int(restore["seed"])
	if restore.has("floor_depth"):
		floor_depth = int(restore["floor_depth"])
	if restore.has("research"):
		research_total = maxi(0, int(restore["research"]))
	if restore.has("scrap"):
		scrap_total = maxi(0, int(restore["scrap"]))
	if restore.has("upgrades"):
		var up = restore["upgrades"]
		run_upgrades = (up as Dictionary).duplicate(true) if up is Dictionary else {}
	if restore.has("core_awarded_floor"):
		core_awarded_floor = int(restore["core_awarded_floor"])
	if restore.has("active_slot") and bool(restore.has("saved_at")):
		active_slot = int(restore["active_slot"])
	pending_player_states = {}
	var states = restore.get("players", {})
	if states is Dictionary:
		for uuid in states.keys():
			var st = states[uuid]
			if st is Dictionary:
				pending_player_states[str(uuid)] = (st as Dictionary).duplicate(true)
	_pending_players_by_peer.clear()
	var roster := NetworkManager.get_players()
	for pid in roster.keys():
		var info: Dictionary = roster[pid]
		var uuid := str(info.get("uuid", ""))
		if pending_player_states.has(uuid):
			_pending_players_by_peer[int(pid)] = pending_player_states[uuid].duplicate(true)
		if NetworkManager.is_host():
			var default_state := _default_peer_state()
			var st2: Dictionary = pending_player_states.get(uuid, {})
			if st2.is_empty():
				peer_states[int(pid)] = default_state
			else:
				var inv = st2.get("inventory", DEFAULT_INVENTORY)
				if not (inv is Array):
					inv = DEFAULT_INVENTORY.duplicate(true)
				peer_states[int(pid)] = {
					"inventory": (inv as Array).duplicate(true),
					"health": float(st2.get("health", 100.0)),
					"battery": clampf(float(st2.get("battery", 100.0)), 0.0, 1000.0),
					"alive": true,
					"walkie_on": bool(st2.get("walkie_on", false)) and clampf(float(st2.get("walkie_charge", 100.0)), 0.0, 100.0) > 0.0,
					"walkie_charge": clampf(float(st2.get("walkie_charge", 100.0)), 0.0, 100.0),
				}
	_emit_economy()
	_emit_upgrades()


func _apply_restore_payload(restore: Dictionary) -> void:
	_apply_restore_to_memory(restore)


func register_scene(scene_root: Node, spawn_points: Array) -> void:
	if scene_root == null:
		return
	# If a scene is launched directly in the editor/CLI, infer its id.
	var inferred := scene_root.name.to_lower()
	if inferred == "hub" or inferred == "facility" or inferred == "airlock":
		if scene_id == "main_menu" or not SCENE_PATHS.has(scene_id):
			scene_id = inferred
			if phase == "menu":
				_set_phase(inferred)
	if scene_id == inferred:
		phase = inferred if phase == "menu" else phase
	current_scene_root = scene_root
	spawn_transforms = []
	for xf in spawn_points:
		if xf is Transform3D:
			spawn_transforms.append(xf)
	_reset_player_nodes_state()
	_players_container = Node3D.new()
	_players_container.name = "Players"
	scene_root.add_child(_players_container)
	_world_items_container = Node3D.new()
	_world_items_container.name = "WorldItems"
	scene_root.add_child(_world_items_container)
	_ready_for_players = phase != "menu" or inferred != "main_menu"
	_setup_overlays(scene_id)
	_sync_player_nodes()
	if NetworkManager.is_host() and phase == "airlock":
		_ensure_host_peer_states_for_roster()
		for pid in NetworkManager.get_players().keys():
			if not airlock_ready.has(int(pid)):
				airlock_ready[int(pid)] = false


func _reset_player_nodes_state() -> void:
	player_nodes.clear()
	local_player = null
	_ready_for_players = true


func _setup_overlays(for_scene: String) -> void:
	if _hud == null and ResourceLoader.exists(HUD_SCRIPT_PATH):
		var hud_script: Script = load(HUD_SCRIPT_PATH)
		if hud_script != null:
			_hud = hud_script.new()
			if _hud != null:
				_hud.name = "HUD"
				add_child(_hud)
	var ui_path := ""
	if for_scene == "hub":
		ui_path = HUB_UI_SCRIPT_PATH
	elif for_scene == "airlock":
		ui_path = AIRLOCK_UI_SCRIPT_PATH
	if ui_path != "" and ResourceLoader.exists(ui_path):
		var ui_script: Script = load(ui_path)
		if ui_script != null:
			_scene_ui = ui_script.new()
			if _scene_ui != null:
				_scene_ui.name = "SceneUI"
				add_child(_scene_ui)


func _cleanup_overlays() -> void:
	if _hud != null and is_instance_valid(_hud):
		if _hud.get_parent() == self:
			remove_child(_hud)
		_hud.queue_free()
	_hud = null
	if _scene_ui != null and is_instance_valid(_scene_ui):
		if _scene_ui.get_parent() == self:
			remove_child(_scene_ui)
		_scene_ui.queue_free()
	_scene_ui = null


func _reset_local_run_state() -> void:
	run_active = false
	run_seed = 0
	floor_depth = 0
	research_total = 0
	scrap_total = 0
	run_upgrades = {}
	core_awarded_floor = 0
	peer_states = {}
	pending_player_states = {}
	_pending_players_by_peer = {}
	_known_roster_ids = []
	_reset_airlock_state()
	_reset_squad_respawn_state()


# ===========================================================================
# Player spawning / roster
# ===========================================================================

func _on_roster_updated(roster: Dictionary) -> void:
	var new_ids: Array = []
	for pid in roster.keys():
		if not _known_roster_ids.has(pid):
			new_ids.append(pid)
	_known_roster_ids = roster.keys()
	if NetworkManager.is_host():
		_ensure_host_peer_states_for_roster()
		if phase == "airlock":
			for pid in new_ids:
				airlock_ready[int(pid)] = false
			for pid in airlock_ready.keys():
				if not roster.has(pid):
					airlock_ready.erase(pid)
			_after_airlock_ready_change()
	if _ready_for_players:
		_sync_player_nodes()
	if NetworkManager.is_host() and _ready_for_players and scene_id != "main_menu":
		for pid in new_ids:
			if int(pid) != 1:
				_schedule_late_join(int(pid))
	if NetworkManager.is_host() and _ready_for_players and scene_id != "main_menu":
		_host_check_squad_wipe()


func _schedule_late_join(peer_id: int) -> void:
	if not NetworkManager.is_host():
		return
	if _peer_sync_inflight.get(peer_id, false):
		return
	_peer_sync_inflight[peer_id] = true
	_send_late_join_scene(peer_id)


func _send_late_join_scene(peer_id: int) -> void:
	await get_tree().create_timer(0.15).timeout
	_peer_sync_inflight.erase(peer_id)
	if not NetworkManager.is_host():
		return
	if not NetworkManager.get_players().has(peer_id):
		return
	if scene_id == "main_menu" or not _ready_for_players:
		return
	var payload := _build_late_join_payload(peer_id)
	rpc_id(peer_id, "_rpc_go_scene", scene_id, payload)
	# After the peer has likely loaded the scene, push current facility progress.
	if scene_id == "facility":
		await get_tree().create_timer(0.9).timeout
		if NetworkManager.is_host() and scene_id == "facility" and NetworkManager.get_players().has(peer_id):
			if current_scene_root != null and is_instance_valid(current_scene_root):
				if current_scene_root.has_method("sync_progress_to_peer"):
					current_scene_root.sync_progress_to_peer(peer_id)
				elif current_scene_root.has_method("sync_progress"):
					current_scene_root.sync_progress()


func _build_late_join_payload(peer_id: int) -> Dictionary:
	match scene_id:
		"hub":
			return {"fresh": false, "late_join": true}
		"facility":
			return {"seed": run_seed, "floor": floor_depth, "late_join": true}
		"airlock":
			return {"restore": _build_run_state_json(), "award": 0, "from_facility": false, "late_join": true}
	return {}


func _sync_player_nodes() -> void:
	if not _ready_for_players or _players_container == null or not is_instance_valid(_players_container):
		return
	var roster := NetworkManager.get_players()
	# Remove nodes for peers that left.
	for pid in player_nodes.keys():
		if not roster.has(pid):
			var dead_node = player_nodes[pid]
			player_nodes.erase(pid)
			if dead_node != null and is_instance_valid(dead_node):
				dead_node.queue_free()
			if local_player == dead_node:
				local_player = null
	var sorted_ids: Array = roster.keys()
	sorted_ids.sort()
	var local_id := NetworkManager.get_local_peer_id()
	for i in sorted_ids.size():
		var pid := int(sorted_ids[i])
		if player_nodes.has(pid):
			var existing: Node = player_nodes[pid]
			if existing != null and is_instance_valid(existing) and roster.has(pid) and existing.has_method("update_roster_info"):
				existing.update_roster_info((roster[pid] as Dictionary).duplicate(true))
			continue
		if not roster.has(pid):
			continue
		_spawn_player_node(pid, roster[pid], i, local_id)
	players_changed.emit()


func _spawn_player_node(peer_id: int, info: Dictionary, index: int, local_id: int) -> void:
	if not ResourceLoader.exists(PLAYER_SCENE_PATH):
		return
	var packed: PackedScene = load(PLAYER_SCENE_PATH)
	if packed == null:
		return
	var node: Node = packed.instantiate()
	if node == null:
		return
	var is_local := peer_id == local_id
	node.name = "Player_%d" % peer_id
	var xf := Transform3D.IDENTITY
	if not spawn_transforms.is_empty():
		xf = spawn_transforms[index % spawn_transforms.size()]
	if node is Node3D:
		(node as Node3D).transform = xf
	if node.has_method("setup"):
		node.setup(peer_id, info.duplicate(true), is_local)
	_players_container.add_child(node)
	player_nodes[peer_id] = node
	if is_local:
		local_player = node
		var saved_state := _pending_state_for_peer(peer_id, info)
		if not saved_state.is_empty() and node.has_method("apply_restore_state"):
			node.apply_restore_state(saved_state)
		local_player_spawned.emit(node)


func _pending_state_for_peer(peer_id: int, info: Dictionary) -> Dictionary:
	if _pending_players_by_peer.has(peer_id):
		return _pending_players_by_peer[peer_id]
	var uuid := str(info.get("uuid", ""))
	if pending_player_states.has(uuid):
		return pending_player_states[uuid]
	return {}


func _on_connection_closed() -> void:
	if _suppress_connection_closed:
		return
	if scene_id == "main_menu" and phase == "menu":
		return
	_known_roster_ids = []
	_reset_local_run_state()
	_set_phase("menu")
	_change_scene_local("main_menu", {})


# ===========================================================================
# Subtitle / notifications / terminals / UI blocks
# ===========================================================================

func net_show_subtitle(speaker_name: String, text: String, duration: float = 3.5) -> void:
	if not NetworkManager.is_host():
		return
	subtitle_shown.emit(speaker_name, text, duration)
	rpc("_rpc_subtitle", speaker_name, text, duration)


@rpc("authority", "call_remote", "reliable")
func _rpc_subtitle(speaker_name: String, text: String, duration: float) -> void:
	subtitle_shown.emit(speaker_name, text, duration)


func notify_all(text: String) -> void:
	if not NetworkManager.is_host():
		post_notification(text)
		return
	post_notification(text)
	rpc("_rpc_notify", text)


@rpc("authority", "call_remote", "reliable")
func _rpc_notify(text: String) -> void:
	post_notification(text)


func post_notification(text: String) -> void:
	notification_posted.emit(text)


func request_terminal(terminal_type: String, player: Node = null) -> void:
	terminal_requested.emit(terminal_type, player)


func push_ui_block() -> void:
	_ui_block_count += 1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func pop_ui_block() -> void:
	_ui_block_count = maxi(0, _ui_block_count - 1)
	if _ui_block_count == 0 and local_player != null and is_instance_valid(local_player) and scene_id != "main_menu":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_ui_blocked() -> bool:
	return _ui_block_count > 0


func _derive_seed(previous_seed: int, next_floor: int) -> int:
	var text := "%d:%d" % [previous_seed, next_floor]
	var mixed: int = abs(hash(text))
	mixed = (mixed % 1999999973) + 1
	return mixed
