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
## Emitted on every UPnP/port-mapping status change (pending / ready / failed / idle).
## Payload is a copy of get_upnp_status() / get_host_join_info().
signal upnp_status_changed(info: Dictionary)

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
## UPnP/NAT-PMP automatic port mapping (automatic hosting: no downloads/router login).
const UPNP_DISCOVER_TIMEOUT_MSEC := 1500
const UPNP_PROTOCOL := "UDP"
const UPNP_MAPPER_SCRIPT := "res://scripts/net/upnp_mapper.gd"
const UPNP_CGNAT_ERROR := "ISP CGNAT detected — UPnP mapping is not reachable from the internet"
const UPNP_NO_EXTERNAL_IP_ERROR := "UPnP mapped port but could not read external IP"
const UPNP_HEADLESS_ERROR := "UPnP unavailable in headless mode"
const UPNP_DISABLED_ERROR := "UPnP disabled"
const UPNP_RESULT_PENDING := "UPnP discovery in progress"
const UPNP_RESULT_OK := "UPnP OK"
## Private Tailscale/tailnet host config passed by the friend-only launcher as user args
## after `--` (never written to tracked files or persisted): `--tailnet-host=<host>`
## and `--tailnet-port=<port>` (space-separated pairs are also accepted).
const TAILNET_HOST_ARG := "--tailnet-host"
const TAILNET_PORT_ARG := "--tailnet-port"
const TAILNET_DEFAULT_PORT := 8910
const TAILNET_MAX_HOST_LENGTH := 128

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

# --- UPnP port mapping state (hosting only; local UI state, never networked) -----------
var _upnp_status: Dictionary = {
	"state": "idle", "port": 0, "mode": "", "mapped": false,
	"external_ip": "", "lan_ip": "", "join_address": "", "lan_address": "",
	"cgnat": false, "gateway": "", "error": "", "result": "",
}
var _upnp_token: int = 0                     # generation guard for async mapping results
var _upnp_pending_fake: Dictionary = {}      # deferred sync run for injected fake mappers
var _upnp_threads: Array[Dictionary] = []    # worker threads: {thread, token, port, mapper}
var _upnp_active_mapper: Variant = null      # mapper used for the current host attempt
var _upnp_mapper_override: Variant = null    # set_upnp_mapper_for_tests()
var _upnp_enabled_override: int = -1         # -1 auto (not headless), 0 disabled, 1 enabled

# --- Private tailnet (Tailscale) host override (local, never persisted/networked) ------
var _tailnet_host: String = ""
var _tailnet_port: int = TAILNET_DEFAULT_PORT
var _tailnet_parsed: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_or_create_profile()
	_connect_multiplayer_signals()
	_ensure_offline_peer()
	_ensure_tailnet_parsed()
	set_process(true)


func _process(_delta: float) -> void:
	if _mode == "connecting" and _connect_deadline_msec > 0 and Time.get_ticks_msec() >= _connect_deadline_msec:
		_fail_connecting("Connection timed out while contacting %s." % _join_target)
	_poll_upnp()


func _exit_tree() -> void:
	_cleanup_upnp_mapping()
	# Reap every worker thread (current or orphaned) before the node is freed.
	for entry in _upnp_threads:
		var th_v: Variant = entry.get("thread")
		if th_v is Thread:
			var th: Thread = th_v as Thread
			if th.is_started():
				th.wait_to_finish()
	_upnp_threads.clear()
	_upnp_pending_fake = {}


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
	# Automatic UPnP/NAT-PMP port mapping for hosting (non-blocking: pending status is
	# emitted now, the discovery runs on a worker Thread and is applied in _process).
	_start_upnp_for_host(port)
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
	# Leaving/replacing a host drops any UPnP mapping (best-effort remove_mapping)
	# and resets the public join status to idle before the new session starts.
	_cleanup_upnp_mapping()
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


