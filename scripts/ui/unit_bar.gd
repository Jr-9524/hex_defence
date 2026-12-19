extends Control
## Bottom unit/structure bar: Units | Structures tabs above a row of cards.
## Built in code. Emits card_selected(type_name) ("" cancels) for the board.

signal card_selected(type_name: String)

const UnitCardScript := preload("res://scripts/ui/unit_card.gd")

const TAB_ACTIVE := Color(0.25, 0.33, 0.43)
const TAB_IDLE := Color(0.11, 0.15, 0.2)
const TAB_HOVER := Color(0.18, 0.24, 0.31)
const TAB_TEXT_ACTIVE := Color(0.96, 0.97, 0.98)
const TAB_TEXT_IDLE := Color(0.65, 0.72, 0.8)

var _tabs_row: HBoxContainer
var _cards_row: HBoxContainer
var _tab_buttons: Dictionary = {}
var _cards: Dictionary = {}
var _active_tab := "units"
var _armed_type := ""

func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 10.0
	offset_top = -200.0
	offset_right = -10.0
	offset_bottom = -10.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()

func _build() -> void:
	var bg := Panel.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.055, 0.075, 0.1, 0.97)
	box.border_color = Color(0.18, 0.23, 0.3)
	box.set_border_width_all(1)
	box.set_corner_radius_all(12)
	bg.add_theme_stylebox_override("panel", box)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	_tabs_row = HBoxContainer.new()
	_tabs_row.add_theme_constant_override("separation", 6)
	_tabs_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_tabs_row)

	for tab in [["units", "Units"], ["structures", "Structures"]]:
		var btn := Button.new()
		btn.text = tab[1]
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(132, 34)
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(_on_tab_pressed.bind(tab[0]))
		_tabs_row.add_child(btn)
		_tab_buttons[tab[0]] = btn

	_cards_row = HBoxContainer.new()
	_cards_row.add_theme_constant_override("separation", 10)
	_cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_cards_row)

	_refresh_tabs()
	_populate(_active_tab)

func _style_tab(btn: Button, active: bool) -> void:
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		if active:
			sb.bg_color = TAB_ACTIVE
		elif state == "hover":
			sb.bg_color = TAB_HOVER
		else:
			sb.bg_color = TAB_IDLE
		btn.add_theme_stylebox_override(state, sb)
	btn.add_theme_color_override("font_color", TAB_TEXT_ACTIVE if active else TAB_TEXT_IDLE)
	btn.add_theme_color_override("font_hover_color", TAB_TEXT_ACTIVE)
	btn.add_theme_color_override("font_pressed_color", TAB_TEXT_ACTIVE)

func _refresh_tabs() -> void:
	for key in _tab_buttons:
		_style_tab(_tab_buttons[key], key == _active_tab)

func _on_tab_pressed(tab: String) -> void:
	if tab == _active_tab:
		return
	# Switching tabs drops whatever card was armed (unit or structure).
	if _armed_type != "":
		_armed_type = ""
		card_selected.emit("")
	_active_tab = tab
	_refresh_tabs()
	_populate(tab)

func _populate(tab: String) -> void:
	for child in _cards_row.get_children():
		_cards_row.remove_child(child)
		child.queue_free()
	_cards.clear()

	if tab == "units":
		for type_name in Balance.UNITS:
			var data: Dictionary = Balance.UNITS[type_name]
			_add_card(type_name, data["name"], _unit_stat_line(data), int(data["cost"]), int(data["tile"]), false)
	else:
		for type_name in Balance.STRUCTURES:
			var data: Dictionary = Balance.STRUCTURES[type_name]
			_add_card(type_name, data["name"], _structure_stat_line(data), int(data["cost"]), int(data.get("tile", -1)), false)

	_refresh_selection()

func _add_card(type_name: String, title: String, stat_line: String, cost: int, icon_tile: int, disabled: bool) -> void:
	var card = UnitCardScript.new()
	card.type_name = type_name
	card.title = title
	card.stat_line = stat_line
	card.cost = cost
	card.icon_tile = icon_tile
	card.disabled = disabled
	card.picked.connect(_on_card_picked)
	_cards_row.add_child(card)
	_cards[type_name] = card

func _unit_stat_line(d: Dictionary) -> String:
	if float(d.get("heal", 0.0)) > 0.0:
		return "Heals %d/s" % int(round(float(d["heal"]) / float(d["rate"])))
	return "ATK %d · Range %d" % [int(round(float(d["dmg"]))), int(d.get("range_hex", 1))]

func _structure_stat_line(d: Dictionary) -> String:
	if float(d.get("trap_dmg", 0.0)) > 0.0:
		return "%d dmg on hex" % int(round(float(d["trap_dmg"])))
	if float(d.get("trap_slow", 0.0)) > 0.0:
		return "Slows %d%% on hex" % int(round(float(d["trap_slow"]) * 100.0))
	if float(d.get("row_dmg_bonus", 0.0)) > 0.0:
		return "Row +%d%% dmg" % int(round(float(d["row_dmg_bonus"]) * 100.0))
	return "Blocks · HP %d" % int(round(float(d["hp"])))

func _on_card_picked(type_name: String) -> void:
	if _armed_type == type_name:
		_armed_type = ""
		_refresh_selection()
		card_selected.emit("")
		return
	_armed_type = type_name
	_refresh_selection()
	card_selected.emit(type_name)

func _refresh_selection() -> void:
	for type_name in _cards:
		var card = _cards[type_name]
		card.selected = type_name == _armed_type

func on_placement_finished() -> void:
	_armed_type = ""
	_refresh_selection()
