class_name SteamTransportStub
extends NetworkTransport
## Echo Descent — Steam transport placeholder (ROADMAP §1.5 / §5.1).
##
## The shipping Milestone 1-8 build uses ENet direct IP (EnetTransport). This stub
## reserves the swap point for a Steam build; every create call fails cleanly with a
## descriptive reason so NetworkManager can surface it (host_failed / join_failed).
##
## Future swap (documented contract, not implemented here):
##   1. Use a Steam-enabled Godot build (GodotSteam + Steam Multiplayer Peer plugin).
##   2. Initialise Steam with App ID 480 (Spacewar, the public test app) or the
##      product's real App ID, and call Steam.init() during boot.
##   3. create_server(port, max_clients): create a `SteamMultiplayerPeer` and call
##      `create_host(0, STEAM_APP_ID, virtual_port)` (Steam networking is NAT
##      punch-through via Steam IDs, so the IP/port arguments map to a virtual port).
##   4. create_client(ip, port): parse `ip` as a SteamID64 (or resolve it through a
##      Steam lobby) and call `create_client(steam_id_64, virtual_port)`.
##   5. Return that peer from get_peer(). NetworkManager, roster, profile, RPCs and
##      VoiceService need no changes because they only depend on NetworkTransport
##      and MultiplayerPeer.
##
## Until then: create_server()/create_client() return false and get_last_error()
## explains why.

const STEAM_APP_ID := 480
const TRANSPORT_NAME := "steam_stub"
const NOT_AVAILABLE_REASON := "Steam transport is not available in this build: SteamMultiplayerPeer/GodotSteam is not integrated yet (planned App ID 480). Use ENet direct IP instead."

var _last_error: String = NOT_AVAILABLE_REASON


func create_server(_port: int, _max_clients: int) -> bool:
	_last_error = NOT_AVAILABLE_REASON
	return false


func create_client(_ip: String, _port: int) -> bool:
	_last_error = NOT_AVAILABLE_REASON
	return false


func close() -> void:
	pass


func get_peer() -> MultiplayerPeer:
	return null


func is_server() -> bool:
	return false


## Always false in this build; future Steam builds return true once Steam is ready.
func is_available() -> bool:
	return false


func get_transport_name() -> String:
	return TRANSPORT_NAME


func get_last_error() -> String:
	return _last_error
