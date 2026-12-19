extends Node2D
## One monster. Visuals live in scenes/enemies/enemy.tscn.
##
## Movement:
## - Lane walking goes straight left along board.get_lane_y(lane_row) (the row's
##   centreline), NOT from hex centre to hex centre, so staggered columns do not
##   make the monster zigzag. It heads for the gate at the left end of its lane.
## - Ally units take priority: any living unit within Balance.enemy_aggro() of
##   the monster is chased (across lanes) and attacked in melee. A unit that
##   walks into melee reach is attacked immediately, even if the monster was
##   hitting a wall. The chase sticks to its target until the unit dies or gets
##   beyond Balance.enemy_leash(); after that the monster stays in whichever
##   lane it ended up in and keeps walking toward the gate from there (it never
##   walks back to the row it spawned in).
## - Blocking structures (walls) in the monster's current lane are attacked
##   when they stand between it and where it is going.
## - With no ally unit in aggro range it walks its lane and leaks to the base
##   if nothing stops it.

signal reached_base(enemy)

const STOP_INSIDE_REACH := 0.9   # stop at 90% of melee reach when chasing a unit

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
var path: Array = []          # HexCells from the frontline column to column 0
var path_index := 0
var state := "walk"           # "walk" (on lane or chasing a unit) or "attack"
var _blocker: Node = null     # current attack target: ally unit or blocking structure
var _target_unit: Node = null # ally unit we are aggro'd on
var _target_pos := Vector2.ZERO
var _lane_y := 0.0
var _exit_x := 0.0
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
	_target_unit = null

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
	_lane_y = board.get_lane_y(lane_row) if board.has_method("get_lane_y") else global_position.y
	_target_pos = global_position
	if not path.is_empty():
		var last_cell = path[path.size() - 1]
		_exit_x = last_cell.global_position.x - board.hex_size * 1.6
	else:
		_exit_x = global_position.x - 80.0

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

# ---------- Per-frame AI ----------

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

	var touched = _find_engaged_unit()

	if state == "attack":
		if not _is_valid_blocker():
			_cancel_attack()
		else:
			if not _is_unit(_blocker):
				# Ally units always take priority over a wall: leave the wall if
				# a unit walked into reach, or if there is a unit in aggro range
				# that we can reach without going through this same wall.
				var wanted = touched
				if wanted == null:
					wanted = _pick_unit_target()
					if wanted != null:
						var obstacle: Dictionary = _lane_obstacle_before(wanted.global_position.x, wanted)
						if not obstacle.is_empty() and obstacle["blocker"] == _blocker:
							wanted = null  # this wall is shielding it; keep hitting
				if wanted != null:
					_cancel_attack()
					return
			cd -= delta
			if cd <= 0.0:
				cd = attack_rate / maxf(_rage_speed(), 1.0)
				_blocker.take_damage(dmg * _rage_damage())
			return

	# A unit walked into melee reach: stop and hit it right away.
	if touched != null:
		_engage_blocker(touched)
		return

	_blocker = null
	_adopt_current_lane()

	# Prioritise ally units before walking on to the gate.
	var unit = _pick_unit_target()
	if unit != null:
		var obstacle: Dictionary = _lane_obstacle_before(unit.global_position.x, unit)
		if obstacle.is_empty():
			_chase(unit, delta)
		else:
			var blocker = obstacle["blocker"]
			var point := Vector2(minf(float(obstacle["stop_x"]), global_position.x), _lane_y)
			_blocker = blocker
			if _is_unit(blocker):
				_target_unit = blocker
			if _move_toward_point(point, delta):
				_engage_blocker(blocker)
		return

	_target_unit = null
	_follow_lane(delta)

## Walk straight along the lane centreline toward the gate. Stops at the right
## edge of the first at-home unit / wall in the lane and attacks it.
## Cells are ordered front -> gate. After a cross-lane chase the monster may
## already be past a blocker's edge; such a cell is ignored (it is behind us).
func _follow_lane(delta: float) -> void:
	_blocker = null
	var pos_x: float = global_position.x
	var point := Vector2(_exit_x, _lane_y)
	var blocker = null
	var at_exit := true
	var idx: int = path.size()
	for i in path.size():
		var cell = path[i]
		if float(cell.global_position.x) >= pos_x - 0.5:
			continue  # still ahead of us (to our right) or right under us
		idx = i
		var b = cell.get_blocker()
		if b != null:
			var stop_x: float = cell.global_position.x + cell.hex_size * 0.78
			if stop_x > pos_x + 0.05:
				continue  # this blocker's edge is already behind us (to our right)
			blocker = b
			point = Vector2(stop_x, _lane_y)
		else:
			point = Vector2(cell.global_position.x, _lane_y)
		at_exit = false
		break
	path_index = idx

	if not _move_toward_point(point, delta):
		return
	if blocker != null:
		_engage_blocker(blocker)
	elif at_exit:
		_leak()

## The lane row whose centreline is closest to the monster's current y.
func _nearest_lane_row() -> int:
	if board == null or not board.has_method("get_lane_y"):
		return lane_row
	var best_row: int = lane_row
	var best_d := INF
	for row in range(int(board.rows)):
		var d: float = absf(global_position.y - float(board.get_lane_y(row)))
		if d < best_d:
			best_d = d
			best_row = row
	return best_row

