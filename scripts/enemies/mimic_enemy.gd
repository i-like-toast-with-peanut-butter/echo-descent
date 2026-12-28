class_name MimicEnemy
extends BaseEnemy
## Echo Descent — Mimic: copies a roster unit's recon-robot chassis / armor paint, optic face
## and visor, callsign, chest-mounted lamp and the recorded voice pool tied to that unit's
## persistent player_uuid (destroyed units' voices preferred). It stalks prey from a
## distance, speaks through proximity or hijacks the Walkie-Talkie radio channel, and
## closes in for a claw attack once its target is isolated or the AIDirector orders a
## lure/ambush. Contract: ROADMAP.md §4 (1.4), §5.12.

const PLAYER_AVATAR_SCRIPT := "res://scripts/player/player_avatar.gd"

const SHADOW_MIN_DISTANCE := 5.5
## M5 fairness: the stalking band is tighter (5.5-7.0 m, was 5.5-8.5) and the solo isolation
## commit takes ~10 s (was 7 s) so a fresh player gets time to react.
const SHADOW_MAX_DISTANCE := 7.0
const SHADOW_FAR_DISTANCE := 14.0
const LURE_DISTANCE := 3.2
const ISOLATION_COMMIT_TIME := 10.0
const AGGRESSION_CALM_TIME := 4.0
const PREY_REFRESH_TIME := 1.0
const WINDUP_TIME := 0.55
const WINDUP_REACH_SLACK := 0.9
## Lethality retune: a normal claw hits for 40 (3 hits kill a fresh 100 HP player) every 2.1 s.
const CLAW_DAMAGE := 40.0
const ATTACK_COOLDOWN := 2.1
## Execution: when a strike is committed from stalking / an ambush order against a target with no
## other living player within EXECUTION_ISOLATION_RADIUS, the blow is lethal (9999). A teammate
## inside the ring at wind-up start OR at strike resolution, or any stun/damage interrupting the
## wind-up, turns it back into a normal 40-damage claw.
const EXECUTION_DAMAGE := 9999.0
const EXECUTION_ISOLATION_RADIUS := 9.5
## Expansion M1 sighted awareness: a chest-lamp-lit player with clear line of sight is conspicuous
## out to LAMP_SIGHT_RANGE and gets a scoring bonus in prey selection (lamp off = unchanged).
const LAMP_SIGHT_RANGE := 13.0
const LAMP_ALERT_BONUS := 12.0
const DEFAULT_LAMP_RANGE := 12.0
## Copied chest-lamp state is re-read from the copied living player this often (host only).
const LAMP_SYNC_INTERVAL := 0.1
## Battery lamp power (0..1) is only re-replicated when it drifts by more than this.
const LAMP_POWER_EPS := 0.01
const DIRECTIVE_GRACE := 4.0
const ORBIT_SPEED := 0.9
const FX_LUNGE_TIME := 0.28
const DISENGAGE_DISTANCE := 13.0
const DISENGAGE_TIME := 4.0
const VOICE_RETRY_WAIT := 0.45
const VOICE_RETRY_ATTEMPTS := 2
const DEFAULT_SUIT := Color(0.25, 0.4, 0.62)
## Robot chassis variants copied from the target roster entry (mirrors NetworkManager.CHASSIS_IDS /
## ArtLibrary.OPERATOR_BODY_VARIANTS; legacy or unknown values fall back to "recon").
const DEFAULT_CHASSIS := "recon"
const CHASSIS_STYLES: Array[String] = ["recon", "bulwark", "searcher"]

@export var mimic_hearing_range: float = GameConfig.MIMIC_HEARING_RANGE

## Disguise snapshot: {name, callsign, suit_color, visor, chassis, peer_id, flashlight, light_range,
## lamp_power, voice_uuid}. `flashlight` / `light_range` mirror the copied player's real chest-lamp
## state; `lamp_power` (0..1, PlayerController.lamp_power_for_ratio(get_battery_ratio())) mirrors
## its battery-driven lamp brightness (0 when the lamp is off / dead / no source).
var disguise_info: Dictionary = {}
var copied_uuid: String = ""
var voice_uuid: String = ""

var _avatar: Node3D = null
var _avatar_anchor: Node3D = null
var _voice_anchor: Marker3D = null
var _fallback_suit_mat: StandardMaterial3D = null
var _disguise_peer: int = 0
var _disguise_for_id: String = ""
## Replicated chest-lamp parity state (Expansion M1 + battery dimming parity). `_lamp_on` is the
## effective lamp state (also carried by FLAG_LAMP_ON); `_lamp_range` and `_lamp_power` ride the
## reliable "lamp" event + the disguise payload ("power" key). Effective power is 0 when off/dead.
var _lamp_on: bool = false
var _lamp_range: float = DEFAULT_LAMP_RANGE
var _lamp_power: float = 1.0
var _lamp_sync_timer: float = 0.0
var _lamp_syncs: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Prey / hunting
var _prey_node: Node = null
var _prey_peer: int = 0
var _prey_refresh: float = 0.0
var _isolated_time: float = 0.0
var _calm_time: float = 0.0
var _ambush_commit: bool = false
var _disengage_timer: float = 0.0
var _orbit_dir: float = 1.0
var _orbit_flip: float = 0.0
var _noise_peer: int = 0
var _noise_time: float = 0.0
var _noise_events: int = 0

# Attack wind-up
var _windup_remaining: float = -1.0
var _windup_peer: int = 0
## True when the active wind-up is an execution strike (isolated target, committed from stalk /
## ambush) — re-checked at resolution; cancelled by a stun, damage or a teammate arriving.
var _windup_lethal: bool = false
## Set when the Mimic is interrupted (stun / damage) during an ambush commitment: the rest of that
## commitment resolves as normal claws; a fresh commitment / ambush order re-arms executions.
var _execution_disarmed: bool = false

# Director action / hijack state
var _directive_type: String = "silent"
var _directive_mode: String = "proximity"
var _directive_target_peer: int = 0
var _directive_remaining: float = 0.0
var _radio_hijack_remaining: float = 0.0
var _speaking_remaining: float = 0.0
var _radio_speaker_id: int = 900

# Client/local visual FX timers
var _fx_windup: float = 0.0
var _fx_lunge: float = 0.0
var _director_actions: int = 0
var _voice_plays: int = 0
var _voice_seq: int = 0
var _last_voice_clip_id: String = ""
var _last_voice_mode: String = ""
var _last_voice_bytes: int = 0
var _last_voice_speaker_id: int = -1


func _init() -> void:
	display_name = "Mimic"
	max_health = 120.0
	move_speed = 3.3
	# Lethality retune: normal claw = 40 (3 hits at 100 HP) every 2.1 s; the 0.55 s wind-up stays
	# the telegraph. Isolated targets taken from stalk / ambush are executed instead (9999).
	attack_damage = CLAW_DAMAGE
	attack_range = 2.0
	attack_cooldown = ATTACK_COOLDOWN
	stun_duration = 5.0


# ===========================================================================
# Lifecycle
# ===========================================================================

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group("mimics")


func _ready() -> void:
	_sync_hearing_range()
	var vs: Node = _autoload_node("VoiceService")
	if vs != null and vs.has_signal("audio_tuning_changed"):
		var cb := Callable(self, "_on_audio_tuning_changed")
		if not vs.is_connected("audio_tuning_changed", cb):
			vs.connect("audio_tuning_changed", cb)
	super._ready()
	if not _is_host_mode() and _can_rpc():
		call_deferred("_client_request_disguise")


func _exit_tree() -> void:
	var vs: Node = _autoload_node("VoiceService")
	if vs != null and vs.has_signal("audio_tuning_changed"):
		var cb := Callable(self, "_on_audio_tuning_changed")
		if vs.is_connected("audio_tuning_changed", cb):
			vs.disconnect("audio_tuning_changed", cb)


func _sync_hearing_range() -> void:
	var vs: Node = _autoload_node("VoiceService")
	if vs == null:
		return
	var v: Variant = vs.get("voip_max_distance")
	if v is float or v is int:
		var dist: float = float(v)
		if is_finite(dist) and dist > 0.0:
			mimic_hearing_range = dist


func _on_audio_tuning_changed(max_distance: float) -> void:
	if is_finite(max_distance) and max_distance > 0.0:
		mimic_hearing_range = max_distance


# ===========================================================================
# Setup / body / visuals
# ===========================================================================

