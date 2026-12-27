extends Node
## Echo Descent — NetworkManager autoload (ROADMAP §5.1). Owned by NetworkAndVOIPAgent.
##
## Responsibilities:
##  - Local profile persisted in user://profile.cfg (persistent UUID, callsign, suit
##    color, visor style, chassis/body style, Core Data, meta-upgrade levels).
##  - Host/join/leave over the NetworkTransport abstraction (EnetTransport today).
##  - Authoritative player roster (host) with registration/sync/cleanup RPCs.
##  - Meta-progression definitions, purchases and derived bonuses.
##
## Run flow (menus, scene transitions, spawning) lives in GameSession / MainMenu; this
## autoload never depends on GameSession. RPC names and signatures are binding.

signal host_started
signal host_failed(reason: String)
signal join_succeeded
signal join_failed(reason: String)
signal connection_closed
signal roster_updated(roster: Dictionary)
signal profile_updated(profile: Dictionary)
signal player_registered(peer_id: int)

const PROFILE_PATH := "user://profile.cfg"
const PROFILE_SECTION := "profile"
const MAX_NAME_LENGTH := 20
const MAX_UUID_LENGTH := 64
const DEFAULT_NAME := "Survivor"
const DEFAULT_SUIT_COLOR := Color(0.22, 0.5, 0.66, 1.0)
const DEFAULT_VISOR := "standard"
const VISOR_STYLES: Array[String] = ["standard", "split", "halo", "veteran"]
## Chassis (robot body/frame) customization. Default for legacy profiles/rosters.
const DEFAULT_CHASSIS := "recon"
const CHASSIS_IDS: Array[String] = ["recon", "bulwark", "searcher"]
const META_IDS: Array[String] = ["vitality", "battery", "stamina"]
const META_COSTS: Array[int] = [40, 80, 140]
const META_MAX_LEVEL := 3
const MAX_CORE_DATA := 1000000000
const CONNECT_TIMEOUT_MSEC := 10000
## ENet throttle tuning. ENet silently DROPS unreliable packets whenever its adaptive
## packet throttle dips. The throttle decrements on every acknowledged packet whose RTT
## exceeds the moving baseline (e.g. while the remote peer stalls loading the next scene)
## and recovers only slowly, which randomly kills unreliable_ordered RPCs (voice chunks,
## player/enemy state). Configuring acceleration=32 and deceleration=0 on every ENet peer
## keeps the throttle at its 32/32 limit, so unreliable traffic is only lost to real
## network loss.
const ENET_THROTTLE_INTERVAL_MSEC := 5000
const ENET_THROTTLE_ACCELERATION := 32
const ENET_THROTTLE_DECELERATION := 0
## Host port range accepted by NetworkManager (matches MainMenu's host port field).
const MIN_HOST_PORT := 1024
const MAX_PORT := 65535

## Local profile: {uuid, name, suit_color: Color, visor: String, chassis: String, intro_seen: bool, core_data: int, meta_upgrades: Dictionary}
## intro_seen is local UI state (first-launch intro cutscene); it is persisted per
## profile and exposed via has_seen_intro()/mark_intro_seen(), never sent in the roster.
var profile: Dictionary = {}
## Profile file location. Production uses user://profile.cfg; tests may point this
## at a temporary file before calling _load_or_create_profile().
var profile_path: String = PROFILE_PATH

var _transport: NetworkTransport = null
var _players: Dictionary = {}
var _mode: String = "offline"   # "offline" | "hosting" | "connecting" | "client"
var _max_clients: int = GameConfig.MAX_PLAYERS - 1
var _local_alive: bool = true
var _connect_deadline_msec: int = 0
var _join_target: String = ""
var _last_error: String = ""
var _signals_connected: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_or_create_profile()
	_connect_multiplayer_signals()
	_ensure_offline_peer()
	set_process(true)


func _process(_delta: float) -> void:
	if _mode == "connecting" and _connect_deadline_msec > 0 and Time.get_ticks_msec() >= _connect_deadline_msec:
		_fail_connecting("Connection timed out while contacting %s." % _join_target)


# ===========================================================================
# Transport wiring
# ===========================================================================

func _create_transport() -> NetworkTransport:
	# Transport selection point: swap to SteamTransportStub/SteamMultiplayerPeer here.
	return EnetTransport.new()


## Name of the transport NetworkManager uses for new sessions.
func get_transport_name() -> String:
	return EnetTransport.TRANSPORT_NAME


## The transport backing the current/last session (null while offline).
func get_transport() -> NetworkTransport:
	return _transport


func _get_multiplayer_api() -> MultiplayerAPI:
	if not is_inside_tree():
		return null
	return multiplayer


func _connect_multiplayer_signals() -> void:
	if _signals_connected:
		return
	var api: MultiplayerAPI = _get_multiplayer_api()
	if api == null:
		return
	_signals_connected = true
	if not api.peer_connected.is_connected(_on_peer_connected):
		api.peer_connected.connect(_on_peer_connected)
	if not api.peer_disconnected.is_connected(_on_peer_disconnected):
		api.peer_disconnected.connect(_on_peer_disconnected)
	if not api.connected_to_server.is_connected(_on_connected_to_server):
		api.connected_to_server.connect(_on_connected_to_server)
	if not api.connection_failed.is_connected(_on_connection_failed):
		api.connection_failed.connect(_on_connection_failed)
	if not api.server_disconnected.is_connected(_on_server_disconnected):
		api.server_disconnected.connect(_on_server_disconnected)


