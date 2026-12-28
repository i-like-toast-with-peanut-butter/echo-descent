extends Node
## Standalone AI logging tests for the host AI pipeline:
##   godot --headless --path . res://tests/test_ai_log.tscn
## Covers ring buffer/page order, file append/clear, secret + URL redaction, config summary
## logging, Cloudflare TTS provider plumbing, voice-only Mimic source guard, HostSettingsUI
## live AI CALL LOG panel and a small pipeline smoke. Backs up and restores the user's real
## host_settings.cfg and ai_director_log.txt so no user secrets/state are changed permanently.

const CFG_PATH := "user://host_settings.cfg"
const LOG_PATH := "user://ai_director_log.txt"

var _passes: int = 0
var _failures: Array[String] = []
var _signal_lines: Array[String] = []


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		var msg: String = label if detail == "" else "%s — %s" % [label, detail]
		_failures.append(msg)
		print("  [FAIL] %s" % msg)


func _frames(count: int = 1) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _on_log_appended(line: String) -> void:
	_signal_lines.append(line)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== AI LOG TESTS ===")
	var ai: Node = get_node_or_null("/root/AIDirector")
	if ai == null:
		_check("AIDirector autoload exists", false)
		_finish()
		return
	# ---- backups (never printed) ----
	var cfg_had: bool = FileAccess.file_exists(CFG_PATH)
	var cfg_backup: String = FileAccess.get_file_as_string(CFG_PATH) if cfg_had else ""
	var log_had: bool = FileAccess.file_exists(LOG_PATH)
	var log_backup: String = FileAccess.get_file_as_string(LOG_PATH) if log_had else ""

	# ---- startup session log ----
	var startup_recent: Array = ai.call("get_recent_log", 240) as Array
	var startup_session_ok: bool = false
	for l_v in startup_recent:
		var ls: String = str(l_v)
		if ls.contains("[SESSION]") and ls.contains("director_enabled=") and ls.contains("llm_configured=") and ls.contains("whisper_configured=") and ls.contains("tts_provider="):
			startup_session_ok = true
			break
	_check("AIDirector._ready() logs a SESSION config summary without secrets", startup_session_ok)
	_check("log file exists after _ready()", FileAccess.file_exists(LOG_PATH))
	_check("get_ai_log_path() is absolute", str(ai.call("get_ai_log_path")).length() > 4 and (str(ai.call("get_ai_log_path")).contains(":") or str(ai.call("get_ai_log_path")).begins_with("/")))

	# ---- ring buffer / file / signal / format ----
	ai.call("clear_ai_log")
	_check("clear_ai_log empties ring", (ai.call("get_recent_log", 40) as Array).is_empty())
	_check("clear_ai_log truncates the log file", _file_length(LOG_PATH) == 0)
	_signal_lines.clear()
	var conn_ok: bool = ai.connect("ai_log_appended", Callable(self, "_on_log_appended")) == OK
	_check("ai_log_appended signal can be connected", conn_ok)
	ai.call("log_ai_event", "test_basic", "hello world", {"b": true, "n": 5, "text": "two words"})
	var recent1: Array = ai.call("get_recent_log", 40) as Array
	_check("log_ai_event appends to ring", recent1.size() == 1)
	if recent1.size() == 1:
		var line: String = str(recent1[0])
		_check("log line has [YYYY-MM-DD HH:MM:SS] [KIND] message k=v format", line.begins_with("[20") and line.contains("] [TEST_BASIC] hello world b=true n=5 text=\"two words\""), line)
		_check("log line contains no newline", not line.contains("\n") and not line.contains("\r"))
	_check("ai_log_appended emitted with the line", _signal_lines.size() == 1 and str(_signal_lines[0]).contains("[TEST_BASIC]"))
	var file_txt: String = FileAccess.get_file_as_string(LOG_PATH)
	_check("log file is created and appended", file_txt.contains("[TEST_BASIC] hello world"))
	_check("get_recent_log(limit) returns newest last", (ai.call("get_recent_log", 1) as Array).size() == 1 and str((ai.call("get_recent_log", 1) as Array)[0]).contains("hello world"))

	# ---- ring cap + order ----
	ai.call("clear_ai_log")
	for i in range(250):
		ai.call("log_ai_event", "ring", "line %d" % i, {"i": i})
	var ring: Array = ai.call("get_recent_log", 240) as Array
	_check("ring buffer is capped at 240", ring.size() == 240, "size=%d" % ring.size())
	if ring.size() == 240:
		_check("ring drops oldest first (i=10 first)", str(ring[0]).contains("line 10 ") and str(ring[0]).contains("i=10"), str(ring[0]))
		_check("ring keeps newest last (i=249 last)", str(ring[239]).contains("line 249 ") and str(ring[239]).contains("i=249"), str(ring[239]))
	var last5: Array = ai.call("get_recent_log", 5) as Array
	_check("get_recent_log(5) returns newest 5 in order", last5.size() == 5 and str(last5[0]).contains("i=245") and str(last5[4]).contains("i=249"))
	_check("get_recent_log(0) returns empty", (ai.call("get_recent_log", 0) as Array).is_empty())
	var ring_in_file: int = _count_containing(LOG_PATH, "[RING] line ")
	_check("every logged line was appended to the file", ring_in_file == 250, "ring_lines_in_file=%d" % ring_in_file)
	var diag1: Dictionary = ai.call("get_ai_diagnostics") as Dictionary
	_check("get_ai_diagnostics reports ring/counts/last", int(diag1.get("ring_size", -1)) == 240 and int(diag1.get("total_events", -1)) == 250 and str(diag1.get("last_kind", "")) == "RING" and str(diag1.get("last_line", "")).contains("i=249"))
	_check("get_ai_diagnostics includes sanitized config", (diag1.get("config", {}) as Dictionary).has("director_enabled") and not (diag1.get("config", {}) as Dictionary).has("llm_api_key"))

	# ---- single-line + length cap ----
	ai.call("clear_ai_log")
	ai.call("log_ai_event", "long_line", "first\nsecond\r\nthird " + "x".repeat(600))
	var long_recent: Array = ai.call("get_recent_log", 1) as Array
	if long_recent.size() == 1:
		var l2: String = str(long_recent[0])
		_check("newlines are stripped from log lines", not l2.contains("\n") and not l2.contains("\r") and l2.contains("first second third"))
		_check("log lines are capped at ~320 chars", l2.length() <= 320, "len=%d" % l2.length())

	# ---- fake settings with sentinel secrets ----
	ai.call("clear_ai_log")
	var sent_llm: String = "sk-SECRET-XYZ-111"
	var sent_cf: String = "cf-SECRET-XYZ-222"
	var sent_tts: String = "tts-SECRET-XYZ-333"
	var sent_acct: String = "acct-SECRET-ACCT-999"
	var sent_query: String = "SENT_QUERY_444"
	var fake_patch: Dictionary = {
		"cloudflare_account_id": sent_acct,
		"cloudflare_api_token": sent_cf,
		"llm_endpoint_url": "https://user:pw@llm.example.invalid/v1/chat?key=%s" % sent_query,
		"llm_api_key": sent_llm,
		"llm_model": "test-model",
		"director_enabled": true, "llm_enabled": true, "whisper_enabled": true,
		"tts_provider": "local_http",
		"tts_url": "http://u:p@127.0.0.1:8123?token=%s" % sent_query,
		"tts_api_key": sent_tts,
		"tts_model": "f5-tts", "tts_timeout_sec": 12.0, "director_interval_sec": 11.0,
	}
	var saved_ok: bool = bool(ai.call("save_settings", fake_patch))
	_check("save_settings accepted fake sentinel configuration", saved_ok)
	var after_save: Array = ai.call("get_recent_log", 10) as Array
	var settings_line: String = ""
	for l_v in after_save:
		if str(l_v).contains("[SETTINGS]"):
			settings_line = str(l_v)
	_check("save_settings logs a SETTINGS summary line", settings_line.contains("[SETTINGS]") and settings_line.contains("saved") and settings_line.contains("llm_configured=true") and settings_line.contains("whisper_configured=true") and settings_line.contains("tts_provider=local_http") and settings_line.contains("tts_model=f5-tts"), settings_line)
	_check("SETTINGS summary has no sentinel secrets or query/userinfo", not _has_any(settings_line, [sent_llm, sent_cf, sent_tts, sent_query, "user:pw", "u:p@", "?key=", "?token="]), settings_line)
	_check("SETTINGS summary sanitizes endpoints to scheme://host/path", settings_line.contains("llm_endpoint=https://llm.example.invalid/v1/chat") and settings_line.contains("tts_url=http://127.0.0.1:8123"), settings_line)

	ai.call("log_ai_event", "secret_test", "msg %s Bearer top.secret-999 https://alice:hunter2@api.example.invalid:8443/v1/chat?key=%s&x=1#frag" % [sent_llm, sent_query], {
		"token": sent_tts, "note": "Authorization: Bearer " + sent_cf,
		"url": "https://bob:pw@host.example.invalid/path?secret=1",
		"plain_query": "/local/path?key=REL_SECRET_555&ok=1",
	})
	var secret_line: String = str((ai.call("get_recent_log", 1) as Array)[0])
	_check("secret values are replaced with ***", secret_line.contains("msg ***") and secret_line.contains("token=***") and secret_line.contains("***"), secret_line)
	_check("secret values/Bearer/query/userinfo absent from line", not _has_any(secret_line, [sent_llm, sent_cf, sent_tts, sent_query, "top.secret-999", "hunter2", "alice:", "bob:", "pw@", "REL_SECRET_555", "#frag", "secret=1", "key=REL"]), secret_line)
	_check("URLs in logs keep only scheme://host[:port]/path", secret_line.contains("https://api.example.invalid:8443/v1/chat") and secret_line.contains("url=https://host.example.invalid/path") and secret_line.contains("/local/path?key=***&ok=1"), secret_line)
	var file_txt2: String = FileAccess.get_file_as_string(LOG_PATH)
	_check("log file contains none of the sentinel secrets", not _has_any(file_txt2, [sent_llm, sent_cf, sent_tts, sent_acct, sent_query, "top.secret-999", "hunter2", "ALICE", "REL_SECRET_555"]))
	_check("log file contains the redacted line", file_txt2.contains("msg ***") and file_txt2.contains("https://api.example.invalid:8443/v1/chat"))

	# ---- URL sanitizer direct cases ----
	var url_a: String = str(ai.call("_sanitize_log_url", "https://user:pass@tts.example:9443/v1/speak?key=abc&token=def#frag"))
	_check("_sanitize_log_url drops userinfo/query/fragment", url_a == "https://tts.example:9443/v1/speak", url_a)
	var url_b: String = str(ai.call("_sanitize_log_url", "http://127.0.0.1:8000"))
	_check("_sanitize_log_url keeps host:port", url_b == "http://127.0.0.1:8000", url_b)
	var url_c: String = str(ai.call("_sanitize_log_url", "not a url " + sent_llm))
	_check("_sanitize_log_url redacts secrets in non-URL text", not url_c.contains(sent_llm) and url_c.contains("***"), url_c)

	# ---- TTS/Whisper diagnostic endpoints (no account id / secrets) ----
	ai.call("log_ai_event", "endpoint_test", "endpoint helpers")
	var ep_cf: String = str(ai.call("_tts_log_endpoint", "cloudflare", {"tts_model": "", "cloudflare_account_id": sent_acct}))
	_check("cloudflare TTS endpoint log uses placeholder account + aura-2 default", ep_cf == "https://api.cloudflare.com/client/v4/accounts/<acct>/ai/run/@cf/deepgram/aura-2-en" and not ep_cf.contains(sent_acct) and not ep_cf.contains(sent_cf), ep_cf)
	var ep_local: String = str(ai.call("_tts_log_endpoint", "local_http", {"tts_url": "http://127.0.0.1:9000"}))
	_check("local TTS endpoint log appends /synthesize", ep_local == "http://127.0.0.1:9000/synthesize", ep_local)
	var ep_openai: String = str(ai.call("_tts_log_endpoint", "openai", {"tts_url": "https://api.openai.example/v1/"}))
	_check("openai TTS endpoint log appends /audio/speech", ep_openai == "https://api.openai.example/v1/audio/speech", ep_openai)
	var ep_whisper: String = str(ai.call("_whisper_log_endpoint", {"cloudflare_test_url": "http://127.0.0.1:9999", "cloudflare_account_id": sent_acct}))
	_check("whisper endpoint log uses placeholder account", ep_whisper == "http://127.0.0.1:9999/client/v4/accounts/<acct>/ai/run/@cf/openai/whisper-large-v3-turbo" and not ep_whisper.contains(sent_acct), ep_whisper)

	# ---- settings sanitize: cloudflare provider + model default ----
	var san_cf: Dictionary = ai.call("sanitize_settings", {"tts_provider": "CLOUDFLARE", "tts_model": "", "tts_url": ""}) as Dictionary
	_check("sanitize_settings accepts tts_provider=cloudflare (case-insensitive)", str(san_cf.get("tts_provider", "")) == "cloudflare", str(san_cf.get("tts_provider", "")))
	_check("cloudflare provider defaults tts_model to @cf/deepgram/aura-2-en", str(san_cf.get("tts_model", "")) == "@cf/deepgram/aura-2-en", str(san_cf.get("tts_model", "")))
	var san_bad: Dictionary = ai.call("sanitize_settings", {"tts_provider": "bogus_provider", "tts_model": ""}) as Dictionary
	_check("invalid provider still falls back to local_http + f5-tts", str(san_bad.get("tts_provider", "")) == "local_http" and str(san_bad.get("tts_model", "")) == "f5-tts")

	# ---- reset_settings logs SETTINGS summary ----
	ai.call("reset_settings")
	var reset_line: String = str((ai.call("get_recent_log", 1) as Array)[0])
	_check("reset_settings logs a SETTINGS summary line", reset_line.contains("[SETTINGS]") and reset_line.contains("reset") and reset_line.contains("tts_provider=local_http"), reset_line)
	var file_after_reset: String = FileAccess.get_file_as_string(LOG_PATH)
	_check("no sentinel secret remains in the log file after reset", not _has_any(file_after_reset, [sent_llm, sent_cf, sent_tts, sent_acct, sent_query]))

	# ---- clear empties ring + file + diagnostics ----
	ai.call("clear_ai_log")
	_check("clear_ai_log empties ring (again)", (ai.call("get_recent_log", 10) as Array).is_empty())
	_check("clear_ai_log truncates file (again)", _file_length(LOG_PATH) == 0)
	var diag_empty: Dictionary = ai.call("get_ai_diagnostics") as Dictionary
	_check("diagnostics reset after clear", int(diag_empty.get("total_events", -1)) == 0 and str(diag_empty.get("last_line", "<x>")) == "")

	# ---- Mimic source is voice-only (no director subtitles) ----
	var mimic_script: Script = load("res://scripts/enemies/mimic_enemy.gd") as Script
	_check("mimic_enemy.gd loads", mimic_script != null)
	if mimic_script != null:
		var src: String = mimic_script.source_code
		_check("mimic_enemy.gd no longer calls _host_show_subtitle", not src.contains("_host_show_subtitle"))
		_check("mimic_enemy.gd no longer calls net_show_subtitle/subtitle_shown", not src.contains("net_show_subtitle") and not src.contains("subtitle_shown"))
		var mimic_v: Variant = mimic_script.new()
		if mimic_v is Node:
			var mimic_node: Node = mimic_v as Node
			mimic_node.name = "TestMimicVoiceOnly"
			mimic_node.call("receive_director_action", {})
			var mimic_recent: Array = ai.call("get_recent_log", 5) as Array
			var mimic_line: String = ""
			for l_v in mimic_recent:
				if str(l_v).contains("[MIMIC]") and str(l_v).contains("TestMimicVoiceOnly"):
					mimic_line = str(l_v)
			_check("Mimic logs rejected director actions through AIDirector", mimic_line.contains("director action rejected") and mimic_line.contains("reason=empty_action"), mimic_line)
			mimic_node.free()
		else:
			_check("MimicEnemy instantiable for logging smoke", false)

	# ---- pipeline smoke without host mode (logs skip/deliver_fail) ----
	ai.call("clear_ai_log")
	ai.call("request_director_action", "timer", {})
	var req_line: String = str((ai.call("get_recent_log", 1) as Array)[0])
	_check("request_director_action logs skip when not host", req_line.contains("[SKIP]") and req_line.contains("reason=not_host") and req_line.contains("trigger=timer"), req_line)
	await ai.call("_run_director_action", "timer", {})
	var pipe_dump: String = ""
	for l_v in (ai.call("get_recent_log", 20) as Array):
		pipe_dump += str(l_v) + "\n"
	_check("_decide_director_action logs decide + no-state skip", pipe_dump.contains("[DECIDE]") and pipe_dump.contains("llm_enabled=true") and pipe_dump.contains("reason=no_active_mimics"), pipe_dump)
	_check("_run_director_action logs deliver_fail when not host/no action", pipe_dump.contains("[DELIVER_FAIL]"))

	# ---- HostSettingsUI: nodes, dropdown, live log, refresh/clear, cloudflare badges ----
	ai.call("reset_settings")
	ai.call("clear_ai_log")
	var hs_script: Script = load("res://scripts/ui/host_settings_ui.gd") as Script
	_check("host_settings_ui.gd loads", hs_script != null)
	if hs_script != null:
		var hs_v: Variant = hs_script.new()
		if hs_v is Control:
			var hs: Control = hs_v as Control
			hs.name = "TestHostSettingsAiLog"
			add_child(hs)
			await _frames(2)
			hs.call("open_panel")
			await _frames(2)
			var log_panel: PanelContainer = hs.find_child("AiLogPanel", true, false) as PanelContainer
			var log_text: Label = hs.find_child("AiLogText", true, false) as Label
			var refresh_btn: Button = hs.find_child("AiLogRefreshButton", true, false) as Button
			var clear_btn: Button = hs.find_child("AiLogClearButton", true, false) as Button
			var path_lbl: Label = hs.find_child("AiLogPathLabel", true, false) as Label
			_check("HostSettingsUI has AiLogPanel/AiLogText/AiLogRefreshButton/AiLogClearButton/AiLogPathLabel", log_panel != null and log_text != null and refresh_btn != null and clear_btn != null and path_lbl != null)
			if log_panel != null and log_text != null and refresh_btn != null and clear_btn != null and path_lbl != null:
				_check("AiLogPathLabel shows AIDirector.get_ai_log_path()", path_lbl.text == str(ai.call("get_ai_log_path")), path_lbl.text)
				_check("AiLogText shows config summary + empty marker", log_text.text.contains("CONFIG  host=") and log_text.text.contains("(no AI log entries yet)"), log_text.text.substr(0, 120))
				_check("AiLogText is read-only monospace Label", log_text.autowrap_mode == TextServer.AUTOWRAP_OFF)
				ai.call("log_ai_event", "ui_test", "ui marker one", {"x": 1})
				ai.call("log_ai_event", "ui_test", "ui marker two", {"x": 2})
				refresh_btn.pressed.emit()
				await _frames(1)
				_check("REFRESH button reloads recent log lines into AiLogText", log_text.text.contains("ui marker one") and log_text.text.contains("ui marker two"))
				# Auto-refresh while open (poll every 0.5 s).
				ai.call("log_ai_event", "ui_test", "auto refresh marker", {"x": 3})
				await get_tree().create_timer(0.75).timeout
				_check("AiLogText auto-refreshes while panel is visible", log_text.text.contains("auto refresh marker"), log_text.text.substr(0, 160))
				clear_btn.pressed.emit()
				await _frames(1)
				_check("CLEAR LOG button clears ring/file and updates AiLogText", (ai.call("get_recent_log", 10) as Array).is_empty() and _file_length(LOG_PATH) == 0 and log_text.text.contains("(no AI log entries yet)") and not log_text.text.contains("ui marker one"))
				# TTS provider dropdown includes Cloudflare Workers AI (Aura-2 TTS).
				var tts_opt: OptionButton = hs.find_child("TtsProviderOption", true, false) as OptionButton
				var provider_consts: Dictionary = (hs_script as Script).get_script_constant_map()
				var provs: Array = provider_consts.get("TTS_PROVIDERS", []) as Array
				_check("TTS_PROVIDERS includes cloudflare alongside local_http/openai", provs.has("local_http") and provs.has("openai") and provs.has("cloudflare"), str(provs))
				var cf_idx: int = -1
				var cf_label_ok: bool = false
				if tts_opt != null:
					for i in range(tts_opt.item_count):
						var it: String = tts_opt.get_item_text(i)
						if it.to_lower().contains("cloudflare") and it.contains("Cloudflare Workers AI (Aura-2 TTS)"):
							cf_label_ok = true
						if it.to_lower().begins_with("cloudflare"):
							cf_idx = i
				_check("TTS provider dropdown has a Cloudflare Workers AI (Aura-2 TTS) option", tts_opt != null and tts_opt.item_count == 3 and cf_idx >= 0 and cf_label_ok)
				if tts_opt != null and cf_idx >= 0:
					tts_opt.select(cf_idx)
					var patch_cf: Dictionary = hs.call("collect_patch") as Dictionary
					_check("selecting Cloudflare option collects tts_provider=cloudflare", str(patch_cf.get("tts_provider", "")) == "cloudflare", str(patch_cf.get("tts_provider", "")))
					# Saving cloudflare with an empty model fills the Cloudflare default and updates badge/summary.
					var model_edit: LineEdit = hs.find_child("TtsModelEdit", true, false) as LineEdit
					var acc_edit: LineEdit = hs.find_child("CloudflareAccountEdit", true, false) as LineEdit
					var token_edit: LineEdit = hs.find_child("CloudflareTokenEdit", true, false) as LineEdit
					var save_btn: Button = hs.find_child("SaveButton", true, false) as Button
					if model_edit != null and acc_edit != null and token_edit != null and save_btn != null:
						acc_edit.text = ""
						token_edit.text = ""
						model_edit.text = ""
						save_btn.pressed.emit()
						await _frames(2)
						var s_cf: Dictionary = ai.call("get_settings") as Dictionary
						_check("saving cloudflare provider defaults tts_model to @cf/deepgram/aura-2-en", str(s_cf.get("tts_provider", "")) == "cloudflare" and str(s_cf.get("tts_model", "")) == "@cf/deepgram/aura-2-en", "%s / %s" % [str(s_cf.get("tts_provider", "")), str(s_cf.get("tts_model", ""))])
						var tts_lbl: Label = hs.find_child("TtsStatusLabel", true, false) as Label
						_check("cloudflare without credentials shows KEY NEEDED badge + summary", tts_lbl != null and tts_lbl.text == "TTS CLOUDFLARE · KEY NEEDED" and str(hs.call("get_mode_summary")).contains("TTS: CLOUDFLARE (KEY NEEDED)"), tts_lbl.text if tts_lbl != null else "<missing>")
						# Configured cloudflare (sentinel token must never leak into labels/log viewer).
						var cf_sentinel: String = "cf-UI-SENTINEL-777"
						ai.call("save_settings", {"tts_provider": "cloudflare", "cloudflare_account_id": "acct-ui-demo", "cloudflare_api_token": cf_sentinel, "tts_model": "@cf/deepgram/aura-2-en"})
						await _frames(2)
						hs.call("open_panel")
						await _frames(2)
						if refresh_btn != null and log_text != null:
							refresh_btn.pressed.emit()
						await _frames(1)
						var labels_all: String = _collect_label_texts(hs)
						_check("cloudflare with credentials shows CONFIGURED badge + summary", tts_lbl != null and tts_lbl.text == "TTS CLOUDFLARE CONFIGURED" and str(hs.call("get_mode_summary")).contains("TTS: CLOUDFLARE") and not str(hs.call("get_mode_summary")).contains("KEY NEEDED"), tts_lbl.text if tts_lbl != null else "<missing>")
						_check("cloudflare badge tooltip mentions Aura-2/@cf/deepgram/aura-2-en and voice-only", tts_lbl != null and (hs.find_child("TtsStatusBadge", true, false) as PanelContainer) != null and (hs.find_child("TtsStatusBadge", true, false) as PanelContainer).tooltip_text.contains("@cf/deepgram/aura-2-en") and (hs.find_child("TtsStatusBadge", true, false) as PanelContainer).tooltip_text.to_lower().contains("voice-only"))
						_check("AI log viewer + labels never contain the sentinel token", not labels_all.contains(cf_sentinel) and log_text != null and not log_text.text.contains(cf_sentinel))
						# Copy no longer promises Mimic subtitles.
						var labels_low: String = labels_all.to_lower()
						_check("help/status copy says Mimic dialogue is voice-only", labels_low.contains("voice-only") and labels_low.contains("no subtitle"))
						_check("old subtitle promises are gone from visible copy", not labels_all.contains("every line still appears as a subtitle") and not labels_all.contains("subtitles still cover every line") and not labels_all.contains("subtitles still mirror every line") and not labels_all.contains("Subtitle-only"))
			hs.call("close_panel")
			await _frames(1)
			remove_child(hs)
			hs.free()
			await _frames(1)
		else:
			_check("HostSettingsUI instantiable", false)

	# ---- restore user state ----
	if ai.is_connected("ai_log_appended", Callable(self, "_on_log_appended")):
		ai.disconnect("ai_log_appended", Callable(self, "_on_log_appended"))
	ai.call("clear_ai_log")
	if log_had:
		var lf: FileAccess = FileAccess.open(LOG_PATH, FileAccess.WRITE)
		if lf != null:
			lf.store_string(log_backup)
			lf.close()
	else:
		var abs_log: String = ProjectSettings.globalize_path(LOG_PATH)
		if FileAccess.file_exists(LOG_PATH):
			DirAccess.remove_absolute(abs_log)
	if cfg_had:
		var cf: FileAccess = FileAccess.open(CFG_PATH, FileAccess.WRITE)
		if cf != null:
			cf.store_string(cfg_backup)
			cf.close()
	else:
		if FileAccess.file_exists(CFG_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG_PATH))
	ai.call("load_settings")
	var log_restored: bool = false
	if log_had:
		log_restored = FileAccess.get_file_as_string(LOG_PATH) == log_backup
	else:
		log_restored = not FileAccess.file_exists(LOG_PATH)
	_check("test restored the user's original ai_director_log.txt state", log_restored)
	var cfg_restored: bool = false
	if cfg_had:
		cfg_restored = FileAccess.get_file_as_string(CFG_PATH) == cfg_backup
	else:
		cfg_restored = not FileAccess.file_exists(CFG_PATH)
	_check("test restored the user's original host_settings.cfg byte-for-byte", cfg_restored)
	_finish()