func _setup_enemy() -> void:
	_sfx_setup("mimic")
	_sfx_prime("creak")
	_rng.seed = hash(enemy_id + "_mimic") + spawn_floor * 3571
	_windup_remaining = -1.0
	_windup_peer = 0
	_windup_lethal = false
	_execution_disarmed = false
	_lamp_sync_timer = 0.0
	_lamp_power = 1.0
	_prey_node = null
	_prey_peer = 0
	_prey_refresh = 0.0
	_isolated_time = 0.0
	_calm_time = 0.0
	_ambush_commit = false
	_disengage_timer = 0.0
	_noise_peer = 0
	_noise_time = 0.0
	_orbit_flip = 0.0
	_orbit_dir = 1.0 if (absi(hash(enemy_id)) % 2 == 0) else -1.0
	_directive_type = "silent"
	_directive_mode = "proximity"
	_directive_target_peer = 0
	_directive_remaining = 0.0
	_radio_hijack_remaining = 0.0
	_speaking_remaining = 0.0
	_fx_windup = 0.0
	_fx_lunge = 0.0
	if _is_host_mode():
		_set_state(STATE_IDLE)
		if disguise_info.is_empty() or _disguise_for_id != enemy_id:
			_disguise_for_id = enemy_id
			# No RPC here: clients request the disguise once their own node is ready
			# (`_client_request_disguise`), which avoids load-order RPC races.
			_host_set_disguise(_host_select_disguise(), false)


func _create_collision_shape() -> Shape3D:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.38
	shape.height = 1.8
	return shape


func _collision_center_y() -> float:
	return 0.9


func _build_visuals(root: Node3D) -> void:
	_avatar_anchor = Node3D.new()
	_avatar_anchor.name = "AvatarAnchor"
	root.add_child(_avatar_anchor)
	_voice_anchor = Marker3D.new()
	_voice_anchor.name = "VoiceAnchor"
	_voice_anchor.position = Vector3(0.0, 1.58, 0.0)
	root.add_child(_voice_anchor)
	_avatar = _create_player_avatar()
	if _avatar != null:
		_avatar.name = "DisguiseAvatar"
		_avatar_anchor.add_child(_avatar)
		if _avatar.has_method("set_first_person"):
			_avatar.call("set_first_person", false)
		if _avatar.has_method("set_alive"):
			_avatar.call("set_alive", true)
	else:
		_build_fallback_body(_avatar_anchor)


func _create_player_avatar() -> Node3D:
	## Instantiates the shared PlayerAvatar script (full third-person avatar).
	if not ResourceLoader.exists(PLAYER_AVATAR_SCRIPT):
		return null
	var res: Resource = load(PLAYER_AVATAR_SCRIPT)
	if res == null or not (res is Script):
		return null
	var inst: Variant = (res as Script).new()
	if inst is Node3D:
		return inst as Node3D
	return null


func _build_fallback_body(parent: Node3D) -> void:
	_fallback_suit_mat = _make_material(DEFAULT_SUIT, Color(0.0, 0.0, 0.0), 0.0, 0.7, 0.15)
	var dark_mat: StandardMaterial3D = _make_material(Color(0.08, 0.09, 0.1), Color(0.0, 0.0, 0.0), 0.0, 0.8, 0.2)
	var visor_mat: StandardMaterial3D = _make_material(Color(0.3, 0.7, 0.95), Color(0.4, 0.85, 1.0), 3.0, 0.25, 0.0)
	_add_box(parent, Vector3(0.46, 0.64, 0.26), Vector3(0.0, 1.12, 0.0), _fallback_suit_mat, Vector3.ZERO, "Torso")
	_add_box(parent, Vector3(0.34, 0.3, 0.18), Vector3(0.0, 1.24, 0.2), dark_mat, Vector3.ZERO, "Pack")
	_add_box(parent, Vector3(0.16, 0.78, 0.2), Vector3(-0.12, 0.4, 0.0), dark_mat, Vector3.ZERO, "LegL")
	_add_box(parent, Vector3(0.16, 0.78, 0.2), Vector3(0.12, 0.4, 0.0), dark_mat, Vector3.ZERO, "LegR")
	_add_box(parent, Vector3(0.12, 0.62, 0.16), Vector3(-0.31, 1.1, 0.0), _fallback_suit_mat, Vector3(0.0, 0.0, 4.0), "ArmL")
	_add_box(parent, Vector3(0.12, 0.62, 0.16), Vector3(0.31, 1.1, 0.0), _fallback_suit_mat, Vector3(0.0, 0.0, -4.0), "ArmR")
	_add_sphere(parent, 0.17, Vector3(0.0, 1.65, 0.0), dark_mat, Vector3(1.0, 1.05, 1.0), "Helmet")
	_add_box(parent, Vector3(0.24, 0.07, 0.06), Vector3(0.0, 1.66, -0.15), visor_mat, Vector3.ZERO, "Visor")
	# No floating callsign label in the primitive fallback either: the Mimic's identity is visual-only
	# (chassis, armor paint, visor, chest lamp/cone) plus behaviour and voice.


# ===========================================================================
# Disguise
# ===========================================================================

func _host_select_disguise() -> Dictionary:
	## Host: prefer a dead roster player's appearance/voice, else an isolated living player.
	var nm: Node = _autoload_node("NetworkManager")
	var roster: Dictionary = {}
	if nm != null and nm.has_method("get_players"):
		var rv: Variant = nm.call("get_players")
		if rv is Dictionary:
			roster = rv as Dictionary
	var dead: Array = []
	var living: Array = []
	for pid_v in roster.keys():
		var entry_v: Variant = roster[pid_v]
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		var alive_flag: bool = true
		var av: Variant = entry.get("alive", true)
		if av is bool:
			alive_flag = bool(av)
		var rec: Dictionary = {"peer_id": int(pid_v), "entry": entry}
		if alive_flag:
			living.append(rec)
		else:
			dead.append(rec)
	if not dead.is_empty():
		var idx: int = absi(hash(enemy_id + "_mimic_disguise")) % dead.size()
		var picked: Dictionary = dead[idx]
		var dpeer: int = int(picked.get("peer_id", 0))
		var dentry: Dictionary = picked.get("entry", {})
		return _host_make_disguise(dpeer, dentry, _get_player_by_peer(dpeer))
	if not living.is_empty():
		var best_rec: Dictionary = {}
		var best_score := INF
		for rec_v in living:
			var rec: Dictionary = rec_v as Dictionary
			var rpeer: int = int(rec.get("peer_id", 0))
			var rnode: Node = _get_player_by_peer(rpeer)
			var score: float = 40.0 + float(absi(hash(str(rpeer) + enemy_id)) % 10)
			if rnode != null and rnode is Node3D:
				score = _flat_distance(global_position, (rnode as Node3D).global_position)
				if _is_player_isolated(rnode, ISOLATION_RADIUS):
					score -= 10.0
			if score < best_score:
				best_score = score
				best_rec = rec
		var lpeer: int = int(best_rec.get("peer_id", 0))
		var lentry: Dictionary = best_rec.get("entry", {})
		return _host_make_disguise(lpeer, lentry, _get_player_by_peer(lpeer))
	# Offline / no roster: copy a living player node when one exists.
	var living_nodes: Array[Node] = _get_living_players()
	if not living_nodes.is_empty():
		var pick: Node = living_nodes[0]
		for p in living_nodes:
			if _is_player_isolated(p, ISOLATION_RADIUS):
				pick = p
				break
		return _host_make_disguise(_peer_of(pick), {}, pick)
	return _host_make_disguise(0, {}, null)


