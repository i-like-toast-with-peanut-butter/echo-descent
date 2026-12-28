class_name SettingsMenu
extends VBoxContainer
## SettingsMenu — reusable audio + input settings block (bunker CRT styling via UIArt).
##
## Compact rows of label + HSlider + value read-out, grouped into SOUND LEVELS / MICROPHONE /
## INPUT. Every slider applies live through the SettingsManager autoload and writes straight
## to disk (setters persist). Used by PauseMenu (close button hidden, toggled by its own
## SETTINGS button) and by the MainMenu overlay (own CLOSE button emits `closed`).
## Headless-safe: when the SettingsManager autoload is missing, the controls are disabled and
## the menu never crashes.

signal closed()

const COL_SECTION := UIArt.TEAL
const COL_LABEL := UIArt.TEXT_DIM
const COL_VALUE := UIArt.AMBER

const LABEL_WIDTH := 146.0
const VALUE_WIDTH := 66.0
const SLIDER_HEIGHT := 22.0

const SOUND_ROWS := [
	{"text": "MASTER", "slider": "MasterSlider", "label": "MasterValueLabel", "bus": "Master", "tip": "Overall output level for all game audio."},
	{"text": "MUSIC", "slider": "MusicSlider", "label": "MusicValueLabel", "bus": "Music", "tip": "Music and score beds."},
	{"text": "AMBIENCE", "slider": "AmbienceSlider", "label": "AmbienceValueLabel", "bus": "Ambience", "tip": "Ambient environment beds, drips and distant groans."},
	{"text": "SFX", "slider": "SfxSlider", "label": "SfxValueLabel", "bus": "SFX", "tip": "Footsteps, doors, machinery and world effects."},
	{"text": "VOICE", "slider": "VoiceSlider", "label": "VoiceValueLabel", "bus": "Voice", "tip": "Radio, VOIP proximity voice and voice playback."},
	{"text": "UI", "slider": "UiSlider", "label": "UiValueLabel", "bus": "UI", "tip": "Menu clicks, chirps and terminal sounds."},
]

const SLIDER_VALUE_LABELS := {
	"MasterSlider": "MasterValueLabel",
	"MusicSlider": "MusicValueLabel",
	"AmbienceSlider": "AmbienceValueLabel",
	"SfxSlider": "SfxValueLabel",
	"VoiceSlider": "VoiceValueLabel",
	"UiSlider": "UiValueLabel",
	"MicLevelSlider": "MicLevelValueLabel",
	"MicSensitivitySlider": "MicSensitivityValueLabel",
	"MouseSensitivitySlider": "MouseSensitivityValueLabel",
}

## When false the built-in CLOSE button is hidden (PauseMenu toggles this panel itself).
var show_close_button: bool = true:
	set(value):
		show_close_button = value
		if _close_button != null and is_instance_valid(_close_button):
			_close_button.visible = value

var _built: bool = false
var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}
var _reset_button: Button = null
var _close_button: Button = null


func _init() -> void:
	add_theme_constant_override("separation", 4)
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_ensure_built()
	refresh_from_manager()


# ===========================================================================
# Public API
# ===========================================================================

func get_slider(slider_name: String) -> HSlider:
	_ensure_built()
	return _sliders.get(slider_name, null) as HSlider


func get_value_label(label_name: String) -> Label:
	_ensure_built()
	return _value_labels.get(label_name, null) as Label


## Test / diagnostics snapshot: live slider values and the formatted value read-outs.
func get_state_snapshot() -> Dictionary:
	_ensure_built()
	var values: Dictionary = {}
	var labels: Dictionary = {}
	for slider_name_v in _sliders.keys():
		var slider_name: String = str(slider_name_v)
		var slider: HSlider = _sliders[slider_name] as HSlider
		values[slider_name] = slider.value
		var label_name: String = str(SLIDER_VALUE_LABELS.get(slider_name, ""))
		var label: Label = _value_labels.get(label_name, null) as Label
		labels[label_name] = label.text if label != null else ""
	return {"values": values, "labels": labels}


