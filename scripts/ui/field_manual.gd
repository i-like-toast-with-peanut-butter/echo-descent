class_name FieldManualPanel
extends Control
## FieldManualPanel — reusable bestiary/manual panel (ROADMAP §5.13).
## Renders every auto-discovered BaseEnemy / BaseTrap entry as readable bunker-terminal
## dossier cards. Embed anywhere (HubUI terminal, overlay, etc.). Full-rect anchors are
## applied to itself and its frame so it also works when dropped into a plain Control.
## Styled through UIArt (ArtTheme when present, built-in bunker fallback otherwise).

const COL_BG := UIArt.BG_PANEL
const COL_ACCENT := UIArt.AMBER
const COL_TEAL := UIArt.TEAL
const COL_ENEMY := UIArt.RUST
const COL_TRAP := UIArt.WARNING
const COL_TEXT := UIArt.TEXT
const COL_MUTED := UIArt.TEXT_DIM
const COL_FAINT := UIArt.TEXT_FAINT
const COL_CARD := Color(0.070, 0.084, 0.071, 0.96)
const COL_RULE := Color(0.290, 0.306, 0.267, 0.70)

var _entries: Array[Dictionary] = []
var _filter: String = "all"
var _built: bool = false
var _frame: PanelContainer = null
var _scroll: ScrollContainer = null
var _list_box: VBoxContainer = null
var _count_label: Label = null
var _tabs: Dictionary = {}
var _refresh_button: Button = null
var _header_row: HBoxContainer = null
var _compact: bool = false


func _ready() -> void:
	_ensure_built()
	refresh()


## Compact mode: drop this panel's own frame + title header so a host modal
## (e.g. HubUI's Field Manual terminal) can supply its own title and backdrop.
## Tabs, intro and the card list stay intact.
func set_compact(compact: bool) -> void:
	_compact = compact
	if _built:
		_apply_compact_state()
		_on_scroll_resized()


func is_compact() -> bool:
	return _compact


func _apply_compact_state() -> void:
	if _frame != null:
		if _compact:
			UIArt.style_panel(_frame, "transparent")
		else:
			# CRT tube bezel: slightly rounder corners + faint scanline glass behind content.
			UIArt.style_crt_screen(_frame, "panel", 0.07, 4)
		# The glass backing only belongs to the standalone frame (the host modal has its own).
		var glass: ColorRect = UIArt.crt_glass_for(_frame)
		if glass != null:
			glass.visible = not _compact
	if _header_row != null:
		_header_row.visible = not _compact


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	# Control root: the bunker theme is inherited by every child built below.
	UIArt.apply_theme(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_frame = PanelContainer.new()
	_frame.name = "ManualFrame"
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	# Standalone CRT tube bezel: slightly rounder corners + faint scanline glass behind content.
	UIArt.style_crt_screen(_frame, "panel", 0.07, 4)
	add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root := VBoxContainer.new()
	root.name = "ManualRoot"
	root.add_theme_constant_override("separation", 10)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(root)

	# --- Header row ---
	_header_row = HBoxContainer.new()
	_header_row.name = "ManualHeader"
	_header_row.add_theme_constant_override("separation", 12)
	_header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_header_row)
	var head_icon: TextureRect = UIArt.icon_rect("manual", 26.0, COL_ACCENT)
	head_icon.name = "ManualIcon"
	_header_row.add_child(head_icon)
	_header_row.add_child(_label("FIELD MANUAL", 24, COL_ACCENT, false, "display_bold"))
	var sub := _label("SURVIVAL COMPENDIUM  ·  AUTO-DISCOVERED", 11, COL_FAINT, false, "mono")
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	_header_row.add_child(sub)
	# Tiny old-TV OSD tag.
	var osd := _label("● CH 04  ·  ARCHIVE", 9, Color(0.50, 0.62, 0.55, 0.55), false, "mono")
	osd.name = "ManualOsdLabel"
	osd.size_flags_vertical = Control.SIZE_SHRINK_END
	_header_row.add_child(osd)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_row.add_child(spacer)
	_count_label = _label("0 RECORDS", 12, COL_TEAL, false, "mono")
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_row.add_child(_count_label)
	_refresh_button = Button.new()
	_refresh_button.name = "RescanButton"
	_refresh_button.tooltip_text = "Re-scan the project for newly catalogued entities and traps."
	_refresh_button.focus_mode = Control.FOCUS_NONE
	_refresh_button.pressed.connect(_on_refresh_pressed)
	_header_row.add_child(_refresh_button)
	UIArt.style_icon_button(_refresh_button, "eye", "RESCAN", "default")
	UIArt.set_button_font_size(_refresh_button, 12)

	# --- Tabs row ---
	var tabs_row := HBoxContainer.new()
	tabs_row.add_theme_constant_override("separation", 8)
	tabs_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tabs_row)
	_add_tab(tabs_row, "all", "ALL RECORDS", "manual")
	_add_tab(tabs_row, "enemy", "ENTITIES", "skull")
	_add_tab(tabs_row, "trap", "TRAPS", "warning")
	var tabs_spacer := Control.new()
	tabs_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs_row.add_child(tabs_spacer)
	_style_tabs()

	var intro := _label("Field notes compiled from every hostile signature on record. Read before you descend — knowledge is the only armor that comes back.", 12, COL_MUTED, true)
	root.add_child(intro)

	var rule := ColorRect.new()
	rule.color = COL_RULE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rule)

	# --- Scrollable card list ---
	_scroll = ScrollContainer.new()
	_scroll.name = "EntryScroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	root.add_child(_scroll)
	_scroll.resized.connect(_on_scroll_resized)

	_list_box = VBoxContainer.new()
	_list_box.name = "EntryList"
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 10)
	_list_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_list_box)
	_apply_compact_state()


