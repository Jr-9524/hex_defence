extends Node2D
## One placed unit. Visuals live in scenes/units/unit.tscn.
##
## A unit stays a child of the hex it was placed on (so the hex stays owned and
## the unit keeps its hex bonuses everywhere). While monsters are on the field
## it advances toward the nearest one until within attack range, then holds and
## lets main.gd fire. Melee units (range_hex 1) walk right into contact. With no
## monsters left it hurries back to its home hex.

const SPRITE_BASE_Y := -4.0
const ALLY_SPACING := 32.0   # px, units keep this much room from each other
const TIER_SCALE_STEP := 0.12  # visual size +12% per merge tier...
const TIER_SCALE_MAX := 0.60   # ...capped at +60% so high tiers still fit a hex

var type := "archer"
var unit_type := "physical"  # physical / magic / tank (from Balance.UNITS["type"])
var cx := 0
var cy := 0
@export var lvl := 1          # tier: 1 = base, +1 per merge of two identical same-tier units
@export var hp := 1.0
@export var max_hp := 1.0
@export var cd := 0.0

var base_max_hp := 1.0
var hex_bonus: Dictionary = {}
var alive := true

var cell = null                 # hex this unit was placed on (home)
var board = null                # HexBoard that owns the cells
var home_pos := Vector2.ZERO     # global position of the home hex
var at_home := true              # on home hex -> blocks monsters walking that lane
var speed := 60.0
var range_hex := 1
var can_advance := true
var base_scale := Vector2.ONE   # node scale before merge-tier growth (set in setup)

var _moving := false
var _bob_t := 0.0
var _stats_host = null   # main.gd, for round damage-taken tracking

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hp_bar: ColorRect = $HpBar
@onready var info_label: Label = $InfoLabel

func _ready() -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(Vector2(cos(a), sin(a)) * 29.0)
	$BaseCircle.polygon = pts
	z_index = 5
	var parent := get_parent()
	if parent != null and parent.has_method("get_bonuses"):
		cell = parent
		home_pos = cell.global_position
		board = cell.get_parent()
		if board != null:
			var host = board.get_parent()
			if host != null and host.has_method("record_unit_damage_taken"):
				_stats_host = host
	refresh()

func setup(p_type: String, p_cx: int, p_cy: int, p_lvl: int, p_max_hp: float) -> void:
	type = p_type
	cx = p_cx
	cy = p_cy
	lvl = p_lvl
	base_scale = scale
	base_max_hp = p_max_hp
	hex_bonus = {}
	max_hp = p_max_hp
	hp = max_hp
	var d: Dictionary = Balance.UNITS[type]
	speed = float(d.get("speed", 60.0))
	range_hex = int(d.get("range_hex", 1))
	can_advance = bool(d.get("advance", true)) and float(d.get("dmg", 0.0)) > 0.0
	refresh()

func refresh() -> void:
	if not is_node_ready():
		return
	var d: Dictionary = Balance.UNITS[type]
	unit_type = str(d.get("type", "normal"))
	_play_type_animation(type, int(d["tile"]))
	info_label.text = "Lv%d %s" % [lvl, d.tag]
	hp_bar.size.x = 56.0 * clampf(hp / max_hp, 0.0, 1.0)

# ---------- Movement ----------

func _process(delta: float) -> void:
	if not alive:
		return
	_tick_movement(delta)
	if not at_home:
		_separate_from_allies(delta)
	_apply_bob(delta)

func _tick_movement(delta: float) -> void:
	if not can_advance:
		_moving = false
		return

	var target = _nearest_enemy()
	if target == null:
		_return_home(delta)
		return

	var target_pos: Vector2 = target.global_position
	var dist: float = global_position.distance_to(target_pos)
	var stop_at: float = _stop_distance(target)
	if dist <= stop_at + 0.5:
		# Close enough: hold position, main.gd handles the attacking.
		_moving = false
		return

	var step: float = minf(speed * delta, dist - stop_at)
	if step <= 0.0:
		_moving = false
		return
	global_position += (target_pos - global_position) / dist * step
	at_home = false
	_moving = true

func _nearest_enemy():
	var best = null
	var best_d := INF
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.get("alive") == false:
			continue
		var d: float = global_position.distance_squared_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best

func _range_px() -> float:
	var hex_step := 73.0
	if is_instance_valid(board) and board.has_method("get_hex_step"):
		hex_step = board.get_hex_step()
	return float(range_hex) * hex_step

## Ranged units stop at attack range; melee units walk into contact.
func _stop_distance(target) -> float:
	if range_hex > 1:
		return _range_px()
	var enemy_radius: float = float(target.get("radius")) if target != null else 17.0
	return Balance.melee_stop_distance(enemy_radius)

## With no monsters left the unit snaps straight back to its home hex instead
## of walking back across the board.
func _return_home(_delta: float = 0.0) -> void:
	if at_home:
		_moving = false
		return
	global_position = home_pos
	at_home = true
	_moving = false

## Light push so units heading for the same monster stand next to each other
## instead of stacking on the exact same spot. Only applies away from home.
func _separate_from_allies(delta: float) -> void:
	if not is_instance_valid(board) or not board.has_method("get_units"):
		return
	var push := Vector2.ZERO
	for other in board.get_units():
		if other == self or not is_instance_valid(other) or other.get("alive") == false:
			continue
		var diff: Vector2 = global_position - other.global_position
		var d: float = diff.length()
		if d >= ALLY_SPACING:
			continue
		if d < 0.01:
			# Exactly stacked: split along the axis of this unit's instance id.
			var sign_y: float = 1.0 if (get_instance_id() & 1) == 0 else -1.0
			push += Vector2(0.0, sign_y * ALLY_SPACING * 0.25)
		else:
			push += diff / d * (ALLY_SPACING - d) * 0.5
	if push == Vector2.ZERO:
		return
	var max_push: float = maxf(speed, 60.0) * delta * 1.5
	global_position += push.limit_length(max_push)

