@tool
extends Node2D

# Board settings
@export var columns: int = 4:
	set(value):
		columns = maxi(1, value)
		_editor_redraw()
@export var rows: int = 5:
	set(value):
		rows = maxi(1, value)
		_editor_redraw()

# Hexagon settings
@export var hex_size: float = 48.0:
	set(value):
		hex_size = maxf(4.0, value)
		_editor_redraw()
@export var hex_spacing: float = 4.0:
	set(value):
		hex_spacing = maxf(0.0, value)
		_editor_redraw()

signal placement_finished
signal unit_placed(type_name: String)
signal structure_placed(type_name: String)

var selected_cell = null
var hovered_cell = null
var was_mouse_pressed: bool = false
var is_placing_unit: bool = false
var placing_unit_type: String = "archer"
var placing_kind: String = "unit"   # "unit" or "structure" (card being placed)

# Overtime rage multipliers pushed here by main.gd (1.0 = normal). Units and
# monsters read them from the board.
var rage_damage_mult := 1.0
var rage_speed_mult := 1.0

# Runtime board cells (filled by generate_board) + horizontal spacing between columns.
var cells: Array = []
var _horizontal_step: float = 60.0
var _hex_step: float = 70.0       # centre-to-centre distance of adjacent hexes

# Reference to our reusable HexCell scene
const HEX_CELL_SCENE = preload("res://scenes/board/hex_cell.tscn")
const HEX_CELL_SCRIPT = preload("res://scripts/board/hex_cell.gd")
const HEX_TILESET: Texture2D = preload("res://assets/hex_tileset.png")
const UNIT_SCENE = preload("res://scenes/units/unit.tscn")
const STRUCTURE_SCENE = preload("res://scenes/structure.tscn")

func _ready():
	if Engine.is_editor_hint():
		_editor_redraw()
		return
	print("Board settings: ", columns, " columns x ", rows, " rows")
	print("Expected total cells: ", columns * rows)
	generate_board()

func _editor_redraw() -> void:
	if Engine.is_editor_hint() and is_inside_tree():
		queue_redraw()

## Editor-only preview so the board is visible and can be dragged as one node.
## Uses the same hexes.png frames the runtime HexCell sprites use.
func _draw() -> void:
	if not Engine.is_editor_hint():
		return

	var layout := _layout()
	var tile: int = HEX_CELL_SCRIPT.TILE_SIZE

	for column in range(columns):
		for row in range(rows):
			var center := _cell_position(column, row, layout)
			var type: int = HEX_CELL_SCRIPT.HexType.TANK if column == columns - 1 else HEX_CELL_SCRIPT.HexType.NORMAL
			var frame: int = HEX_CELL_SCRIPT.HEX_DATA[type]["frame"]
			var region := Rect2(frame * tile, 0, tile, tile)
			var dest := Rect2(center - Vector2(hex_size, hex_size), Vector2(hex_size, hex_size) * 2.0)
			draw_texture_rect_region(HEX_TILESET, dest, region)

func _process(_delta):
	if Engine.is_editor_hint():
		return

	var new_hovered_cell = null

	# Find the hex currently under the mouse
	for cell in get_children():
		if cell is Area2D and cell.is_hovered:
			new_hovered_cell = cell
			break

	hovered_cell = new_hovered_cell

	var mouse_pressed = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)

	# Clicks that land on UI (cards, tabs, bar panel) are consumed by those
	# Controls. Without this, pressing a unit card would arm placement and the
	# very same press would be seen as an "outside click" and cancel it.
	if mouse_pressed and get_viewport().gui_get_hovered_control() != null:
		mouse_pressed = false

	# Detect the initial mouse press
	if mouse_pressed and not was_mouse_pressed:
		if hovered_cell != null:
			if is_placing_unit:
				place_unit_on_cell(hovered_cell)
			# Clicking the selected hex toggles it off
			elif selected_cell == hovered_cell:
				selected_cell.set_selected(false)
				selected_cell = null
				print("Selection cleared")
			else:
				select_cell(hovered_cell)

		else:
			if is_placing_unit:
				_finish_placement()
				print("Placement cancelled")

			if selected_cell != null:
				# Clicking outside clears selection
				selected_cell.set_selected(false)
				selected_cell = null
				print("Selection cleared")

	# Handle dragging after the initial click.
	# Requires an active selection, otherwise a toggled-off cell would be
	# re-selected on the very next frame while the button is still held.
	elif mouse_pressed and hovered_cell != null and selected_cell != null and not is_placing_unit:
		if selected_cell != hovered_cell:
			select_cell(hovered_cell)

	was_mouse_pressed = mouse_pressed