func _ensure_offline_peer() -> void:
	var api: MultiplayerAPI = _get_multiplayer_api()
	if api == null:
		return
	var current: MultiplayerPeer = api.multiplayer_peer
	if current == null or not (current is OfflineMultiplayerPeer):
		api.multiplayer_peer = OfflineMultiplayerPeer.new()


func _teardown_transport() -> void:
	if _transport != null:
		_transport.close()
		_transport = null
	var api: MultiplayerAPI = _get_multiplayer_api()
	if api == null:
		return
	var current: MultiplayerPeer = api.multiplayer_peer
	if current == null or not (current is OfflineMultiplayerPeer):
		api.multiplayer_peer = OfflineMultiplayerPeer.new()


# ===========================================================================
# Host / join / leave
# ===========================================================================

## Starts hosting an ENet server. At most 8 total players (host + 7 clients):
## `max_clients` is clamped to [0, 7]. `port` must be a user port in 1024-65535
## (matching MainMenu's host port validation). Returns true on success and emits
## host_started + roster_updated (host registered at peer id 1); returns false and
## emits host_failed(reason) on any error. Calling it while a session is active
## tears the old session down quietly (no connection_closed) and starts a fresh lobby.
func host_game(port: int = GameConfig.DEFAULT_PORT, max_clients: int = GameConfig.MAX_PLAYERS - 1) -> bool:
	_last_error = ""
	if _get_multiplayer_api() == null:
		return _fail_host("NetworkManager is not inside the scene tree.")
	if port < MIN_HOST_PORT or port > MAX_PORT:
		return _fail_host("Invalid host port %d. Choose a port between %d and %d." % [port, MIN_HOST_PORT, MAX_PORT])
	var requested: int = max_clients
	if requested < 0:
		requested = 0
	var clamped: int = clampi(requested, 0, GameConfig.MAX_PLAYERS - 1)
	if clamped != requested:
		push_warning("NetworkManager: max_clients %d clamped to %d (lobby limit is %d total players)." % [requested, clamped, GameConfig.MAX_PLAYERS])
	# Arguments are valid: replace any existing session quietly (no connection_closed)
	# before opening the new socket on the requested port.
	if _mode != "offline":
		_reset_session_state()
	var transport: NetworkTransport = _create_transport()
	if transport == null:
		return _fail_host("No network transport is available.")
	if not transport.create_server(port, clamped):
		var reason: String = transport.get_last_error()
		transport.close()
		if reason.is_empty():
			reason = "Could not open a server on port %d." % port
		return _fail_host(reason)
	_transport = transport
	_mode = "hosting"
	_max_clients = clamped
	_connect_deadline_msec = 0
	_join_target = ""
	_local_alive = true
	_players.clear()
	var api: MultiplayerAPI = _get_multiplayer_api()
	api.multiplayer_peer = transport.get_peer()
	_players[1] = _make_roster_entry(
		1,
		str(profile.get("uuid", "")),
		str(profile.get("name", DEFAULT_NAME)),
		profile.get("suit_color", DEFAULT_SUIT_COLOR),
		str(profile.get("visor", DEFAULT_VISOR)),
		true,
		profile.get("chassis", DEFAULT_CHASSIS)
	)
	host_started.emit()
	roster_updated.emit(get_players())
	player_registered.emit(1)
	return true


## Starts a client connection attempt. Returns true when the ENet client was
## created and the attempt is in flight; join_succeeded is emitted once connected and
## registered, join_failed(reason) on immediate errors, connection failure or timeout.
func join_game(ip: String, port: int = GameConfig.DEFAULT_PORT) -> bool:
	if _mode != "offline":
		# Refuse without disturbing the current session (do NOT tear down the transport).
		return _reject_join("Already in a session. Leave the current lobby before joining another host.")
	_last_error = ""
	if _get_multiplayer_api() == null:
		return _fail_join("NetworkManager is not inside the scene tree.")
	var address: String = ip.strip_edges()
	if address.is_empty():
		return _fail_join("Enter a host IP address.")
	if port < 1 or port > MAX_PORT:
		return _fail_join("Invalid port %d. Use a port between 1 and %d." % [port, MAX_PORT])
	var transport: NetworkTransport = _create_transport()
	if transport == null:
		return _fail_join("No network transport is available.")
	if not transport.create_client(address, port):
		var reason: String = transport.get_last_error()
		transport.close()
		if reason.is_empty():
			reason = "Could not connect to %s:%d." % [address, port]
		return _fail_join(reason)
	_transport = transport
	_mode = "connecting"
	_players.clear()
	_local_alive = true
	_join_target = "%s:%d" % [address, port]
	_connect_deadline_msec = Time.get_ticks_msec() + CONNECT_TIMEOUT_MSEC
	var api: MultiplayerAPI = _get_multiplayer_api()
	api.multiplayer_peer = transport.get_peer()
	return true


