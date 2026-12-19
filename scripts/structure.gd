extends Node2D
## One structure (wall / traps / totem). Visuals live in scenes/structure.tscn.
##
## - wall: blocks its hex like an at-home unit; monsters stop and hit it.
## - spikes: damages every monster that steps onto its hex (once per entry).
## - frost_trap: slows every monster while it stands on the hex (+short grace).
## - totem: passive +damage aura for units homed in the same row.
## Traps and the totem do not block monsters. Structures keep the hex's
## defensive bonus (defense_pct), same as units.

const TYPE_TINTS := {
	"wall": Color(1.0, 1.0, 1.0),
	"spikes": Color(1.0, 0.62, 0.5),
	"frost_trap": Color(0.58, 0.86, 1.0),
	"totem": Color(1.0, 0.9, 0.72),
}
const SPRITE_BASE_SCALE := 4.2
const FROST_GRACE := 0.35     # seconds the frost slow lingers after leaving the hex

var type := "wall"
var cx := 0
var cy := 0
@export var hp := 1.0
@export var max_hp := 1.0
@export var cd := 0.0

var is_structure := true
var alive := true
var blocks := false
var cell = null
var board = null
var hex_bonus: Dictionary = {}

var _inside: Dictionary = {}  # enemy instance ids currently on this hex
var _flash := 0.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hp_bar_bg: ColorRect = $HpBarBg
@onready var hp_bar: ColorRect = $HpBar
@onready var name_label: Label = $NameLabel

func _ready() -> void:
	var parent := get_parent()
	if parent != null and parent.has_method("get_bonuses"):
		cell = parent
		board = cell.get_parent()
	refresh()

func setup(p_type: String, p_cx: int, p_cy: int) -> void:
	type = p_type
	cx = p_cx
	cy = p_cy
	alive = true
	hex_bonus = {}
	cd = 0.0
	_inside = {}
	var d: Dictionary = Balance.STRUCTURES[type]
	max_hp = float(d["hp"])
	hp = max_hp
	blocks = bool(d.get("blocks", false))
	refresh()

func is_blocker() -> bool:
	return alive and blocks

## Extra attack multiplier this structure grants units in its row (0 for all
## but the War Totem).
func get_row_damage_bonus() -> float:
	if not alive or blocks:
		return 0.0
	return float(Balance.STRUCTURES[type].get("row_dmg_bonus", 0.0))

## Hex bonuses apply to structures too (NORMAL tiles give defense_pct).
func apply_hex_bonus(bonuses: Dictionary, fill_hp: bool = false) -> void:
	hex_bonus = bonuses.duplicate()
	max_hp = float(Balance.STRUCTURES[type]["hp"]) * (1.0 + float(hex_bonus.get("hp_pct", 0.0)))
	if fill_hp:
		hp = max_hp
	else:
		hp = minf(hp, max_hp)
	refresh()

func get_defense_pct() -> float:
	return float(hex_bonus.get("defense_pct", 0.0))

## Called by monsters blocked by a wall. Hex defense_pct reduces the hit.
func take_damage(amount: float) -> void:
	if not alive:
		return
	hp = maxf(0.0, hp - amount * (1.0 - get_defense_pct()))
	_flash = 0.07
	_update_tint()
	refresh()
	if hp <= 0.0:
		alive = false
		if is_instance_valid(cell):
			cell.is_occupied = false
		queue_free()

func refresh() -> void:
	if not is_node_ready():
		return
	var d: Dictionary = Balance.STRUCTURES[type]
	name_label.text = str(d["name"])
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(type):
		sprite.play(type)
	var hex_scale := 1.0
	if is_instance_valid(cell) and cell.get("hex_size") != null:
		hex_scale = clampf(float(cell.hex_size) / 74.0, 0.45, 1.0)
	sprite.scale = Vector2.ONE * float(d.get("sprite_scale", SPRITE_BASE_SCALE)) * hex_scale
	_update_tint()
	# Only blocking structures (walls) can be attacked, so only they show HP.
	var show_hp: bool = blocks or hp < max_hp
	hp_bar_bg.visible = show_hp
	hp_bar.visible = show_hp
	if show_hp:
		hp_bar.size.x = 56.0 * clampf(hp / max_hp, 0.0, 1.0)

func _update_tint() -> void:
	if not is_node_ready():
		return
	var tint: Color = TYPE_TINTS.get(type, Color.WHITE)
	if _flash > 0.0:
		tint = Color(1.8, 1.05, 1.0)
	sprite.modulate = tint

func _process(delta: float) -> void:
	if not alive:
		return
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			_update_tint()

	if cell == null or board == null:
		return
	var d: Dictionary = Balance.STRUCTURES[type]
	var has_dmg := float(d.get("trap_dmg", 0.0)) > 0.0
	var has_slow := float(d.get("trap_slow", 0.0)) > 0.0
	if not has_dmg and not has_slow:
		return

	var now: Dictionary = {}
	var triggered := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.get("alive") == false:
			continue
		if not _is_on_my_hex(e):
			continue
		var id: int = e.get_instance_id()
		now[id] = true
		var fresh: bool = not _inside.has(id)
		if fresh and has_dmg:
			e.take_damage(float(d["trap_dmg"]))
			triggered = true
		if has_slow:
			e.apply_slow(float(d["trap_slow"]), FROST_GRACE)
			if fresh:
				triggered = true
	_inside = now
	if triggered and _flash <= 0.0:
		_flash = 0.12
		_update_tint()

## True while the monster's current hex (nearest hex cell) is this trap's hex.
func _is_on_my_hex(e) -> bool:
	return board.world_to_hex(e.global_position) == cell.grid_position
