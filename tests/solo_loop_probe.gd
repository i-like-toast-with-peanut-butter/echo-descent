extends Node
## Lead-owned end-to-end solo integration probe.
## Survives scene changes via a worker parented to /root, drives the real
## Hub -> Facility -> Airlock -> next floor -> save/load loop, then restores
## the local profile, host settings and test save slot.
## Usage: godot --headless --path . res://tests/solo_loop_probe.tscn

const PROBE_PORT := 18973
const PROBE_SLOT := 3
const PROBE_SEED := 424242


func _ready() -> void:
	var worker := ProbeWorker.new()
	worker.name = "SoloLoopProbeWorker"
	get_tree().root.add_child.call_deferred(worker)


class ProbeWorker extends Node:
	const SLOT := 3
	const SEED_VALUE := 424242

	var _port: int = 0
	var passes: int = 0
	var failures: Array[String] = []
	var _terminal_events: Array[String] = []
	var _profile_abs: String = ""
	var _slot_abs: String = ""
	var _settings_abs: String = ""
	var _profile_backup: String = ""
	var _slot_backup: String = ""
	var _settings_backup: Dictionary = {}
	var _had_profile: bool = false
	var _had_slot: bool = false
	var _had_settings: bool = false
	var _core_before: int = 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		call_deferred("_run")

	func _check(label: String, condition: bool, detail: String = "") -> void:
		if condition:
			passes += 1
			print("  [PASS] %s" % label)
		else:
			var msg := label if detail == "" else "%s — %s" % [label, detail]
			failures.append(msg)
			print("  [FAIL] %s" % msg)

	func _section(title: String) -> void:
		print("\n== %s ==" % title)

	func _frames(count: int) -> void:
		for _i in range(count):
			await get_tree().process_frame

	func _physics_frames(count: int) -> void:
		for _i in range(count):
			await get_tree().physics_frame

	func _wait_until(predicate: Callable, timeout_sec: float) -> bool:
		var start := Time.get_ticks_msec()
		var limit := int(timeout_sec * 1000.0)
		while Time.get_ticks_msec() - start < limit:
			if bool(predicate.call()):
				return true
			await get_tree().process_frame
		return bool(predicate.call())

	func _scene_ready(expected_phase: String, expected_floor: int = -1) -> bool:
		if GameSession.phase != expected_phase or GameSession.scene_id != expected_phase:
			return false
		if GameSession.current_scene_root == null or not is_instance_valid(GameSession.current_scene_root):
			return false
		if not GameSession.current_scene_root.is_inside_tree():
			return false
		if GameSession.local_player == null or not is_instance_valid(GameSession.local_player):
			return false
		if not GameSession.local_player.is_inside_tree():
			return false
		if expected_floor >= 0 and GameSession.floor_depth != expected_floor:
			return false
		return true

	func _wait_scene(expected_phase: String, expected_floor: int = -1, timeout_sec: float = 7.0) -> bool:
		return await _wait_until(func() -> bool: return _scene_ready(expected_phase, expected_floor), timeout_sec)

	func _on_terminal_requested(terminal_type: String, _player: Node) -> void:
		_terminal_events.append(terminal_type)

	func _on_notification(text: String) -> void:
		print("  [notify] %s" % text)

	func _find_terminal(terminal_type: String) -> Node:
		for node in get_tree().get_nodes_in_group("interactables"):
			if node == null or not is_instance_valid(node):
				continue
			var tt = node.get("terminal_type")
			if tt != null and str(tt) == terminal_type:
				return node
		return null

	func _backup_user_state() -> void:
		_profile_abs = ProjectSettings.globalize_path("user://profile.cfg")
		_slot_abs = ProjectSettings.globalize_path(SaveManager.slot_path(SLOT))
		_settings_abs = ProjectSettings.globalize_path("user://host_settings.cfg")
		_had_profile = FileAccess.file_exists(_profile_abs)
		if _had_profile:
			_profile_backup = FileAccess.get_file_as_string(_profile_abs)
		_had_slot = FileAccess.file_exists(_slot_abs)
		if _had_slot:
			_slot_backup = FileAccess.get_file_as_string(_slot_abs)
		_had_settings = FileAccess.file_exists(_settings_abs)
		_settings_backup = AIDirector.get_settings().duplicate(true)

	func _restore_user_state() -> void:
		# Restore profile file byte-for-byte.
		if _had_profile:
			var f := FileAccess.open(_profile_abs, FileAccess.WRITE)
			if f != null:
				f.store_string(_profile_backup)
				f.close()
		# Restore test slot 3.
		if _had_slot:
			var f2 := FileAccess.open(_slot_abs, FileAccess.WRITE)
			if f2 != null:
				f2.store_string(_slot_backup)
				f2.close()
		else:
			if FileAccess.file_exists(_slot_abs):
				DirAccess.remove_absolute(_slot_abs)
		# Restore host settings.
		AIDirector.save_settings(_settings_backup)
		if not _had_settings and FileAccess.file_exists(_settings_abs):
			DirAccess.remove_absolute(_settings_abs)

	func _run() -> void:
		print("=== Echo Descent solo integration probe ===")
		await _frames(2)
		_backup_user_state()
		_core_before = NetworkManager.get_core_data()
		GameSession.terminal_requested.connect(_on_terminal_requested)
		GameSession.notification_posted.connect(_on_notification)
		# Keep the host AI Director quiet for deterministic timing; restored at the end.
		AIDirector.save_settings({"director_enabled": false})

		# ------------------------------------------------------------------
		_section("1. Host lobby -> Surface Hub")
		var hosted: bool = false
		var base_port: int = 30000 + (int(Time.get_ticks_usec()) % 20000)
		for attempt in range(6):
			_port = base_port + attempt
			if GameSession.host_fresh_lobby(_port):
				hosted = true
				break
			await _frames(2)
		_check("host_fresh_lobby returns true", hosted, "tried from port %d" % base_port)
		var hub_ok: bool = await _wait_scene("hub", -1, 7.0)
		_check("Hub scene becomes ready", hub_ok, "phase=%s scene=%s" % [GameSession.phase, GameSession.scene_id])
		if not hub_ok:
			await _finish()
			return
		_check("NetworkManager host/online", NetworkManager.is_host() and NetworkManager.is_online())
		_check("Roster has host only", NetworkManager.get_players().size() == 1)
		_check("Local player spawned", GameSession.local_player != null and GameSession.player_nodes.has(NetworkManager.get_local_peer_id()))
		_check("HUD overlay exists", get_tree().get_first_node_in_group("hud") != null)
		var hub_ui: Node = get_tree().get_first_node_in_group("hub_ui")
		_check("HubUI overlay exists", hub_ui != null)
		var hub_root: Node = GameSession.current_scene_root
		var hub_player: Node = GameSession.local_player
		_check("Hub player is inside tree", hub_player != null and hub_player.is_inside_tree())
		var hub_inv = hub_player.get("inventory")
		_check("Starting kit: walkie-talkie only (no handheld flashlight)", hub_inv != null and hub_inv.has_item("walkie_talkie") and not hub_inv.has_item("flashlight"))
		_check("Chest lamp available without handheld light", hub_player.get("flashlight") != null)

		# Hub terminals open the appropriate UI modal.
		if hub_ui != null and hub_ui.has_method("get_open_terminal_type"):
			for ttype in ["mic_calibration", "locker", "meta_progression", "field_manual", "descent_elevator"]:
				_terminal_events.clear()
				var term: Node = _find_terminal(ttype)
				_check("Hub terminal present: %s" % ttype, term != null)
				if term == null:
					continue
				term.call("interact", hub_player)
				await _frames(3)
				_check("Terminal event emitted: %s" % ttype, _terminal_events.has(ttype))
				var open_type: String = str(hub_ui.call("get_open_terminal_type"))
				_check("HubUI opened: %s" % ttype, open_type == ttype, "open='%s'" % open_type)
				if hub_ui.has_method("close_modal"):
					hub_ui.call("close_modal")
				await _frames(3)
				_check("UI unblocked after closing %s" % ttype, not GameSession.is_ui_blocked())
		else:
			_check("HubUI exposes modal introspection API", false)

		# ------------------------------------------------------------------
		_section("2. Descent -> Facility floor 1")
		GameSession.active_slot = SLOT
		var started: bool = GameSession.host_start_descent(SEED_VALUE)
		_check("host_start_descent returns true", started)
		var fac_ok: bool = await _wait_scene("facility", 1, 7.0)
		_check("Facility floor 1 ready", fac_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if not fac_ok:
			await _finish()
			return
		_check("Run state seeded", GameSession.run_active and GameSession.run_seed == SEED_VALUE and GameSession.active_slot == SLOT)
		var fac: Node = GameSession.current_scene_root
		var player: Node = GameSession.local_player
		_check("Facility in facility_map group", fac.is_in_group("facility_map"))
		var plan: Dictionary = fac.call("get_plan")
		var rooms: Array = plan.get("rooms", [])
		var enemies: Array = plan.get("enemies", [])
		var traps: Array = plan.get("traps", [])
		_check("Floor 1 generated 8 rooms", rooms.size() == 8, "rooms=%d" % rooms.size())
		_check("Floor 1 spawned 3 enemies", get_tree().get_nodes_in_group("enemies").size() >= 3, "count=%d" % get_tree().get_nodes_in_group("enemies").size())
		_check("Floor 1 plan has 3 traps", traps.size() == 3, "traps=%d" % traps.size())
		_check("Mimic is registered", get_tree().get_nodes_in_group("mimics").size() >= 1)
		var inv_f1 = player.get("inventory")
		_check("Inventory persisted Hub -> Facility", inv_f1 != null and inv_f1.has_item("walkie_talkie") and not inv_f1.has_item("flashlight"))
		# Freeze roaming enemies so the deterministic scripted interactions are not interrupted.
		for e in get_tree().get_nodes_in_group("enemies"):
			if e is Node:
				(e as Node).set_process(false)
				(e as Node).set_physics_process(false)

		# Supply cache requires a keycard.
		var cache_count: int = int(fac.call("get_cache_count"))
		if cache_count > 0:
			var cpos: Vector3 = fac.call("get_cache_pos", 0)
			inv_f1.add_item("keycard", 1)
			await _frames(2)
			player.set("global_position", Vector3(cpos.x, 0.08, cpos.z + 0.8))
			await _physics_frames(2)
			fac.call("cache_interact", 0, player)
			await _frames(3)
			var opened: Array = fac.get("caches_opened")
			_check("Supply cache opens with keycard", opened.has(0), "opened=%s" % str(opened))
			_check("Keycard consumed", not inv_f1.has_item("keycard"))

		# Solo console fallback (4 s arm).
		var console_pos: Vector3 = fac.call("get_console_pos", 0)
		player.set("global_position", Vector3(console_pos.x + 0.6, 0.08, console_pos.z + 0.6))
		await _physics_frames(2)
		fac.call("console_interact", 0, player)
		await _frames(2)
		var arm: Dictionary = fac.call("get_host_arm_state")
		_check("Solo console press arms timer", bool(arm.get("arm_active", false)), str(arm))
		var console_done: bool = await _wait_until(func() -> bool: return bool(fac.get("console_online")), 6.5)
		_check("Co-op console online after solo timer", console_done and bool(fac.get("console_online")))

		# Insert required power cells at the elevator.
		var required: int = int(fac.get("power_cells_required"))
		var elev_pos: Vector3 = fac.call("get_elevator_position")
		player.set("global_position", Vector3(elev_pos.x + 1.6, 0.08, elev_pos.z + 0.6))
		await _physics_frames(2)
		# Each unstackable item consumes a slot; power cells stack in a single slot.
		inv_f1.remove_from_slot(2)
		inv_f1.remove_from_slot(3)
		await _frames(2)
		inv_f1.add_item("power_cell", required)
		await _frames(2)
		_check("Probe has power cells ready", inv_f1.count_item("power_cell") == required, "count=%d" % int(inv_f1.count_item("power_cell")))
		for i in range(required):
			fac.call("elevator_interact", player)
			await _frames(3)
		_check("All power cells inserted", int(fac.get("power_cells_inserted")) == required, "%d/%d" % [int(fac.get("power_cells_inserted")), required])
		_check("Elevator unlocked", bool(fac.get("elevator_unlocked")))
		_check("Power cells consumed from inventory", not inv_f1.has_item("power_cell"))

		# Departure refused when a survivor is not at the elevator.
		var saved_pos: Vector3 = (player as Node3D).global_position
		player.set("global_position", saved_pos + Vector3(14.0, 0.0, 0.0))
		await _physics_frames(2)
		fac.call("elevator_interact", player)
		await _frames(4)
		_check("Departure refused when survivor is away from elevator", GameSession.phase == "facility" and GameSession.floor_depth == 1)
		player.set("global_position", saved_pos)
		await _physics_frames(2)

		# ------------------------------------------------------------------
		_section("3. Elevator -> Airlock intermission")
		fac.call("elevator_interact", player)
		var air_ok: bool = await _wait_scene("airlock", 1, 7.0)
		_check("Airlock floor 1 ready", air_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if not air_ok:
			await _finish()
			return
		var air_player: Node = GameSession.local_player
		var air_ui: Node = get_tree().get_first_node_in_group("airlock_ui")
		_check("AirlockUI overlay exists", air_ui != null)
		var core_after_airlock: int = NetworkManager.get_core_data()
		_check("Core Data awarded (+30 for floor 1)", core_after_airlock - _core_before == 30, "delta=%d" % (core_after_airlock - _core_before))
		var inv_air = air_player.get("inventory")
		_check("Inventory restored at Airlock", inv_air != null and inv_air.has_item("walkie_talkie") and not inv_air.has_item("flashlight"))
		_check("All players revived alive at Airlock", bool(NetworkManager.get_player(NetworkManager.get_local_peer_id()).get("alive", false)))
		_check("Elevator transition cleared old facility", not is_instance_valid(fac) or fac.is_queued_for_deletion())

		# Airlock terminal modals.
		if air_ui != null and air_ui.has_method("get_open_terminal_type"):
			for atype in ["vending", "ready_check", "host_override"]:
				_terminal_events.clear()
				var aterm: Node = _find_terminal(atype)
				_check("Airlock terminal present: %s" % atype, aterm != null)
				if aterm == null:
					continue
				aterm.call("interact", air_player)
				await _frames(3)
				_check("AirlockUI opened: %s" % atype, str(air_ui.call("get_open_terminal_type")) == atype, str(air_ui.call("get_open_terminal_type")))
				if air_ui.has_method("close_modal"):
					air_ui.call("close_modal")
				await _frames(3)
				_check("UI unblocked after closing %s" % atype, not GameSession.is_ui_blocked())
		else:
			_check("AirlockUI exposes modal introspection API", false)

		# Autosave at the Airlock.
		await get_tree().create_timer(1.35).timeout
		_check("Airlock autosaved slot 3", SaveManager.has_save(SLOT))
		var saved1: Dictionary = SaveManager.load_run(SLOT)
		_check("Autosave seed/floor", int(saved1.get("seed", 0)) == SEED_VALUE and int(saved1.get("floor_depth", 0)) == 1, "seed=%s floor=%s" % [str(saved1.get("seed", "?")), str(saved1.get("floor_depth", "?"))])
		var saved_players: Dictionary = saved1.get("players", {})
		var my_uuid: String = str(NetworkManager.get_local_info().get("uuid", ""))
		_check("Autosave includes local player state", saved_players.has(my_uuid))
		if saved_players.has(my_uuid):
			var my_saved: Dictionary = saved_players[my_uuid]
			_check("Autosave inventory carries walkie-talkie (no handheld flashlight)", JSON.stringify(my_saved.get("inventory", [])).find("walkie_talkie") != -1 and JSON.stringify(my_saved.get("inventory", [])).find("flashlight") == -1)

		# Vending purchases (cache loot may already have banked some research/scrap).
		var base_research: int = GameSession.research_total
		var base_scrap: int = GameSession.scrap_total
		var old_max_health: float = float(air_player.call("get_max_health"))
		GameSession.add_run_currency("research", 100)
		await _frames(2)
		_check("Research credited locally", GameSession.research_total == base_research + 100, "research=%d base=%d" % [GameSession.research_total, base_research])
		GameSession.request_purchase("suit_plating")
		await _frames(3)
		_check("Bought suit_plating (research -50)", GameSession.research_total == base_research + 50 and int(GameSession.run_upgrades.get("suit_plating", 0)) == 1, "research=%d upgrades=%s" % [GameSession.research_total, str(GameSession.run_upgrades)])
		_check("Suit Plating raises max health by 30", is_equal_approx(float(air_player.call("get_max_health")), old_max_health + 30.0), "before=%.1f after=%.1f" % [old_max_health, float(air_player.call("get_max_health"))])
		GameSession.add_run_currency("scrap", 5)
		await _frames(2)
		GameSession.request_purchase("convert_scrap")
		await _frames(3)
		_check("Scrap converted (5 scrap -> 12 research)", GameSession.research_total == base_research + 62 and GameSession.scrap_total == base_scrap, "research=%d scrap=%d base_scrap=%d" % [GameSession.research_total, GameSession.scrap_total, base_scrap])
		GameSession.request_purchase("med_gel")
		await _frames(3)
		_check("Med-Gel bought and heals to full", GameSession.research_total == base_research + 37 and is_equal_approx(float(air_player.get("health")), float(air_player.get("max_health"))), "research=%d hp=%.1f/%.1f" % [GameSession.research_total, float(air_player.get("health")), float(air_player.get("max_health"))])
		await get_tree().create_timer(1.35).timeout
		var saved2: Dictionary = SaveManager.load_run(SLOT)
		_check("Autosave updated after vending", int(saved2.get("research", 0)) == base_research + 37 and int(saved2.get("scrap", -1)) == base_scrap and int(saved2.get("upgrades", {}).get("suit_plating", 0)) == 1, "research=%s scrap=%s upgrades=%s" % [str(saved2.get("research", "?")), str(saved2.get("scrap", "?")), str(saved2.get("upgrades", "?"))])

		# Ready-check -> 3 s countdown -> floor 2.
		GameSession.request_ready_toggle()
		await _frames(3)
		_check("Local player marked ready", GameSession.is_local_ready())
		_check("Countdown started", float(GameSession.get_airlock_status().get("countdown", 0.0)) > 0.0)
		var f2_ok: bool = await _wait_scene("facility", 2, 8.0)
		_check("Countdown descends to Facility floor 2", f2_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if not f2_ok:
			await _finish()
			return
		var f2_player: Node = GameSession.local_player
		var inv_f2 = f2_player.get("inventory")
		_check("Floor 2 inventory carried over", inv_f2 != null and inv_f2.has_item("walkie_talkie") and not inv_f2.has_item("flashlight"))
		_check("Run upgrades carried to floor 2", int(GameSession.run_upgrades.get("suit_plating", 0)) == 1 and is_equal_approx(float(f2_player.call("get_max_health")), old_max_health + 30.0))
		_check("Economy carried to floor 2", GameSession.research_total == base_research + 37 and GameSession.scrap_total == base_scrap, "research=%d scrap=%d" % [GameSession.research_total, GameSession.scrap_total])
		var seed_f2: int = GameSession.run_seed
		_check("Floor 2 seed derives a new layout seed", seed_f2 != SEED_VALUE)
		var f2: Node = GameSession.current_scene_root
		var f2_plan: Dictionary = f2.call("get_plan")
		var f2_rooms: Array = f2_plan.get("rooms", [])
		_check("Floor 2 has 10 rooms", f2_rooms.size() == 10, "rooms=%d" % f2_rooms.size())
		for e in get_tree().get_nodes_in_group("enemies"):
			if e is Node:
				(e as Node).set_process(false)
				(e as Node).set_physics_process(false)

		# Emergency squad reboot: when every unit is dead, the host counts down and respawns all.
		f2_player.call("_die_local", "Probe hazard")
		await _frames(3)
		var wipe_state: Dictionary = GameSession.get_squad_respawn_state()
		var f2_spec: Dictionary = f2_player.call("get_spectate_state") as Dictionary
		_check("All-dead starts the emergency squad reboot countdown", not bool(f2_player.get("alive")) and bool(wipe_state.get("pending", false)) and int(wipe_state.get("seconds", 0)) >= 1, str(wipe_state))
		_check("Dead solo unit has no living spectate target and waits for the reboot", not bool(f2_spec.get("can_spectate", true)) and not bool(f2_spec.get("active", true)), str(f2_spec))
		GameSession.squad_respawn_remaining = 0.25
		var respawned_ok: bool = await _wait_until(func() -> bool: return bool(f2_player.get("alive")) and not bool(GameSession.get_squad_respawn_state().get("pending", true)), 4.0)
		_check("Squad reboot respawns the last unit alive", respawned_ok, "pending=%s" % str(GameSession.get_squad_respawn_state()))
		var f2_hp: float = float(f2_player.get("health"))
		var f2_bat: float = float(f2_player.get("flashlight_battery"))
		var f2_inv_after = f2_player.get("inventory")
		var spawn0: Transform3D = GameSession.spawn_transforms[0] if GameSession.spawn_transforms.size() > 0 else Transform3D.IDENTITY
		var spawn_dist: float = Vector2(f2_player.global_position.x - spawn0.origin.x, f2_player.global_position.z - spawn0.origin.z).length()
		_check("Squad reboot respawns at the floor spawn ring with 50 HP / 50 battery / default walkie kit", bool(f2_player.get("alive")) and absf(f2_hp - 50.0) < 0.1 and absf(f2_bat - 50.0) < 0.1 and f2_inv_after != null and f2_inv_after.has_item("walkie_talkie") and spawn_dist < 1.5 and int(GameSession.get_squad_respawn_state().get("count", 0)) >= 1, "hp=%.1f bat=%.1f dist=%.2f pos=%s spawn=%s" % [f2_hp, f2_bat, spawn_dist, str(f2_player.global_position), str(spawn0.origin)])
		_check("Roster alive again after squad reboot", bool(NetworkManager.get_player(NetworkManager.get_local_peer_id()).get("alive", false)))

		# Force an airlock visit on floor 2 to test autosave & host override.
		_section("4. Floor 2 airlock, Host override -> floor 3, save/load resume")
		GameSession.facility_request_airlock()
		var air2_ok: bool = await _wait_scene("airlock", 2, 7.0)
		_check("Airlock floor 2 ready", air2_ok)
		if not air2_ok:
			await _finish()
			return
		_check("Core Data awarded again (+40 for floor 2)", NetworkManager.get_core_data() - core_after_airlock == 40, "delta=%d" % (NetworkManager.get_core_data() - core_after_airlock))
		await get_tree().create_timer(1.35).timeout
		var saved_floor2: Dictionary = SaveManager.load_run(SLOT)
		_check("Slot 3 now holds floor 2 airlock save", int(saved_floor2.get("floor_depth", 0)) == 2 and int(saved_floor2.get("research", -1)) == base_research + 37)
		GameSession.request_host_override()
		var f3_ok: bool = await _wait_scene("facility", 3, 5.0)
		_check("Host override descends immediately to floor 3", f3_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if f3_ok:
			_check("Floor 3 preserves upgrades/economy", int(GameSession.run_upgrades.get("suit_plating", 0)) == 1 and GameSession.research_total == base_research + 37 and GameSession.scrap_total == base_scrap, "research=%d scrap=%d" % [GameSession.research_total, GameSession.scrap_total])
			_check("Floor 3 seed differs from floor 2", GameSession.run_seed != seed_f2)
			var f3_player: Node = GameSession.local_player
			_check("Floor 3 local player alive with restored inventory", bool(f3_player.get("alive")) and f3_player.get("inventory").has_item("walkie_talkie"))

		# Return to main menu and verify cleanup.
		_section("5. Return to menu + load saved Airlock run")
		GameSession.host_return_to_menu()
		var menu_ok: bool = await _wait_until(func() -> bool: return GameSession.phase == "menu" and GameSession.scene_id == "main_menu", 6.0)
		_check("Returned to main menu", menu_ok, "phase=%s scene=%s" % [GameSession.phase, GameSession.scene_id])
		await _frames(3)
		_check("HUD removed on main menu", get_tree().get_first_node_in_group("hud") == null)
		_check("Network offline after returning to menu", not NetworkManager.is_online() and not NetworkManager.is_host())
		_check("Local player reference cleared", GameSession.local_player == null)
		_check("Saved slot 3 preserved after leaving lobby", SaveManager.has_save(SLOT))

		var rehost: bool = GameSession.host_fresh_lobby(_port)
		if not rehost:
			_port += 1
			rehost = GameSession.host_fresh_lobby(_port)
		_check("Re-host lobby for save load", rehost, "port=%d" % _port)
		var hub2_ok: bool = await _wait_scene("hub", -1, 7.0)
		_check("Hub ready on re-host", hub2_ok)
		if not hub2_ok:
			await _finish()
			return
		var loaded_ok: bool = GameSession.host_load_saved_run(SLOT)
		_check("host_load_saved_run(3) returns true", loaded_ok)
		var air_load_ok: bool = await _wait_scene("airlock", 2, 7.0)
		_check("Loaded run resumes in Airlock floor 2", air_load_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if air_load_ok:
			var lp: Node = GameSession.local_player
			_check("Loaded run keeps suit_plating upgrade", int(GameSession.run_upgrades.get("suit_plating", 0)) == 1)
			_check("Loaded run keeps economy", GameSession.research_total == base_research + 37 and GameSession.scrap_total == base_scrap, "research=%d scrap=%d" % [GameSession.research_total, GameSession.scrap_total])
			_check("Loaded run restores inventory", lp.get("inventory").has_item("walkie_talkie") and not lp.get("inventory").has_item("flashlight"))
			_check("Loaded run restores health bonus", is_equal_approx(float(lp.call("get_max_health")), old_max_health + 30.0), "max_hp=%.1f expected=%.1f" % [float(lp.call("get_max_health")), old_max_health + 30.0])
			_check("Loaded airlock did not re-award Core Data", NetworkManager.get_core_data() - _core_before == 70, "delta=%d" % (NetworkManager.get_core_data() - _core_before))
			_check("Loaded airlock has UI overlays", get_tree().get_first_node_in_group("hud") != null and get_tree().get_first_node_in_group("airlock_ui") != null)
			await get_tree().create_timer(1.2).timeout
		GameSession.host_return_to_menu()
		await _wait_until(func() -> bool: return GameSession.phase == "menu", 5.0)

		await _finish()

	func _finish() -> void:
		if GameSession.phase != "menu":
			GameSession.host_return_to_menu()
			await _wait_until(func() -> bool: return GameSession.phase == "menu", 4.0)
		await _frames(2)
		_restore_user_state()
		# Detach from the tree so the scene reloads no stale probe root.
		queue_free()
		print("\n=== SOLO PROBE RESULT: %d passed, %d failed ===" % [passes, failures.size()])
		if failures.is_empty():
			print("SOLO PROBE PASSED")
			get_tree().quit(0)
		else:
			for f in failures:
				print("  FAILED: %s" % f)
			print("SOLO PROBE FAILED")
			get_tree().quit(1)