## True while this peer is the active host session (including while the UPnP
## mapping is still pending). Convenience for UI that checks host state.
func is_hosting() -> bool:
	return _mode == "hosting"


# ===========================================================================
# Private tailnet (Tailscale) host config (friend-only launcher user args)
# ===========================================================================

## Parses `--tailnet-host=<host>` / `--tailnet-port=<port>` (also accepts the
## space-separated pairs `--tailnet-host <host>` / `--tailnet-port <port>`) from a
## user-args list. Unknown tokens are ignored. Duplicate flags: last occurrence wins
## (a later invalid value clears the host / resets the port to the 8910 default).
## Returns {host: String ("" when not configured), port: int (1..65535, default 8910)}.
static func parse_tailnet_args(args: PackedStringArray) -> Dictionary:
	var host: String = ""
	var port: int = TAILNET_DEFAULT_PORT
	var i: int = 0
	var count: int = args.size()
	while i < count:
		var arg: String = str(args[i]).strip_edges()
		if arg == TAILNET_HOST_ARG or arg == TAILNET_PORT_ARG:
			var value: String = ""
			var advance: int = 1
			if i + 1 < count:
				var next_arg: String = str(args[i + 1])
				if not _is_tailnet_flag(next_arg):
					value = next_arg
					advance = 2
			if arg == TAILNET_HOST_ARG:
				host = sanitize_tailnet_host(value)
			else:
				port = _tailnet_port_or_default(value)
			i += advance
			continue
		if arg.begins_with(TAILNET_HOST_ARG + "="):
			host = sanitize_tailnet_host(arg.substr(TAILNET_HOST_ARG.length() + 1))
			i += 1
			continue
		if arg.begins_with(TAILNET_PORT_ARG + "="):
			port = _tailnet_port_or_default(arg.substr(TAILNET_PORT_ARG.length() + 1))
			i += 1
			continue
		i += 1
	return {"host": host, "port": port}


