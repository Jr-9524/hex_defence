extends Node2D
## Manager: waves, gold, base HP and combat rules.
## Units live on HexBoard cells; monsters and shots are spawned from here.

const ENEMY_SCENE = preload("res://scenes/enemies/enemy.tscn")
const SHOT_SCENE = preload("res://scenes/shot.tscn")
const ROUND_STATS_SCRIPT = preload("res://scripts/ui/round_stats.gd")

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
@onready var start_button: Button = $UI/StartWaveButton

var gold := 0
var base_hp := 0
var wave := 0
var wave_active := false     # false = preparing; the next wave starts only when the player presses Start Wave
var spawn_queue: Array = []     # [{type, elite, boss}, ...]
var spawn_timer := 0.0
var spawn_interval := 1.0
var enemies: Array = []
var game_over := false
var wave_elapsed := 0.0      # seconds the current wave has been running
var overtime := false        # wave has passed overtime_start_sec and both sides rage
var rage_steps := 0          # full seconds of overtime (each step adds a rage tick)
var _flash_text := ""
var _flash_t := 0.0
var round_stats = null        # right-side Round N stats panel (round_stats.gd)
var _unit_stats: Dictionary = {}  # unit instance id -> current round stat entry

func _ready() -> void:
	gold = int(Balance.BALANCE["start_gold"])
	base_hp = int(Balance.BALANCE["base_hp"])
	board.unit_placed.connect(_on_unit_placed)
	board.structure_placed.connect(_on_structure_placed)
	board.unit_relocated.connect(_on_unit_relocated)
	board.units_merged.connect(_on_units_merged)
	unit_bar.card_selected.connect(_on_card_selected)
	relics_label.text = "Relics: none"
	round_stats = ROUND_STATS_SCRIPT.new()
	round_stats.name = "RoundStats"
	$UI.add_child(round_stats)
	# StartWaveButton lives in scenes/main.tscn (UI/StartWaveButton); its
	# `pressed` signal is wired to _on_start_wave_pressed in the scene.
	_reset_rage()
	_sync_start_button()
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
	_sync_unit_stats()

func _on_structure_placed(type_name: String) -> void:
	var data: Dictionary = Balance.STRUCTURES[type_name]
	gold = maxi(0, gold - int(data["cost"]))

# ---------- Waves ----------

func _update_wave(delta: float) -> void:
	if not wave_active:
		# Preparing: the next wave only starts when the player presses the
		# Start Wave button (no countdown, no auto-start).
		wave_elapsed = 0.0
		return

	wave_elapsed += delta
	_update_rage()

	if not spawn_queue.is_empty():
		spawn_timer -= delta
		if spawn_timer <= 0.0:
			_spawn_next()
			spawn_timer = spawn_interval

	if spawn_queue.is_empty() and enemies.is_empty():
		_finish_wave()

## Player pressed the bottom-right button: begin the next wave now.
func _on_start_wave_pressed() -> void:
	if wave_active or game_over:
		return
	_start_wave()

## Called whenever the wave state changes: the button is shown only while
## preparing (between waves / before wave 1), never mid-wave or after defeat.
func _sync_start_button() -> void:
	if start_button == null:
		return
	start_button.visible = not wave_active and not game_over
	start_button.text = "Start Wave %d" % (wave + 1)

func _start_wave() -> void:
	if wave_active or game_over:
		return
	_reset_rage()
	_reset_round_stats()
	if round_stats != null:
		round_stats.hide_summary()
	wave += 1
	wave_active = true
	_build_wave(wave)
	spawn_timer = 0.5
	spawn_interval = maxf(0.55, 1.05 - wave * 0.03)
	_sync_start_button()
	_flash("Wave %d incoming!" % wave, 1.5)

## Back to normal (no rage). Called when a wave starts, ends, or the run ends.
func _reset_rage() -> void:
	wave_elapsed = 0.0
	overtime = false
	rage_steps = 0
	if board != null:
		board.rage_damage_mult = 1.0
		board.rage_speed_mult = 1.0