func _host_make_disguise(peer_id: int, entry: Dictionary, pnode: Node) -> Dictionary:
	var call_name: String = _as_string(entry.get("name", ""), "")
	var uuid: String = _as_string(entry.get("uuid", ""), "")
	var suit: Color = DEFAULT_SUIT
	var visor: String = "standard"
	var chassis: String = DEFAULT_CHASSIS
	if entry.has("suit_color"):
		suit = _as_color(entry.get("suit_color", null), DEFAULT_SUIT)
	if entry.has("visor"):
		visor = _as_string(entry.get("visor", "standard"), "standard")
	if entry.has("chassis"):
		chassis = _sanitize_chassis(entry.get("chassis", DEFAULT_CHASSIS))
	if pnode != null and is_instance_valid(pnode):
		if call_name == "":
			call_name = _as_string(pnode.get("callsign"), "")
		if uuid == "":
			uuid = _as_string(pnode.get("player_uuid"), "")
		if not entry.has("suit_color"):
			var sv: Variant = pnode.get("suit_color")
			if sv is Color:
				suit = sv as Color
		if not entry.has("visor"):
			var vv: Variant = pnode.get("visor")
			if vv is String and (vv as String) != "":
				visor = vv as String
			else:
				var vs2: Variant = pnode.get("visor_style")
				if vs2 is String and (vs2 as String) != "":
					visor = vs2 as String
		if not entry.has("chassis"):
			chassis = _sanitize_chassis(pnode.get("chassis"))
	call_name = call_name.strip_edges().substr(0, 20)
	if call_name == "":
		call_name = ("Operator %d" % peer_id) if peer_id > 0 else "Operator"
	visor = visor.strip_edges().to_lower()
	if visor == "":
		visor = "standard"
	# Expansion M1 chest-lamp parity: the copied lamp mirrors the target's real chest lamp (a
	# living copied player's on/off + charge state and beam range). A destroyed/absent target's
	# lamp is off, and battery-0 counts as off. Battery dimming parity: the initial lamp power is
	# derived from the copied target's battery ratio (0 when off/dead, 1.0 if unavailable).
	var lamp_on: bool = false
	var lamp_range: float = DEFAULT_LAMP_RANGE
	var lamp_power: float = 0.0
	if pnode != null and is_instance_valid(pnode):
		lamp_on = _player_lamp_active(pnode)
		lamp_range = _player_lamp_range(pnode, DEFAULT_LAMP_RANGE)
		lamp_power = _lamp_source_power(pnode, lamp_on)
	return {
		"name": call_name,
		"callsign": call_name,
		"suit_color": suit,
		"visor": visor,
		"chassis": chassis,
		"peer_id": peer_id,
		"flashlight": lamp_on,
		"light_range": lamp_range,
		"lamp_power": lamp_power,
		"voice_uuid": uuid,
	}


func _sanitize_chassis(raw: Variant) -> String:
	## Accepts the roster chassis keys ("recon" / "bulwark" / "searcher", case-insensitive, also
	## the "operator_body_bulwark" model-id form); anything else (missing / legacy / unknown) -> recon.
	if raw is String or raw is StringName:
		var s: String = str(raw).strip_edges().to_lower()
		if s.begins_with("operator_body"):
			s = s.substr("operator_body".length()).trim_prefix("_")
		if CHASSIS_STYLES.has(s):
			return s
	return DEFAULT_CHASSIS


func _host_build_disguise_for_uuid(want_uuid: String) -> Dictionary:
	## Host: builds a disguise for a roster uuid (dead players preferred by the director).
	if want_uuid == "":
		return {}
	var nm: Node = _autoload_node("NetworkManager")
	if nm != null and nm.has_method("get_players"):
		var rv: Variant = nm.call("get_players")
		if rv is Dictionary:
			var roster: Dictionary = rv as Dictionary
			for pid_v in roster.keys():
				var entry_v: Variant = roster[pid_v]
				if not (entry_v is Dictionary):
					continue
				var entry: Dictionary = entry_v as Dictionary
				if _as_string(entry.get("uuid", ""), "") == want_uuid:
					var pid: int = int(pid_v)
					return _host_make_disguise(pid, entry, _get_player_by_peer(pid))
	for p in _get_living_players():
		if _as_string(p.get("player_uuid"), "") == want_uuid:
			return _host_make_disguise(_peer_of(p), {}, p)
	return {}


func _host_set_disguise(info: Dictionary, broadcast: bool = true) -> void:
	if info.is_empty():
		return
	_apply_disguise(info)
	if broadcast:
		_broadcast_disguise()


func _broadcast_disguise() -> void:
	if _can_rpc():
		rpc("_rpc_mimic_disguise", disguise_info.duplicate(true))


func _apply_disguise(info: Dictionary) -> void:
	if info.is_empty():
		return
	disguise_info = info.duplicate(true)
	var call_name: String = _as_string(disguise_info.get("callsign", ""), "")
	if call_name == "":
		call_name = _as_string(disguise_info.get("name", "Operator"), "Operator")
	if call_name == "":
		call_name = "Operator"
	var suit: Color = _as_color(disguise_info.get("suit_color", null), DEFAULT_SUIT)
	var visor: String = _as_string(disguise_info.get("visor", "standard"), "standard")
	if visor == "":
		visor = "standard"
	var fl_on: bool = _as_bool(disguise_info.get("flashlight", false), false)
	var fl_range: float = clampf(_as_float(disguise_info.get("light_range", DEFAULT_LAMP_RANGE), DEFAULT_LAMP_RANGE), 1.0, 60.0)
	# Battery lamp power: default 1.0 for legacy disguise payloads / older hosts without "lamp_power".
	var fl_power: float = 1.0
	var fp_v: Variant = disguise_info.get("lamp_power", null)
	if (fp_v is float or fp_v is int) and is_finite(float(fp_v)):
		fl_power = clampf(float(fp_v), 0.0, 1.0)
	# Legacy disguise payloads (or an older host) may omit "chassis": default to recon.
	var chassis: String = _sanitize_chassis(disguise_info.get("chassis", DEFAULT_CHASSIS))
	disguise_info["callsign"] = call_name
	disguise_info["name"] = call_name
	disguise_info["suit_color"] = suit
	disguise_info["visor"] = visor
	disguise_info["chassis"] = chassis
	disguise_info["flashlight"] = fl_on
	disguise_info["light_range"] = fl_range
	copied_uuid = _as_string(disguise_info.get("voice_uuid", ""), "")
	voice_uuid = copied_uuid
	_disguise_peer = _as_int(disguise_info.get("peer_id", 0), 0)
	_lamp_on = fl_on and alive
	_lamp_range = fl_range
	_lamp_power = fl_power if _lamp_on else 0.0
	disguise_info["lamp_power"] = _lamp_power
	if _is_host_mode():
		_set_flag(FLAG_LAMP_ON, _lamp_on)
	if _avatar != null and is_instance_valid(_avatar):
		if _avatar.has_method("configure"):
			_avatar.call("configure", {"name": call_name, "suit_color": suit, "visor": visor, "chassis": chassis, "alive": true})
		if _avatar.has_method("set_callsign"):
			_avatar.call("set_callsign", call_name)
		if _avatar.has_method("set_first_person"):
			_avatar.call("set_first_person", false)
		if _avatar.has_method("set_alive"):
			_avatar.call("set_alive", true)
		if _avatar.has_method("set_radio_indicator"):
			_avatar.call("set_radio_indicator", _has_flag(FLAG_RADIO_HIJACK))
		if _avatar.has_method("set_crouched"):
			# The Mimic never crouches: keep the copied robot's legs in the standing stance.
			_avatar.call("set_crouched", false)
		# Chest lamp + additive cone come from PlayerAvatar.set_flashlight(on, range).
		_apply_lamp_visual()
	elif _fallback_suit_mat != null:
		_fallback_suit_mat.albedo_color = suit


# ===========================================================================
# Chest-lamp parity (Expansion M1)
# ===========================================================================

func _apply_lamp_visual() -> void:
	## Applies the copied chest-lamp state to the disguise avatar (PlayerAvatar owns the lamp lens,
	## SpotLight3D and additive beam cone; `set_flashlight(on, range)` + `set_lamp_power(power)`
	## update all three). Dead / lamp-off Mimics force the light and power to 0 so the light, cone
	## and lens go dark.
	var on: bool = _lamp_on and alive
	var power: float = _lamp_power if on else 0.0
	if _avatar != null and is_instance_valid(_avatar):
		if _avatar.has_method("set_lamp_power"):
			_avatar.call("set_lamp_power", power)
		if _avatar.has_method("set_flashlight"):
			_avatar.call("set_flashlight", on, _lamp_range)
	if not disguise_info.is_empty():
		disguise_info["flashlight"] = on
		disguise_info["light_range"] = _lamp_range
		disguise_info["lamp_power"] = power


func _lamp_source_power(src: Node, lamp_on: bool) -> float:
	## Battery-driven lamp power (0..1) for the copied source: 0 when the lamp is not effectively
	## on (off / dead / no source); otherwise ratio -> PlayerController.lamp_power_for_ratio
	## (pow(clamped ratio, 0.85)) from get_battery_ratio() (falls back to battery/max_battery
	## properties). Sources without any battery info keep the legacy full-battery power 1.0.
	if not lamp_on or src == null or not is_instance_valid(src):
		return 0.0
	if src.has_method("get_battery_ratio"):
		var rv: Variant = src.call("get_battery_ratio")
		if rv is float or rv is int:
			return PlayerController.lamp_power_for_ratio(float(rv))
	var bat_v: Variant = src.get("flashlight_battery")
	var max_v: Variant = src.get("max_battery")
	if (bat_v is float or bat_v is int) and (max_v is float or max_v is int) and float(max_v) > 0.0:
		return PlayerController.lamp_power_for_ratio(float(bat_v) / float(max_v))
	return 1.0


