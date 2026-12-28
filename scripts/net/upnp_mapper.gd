class_name UpnpMapper
extends RefCounted
## Echo Descent — UPnP/NAT-PMP port mapping helper (owned by NetworkAndVOIPAgent).
##
## Pure, headless-safe wrapper around Godot's UPNP / UPNPDevice (UPnP IGD + NAT-PMP
## via the OS/UPNP module): discovers an InternetGatewayDevice, maps one UDP port
## for hosting (external = internal = port, "Echo Descent", permanent lease 0),
## queries the router's external IP and classifies it (public / CGNAT / private).
## No downloads, no router login, no UI; NetworkManager runs discover_and_map() on
## a worker Thread when hosting (never blocks host_game) and injects fakes in tests.
##
## Engine classes are looked up dynamically via ClassDB ("UPNP") so the script
## loads and no-ops safely in builds without the UPNP module. Errors are returned
## in the result dictionary (never thrown); nothing sensitive is logged.

const UPNP_CLASS := "UPNP"
const UPNP_DEVICE_FILTER := "InternetGatewayDevice"
const UPNP_DISCOVER_TTL := 2
const MAPPING_DESCRIPTION := "Echo Descent"
const MAPPING_PROTOCOL := "UDP"
const MAPPING_LEASE_SECONDS := 0          # permanent lease (some routers require 0)
const FALLBACK_GATEWAY_LABEL := "UPnP gateway"
const RESULT_SUCCESS := 0                 # UPNP.UPNP_RESULT_SUCCESS

# Negative result codes used when no UPNP mapping call was made.
const CODE_UNAVAILABLE := -1
const CODE_DISCOVERY_FAILED := -2
const CODE_NO_GATEWAY := -3
const CODE_NO_EXTERNAL_IP := -4
const CODE_CGNAT := -5
const CODE_INVALID_RESULT := -6

const CGNAT_ERROR := "ISP CGNAT detected — UPnP mapping is not reachable from the internet"
const NO_EXTERNAL_IP_ERROR := "UPnP mapped port but could not read external IP"

## UPNP.RESULT_* code -> label (0..28 from Godot's upnp.h) plus our negative codes.
const RESULT_NAMES := {
	0: "SUCCESS",
	1: "NOT_AUTHORIZED",
	2: "PORT_MAPPING_NOT_FOUND",
	3: "INCONSISTENT_PARAMETERS",
	4: "NO_SUCH_ENTRY_IN_ARRAY",
	5: "ACTION_FAILED",
	6: "SRC_IP_WILDCARD_NOT_PERMITTED",
	7: "EXT_PORT_WILDCARD_NOT_PERMITTED",
	8: "INT_PORT_WILDCARD_NOT_PERMITTED",
	9: "REMOTE_HOST_MUST_BE_WILDCARD",
	10: "EXT_PORT_MUST_BE_WILDCARD",
	11: "NO_PORT_MAPS_AVAILABLE",
	12: "CONFLICT_WITH_OTHER_MECHANISM",
	13: "CONFLICT_WITH_OTHER_MAPPING",
	14: "SAME_PORT_VALUES_REQUIRED",
	15: "ONLY_PERMANENT_LEASE_SUPPORTED",
	16: "INVALID_GATEWAY",
	17: "INVALID_PORT",
	18: "INVALID_PROTOCOL",
	19: "INVALID_DURATION",
	20: "INVALID_ARGS",
	21: "INVALID_RESPONSE",
	22: "INVALID_PARAM",
	23: "HTTP_ERROR",
	24: "SOCKET_ERROR",
	25: "MEM_ALLOC_ERROR",
	26: "NO_GATEWAY",
	27: "NO_DEVICES",
	28: "UNKNOWN_ERROR",
	-1: "UNAVAILABLE",
	-2: "DISCOVERY_FAILED",
	-3: "NO_GATEWAY",
	-4: "NO_EXTERNAL_IP",
	-5: "CGNAT",
	-6: "INVALID_RESULT",
}

## Last discovered UPNP client (for remove_mapping()/diagnostics). Untyped so the
## script still parses/loads when the UPNP engine class is absent.
var _last_upnp: Variant = null
var _last_gateway: Variant = null
var _last_port: int = 0


