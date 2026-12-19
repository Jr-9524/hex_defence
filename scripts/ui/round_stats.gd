extends Control
## Right-side round summary panel, shown after every wave (and on defeat).
## Built in code like unit_bar.gd; main.gd feeds it one row per unit that took
## part in the round: name, kills, physical/magic damage, damage taken, healing.

const BG_COLOR := Color(0.055, 0.075, 0.1, 0.94)
const BORDER_COLOR := Color(0.18, 0.23, 0.3)
const TITLE_COLOR := Color(1.0, 0.86, 0.45)
const HEADER_COLOR := Color(0.58, 0.68, 0.8)
const ROW_COLOR := Color(0.9, 0.93, 0.97)
const TOTAL_COLOR := Color(0.98, 0.9, 0.72)
const DIM_COLOR := Color(0.55, 0.62, 0.7)

const PANEL_X := 640.0
const PANEL_W := 494.0
const PANEL_Y := 84.0
const ROW_H := 24.0
const MAX_ROWS := 11

const COL_WIDTHS := [170.0, 52.0, 52.0, 52.0, 52.0, 52.0]
const HEADERS := ["Unit", "Kills", "Phys", "Magic", "Taken", "Heal"]

var _panel: Panel
var _grid: GridContainer
var _title_label: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	visible = false

func _build() -> void:
	_panel = Panel.new()
	_panel.position = Vector2(PANEL_X, PANEL_Y)
	_panel.size = Vector2(PANEL_W, 120.0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = BG_COLOR
	box.border_color = BORDER_COLOR
	box.set_border_width_all(1)
	box.set_corner_radius_all(12)
	_panel.add_theme_stylebox_override("panel", box)
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", TITLE_COLOR)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_title_label)

	_grid = GridContainer.new()
	_grid.columns = 6
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 4)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_grid)

func _cell(text: String, col: int, color: Color, font_size: int = 15) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(float(COL_WIDTHS[col]), ROW_H)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if col == 0 else HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_child(label)
	return label

func _fmt(value: float) -> String:
	return str(roundi(value))

## Builds and shows the round report. `rows` entries come from main.gd:
## {"name", "col", "row", "kills", "phys", "magic", "taken", "heal"}.
func show_summary(round_num: int, rows: Array) -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_title_label.text = "Round %d — Unit Stats" % round_num

	var grid_rows := 0
	for c in HEADERS.size():
		_cell(str(HEADERS[c]), c, HEADER_COLOR, 13)
	grid_rows += 1

	var total_kills := 0
	var total_phys := 0.0
	var total_magic := 0.0
	var total_taken := 0.0
	var total_heal := 0.0
	for r in rows:
		total_kills += int(r.get("kills", 0))
		total_phys += float(r.get("phys", 0.0))
		total_magic += float(r.get("magic", 0.0))
		total_taken += float(r.get("taken", 0.0))
		total_heal += float(r.get("heal", 0.0))

	if rows.is_empty():
		_cell("No units this round", 0, DIM_COLOR, 15)
		for c in range(1, 6):
			_cell("", c, DIM_COLOR, 15)
		grid_rows += 1
	else:
		var limit: int = rows.size()
		if rows.size() > MAX_ROWS:
			limit = MAX_ROWS - 1
		for i in limit:
			var r: Dictionary = rows[i]
			var name_text := "%s (%d,%d)" % [str(r.get("name", "?")), int(r.get("col", 0)), int(r.get("row", 0))]
			_cell(name_text, 0, ROW_COLOR, 15)
			_cell(str(int(r.get("kills", 0))), 1, ROW_COLOR, 15)
			_cell(_fmt(float(r.get("phys", 0.0))), 2, ROW_COLOR, 15)
			_cell(_fmt(float(r.get("magic", 0.0))), 3, ROW_COLOR, 15)
			_cell(_fmt(float(r.get("taken", 0.0))), 4, ROW_COLOR, 15)
			_cell(_fmt(float(r.get("heal", 0.0))), 5, ROW_COLOR, 15)
			grid_rows += 1
		if rows.size() > limit:
			_cell("... +%d more" % (rows.size() - limit), 0, DIM_COLOR, 15)
			for c in range(1, 6):
				_cell("", c, DIM_COLOR, 15)
			grid_rows += 1
		_cell("Total", 0, TOTAL_COLOR, 15)
		_cell(str(total_kills), 1, TOTAL_COLOR, 15)
		_cell(_fmt(total_phys), 2, TOTAL_COLOR, 15)
		_cell(_fmt(total_magic), 3, TOTAL_COLOR, 15)
		_cell(_fmt(total_taken), 4, TOTAL_COLOR, 15)
		_cell(_fmt(total_heal), 5, TOTAL_COLOR, 15)
		grid_rows += 1

	_panel.size = Vector2(PANEL_W, 64.0 + 28.0 * float(grid_rows))
	visible = true

func hide_summary() -> void:
	visible = false

func is_showing() -> bool:
	return visible

## Flat list of every visible cell's text (header first, rows left-to-right).
## Used by tests; also handy for debugging.
func cells_text() -> Array:
	var out: Array = []
	for child in _grid.get_children():
		if child is Label:
			out.append((child as Label).text)
	return out

func title_text() -> String:
	return _title_label.text if _title_label != null else ""