func _find_lamp_source() -> Node:
	## The living player whose real chest lamp the Mimic mirrors: the copied unit (uuid first, then
	## disguise peer). Dead / destroyed / absent -> null (lamp off).
	if copied_uuid != "":
		for p in _get_living_players():
			if _as_string(p.get("player_uuid"), "") == copied_uuid:
				return p
	if _disguise_peer > 0:
		var by_peer: Node = _get_player_by_peer(_disguise_peer)
		if by_peer != null and _is_player_alive(by_peer):
			return by_peer
	return null


func _host_sync_lamp(delta: float) -> void:
	## Host-only: keep the Mimic's chest lamp/cone mirrored from the copied target's real chest lamp
	## (on/off, battery dead -> off, range via get_light_range(), battery dimming via
	## get_battery_ratio() -> lamp_power_for_ratio). Changes are replicated through the
	## FLAG_LAMP_ON bit + a reliable "lamp" event {on, range, power} (clients call
	## set_lamp_power(power) + set_flashlight(on, range)).
	_lamp_sync_timer -= delta
	if _lamp_sync_timer > 0.0:
		return
	_lamp_sync_timer = LAMP_SYNC_INTERVAL
	var src: Node = _find_lamp_source() if alive else null
	var want_on: bool = alive and src != null and _player_lamp_active(src)
	var want_range: float = _player_lamp_range(src, _lamp_range) if src != null else _lamp_range
	var want_power: float = _lamp_source_power(src, want_on)
	if want_on == _lamp_on and absf(want_range - _lamp_range) <= 0.05 and absf(want_power - _lamp_power) <= LAMP_POWER_EPS:
		return
	_lamp_on = want_on
	_lamp_range = want_range
	_lamp_power = want_power
	_lamp_syncs += 1
	_set_flag(FLAG_LAMP_ON, _lamp_on)
	_host_event("lamp", {"on": _lamp_on, "range": _lamp_range, "power": _lamp_power})
	_apply_lamp_visual()
	if net_flags != _reliable_flags_sent:
		_broadcast_flags_reliable()
	_state_dirty = true


func _host_force_lamp_off(broadcast: bool = true) -> void:
	_lamp_on = false
	_lamp_power = 0.0
	_apply_lamp_visual()
	if _is_host_mode():
		_set_flag(FLAG_LAMP_ON, false)
		if broadcast:
			_host_event("lamp", {"on": false, "range": _lamp_range, "power": 0.0})


func _client_request_disguise() -> void:
	if _is_host_mode() or not _can_rpc():
		return
	rpc_id(1, "_rpc_mimic_req_disguise")


@rpc("authority", "call_remote", "reliable")
func _rpc_mimic_disguise(info: Dictionary) -> void:
	if _is_host_mode():
		return
	_apply_disguise(info)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_mimic_req_disguise() -> void:
	if not _is_host_mode():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	if disguise_info.is_empty():
		return
	rpc_id(sender, "_rpc_mimic_disguise", disguise_info.duplicate(true))


# ===========================================================================
# Public API (director / VoiceService / AIDirector probes)
# ===========================================================================

func is_active() -> bool:
	## Alive + inside a running facility. Used by VoiceService gating and AIDirector.
	if not alive or not is_inside_tree() or is_queued_for_deletion():
		return false
	if not _initialized or not _setup_done:
		return false
	var gs: Node = _autoload_node("GameSession")
	if gs != null:
		var phase_v: Variant = gs.get("phase")
		if phase_v is String:
			var ph: String = phase_v as String
			if ph == "facility":
				return true
			var ra_v: Variant = gs.get("run_active")
			return ra_v is bool and bool(ra_v)
	return true


func is_radio_hijacking() -> bool:
	## True while this Mimic holds the radio channel (replicated flag / host timer).
	if not alive:
		return false
	if (net_flags & FLAG_RADIO_HIJACK) != 0:
		return true
	return _radio_hijack_remaining > 0.0


func receive_director_action(action: Dictionary) -> void:
	## Host-only entry point from AIDirector.
	## action keys: type, target_peer, mode ("proximity"|"radio"), line, clip_id,
	## voice_uuid, display_name, duration.
	## Voice-only: director lines are spoken through voice clips; no subtitle/chat text is emitted.
	if action.is_empty() or not _is_host_mode():
		var reject_reason: String = "empty_action" if action.is_empty() else "not_host_mode"
		_ai_log("director action rejected", {"reason": reject_reason, "alive": alive, "initialized": _initialized})
		return
	if not alive or not _initialized or not _setup_done:
		var reject_state: String = "not_alive" if not alive else ("not_initialized" if not _initialized else "not_setup")
		_ai_log("director action rejected", {"reason": reject_state, "alive": alive, "initialized": _initialized, "setup_done": _setup_done})
		return
	var type_s: String = _as_string(action.get("type", "silent"), "silent").strip_edges().to_lower()
	var mode_s: String = _as_string(action.get("mode", "proximity"), "proximity").strip_edges().to_lower()
	if mode_s != "radio":
		mode_s = "proximity"
	var target_peer: int = maxi(0, _as_int(action.get("target_peer", 0), 0))
	var line: String = _as_string(action.get("line", ""), "")
	if line.length() > 300:
		line = line.substr(0, 300)
	var clip_id: String = _as_string(action.get("clip_id", ""), "").strip_edges()
	var want_voice_uuid: String = _as_string(action.get("voice_uuid", ""), "").strip_edges()
	var disp_name: String = _as_string(action.get("display_name", ""), "").strip_edges()
	if disp_name.length() > 48:
		disp_name = disp_name.substr(0, 48)
	var duration: float = clampf(_as_float(action.get("duration", 3.5), 3.5), 1.0, 20.0)
	_ai_log("director action accepted", {"type": type_s, "mode": mode_s, "target_peer": target_peer, "line": line, "clip_id": clip_id if clip_id != "" else "<none>", "voice_uuid": want_voice_uuid, "duration": snappedf(duration, 0.01)})
	_director_actions += 1

	# If the director picked another roster voice, wear that player's appearance.
	if want_voice_uuid != "" and want_voice_uuid != copied_uuid:
		var reskinned: Dictionary = _host_build_disguise_for_uuid(want_voice_uuid)
		if not reskinned.is_empty():
			_host_set_disguise(reskinned)
	if disp_name == "":
		disp_name = _as_string(disguise_info.get("callsign", ""), "")
		if disp_name == "":
			disp_name = display_name

	_directive_mode = mode_s
	var is_radio: bool = mode_s == "radio" or type_s == "radio_hijack"
	match type_s:
		"silent":
			_directive_type = "silent"
			_directive_target_peer = 0
			_directive_remaining = 0.0
			_ambush_commit = false
			_isolated_time = 0.0
			_calm_time = 0.0
			_prey_refresh = 0.0
			# A silent order supersedes any voice clip still waiting on a retry.
			_voice_seq += 1
			if _set_flag(FLAG_AGGRESSIVE, false) and net_flags != _reliable_flags_sent:
				_broadcast_flags_reliable()
				_state_dirty = true
				_host_send_state()
			_host_event("director", {"type": "silent"})
			_ai_log("silent directive applied", {"type": "silent"})
			return
		"lure":
			_directive_type = "lure"
			_directive_target_peer = target_peer
			_directive_remaining = maxf(duration + 6.0, 10.0)
			_ambush_commit = false
			_isolated_time = 0.0
			_calm_time = 0.0
			_set_flag(FLAG_AGGRESSIVE, false)
		"ambush":
			_directive_type = "ambush"
			_directive_target_peer = target_peer
			_directive_remaining = maxf(duration + 6.0, 12.0)
			# Floor-start grace suppresses the ambush commit: the order stays pending and commits
			# once the grace expires (if the directive is still running).
			_ambush_commit = not _in_spawn_grace()
			_execution_disarmed = false
			_isolated_time = 0.0
			_calm_time = 0.0
			# Aggressive goes out with this action frame (not one AI tick later).
			_set_flag(FLAG_AGGRESSIVE, not _in_spawn_grace())
		"radio_hijack", "speak", _:
			_directive_type = "radio_hijack" if type_s == "radio_hijack" else "speak"
			_directive_target_peer = target_peer
			_directive_remaining = maxf(_directive_remaining, duration + DIRECTIVE_GRACE)
			_ambush_commit = false
			_isolated_time = 0.0
			_calm_time = 0.0
			_set_flag(FLAG_AGGRESSIVE, false)
	_prey_refresh = 0.0
	if is_radio:
		_radio_hijack_remaining = maxf(_radio_hijack_remaining, duration + 2.0)
	_speaking_remaining = maxf(_speaking_remaining, duration + (2.0 if is_radio else 0.5))
	# Flags go out immediately so VoiceService gating sees the radio hijack window.
	_set_flag(FLAG_RADIO_HIJACK, _radio_hijack_remaining > 0.0)
	_set_flag(FLAG_SPEAKING, _speaking_remaining > 0.0)
	if net_flags != _reliable_flags_sent:
		_broadcast_flags_reliable()
	_state_dirty = true
	_host_send_state()
	# Voice-only Mimic: no subtitle/chat text is emitted for director actions. The line is
	# spoken exclusively through the voice clip pipeline below (subtitles elsewhere stay intact).
	# Voice playback: VoicePool clip bytes only; never any external API call from clients.
	if clip_id != "":
		_ai_log("voice clip dispatch requested", {"clip_id": clip_id, "mode": mode_s, "radio": is_radio, "line_len": line.length()})
		_host_dispatch_voice(clip_id, line, mode_s, disp_name, target_peer, duration, is_radio)
	else:
		# An action without audio still supersedes a clip that is waiting on a retry.
		_voice_seq += 1
		_ai_log("no voice clip for action", {"clip_id": "", "mode": mode_s, "radio": is_radio, "reason": "empty_clip_id", "line_len": line.length()})
	_host_event("director", {"type": type_s, "mode": mode_s, "target_peer": target_peer, "duration": duration})


