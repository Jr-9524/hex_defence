class_name Balance
extends RefCounted

## Relic Defence — Godot 4.8 port of the HTML version (2026-12-13).
## All balance numbers live in BALANCE / UNITS / STRUCTURES below.
## Layout: relics top, red team left grid (rightmost column = FRONT LINE),
## monsters spawn right, stats + shop bottom.

# ---------- BALANCE (edit numbers here) ----------
const BALANCE := {
	"start_gold": 150,
	"base_hp": 100,
	"reroll_cost": 1,
	"item_max_stacks": 4,
	"enemy_hp_base": 18.0,
	"enemy_hp_per_round": 9.0,
	"enemy_hp_growth": 1.10, # late-game scaling so endless runs end
	"boss_hp_mult": 12.0,
	"elite_hp_mult": 5.0,
	"round_bonus_base": 18,
	"round_bonus_per_round": 3,
	"heal_between_rounds": 0.5,
	"overtime_start_sec": 30.0,      # a wave running this long enters overtime
	"overtime_dmg_per_sec": 0.10,    # +10% damage per full overtime second (both sides)
	"overtime_speed_per_sec": 0.10,  # +10% attack speed per full overtime second (both sides)
	"drop_chance": 0.08,
	"drop_gold": 10,
	"unit_radius": 16.0,      # px, unit body size used for melee contact
	"enemy_body_scale": 1.5,  # enemy sprite half-width per unit of ENEMIES[...].radius
	"enemy_aggro_hex": 4.0,   # monsters chase any ally unit within this many hex steps
	"enemy_leash_hex": 5.0,   # ...and keep chasing that unit until it gets this far
	"merge_tier_mult": 1.75,  # merging 2 identical same-tier units -> next tier, x1.75 HP + damage + heal per tier
}

const W := 1152.0
const FIELD := Rect2(16, 64, 1120, 470) # play field inside window
const GRID_X := 42.0
const GRID_Y := 90.0
const CELL := 84.0
const COLS := 4
const ROWS := 5
const HEX_R := 42.0
const BENCH_SIZE := 9

static func hex_center(cx:int, cy: int) -> Vector2:
	return Vector2(100.0 + cx * 78.0, 118.0 + cy * 78.0 + (39.0 if cx % 2 == 1 else 0.0))

static func bench_center(i: int) -> Vector2:
	return Vector2(70.0 + i * 68.0, 566.0)