## Keep going in the lane where the fight ended instead of returning to the
## spawn row. Rebuilds the lane path so walls / home units in the new lane
## still block correctly.
func _adopt_current_lane() -> void:
	if board == null or not board.has_method("get_lane_y"):
		return
	var row := _nearest_lane_row()
	if row != lane_row:
		lane_row = row
		_build_path()

## Straight-line chase after an ally unit; engages once inside melee reach.
func _chase(unit, delta: float) -> void:
	var diff: Vector2 = unit.global_position - global_position
	var d: float = diff.length()
	var reach: float = _reach()
	if d <= reach + 0.5:
		_engage_blocker(unit)
		return
	var step: float = speed * slow_f * delta
	var move: float = minf(step, maxf(d - reach * STOP_INSIDE_REACH, 0.0))
	if move > 0.0 and d > 0.001:
		global_position += diff / d * move

## Moves straight to `point` at current speed. Returns true on arrival.
func _move_toward_point(point: Vector2, delta: float) -> bool:
	var dist: float = global_position.distance_to(point)
	var step: float = speed * slow_f * delta
	if dist <= maxf(step, 0.01):
		global_position = point
		return true
	global_position = global_position.move_toward(point, step)
	return false

# ---------- Targeting ----------

## Nearest living ally unit within melee reach (null if none).
func _find_engaged_unit():
	if board == null or not board.has_method("get_units"):
		return null
	var reach: float = _reach()
	var best = null
	var best_d := reach * reach
	for u in board.get_units():
		if not _is_living_unit(u):
			continue
		var d: float = global_position.distance_squared_to(u.global_position)
		if d <= best_d:
			best_d = d
			best = u
	return best

## Keeps the current aggro target while it is alive and within leash; otherwise
## picks the nearest living ally unit within aggro range (null if none).
func _pick_unit_target():
	if not is_instance_valid(board) or not board.has_method("get_units"):
		return null
	var hex_step: float = _hex_step()
	var aggro: float = Balance.enemy_aggro(hex_step)
	var leash: float = Balance.enemy_leash(hex_step)
	if _is_living_unit(_target_unit):
		if global_position.distance_to(_target_unit.global_position) <= leash:
			return _target_unit
	_target_unit = null

	var best = null
	var best_d: float = aggro
	for u in board.get_units():
		if not _is_living_unit(u):
			continue
		var d: float = global_position.distance_to(u.global_position)
		if d <= best_d:
			best_d = d
			best = u
	return best

## First lane cell ahead of us (between us and target_x) that holds a blocker
## (wall, or an at-home unit other than the unit being chased).
## Returns {} when the way is clear, else {"blocker": node, "stop_x": float}.
func _lane_obstacle_before(target_x: float, ignore_unit = null) -> Dictionary:
	for cell in path:
		var stop_x: float = cell.global_position.x + cell.hex_size * 0.78
		if global_position.x < stop_x - 1.0:
			continue  # this cell is already behind us (to our right)
		if target_x >= stop_x:
			continue  # our target is on the near side of this cell
		var blocker = cell.get_blocker()
		if blocker != null and blocker != ignore_unit:
			return {"blocker": blocker, "stop_x": stop_x}
	return {}

func _engage_blocker(blocker) -> void:
	if blocker == null or not is_instance_valid(blocker):
		return
	if blocker.get("alive") == false:
		return
	_blocker = blocker
	if _is_unit(blocker):
		_target_unit = blocker
	state = "attack"
	cd = minf(cd, 0.35)

func _cancel_attack() -> void:
	_blocker = null
	state = "walk"

func _is_valid_blocker() -> bool:
	if _blocker == null or not is_instance_valid(_blocker) or not _blocker.is_inside_tree():
		return false
	if _blocker.get("alive") == false:
		return false
	if _is_unit(_blocker):
		# A unit that somehow got out of reach is chased again, not hit from afar.
		return global_position.distance_to(_blocker.global_position) <= _reach() * 1.6
	return true

func _is_unit(node) -> bool:
	return node != null and is_instance_valid(node) and node.has_method("get_attack")

func _is_living_unit(u) -> bool:
	return u != null and is_instance_valid(u) and u.has_method("get_attack") and u.get("alive") != false

func _hex_step() -> float:
	if board != null and board.has_method("get_hex_step"):
		return board.get_hex_step()
	return 73.0

func _reach() -> float:
	return Balance.enemy_reach(radius)

## Overtime rage (main.gd pushes it to the board): both sides hit harder and
## attack faster every second of overtime.
func _rage_damage() -> float:
	if board != null:
		var mult = board.get("rage_damage_mult")
		if mult != null:
			return float(mult)
	return 1.0

func _rage_speed() -> float:
	if board != null:
		var mult = board.get("rage_speed_mult")
		if mult != null:
			return float(mult)
	return 1.0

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

# ---------- Damage / status ----------

## Slows the monster without damaging it (frost trap).
func apply_slow(slow_amount: float, slow_time: float) -> void:
	if not alive or slow_amount <= 0.0 or slow_time <= 0.0:
		return
	slow_f = minf(slow_f, 1.0 - slow_amount)
	slow_t = maxf(slow_t, slow_time)

func take_damage(amount: float, slow_amount: float = 0.0, slow_time: float = 0.0) -> void:
	if not alive:
		return
	if slow_amount > 0.0 and slow_time > 0.0:
		apply_slow(slow_amount, slow_time)
	if amount <= 0.0:
		return
	hp -= amount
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