## Pulls every value from SettingsManager into the sliders (no signals emitted) and
## reformats the value labels. Disables the controls when SettingsManager is unavailable.
func refresh_from_manager() -> void:
	_ensure_built()
	var mgr: Node = _manager()
	var enabled: bool = mgr != null
	for slider_name_v in _sliders.keys():
		(_sliders[slider_name_v] as HSlider).editable = enabled
	if _reset_button != null:
		_reset_button.disabled = not enabled
	if _close_button != null:
		_close_button.disabled = false
	if mgr != null:
		for row_v in SOUND_ROWS:
			var row: Dictionary = row_v as Dictionary
			_pull_volume(mgr, str(row["bus"]), str(row["slider"]))
		_pull_scalar(mgr, "get_mic_input_gain_db", "MicLevelSlider")
		_pull_scalar(mgr, "get_mic_sensitivity_db", "MicSensitivitySlider")
		_pull_scalar(mgr, "get_mouse_sensitivity", "MouseSensitivitySlider")
	_refresh_all_labels()


# ===========================================================================
# Construction
# ===========================================================================

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_build()


func _build() -> void:
	_add_section("SOUND LEVELS", "SoundSectionLabel")
	for row_v in SOUND_ROWS:
		var row: Dictionary = row_v as Dictionary
		_add_slider_row(str(row["text"]), str(row["slider"]), str(row["label"]), "SoundRow_%s" % str(row["bus"]), 0.0, 100.0, 1.0, str(row["tip"]))

	_add_section("MICROPHONE", "MicSectionLabel")
	_add_slider_row("MIC LEVEL", "MicLevelSlider", "MicLevelValueLabel", "MicLevelRow", -24.0, 24.0, 1.0,
		"Microphone input gain (pre-VAD boost). Raise it if your voice is too quiet, lower it if loud sounds clip. 0 dB is unity gain.")
	_add_slider_row("SENSITIVITY", "MicSensitivitySlider", "MicSensitivityValueLabel", "MicSensitivityRow", -70.0, -20.0, 1.0,
		"Voice-activity threshold. Lower = more sensitive: quiet speech is picked up more often, but breathing and room noise may count as speech. Default is -38 dB.")

	_add_section("INPUT", "InputSectionLabel")
	_add_slider_row("MOUSE LOOK", "MouseSensitivitySlider", "MouseSensitivityValueLabel", "MouseSensitivityRow", 0.25, 3.0, 0.05,
		"First-person mouse look sensitivity multiplier (0.25x – 3.00x). 1.00x is the default.")

	# Footer: reset defaults on the left, close on the right.
	var footer := HBoxContainer.new()
	footer.name = "SettingsFooter"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)

	_reset_button = _make_button("RESET DEFAULTS", "default", 11)
	_reset_button.name = "ResetDefaultsButton"
	_reset_button.custom_minimum_size = Vector2(150, 30)
	_reset_button.tooltip_text = "Restore every sound, microphone and mouse setting to its default."
	_reset_button.pressed.connect(_on_reset_pressed)
	footer.add_child(_reset_button)

	var spacer := Control.new()
	spacer.name = "SettingsFooterSpacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(spacer)

	_close_button = _make_button("CLOSE", "primary", 11)
	_close_button.name = "CloseButton"
	_close_button.custom_minimum_size = Vector2(104, 30)
	_close_button.tooltip_text = "Close the settings panel."
	_close_button.visible = show_close_button
	_close_button.pressed.connect(_on_close_pressed)
	footer.add_child(_close_button)


func _add_section(title: String, label_name: String) -> void:
	# A hairline rule + mono caption opens each group; the first rule doubles as a top divider.
	var rule := ColorRect.new()
	rule.name = label_name.replace("Label", "Rule")
	rule.color = Color(0.290, 0.306, 0.267, 0.45)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)
	var label := _make_label(title, 10, COL_SECTION, "mono")
	label.name = label_name
	add_child(label)