func _apply_bob(delta: float) -> void:
	if not is_instance_valid(sprite):
		return
	if _moving:
		_bob_t += delta * 13.0
		sprite.position.y = SPRITE_BASE_Y - absf(sin(_bob_t)) * 2.5
	else:
		_bob_t = 0.0
		sprite.position.y = SPRITE_BASE_Y

# ---------- Hex bonuses / stats ----------

## Applied by the hex cell the unit stands on. `fill_hp` is true on placement.
func apply_hex_bonus(bonuses: Dictionary, fill_hp: bool = false) -> void:
	hex_bonus = bonuses.duplicate()
	_recompute_max_hp(fill_hp)
	refresh()

func strip_hex_bonus() -> void:
	hex_bonus = {}
	_recompute_max_hp(false)
	refresh()

func _recompute_max_hp(fill_hp: bool) -> void:
	max_hp = base_max_hp * (1.0 + float(hex_bonus.get("hp_pct", 0.0)))
	if fill_hp:
		hp = max_hp
	else:
		hp = minf(hp, max_hp)

func get_attack_mult() -> float:
	var mult := 1.0 + float(hex_bonus.get("attack_pct", 0.0))
	# War Totem structures add damage to every unit homed in the same row.
	if is_instance_valid(board) and board.has_method("get_row_damage_bonus"):
		mult += board.get_row_damage_bonus(cy)
	return mult

## A unit blocks its lane hex only while standing on it (at home).
func is_blocker() -> bool:
	return alive and at_home

func get_defense_pct() -> float:
	return float(hex_bonus.get("defense_pct", 0.0))

## Merge tier multiplier: Lv1 = x1, each tier above multiplies HP, damage and
## healing by Balance.BALANCE["merge_tier_mult"].
func get_tier_mult() -> float:
	return pow(float(Balance.BALANCE.get("merge_tier_mult", 1.75)), float(maxi(lvl - 1, 0)))

func get_attack() -> float:
	var d: Dictionary = Balance.UNITS[type]
	return float(d.get("dmg", 0.0)) * get_tier_mult() * get_attack_mult() * _rage_damage()

## Healing per cast before overtime rage (main.gd multiplies by the rage mult).
func get_heal() -> float:
	var d: Dictionary = Balance.UNITS[type]
	return float(d.get("heal", 0.0)) * get_tier_mult()

## Upgrades this unit to `new_lvl` (merge result): full new-tier HP, stronger
## damage/heal via get_tier_mult(), and a slightly larger sprite.
func promote_tier(new_lvl: int) -> void:
	lvl = maxi(new_lvl, 1)
	var d: Dictionary = Balance.UNITS[type]
	set_max_hp(float(d.get("hp", base_max_hp)) * get_tier_mult(), true)
	var grow: float = minf(TIER_SCALE_STEP * float(lvl - 1), TIER_SCALE_MAX)
	scale = base_scale * (1.0 + grow)
	refresh()

## Overtime rage (main.gd pushes it to the board): both sides hit harder.
func _rage_damage() -> float:
	if is_instance_valid(board):
		var mult = board.get("rage_damage_mult")
		if mult != null:
			return float(mult)
	return 1.0

## Called by monsters that are fighting this unit. Hex "defense_pct" reduces it.
func take_damage(amount: float) -> void:
	if not alive:
		return
	var before: float = hp
	hp = maxf(0.0, hp - amount * (1.0 - get_defense_pct()))
	var lost: float = before - hp
	if lost > 0.0 and _stats_host != null and is_instance_valid(_stats_host):
		_stats_host.record_unit_damage_taken(get_instance_id(), lost)
	refresh()
	if hp <= 0.0:
		alive = false
		at_home = false
		if is_instance_valid(cell):
			cell.is_occupied = false
		queue_free()

func heal(amount: float) -> void:
	if not alive:
		return
	hp = minf(max_hp, hp + amount)
	refresh()

## The scene ships with a single "Soldier" frame. Build a one-frame animation
## for the requested type from the tiny_dungeon sheet using Balance's tile index.
const SHEET_TILE := 16
const SHEET_COLUMNS := 12

var _sheet: Texture2D

func _play_type_animation(anim: String, tile: int) -> void:
	var frames := sprite.sprite_frames
	if frames == null:
		return

	if not frames.has_animation(anim):
		if _sheet == null:
			var names := frames.get_animation_names()
			if names.is_empty():
				return
			var base := frames.get_frame_texture(names[0], 0)
			if base is AtlasTexture:
				_sheet = (base as AtlasTexture).atlas
		if _sheet == null:
			return

		var atlas := AtlasTexture.new()
		atlas.atlas = _sheet
		atlas.region = Rect2(
			float(tile % SHEET_COLUMNS) * SHEET_TILE,
			float(tile / SHEET_COLUMNS) * SHEET_TILE,
			SHEET_TILE,
			SHEET_TILE
		)

		frames.add_animation(anim)
		frames.set_animation_speed(anim, 5.0)
		frames.add_frame(anim, atlas)

	sprite.play(anim)

func set_max_hp(p_max_hp: float, heal_full: bool) -> void:
	base_max_hp = p_max_hp
	_recompute_max_hp(heal_full)
	refresh()