func _on_spawn_grace_tick(delta: float) -> void:
	## Floor-start grace: no prey acquisition, no ambush commit, no attack. Director/radio timers
	## still tick so an order or hijack window issued during the grace expires normally; an ambush
	## order stays pending and commits when the grace ends.
	if _noise_time > 0.0:
		_noise_time = maxf(0.0, _noise_time - delta)
	if _directive_remaining > 0.0:
		_directive_remaining = maxf(0.0, _directive_remaining - delta)
		if _directive_remaining <= 0.0:
			_directive_type = "silent"
			_directive_target_peer = 0
	if _radio_hijack_remaining > 0.0:
		_radio_hijack_remaining = maxf(0.0, _radio_hijack_remaining - delta)
	if _speaking_remaining > 0.0:
		_speaking_remaining = maxf(0.0, _speaking_remaining - delta)
	_set_flag(FLAG_RADIO_HIJACK, _radio_hijack_remaining > 0.0)
	_set_flag(FLAG_SPEAKING, _speaking_remaining > 0.0)
	_ambush_commit = false
	_prey_node = null
	_prey_peer = 0
	_windup_remaining = -1.0
	_windup_peer = 0
	_windup_lethal = false
	# Visual parity only (not targeting): the copied chest lamp still mirrors its owner in grace.
	_host_sync_lamp(delta)
	super._on_spawn_grace_tick(delta)


func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["prey_peer"] = _prey_peer
	info["disguise"] = disguise_info.duplicate(true)
	info["copied_uuid"] = copied_uuid
	info["lamp_on"] = _lamp_on and alive
	info["lamp_range"] = _lamp_range
	info["lamp_power"] = _lamp_power if (_lamp_on and alive) else 0.0
	info["lamp_syncs"] = _lamp_syncs
	info["windup_lethal"] = _windup_lethal and _windup_remaining >= 0.0
	info["executing"] = _windup_lethal and _windup_remaining >= 0.0
	info["execution_isolation_radius"] = EXECUTION_ISOLATION_RADIUS
	info["radio_hijacking"] = is_radio_hijacking()
	info["director_type"] = _directive_type
	info["director_mode"] = _directive_mode
	info["director_target_peer"] = _directive_target_peer
	info["director_remaining"] = _directive_remaining
	info["radio_hijack_remaining"] = _radio_hijack_remaining
	info["speaking_remaining"] = _speaking_remaining
	info["ambush_committed"] = _ambush_commit
	info["isolated_time"] = _isolated_time
	info["mimic_hearing_range"] = mimic_hearing_range
	info["windup_remaining"] = _windup_remaining
	info["director_actions"] = _director_actions
	info["voice_plays"] = _voice_plays
	info["voice_last_clip_id"] = _last_voice_clip_id
	info["voice_last_mode"] = _last_voice_mode
	info["voice_last_bytes"] = _last_voice_bytes
	info["voice_last_speaker_id"] = _last_voice_speaker_id
	info["noise_events"] = _noise_events
	info["has_avatar"] = _avatar != null and is_instance_valid(_avatar)
	return info


# ===========================================================================
# Host AI
# ===========================================================================

func _ai_tick(delta: float) -> void:
	if not alive:
		return
	# ---- timers ----
	if _noise_time > 0.0:
		_noise_time = maxf(0.0, _noise_time - delta)
	if _orbit_flip > 0.0:
		_orbit_flip = maxf(0.0, _orbit_flip - delta)
	if _directive_remaining > 0.0:
		_directive_remaining = maxf(0.0, _directive_remaining - delta)
		if _directive_remaining <= 0.0:
			_directive_type = "silent"
			_directive_target_peer = 0
			_prey_refresh = 0.0
	if _radio_hijack_remaining > 0.0:
		_radio_hijack_remaining = maxf(0.0, _radio_hijack_remaining - delta)
	if _speaking_remaining > 0.0:
		_speaking_remaining = maxf(0.0, _speaking_remaining - delta)
	var hijacking: bool = _radio_hijack_remaining > 0.0
	var speaking: bool = _speaking_remaining > 0.0
	_set_flag(FLAG_RADIO_HIJACK, hijacking)
	_set_flag(FLAG_SPEAKING, speaking)
	_host_sync_lamp(delta)

	# ---- attack wind-up in progress ----
	if _windup_remaining >= 0.0:
		_windup_remaining -= delta
		var wt: Node = _get_player_by_peer(_windup_peer)
		if wt != null and wt is Node3D:
			_face_point((wt as Node3D).global_position)
		_set_state(STATE_ATTACK)
		_set_flag(FLAG_AGGRESSIVE, true)
		_hold_position(delta)
		if _windup_remaining <= 0.0:
			_windup_remaining = -1.0
			_resolve_windup(wt)
		return

	# ---- prey selection ----
	_prey_refresh -= delta
	if _prey_refresh <= 0.0 or not _is_prey_valid():
		_prey_refresh = PREY_REFRESH_TIME
		_prey_node = _host_select_prey()
		var new_peer: int = _peer_of(_prey_node) if _prey_node != null else 0
		if new_peer != _prey_peer:
			_prey_peer = new_peer
			_isolated_time = 0.0
			_calm_time = 0.0
			_ambush_commit = _directive_type == "ambush" and _directive_remaining > 0.0
			_execution_disarmed = false
			_disengage_timer = 0.0
			_orbit_flip = 0.0
	var prey: Node = _prey_node
	if prey == null or not is_instance_valid(prey) or not _is_player_alive(prey) or not (prey is Node3D):
		_prey_node = null
		_prey_peer = 0
		target_peer = 0
		_set_flag(FLAG_AGGRESSIVE, false)
		_set_state(STATE_IDLE)
		_hold_position(delta)
		return
	_prey_peer = _peer_of(prey)
	target_peer = _prey_peer
	var prey_pos: Vector3 = (prey as Node3D).global_position
	var dist: float = _flat_distance(global_position, prey_pos)
	var isolated: bool = _is_player_isolated(prey, ISOLATION_RADIUS)

	# ---- lure directive: close to talking distance and wait for the trap to spring ----
	if _directive_type == "lure" and _directive_remaining > 0.0:
		_ambush_commit = false
		_isolated_time = 0.0
		_calm_time = 0.0
		_set_flag(FLAG_AGGRESSIVE, false)
		_set_state(STATE_INVESTIGATE)
		if dist > LURE_DISTANCE:
			_move_towards(prey_pos, minf(_chase_speed(), 4.2), delta, LURE_DISTANCE, not _has_los_to(prey_pos), false)
		else:
			_hold_position(delta)
		_face_point(prey_pos)
		return

	# ---- ambush commitment (director ambush or extended isolation) ----
	var was_committed: bool = _ambush_commit
	if _directive_type == "ambush" and _directive_remaining > 0.0:
		_ambush_commit = true
		_calm_time = 0.0
	elif _ambush_commit:
		if isolated:
			_calm_time = 0.0
		else:
			_calm_time += delta
			if _calm_time >= AGGRESSION_CALM_TIME:
				_ambush_commit = false
				_isolated_time = 0.0
				_calm_time = 0.0
	else:
		if isolated:
			_isolated_time += delta
		else:
			_isolated_time = maxf(0.0, _isolated_time - delta * 2.0)
		if _isolated_time >= ISOLATION_COMMIT_TIME:
			_ambush_commit = true
			_calm_time = 0.0
	if _ambush_commit and not was_committed:
		# A fresh commitment (new isolation ambush / new order) re-arms executions.
		_execution_disarmed = false
	var aggressive: bool = _ambush_commit
	_set_flag(FLAG_AGGRESSIVE, aggressive)

	# ---- radio hijack: stand still while speaking (unless already attacking) ----
	if hijacking and not aggressive:
		_face_point(prey_pos)
		_set_state(STATE_SPECIAL)
		_hold_position(delta)
		return

	if aggressive:
		_tick_aggressive(prey, prey_pos, dist, delta)
	else:
		_disengage_timer = 0.0
		_tick_shadow(prey_pos, dist, delta)