## Discovers the UPnP InternetGatewayDevice and maps `port` UDP (external =
## internal = port, permanent lease). Synchronous — call from a worker Thread.
## Returns: {ok, mapped, external_ip, gateway, error, code, result_name, cgnat}.
##  - ok: true only when the mapping succeeded AND external_ip is a public IPv4.
##  - mapped: true when add_port_mapping() returned UPNP_RESULT_SUCCESS (even if
##    the external IP turns out to be CGNAT/private or unreadable).
##  - cgnat: true when the external IP is CGNAT/private/loopback/link-local.
## Never throws/crashes: missing UPNP module, no gateway, mapping or HTTP errors
## are reported via ok=false + error/code/result_name.
func discover_and_map(port: int, timeout_ms: int = 1500) -> Dictionary:
	var out: Dictionary = {
		"ok": false,
		"mapped": false,
		"external_ip": "",
		"gateway": "",
		"error": "",
		"code": CODE_UNAVAILABLE,
		"result_name": "UNAVAILABLE",
		"cgnat": false,
	}
	if port < 1 or port > 65535:
		out["error"] = "Invalid port %d for UPnP mapping" % port
		out["code"] = CODE_INVALID_RESULT
		out["result_name"] = "INVALID_PORT"
		return out
	if not ClassDB.class_exists(UPNP_CLASS):
		out["error"] = "UPnP is not available in this build"
		return out
	var upnp: Variant = ClassDB.instantiate(UPNP_CLASS)
	if upnp == null or not (upnp is Object):
		out["error"] = "Could not create the UPnP client"
		return out
	var upnp_obj: Object = upnp as Object
	var t_ms: int = clampi(timeout_ms, 50, 10000)
	var found_v: Variant = upnp_obj.call("discover", t_ms, UPNP_DISCOVER_TTL, UPNP_DEVICE_FILTER)
	var found: int = 0
	if found_v is int or found_v is float:
		found = int(found_v)
	var gateway: Object = _pick_gateway(upnp_obj)
	if gateway == null:
		out["code"] = CODE_NO_GATEWAY if found > 0 else CODE_DISCOVERY_FAILED
		out["result_name"] = "NO_GATEWAY" if found > 0 else "DISCOVERY_FAILED"
		out["error"] = "No valid UPnP gateway found on the local network" if found <= 0 else "No valid UPnP gateway responded"
		return out
	_last_upnp = upnp_obj
	_last_gateway = gateway
	var gw_label: String = _gateway_label(gateway)
	out["gateway"] = gw_label
	var res_v: Variant = gateway.call("add_port_mapping", port, port, MAPPING_DESCRIPTION, MAPPING_PROTOCOL, MAPPING_LEASE_SECONDS)
	var res_code: int = CODE_INVALID_RESULT
	if res_v is int or res_v is float:
		res_code = int(res_v)
	out["code"] = res_code
	out["result_name"] = result_name_for(res_code)
	if res_code != RESULT_SUCCESS:
		out["error"] = "UPnP port mapping failed: %s (%d)" % [result_name_for(res_code), res_code]
		return out
	_last_port = port
	out["mapped"] = true
	# External address: UPNP.query_external_address(), fallback to the gateway directly.
	var ext: String = ""
	var q_v: Variant = upnp_obj.call("query_external_address")
	if q_v is String:
		ext = (q_v as String).strip_edges()
	if ext == "":
		var g_v: Variant = gateway.call("query_external_address")
		if g_v is String:
			ext = (g_v as String).strip_edges()
	out["external_ip"] = ext
	var ip_class: String = classify_external_ip(ext)
	if ip_class == "cgnat" or ip_class == "private":
		out["cgnat"] = true
		out["ok"] = false
		out["error"] = CGNAT_ERROR
		out["code"] = CODE_CGNAT
		out["result_name"] = "CGNAT"
		return out
	if ext == "" or ip_class == "invalid":
		out["ok"] = false
		out["error"] = NO_EXTERNAL_IP_ERROR
		out["code"] = CODE_NO_EXTERNAL_IP
		out["result_name"] = "NO_EXTERNAL_IP"
		return out
	out["ok"] = true
	out["error"] = ""
	out["result_name"] = "SUCCESS"
	return out


