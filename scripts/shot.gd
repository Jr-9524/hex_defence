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
var source_key := 0     # instance id of the firing unit (for round stats)
var damage_kind := "physical"  # "physical" or "magic" (frost/mage shots)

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

func setup(p_target: Node2D, p_dmg: float, p_splash: float, p_slow: float, color: Color, p_source_key: int = 0, p_damage_kind: String = "physical") -> void:
	target = p_target
	dmg = p_dmg
	splash = p_splash
	slow = p_slow
	_color = color
	source_key = p_source_key
	damage_kind = p_damage_kind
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
		_apply_to_enemy(target)
	if splash > 0.0:
		for e in get_tree().get_nodes_in_group("enemies"):
			if e == target or not is_instance_valid(e) or e.get("alive") == false:
				continue
			if e.global_position.distance_to(global_position) <= splash:
				_apply_to_enemy(e)
	queue_free()

## Damages one monster and credits the shooting unit's round stats with the
## effective damage dealt (overkill is not counted) plus the kill if it died.
func _apply_to_enemy(e) -> void:
	var before: float = float(e.hp)
	e.take_damage(dmg, slow, slow_time)
	var after: float = maxf(float(e.hp), 0.0)
	var dealt: float = maxf(before - after, 0.0)
	var killed: bool = e.get("alive") == false
	if source_key == 0 or (dealt <= 0.0 and not killed):
		return
	var host := get_parent()
	if host != null and host.has_method("record_unit_damage"):
		host.record_unit_damage(source_key, damage_kind, dealt, killed)
