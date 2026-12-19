class_name UnitCard
extends Control
## One card in the bottom bar (unit or structure). Drawn in code:
## rounded dark tile, sprite-sheet icon, name, stat line, gold cost.

signal picked(type_name: String)

const SHEET: Texture2D = preload("res://assets/tiny_dungeon.png")
const TILE := 16
const SHEET_COLUMNS := 12
const CARD_SIZE := Vector2(122, 122)

const BG := Color(0.12, 0.16, 0.21)
const BG_HOVER := Color(0.16, 0.21, 0.28)
const BG_SELECTED := Color(0.17, 0.24, 0.32)
const BORDER := Color(0.26, 0.32, 0.4)
const BORDER_HOVER := Color(0.42, 0.5, 0.6)
const BORDER_SELECTED := Color(0.95, 0.78, 0.35)
const TEXT_NAME := Color(0.95, 0.96, 0.97)
const TEXT_STAT := Color(0.62, 0.68, 0.76)
const TEXT_COST := Color(0.96, 0.76, 0.33)
const COIN := Color(0.96, 0.74, 0.29)
const COIN_INNER := Color(0.82, 0.58, 0.16)

var type_name := ""
var title := ""
var stat_line := ""
var cost := 0
var icon_tile := -1

var selected := false:
	set(value):
		selected = value
		queue_redraw()

var disabled := false:
	set(value):
		disabled = value
		mouse_default_cursor_shape = Control.CURSOR_ARROW if value else Control.CURSOR_POINTING_HAND
		queue_redraw()

var _hovered := false

func _ready() -> void:
	custom_minimum_size = CARD_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW if disabled else Control.CURSOR_POINTING_HAND
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

func _on_mouse_entered() -> void:
	_hovered = true
	queue_redraw()

func _on_mouse_exited() -> void:
	_hovered = false
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		picked.emit(type_name)
		accept_event()

func _draw() -> void:
	var bg := BG
	var border := BORDER
	var border_width := 1
	if selected:
		bg = BG_SELECTED
		border = BORDER_SELECTED
		border_width = 2
	elif _hovered and not disabled:
		bg = BG_HOVER
		border = BORDER_HOVER

	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(10)
	draw_style_box(box, Rect2(Vector2.ZERO, size))

	var alpha := 0.45 if disabled else 1.0
	var font := get_theme_default_font()
	var cx := size.x / 2.0

	# Icon: the unit's own sprite-sheet tile, or a placeholder for structures
	var icon_center := Vector2(cx, 34.0)
	if icon_tile >= 0:
		var region := Rect2(
			float(icon_tile % SHEET_COLUMNS) * TILE,
			float(icon_tile / SHEET_COLUMNS) * TILE,
			TILE,
			TILE
		)
		var icon_size := 40.0
		var icon_rect := Rect2(icon_center - Vector2(icon_size, icon_size) / 2.0, Vector2(icon_size, icon_size))
		draw_texture_rect_region(SHEET, icon_rect, region, Color(1, 1, 1, alpha))
	else:
		var box_size := Vector2(28, 28)
		draw_rect(Rect2(icon_center - box_size / 2.0, box_size), Color(0.36, 0.42, 0.5, alpha), false, 2.0)

	draw_string(font, Vector2(0, 76), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(TEXT_NAME, alpha))
	draw_string(font, Vector2(0, 94), stat_line, HORIZONTAL_ALIGNMENT_CENTER, size.x, 11, Color(TEXT_STAT, alpha))

	var cost_text := str(cost)
	var cost_width := font.get_string_size(cost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var total_width := 14.0 + 5.0 + cost_width
	var start_x := cx - total_width / 2.0
	var coin_center := Vector2(start_x + 7.0, 109.0)
	draw_circle(coin_center, 7.0, Color(COIN, alpha))
	draw_circle(coin_center, 4.5, Color(COIN_INNER, alpha))
	draw_string(font, Vector2(start_x + 19.0, 114.0), cost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(TEXT_COST, alpha))
