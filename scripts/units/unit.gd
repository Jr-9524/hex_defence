extends Area2D

@export var unit_color: Color = Color(0.3, 0.85, 0.4)
@export var unit_size: float = 16.0

@onready var polygon: Polygon2D = $Polygon2D

func _ready():
	create_unit_visual()
		
func create_unit_visual():
	var points = PackedVector2Array()
	
	for i in range(16):
		var angle = TAU * i / 16
		var point = Vector2(
			cos(angle) * unit_size,
			sin(angle) * unit_size
		)
		points.append(point)
		
	polygon.polygon = points
	polygon.color = unit_color
