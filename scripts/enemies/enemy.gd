extends Node2D
## One monster. Visuals live in scenes/enemies/enemy.tscn.
## It walks its lane through the hex board (right -> left), stops to attack
## the first unit still at home blocking its path, and also stops to fight any
## unit that advances into melee reach. Leaks to the base if nothing stops it.

signal reached_base(enemy)

@export var hp := 1.0
@export var max_hp := 1.0
@export var speed := 70.0
@export var dmg := 6.0
@export var attack_rate := 1.2
@export var radius := 17.0

var type := "slime"
var boss := false
var elite := false
var alive := true
var slow_t := 0.0
var slow_f := 1.0
var cd := 0.0

var board: Node2D
var lane_row := 0
var path: Array = []        # HexCells from the frontline column to column 0
var path_index := 0
var state := "walk"         # "walk" or "attack"
var _blocker: Node = null
var _target_pos := Vector2.ZERO
var _exit_pos := Vector2.ZERO
var _configured := false
var _flash := 0.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hp_bar: ColorRect = $HpBar
@onready var hp_bar_bg: ColorRect = $HpBarBg

func _ready() -> void:
	add_to_group("enemies")

## Call after add_child() and after setting global_position.
func setup(p_type: String, p_board: Node2D, p_row: int, p_hp: float, p_elite: bool = false, p_boss: bool = false) -> void:
	var data: Dictionary = Balance.ENEMIES[p_type]
	type = p_type
	board = p_board
	lane_row = p_row
	elite = p_elite
	boss = p_boss

	var scale_mult := 1.7 if boss else (1.2 if elite else 1.0)

	max_hp = p_hp
	hp = p_hp
	speed = float(data["speed"])
	dmg = float(data["dmg"])
	attack_rate = float(data["rate"])
	radius = float(data["radius"]) * scale_mult
	slow_t = 0.0
	slow_f = 1.0
	cd = 0.3
	alive = true
	state = "walk"
	_blocker = null

	_build_path()
	_configured = true
	refresh()

func _build_path() -> void:
	path.clear()
	for col in range(board.columns - 1, -1, -1):
		var cell = board.get_cell(col, lane_row)
		if cell != null:
			path.append(cell)
	path_index = 0
	_target_pos = global_position
	if not path.is_empty():
		var last_cell = path[path.size() - 1]
		_exit_pos = last_cell.global_position + Vector2(-board.hex_size * 1.6, 0.0)

func refresh() -> void:
	if not is_node_ready():
		return
	var data: Dictionary = Balance.ENEMIES[type]
	var scale_mult := 1.7 if boss else (1.2 if elite else 1.0)
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(type):
		sprite.play(type)
	sprite.scale = Vector2.ONE * float(data["scale"]) * scale_mult

	var bar_w := radius * 2.0
	var bar_y := -(8.0 * sprite.scale.y + 12.0)
	hp_bar_bg.position = Vector2(-bar_w * 0.5, bar_y)
	hp_bar_bg.size = Vector2(bar_w, 6.0)
	hp_bar.position = Vector2(-bar_w * 0.5, bar_y)
	hp_bar.size = Vector2(bar_w * clampf(hp / max_hp, 0.0, 1.0), 6.0)

func _process(delta: float) -> void:
	if not _configured or not alive:
		return

	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			sprite.modulate = Color.WHITE

	if slow_t > 0.0:
		slow_t -= delta
		if slow_t <= 0.0:
			slow_f = 1.0

	if state == "attack":
		if not _is_valid_blocker():
			_blocker = null
			state = "walk"
		else:
			cd -= delta
			if cd <= 0.0:
				cd = attack_rate
				_blocker.take_damage(dmg)
			return

	# A unit that advanced right up to us stops us where we stand.
	var reached = _find_engaged_unit()
	if reached != null:
		_blocker = reached
		state = "attack"
		cd = minf(cd, 0.35)
		return

	_update_target()
	global_position = global_position.move_toward(_target_pos, speed * slow_f * delta)
	if global_position.distance_to(_target_pos) <= 0.01:
		if _blocker != null:
			state = "attack"
			cd = minf(cd, 0.35)
		elif path_index >= path.size():
			_leak()

func _update_target() -> void:
	while path_index < path.size():
		var cell = path[path_index]
		var center: Vector2 = cell.global_position
		var blocker = cell.get_blocker()
		if blocker != null:
			_blocker = blocker
			# Stop at the right edge of the occupied hex (we travel right -> left).
			# If already past that point, stop right here instead of walking back.
			var stop_x: float = center.x + cell.hex_size * 0.78
			_target_pos = Vector2(minf(stop_x, global_position.x), center.y)
			return
		_blocker = null
		if global_position.distance_to(center) > 2.0:
			_target_pos = center
			return
		path_index += 1
	_blocker = null
	_target_pos = _exit_pos

func _is_valid_blocker() -> bool:
	return is_instance_valid(_blocker) and _blocker.is_inside_tree() and _blocker.get("alive") != false

## Nearest living unit within melee reach of this monster (null if none).
func _find_engaged_unit():
	if board == null or not board.has_method("get_units"):
		return null
	var reach: float = Balance.enemy_reach(radius)
	var best = null
	var best_d := reach * reach
	for u in board.get_units():
		if not is_instance_valid(u) or u.get("alive") == false:
			continue
		var d: float = global_position.distance_squared_to(u.global_position)
		if d <= best_d:
			best_d = d
			best = u
	return best

## Used by units to check hex range. Enemies still off the board count as
## virtual columns to the right of the frontline.
func get_grid_pos() -> Vector2i:
	if board == null:
		return Vector2i.ZERO
	var front = board.get_cell(board.columns - 1, lane_row)
	if front != null and global_position.x > front.global_position.x:
		var step: float = maxf(board.get_horizontal_step(), 1.0)
		var extra := int(round((global_position.x - front.global_position.x) / step))
		return Vector2i(board.columns - 1 + maxi(extra, 0), lane_row)
	return board.world_to_hex(global_position)

func take_damage(amount: float, slow_amount: float = 0.0, slow_time: float = 0.0) -> void:
	if not alive:
		return
	hp -= amount
	if slow_amount > 0.0 and slow_time > 0.0:
		slow_f = minf(slow_f, 1.0 - slow_amount)
		slow_t = maxf(slow_t, slow_time)
	_flash = 0.07
	sprite.modulate = Color(1.7, 0.75, 0.75)
	if hp <= 0.0:
		alive = false
		remove_from_group("enemies")
		queue_free()
	else:
		refresh()

func _leak() -> void:
	if not alive:
		return
	alive = false
	remove_from_group("enemies")
	reached_base.emit(self)
	queue_free()
