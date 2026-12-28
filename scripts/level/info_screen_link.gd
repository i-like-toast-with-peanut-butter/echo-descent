extends RefCounted
## Live binding for an in-world resource board (HubResourceBoard / AirlockResourceScreen).
## Connects GameSession.economy_changed + NetworkManager.profile_updated (or any sources exposing
## those signals / research_total / scrap_total / get_core_data), refreshes the CRT labels, and
## supplies the scene poll fallback (`refresh()` every 0.35 s). `unbind()` must be called from the
## owning scene's `_exit_tree` so no autoload signal keeps this link alive.

const INFO_SCREENS := preload("res://scripts/level/info_screens.gd")

var board: Node3D = null
var economy_source: Object = null
var profile_source: Object = null
var last_values: Dictionary = {"research": 0, "scrap": 0, "core": 0}
var _econ_cb: Callable = Callable()
var _profile_cb: Callable = Callable()
var _connected_econ: bool = false
var _connected_profile: bool = false


func bind(p_board: Node3D, p_economy_source: Object, p_profile_source: Object = null) -> void:
	unbind()
	board = p_board
	economy_source = p_economy_source
	profile_source = p_profile_source if p_profile_source != null else p_economy_source
	_econ_cb = Callable(self, "_on_economy_changed")
	_profile_cb = Callable(self, "_on_profile_updated")
	if economy_source != null and is_instance_valid(economy_source) and economy_source.has_signal("economy_changed"):
		if not economy_source.is_connected("economy_changed", _econ_cb):
			economy_source.connect("economy_changed", _econ_cb)
			_connected_econ = true
	if profile_source != null and is_instance_valid(profile_source) and profile_source.has_signal("profile_updated"):
		if not profile_source.is_connected("profile_updated", _profile_cb):
			profile_source.connect("profile_updated", _profile_cb)
			_connected_profile = true
	refresh()


func unbind() -> void:
	if _connected_econ and economy_source != null and is_instance_valid(economy_source) and economy_source.has_signal("economy_changed"):
		if economy_source.is_connected("economy_changed", _econ_cb):
			economy_source.disconnect("economy_changed", _econ_cb)
	if _connected_profile and profile_source != null and is_instance_valid(profile_source) and profile_source.has_signal("profile_updated"):
		if profile_source.is_connected("profile_updated", _profile_cb):
			profile_source.disconnect("profile_updated", _profile_cb)
	_connected_econ = false
	_connected_profile = false


func refresh() -> Dictionary:
	if board == null or not is_instance_valid(board):
		return last_values
	last_values = INFO_SCREENS.update_resources_from_sources(board, economy_source, profile_source)
	return last_values


func is_bound() -> bool:
	return _connected_econ or _connected_profile


func _on_economy_changed(_research: int, _scrap: int) -> void:
	refresh()


func _on_profile_updated(_profile: Dictionary) -> void:
	refresh()