# Units advance toward the nearest enemy until it is within range_hex hex steps
# (1 step = center distance of adjacent hexes, ~73 px at hex_size 40), then hold
# and attack. Melee units (range_hex 1) walk into contact instead of stopping a
# full hex away. With no enemies left they walk back to their hex.
# speed is px/sec; splash_hex is in hex widths (1.0 = 80 px at hex_size 40,
# enough to cover all 6 adjacent hex centers). "advance": false = stays home.
const UNITS := {
	"archer": {"name": "Archer", "type": "physical", "cost": 30, "hp": 40.0, "dmg": 9.0, "rate": 0.7, "range_hex": 3, "speed": 60.0, "tag": "blade", "tile": 99, "desc": "Fast arrows, long range"},
	"knight": {"name": "Knight", "type": "tank", "cost": 40, "hp": 150.0, "dmg": 7.0, "rate": 1.0, "range_hex": 1, "speed": 72.0, "tag": "blade", "tile": 96, "desc": "Tanky, blocks monsters"},
	"mage": {"name": "Fire Mage", "type": "magic", "cost": 55, "hp": 35.0, "dmg": 16.0, "rate": 1.4, "range_hex": 3, "speed": 54.0, "splash_hex": 1.0, "tag": "fire", "tile": 84, "desc": "Splash fire damage"},
	"frost": {"name": "Frost Witch", "type": "magic", "cost": 50, "hp": 35.0, "dmg": 5.0, "rate": 1.1, "range_hex": 3, "speed": 56.0, "slow": 0.45, "tag": "frost", "tile": 100, "desc": "Slows monsters"},
	"cannon": {"name": "Cannon", "type": "physical", "cost": 70, "hp": 60.0, "dmg": 30.0, "rate": 2.2, "range_hex": 4, "speed": 44.0, "splash_hex": 1.5, "tag": "fire", "tile": 86, "desc": "Huge splash, slow shots"},
	"healer": {"name": "Healer", "type": "magic", "cost": 50, "hp": 45.0, "dmg": 0.0, "rate": 1.6, "range_hex": 3, "speed": 58.0, "heal": 14.0, "advance": false, "tag": "frost", "tile": 88, "desc": "Heals allies, holds its hex"},
}
# Enemy types. hp_mult scales BALANCE.enemy_hp_base; speed is px/sec, rate is
# seconds between hits on a blocking unit. Sprites = tiny_dungeon.png tiles.
const ENEMIES := {
	"slime":  {"name": "Slime",  "hp_mult": 1.0, "speed": 70.0,  "dmg": 6.0,  "rate": 1.2, "scale": 3.2, "radius": 17.0},
	"goblin": {"name": "Goblin", "hp_mult": 0.9, "speed": 95.0,  "dmg": 8.0,  "rate": 1.0, "scale": 3.2, "radius": 17.0},
	"imp":    {"name": "Imp",    "hp_mult": 0.7, "speed": 120.0, "dmg": 7.0,  "rate": 0.9, "scale": 2.8, "radius": 15.0},
	"spider": {"name": "Spider", "hp_mult": 1.1, "speed": 105.0, "dmg": 9.0,  "rate": 1.0, "scale": 3.0, "radius": 16.0},
	"ghost":  {"name": "Ghost",  "hp_mult": 1.2, "speed": 88.0,  "dmg": 10.0, "rate": 1.1, "scale": 3.2, "radius": 17.0},
	"ogre":   {"name": "Ogre",   "hp_mult": 2.4, "speed": 52.0,  "dmg": 16.0, "rate": 1.5, "scale": 3.8, "radius": 23.0},
}
# Structures. "blocks": true = monsters stop and attack it like a unit.
# tile = tiny_dungeon.png tile index shown on the shop card (and structure.tscn).
# trap_dmg = damage when a monster steps onto the hex; trap_slow = slow amount
# (0.55 = 55% slower) while a monster stands on the hex; row_dmg_bonus = extra
# damage for units whose home hex is in the same row. Traps/totem don't block.
const STRUCTURES := {
	"wall": {"name": "Stone Wall", "cost": 35, "hp": 260.0, "blocks": true, "tile": 58, "desc": "Blocks monsters. Front line!"},
	"spikes": {"name": "Spike Trap", "cost": 30, "hp": 100.0, "trap_dmg": 22.0, "tile": 62, "desc": "Monsters walking over take damage"},
	"frost_trap": {"name": "Frost Trap", "cost": 35, "hp": 100.0, "trap_slow": 0.55, "tile": 56, "desc": "Monsters walking over are slowed"},
	"totem": {"name": "War Totem", "cost": 55, "hp": 120.0, "row_dmg_bonus": 0.12, "tile": 66, "desc": "Units in same row +12% damage"},
}
const ITEMS := [
	{"name": "Sharp Blades", "cost": 35, "desc": "Team damage +15%"},
	{"name": "War Banner", "cost": 35, "desc": "Team HP +25% and heal all"},
	{"name": "Swift Boots", "cost": 30, "desc": "Team attack speed +15%"},
	{"name": "Bounty Board", "cost": 40, "desc": "Gold from kills +25%"},
]
const RELICS := [
	{"name": "Volcano Heart", "cost": 80, "desc": "Fire units +40% damage"},
	{"name": "Frozen Crown", "cost": 80, "desc": "Frost units +40% damage"},
	{"name": "King Banner", "cost": 80, "desc": "Blade units +40% damage"},
	{"name": "Golden Idol", "cost": 90, "desc": "+12 gold every round"},
	{"name": "Stone Wall Relic", "cost": 70, "desc": "Base +10 HP"},
]

## Center distance where a melee unit stops next to an enemy: bodies just touch.
static func melee_stop_distance(enemy_radius: float) -> float:
	return float(BALANCE["unit_radius"]) + enemy_radius * float(BALANCE["enemy_body_scale"]) + 2.0

## Center distance where an enemy stops to fight a unit that walked up to it.
## Slightly larger than melee_stop_distance so melee units always get hit back.
static func enemy_reach(enemy_radius: float) -> float:
	return float(BALANCE["unit_radius"]) + enemy_radius * float(BALANCE["enemy_body_scale"]) + 8.0

## Distance (px) within which a monster notices ally units and goes after them
## instead of walking on to the gate. One hex step = board.get_hex_step().
static func enemy_aggro(hex_step: float) -> float:
	return float(BALANCE["enemy_aggro_hex"]) * hex_step

## Distance (px) at which a monster gives up on a unit it was chasing.
static func enemy_leash(hex_step: float) -> float:
	return float(BALANCE["enemy_leash_hex"]) * hex_step

## Overtime rage: additive multipliers that grow by one step every full second
## of overtime. Both monsters and player units use the same rage (damage,
## attack speed; healer power counts as its damage).
static func rage_damage_mult(rage_seconds: int) -> float:
	return 1.0 + float(BALANCE["overtime_dmg_per_sec"]) * float(maxi(rage_seconds, 0))

static func rage_speed_mult(rage_seconds: int) -> float:
	return 1.0 + float(BALANCE["overtime_speed_per_sec"]) * float(maxi(rage_seconds, 0))