func _add_tab(parent: HBoxContainer, id: String, text: String, icon_name: String) -> void:
	var btn := Button.new()
	btn.name = "Tab_" + id
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(_on_tab_pressed.bind(id))
	parent.add_child(btn)
	UIArt.style_icon_button(btn, icon_name, text, "default")
	UIArt.set_button_font_size(btn, 13)
	_tabs[id] = btn


func _style_tabs() -> void:
	for id_v in _tabs.keys():
		var id: String = str(id_v)
		var btn: Button = _tabs[id] as Button
		var active: bool = id == _filter
		# Active tab uses the amber "primary" plate, inactive tabs the neutral steel plate.
		UIArt.style_button(btn, "primary" if active else "default")
		UIArt.set_button_font_size(btn, 13)


## Re-scans the project for BaseEnemy/BaseTrap subclasses and rebuilds cards.
func refresh() -> void:
	_ensure_built()
	_entries = Bestiary.scan_entries()
	_rebuild_list()


## Switch the visible category: "all" | "enemy" | "trap".
func set_filter(filter_id: String) -> void:
	if filter_id != "all" and filter_id != "enemy" and filter_id != "trap":
		filter_id = "all"
	_filter = filter_id
	_ensure_built()
	_style_tabs()
	_rebuild_list()


func get_filter() -> String:
	return _filter


func get_entries() -> Array[Dictionary]:
	return _entries.duplicate(true)


func _on_refresh_pressed() -> void:
	refresh()


func _on_tab_pressed(id: String) -> void:
	set_filter(id)


func _on_scroll_resized() -> void:
	if _scroll != null and _list_box != null:
		_list_box.custom_minimum_size.x = maxf(240.0, _scroll.size.x - 18.0)