## Clears every session field and resets the multiplayer peer to a fresh
## OfflineMultiplayerPeer. Emits nothing; callers decide which signals to surface.
func _reset_session_state() -> void:
	_mode = "offline"
	_connect_deadline_msec = 0
	_join_target = ""
	_last_error = ""
	_teardown_transport()
	_players.clear()
	_local_alive = true
	_max_clients = GameConfig.MAX_PLAYERS - 1


## Leaves the current session (host or client) and resets the multiplayer peer to a
## fresh OfflineMultiplayerPeer. Emits roster_updated({}) when a session was active
## and connection_closed when leaving an established host/client session. State is
## reset before signals fire, so listeners calling back into NetworkManager see an
## offline manager (no re-entrancy / loops) and never observe a stale roster.
func leave_game() -> void:
	var was_mode: String = _mode
	var was_connected: bool = was_mode == "hosting" or was_mode == "client"
	_reset_session_state()
	if was_mode != "offline":
		roster_updated.emit({})
	if was_connected:
		connection_closed.emit()


## True only while this peer is the active server.
func is_host() -> bool:
	if _mode != "hosting" or _transport == null:
		return false
	var peer: MultiplayerPeer = _transport.get_peer()
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var api: MultiplayerAPI = _get_multiplayer_api()
	if api == null:
		return false
	return api.multiplayer_peer == peer and api.is_server()


## True while hosting or while connected to a host as a client.
func is_online() -> bool:
	if is_host():
		return true
	if _mode != "client" or _transport == null:
		return false
	var peer: MultiplayerPeer = _transport.get_peer()
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var api: MultiplayerAPI = _get_multiplayer_api()
	return api != null and api.multiplayer_peer == peer


## Local peer id: 1 when hosting or offline, the connected peer's network id while a client.
func get_local_peer_id() -> int:
	if _mode == "client":
		var api: MultiplayerAPI = _get_multiplayer_api()
		if api != null and api.multiplayer_peer != null:
			var uid: int = api.get_unique_id()
			if uid > 0:
				return uid
	return 1


## Session mode: "offline" | "hosting" | "connecting" | "client".
func get_session_mode() -> String:
	return _mode


## Number of remote client slots allowed in the current lobby (0..7).
func get_max_clients() -> int:
	return _max_clients


## Total player capacity of the current lobby (host + clients, max 8).
func get_max_players() -> int:
	return _max_clients + 1


## Reason for the most recent host/join/connection failure ("" when none).
func get_last_error() -> String:
	return _last_error


# ===========================================================================
# MultiplayerAPI signal handlers
# ===========================================================================

func _on_peer_connected(peer_id: int) -> void:
	# Host: the new peer must still register via _register_player(). ENet already
	# enforces the max_clients cap at the transport level. Tune the ENet throttle right
	# away so latency spikes during the client's scene load never start dropping
	# unreliable RPCs.
	if _mode == "hosting":
		_tune_enet_peer(peer_id)


## Applies the non-collapsing ENet throttle configuration to one connected peer.
func _tune_enet_peer(peer_id: int) -> void:
	if _transport == null:
		return
	var peer: MultiplayerPeer = _transport.get_peer()
	if not (peer is ENetMultiplayerPeer):
		return
	var enet_peer: ENetPacketPeer = (peer as ENetMultiplayerPeer).get_peer(peer_id)
	if enet_peer != null:
		enet_peer.throttle_configure(ENET_THROTTLE_INTERVAL_MSEC, ENET_THROTTLE_ACCELERATION, ENET_THROTTLE_DECELERATION)


func _on_peer_disconnected(peer_id: int) -> void:
	if _mode == "hosting":
		if peer_id <= 1:
			return
		if _players.has(peer_id):
			_players.erase(peer_id)
			roster_updated.emit(get_players())
			_broadcast_roster()
	elif _mode == "client":
		# The host usually follows up with a roster sync; update immediately as well.
		if _players.has(peer_id):
			_players.erase(peer_id)
			roster_updated.emit(get_players())


func _on_connected_to_server() -> void:
	if _mode != "connecting" and _mode != "client":
		return
	_mode = "client"
	_connect_deadline_msec = 0
	_join_target = ""
	_local_alive = true
	# Stop ENet's adaptive throttle from collapsing during scene loads (it would drop
	# unreliable_ordered voice/state RPCs); applies to both directions via ENet's
	# THROTTLE_CONFIGURE command.
	_tune_enet_peer(1)
	# Register with the host right away; the host validates and replies with _sync_roster.
	rpc_id(1, "_register_player", get_local_info())
	join_succeeded.emit()


func _on_connection_failed() -> void:
	if _mode == "connecting":
		var target: String = _join_target
		_teardown_transport()
		_mode = "offline"
		_connect_deadline_msec = 0
		_join_target = ""
		_players.clear()
		var reason: String = "Could not connect to %s (host not found, port closed, or lobby full)." % target
		_last_error = reason
		join_failed.emit(reason)
	elif _mode == "client":
		_handle_remote_close("Connection to the host failed.")