func _is_prey_valid() -> bool:
	if _prey_node == null or not is_instance_valid(_prey_node) or not _is_player_alive(_prey_node):
		return false
	if _directive_remaining > 0.0 and _directive_target_peer != 0 and _prey_peer != _directive_target_peer:
		return false
	return true


func _host_select_prey() -> Node:
	var candidates: Array[Node] = _get_living_players()
	if candidates.is_empty():
		return null
	if _directive_remaining > 0.0 and _directive_target_peer != 0:
		for p in candidates:
			if _peer_of(p) == _directive_target_peer:
				return p
	var best: Node = null
	var best_score := INF
	for p in candidates:
		var pid: int = _peer_of(p)
		var ppos: Vector3 = (p as Node3D).global_position
		var score: float = _flat_distance(global_position, ppos)
		if _is_isolated_among(p, candidates, ISOLATION_RADIUS):
			score -= 7.0
		if _noise_peer == pid and _noise_time > 0.0:
			score -= 5.0
		# Expansion M1 sighted awareness: a chest-lamp-lit player in clear line of sight is
		# conspicuous out to LAMP_SIGHT_RANGE (picked over a closer dark target). Lamp off: unchanged.
		if _is_lamp_lit_visible(p):
			score -= LAMP_ALERT_BONUS
		if score < best_score:
			best_score = score
			best = p
	return best


func _is_lamp_lit_visible(p: Node) -> bool:
	## True when `p` is a living player whose chest lamp is active, within LAMP_SIGHT_RANGE of the
	## Mimic, with a clear world-LOS ray from the Mimic's head to the player's chest lamp.
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		return false
	if not _player_lamp_active(p):
		return false
	var ppos: Vector3 = (p as Node3D).global_position
	if _flat_distance(global_position, ppos) > LAMP_SIGHT_RANGE:
		return false
	var from: Vector3 = global_position + Vector3(0.0, 1.5, 0.0)
	var chest: Vector3 = _player_chest_pos(p, _is_player_crouched(p))
	return _has_clear_los(from, chest)


func _on_noise_heard(world_pos: Vector3, loudness: float, source_peer: int, kind: String) -> void:
	# Voices / footsteps within hearing range draw the Mimic's attention.
	if loudness <= 0.0 or kind == "alarm":
		return
	if global_position.distance_to(world_pos) > mimic_hearing_range:
		return
	var p: Node = _get_player_by_peer(source_peer)
	if p == null or not _is_player_alive(p) or not (p is Node3D):
		return
	_noise_events += 1
	_noise_peer = source_peer
	_noise_time = 2.5
	_prey_refresh = 0.0


func _chase_speed() -> float:
	return maxf(move_speed * 1.42, 4.6)


func _has_los_to(world_pos: Vector3) -> bool:
	return _has_clear_los(global_position + Vector3(0.0, 1.3, 0.0), world_pos + Vector3(0.0, 1.0, 0.0))


func _tick_shadow(prey_pos: Vector3, dist: float, delta: float) -> void:
	_set_state(STATE_PATROL)
	if dist > SHADOW_MAX_DISTANCE:
		var use_path: bool = (not _has_los_to(prey_pos)) or dist > SHADOW_FAR_DISTANCE
		_move_towards(prey_pos, move_speed, delta, SHADOW_MAX_DISTANCE - 0.5, use_path, false)
		_face_point(prey_pos)
	elif dist < SHADOW_MIN_DISTANCE:
		var away: Vector3 = global_position - prey_pos
		away.y = 0.0
		if away.length() < 0.05:
			away = Vector3(1.0, 0.0, 0.0)
		if _stuck_time > 0.45 or _orbit_flip > 0.0:
			# Backed into a wall: slide sideways around the prey instead of grinding backwards.
			_orbit_flip = maxf(_orbit_flip, 0.8)
			var side_away: Vector3 = Vector3(-away.z, 0.0, away.x).normalized() * _orbit_dir
			_move_towards(global_position + side_away * 3.0, move_speed * 0.85, delta, 0.3, false, false)
		else:
			_move_towards(global_position + away.normalized() * 3.5, move_speed * 0.9, delta, 0.4, false, false)
		_face_point(prey_pos)
	else:
		# In the shadow band: creep sideways in a slow arc while staring at the prey.
		if _orbit_flip > 0.0:
			_orbit_dir = -_orbit_dir
			_orbit_flip = 0.0
		var to_self: Vector3 = global_position - prey_pos
		to_self.y = 0.0
		if to_self.length() > 0.15:
			var tangent: Vector3 = Vector3(-to_self.z, 0.0, to_self.x).normalized() * _orbit_dir
			_move_towards(global_position + tangent * 2.5, ORBIT_SPEED, delta, 0.3, false, false)
			if _stuck_time > 0.5:
				_orbit_flip = 1.4
		else:
			_hold_position(delta)
		_face_point(prey_pos)


func _tick_aggressive(prey: Node, prey_pos: Vector3, dist: float, delta: float) -> void:
	# Prey that breaks well away for several seconds makes the Mimic fall back to stalking
	# (solo players get breathing room after sprinting clear; director ambushes ignore it).
	if dist > DISENGAGE_DISTANCE:
		_disengage_timer += delta
		if _disengage_timer >= DISENGAGE_TIME and _directive_type != "ambush":
			_ambush_commit = false
			_isolated_time = 0.0
			_calm_time = 0.0
			_disengage_timer = 0.0
			_set_flag(FLAG_AGGRESSIVE, false)
			_tick_shadow(prey_pos, dist, delta)
			return
	else:
		_disengage_timer = 0.0
	if dist <= attack_range:
		_face_point(prey_pos)
		_hold_position(delta)
		_set_state(STATE_CHASE)
		if _attack_cd <= 0.0:
			_begin_windup(prey)
		return
	_set_state(STATE_CHASE)
	_move_towards(prey_pos, _chase_speed(), delta, maxf(0.7, attack_range - 0.25), not _has_los_to(prey_pos), false)
	_face_point(prey_pos)


func _begin_windup(prey: Node) -> void:
	_windup_remaining = WINDUP_TIME
	_windup_peer = _peer_of(prey)
	_windup_lethal = _should_execute(prey)
	_attack_cd = attack_cooldown
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	if prey is Node3D:
		_face_point((prey as Node3D).global_position)
	_set_state(STATE_ATTACK)
	_host_event("windup", {"target_peer": _windup_peer, "duration": WINDUP_TIME, "lethal": _windup_lethal})


func _should_execute(prey: Node) -> bool:
	## Lethality: an execution strike requires a commitment made from stalking / an ambush order
	## AND a genuinely isolated target (no other living player within EXECUTION_ISOLATION_RADIUS).
	## A reveal (stun / damage) cancels `_ambush_commit`, so later swings stay normal claws.
	if _execution_disarmed:
		return false
	if not _ambush_commit:
		return false
	if prey == null or not is_instance_valid(prey):
		return false
	return _is_player_isolated(prey, EXECUTION_ISOLATION_RADIUS)