## Overtime: once a wave has run overtime_start_sec, every full second past
## that adds one rage step. Both monsters and player units get the same
## additive damage and attack-speed multipliers from board.rage_*_mult.
func _update_rage() -> void:
	var start := float(Balance.BALANCE["overtime_start_sec"])
	var was_overtime := overtime
	var steps := 0
	if wave_active and wave_elapsed >= start:
		steps = int(floor(wave_elapsed - start)) + 1
	overtime = steps > 0
	rage_steps = steps
	board.rage_damage_mult = Balance.rage_damage_mult(steps)
	board.rage_speed_mult = Balance.rage_speed_mult(steps)
	if overtime and not was_overtime:
		_flash("OVERTIME! Both sides: +%d%% damage, +%d%% attack speed" % [
			roundi((board.rage_damage_mult - 1.0) * 100.0),
			roundi((board.rage_speed_mult - 1.0) * 100.0),
		], 2.0)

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
	_reset_rage()
	board.input_enabled = false
	board.cancel_drag()
	board.cancel_placement()
	# Freeze the battlefield so nothing keeps walking behind the message.
	for e in enemies:
		if is_instance_valid(e):
			e.set_process(false)
	for u in board.get_units():
		u.set_process(false)
	_sync_start_button()
	_show_round_summary()

func _finish_wave() -> void:
	wave_active = false
	_reset_rage()
	_sync_start_button()
	_show_round_summary()
	var b: Dictionary = Balance.BALANCE
	var reward := int(b["round_bonus_base"]) + (wave - 1) * int(b["round_bonus_per_round"])
	gold += reward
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
	var speed_mult: float = maxf(1.0, float(board.rage_speed_mult))
	var dmg_mult: float = maxf(1.0, float(board.rage_damage_mult))
	for u in units:
		u.cd -= delta
		if u.cd > 0.0:
			continue
		var data: Dictionary = Balance.UNITS[u.type]
		var range_px: float = float(data.get("range_hex", 1)) * hex_step
		var rate := float(data["rate"]) / speed_mult

		if float(data.get("heal", 0.0)) > 0.0:
			var patient = _find_heal_target(u, range_px, units)
			if patient != null:
				var before_heal: float = patient.hp
				patient.heal(u.get_heal() * dmg_mult)
				var healed: float = maxf(patient.hp - before_heal, 0.0)
				if healed > 0.0:
					record_unit_heal(u.get_instance_id(), healed)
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
	var damage_kind := "magic" if str(data.get("type", "physical")) == "magic" else "physical"
	shot.setup(target, unit.get_attack(), splash_px, float(data.get("slow", 0.0)), color, unit.get_instance_id(), damage_kind)

# ---------- Round stats ----------
# _unit_stats holds one entry per unit for the current round (dead units stay
# listed until the next round starts). The summary panel appears when a wave
# ends and on game over; the next wave resets everything.

func record_unit_damage(source_key: int, kind: String, amount: float, killed: bool) -> void:
	if amount <= 0.0 and not killed:
		return
	var entry = _unit_stats.get(source_key)
	if entry == null:
		return
	if kind == "magic":
		entry["magic"] = float(entry["magic"]) + maxf(amount, 0.0)
	else:
		entry["phys"] = float(entry["phys"]) + maxf(amount, 0.0)
	if killed:
		entry["kills"] = int(entry["kills"]) + 1

func record_unit_damage_taken(unit_key: int, amount: float) -> void:
	if amount <= 0.0:
		return
	var entry = _unit_stats.get(unit_key)
	if entry == null:
		return
	entry["taken"] = float(entry["taken"]) + amount

func record_unit_heal(source_key: int, amount: float) -> void:
	if amount <= 0.0:
		return
	var entry = _unit_stats.get(source_key)
	if entry == null:
		return
	entry["heal"] = float(entry["heal"]) + amount