func _on_server_disconnected() -> void:
	if _mode == "connecting":
		_fail_connecting("The host closed the connection before joining completed.")
	elif _mode == "client":
		_handle_remote_close("The host closed the connection.")


func _fail_host(reason: String) -> bool:
	_last_error = reason
	host_failed.emit(reason)
	return false


## Rejects a join attempt without touching the current session state or transport.
func _reject_join(reason: String) -> bool:
	_last_error = reason
	join_failed.emit(reason)
	return false


func _fail_join(reason: String) -> bool:
	_last_error = reason
	_teardown_transport()
	_mode = "offline"
	_connect_deadline_msec = 0
	_join_target = ""
	_players.clear()
	join_failed.emit(reason)
	return false


func _fail_connecting(reason: String) -> void:
	if _mode != "connecting":
		return
	_teardown_transport()
	_mode = "offline"
	_connect_deadline_msec = 0
	_join_target = ""
	_players.clear()
	_last_error = reason
	join_failed.emit(reason)


func _handle_remote_close(reason: String) -> void:
	_teardown_transport()
	_mode = "offline"
	_connect_deadline_msec = 0
	_join_target = ""
	_players.clear()
	_local_alive = true
	_last_error = reason
	roster_updated.emit({})
	connection_closed.emit()


# ===========================================================================
# Roster API
# ===========================================================================

## Local player's roster entry: {peer_id, uuid, name, suit_color, visor, alive}.
func get_local_info() -> Dictionary:
	var pid: int = get_local_peer_id()
	var alive: bool = true
	if (_mode == "hosting" or _mode == "client") and _players.has(pid):
		var entry: Dictionary = _players[pid]
		alive = bool(entry.get("alive", _local_alive))
	return {
		"peer_id": pid,
		"uuid": str(profile.get("uuid", "")),
		"name": str(profile.get("name", DEFAULT_NAME)),
		"suit_color": _sanitize_color(profile.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR),
		"visor": _sanitize_visor(profile.get("visor", DEFAULT_VISOR)),
		"chassis": _sanitize_chassis(profile.get("chassis", DEFAULT_CHASSIS)),
		"alive": alive,
	}


## Deep copy of the roster: peer_id(int) -> {peer_id, uuid, name, suit_color, visor, chassis, alive}.
func get_players() -> Dictionary:
	return _players.duplicate(true)


## Deep copy of one roster entry, or {} when the peer is not registered.
func get_player(peer_id: int) -> Dictionary:
	if _players.has(peer_id):
		var entry: Dictionary = _players[peer_id]
		return entry.duplicate(true)
	return {}


## Host only: updates a player's alive flag, rebroadcasts the roster and emits
## roster_updated locally.
func set_player_alive(peer_id: int, alive: bool) -> void:
	if not is_host():
		return
	if not _players.has(peer_id):
		return
	var entry: Dictionary = _players[peer_id]
	if bool(entry.get("alive", true)) == alive:
		if peer_id == 1:
			_local_alive = alive
		return
	entry["alive"] = alive
	_players[peer_id] = entry
	if peer_id == 1:
		_local_alive = alive
	_broadcast_roster()
	roster_updated.emit(get_players())


func _broadcast_roster() -> void:
	if not is_host():
		return
	rpc("_sync_roster", get_players())


func _make_roster_entry(peer_id: int, uuid: String, name_str: String, suit_color: Variant, visor: String, alive: bool, chassis: Variant = DEFAULT_CHASSIS) -> Dictionary:
	var clean_name: String = _sanitize_name(name_str)
	if clean_name.is_empty():
		clean_name = "Survivor %d" % peer_id
	if clean_name.length() > MAX_NAME_LENGTH:
		clean_name = clean_name.substr(0, MAX_NAME_LENGTH)
	var clean_uuid: String = _sanitize_uuid(uuid)
	if clean_uuid.is_empty():
		clean_uuid = "peer_%d" % peer_id
	return {
		"peer_id": peer_id,
		"uuid": clean_uuid,
		"name": clean_name,
		"suit_color": _sanitize_color(suit_color, DEFAULT_SUIT_COLOR),
		"visor": _sanitize_visor(visor),
		"chassis": _sanitize_chassis(chassis),
		"alive": alive,
	}


func _kick_peer(peer_id: int) -> void:
	if _transport == null:
		return
	var peer: MultiplayerPeer = _transport.get_peer()
	if peer != null:
		peer.disconnect_peer(peer_id)


# ===========================================================================
# Roster / profile RPCs (names and signatures are binding per ROADMAP §5.1)
# ===========================================================================

