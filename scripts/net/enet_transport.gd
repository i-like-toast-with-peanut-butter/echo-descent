class_name EnetTransport
extends NetworkTransport
## Echo Descent — ENet transport (ENetMultiplayerPeer) for direct-IP host/join.
##
## Used by NetworkManager for the 8-player ENet sessions (host + up to 7 clients;
## the lobby limit itself is enforced by NetworkManager, this class only clamps to
## ENet's own hard limit). Servers bind to the wildcard address "*" so both LAN and
## port-forwarded connections work.

const TRANSPORT_NAME := "enet"
const MIN_PORT := 0            # low-level transport allows 0 (OS-assigned); NetworkManager enforces 1024-65535
const MAX_PORT := 65535
const MIN_CLIENTS := 1
const MAX_CLIENTS := 4095      # ENet hard limit on connected peers

var _peer: ENetMultiplayerPeer = null
var _is_server: bool = false
var _last_error: String = ""


func create_server(port: int, max_clients: int) -> bool:
	close()
	if port < MIN_PORT or port > MAX_PORT:
		_last_error = "Invalid port %d (must be between %d and %d)." % [port, MIN_PORT, MAX_PORT]
		return false
	var clients: int = clampi(max_clients, MIN_CLIENTS, MAX_CLIENTS)
	var peer := ENetMultiplayerPeer.new()
	# Bind to all interfaces (wildcard "*").
	peer.set_bind_ip("*")
	var err: int = peer.create_server(port, clients)
	if err != OK:
		_last_error = "Could not open ENet server on port %d (the port may already be in use or blocked): %s" % [port, _error_text(err)]
		peer.close()
		return false
	_peer = peer
	_is_server = true
	_last_error = ""
	return true


func create_client(ip: String, port: int) -> bool:
	close()
	var address: String = ip.strip_edges()
	if address.is_empty():
		_last_error = "Host address is empty."
		return false
	if port < 1 or port > MAX_PORT:
		_last_error = "Invalid port %d (must be between 1 and %d)." % [port, MAX_PORT]
		return false
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client(address, port)
	if err != OK:
		_last_error = "Could not start ENet client to %s:%d: %s" % [address, port, _error_text(err)]
		peer.close()
		return false
	_peer = peer
	_is_server = false
	_last_error = ""
	return true


func close() -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	_is_server = false


func get_peer() -> MultiplayerPeer:
	return _peer


func is_server() -> bool:
	return _is_server and _peer != null


## True while the peer is connecting, connected or hosting.
func is_active() -> bool:
	return _peer != null and _peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


func get_transport_name() -> String:
	return TRANSPORT_NAME


func get_last_error() -> String:
	return _last_error


static func _error_text(err: int) -> String:
	var text: String = error_string(err)
	if text.is_empty():
		return "error %d" % err
	return "%s (%d)" % [text, err]
