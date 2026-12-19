extends Node2D
## One projectile that homes on `target`. Spawned by main.gd.

@export var speed := 620.0

var target: Node2D
var dmg := 0.0
var splash := 0.0       # radius in pixels (0 = single target)
var slow := 0.0
var slow_time := 1.6
var _color := Color.WHITE
var _last_pos := Vector2.ZERO
var _dot_built := false

@onready var dot: Polygon2D = $Dot

func _ready() -> void:
	z_index = 20
	_build_dot()

func _build_dot() -> void:
	if not is_node_ready():
		return
	if not _dot_built:
		_dot_built = true
		var pts := PackedVector2Array()
		for i in 10:
			var a := TAU * i / 10.0
			pts.append(Vector2(cos(a), sin(a)) * 5.0)
		dot.polygon = pts
	dot.color = _color

func setup(p_target: Node2D, p_dmg: float, p_splash: float, p_slow: float, color: Color) -> void:
	target = p_target
	dmg = p_dmg
	splash = p_splash
	slow = p_slow
	_color = color
	if is_instance_valid(target):
		_last_pos = target.global_position
	else:
		_last_pos = global_position
	_build_dot()

func _process(delta: float) -> void:
	if is_instance_valid(target) and target.get("alive") != false:
		_last_pos = target.global_position
	else:
		target = null

	var dir := _last_pos - global_position
	var dist := dir.length()
	var step := speed * delta
	if dist <= step:
		global_position = _last_pos
		_impact()
		return
	global_position += dir / dist * step

func _impact() -> void:
	if is_instance_valid(target) and target.get("alive") != false:
		target.take_damage(dmg, slow, slow_time)
	if splash > 0.0:
		for e in get_tree().get_nodes_in_group("enemies"):
			if e == target or not is_instance_valid(e) or e.get("alive") == false:
				continue
			if e.global_position.distance_to(global_position) <= splash:
				e.take_damage(dmg, slow, slow_time)
	queue_free()