@rpc("any_peer", "call_remote", "reliable")
func _register_player(info: Dictionary) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	var already_registered: bool = _players.has(sender)
	if not already_registered and _players.size() >= GameConfig.MAX_PLAYERS:
		_kick_peer(sender)
		return
	var clean_name: String = _sanitize_name(info.get("name", ""))
	if clean_name.is_empty():
		clean_name = "Survivor %d" % sender
	var clean_uuid: String = _sanitize_uuid(info.get("uuid", ""))
	if clean_uuid.is_empty():
		clean_uuid = "peer_%d" % sender
	_players[sender] = {
		"peer_id": sender,
		"uuid": clean_uuid,
		"name": clean_name,
		"suit_color": _sanitize_color(info.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR),
		"visor": _sanitize_visor(info.get("visor", DEFAULT_VISOR)),
		"chassis": _sanitize_chassis(info.get("chassis", DEFAULT_CHASSIS)),
		"alive": true,   # forced: clients can never register as dead
	}
	_broadcast_roster()
	roster_updated.emit(get_players())
	player_registered.emit(sender)


@rpc("any_peer", "call_remote", "reliable")
func _request_profile_update(patch: Dictionary) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or not _players.has(sender):
		return
	var clean: Dictionary = _sanitize_profile_patch(patch)
	if clean.is_empty():
		return
	var entry: Dictionary = _players[sender]
	if clean.has("name"):
		entry["name"] = clean["name"]
	if clean.has("suit_color"):
		entry["suit_color"] = clean["suit_color"]
	if clean.has("visor"):
		entry["visor"] = clean["visor"]
	if clean.has("chassis"):
		entry["chassis"] = clean["chassis"]
	_players[sender] = entry
	_broadcast_roster()
	roster_updated.emit(get_players())


@rpc("authority", "call_remote", "reliable")
func _sync_roster(roster: Dictionary) -> void:
	if _mode != "client":
		return
	_players = _sanitize_roster(roster)
	var local_id: int = get_local_peer_id()
	if _players.has(local_id):
		var me: Dictionary = _players[local_id]
		_local_alive = bool(me.get("alive", true))
	roster_updated.emit(get_players())