func select_cell(cell):
	if selected_cell != null:
		selected_cell.set_selected(false)

	selected_cell = cell
	selected_cell.set_selected(true)

	print("Selected hex: ", selected_cell.grid_position)

## Layout is centered on this node's origin. All cells are children of
## HexBoard, so moving this node moves the whole board at once.
func _layout() -> Dictionary:
	var horizontal_step := hex_size * 1.5 + hex_spacing * sqrt(3.0) / 2.0
	var vertical_step := hex_size * sqrt(3.0) + hex_spacing
	var hex_height := hex_size * sqrt(3.0)

	var board_width := (columns - 1) * horizontal_step + hex_size * 2.0
	var board_height := (rows - 1) * vertical_step + hex_size * 2.0
	if columns > 1:
		board_height += vertical_step / 2.0

	var top_left := -Vector2(board_width, board_height) / 2.0
	var start := top_left + Vector2(hex_size, hex_height / 2.0)

	return {
		"horizontal_step": horizontal_step,
		"vertical_step": vertical_step,
		"start": start,
	}

func _cell_position(column: int, row: int, layout: Dictionary) -> Vector2:
	var x: float = layout["start"].x + column * layout["horizontal_step"]
	var y: float = layout["start"].y + row * layout["vertical_step"]
	# Stagger every other column
	if column % 2 == 1:
		y += layout["vertical_step"] / 2.0
	return Vector2(x, y)

## Finds a cell by grid coordinates. Returns null if out of bounds.
func get_cell(column: int, row: int):
	for cell in cells:
		if cell.grid_position == Vector2i(column, row):
			return cell
	return null

## All living units currently on the board.
func get_units() -> Array:
	var result: Array = []
	for cell in cells:
		var u = cell.get_unit()
		if u != null:
			result.append(u)
	return result

## All living structures currently on the board.
func get_structures() -> Array:
	var result: Array = []
	for cell in cells:
		var s = cell.get_structure()
		if s != null:
			result.append(s)
	return result

## Straight centreline y of a monster lane (row). Cells in one row alternate
## between two y values because columns are staggered; the lane line runs
## halfway between them so walkers move straight left instead of zigzagging
## from hex centre to hex centre.
func get_lane_y(row: int) -> float:
	var lo := INF
	var hi := -INF
	for cell in cells:
		if cell.grid_position.y != row:
			continue
		var y: float = cell.global_position.y
		lo = minf(lo, y)
		hi = maxf(hi, y)
	if lo == INF:
		return 0.0
	return (lo + hi) * 0.5

## Extra attack multiplier for units homed in `row` from structures (War Totem).
func get_row_damage_bonus(row: int) -> float:
	var bonus := 0.0
	for cell in cells:
		if cell.grid_position.y != row:
			continue
		var s = cell.get_structure()
		if s != null:
			bonus += s.get_row_damage_bonus()
	return bonus

## Nearest hex cell to a world position.
func world_to_hex(world_pos: Vector2) -> Vector2i:
	var best_cell = null
	var best_dist := INF
	for cell in cells:
		var d: float = cell.global_position.distance_squared_to(world_pos)
		if d < best_dist:
			best_dist = d
			best_cell = cell
	return best_cell.grid_position if best_cell != null else Vector2i.ZERO