func _resolve_windup(wt: Node) -> void:
	var hit: bool = false
	var lethal: bool = false
	if wt != null and is_instance_valid(wt) and _is_player_alive(wt) and wt is Node3D:
		var ppos: Vector3 = (wt as Node3D).global_position
		if _flat_distance(global_position, ppos) <= attack_range + WINDUP_REACH_SLACK:
			# Execution only lands if the target is STILL isolated at strike resolution; a teammate
			# arriving inside the ring downgrades the blow to the normal claw.
			lethal = _windup_lethal and _is_player_isolated(wt, EXECUTION_ISOLATION_RADIUS)
			_windup_lethal = false
			var dmg: float = EXECUTION_DAMAGE if lethal else attack_damage
			if wt.has_method("apply_damage_from_host"):
				wt.call("apply_damage_from_host", dmg, display_name)
				hit = true
			_host_event("attack", {"target_peer": _windup_peer, "hit": hit, "damage": dmg, "lethal": lethal})
			_set_state(STATE_CHASE)
			return
	_windup_lethal = false
	_host_event("attack", {"target_peer": _windup_peer, "hit": hit, "damage": attack_damage, "lethal": false})
	_set_state(STATE_CHASE)


# ---- Hooks -----------------------------------------------------------------

func apply_damage_from_host(amount: float, source_peer: int = 0) -> void:
	## Taking damage during a claw wind-up interrupts it: the strike is cancelled (no hit lands)
	## and the ambush commitment is disarmed — the rest of it resolves as normal 40-damage claws.
	var was_winding: bool = _windup_remaining >= 0.0
	super.apply_damage_from_host(amount, source_peer)
	if not alive:
		return
	if was_winding:
		_windup_remaining = -1.0
		_windup_peer = 0
		_windup_lethal = false
		_set_state(STATE_CHASE)
	if was_winding or _ambush_commit:
		_execution_disarmed = true


func _on_stunned(duration: float) -> void:
	# A stun interrupts an in-progress claw wind-up (and disarms an execution strike).
	_windup_remaining = -1.0
	_windup_peer = 0
	if _windup_lethal or _ambush_commit:
		_windup_lethal = false
		_execution_disarmed = true
	super._on_stunned(duration)


func _on_flags_applied() -> void:
	if _avatar != null and is_instance_valid(_avatar) and _avatar.has_method("set_radio_indicator"):
		_avatar.call("set_radio_indicator", _has_flag(FLAG_RADIO_HIJACK))
	# Keep the copied chest lamp in step with the replicated FLAG_LAMP_ON bit (snapshots/events).
	var flag_on: bool = _has_flag(FLAG_LAMP_ON) and alive
	if flag_on != _lamp_on:
		_lamp_on = flag_on
		if not flag_on:
			# Snapshot flag-off (also covers death/hide): power drops to 0 so light/cone/lens go dark.
			_lamp_power = 0.0
		elif _lamp_power <= 0.0:
			# Snapshot-only re-light (no "lamp" event yet): keep the legacy full-power look until
			# the reliable event delivers the battery power.
			_lamp_power = 1.0
	if _avatar != null and is_instance_valid(_avatar):
		_apply_lamp_visual()


func _windup_reset_on_death() -> void:
	_windup_remaining = -1.0
	_windup_peer = 0
	_windup_lethal = false
	_radio_hijack_remaining = 0.0
	_speaking_remaining = 0.0
	_fx_windup = 0.0
	_fx_lunge = 0.0
	_lamp_on = false
	_lamp_power = 0.0
	_set_flag(FLAG_LAMP_ON, false)
	if _avatar != null and is_instance_valid(_avatar) and _avatar.has_method("set_radio_indicator"):
		_avatar.call("set_radio_indicator", false)
	_apply_lamp_visual()


func _on_enemy_event(kind: String, data: Dictionary) -> void:
	# Runs exactly once per peer (host local event handler + reliable RPC clients): SFX cues here
	# are heard once on every peer (no host/client double plays).
	match kind:
		"windup":
			_fx_windup = maxf(0.05, _as_float(data.get("duration", WINDUP_TIME), WINDUP_TIME))
			_sfx_rate("windup", "mimic_creak", 0.5, -4.5, 1.18, 26.0, 0.04)
		"attack":
			_fx_windup = 0.0
			_fx_lunge = FX_LUNGE_TIME
			_sfx_play("mimic_lunge", -3.5, 1.0, 26.0, 0.05)
		"damaged":
			_sfx_rate("hurt", "mimic_hurt", 0.35, -4.0, 1.0, 24.0, 0.05)
		"stunned":
			_sfx_play("mimic_stun", -4.0, 1.0, 24.0, 0.0)
		"lamp":
			# Reliable chest-lamp parity update (host local + clients): on/off + beam range + battery
			# lamp power (0..1). Legacy payloads without "power" keep 1.0 when on (full-battery look).
			_lamp_on = _as_bool(data.get("on", false), false) and alive
			_lamp_range = clampf(_as_float(data.get("range", _lamp_range), _lamp_range), 1.0, 60.0)
			var lp_v: Variant = data.get("power", null)
			if (lp_v is float or lp_v is int) and is_finite(float(lp_v)):
				_lamp_power = clampf(float(lp_v), 0.0, 1.0) if _lamp_on else 0.0
			else:
				_lamp_power = 1.0 if _lamp_on else 0.0
			_apply_lamp_visual()
		"death":
			_fx_windup = 0.0
			_fx_lunge = 0.0
			_radio_hijack_remaining = 0.0
			_speaking_remaining = 0.0
			_lamp_on = false
			_lamp_power = 0.0
			_apply_lamp_visual()
			_sfx_play("mimic_death", -3.5, 1.0, 28.0, 0.0)
		_:
			pass


func _process(delta: float) -> void:
	# Client-side timers (visual only) + avatar FX on every peer.
	if not _host_mode:
		if _speaking_remaining > 0.0:
			_speaking_remaining = maxf(0.0, _speaking_remaining - delta)
		if _radio_hijack_remaining > 0.0:
			_radio_hijack_remaining = maxf(0.0, _radio_hijack_remaining - delta)
	if _fx_windup > 0.0:
		_fx_windup = maxf(0.0, _fx_windup - delta)
	if _fx_lunge > 0.0:
		_fx_lunge = maxf(0.0, _fx_lunge - delta)
	# Gait clock (base): distance-driven phase + speed measured from the Mimic's real movement.
	var blend: float = _tick_anim_clock(delta)
	# M6.5 audio: sparse idle/stalk creaks, rate-limited on every peer.
	if alive and _stun_time <= 0.0 and _has_flag(FLAG_VISIBLE):
		_sfx_rate("creak", "mimic_creak", 7.5, -9.5, 0.95, 20.0, 0.06)
	if _avatar_anchor == null or not is_instance_valid(_avatar_anchor):
		return
	var target_rot_x: float = 0.0
	var target_z: float = 0.0
	if _fx_windup > 0.0:
		target_rot_x = 0.2
	if _fx_lunge > 0.0:
		var k: float = clampf(_fx_lunge / FX_LUNGE_TIME, 0.0, 1.0)
		target_rot_x = -0.42 * k
		target_z = -0.32 * k
	_avatar_anchor.rotation.x = lerp_angle(_avatar_anchor.rotation.x, target_rot_x, clampf(delta * 14.0, 0.0, 1.0))
	_avatar_anchor.position.z = lerp(_avatar_anchor.position.z, target_z, clampf(delta * 16.0, 0.0, 1.0))
	var bob: float = 0.0
	if _speaking_remaining > 0.0:
		bob = sin(float(Time.get_ticks_msec()) * 0.008) * 0.015
	# The disguised Mimic is a Gameplay PlayerAvatar: when that avatar drives its own grounded robot
	# gait from world movement (get_locomotion_state()/set_locomotion_override()), leave locomotion
	# to it. Older avatars without a gait get an additive step bob/roll/lean from the Mimic's own
	# distance-driven phase so it never glides.
	var avatar_has_gait: bool = _avatar != null and is_instance_valid(_avatar) and _avatar.has_method("get_locomotion_state")
	if not avatar_has_gait:
		bob += RigAnimator.bob(_gait_phase, 0.028) * blend
		_avatar_anchor.rotation.z = lerp_angle(_avatar_anchor.rotation.z, RigAnimator.weight_shift(_gait_phase, 0.035) * blend, clampf(delta * 12.0, 0.0, 1.0))
		if _fx_lunge <= 0.0:
			_avatar_anchor.rotation.x = lerp_angle(_avatar_anchor.rotation.x, -0.05 * blend, clampf(delta * 10.0, 0.0, 1.0))
	else:
		_avatar_anchor.rotation.z = lerp_angle(_avatar_anchor.rotation.z, 0.0, clampf(delta * 12.0, 0.0, 1.0))
	_avatar_anchor.position.y = lerp(_avatar_anchor.position.y, bob, clampf(delta * 10.0, 0.0, 1.0))


