extends Node2D
## Manager: waves, gold, base HP and combat rules.
## Units live on HexBoard cells; monsters and shots are spawned from here.

const ENEMY_SCENE = preload("res://scenes/enemies/enemy.tscn")
const SHOT_SCENE = preload("res://scenes/shot.tscn")

const FIRST_WAVE_DELAY := 6.0   # seconds to place units before wave 1
const INTERMISSION := 5.0       # seconds between waves
const SPAWN_DISTANCE := 760.0   # px right of the frontline cell where monsters spawn
const SHOT_COLORS := {
	"blade": Color(0.82, 0.9, 1.0),
	"fire": Color(1.0, 0.56, 0.18),
	"frost": Color(0.5, 0.86, 1.0),
}

@onready var board = $HexBoard
@onready var unit_bar = $UI/UnitBar
@onready var relics_label: Label = $UI/RelicsLabel
@onready var stats_label: Label = $UI/StatsLabel
@onready var msg_label: Label = $UI/MsgLabel

var gold := 0
var base_hp := 0
var wave := 0
var wave_active := false
var intermission := 0.0
var spawn_queue: Array = []     # [{type, elite, boss}, ...]
var spawn_timer := 0.0
var spawn_interval := 1.0
var enemies: Array = []
var game_over := false
var _flash_text := ""
var _flash_t := 0.0

func _ready() -> void:
	gold = int(Balance.BALANCE["start_gold"])
	base_hp = int(Balance.BALANCE["base_hp"])
	intermission = FIRST_WAVE_DELAY
	board.unit_placed.connect(_on_unit_placed)
	board.structure_placed.connect(_on_structure_placed)
	unit_bar.card_selected.connect(_on_card_selected)
	relics_label.text = "Relics: none"
	_update_hud()

# ---------- Shop / placement ----------

func _card_data(type_name: String) -> Dictionary:
	if Balance.UNITS.has(type_name):
		return Balance.UNITS[type_name]
	if Balance.STRUCTURES.has(type_name):
		return Balance.STRUCTURES[type_name]
	return {}

func _on_card_selected(type_name: String) -> void:
	if type_name == "":
		return
	if game_over:
		board.cancel_placement()
		return
	var data: Dictionary = _card_data(type_name)
	if data.is_empty():
		board.cancel_placement()
		return
	var cost := int(data["cost"])
	if cost > gold:
		board.cancel_placement()
		_flash("Not enough gold for %s (%dg)" % [data["name"], cost])

func _on_unit_placed(type_name: String) -> void:
	var data: Dictionary = Balance.UNITS[type_name]
	gold = maxi(0, gold - int(data["cost"]))

func _on_structure_placed(type_name: String) -> void:
	var data: Dictionary = Balance.STRUCTURES[type_name]
	gold = maxi(0, gold - int(data["cost"]))

# ---------- Waves ----------

func _update_wave(delta: float) -> void:
	if not wave_active:
		intermission -= delta
		if intermission <= 0.0:
			_start_wave()
		return

	if not spawn_queue.is_empty():
		spawn_timer -= delta
		if spawn_timer <= 0.0:
			_spawn_next()
			spawn_timer = spawn_interval

	if spawn_queue.is_empty() and enemies.is_empty():
		_finish_wave()

func _start_wave() -> void:
	wave += 1
	wave_active = true
	_build_wave(wave)
	spawn_timer = 0.5
	spawn_interval = maxf(0.55, 1.05 - wave * 0.03)
	_flash("Wave %d incoming!" % wave, 1.5)

func _build_wave(round_num: int) -> void:
	spawn_queue.clear()
	var count := 4 + round_num + int(round_num / 3.0)
	var pool: Array = ["slime"]
	if round_num >= 2:
		pool.append("goblin")
	if round_num >= 3:
		pool.append("imp")
	if round_num >= 4:
		pool.append("spider")
	if round_num >= 5:
		pool.append("ghost")
	if round_num >= 6:
		pool.append("ogre")
	for i in count:
		spawn_queue.append({"type": pool[randi() % pool.size()], "elite": false, "boss": false})
	if round_num % 3 == 0 and not spawn_queue.is_empty():
		spawn_queue[int(spawn_queue.size() / 2.0)]["elite"] = true
	if round_num % 5 == 0 and not spawn_queue.is_empty():
		spawn_queue[spawn_queue.size() - 1]["type"] = "ogre"
		spawn_queue[spawn_queue.size() - 1]["boss"] = true

func _enemy_max_hp(type_name: String, is_elite: bool, is_boss: bool) -> float:
	var b: Dictionary = Balance.BALANCE
	var hp_value := float(b["enemy_hp_base"]) + float(b["enemy_hp_per_round"]) * float(wave - 1)
	hp_value *= pow(float(b["enemy_hp_growth"]), wave - 1)
	var mult := float(Balance.ENEMIES[type_name].get("hp_mult", 1.0))
	if is_boss:
		mult = float(b["boss_hp_mult"])
	elif is_elite:
		mult *= float(b["elite_hp_mult"])
	return hp_value * mult

