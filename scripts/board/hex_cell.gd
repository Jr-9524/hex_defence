@tool
extends Area2D

enum HexType { MAGIC, PHYSICAL, NORMAL, TANK }

const TILE_SIZE := 32

# One entry per hex type. To add a type: add an enum value + one entry here.
# "frame" = index in the sprite strip (left to right, 0-based).
const HEX_DATA := {
	HexType.MAGIC:    {"frame": 0, "bonuses": {}},
	HexType.PHYSICAL: {"frame": 1, "bonuses": {"hp_pct": 0.15, "attack_pct": 0.15}},
	HexType.NORMAL:   {"frame": 2, "bonuses": {"defense_pct": 0.20}},
	HexType.TANK:     {"frame": 3, "bonuses": {"attack_pct": 0.20}},
}

@export var hex_size: float = 48.0
@export var tileset: Texture2D = preload("res://assets/hex_tileset.png")
@export var hover_tint: Color = Color(1, 1, 1, 0.18)
@export var selected_tint: Color = Color(0.85, 0.7, 0.3, 0.35)

var grid_position: Vector2i = Vector2i.ZERO
var hex_type: HexType = HexType.NORMAL
var is_frontline: bool = false
var is_occupied: bool = false
var is_selected: bool = false
var is_hovered: bool = false

# Drag & drop feedback (set by HexBoard while a unit is dragged).
const DROP_NONE := 0
const DROP_MOVE := 1        # hovered empty cell: unit will move here (green)
const DROP_MERGE := 2       # hovered matching same-tier unit: merge (bright gold)
const DROP_INVALID := 3     # hovered cell cannot take the unit (red)
const DROP_PARTNER := 4     # other cell holding a merge partner (faint gold)
const DROP_COLORS := {
	DROP_MOVE: Color(0.3, 0.9, 0.45, 0.4),
	DROP_MERGE: Color(1.0, 0.82, 0.25, 0.48),
	DROP_INVALID: Color(0.95, 0.25, 0.25, 0.34),
	DROP_PARTNER: Color(1.0, 0.85, 0.3, 0.15),
}
var drop_state: int = DROP_NONE

var sprite: Sprite2D

@onready var polygon: Polygon2D = $Polygon2D
@onready var collision: CollisionPolygon2D = $CollisionPolygon2D

func _ready():
	create_hexagon()
	setup_sprite()
	update_visuals()

func create_hexagon():
	var points = PackedVector2Array()
	for i in range(6):
		var angle = deg_to_rad(60.0 * i)  # flat-top
		points.append(Vector2(cos(angle), sin(angle)) * hex_size)
	polygon.polygon = points
	collision.polygon = points

func setup_sprite():
	sprite = Sprite2D.new()
	sprite.texture = tileset
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.region_enabled = true
	sprite.scale = Vector2.ONE * (hex_size * 2.0 / TILE_SIZE)
	add_child(sprite)
	move_child(sprite, 0)  # draw under the overlay polygon

func update_visuals():
	if not is_node_ready():
		return
	var frame: int = HEX_DATA[hex_type]["frame"]
	sprite.region_rect = Rect2(frame * TILE_SIZE, 0, TILE_SIZE, TILE_SIZE)

	if drop_state != DROP_NONE and DROP_COLORS.has(drop_state):
		polygon.color = DROP_COLORS[drop_state]
	elif is_selected:
		polygon.color = selected_tint
	elif is_hovered:
		polygon.color = hover_tint
	else:
		polygon.color = Color(0, 0, 0, 0)

func set_drop_state(value: int) -> void:
	if drop_state == value:
		return
	drop_state = value
	update_visuals()

func set_hex_type(type: HexType):
	hex_type = type
	update_visuals()
	_apply_bonus_to_units()

func get_bonuses() -> Dictionary:
	return HEX_DATA[hex_type]["bonuses"]

func get_unit():
	for child in get_children():
		if child.has_method("get_attack") and child.get("alive") != false:
			return child
	return null

func get_structure():
	for child in get_children():
		if child.get("is_structure") == true and child.get("alive") != false:
			return child
	return null

## What stops monsters walking this hex: an at-home unit or a blocking
## structure (wall). Traps and totems report is_blocker() == false.
func get_blocker():
	for child in get_children():
		if child.get("alive") == false:
			continue
		if child.has_method("is_blocker"):
			if child.is_blocker():
				return child
		elif child.has_method("take_damage"):
			return child
	return null

func _apply_bonus_to_units() -> void:
	for child in get_children():
		if child.has_method("apply_hex_bonus"):
			child.apply_hex_bonus(get_bonuses())

func get_bonus(stat: String) -> float:
	return float(HEX_DATA[hex_type]["bonuses"].get(stat, 0.0))

func _on_mouse_entered():
	is_hovered = true
	update_visuals()

func _on_mouse_exited():
	is_hovered = false
	update_visuals()

func set_selected(value: bool):
	is_selected = value
	update_visuals()

func set_grid_position(column: int, row: int, frontline_column: int):
	grid_position = Vector2i(column, row)
	is_frontline = column == frontline_column
	# The rightmost column is the frontline (green = TANK tile).
	set_hex_type(HexType.TANK if is_frontline else HexType.NORMAL)