## Best-effort removal of a previously mapped UDP port on the stored discovered
## UPNP object. Does NOT rediscover; returns false when UPNP/mapping/the stored
## client is unavailable or the router rejects the delete.
func remove_mapping(port: int) -> bool:
	if port < 1 or port > 65535:
		return false
	if not ClassDB.class_exists(UPNP_CLASS):
		return false
	if _last_upnp == null or not is_instance_valid(_last_upnp) or not (_last_upnp is Object):
		return false
	var deleted: bool = false
	var upnp_obj: Object = _last_upnp as Object
	if upnp_obj.has_method("delete_port_mapping"):
		var r_v: Variant = upnp_obj.call("delete_port_mapping", port, MAPPING_PROTOCOL)
		if (r_v is int or r_v is float) and int(r_v) == RESULT_SUCCESS:
			deleted = true
	if deleted and port == _last_port:
		_last_port = 0
	return deleted


## Last discovered UPNP client object (or null) — diagnostics/tests only.
func get_last_upnp() -> Object:
	if _last_upnp != null and is_instance_valid(_last_upnp) and _last_upnp is Object:
		return _last_upnp as Object
	return null


## Last discovered gateway device (or null) — diagnostics/tests only.
func get_last_gateway() -> Object:
	if _last_gateway != null and is_instance_valid(_last_gateway) and _last_gateway is Object:
		return _last_gateway as Object
	return null


## Maps a UPNP.RESULT_* (or internal negative) code to a stable label.
static func result_name_for(code: int) -> String:
	if RESULT_NAMES.has(code):
		return str(RESULT_NAMES[code])
	return "UNKNOWN_%d" % code


## Classifies an external IPv4 address string as "public", "cgnat", "private" or
## "invalid":
##   invalid - empty, malformed, out of range, 0.0.0.0/8, multicast/reserved (>=224)
##   private - 10/8, 172.16/12, 192.168/16, 127/8 (loopback), 169.254/16 (link-local)
##   cgnat   - 100.64/10 (RFC 6598 shared address space)
##   public  - everything else
static func classify_external_ip(ip: String) -> String:
	var s: String = ip.strip_edges()
	if s == "":
		return "invalid"
	var parts: PackedStringArray = s.split(".", true)
	if parts.size() != 4:
		return "invalid"
	var octets: Array[int] = [0, 0, 0, 0]
	for i in 4:
		var p: String = parts[i]
		if p.length() == 0 or p.length() > 3:
			return "invalid"
		for ci in p.length():
			var c: int = p.unicode_at(ci)
			if c < 48 or c > 57:
				return "invalid"
		var val: int = int(p)
		if val < 0 or val > 255:
			return "invalid"
		octets[i] = val
	var a: int = octets[0]
	var b: int = octets[1]
	if a == 0:
		return "invalid"
	if a >= 224:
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


## True when the address is CGNAT/private/loopback/link-local/empty/invalid, i.e.
## not a directly reachable public IPv4 endpoint for joiners.
static func is_cgnat_or_private(ip: String) -> bool:
	return classify_external_ip(ip) != "public"


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

## Prefers UPNP.get_gateway(); falls back to the first valid device.
func _pick_gateway(upnp_obj: Object) -> Object:
	if upnp_obj == null:
		return null
	if upnp_obj.has_method("get_gateway"):
		var gw_v: Variant = upnp_obj.call("get_gateway")
		if _is_valid_gateway(gw_v):
			return gw_v as Object
	if upnp_obj.has_method("get_device_count") and upnp_obj.has_method("get_device"):
		var n_v: Variant = upnp_obj.call("get_device_count")
		var count: int = int(n_v) if (n_v is int or n_v is float) else 0
		for i in count:
			var dev_v: Variant = upnp_obj.call("get_device", i)
			if _is_valid_gateway(dev_v):
				return dev_v as Object
	return null


func _is_valid_gateway(dev_v: Variant) -> bool:
	if dev_v == null or not (dev_v is Object):
		return false
	var dev: Object = dev_v as Object
	if not dev.has_method("is_valid_gateway"):
		return false
	var v: Variant = dev.call("is_valid_gateway")
	return v is bool and bool(v)


## Human-friendly gateway label: description / description_url / igd_control_url,
## falling back to "UPnP gateway".
func _gateway_label(gateway: Object) -> String:
	if gateway != null:
		for prop in ["description", "description_url", "igd_control_url"]:
			var v: Variant = gateway.get(prop)
			if v is String and (v as String).strip_edges() != "":
				return (v as String).strip_edges()
	return FALLBACK_GATEWAY_LABEL