## Trims and validates a tailnet host: 1..128 chars, only [A-Za-z0-9._:-] (no
## spaces/slashes/other characters); one trailing dot (FQDN form) is stripped.
## Returns "" for invalid/empty input.
static func sanitize_tailnet_host(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s.length() < 1 or s.length() > TAILNET_MAX_HOST_LENGTH:
		return ""
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
		if s == "":
			return ""
	for ci in s.length():
		var c: int = s.unicode_at(ci)
		var ok: bool = (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 46 or c == 95 or c == 58 or c == 45
		if not ok:
			return ""
	return s


static func _is_tailnet_flag(raw: String) -> bool:
	var a: String = raw.strip_edges()
	return a == TAILNET_HOST_ARG or a == TAILNET_PORT_ARG or a.begins_with(TAILNET_HOST_ARG + "=") or a.begins_with(TAILNET_PORT_ARG + "=")


## Parses a decimal port in 1..65535; anything else falls back to 8910.
static func _tailnet_port_or_default(raw: String) -> int:
	var s: String = raw.strip_edges()
	if s.length() < 1 or s.length() > 5:
		return TAILNET_DEFAULT_PORT
	var all_digits: bool = true
	for ci in s.length():
		var c: int = s.unicode_at(ci)
		if c < 48 or c > 57:
			all_digits = false
			break
	if not all_digits:
		return TAILNET_DEFAULT_PORT
	var v: int = int(s)
	if v < 1 or v > 65535:
		return TAILNET_DEFAULT_PORT
	return v


## Lazily parses OS.get_cmdline_user_args() once (also done in _ready()).
func _ensure_tailnet_parsed() -> void:
	if _tailnet_parsed:
		return
	_tailnet_parsed = true
	var parsed: Dictionary = parse_tailnet_args(OS.get_cmdline_user_args())
	_tailnet_host = str(parsed.get("host", ""))
	_tailnet_port = int(parsed.get("port", TAILNET_DEFAULT_PORT))


## Tailnet host override from the launcher user args ("" when not configured).
func get_tailnet_host() -> String:
	_ensure_tailnet_parsed()
	return _tailnet_host


## Tailnet port (default 8910; only meaningful together with get_tailnet_host()).
func get_tailnet_port() -> int:
	_ensure_tailnet_parsed()
	return _tailnet_port


## "host:port" when a tailnet host is configured, else "".
func get_tailnet_address() -> String:
	_ensure_tailnet_parsed()
	if _tailnet_host == "":
		return ""
	return "%s:%d" % [_tailnet_host, _tailnet_port]


## True when a valid tailnet host override is configured.
func is_tailnet_configured() -> bool:
	_ensure_tailnet_parsed()
	return _tailnet_host != ""


## Test/UI hook: sets (or clears with an empty/invalid host) the tailnet override in
## memory only — never persisted or networked. Marks the user-arg parse as done.
func set_tailnet_for_tests(host: String, port: int = TAILNET_DEFAULT_PORT) -> void:
	_tailnet_parsed = true
	_tailnet_host = sanitize_tailnet_host(host)
	if port < 1 or port > 65535:
		_tailnet_port = TAILNET_DEFAULT_PORT
	else:
		_tailnet_port = port


# ===========================================================================
# Automatic UPnP/NAT-PMP port mapping (hosting; local UI state)
# ===========================================================================

## Current UPnP / public join status (always a fresh copy). Shape:
## {state: "idle"|"pending"|"ready"|"failed", port: int, mode: "hosting"|"",
##  mapped: bool, external_ip: String, lan_ip: String, join_address: String,
##  lan_address: String, cgnat: bool, gateway: String, error: String,
##  result: String}
##  - idle:    default (offline / client / after leaving a host)
##  - pending: mapping request in flight (mode "hosting", port, lan_ip/lan_address set)
##  - ready:   mapped == true, a public external_ip was read, join_address = ip:port
##  - failed:  error/result explain why; join_address is "" (use lan_address/manual IP)
func get_upnp_status() -> Dictionary:
	return _upnp_status.duplicate(true)


## Public join info for the host (same dictionary as get_upnp_status()).
func get_host_join_info() -> Dictionary:
	return get_upnp_status()


## True while a UPnP discovery/mapping request for the current host is in flight.
func is_upnp_busy() -> bool:
	if str(_upnp_status.get("state", "idle")) == "pending":
		return true
	if not _upnp_pending_fake.is_empty():
		return true
	for entry in _upnp_threads:
		var th_v: Variant = entry.get("thread")
		if th_v is Thread and (th_v as Thread).is_alive() and int(entry.get("token", -1)) == _upnp_token:
			return true
	return false


## First private, non-loopback IPv4 LAN address (192.168.*, then 10.*, then
## 172.16-31.*) from IP.get_local_addresses(), or "" when none exists.
func get_lan_ip() -> String:
	var candidates: Array[String] = []
	for addr in IP.get_local_addresses():
		var s: String = str(addr).strip_edges()
		var kind: String = _private_lan_ipv4_kind(s)
		if kind != "" and not candidates.has(s):
			candidates.append(s)
	for kind in ["192.168", "10", "172"]:
		for s in candidates:
			if _private_lan_ipv4_kind(s) == kind:
				return s
	return ""


## Test hook: inject a fake mapper (Object with discover_and_map(port, timeout_ms)
## and optionally remove_mapping(port)). Fake mappers run deferred on the next
## _process tick even in headless builds, so tests never touch real UPnP/network.
func set_upnp_mapper_for_tests(mapper: Object) -> void:
	_upnp_mapper_override = mapper
	_upnp_pending_fake = {}


## Test hook: force UPnP enabled/disabled (false also marks the host status failed
## with "UPnP disabled"). reset_upnp_test_hooks() restores the production default
## (real mapper only when not headless).
func set_upnp_enabled_for_tests(enabled: bool) -> void:
	_upnp_enabled_override = 1 if enabled else 0


## Clears both test hooks and restores the production default (no fake mapper,
## real mapper auto-runs only when not headless).
func reset_upnp_test_hooks() -> void:
	_upnp_mapper_override = null
	_upnp_enabled_override = -1
	_upnp_pending_fake = {}


## Starts the non-blocking UPnP mapping attempt for a freshly started host.
func _start_upnp_for_host(port: int) -> void:
	# Drop any previous mapping first.
	_cleanup_upnp_mapping()
	_upnp_token += 1
	var token: int = _upnp_token
	var lan: String = get_lan_ip()
	var lan_addr: String = ""
	if lan != "":
		lan_addr = "%s:%d" % [lan, port]
	# Cases where no mapping attempt will run at all: publish a single failed status
	# (never a transient pending) so UI shows the clear reason immediately.
	if not _upnp_should_run():
		var why: String = UPNP_DISABLED_ERROR
		var label: String = "UPnP disabled"
		if _upnp_enabled_override != 0 and _is_headless_display():
			why = UPNP_HEADLESS_ERROR
			label = "UPnP unavailable"
		_upnp_status = {
			"state": "failed", "port": port, "mode": "hosting", "mapped": false,
			"external_ip": "", "lan_ip": lan, "join_address": "", "lan_address": lan_addr,
			"cgnat": false, "gateway": "", "error": why, "result": label,
		}
		_upnp_emit()
		return
	var use_fake: bool = _upnp_mapper_override != null and is_instance_valid(_upnp_mapper_override)
	var mapper_v: Variant = null
	if use_fake:
		mapper_v = _upnp_mapper_override
	else:
		mapper_v = _create_upnp_mapper()
	if mapper_v == null or not is_instance_valid(mapper_v) or not (mapper_v is Object) or not (mapper_v as Object).has_method("discover_and_map"):
		_upnp_status = {
			"state": "failed", "port": port, "mode": "hosting", "mapped": false,
			"external_ip": "", "lan_ip": lan, "join_address": "", "lan_address": lan_addr,
			"cgnat": false, "gateway": "", "error": "UPnP mapper is unavailable", "result": "UNAVAILABLE",
		}
		_upnp_emit()
		return
	# A mapping attempt will run: publish pending immediately (UI shows progress), the
	# result is applied later in _process (deferred fake or worker Thread).
	_upnp_status = {
		"state": "pending", "port": port, "mode": "hosting", "mapped": false,
		"external_ip": "", "lan_ip": lan, "join_address": "", "lan_address": lan_addr,
		"cgnat": false, "gateway": "", "error": "", "result": UPNP_RESULT_PENDING,
	}
	_upnp_emit()
	_upnp_active_mapper = mapper_v
	if use_fake:
		# Deferred fake path: run synchronously on the next _process tick (deterministic,
		# no worker Thread / engine-thread issues for test objects).
		_upnp_pending_fake = {"token": token, "mapper": mapper_v, "port": port}
		return
	var th := Thread.new()
	var err: int = th.start(Callable(self, "_upnp_worker").bind(mapper_v, port, UPNP_DISCOVER_TIMEOUT_MSEC))
	if err != OK:
		_set_upnp_failed(token, false, "", "", false, "Could not start the UPnP worker thread", "THREAD_ERROR")
		return
	_upnp_threads.append({"thread": th, "token": token, "port": port, "mapper": mapper_v})


## Worker Thread entry point: runs the (real or forced) mapper off the main thread
## and returns its result dictionary through Thread.wait_to_finish().
func _upnp_worker(mapper_v: Variant, port: int, timeout_ms: int) -> Variant:
	if mapper_v == null or not is_instance_valid(mapper_v) or not (mapper_v is Object):
		return null
	var mapper: Object = mapper_v as Object
	if not mapper.has_method("discover_and_map"):
		return null
	return mapper.call("discover_and_map", port, timeout_ms)


## Production mapper instance (UpnpMapper from scripts/net/upnp_mapper.gd).
func _create_upnp_mapper() -> Object:
	var scr: Script = load(UPNP_MAPPER_SCRIPT) as Script
	if scr == null:
		return null
	var inst_v: Variant = scr.new()
	if inst_v is Object:
		return inst_v as Object
	return null


## Per-frame UPnP polling (called from _process; non-blocking): runs a deferred fake
## mapper once, reaps finished worker threads, applies the active result and undoes
## any mapping created by an orphaned (left/restarted host) worker.
func _poll_upnp() -> void:
	if not _upnp_pending_fake.is_empty():
		var pf: Dictionary = _upnp_pending_fake
		_upnp_pending_fake = {}
		var pf_token: int = int(pf.get("token", -1))
		if pf_token == _upnp_token and _mode == "hosting" and str(_upnp_status.get("state", "")) == "pending":
			var pf_result: Variant = _call_upnp_discover(pf.get("mapper", null), int(pf.get("port", 0)))
			_apply_upnp_result(pf_token, pf_result)
	if _upnp_threads.is_empty():
		return
	var keep: Array[Dictionary] = []
	for entry in _upnp_threads:
		var th_v: Variant = entry.get("thread")
		if not (th_v is Thread):
			continue
		var th: Thread = th_v as Thread
		if th.is_alive():
			keep.append(entry)
			continue
		var res: Variant = th.wait_to_finish()
		var token: int = int(entry.get("token", -1))
		var entry_port: int = int(entry.get("port", 0))
		var entry_mapper: Variant = entry.get("mapper", null)
		if token == _upnp_token and _mode == "hosting" and str(_upnp_status.get("state", "")) == "pending":
			_apply_upnp_result(token, res)
		else:
			_undo_orphan_upnp(entry_mapper, entry_port, res)
	_upnp_threads = keep


## Calls a mapper's discover_and_map() safely (missing method / null -> failed map).
func _call_upnp_discover(mapper_v: Variant, port: int) -> Variant:
	if mapper_v == null or not is_instance_valid(mapper_v) or not (mapper_v is Object):
		return {"ok": false, "mapped": false, "external_ip": "", "gateway": "", "error": "UPnP mapper is unavailable", "code": -1, "result_name": "UNAVAILABLE", "cgnat": false}
	var mapper: Object = mapper_v as Object
	if not mapper.has_method("discover_and_map"):
		return {"ok": false, "mapped": false, "external_ip": "", "gateway": "", "error": "UPnP mapper is unavailable", "code": -1, "result_name": "UNAVAILABLE", "cgnat": false}
	return mapper.call("discover_and_map", port, UPNP_DISCOVER_TIMEOUT_MSEC)


## Best-effort removal of a mapping created by an orphaned (stale-token) worker.
func _undo_orphan_upnp(mapper_v: Variant, port: int, raw: Variant) -> void:
	if not (raw is Dictionary) or port <= 0:
		return
	var d: Dictionary = raw
	if not bool(d.get("mapped", false)):
		return
	if mapper_v != null and is_instance_valid(mapper_v) and (mapper_v is Object):
		var mapper: Object = mapper_v as Object
		if mapper.has_method("remove_mapping"):
			mapper.call("remove_mapping", port)


## Applies a mapper result to the pending status (emits upnp_status_changed).
## Ready requires ok + mapped + a public external IP (not CGNAT/private/invalid).
func _apply_upnp_result(token: int, raw: Variant) -> void:
	if token != _upnp_token or _mode != "hosting" or str(_upnp_status.get("state", "")) != "pending":
		return
	var port: int = int(_upnp_status.get("port", 0))
	var lan: String = str(_upnp_status.get("lan_ip", ""))
	var lan_addr: String = str(_upnp_status.get("lan_address", ""))
	if not (raw is Dictionary):
		_upnp_status = {
			"state": "failed", "port": port, "mode": "hosting", "mapped": false,
			"external_ip": "", "lan_ip": lan, "join_address": "", "lan_address": lan_addr,
			"cgnat": false, "gateway": "", "error": "UPnP mapper returned an invalid result",
			"result": "INVALID_RESULT",
		}
		_upnp_emit()
		return
	var d: Dictionary = raw
	var mapped: bool = bool(d.get("mapped", false))
	var ok_flag: bool = bool(d.get("ok", false))
	var external_ip: String = str(d.get("external_ip", "")).strip_edges()
	var gateway: String = str(d.get("gateway", ""))
	var cgnat_flag: bool = bool(d.get("cgnat", false))
	var err_text: String = str(d.get("error", "")).strip_edges()
	var result_name: String = str(d.get("result_name", "")).strip_edges()
	if result_name == "SUCCESS":
		result_name = UPNP_RESULT_OK
	var ip_class: String = "invalid"
	if external_ip != "":
		ip_class = _upnp_classify_external_ip(external_ip)
	if ip_class == "cgnat" or ip_class == "private":
		cgnat_flag = true
	var next: Dictionary = {
		"state": "failed", "port": port, "mode": "hosting", "mapped": mapped,
		"external_ip": external_ip, "lan_ip": lan, "join_address": "", "lan_address": lan_addr,
		"cgnat": cgnat_flag, "gateway": gateway, "error": "", "result": "",
	}
	if ok_flag and mapped and external_ip != "" and not cgnat_flag and ip_class == "public":
		next["state"] = "ready"
		next["join_address"] = "%s:%d" % [external_ip, port]
		next["error"] = ""
		next["result"] = result_name if result_name != "" else UPNP_RESULT_OK
	elif mapped and (cgnat_flag or ip_class == "cgnat" or ip_class == "private"):
		next["state"] = "failed"
		next["cgnat"] = true
		next["error"] = err_text if err_text != "" else UPNP_CGNAT_ERROR
		next["result"] = result_name if (result_name != "" and result_name != UPNP_RESULT_OK) else "CGNAT"
	elif mapped and (external_ip == "" or ip_class == "invalid"):
		next["state"] = "failed"
		next["cgnat"] = false
		next["error"] = err_text if err_text != "" else UPNP_NO_EXTERNAL_IP_ERROR
		next["result"] = result_name if (result_name != "" and result_name != UPNP_RESULT_OK) else "NO_EXTERNAL_IP"
	else:
		next["state"] = "failed"
		next["error"] = err_text if err_text != "" else "UPnP mapping failed"
		next["result"] = result_name if result_name != "" else "FAILED"
	_upnp_status = next
	_upnp_emit()


## Marks the pending status failed (guard: only for the current token/host attempt).
func _set_upnp_failed(token: int, mapped: bool, external_ip: String, gateway: String, cgnat_flag: bool, error_text: String, result_label: String) -> void:
	if token != _upnp_token or _mode != "hosting" or str(_upnp_status.get("state", "")) != "pending":
		return
	_upnp_status["state"] = "failed"
	_upnp_status["mapped"] = mapped
	_upnp_status["external_ip"] = external_ip
	_upnp_status["gateway"] = gateway
	_upnp_status["cgnat"] = cgnat_flag
	_upnp_status["join_address"] = ""
	_upnp_status["error"] = error_text
	_upnp_status["result"] = result_label
	_upnp_emit()


## Stops/detaches UPnP state: cancels deferred fake calls, invalidates pending worker
## results (they are reaped and undone in _process/_exit_tree), best-effort removes
## the active mapping when it was mapped, resets status to idle and emits the change.
func _cleanup_upnp_mapping() -> void:
	var prev_state: String = str(_upnp_status.get("state", "idle"))
	var prev_port: int = int(_upnp_status.get("port", 0))
	var was_mapped: bool = bool(_upnp_status.get("mapped", false))
	_upnp_pending_fake = {}
	_upnp_token += 1
	if was_mapped and prev_port > 0:
		var mapper_v: Variant = _upnp_active_mapper
		if mapper_v != null and is_instance_valid(mapper_v) and (mapper_v is Object):
			var mapper: Object = mapper_v as Object
			if mapper.has_method("remove_mapping"):
				mapper.call("remove_mapping", prev_port)
	_upnp_active_mapper = null
	_upnp_status = _make_idle_upnp_status()
	if prev_state != "idle":
		_upnp_emit()


func _make_idle_upnp_status() -> Dictionary:
	return {
		"state": "idle", "port": 0, "mode": "", "mapped": false,
		"external_ip": "", "lan_ip": "", "join_address": "", "lan_address": "",
		"cgnat": false, "gateway": "", "error": "", "result": "",
	}


func _upnp_emit() -> void:
	upnp_status_changed.emit(get_upnp_status())


## Production default: real UPnP only when not headless (or forced by a test hook).
func _upnp_should_run() -> bool:
	if _upnp_enabled_override == 0:
		return false
	if _upnp_mapper_override != null and is_instance_valid(_upnp_mapper_override):
		return true
	if _upnp_enabled_override == 1:
		return true
	return not _is_headless_display()


func _is_headless_display() -> bool:
	return GameConfig.is_headless() or DisplayServer.get_name() == "headless"


## Same classification as UpnpMapper.classify_external_ip(): "public"|"cgnat"|
## "private"|"invalid". Kept local so NetworkManager never depends on the mapper
## class being compiled/registered.
static func _upnp_classify_external_ip(ip: String) -> String:
	var s: String = ip.strip_edges()
	if s == "":
		return "invalid"
	var parts: PackedStringArray = s.split(".", true)
	if parts.size() != 4:
		return "invalid"
	var oct: Array[int] = [0, 0, 0, 0]
	for i in 4:
		var p: String = parts[i]
		if p.length() == 0 or p.length() > 3:
			return "invalid"
		for ci in p.length():
			var c: int = p.unicode_at(ci)
			if c < 48 or c > 57:
				return "invalid"
		var v: int = int(p)
		if v < 0 or v > 255:
			return "invalid"
		oct[i] = v
	var a: int = oct[0]
	var b: int = oct[1]
	if a == 0 or a >= 224:
		return "invalid"
	if a == 127 or a == 10:
		return "private"
	if a == 172 and b >= 16 and b <= 31:
		return "private"
	if a == 192 and b == 168:
		return "private"
	if a == 169 and b == 254:
		return "private"
	if a == 100 and b >= 64 and b <= 127:
		return "cgnat"
	return "public"


## Returns "192.168"|"10"|"172" for RFC1918 IPv4 strings, else "" (loopback,
## link-local, public, IPv6 and malformed addresses are rejected).
static func _private_lan_ipv4_kind(ip: String) -> String:
	var s: String = ip.strip_edges()
	var parts: PackedStringArray = s.split(".", true)
	if parts.size() != 4:
		return ""
	var oct: Array[int] = [0, 0, 0, 0]
	for i in 4:
		var p: String = parts[i]
		if p.length() == 0 or p.length() > 3:
			return ""
		for ci in p.length():
			var c: int = p.unicode_at(ci)
			if c < 48 or c > 57:
				return ""
		var v: int = int(p)
		if v < 0 or v > 255:
			return ""
		oct[i] = v
	if oct[0] == 192 and oct[1] == 168:
		return "192.168"
	if oct[0] == 10:
		return "10"
	if oct[0] == 172 and oct[1] >= 16 and oct[1] <= 31:
		return "172"
	return ""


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


## Host only: sets every registered player's alive flag in one roster broadcast (used by
## the emergency squad reboot when all units were dead).
func set_all_players_alive(alive: bool) -> void:
	if not is_host():
		return
	var changed: bool = false
	for pid in _players.keys():
		var entry: Dictionary = _players[pid]
		if bool(entry.get("alive", true)) != alive:
			entry["alive"] = alive
			_players[pid] = entry
			changed = true
		if int(pid) == 1:
			_local_alive = alive
	if changed:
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