func _register_unit_stats(unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	var key: int = unit.get_instance_id()
	if _unit_stats.has(key):
		return
	var type_name := str(unit.get("type"))
	var data: Dictionary = Balance.UNITS.get(type_name, {})
	var lvl_value := int(unit.get("lvl"))
	_unit_stats[key] = {
		"name": "Lv%d %s" % [lvl_value, str(data.get("name", type_name))],
		"col": int(unit.get("cx")),
		"row": int(unit.get("cy")),
		"kills": 0,
		"phys": 0.0,
		"magic": 0.0,
		"taken": 0.0,
		"heal": 0.0,
	}

func _sync_unit_stats() -> void:
	for u in board.get_units():
		_register_unit_stats(u)

func _stat_name(unit, type_name: String, lvl_value: int) -> String:
	var data: Dictionary = Balance.UNITS.get(type_name, {})
	return "Lv%d %s" % [lvl_value, str(data.get("name", type_name))]

## Drag-moved unit: its round-stats row follows it to the new home hex.
func _on_unit_relocated(unit, _from_cell, _to_cell) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	_register_unit_stats(unit)
	var entry = _unit_stats.get(unit.get_instance_id())
	if entry != null:
		entry["col"] = int(unit.get("cx"))
		entry["row"] = int(unit.get("cy"))

## Merge: the consumed unit's round stats are folded into the survivor, which
## is now one tier higher on the dropped-on hex.
func _on_units_merged(survivor, consumed_id: int, type_name: String, new_lvl: int) -> void:
	if survivor == null or not is_instance_valid(survivor):
		return
	_register_unit_stats(survivor)
	var entry = _unit_stats.get(survivor.get_instance_id())
	var consumed = _unit_stats.get(consumed_id)
	if entry != null:
		if consumed != null:
			entry["kills"] = int(entry["kills"]) + int(consumed["kills"])
			entry["phys"] = float(entry["phys"]) + float(consumed["phys"])
			entry["magic"] = float(entry["magic"]) + float(consumed["magic"])
			entry["taken"] = float(entry["taken"]) + float(consumed["taken"])
			entry["heal"] = float(entry["heal"]) + float(consumed["heal"])
		entry["name"] = _stat_name(survivor, type_name, new_lvl)
		entry["col"] = int(survivor.get("cx"))
		entry["row"] = int(survivor.get("cy"))
	_unit_stats.erase(consumed_id)
	var unit_name: String = str(Balance.UNITS.get(type_name, {}).get("name", type_name))
	_flash("Merged! Lv%d %s" % [new_lvl, unit_name], 1.8)

func _reset_round_stats() -> void:
	_unit_stats.clear()
	_sync_unit_stats()

func _show_round_summary() -> void:
	if round_stats == null:
		return
	var rows: Array = []
	for key in _unit_stats:
		rows.append(_unit_stats[key])
	round_stats.show_summary(wave, rows)

# ---------- HUD / loop ----------

func _flash(text: String, time: float = 2.0) -> void:
	_flash_text = text
	_flash_t = time
	_update_hud(0.0)  # show immediately, not one frame late

func _update_hud(delta: float = 0.0) -> void:
	var stats := "Wave %d   Gold %d   Base %d" % [wave, gold, base_hp]
	if overtime:
		# Compact so it never runs into MsgLabel at x=650 (the stats label starts
		# at x=150; "+70%" leaves plenty of room even with 5-digit gold).
		var dmg_pct := roundi((float(board.rage_damage_mult) - 1.0) * 100.0)
		var spd_pct := roundi((float(board.rage_speed_mult) - 1.0) * 100.0)
		if dmg_pct == spd_pct:
			stats += "   OVERTIME +%d%%" % dmg_pct
		else:
			stats += "   OVERTIME +%d%%/+%d%%" % [dmg_pct, spd_pct]
	stats_label.text = stats
	if game_over:
		msg_label.text = "GAME OVER — press R to restart"
		return
	if _flash_t > 0.0:
		_flash_t -= delta
		msg_label.text = _flash_text
		return
	if not wave_active:
		if wave == 0:
			msg_label.text = "Place your units, then press Start Wave 1"
		else:
			msg_label.text = "Prepare your defence — then press Start Wave %d" % (wave + 1)
	else:
		msg_label.text = "Wave %d — %d enemies left" % [wave, spawn_queue.size() + enemies.size()]
		if overtime:
			msg_label.text += " — OVERTIME!"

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