func _finish() -> void:
	print("\n=== AI LOG RESULT: %d passed, %d failed ===" % [_passes, _failures.size()])
	if _failures.is_empty():
		print("AI LOG TESTS PASSED")
		get_tree().quit(0)
	else:
		for f in _failures:
			print("  FAILED: %s" % f)
		print("AI LOG TESTS FAILED")
		get_tree().quit(1)


func _file_length(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n: int = f.get_length()
	f.close()
	return n


func _count_containing(path: String, needle: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var txt: String = FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return 0
	var n: int = 0
	for part in txt.split("\n", false):
		if part.contains(needle):
			n += 1
	return n


func _has_any(haystack: String, needles: Array) -> bool:
	for n_v in needles:
		var n: String = str(n_v)
		if not n.is_empty() and haystack.contains(n):
			return true
	return false


func _collect_label_texts(node: Node) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if node == null or not is_instance_valid(node):
		return ""
	for l_v in node.find_children("*", "Label", true, false):
		parts.append((l_v as Label).text)
	for b_v in node.find_children("*", "Button", true, false):
		parts.append((b_v as Button).tooltip_text)
	for p_v in node.find_children("*", "PanelContainer", true, false):
		parts.append((p_v as PanelContainer).tooltip_text)
	return " | ".join(parts)