# ===========================================================================
# Voice playback (VoicePool clips only; no external APIs on any peer)
# ===========================================================================

## Safe host-AI logger bridge: logs through /root/AIDirector.log_ai_event("mimic", ...) when the
## autoload exists, and silently does nothing in standalone tests without AIDirector.
func _ai_log(message: String, data: Dictionary = {}) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return
	var tree_root: Window = (loop as SceneTree).root
	if tree_root == null or not tree_root.has_node("AIDirector"):
		return
	var ai: Node = tree_root.get_node_or_null("AIDirector")
	if ai == null or not ai.has_method("log_ai_event"):
		return
	ai.call("log_ai_event", "mimic", "%s: %s" % [name, message], data)


func _fetch_clip_bytes(clip_id: String) -> PackedByteArray:
	if clip_id == "":
		return PackedByteArray()
	var vp: Node = _autoload_node("VoicePool")
	if vp == null or not vp.has_method("get_clip_bytes"):
		return PackedByteArray()
	var res: Variant = vp.call("get_clip_bytes", clip_id)
	if res is PackedByteArray:
		var bytes: PackedByteArray = res
		return bytes
	return PackedByteArray()


func _host_dispatch_voice(clip_id: String, line: String, mode: String, disp_name: String, target_peer: int, duration: float, is_radio: bool) -> void:
	## Host: fetch bytes once; if present mirror to clients reliably and play locally.
	## If the bytes are not there yet (clip still being committed / manifest beat the bytes),
	## retry briefly before giving up — the directive is already applied either way. A newer
	## voice action (or a silent order) bumps `_voice_seq` and supersedes a pending retry.
	_voice_seq += 1
	var token: int = _voice_seq
	var bytes: PackedByteArray = _fetch_clip_bytes(clip_id)
	if bytes.is_empty():
		_ai_log("voice clip bytes missing; retrying", {"clip_id": clip_id, "bytes": 0, "mode": mode, "radio": is_radio, "retry_attempts": VOICE_RETRY_ATTEMPTS})
		_host_await_clip(clip_id, line, mode, disp_name, target_peer, duration, is_radio, token, VOICE_RETRY_WAIT)
		return
	_deliver_voice(clip_id, line, mode, disp_name, target_peer, duration, is_radio, token, bytes)


func _host_await_clip(clip_id: String, line: String, mode: String, disp_name: String, target_peer: int, duration: float, is_radio: bool, token: int, wait_s: float) -> void:
	for _attempt in VOICE_RETRY_ATTEMPTS:
		if not is_inside_tree():
			return
		await get_tree().create_timer(wait_s).timeout
		if not is_inside_tree() or not alive or not _is_host_mode():
			return
		if token != _voice_seq:
			_ai_log("voice clip retry superseded", {"clip_id": clip_id, "bytes": 0, "reason": "newer_action"})
			return
		var bytes: PackedByteArray = _fetch_clip_bytes(clip_id)
		if not bytes.is_empty():
			_deliver_voice(clip_id, line, mode, disp_name, target_peer, duration, is_radio, token, bytes)
			return
	_ai_log("voice clip bytes unavailable; audio skipped", {"clip_id": clip_id, "bytes": 0, "mode": mode, "radio": is_radio, "reason": "retry_exhausted"})


func _deliver_voice(clip_id: String, line: String, mode: String, disp_name: String, target_peer: int, duration: float, is_radio: bool, token: int, bytes: PackedByteArray) -> void:
	if token != _voice_seq or bytes.is_empty():
		return
	_ai_log("voice clip dispatched", {"clip_id": clip_id, "bytes": bytes.size(), "mode": mode, "radio": is_radio, "speaker": disp_name})
	_radio_speaker_id = 900 + (absi(hash(clip_id)) % 1000)
	if _can_rpc():
		rpc("_rpc_mimic_voice", clip_id, line, mode, disp_name, target_peer, duration)
	_play_voice_bytes(bytes, is_radio, clip_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_mimic_voice(clip_id: String, line: String, mode: String, display_name_in: String, target_peer: int, duration: float) -> void:
	## Clients: fetch the same clip from the local VoicePool and play it locally.
	## (`line`, `display_name_in` and `target_peer` arrive for parity only; Mimic lines are
	## voice-only and never emit subtitle/chat text.)
	if _is_host_mode():
		return
	if not alive:
		return
	if clip_id == "":
		return
	var is_radio: bool = mode == "radio"
	_radio_speaker_id = 900 + (absi(hash(clip_id)) % 1000)
	_speaking_remaining = maxf(_speaking_remaining, duration + (2.0 if is_radio else 0.5))
	if is_radio:
		_radio_hijack_remaining = maxf(_radio_hijack_remaining, duration + 2.0)
	_voice_seq += 1
	var token: int = _voice_seq
	var bytes: PackedByteArray = _fetch_clip_bytes(clip_id)
	if not bytes.is_empty():
		_play_voice_bytes(bytes, is_radio, clip_id)
		return
	# The clip may still be arriving through VoicePool's chunked transfer (or the manifest
	# beat the bytes): ask for it again and retry briefly. A newer voice action supersedes
	# this one; if the bytes never arrive, audio is skipped safely (voice-only, no chat text).
	_client_await_clip(clip_id, token, is_radio, VOICE_RETRY_WAIT)


func _client_await_clip(clip_id: String, token: int, is_radio: bool, wait_s: float) -> void:
	var vp: Node = _autoload_node("VoicePool")
	if vp != null and vp.has_method("request_clip"):
		vp.call("request_clip", clip_id)
	for _attempt in VOICE_RETRY_ATTEMPTS:
		if not is_inside_tree():
			return
		await get_tree().create_timer(wait_s).timeout
		if not is_inside_tree() or not alive:
			return
		if token != _voice_seq:
			return
		var bytes: PackedByteArray = _fetch_clip_bytes(clip_id)
		if not bytes.is_empty():
			_play_voice_bytes(bytes, is_radio, clip_id)
			return


func _play_voice_bytes(bytes: PackedByteArray, is_radio: bool, clip_id: String = "") -> void:
	if bytes.is_empty():
		return
	var vs: Node = _autoload_node("VoiceService")
	if vs == null:
		return
	_voice_plays += 1
	_last_voice_clip_id = clip_id
	_last_voice_mode = "radio" if is_radio else "proximity"
	_last_voice_bytes = bytes.size()
	_last_voice_speaker_id = _radio_speaker_id if is_radio else -1
	if is_radio:
		if vs.has_method("play_radio_clip"):
			vs.call("play_radio_clip", bytes, _radio_speaker_id)
	else:
		if vs.has_method("play_spatial_clip_from_node"):
			var anchor: Node3D = self
			if _voice_anchor != null and is_instance_valid(_voice_anchor):
				anchor = _voice_anchor
			vs.call("play_spatial_clip_from_node", anchor, bytes)


func _is_online_mode() -> bool:
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not nm.has_method("is_online"):
		return false
	var v: Variant = nm.call("is_online")
	return v is bool and bool(v)


# ===========================================================================
# Bestiary
# ===========================================================================

static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Verify squadmates visually, not just by callsign: check the chassis armor paint, optic visor and chest lamp up close, then confirm by radio.",
		"Beware radio lures: a hijacked Walkie-Talkie can throw a familiar voice at you from anywhere on the floor - never walk toward a radio voice while isolated.",
		"Count your squad: destroyed units' voices can be mimicked from their recorded voice pool - a callsign that answers after its owner was destroyed is not your teammate.",
		"Stay grouped with teammates: its claw hits for 40 (three hits kill), but on a truly isolated target - no living teammate within ten metres - taken from the shadows or an ambush order, the first strike is a lethal execution. A teammate inside that ring turns it back into a normal hit.",
	]
	return {
		"name": "Mimic",
		"category": "enemy",
		"lore": "It rebuilds itself from a recon robot's remains: the chassis and armor paint, the optic face and visor, the stencilled callsign, a chest-mounted lamp burning at the same angle, and the recorded voice pool tied to that unit's persistent player_uuid. It prefers the voices of destroyed units, speaking to you up close over proximity or hijacking the Walkie-Talkie radio channel in the dead unit's voice. The roster says they are destroyed; the figure at the edge of your chest lamp says otherwise, and it shadows isolated stragglers from just outside comfortable range before closing in. Its claw hits for 40, and a unit caught truly alone - no teammate within ten metres - is executed by the first strike out of the shadows. Stay grouped and it is only a heavy hit.",
		"survival_tips": tips,
	}