func _rebuild_list() -> void:
	if _list_box == null:
		return
	for child in _list_box.get_children():
		_list_box.remove_child(child)
		child.queue_free()
	_on_scroll_resized()

	var visible_entries: Array[Dictionary] = []
	for entry in _entries:
		var cat: String = str(entry.get("category", ""))
		if _filter == "all" or cat == _filter:
			visible_entries.append(entry)
	_count_label.text = "%d RECORD%s" % [visible_entries.size(), "" if visible_entries.size() == 1 else "S"]

	if visible_entries.is_empty():
		var empty := _label("No hostile signatures on record for this filter yet.\nPress RESCAN after new threats are catalogued.", 14, COL_MUTED, true)
		empty.name = "EmptyState"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 120)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list_box.add_child(empty)
		_scroll.set_deferred("scroll_vertical", 0)
		return

	var last_category: String = ""
	for entry in visible_entries:
		var cat2: String = str(entry.get("category", Bestiary.CATEGORY_ENEMY))
		if _filter == "all" and cat2 != last_category:
			_list_box.add_child(_make_section_header(cat2))
			last_category = cat2
		_list_box.add_child(_make_card(entry))
	_scroll.set_deferred("scroll_vertical", 0)


func _make_section_header(category: String) -> Control:
	var is_enemy: bool = category == Bestiary.CATEGORY_ENEMY
	var color: Color = COL_ENEMY if is_enemy else COL_TRAP
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon: TextureRect = UIArt.icon_rect("skull" if is_enemy else "warning", 15.0, color)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var title := _label("ENTITIES  ·  THINGS THAT HUNT" if is_enemy else "TRAPS  ·  THINGS THAT WAIT", 13, color, false, "display_bold")
	row.add_child(title)
	var line := ColorRect.new()
	line.color = Color(color.r, color.g, color.b, 0.35)
	line.custom_minimum_size = Vector2(20, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	return row


func _make_card(entry: Dictionary) -> Control:
	var category: String = str(entry.get("category", Bestiary.CATEGORY_ENEMY))
	var is_enemy: bool = category != Bestiary.CATEGORY_TRAP
	var accent: Color = COL_ENEMY if is_enemy else COL_TRAP
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIArt.box(COL_CARD, Color(accent.r, accent.g, accent.b, 0.45), 1, 2, 12, 10, false))

	# Accent stripe (rust = entities, amber = traps) + dossier content.
	var outer := HBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(outer)
	var stripe := ColorRect.new()
	stripe.color = Color(accent.r, accent.g, accent.b, 0.85)
	stripe.custom_minimum_size = Vector2(3, 0)
	stripe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(stripe)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(box)

	# Header: icon + name + category badge + class name
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var head_icon: TextureRect = UIArt.icon_rect("skull" if is_enemy else "warning", 18.0, accent)
	head.add_child(head_icon)
	head.add_child(_label(str(entry.get("name", "Unknown")), 19, accent, false, "display_bold"))
	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", UIArt.box(Color(accent.r, accent.g, accent.b, 0.14), Color(accent.r, accent.g, accent.b, 0.85), 1, 2, 7, 1, false))
	badge.add_child(_label("ENTITY" if is_enemy else "TRAP", 10, accent, false, "mono"))
	head.add_child(badge)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	var cls := _label(str(entry.get("class", "")), 11, COL_FAINT, false, "mono")
	cls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(cls)

	# Lore paragraph (bone body copy on the dark card)
	var lore := _label(str(entry.get("lore", "")), 14, Color(0.80, 0.78, 0.70, 1.0), true)
	lore.name = "Lore"
	box.add_child(lore)

	# Survival tips
	var tips_v: Variant = entry.get("survival_tips", [])
	if typeof(tips_v) == TYPE_ARRAY and not (tips_v as Array).is_empty():
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 2)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(gap)
		box.add_child(_label("SURVIVAL TIPS", 11, COL_TEAL, false, "mono"))
		for tip in (tips_v as Array):
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var bullet := _label("•", 14, accent)
			bullet.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			row.add_child(bullet)
			var tip_label := _label(str(tip), 13, COL_TEXT, true)
			row.add_child(tip_label)
			box.add_child(row)
	return card


func _label(text: String, font_size: int, color: Color, wrap: bool = false, font_kind: String = "display_regular") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UIArt.font(font_kind))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l
