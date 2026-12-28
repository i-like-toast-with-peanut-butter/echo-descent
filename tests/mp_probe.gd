extends Node
## Lead-owned real two-process ENet integration probe.
## Launch one host and one or two clients (see tools/mp_check.ps1):
##   godot --headless --path . res://tests/mp_probe.tscn -- --role=host --port=31500 --late=1
##   godot --headless --path . res://tests/mp_probe.tscn -- --role=client --port=31500
## Run each process with its own APPDATA to isolate profile/saves/settings.

func _ready() -> void:
	var role := "host"
	var port := 31500
	var host_ip := "127.0.0.1"
	var late_enabled := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--host="):
			host_ip = arg.trim_prefix("--host=")
		elif arg == "--late=1" or arg == "--late":
			late_enabled = true
	var worker := MPWorker.new()
	worker.name = "MPProbe"
	worker.role = role
	worker.port = port
	worker.host_ip = host_ip
	worker.late_enabled = late_enabled
	get_tree().root.add_child.call_deferred(worker)


class MPWorker extends Node:
	const SEED_VALUE := 777001

	var role: String = "host"
	var port: int = 31500
	var host_ip: String = "127.0.0.1"
	var late_enabled: bool = false

	var passes: int = 0
	var failures: Array[String] = []
	var _acks: Dictionary = {}
	var _last_scene_tag: String = ""
	var _started_ms: int = 0
	var _client_leaving: bool = false
	var _client_saw_playable: bool = false
	var _client_checks: int = 0
	var _client_failures: int = 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_started_ms = Time.get_ticks_msec()
		# Quieten the AI Director in probe processes (isolated APPDATA or restored by caller).
		AIDirector.save_settings({"director_enabled": false})
		call_deferred("_run")

	# ------------------------------------------------------------------
	# RPC surface (node path /root/MPProbe exists on both sides)
	# ------------------------------------------------------------------

	@rpc("any_peer", "call_remote", "reliable")
	func cmd(op: String, args: Dictionary) -> void:
		if role != "client":
			return
		if multiplayer.get_remote_sender_id() != 1:
			return
		_exec_client_command(op, args)

	@rpc("any_peer", "call_remote", "reliable")
	func ack(tag: String, data: Dictionary) -> void:
		if role != "host":
			return
		_acks[tag] = {"data": data, "sender": multiplayer.get_remote_sender_id()}

	# ------------------------------------------------------------------
	# Utilities
	# ------------------------------------------------------------------

	func _check(label: String, condition: bool, detail: String = "") -> void:
		if condition:
			passes += 1
			print("  [PASS] host: %s" % label)
		else:
			var msg := label if detail == "" else "%s — %s" % [label, detail]
			failures.append(msg)
			print("  [FAIL] host: %s" % msg)

	func _section(title: String) -> void:
		print("\n== %s ==" % title)

	func _wait_until(predicate: Callable, timeout_sec: float) -> bool:
		var start := Time.get_ticks_msec()
		var limit := int(timeout_sec * 1000.0)
		while Time.get_ticks_msec() - start < limit:
			if bool(predicate.call()):
				return true
			await get_tree().process_frame
		return bool(predicate.call())

	func _local_scene_ready(expected_phase: String, expected_floor: int = -1) -> bool:
		if GameSession.phase != expected_phase or GameSession.scene_id != expected_phase:
			return false
		if expected_floor >= 0 and GameSession.floor_depth != expected_floor:
			return false
		var root: Node = GameSession.current_scene_root
		if root == null or not is_instance_valid(root) or not root.is_inside_tree():
			return false
		var lp: Node = GameSession.local_player
		if lp == null or not is_instance_valid(lp) or not lp.is_inside_tree():
			return false
		return true

	func _host_wait_scene(expected_phase: String, expected_floor: int, timeout_sec: float = 8.0) -> bool:
		return await _wait_until(func() -> bool: return _local_scene_ready(expected_phase, expected_floor), timeout_sec)

	func _wait_ack(tag: String, timeout_sec: float, expected_sender: int = 0) -> Dictionary:
		var start := Time.get_ticks_msec()
		var limit := int(timeout_sec * 1000.0)
		while Time.get_ticks_msec() - start < limit:
			if _acks.has(tag):
				var entry: Dictionary = _acks[tag]
				var sender: int = int(entry.get("sender", 0))
				if expected_sender == 0 or sender == expected_sender:
					var data: Dictionary = entry.get("data", {})
					return data
			await get_tree().process_frame
		return {}

	func _send_cmd(peer_id: int, op: String, args: Dictionary = {}) -> void:
		_acks.erase(op)
		rpc_id(peer_id, "cmd", op, args)

	func _await_cmd(peer_id: int, op: String, args: Dictionary = {}, timeout_sec: float = 6.0) -> Dictionary:
		_send_cmd(peer_id, op, args)
		return await _wait_ack(op, timeout_sec, peer_id)

	func _drop_peer_acks(peer_id: int) -> void:
		for tag in _acks.keys():
			var entry: Dictionary = _acks[tag]
			if int(entry.get("sender", 0)) == peer_id:
				_acks.erase(tag)

	func _inv_has(inv: Variant, item_id: String) -> bool:
		if not (inv is Array):
			return false
		for entry in (inv as Array):
			if entry is Dictionary:
				var d: Dictionary = entry
				if str(d.get("id", "")) == item_id and int(d.get("count", 0)) > 0:
					return true
		return false

	func _other_peer() -> int:
		var roster: Dictionary = NetworkManager.get_players()
		for pid in roster.keys():
			if int(pid) != 1 and int(pid) != NetworkManager.get_local_peer_id():
				return int(pid)
		return 0

	func _teleport_local(pos: Vector3, settle_sec: float = 0.38) -> void:
		var lp: Node = GameSession.local_player
		if lp == null or not is_instance_valid(lp):
			return
		lp.set("global_position", pos)
		lp.set("velocity", Vector3.ZERO)
		await get_tree().create_timer(settle_sec).timeout

	func _tone(duration_sec: float, freq: float = 440.0, amp: float = 0.45) -> PackedFloat32Array:
		var count: int = int(duration_sec * 16000.0)
		var out := PackedFloat32Array()
		out.resize(count)
		for i in range(count):
			var t: float = float(i) / 16000.0
			# Amplitude-modulated tone (speech-like envelope) stays comfortably above the VAD threshold.
			out[i] = sin(TAU * freq * t) * amp * (0.65 + 0.35 * sin(TAU * 5.0 * t))
		return out

	func _freeze_enemies() -> void:
		for e in get_tree().get_nodes_in_group("enemies"):
			if e is Node:
				(e as Node).set_process(false)
				(e as Node).set_physics_process(false)

	# ------------------------------------------------------------------
	# Entry
	# ------------------------------------------------------------------

	func _run() -> void:
		await get_tree().process_frame
		if role == "host":
			await _run_host()
		else:
			await _run_client()

	# ==================================================================
	# HOST FLOW
	# ==================================================================

	func _run_host() -> void:
		print("=== Echo Descent MP probe (HOST, port %d, late=%s) ===" % [port, str(late_enabled)])
		_section("1. Host lobby + client join -> Hub")
		var hosted: bool = GameSession.host_fresh_lobby(port)
		_check("host_fresh_lobby", hosted, "port=%d" % port)
		if not hosted:
			await _host_finish()
			return
		var hub_ok: bool = await _host_wait_scene("hub", 0, 8.0)
		_check("host hub ready", hub_ok)
		if not hub_ok:
			await _host_finish()
			return
		var host_core0: int = NetworkManager.get_core_data()
		var ack_hub: Dictionary = await _wait_ack("scene:hub:0", 25.0)
		if ack_hub.is_empty():
			_check("client joined hub (scene ack)", false, "timeout waiting for client scene:hub:0")
			await _host_finish()
			return
		var client_peer: int = int(ack_hub.get("peer", 0))
		_check("client scene ack identifies remote peer", client_peer > 1, "peer=%d" % client_peer)
		_check("roster has 2 players", NetworkManager.get_players().size() == 2)
		_check("host spawned proxy for client", GameSession.player_nodes.has(client_peer), "nodes=%s" % str(GameSession.player_nodes.keys()))
		_check("client sees 2 player nodes", int(ack_hub.get("nodes", 0)) == 2, "got %s" % str(ack_hub.get("nodes", 0)))
		var hub_inv: Variant = ack_hub.get("inv", [])
		_check("client starting kit synced (walkie only, no handheld flashlight)", _inv_has(hub_inv, "walkie_talkie") and not _inv_has(hub_inv, "flashlight"))

		var peer_view: Dictionary = await _await_cmd(client_peer, "verify_peers", {}, 5.0)
		_check("client sees host proxy + local player", bool(peer_view.get("ok", false)) and bool(peer_view.get("has_host", false)), str(peer_view))

		var pos_info: Dictionary = await _await_cmd(client_peer, "player_pos", {}, 4.0)
		await get_tree().create_timer(0.3).timeout
		var proxy: Node = GameSession.player_nodes.get(client_peer, null)
		var proxy_pos := Vector3(999.0, 999.0, 999.0)
		if proxy != null and is_instance_valid(proxy) and proxy is Node3D:
			proxy_pos = (proxy as Node3D).global_position
		var client_pos_v: Variant = pos_info.get("pos", Vector3.ZERO)
		var client_pos: Vector3 = client_pos_v if client_pos_v is Vector3 else Vector3.ZERO
		_check("host proxy tracks client position", proxy != null and proxy_pos.distance_to(client_pos) < 2.0, "proxy=%s client=%s" % [str(proxy_pos), str(client_pos)])

		# VoiceService relay sanity (synthetic 16 kHz audio, headless-safe).
		# Walkies now start OFF: power them on so radio audio is audible (receive requires ON).
		var host_lp: Node = GameSession.local_player
		if host_lp != null and host_lp.has_method("set_walkie_power"):
			host_lp.call("set_walkie_power", true)
			await get_tree().create_timer(0.15).timeout
			_check("host walkie powered on", bool(host_lp.get("walkie_on")))
		var client_walkie: Dictionary = await _await_cmd(client_peer, "walkie_on", {}, 4.0)
		_check("client walkie powered on", bool(client_walkie.get("walkie_on", false)), str(client_walkie))
		VoiceService.reset_voip_stats()
		var radio_tx: Dictionary = await _await_cmd(client_peer, "voip_radio_tx", {}, 5.0)
		await get_tree().create_timer(0.25).timeout
		var hs: Dictionary = VoiceService.get_voip_stats()
		_check("client sent radio voice chunks over ENet", int(radio_tx.get("radio_chunks_sent", 0)) >= 5 and int(radio_tx.get("chunks_sent_rpc", 0)) >= 5, str(radio_tx))
		_check("host received and played client radio voice", int(hs.get("chunks_received", 0)) >= 5 and int(hs.get("chunks_played_radio", 0)) >= 5, "recv=%s played_radio=%s" % [str(hs.get("chunks_received", 0)), str(hs.get("chunks_played_radio", 0))])

		var client_reset: Dictionary = await _await_cmd(client_peer, "voip_reset", {}, 3.0)
		_check("client VOIP stats reset", bool(client_reset.get("ok", false)))
		VoiceService.reset_voip_stats()
		VoiceService.simulate_capture_16k(_tone(0.42, 520.0, 0.45), true)
		await get_tree().create_timer(0.35).timeout
		var cs: Dictionary = await _await_cmd(client_peer, "voip_stats", {}, 3.0)
		_check("client received and played host radio voice", int(cs.get("chunks_received", 0)) >= 5 and int(cs.get("chunks_played_radio", 0)) >= 5, "recv=%s played_radio=%s" % [str(cs.get("chunks_received", 0)), str(cs.get("chunks_played_radio", 0))])

		VoiceService.reset_voip_stats()
		var prox_tx: Dictionary = await _await_cmd(client_peer, "voip_prox_tx", {}, 5.0)
		await get_tree().create_timer(0.25).timeout
		var hs2: Dictionary = VoiceService.get_voip_stats()
		_check("client VAD passed proximity voice chunks", int(prox_tx.get("prox_chunks_sent", 0)) >= 5 and int(prox_tx.get("chunks_sent_rpc", 0)) >= 5, str(prox_tx))
		_check("host received and played client proximity voice", int(hs2.get("chunks_received", 0)) >= 5 and int(hs2.get("chunks_played_prox", 0)) >= 5, "recv=%s played_prox=%s" % [str(hs2.get("chunks_received", 0)), str(hs2.get("chunks_played_prox", 0))])

		# ------------------------------------------------------------------
		_section("2. Shared descent -> Facility floor 1")
		var desc_ok: bool = GameSession.host_start_descent(SEED_VALUE)
		_check("host_start_descent", desc_ok)
		var fac_ok: bool = await _host_wait_scene("facility", 1, 8.0)
		_check("host facility floor 1 ready", fac_ok)
		if not fac_ok:
			await _host_finish()
			return
		var ack_f1: Dictionary = await _wait_ack("scene:facility:1", 10.0, client_peer)
		if ack_f1.is_empty():
			_check("client loaded facility floor 1", false, "timeout waiting for scene:facility:1")
			await _host_finish()
			return
		_check("client loaded facility floor 1", int(ack_f1.get("floor", -1)) == 1 and int(ack_f1.get("seed", 0)) == SEED_VALUE)
		_check("client has 2 player nodes in facility", int(ack_f1.get("nodes", 0)) == 2)
		var fac: Node = GameSession.current_scene_root
		var plan: Dictionary = fac.call("get_plan")
		var plan_rooms: int = (plan.get("rooms", []) as Array).size()
		var plan_enemies: int = (plan.get("enemies", []) as Array).size()
		_check("client generated identical facility plan", int(ack_f1.get("rooms", -1)) == plan_rooms and int(ack_f1.get("enemies", -1)) == plan_enemies, "host %d/%d client %s/%s" % [plan_rooms, plan_enemies, str(ack_f1.get("rooms", "?")), str(ack_f1.get("enemies", "?"))])
		_freeze_enemies()
		var lp: Node = GameSession.local_player

		# ------------------------------------------------------------------
		_section("3. Co-op facility interactions over ENet")
		# Supply cache opened by the client with a host-granted keycard.
		GameSession.grant_item_to_peer(client_peer, "keycard", 1)
		var cache_res: Dictionary = await _await_cmd(client_peer, "cache_open", {}, 7.0)
		await get_tree().create_timer(0.2).timeout
		var opened_arr: Array = fac.get("caches_opened")
		_check("client opened Supply Cache with keycard", bool(cache_res.get("ok", false)) and opened_arr.has(0), "ack=%s host_opened=%s" % [str(cache_res), str(opened_arr)])
		_check("host sees keycard consumed on client", bool(cache_res.get("keycard_used", false)))

		var clear_res: Dictionary = await _await_cmd(client_peer, "clear_extra_slots", {}, 4.0)
		_check("client made room for power cell", bool(clear_res.get("ok", false)), str(clear_res))

		# Two-person console sync: host presses A, client presses B.
		var cpos_a: Vector3 = fac.call("get_console_pos", 0)
		await _teleport_local(Vector3(cpos_a.x + 0.6, 0.08, cpos_a.z + 0.6))
		fac.call("console_interact", 0, lp)
		await get_tree().create_timer(0.15).timeout
		var arm_state: Dictionary = fac.call("get_host_arm_state")
		_check("host pressed Console A (co-op window armed)", int(arm_state.get("pending_console", -1)) == 0 and float(arm_state.get("coop_wait_left", 0.0)) > 0.0, str(arm_state))
		var console_res: Dictionary = await _await_cmd(client_peer, "arm_console_b", {}, 5.0)
		var console_ok: bool = await _wait_until(func() -> bool: return bool(fac.get("console_online")), 5.0)
		_check("two different peers synced consoles online", console_ok and bool(console_res.get("ok", false)), "ack=%s online=%s" % [str(console_res), str(fac.get("console_online"))])

		# Both peers insert one Power Cell at the elevator.
		GameSession.grant_item_to_peer(client_peer, "power_cell", 1)
		var elev_pos: Vector3 = fac.call("get_elevator_position")
		var near_pos := Vector3(elev_pos.x + 1.6, 0.08, elev_pos.z + 0.6)
		await _teleport_local(near_pos)
		var host_inv: Variant = lp.get("inventory")
		if host_inv != null and host_inv.has_method("add_item"):
			host_inv.add_item("power_cell", 1)
		await get_tree().create_timer(0.25).timeout
		fac.call("elevator_interact", lp)
		await get_tree().create_timer(0.3).timeout
		_check("host inserted one Power Cell", int(fac.get("power_cells_inserted")) == 1, "inserted=%d" % int(fac.get("power_cells_inserted")))
		var cell_res: Dictionary = await _await_cmd(client_peer, "insert_cell", {}, 6.0)
		var unlocked_ok: bool = await _wait_until(func() -> bool: return bool(fac.get("elevator_unlocked")), 5.0)
		_check("client inserted second Power Cell -> elevator unlocked", unlocked_ok and bool(cell_res.get("ok", false)), "inserted=%d unlocked=%s ack=%s" % [int(fac.get("power_cells_inserted")), str(fac.get("elevator_unlocked")), str(cell_res)])

		# Host walks away: departure must be refused while the client is not covered.
		await _teleport_local(near_pos + Vector3(12.0, 0.0, 0.0))
		fac.call("elevator_interact", lp)
		await get_tree().create_timer(0.3).timeout
		_check("departure refused while host is far from elevator", GameSession.phase == "facility" and GameSession.floor_depth == 1)
		await _teleport_local(near_pos)

		# Client triggers elevator departure -> both peers transition to Airlock.
		var depart_res: Dictionary = await _await_cmd(client_peer, "depart", {}, 4.0)
		var air_ok: bool = await _host_wait_scene("airlock", 1, 8.0)
		_check("client-triggered departure reaches Airlock floor 1 on host", air_ok and bool(depart_res.get("ok", false)), "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if not air_ok:
			await _host_finish()
			return
		var ack_a1: Dictionary = await _wait_ack("scene:airlock:1", 8.0, client_peer)
		if ack_a1.is_empty():
			_check("client reached Airlock floor 1", false, "timeout")
			await _host_finish()
			return
		_check("client reached Airlock floor 1 with 2 player nodes", int(ack_a1.get("floor", -1)) == 1 and int(ack_a1.get("nodes", 0)) == 2)
		_check("host received +30 Core Data", NetworkManager.get_core_data() - host_core0 == 30, "delta=%d" % (NetworkManager.get_core_data() - host_core0))
		_check("client received +30 Core Data", int(ack_a1.get("core", 0)) - int(ack_hub.get("core", 0)) == 30, "client core %s -> %s" % [str(ack_hub.get("core", "?")), str(ack_a1.get("core", "?"))])
		_check("client revived alive at Airlock", bool(ack_a1.get("alive", false)))
		_check("client inventory persisted to Airlock", _inv_has(ack_a1.get("inv", []), "walkie_talkie") and not _inv_has(ack_a1.get("inv", []), "flashlight"))

		# Autosave includes both peers.
		await get_tree().create_timer(1.35).timeout
		_check("host autosaved slot 1 at Airlock", SaveManager.has_save(1))
		var save1: Dictionary = SaveManager.load_run(1)
		var saved_players: Dictionary = save1.get("players", {})
		_check("autosave contains both UUIDs", saved_players.size() == 2, "players=%d" % saved_players.size())
		_check("autosave seed/floor", int(save1.get("seed", 0)) == SEED_VALUE and int(save1.get("floor_depth", 0)) == 1)

		# Client-initiated vending purchase (cache loot may already have banked some research).
		var base_research_air: int = GameSession.research_total
		GameSession.add_run_currency("research", 100)
		await get_tree().create_timer(0.3).timeout
		var buy_res: Dictionary = await _await_cmd(client_peer, "buy_suit_plating", {"base_research": base_research_air}, 6.0)
		await get_tree().create_timer(0.25).timeout
		_check("client vending purchase applied on host", int(GameSession.run_upgrades.get("suit_plating", 0)) == 1 and GameSession.research_total == base_research_air + 50, "upgrades=%s research=%d base=%d" % [str(GameSession.run_upgrades), GameSession.research_total, base_research_air])
		_check("client observes purchase", bool(buy_res.get("ok", false)) and int(buy_res.get("research", -1)) == base_research_air + 50 and int(buy_res.get("upgrades", {}).get("suit_plating", 0)) == 1, str(buy_res))
		var c_old_hp: float = float(buy_res.get("old_max", 0.0))
		var c_new_hp: float = float(buy_res.get("new_max", 0.0))
		_check("client max health +30 after Suit Plating", is_equal_approx(c_new_hp, c_old_hp + 30.0), "%.1f -> %.1f" % [c_old_hp, c_new_hp])

		# Ready-check: client readies first (not all), host readies -> 3 s countdown -> floor 2.
		var ready_res: Dictionary = await _await_cmd(client_peer, "toggle_ready", {}, 5.0)
		await get_tree().create_timer(0.25).timeout
		var status1: Dictionary = GameSession.get_airlock_status()
		_check("client ready counted, doors remain sealed", bool(ready_res.get("ready", false)) and int(status1.get("ready_count", 0)) == 1 and int(status1.get("total", 0)) == 2 and float(status1.get("countdown", 0.0)) <= 0.0, str(status1))
		GameSession.request_ready_toggle()
		await get_tree().create_timer(0.3).timeout
		var status2: Dictionary = GameSession.get_airlock_status()
		_check("all ready starts 3 s countdown", int(status2.get("ready_count", 0)) == 2 and float(status2.get("countdown", 0.0)) > 0.0, str(status2))

		var f2_ok: bool = await _host_wait_scene("facility", 2, 9.0)
		_check("countdown descends both peers to Facility floor 2", f2_ok, "phase=%s floor=%d" % [GameSession.phase, GameSession.floor_depth])
		if not f2_ok:
			await _host_finish()
			return
		var ack_f2: Dictionary = await _wait_ack("scene:facility:2", 8.0, client_peer)
		if ack_f2.is_empty():
			_check("client reached Facility floor 2", false, "timeout")
			await _host_finish()
			return
		var host_seed_f2: int = GameSession.run_seed
		_check("client reached Facility floor 2", int(ack_f2.get("floor", -1)) == 2 and int(ack_f2.get("seed", 0)) == host_seed_f2 and host_seed_f2 != SEED_VALUE, "floor=%s seed=%s host_seed=%d" % [str(ack_f2.get("floor", "?")), str(ack_f2.get("seed", "?")), host_seed_f2])
		_check("client kept upgrades/economy on floor 2", int(ack_f2.get("upgrades", {}).get("suit_plating", 0)) == 1 and int(ack_f2.get("research", -1)) == base_research_air + 50 and int(ack_f2.get("nodes", 0)) == 2, "ack=%s expected research=%d" % [str(ack_f2), base_research_air + 50])
		_check("client max health persists on floor 2", is_equal_approx(float(ack_f2.get("max_hp", 0.0)), c_new_hp), "hp=%s expected=%.1f" % [str(ack_f2.get("max_hp", "?")), c_new_hp])
		_check("client inventory persists to floor 2", _inv_has(ack_f2.get("inv", []), "walkie_talkie") and not _inv_has(ack_f2.get("inv", []), "flashlight"))
		_freeze_enemies()
		var fac2: Node = GameSession.current_scene_root

		# ------------------------------------------------------------------
		_section("3b. Dead spectating + all-dead emergency squad reboot over ENet")
		# Client dies first while the host is alive: client must spectate the host.
		var die_res: Dictionary = await _await_cmd(client_peer, "die", {}, 5.0)
		var cl_spec: Dictionary = die_res.get("spectate", {}) as Dictionary
		_check("dead client starts spectating the living host (target peer 1, soldier name)", bool(die_res.get("ok", false)) and not bool(die_res.get("alive", true)) and bool(cl_spec.get("active", false)) and int(cl_spec.get("target_peer", 0)) == 1 and str(cl_spec.get("target_name", "")) == str(NetworkManager.get_player(1).get("name", "")), "ack=%s" % str(die_res))
		await get_tree().create_timer(0.25).timeout
		_check("host roster records the client as dead (no reboot yet: host still alive)", not bool(NetworkManager.get_player(client_peer).get("alive", true)) and not bool(GameSession.get_squad_respawn_state().get("pending", false)), str(GameSession.get_squad_respawn_state()))
		# Host dies too -> all units dead -> host starts the emergency reboot countdown.
		var host_lp2: Node = GameSession.local_player
		host_lp2.call("_die_local", "Probe hazard")
		var wipe_started: bool = await _wait_until(func() -> bool: return bool(GameSession.get_squad_respawn_state().get("pending", false)), 3.0)
		_check("all units dead starts the host emergency squad reboot countdown", wipe_started and not bool(host_lp2.get("alive")), str(GameSession.get_squad_respawn_state()))
		await get_tree().create_timer(0.15).timeout
		var cl_wipe: Dictionary = await _await_cmd(client_peer, "query_respawn", {}, 4.0)
		_check("client receives the synced squad reboot countdown", bool(cl_wipe.get("pending", false)) and int(cl_wipe.get("seconds", 0)) >= 1 and not bool(cl_wipe.get("can_spectate", true)), str(cl_wipe))
		# Speed the countdown for the probe.
		GameSession.squad_respawn_remaining = 0.25
		var host_back: bool = await _wait_until(func() -> bool: return bool(host_lp2.get("alive")) and int(GameSession.get_squad_respawn_state().get("count", 0)) >= 1, 4.0)
		var host_hp2: float = float(host_lp2.get("health"))
		var host_bat2: float = float(host_lp2.get("flashlight_battery"))
		var host_inv2: Variant = host_lp2.get("inventory")
		var spawn_host: Transform3D = GameSession.spawn_transforms[0] if GameSession.spawn_transforms.size() > 0 else Transform3D.IDENTITY
		var host_spawn_dist: float = Vector2(host_lp2.global_position.x - spawn_host.origin.x, host_lp2.global_position.z - spawn_host.origin.z).length()
		_check("squad reboot revives the host at spawn 0 with 50 HP / 50 battery / default walkie kit", host_back and absf(host_hp2 - 50.0) < 0.15 and absf(host_bat2 - 50.0) < 0.15 and host_inv2 != null and host_inv2.has_item("walkie_talkie") and host_spawn_dist < 1.6 and not bool(host_lp2.call("get_spectate_state").get("active", true)), "hp=%.1f bat=%.1f dist=%.2f pos=%s" % [host_hp2, host_bat2, host_spawn_dist, str(host_lp2.global_position)])
		# Client must revive on the same reboot RPC (spawn 1 on the 2-player ring).
		var cl_alive: Dictionary = {}
		var cl_back: bool = false
		var cl_wait_ms: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - cl_wait_ms < 4000:
			cl_alive = await _await_cmd(client_peer, "query_alive", {}, 3.0)
			if bool(cl_alive.get("alive", false)):
				cl_back = true
				break
			await get_tree().create_timer(0.15).timeout
		var spawn_client: Transform3D = GameSession.spawn_transforms[1] if GameSession.spawn_transforms.size() > 1 else Transform3D.IDENTITY
		var cl_pos: Vector3 = cl_alive.get("pos", Vector3.ZERO) as Vector3
		var cl_spawn_dist: float = Vector2(cl_pos.x - spawn_client.origin.x, cl_pos.z - spawn_client.origin.z).length()
		_check("squad reboot revives the client at spawn 1 with 50 HP / 50 battery / default kit and clears spectating", cl_back and absf(float(cl_alive.get("health", 0.0)) - 50.0) < 0.15 and absf(float(cl_alive.get("battery", 0.0)) - 50.0) < 0.15 and bool(cl_alive.get("inv_ok", false)) and cl_spawn_dist < 1.6 and not bool(cl_alive.get("spectating", true)), "ack=%s spawn=%s dist=%.2f" % [str(cl_alive), str(spawn_client.origin), cl_spawn_dist])
		_check("roster + proxy alive again after squad reboot", bool(NetworkManager.get_player(1).get("alive", false)) and bool(NetworkManager.get_player(client_peer).get("alive", false)), str(GameSession.get_squad_respawn_state()))

		# ------------------------------------------------------------------
		if late_enabled:
			_section("4. Client leave + late join with unlocked facility progress")
			var old_peer: int = client_peer
			# Make floor 2 fully unlocked while the first client is still present, so the late
			# joiner must receive non-trivial progress (console online, cells inserted, elevator unlocked).
			var lp2: Node = GameSession.local_player
			var c2a: Vector3 = fac2.call("get_console_pos", 0)
			await _teleport_local(Vector3(c2a.x + 0.6, 0.08, c2a.z + 0.6))
			fac2.call("console_interact", 0, lp2)
			await get_tree().create_timer(0.15).timeout
			var f2_console_res: Dictionary = await _await_cmd(old_peer, "arm_console_b", {}, 5.0)
			var f2_online: bool = await _wait_until(func() -> bool: return bool(fac2.get("console_online")), 5.0)
			_check("floor 2 co-op console online before late join", f2_online and bool(f2_console_res.get("ok", false)), "ack=%s" % str(f2_console_res))
			var req2: int = int(fac2.get("power_cells_required"))
			var elev2_pos: Vector3 = fac2.call("get_elevator_position")
			await _teleport_local(Vector3(elev2_pos.x + 1.6, 0.08, elev2_pos.z + 0.6))
			GameSession.grant_item_to_peer(old_peer, "power_cell", 1)
			var inv2: Variant = lp2.get("inventory")
			if inv2 != null and inv2.has_method("add_item"):
				inv2.add_item("power_cell", 1)
			await get_tree().create_timer(0.25).timeout
			fac2.call("elevator_interact", lp2)
			await get_tree().create_timer(0.25).timeout
			var f2_cell_res: Dictionary = await _await_cmd(old_peer, "insert_cell", {}, 6.0)
			await get_tree().create_timer(0.25).timeout
			while int(fac2.get("power_cells_inserted")) < req2:
				inv2.remove_from_slot(3)
				inv2.add_item("power_cell", 1)
				await get_tree().create_timer(0.25).timeout
				fac2.call("elevator_interact", lp2)
				await get_tree().create_timer(0.3).timeout
			_check("floor 2 elevator unlocked before late join", bool(fac2.get("elevator_unlocked")) and bool(f2_cell_res.get("ok", false)), "inserted=%d/%d ack=%s" % [int(fac2.get("power_cells_inserted")), req2, str(f2_cell_res)])
			var leave_res: Dictionary = await _await_cmd(old_peer, "leave", {}, 4.0)
			_check("first client acknowledged leave", bool(leave_res.get("ok", false)), str(leave_res))
			var left_ok: bool = await _wait_until(func() -> bool: return NetworkManager.get_players().size() == 1 and not GameSession.player_nodes.has(old_peer), 6.0)
			_check("host removed departed client and proxy", left_ok, "roster=%d nodes=%s" % [NetworkManager.get_players().size(), str(GameSession.player_nodes.keys())])
			_drop_peer_acks(old_peer)
			_acks.erase("scene:facility:2")
			var new_peer := 0
			var wait_start := Time.get_ticks_msec()
			while Time.get_ticks_msec() - wait_start < 28000:
				new_peer = _other_peer()
				if new_peer > 1 and NetworkManager.get_players().size() == 2:
					break
				await get_tree().process_frame
			var joined_ok: bool = new_peer > 1 and NetworkManager.get_players().size() == 2
			_check("late client connected to in-progress facility", joined_ok, "roster=%d" % NetworkManager.get_players().size())
			if joined_ok:
				var ack_late: Dictionary = await _wait_ack("scene:facility:2", 10.0, new_peer)
				_check("late client loaded Facility floor 2 from host sync", not ack_late.is_empty() and int(ack_late.get("floor", -1)) == 2 and int(ack_late.get("seed", 0)) == host_seed_f2, "peer=%d ack=%s" % [new_peer, str(ack_late)])
				_check("host spawned proxy for late client", GameSession.player_nodes.has(new_peer) and GameSession.player_nodes.size() == 2, "nodes=%s" % str(GameSession.player_nodes.keys()))
				await get_tree().create_timer(1.5).timeout
				var late_state: Dictionary = await _await_cmd(new_peer, "query_facility", {}, 5.0)
				_check("late client received unlocked facility progress", bool(late_state.get("ok", false)) and bool(late_state.get("unlocked", false)) and bool(late_state.get("online", false)) and int(late_state.get("inserted", 0)) == int(fac2.get("power_cells_required")), "host unlocked=%s inserted=%d/%d ack=%s" % [str(fac2.get("elevator_unlocked")), int(fac2.get("power_cells_inserted")), int(fac2.get("power_cells_required")), str(late_state)])
				_check("late client local player is alive with starting kit", bool(late_state.get("alive", false)) and bool(late_state.get("inv_ok", false)))
				var late_leave: Dictionary = await _await_cmd(new_peer, "leave", {}, 4.0)
				_check("late client acknowledged leave", bool(late_leave.get("ok", false)))
				await get_tree().create_timer(0.3).timeout

		await _host_finish()

	func _host_finish() -> void:
		print("\n=== MP HOST RESULT: %d passed, %d failed ===" % [passes, failures.size()])
		if failures.is_empty():
			print("MP HOST PASSED")
			get_tree().quit(0)
		else:
			for f in failures:
				print("  FAILED: %s" % f)
			print("MP HOST FAILED")
			get_tree().quit(1)

	# ==================================================================
	# CLIENT FLOW
	# ==================================================================

	func _run_client() -> void:
		print("=== Echo Descent MP probe (CLIENT -> %s:%d) ===" % [host_ip, port])
		await get_tree().create_timer(0.5).timeout
		var started: bool = NetworkManager.join_game(host_ip, port)
		if not started:
			print("  [FAIL] client: join_game could not start (%s)" % NetworkManager.get_last_error())
			print("MP CLIENT FAILED")
			get_tree().quit(1)
			return

	func _process(_delta: float) -> void:
		if role != "client":
			return
		var elapsed := Time.get_ticks_msec() - _started_ms
		if elapsed > 80000 and not _client_leaving:
			print("  [FAIL] client: overall probe timeout")
			print("MP CLIENT FAILED")
			get_tree().quit(1)
			return
		if _client_leaving:
			return
		# Active phase tracking for scene acks.
		if not NetworkManager.is_online() or NetworkManager.is_host():
			return
		if GameSession.phase == "menu":
			if _client_saw_playable:
				print("  [FAIL] client: connection ended before leave command")
				print("MP CLIENT FAILED")
				get_tree().quit(1)
			return
		if not _client_scene_ready():
			return
		_client_saw_playable = true
		var tag := "scene:%s:%d" % [GameSession.phase, GameSession.floor_depth]
		if tag == _last_scene_tag:
			return
		_last_scene_tag = tag
		var data := _collect_client_scene_data()
		rpc_id(1, "ack", tag, data)
		print("  [client] ready: %s" % tag)

	func _client_scene_ready() -> bool:
		if GameSession.current_scene_root == null or not is_instance_valid(GameSession.current_scene_root):
			return false
		if not GameSession.current_scene_root.is_inside_tree():
			return false
		var lp: Node = GameSession.local_player
		if lp == null or not is_instance_valid(lp) or not lp.is_inside_tree():
			return false
		return true

	func _collect_client_scene_data() -> Dictionary:
		var lp: Node = GameSession.local_player
		var inv: Variant = lp.get("inventory")
		var inv_arr: Array = []
		if inv != null and inv.has_method("to_array"):
			inv_arr = inv.to_array()
		var data: Dictionary = {
			"peer": NetworkManager.get_local_peer_id(),
			"floor": GameSession.floor_depth,
			"seed": GameSession.run_seed,
			"nodes": GameSession.player_nodes.size(),
			"alive": bool(lp.get("alive")),
			"core": NetworkManager.get_core_data(),
			"research": GameSession.research_total,
			"upgrades": GameSession.run_upgrades.duplicate(true),
			"max_hp": float(lp.call("get_max_health")),
			"inv": inv_arr,
		}
		var root: Node = GameSession.current_scene_root
		if GameSession.phase == "facility" and root != null and root.has_method("get_plan"):
			var plan: Dictionary = root.call("get_plan")
			data["rooms"] = (plan.get("rooms", []) as Array).size()
			data["enemies"] = (plan.get("enemies", []) as Array).size()
			data["inserted"] = int(root.get("power_cells_inserted"))
			data["unlocked"] = bool(root.get("elevator_unlocked"))
		return data

	func _client_note(label: String, condition: bool, detail: String = "") -> void:
		if condition:
			_client_checks += 1
			print("  [PASS] client: %s" % label)
		else:
			_client_failures += 1
			print("  [FAIL] client: %s %s" % [label, detail])

	func _exec_client_command(op: String, args: Dictionary) -> void:
		var result: Dictionary = {"ok": false}
		match op:
			"verify_peers":
				var local_ok: bool = GameSession.local_player != null and bool(GameSession.local_player.get("is_local_player"))
				result = {
					"ok": GameSession.player_nodes.size() == 2 and local_ok,
					"nodes": GameSession.player_nodes.size(),
					"peer": NetworkManager.get_local_peer_id(),
					"has_host": GameSession.player_nodes.has(1) and local_ok,
				}
			"player_pos":
				var lp: Node = GameSession.local_player
				result = {"ok": lp != null, "pos": (lp as Node3D).global_position if lp is Node3D else Vector3.ZERO}
			"voip_reset":
				VoiceService.reset_voip_stats()
				result = {"ok": true}
			"walkie_on":
				var lp_w: Node = GameSession.local_player
				if lp_w != null and lp_w.has_method("set_walkie_power"):
					lp_w.call("set_walkie_power", true)
					await get_tree().create_timer(0.15).timeout
					result = {"ok": true, "walkie_on": bool(lp_w.get("walkie_on")), "charge": float(lp_w.get("walkie_charge"))}
				else:
					result = {"ok": false, "walkie_on": false, "charge": 0.0}
			"voip_stats":
				result = VoiceService.get_voip_stats()
			"voip_radio_tx":
				VoiceService.reset_voip_stats()
				VoiceService.simulate_capture_16k(_tone(0.45, 440.0, 0.45), true)
				await get_tree().create_timer(0.3).timeout
				result = VoiceService.get_voip_stats()
				_client_note("radio burst simulated", int(result.get("radio_chunks_sent", 0)) >= 5, "sent=%s" % str(result.get("radio_chunks_sent", 0)))
			"voip_prox_tx":
				VoiceService.reset_voip_stats()
				VoiceService.simulate_capture_16k(_tone(0.55, 380.0, 0.45), false)
				await get_tree().create_timer(0.3).timeout
				result = VoiceService.get_voip_stats()
				_client_note("proximity burst simulated", int(result.get("prox_chunks_sent", 0)) >= 5, "sent=%s" % str(result.get("prox_chunks_sent", 0)))
			"cache_open":
				result = await _client_cache_open()
			"clear_extra_slots":
				result = await _client_clear_extra_slots()
			"arm_console_b":
				result = await _client_arm_console_b()
			"insert_cell":
				result = await _client_insert_cell()
			"depart":
				result = await _client_depart()
			"buy_suit_plating":
				result = await _client_buy_suit_plating(args)
			"toggle_ready":
				result = await _client_toggle_ready()
			"query_facility":
				result = _client_query_facility()
			"die":
				var lp_d: Node = GameSession.local_player
				if lp_d != null and lp_d.has_method("_die_local"):
					lp_d.call("_die_local", "Probe hazard")
					await get_tree().create_timer(0.2).timeout
					result = {"ok": true, "alive": bool(lp_d.get("alive")), "spectate": lp_d.call("get_spectate_state")}
				else:
					result = {"ok": false}
			"query_respawn":
				var rs: Dictionary = GameSession.get_squad_respawn_state()
				var lp_s: Node = GameSession.local_player
				var spec_s: Dictionary = lp_s.call("get_spectate_state") as Dictionary if lp_s != null and lp_s.has_method("get_spectate_state") else {}
				result = {"pending": bool(rs.get("pending", false)), "seconds": int(rs.get("seconds", 0)), "can_spectate": bool(spec_s.get("can_spectate", false)), "alive": bool(lp_s.get("alive")) if lp_s != null else false}
			"query_alive":
				var lp_a: Node = GameSession.local_player
				if lp_a != null:
					var inv_a: Variant = lp_a.get("inventory")
					var spec_a: Dictionary = lp_a.call("get_spectate_state") as Dictionary if lp_a.has_method("get_spectate_state") else {}
					result = {"ok": true, "alive": bool(lp_a.get("alive")), "health": float(lp_a.get("health")), "battery": float(lp_a.get("flashlight_battery")), "pos": (lp_a as Node3D).global_position, "inv_ok": inv_a != null and inv_a.has_item("walkie_talkie"), "spectating": bool(spec_a.get("active", false))}
				else:
					result = {"ok": false, "alive": false}
			"leave":
				result = {"ok": true}
			_:
				result = {"ok": false, "why": "unknown op"}
		rpc_id(1, "ack", op, result)
		if op == "leave":
			_client_leave()

	func _client_leave() -> void:
		if _client_leaving:
			return
		_client_leaving = true
		await get_tree().create_timer(0.15).timeout
		GameSession.client_return_to_menu()
		var start := Time.get_ticks_msec()
		while GameSession.phase != "menu" and Time.get_ticks_msec() - start < 5000:
			await get_tree().process_frame
		await get_tree().create_timer(0.35).timeout
		print("\n=== MP CLIENT RESULT: %d local checks passed, %d failed ===" % [_client_checks, _client_failures])
		if _client_failures == 0:
			print("MP CLIENT PASSED")
			get_tree().quit(0)
		else:
			print("MP CLIENT FAILED")
			get_tree().quit(1)

	func _client_wait_item(item_id: String, timeout_sec: float = 2.5) -> bool:
		var start := Time.get_ticks_msec()
		while Time.get_ticks_msec() - start < int(timeout_sec * 1000.0):
			var inv: Variant = GameSession.local_player.get("inventory")
			if inv != null and inv.has_item(item_id):
				return true
			await get_tree().process_frame
		return false

	func _client_cache_open() -> Dictionary:
		var fac: Node = GameSession.current_scene_root
		if fac == null or not fac.has_method("get_cache_pos"):
			return {"ok": false, "why": "not in facility"}
		var got_card: bool = await _client_wait_item("keycard", 3.0)
		if not got_card:
			return {"ok": false, "why": "no keycard"}
		var cpos: Vector3 = fac.call("get_cache_pos", 0)
		await _teleport_local(Vector3(cpos.x + 0.8, 0.08, cpos.z + 0.8))
		fac.call("cache_interact", 0, GameSession.local_player)
		await get_tree().create_timer(0.4).timeout
		var opened: Array = fac.get("caches_opened")
		var inv: Variant = GameSession.local_player.get("inventory")
		var used: bool = inv != null and not inv.has_item("keycard")
		_client_note("cache opened locally", opened.has(0))
		return {"ok": opened.has(0), "keycard_used": used, "local_peer": NetworkManager.get_local_peer_id()}

	func _client_clear_extra_slots() -> Dictionary:
		var inv: Variant = GameSession.local_player.get("inventory")
		if inv == null:
			return {"ok": false}
		inv.remove_from_slot(2)
		inv.remove_from_slot(3)
		await get_tree().create_timer(0.35).timeout
		return {"ok": inv.has_item("walkie_talkie") and not inv.has_item("flashlight"), "inv": inv.to_array()}

	func _client_arm_console_b() -> Dictionary:
		var fac: Node = GameSession.current_scene_root
		if fac == null or not fac.has_method("get_console_pos"):
			return {"ok": false}
		var cpos: Vector3 = fac.call("get_console_pos", 1)
		await _teleport_local(Vector3(cpos.x + 0.6, 0.08, cpos.z + 0.6))
		fac.call("console_interact", 1, GameSession.local_player)
		await get_tree().create_timer(0.3).timeout
		return {"ok": true}

	func _client_insert_cell() -> Dictionary:
		var fac: Node = GameSession.current_scene_root
		if fac == null or not fac.has_method("get_elevator_position"):
			return {"ok": false}
		var has_cell: bool = await _client_wait_item("power_cell", 2.5)
		if not has_cell:
			return {"ok": false, "why": "no power cell"}
		var elev_pos: Vector3 = fac.call("get_elevator_position")
		await _teleport_local(Vector3(elev_pos.x + 1.2, 0.08, elev_pos.z + 0.8))
		fac.call("elevator_interact", GameSession.local_player)
		await get_tree().create_timer(0.35).timeout
		var inv: Variant = GameSession.local_player.get("inventory")
		return {"ok": true, "has_cell": inv != null and inv.has_item("power_cell")}

	func _client_depart() -> Dictionary:
		var fac: Node = GameSession.current_scene_root
		if fac == null or not fac.has_method("elevator_interact"):
			return {"ok": false}
		fac.call("elevator_interact", GameSession.local_player)
		await get_tree().create_timer(0.15).timeout
		return {"ok": true}

	func _client_buy_suit_plating(args: Dictionary) -> Dictionary:
		var lp: Node = GameSession.local_player
		var old_max: float = float(lp.call("get_max_health")) if lp != null else 0.0
		var expected_research: int = int(args.get("base_research", 0)) + 50
		GameSession.request_purchase("suit_plating")
		var start := Time.get_ticks_msec()
		while int(GameSession.run_upgrades.get("suit_plating", 0)) < 1 and Time.get_ticks_msec() - start < 3000:
			await get_tree().process_frame
		await get_tree().create_timer(0.2).timeout
		var new_max: float = float(lp.call("get_max_health")) if lp != null else 0.0
		var ok: bool = int(GameSession.run_upgrades.get("suit_plating", 0)) == 1 and int(GameSession.research_total) == expected_research
		_client_note("Suit Plating applied on client", ok, "research=%d expected=%d upgrades=%s" % [GameSession.research_total, expected_research, str(GameSession.run_upgrades)])
		return {"ok": ok, "old_max": old_max, "new_max": new_max, "research": GameSession.research_total, "upgrades": GameSession.run_upgrades.duplicate(true)}

	func _client_toggle_ready() -> Dictionary:
		GameSession.request_ready_toggle()
		var start := Time.get_ticks_msec()
		while not GameSession.is_local_ready() and Time.get_ticks_msec() - start < 2000:
			await get_tree().process_frame
		await get_tree().create_timer(0.15).timeout
		var ready_now: bool = GameSession.is_local_ready()
		_client_note("local Ready toggle acknowledged by host", ready_now)
		return {"ok": true, "ready": ready_now, "status": GameSession.get_airlock_status()}

	func _client_query_facility() -> Dictionary:
		var fac: Node = GameSession.current_scene_root
		if fac == null or not fac.has_method("get_plan"):
			return {"ok": false}
		var lp: Node = GameSession.local_player
		var inv: Variant = lp.get("inventory") if lp != null else null
		var inv_ok: bool = inv != null and inv.has_item("walkie_talkie") and not inv.has_item("flashlight")
		return {
			"ok": true,
			"inserted": int(fac.get("power_cells_inserted")),
			"required": int(fac.get("power_cells_required")),
			"online": bool(fac.get("console_online")),
			"unlocked": bool(fac.get("elevator_unlocked")),
			"floor": GameSession.floor_depth,
			"seed": GameSession.run_seed,
			"nodes": GameSession.player_nodes.size(),
			"peer": NetworkManager.get_local_peer_id(),
			"alive": bool(lp.get("alive")) if lp != null else false,
			"inv_ok": inv_ok,
		}
