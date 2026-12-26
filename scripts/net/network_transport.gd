class_name NetworkTransport
extends RefCounted
## Echo Descent — abstract network transport interface (ROADMAP §1.5 / §5.1).
##
## NetworkManager only talks to this interface, so the concrete multiplayer peer
## (ENet today, SteamMultiplayerPeer later) can be swapped without touching the
## roster, RPC or profile code.
##
## Concrete implementations:
##   - EnetTransport        (ENetMultiplayerPeer, direct IP host/join)
##   - SteamTransportStub   (future SteamMultiplayerPeer, App ID 480)
##
## Lifecycle: create_server()/create_client() -> get_peer() handed to
## MultiplayerAPI.multiplayer_peer -> close() and drop the transport.

## Opens a listening server on `port` (0 lets the OS pick a free port) for at most
## `max_clients` remote peers. Returns true on success; see get_last_error().
func create_server(_port: int, _max_clients: int) -> bool:
	return false


## Starts a client connection to `ip`:`port`. Returns true when the attempt has
## started (completion/failure is reported through MultiplayerAPI signals).
func create_client(_ip: String, _port: int) -> bool:
	return false


## Closes the peer (if any) and releases its resources. Safe to call repeatedly.
func close() -> void:
	pass


## Returns the active MultiplayerPeer, or null when not active.
func get_peer() -> MultiplayerPeer:
	return null


## True when this transport is an active listening server.
func is_server() -> bool:
	return false


## Short transport identifier for logs/debug (e.g. "enet", "steam_stub").
func get_transport_name() -> String:
	return "abstract"


## Human-readable reason for the last create_server()/create_client() failure.
func get_last_error() -> String:
	return "Transport is abstract and cannot open sessions."