func _sanitize_roster(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Array = raw.keys()
	for k in keys:
		if out.size() >= GameConfig.MAX_PLAYERS:
			break
		if not (k is int or k is float):
			continue
		var pid: int = int(k)
		if pid <= 0 or out.has(pid):
			continue
		var value: Variant = raw[k]
		if not (value is Dictionary):
			continue
		var entry: Dictionary = value
		out[pid] = _make_roster_entry(
			pid,
			str(entry.get("uuid", "")),
			str(entry.get("name", "")),
			entry.get("suit_color", DEFAULT_SUIT_COLOR),
			str(entry.get("visor", DEFAULT_VISOR)),
			bool(entry.get("alive", true)),
			entry.get("chassis", DEFAULT_CHASSIS)
		)
	return out


# ===========================================================================
# Profile API
# ===========================================================================

## Applies name/suit_color/visor/chassis changes to the local profile, persists
## user://profile.cfg, emits profile_updated and broadcasts the change when online
## (host updates its own roster entry and rebroadcasts; clients ask the host via
## _request_profile_update). Invalid or empty fields are ignored.
func update_profile(patch: Dictionary) -> void:
	_ensure_profile()
	var clean: Dictionary = _sanitize_profile_patch(patch)
	if clean.is_empty():
		return
	if clean.has("name"):
		profile["name"] = clean["name"]
	if clean.has("suit_color"):
		profile["suit_color"] = clean["suit_color"]
	if clean.has("visor"):
		profile["visor"] = clean["visor"]
	if clean.has("chassis"):
		profile["chassis"] = clean["chassis"]
	_save_profile()
	profile_updated.emit(profile.duplicate(true))
	if is_host():
		var me: Dictionary = _players.get(1, {})
		if not me.is_empty():
			if clean.has("name"):
				me["name"] = clean["name"]
			if clean.has("suit_color"):
				me["suit_color"] = clean["suit_color"]
			if clean.has("visor"):
				me["visor"] = clean["visor"]
			if clean.has("chassis"):
				me["chassis"] = clean["chassis"]
			_players[1] = me
			_broadcast_roster()
			roster_updated.emit(get_players())
	elif _mode == "client" and _transport != null and _transport.is_active():
		rpc_id(1, "_request_profile_update", clean)


## Returns a deep copy of the local profile.
func get_profile() -> Dictionary:
	_ensure_profile()
	return profile.duplicate(true)


## Whether the first-launch intro cutscene has been seen and acknowledged.
## Local UI state only; missing/invalid stored values read as false.
func has_seen_intro() -> bool:
	_ensure_profile()
	var raw: Variant = profile.get("intro_seen", false)
	return raw is bool and bool(raw)


## Marks the first-launch intro cutscene as seen and persists user://profile.cfg.
## Idempotent: emits profile_updated only when the flag actually changes. This is
## local UI state, so no roster entry is modified or broadcast.
func mark_intro_seen() -> void:
	_ensure_profile()
	if has_seen_intro():
		return
	profile["intro_seen"] = true
	_save_profile()
	profile_updated.emit(profile.duplicate(true))


## Valid visor style ids: ["standard", "split", "halo", "veteran"].
func get_visor_styles() -> Array[String]:
	var out: Array[String] = []
	for style in VISOR_STYLES:
		out.append(style)
	return out


## All selectable chassis (robot body/frame) styles in display order:
## [{id, name, desc}, ...]. Copies are safe to mutate.
func get_chassis_styles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in CHASSIS_IDS:
		var def: Dictionary = get_chassis_def(id)
		if not def.is_empty():
			out.append(def)
	return out


## Definition of one chassis style ({id, name, desc}), or {} for an unknown id.
func get_chassis_def(id: String) -> Dictionary:
	match id:
		"recon":
			return {
				"id": "recon",
				"name": "Recon Mk I",
				"desc": "Standard autonomous recon frame — balanced armor, recorder pack and optics.",
			}
		"bulwark":
			return {
				"id": "bulwark",
				"name": "Bulwark Mk II",
				"desc": "Heavy siege-frame chassis — thicker armor plating and a reinforced recorder pack.",
			}
		"searcher":
			return {
				"id": "searcher",
				"name": "Searcher Mk III",
				"desc": "Long-range scout frame — lighter limbs, tall antenna array and extended optics.",
			}
	return {}


func _ensure_profile() -> void:
	if profile.is_empty() or str(profile.get("uuid", "")).is_empty():
		_load_or_create_profile()


func _load_or_create_profile() -> void:
	var cfg := ConfigFile.new()
	var loaded: bool = cfg.load(profile_path) == OK
	var uuid_str: String = ""
	var name_str: String = DEFAULT_NAME
	var color: Color = DEFAULT_SUIT_COLOR
	var visor_str: String = DEFAULT_VISOR
	var chassis_str: String = DEFAULT_CHASSIS
	var intro_seen: bool = false
	var core: int = 0
	var meta: Dictionary = {}
	for id in META_IDS:
		meta[id] = 0
	if loaded and cfg.has_section(PROFILE_SECTION):
		uuid_str = _sanitize_uuid(cfg.get_value(PROFILE_SECTION, "uuid", ""))
		var loaded_name: String = _sanitize_name(cfg.get_value(PROFILE_SECTION, "name", DEFAULT_NAME))
		if not loaded_name.is_empty():
			name_str = loaded_name
		color = _sanitize_color(cfg.get_value(PROFILE_SECTION, "suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
		visor_str = _sanitize_visor(cfg.get_value(PROFILE_SECTION, "visor", DEFAULT_VISOR))
		# Migration: profiles written before chassis customization default to "recon";
		# unknown/invalid ids also fall back to the default.
		chassis_str = _sanitize_chassis(cfg.get_value(PROFILE_SECTION, "chassis", DEFAULT_CHASSIS))
		# Migration: profiles written before the intro flag default to false;
		# missing/invalid (non-bool) values also read as false.
		var raw_intro: Variant = cfg.get_value(PROFILE_SECTION, "intro_seen", false)
		intro_seen = raw_intro is bool and bool(raw_intro)
		core = clampi(_to_int(cfg.get_value(PROFILE_SECTION, "core_data", 0), 0), 0, MAX_CORE_DATA)
		for id in META_IDS:
			meta[id] = clampi(_to_int(cfg.get_value(PROFILE_SECTION, "meta_" + id, 0), 0), 0, META_MAX_LEVEL)
	if uuid_str.is_empty():
		uuid_str = _generate_uuid()
	profile = {
		"uuid": uuid_str,
		"name": name_str,
		"suit_color": color,
		"visor": visor_str,
		"chassis": chassis_str,
		"intro_seen": intro_seen,
		"core_data": core,
		"meta_upgrades": meta,
	}
	_save_profile()


func _save_profile() -> bool:
	if profile.is_empty():
		return false
	var uuid_str: String = _sanitize_uuid(profile.get("uuid", ""))
	if uuid_str.is_empty():
		uuid_str = _generate_uuid()
		profile["uuid"] = uuid_str
	var name_str: String = _sanitize_name(profile.get("name", DEFAULT_NAME))
	if name_str.is_empty():
		name_str = DEFAULT_NAME
	profile["name"] = name_str
	var color: Color = _sanitize_color(profile.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
	profile["suit_color"] = color
	var visor_str: String = _sanitize_visor(profile.get("visor", DEFAULT_VISOR))
	profile["visor"] = visor_str
	var chassis_str: String = _sanitize_chassis(profile.get("chassis", DEFAULT_CHASSIS))
	profile["chassis"] = chassis_str
	var raw_intro: Variant = profile.get("intro_seen", false)
	var intro_seen: bool = raw_intro is bool and bool(raw_intro)
	profile["intro_seen"] = intro_seen
	var core: int = clampi(_to_int(profile.get("core_data", 0), 0), 0, MAX_CORE_DATA)
	profile["core_data"] = core
	var meta_raw: Variant = profile.get("meta_upgrades", {})
	var meta_src: Dictionary = meta_raw if meta_raw is Dictionary else {}
	var meta_out: Dictionary = {}
	for id in META_IDS:
		meta_out[id] = clampi(_to_int(meta_src.get(id, 0), 0), 0, META_MAX_LEVEL)
	profile["meta_upgrades"] = meta_out

	var cfg := ConfigFile.new()
	cfg.set_value(PROFILE_SECTION, "uuid", uuid_str)
	cfg.set_value(PROFILE_SECTION, "name", name_str)
	cfg.set_value(PROFILE_SECTION, "suit_color", color.to_html(true))
	cfg.set_value(PROFILE_SECTION, "visor", visor_str)
	cfg.set_value(PROFILE_SECTION, "chassis", chassis_str)
	cfg.set_value(PROFILE_SECTION, "intro_seen", intro_seen)
	cfg.set_value(PROFILE_SECTION, "core_data", core)
	for id in META_IDS:
		cfg.set_value(PROFILE_SECTION, "meta_" + id, int(meta_out[id]))
	var err: int = cfg.save(profile_path)
	if err != OK:
		push_warning("NetworkManager: could not save profile to %s (%s)." % [profile_path, error_string(err)])
		return false
	return true


func _generate_uuid() -> String:
	var raw := PackedByteArray()
	var crypto := Crypto.new()
	if crypto != null:
		raw = crypto.generate_random_bytes(16)
	if raw.size() >= 16:
		# RFC 4122 version 4 UUID from the OS CSPRNG.
		raw[6] = (raw[6] & 0x0f) | 0x40
		raw[8] = (raw[8] & 0x3f) | 0x80
		var hex: String = raw.hex_encode()
		return "%s-%s-%s-%s-%s" % [
			hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)
		]
	# Fallback when the OS entropy source is unavailable: derive from time/process data.
	var seed_text: String = "%d|%d|%d|%d|%d" % [
		int(Time.get_unix_time_from_system() * 1000.0),
		Time.get_ticks_usec(),
		randi(),
		hash(OS.get_process_id()),
		hash(Time.get_datetime_string_from_system()),
	]
	var digest: String = seed_text.sha256_text()
	return "%s-%s-%s-%s-%s" % [
		digest.substr(0, 8), digest.substr(8, 4), digest.substr(12, 4), digest.substr(16, 4), digest.substr(20, 12)
	]


# ===========================================================================
# Meta progression (local profile, persisted in user://profile.cfg)
# ===========================================================================

## Core Data balance of the local profile.
func get_core_data() -> int:
	_ensure_profile()
	return clampi(_to_int(profile.get("core_data", 0), 0), 0, MAX_CORE_DATA)


## Local reward: adds Core Data (never negative; amounts <= 0 are ignored), persists
## and emits profile_updated.
func add_core_data(amount: int) -> void:
	if amount <= 0:
		return
	_ensure_profile()
	profile["core_data"] = clampi(get_core_data() + amount, 0, MAX_CORE_DATA)
	_save_profile()
	profile_updated.emit(profile.duplicate(true))


## Deducts Core Data if affordable. Returns true and persists/emits on success.
func spend_core_data(cost: int) -> bool:
	_ensure_profile()
	if cost <= 0:
		return false
	var current: int = get_core_data()
	if current < cost:
		return false
	profile["core_data"] = current - cost
	_save_profile()
	profile_updated.emit(profile.duplicate(true))
	return true


## Current levels: {vitality: int, battery: int, stamina: int} (copy).
func get_meta_upgrades() -> Dictionary:
	_ensure_profile()
	var out: Dictionary = {}
	var raw: Variant = profile.get("meta_upgrades", {})
	var src: Dictionary = raw if raw is Dictionary else {}
	for id in META_IDS:
		out[id] = clampi(_to_int(src.get(id, 0), 0), 0, META_MAX_LEVEL)
	return out


## Definition of one meta upgrade, or {} for an unknown id.
## Shape: {id, name, desc, max_level, costs: Array[int], per_level: float}
func get_meta_upgrade_def(id: String) -> Dictionary:
	match id:
		"vitality":
			return {
				"id": "vitality",
				"name": "Vitality",
				"desc": "+10 maximum health per level.",
				"max_level": META_MAX_LEVEL,
				"costs": _copy_int_array(META_COSTS),
				"per_level": 10.0,
			}
		"battery":
			return {
				"id": "battery",
				"name": "Battery",
				"desc": "+15% flashlight battery capacity per level.",
				"max_level": META_MAX_LEVEL,
				"costs": _copy_int_array(META_COSTS),
				"per_level": 0.15,
			}
		"stamina":
			return {
				"id": "stamina",
				"name": "Stamina",
				"desc": "+10 maximum stamina per level.",
				"max_level": META_MAX_LEVEL,
				"costs": _copy_int_array(META_COSTS),
				"per_level": 10.0,
			}
	return {}


## All meta upgrade definitions in display order: vitality, battery, stamina.
func get_meta_upgrade_defs() -> Array[Dictionary]:
	var defs: Array[Dictionary] = []
	for id in META_IDS:
		var def: Dictionary = get_meta_upgrade_def(id)
		if not def.is_empty():
			defs.append(def)
	return defs


## Buys the next level of a meta upgrade with Core Data. Returns false when the id is
## unknown, the upgrade is maxed, or Core Data is insufficient. Persists the profile
## and emits profile_updated on success.
func purchase_meta_upgrade(id: String) -> bool:
	_ensure_profile()
	var def: Dictionary = get_meta_upgrade_def(id)
	if def.is_empty():
		return false
	var upgrades: Dictionary = get_meta_upgrades()
	var level: int = int(upgrades.get(id, 0))
	var max_level: int = _to_int(def.get("max_level", META_MAX_LEVEL), META_MAX_LEVEL)
	if level >= max_level:
		return false
	var costs_raw: Variant = def.get("costs", [])
	if not (costs_raw is Array):
		return false
	var costs: Array = costs_raw
	if level < 0 or level >= costs.size():
		return false
	var cost: int = _to_int(costs[level], 0)
	var current: int = get_core_data()
	if cost <= 0 or current < cost:
		return false
	profile["core_data"] = current - cost
	upgrades[id] = level + 1
	profile["meta_upgrades"] = upgrades
	_save_profile()
	profile_updated.emit(profile.duplicate(true))
	return true


## Derived starting bonuses: {max_health_add, battery_mult, stamina_add}.
func get_meta_bonuses() -> Dictionary:
	var upgrades: Dictionary = get_meta_upgrades()
	var vitality_level: int = int(upgrades.get("vitality", 0))
	var battery_level: int = int(upgrades.get("battery", 0))
	var stamina_level: int = int(upgrades.get("stamina", 0))
	return {
		"max_health_add": 10.0 * float(vitality_level),
		"battery_mult": 1.0 + 0.15 * float(battery_level),
		"stamina_add": 10.0 * float(stamina_level),
	}


# ===========================================================================
# Sanitizers / small helpers
# ===========================================================================

static func _copy_int_array(src: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for v in src:
		out.append(v)
	return out


static func _to_int(raw: Variant, fallback: int = 0) -> int:
	if raw is int:
		return raw
	if raw is float:
		return int(raw)
	if raw is bool:
		return 1 if raw else 0
	if raw is String:
		var s: String = raw
		if s.is_valid_int():
			return s.to_int()
	return fallback


static func _sanitize_name(raw: Variant) -> String:
	if raw == null:
		return ""
	var s: String = str(raw)
	var out: String = ""
	for i in s.length():
		var c: int = s.unicode_at(i)
		if c < 32 or c == 127:
			continue
		out += s[i]
	out = out.strip_edges()
	if out.length() > MAX_NAME_LENGTH:
		out = out.substr(0, MAX_NAME_LENGTH).strip_edges()
	return out


static func _sanitize_uuid(raw: Variant) -> String:
	if raw == null:
		return ""
	var s: String = str(raw).strip_edges()
	var out: String = ""
	for i in s.length():
		if out.length() >= MAX_UUID_LENGTH:
			break
		var c: int = s.unicode_at(i)
		var ok_char: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45
		if ok_char:
			out += s[i]
	return out


static func _sanitize_color(raw: Variant, fallback: Color = DEFAULT_SUIT_COLOR) -> Color:
	var c: Color = fallback
	if raw is Color:
		c = raw
	elif raw is String:
		c = Color.from_string(raw, fallback)
	if is_nan(c.r) or is_nan(c.g) or is_nan(c.b) or is_nan(c.a):
		c = fallback
	return Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0), 1.0)


static func _sanitize_visor(raw: Variant) -> String:
	if raw is String or raw is StringName:
		var s: String = str(raw)
		if VISOR_STYLES.has(s):
			return s
	return DEFAULT_VISOR


## Chassis id sanitizer: valid ids pass through, everything else falls back to
## DEFAULT_CHASSIS ("recon"). Used for profile load/save and roster entries.
static func _sanitize_chassis(raw: Variant) -> String:
	if raw is String or raw is StringName:
		var s: String = str(raw)
		if CHASSIS_IDS.has(s):
			return s
	return DEFAULT_CHASSIS


## Returns only the valid name/suit_color/visor/chassis entries from a profile patch.
func _sanitize_profile_patch(patch: Dictionary) -> Dictionary:
	var clean: Dictionary = {}
	if patch.has("name"):
		var clean_name: String = _sanitize_name(patch["name"])
		if not clean_name.is_empty():
			clean["name"] = clean_name
	if patch.has("suit_color"):
		var raw_color: Variant = patch["suit_color"]
		if raw_color is Color:
			clean["suit_color"] = _sanitize_color(raw_color, DEFAULT_SUIT_COLOR)
		elif raw_color is String:
			var parsed: Color = Color.from_string(str(raw_color), Color(-1.0, -1.0, -1.0, -1.0))
			if parsed.r >= 0.0 and parsed.g >= 0.0 and parsed.b >= 0.0:
				clean["suit_color"] = _sanitize_color(parsed, DEFAULT_SUIT_COLOR)
	if patch.has("visor"):
		var raw_visor: Variant = patch["visor"]
		if raw_visor is String or raw_visor is StringName:
			var visor_str: String = str(raw_visor)
			if VISOR_STYLES.has(visor_str):
				clean["visor"] = visor_str
	if patch.has("chassis"):
		var raw_chassis: Variant = patch["chassis"]
		if raw_chassis is String or raw_chassis is StringName:
			var chassis_str: String = str(raw_chassis)
			if CHASSIS_IDS.has(chassis_str):
				clean["chassis"] = chassis_str
	return clean