func get_horizontal_step() -> float:
	return _horizontal_step

## Centre-to-centre distance between adjacent hexes. One hex step for combat
## ranges: range_px = range_hex * get_hex_step().
func get_hex_step() -> float:
	return _hex_step

func _offset_to_cube(pos: Vector2i) -> Vector3i:
	var q := pos.x
	var r := pos.y
	var cx := q
	var cz := r - int((q - (q & 1)) / 2.0)
	var cy := -cx - cz
	return Vector3i(cx, cy, cz)

## Distance between two cells in hex steps (0 = same cell, 1 = adjacent).
func hex_distance(a: Vector2i, b: Vector2i) -> int:
	var ac := _offset_to_cube(a)
	var bc := _offset_to_cube(b)
	return int((abs(ac.x - bc.x) + abs(ac.y - bc.y) + abs(ac.z - bc.z)) / 2.0)

func generate_board():
	var layout := _layout()
	cells.clear()
	_horizontal_step = layout["horizontal_step"]
	_hex_step = layout["vertical_step"]

	# Generate cells
	for column in range(columns):
		for row in range(rows):
			var cell = HEX_CELL_SCENE.instantiate()

			cell.hex_size = hex_size
			cell.set_grid_position(column, row, columns - 1)

			add_child(cell)
			cell.position = _cell_position(column, row, layout)
			cells.append(cell)

			print("Created hex: ", cell.grid_position)
		
func place_unit():
	if selected_cell == null:
		print("Select a hex first!")
		return

	place_unit_on_cell(selected_cell)

func place_unit_on_cell(cell):
	if cell.is_occupied:
		print("This hex is already occupied!")
		return

	if placing_kind == "structure" and Balance.STRUCTURES.has(placing_unit_type):
		_place_structure_on_cell(cell)
	else:
		_place_unit_on_cell(cell)

func _place_unit_on_cell(cell) -> void:
	var unit_type := placing_unit_type
	var data: Dictionary = Balance.UNITS[unit_type]

	var unit = UNIT_SCENE.instantiate()

	cell.add_child(unit)
	unit.position = Vector2.ZERO
	unit.scale = Vector2.ONE * clampf(cell.hex_size / 74.0, 0.45, 1.0)
	unit.setup(unit_type, cell.grid_position.x, cell.grid_position.y, 1, float(data["hp"]))
	unit.apply_hex_bonus(cell.get_bonuses(), true)

	cell.is_occupied = true
	_finish_placement()
	unit_placed.emit(unit_type)

	print("Placed %s at %s" % [data["name"], cell.grid_position])

func _place_structure_on_cell(cell) -> void:
	var structure_type := placing_unit_type
	var data: Dictionary = Balance.STRUCTURES[structure_type]

	var structure = STRUCTURE_SCENE.instantiate()

	cell.add_child(structure)
	structure.position = Vector2.ZERO
	structure.setup(structure_type, cell.grid_position.x, cell.grid_position.y)
	structure.apply_hex_bonus(cell.get_bonuses(), true)

	cell.is_occupied = true
	_finish_placement()
	structure_placed.emit(structure_type)

	print("Placed %s at %s" % [data["name"], cell.grid_position])

## Arms placement for a unit or structure card. "" / unknown cancels.
func arm_placement(type_name: String) -> void:
	if Balance.UNITS.has(type_name):
		placing_kind = "unit"
	elif Balance.STRUCTURES.has(type_name):
		placing_kind = "structure"
	else:
		is_placing_unit = false
		placement_finished.emit()
		return

	placing_unit_type = type_name
	is_placing_unit = true
	print("Choose a hex to place: ", type_name)

func cancel_placement() -> void:
	if is_placing_unit:
		_finish_placement()
		print("Placement cancelled")

func _finish_placement() -> void:
	is_placing_unit = false
	placement_finished.emit()