func _add_slider_row(text: String, slider_name: String, value_label_name: String, row_name: String, min_v: float, max_v: float, step_v: float, tooltip: String) -> HSlider:
	var row := HBoxContainer.new()
	row.name = row_name
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	add_child(row)

	var row_label := _make_label(text, 11, COL_LABEL, "mono")
	row_label.name = "%sRowLabel" % row_name
	row_label.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	row_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(row_label)

	var slider := HSlider.new()
	slider.name = slider_name
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(120, SLIDER_HEIGHT)
	slider.focus_mode = Control.FOCUS_NONE
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.tooltip_text = tooltip
	slider.value_changed.connect(_on_slider_changed.bind(slider_name))
	row.add_child(slider)

	var value_label := _make_label("", 11, COL_VALUE, "mono")
	value_label.name = value_label_name
	value_label.custom_minimum_size = Vector2(VALUE_WIDTH, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value_label)

	_sliders[slider_name] = slider
	_value_labels[value_label_name] = value_label
	return slider


func _make_label(text: String, font_size: int, color: Color, font_kind: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UIArt.font(font_kind))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(text: String, variant: String, font_size: int) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	UIArt.set_button_font_size(button, font_size)
	UIArt.style_button(button, variant)
	return button


# ===========================================================================
# Live value plumbing
# ===========================================================================

func _on_slider_changed(value: float, slider_name: String) -> void:
	_update_value_label(slider_name)
	var mgr: Node = _manager()
	if mgr == null:
		return
	_push_slider_value(mgr, slider_name, value)


func _push_slider_value(mgr: Node, slider_name: String, value: float) -> void:
	match slider_name:
		"MasterSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "Master", value / 100.0)
		"MusicSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "Music", value / 100.0)
		"AmbienceSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "Ambience", value / 100.0)
		"SfxSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "SFX", value / 100.0)
		"VoiceSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "Voice", value / 100.0)
		"UiSlider":
			if mgr.has_method("set_volume"):
				mgr.call("set_volume", "UI", value / 100.0)
		"MicLevelSlider":
			if mgr.has_method("set_mic_input_gain_db"):
				mgr.call("set_mic_input_gain_db", value)
		"MicSensitivitySlider":
			if mgr.has_method("set_mic_sensitivity_db"):
				mgr.call("set_mic_sensitivity_db", value)
		"MouseSensitivitySlider":
			if mgr.has_method("set_mouse_sensitivity"):
				mgr.call("set_mouse_sensitivity", value)


func _on_reset_pressed() -> void:
	var mgr: Node = _manager()
	if mgr != null and mgr.has_method("reset_defaults"):
		mgr.call("reset_defaults")
	refresh_from_manager()


func _on_close_pressed() -> void:
	closed.emit()


func _pull_volume(mgr: Node, bus_name: String, slider_name: String) -> void:
	if mgr.has_method("get_volume"):
		_set_slider_silent(slider_name, float(mgr.call("get_volume", bus_name)) * 100.0)


func _pull_scalar(mgr: Node, method_name: String, slider_name: String) -> void:
	if mgr.has_method(method_name):
		_set_slider_silent(slider_name, float(mgr.call(method_name)))


## Sets a slider without firing value_changed and refreshes its value label.
func _set_slider_silent(slider_name: String, value: float) -> void:
	var slider: HSlider = _sliders.get(slider_name, null) as HSlider
	if slider == null:
		return
	slider.set_value_no_signal(value)
	_update_value_label(slider_name)


func _refresh_all_labels() -> void:
	for slider_name_v in _sliders.keys():
		_update_value_label(str(slider_name_v))


func _update_value_label(slider_name: String) -> void:
	var slider: HSlider = _sliders.get(slider_name, null) as HSlider
	var label_name: String = str(SLIDER_VALUE_LABELS.get(slider_name, ""))
	var label: Label = _value_labels.get(label_name, null) as Label
	if slider == null or label == null:
		return
	label.text = _format_slider_value(slider_name, slider.value)


func _format_slider_value(slider_name: String, value: float) -> String:
	match slider_name:
		"MicLevelSlider":
			var iv: int = int(round(value))
			if iv > 0:
				return "+%d dB" % iv
			return "%d dB" % iv
		"MicSensitivitySlider":
			return "%d dB" % int(round(value))
		"MouseSensitivitySlider":
			return "%.2fx" % value
		_:
			return "%d%%" % int(round(clampf(value, 0.0, 100.0)))


func _manager() -> Node:
	if not is_inside_tree():
		return null
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("SettingsManager")
