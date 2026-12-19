extends Node2D
## One structure/trap. Visuals live in scenes/structure.tscn.

var type := "wall"
var cx := 0
var cy := 0
@export var hp := 1.0
@export var max_hp := 1.0
@export var cd := 0.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var wall_rect: ColorRect = $WallRect
@onready var hp_bar: ColorRect = $HpBar
@onready var name_label: Label = $NameLabel

func setup (p_type: String, p_cx: int, p_cy: int) -> void:
	type = p_type
	cx = p_cx
	cy = p_cy
	max_hp = Balance.STRUCTURES[type].hp
	hp = max_hp
	refresh()
	
func _ready() -> void:
	refresh()
	
func refresh() -> void:
	if not is_node_ready():
		return
	var d: Dictionary = Balance.STRUCTURES[type]
	name_label.text = d.name
	wall_rect.visible = type == "wall"
	sprite.visible = type != "wall"
	if type != "wall":
		sprite.play(type)
	hp_bar.size.x = 56.0 * clampf(hp / max_hp, 0.0, 1.0)