func _spawn_next() -> void:
	if spawn_queue.is_empty():
		return
	var entry: Dictionary = spawn_queue.pop_front()
	var type_name: String = str(entry["type"])
	var is_elite: bool = bool(entry["elite"])
	var is_boss: bool = bool(entry["boss"])

	var row: int = randi() % int(board.rows)
	var front = board.get_cell(board.columns - 1, row)
	if front == null:
		return

	var enemy = ENEMY_SCENE.instantiate()
	add_child(enemy)
	# Spawn on the straight lane centreline so the walk into the board is level.
	enemy.global_position = Vector2(front.global_position.x + SPAWN_DISTANCE, board.get_lane_y(row))
	enemy.setup(type_name, board, row, _enemy_max_hp(type_name, is_elite, is_boss), is_elite, is_boss)
	enemy.reached_base.connect(_on_enemy_reached_base)
	enemies.append(enemy)

func _on_enemy_reached_base(enemy) -> void:
	if game_over:
		return
	var leak := int(round(enemy.dmg))
	base_hp = maxi(0, base_hp - leak)
	_flash("Monster reached the base! -%d HP" % leak, 1.5)
	if base_hp <= 0:
		_game_over()

func _game_over() -> void:
	game_over = true
	wave_active = false
	spawn_queue.clear()
	board.cancel_placement()
	# Freeze the battlefield so nothing keeps walking behind the message.
	for e in enemies:
		if is_instance_valid(e):
			e.set_process(false)
	for u in board.get_units():
		u.set_process(false)

func _finish_wave() -> void:
	wave_active = false
	var b: Dictionary = Balance.BALANCE
	var reward := int(b["round_bonus_base"]) + (wave - 1) * int(b["round_bonus_per_round"])
	gold += reward
	intermission = INTERMISSION
	var heal_frac := float(b.get("heal_between_rounds", 0.0))
	if heal_frac > 0.0:
		for u in board.get_units():
			u.heal(u.max_hp * heal_frac)
	_flash("Wave %d cleared! +%dg" % [wave, reward], 2.5)

func _prune_enemies() -> void:
	var alive_list: Array = []
	for e in enemies:
		if is_instance_valid(e) and e.alive:
			alive_list.append(e)
	enemies = alive_list

# ---------- Combat ----------

func _update_combat(delta: float) -> void:
	var units: Array = board.get_units()
	if units.is_empty():
		return
	var hex_step: float = board.get_hex_step()
	for u in units:
		u.cd -= delta
		if u.cd > 0.0:
			continue
		var data: Dictionary = Balance.UNITS[u.type]
		var range_px: float = float(data.get("range_hex", 1)) * hex_step
		var rate := float(data["rate"])

		if float(data.get("heal", 0.0)) > 0.0:
			var patient = _find_heal_target(u, range_px, units)
			if patient != null:
				patient.heal(float(data["heal"]))
				u.cd = rate
			continue

		var target = _find_target(u, range_px)
		if target == null:
			continue
		u.cd = rate
		_fire(u, data, target)

## Nearest monster inside attack range (px). Units move in unit.gd; this only
## decides who gets shot from where the unit currently stands.
func _find_target(unit, range_px: float):
	var best = null
	var best_score := INF
	var limit: float = range_px + 1.0
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var d: float = unit.global_position.distance_to(e.global_position)
		if d > limit:
			continue
		# Nearest first; ties go to the monster closest to the base.
		var score: float = float(d) * 1000.0 + float(e.global_position.x) * 0.001
		if score < best_score:
			best_score = score
			best = e
	return best

## Lowest-HP living ally other than the healer itself. The healer cannot heal
## itself, otherwise a lone healer out-heals a single weak monster forever
## (an endless wave stalemate).
func _find_heal_target(unit, range_px: float, units: Array):
	var best = null
	var best_ratio := 0.999
	var limit: float = range_px + 1.0
	for other in units:
		if other == unit or not other.alive:
			continue
		var d: float = unit.global_position.distance_to(other.global_position)
		if d > limit:
			continue
		var ratio: float = other.hp / other.max_hp if other.max_hp > 0.0 else 1.0
		if ratio < best_ratio:
			best_ratio = ratio
			best = other
	return best

func _fire(unit, data: Dictionary, target) -> void:
	var shot = SHOT_SCENE.instantiate()
	add_child(shot)
	shot.global_position = unit.global_position + Vector2(0.0, -10.0)
	var tag: String = str(data.get("tag", "blade"))
	var color: Color = SHOT_COLORS.get(tag, Color.WHITE)
	var splash_px: float = float(data.get("splash_hex", 0.0)) * float(board.hex_size) * 2.0
	shot.setup(target, unit.get_attack(), splash_px, float(data.get("slow", 0.0)), color)

# ---------- HUD / loop ----------

func _flash(text: String, time: float = 2.0) -> void:
	_flash_text = text
	_flash_t = time
	_update_hud(0.0)  # show immediately, not one frame late

func _update_hud(delta: float = 0.0) -> void:
	stats_label.text = "Wave %d   Gold %d   Base %d" % [wave, gold, base_hp]
	if game_over:
		msg_label.text = "GAME OVER — press R to restart"
		return
	if _flash_t > 0.0:
		_flash_t -= delta
		msg_label.text = _flash_text
		return
	if not wave_active:
		msg_label.text = "Wave %d starts in %ds — place your units!" % [wave + 1, int(ceil(maxf(intermission, 0.0)))]
	else:
		msg_label.text = "Wave %d — %d enemies left" % [wave, spawn_queue.size() + enemies.size()]

func _process(delta: float) -> void:
	_prune_enemies()
	if not game_over:
		_update_wave(delta)
		_update_combat(delta)
	_update_hud(delta)

func _unhandled_input(event: InputEvent) -> void:
	if not game_over:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_R:
		get_tree().reload_current_scene()
