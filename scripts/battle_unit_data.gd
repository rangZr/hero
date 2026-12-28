class_name BattleUnitData
extends RefCounted

const KNOWN_UNIT_TYPES: Dictionary = {
	"militia": {"display_name": "普通兵", "leadership_cost": 1, "role": "盾兵", "collision_radius": 0.42, "max_health": 100.0, "attack_damage": 10.0, "attack_interval": 1.6, "attack_range": 1.8, "is_ranged": false},
	"veteran": {"display_name": "进阶兵", "leadership_cost": 3, "role": "弩手", "collision_radius": 0.46, "max_health": 75.0, "attack_damage": 18.0, "attack_interval": 4.0, "attack_range": 40.0, "is_ranged": true},
	"elite": {"display_name": "精锐兵", "leadership_cost": 5, "role": "精锐长戟", "collision_radius": 0.5, "max_health": 145.0, "attack_damage": 22.0, "attack_interval": 2.0, "attack_range": 2.8, "is_ranged": false},
	"ranged": {"display_name": "远程士兵", "leadership_cost": 3, "role": "弓弩手", "collision_radius": 0.46, "max_health": 75.0, "attack_damage": 18.0, "attack_interval": 4.0, "attack_range": 40.0, "is_ranged": true},
}

const DEFAULT_COLLISION_RADIUS: float = 0.42
const HERO_COLLISION_RADIUS: float = 0.62
const HERO_MAX_HEALTH: float = 450.0
const HERO_ATTACK_DAMAGE: float = 22.0
const HERO_ATTACK_INTERVAL: float = 1.5
const HERO_ATTACK_RANGE: float = 2.1

var unit_id: String
var unit_type_id: String
var faction_id: String
var is_hero: bool = false
var model_id: String = "temporary_soldier"
var display_name: String = ""
var collision_radius: float = DEFAULT_COLLISION_RADIUS
var max_health: float = 100.0
var attack_damage: float = 10.0
var attack_interval: float = 1.6
var attack_range: float = 1.8
var is_ranged: bool = false

func _init(id: String = "", type_id: String = "militia", faction: String = "neutral", hero: bool = false) -> void:
	unit_id = id
	unit_type_id = type_id
	faction_id = faction
	is_hero = hero
	display_name = id
	collision_radius = HERO_COLLISION_RADIUS if is_hero else float(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("collision_radius", DEFAULT_COLLISION_RADIUS))
	max_health = HERO_MAX_HEALTH if is_hero else float(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("max_health", 100.0))
	attack_damage = HERO_ATTACK_DAMAGE if is_hero else float(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("attack_damage", 10.0))
	attack_interval = HERO_ATTACK_INTERVAL if is_hero else float(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("attack_interval", 1.6))
	attack_range = HERO_ATTACK_RANGE if is_hero else float(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("attack_range", 1.8))
	is_ranged = false if is_hero else bool(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("is_ranged", false))

func leadership_cost() -> int:
	if is_hero:
		return 0
	return int(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("leadership_cost", -1))

func role_name() -> String:
	if is_hero:
		return "英雄"
	return str(KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("role", "未知"))

func duplicate_data() -> BattleUnitData:
	var copy := BattleUnitData.new(unit_id, unit_type_id, faction_id, is_hero)
	copy.model_id = model_id
	copy.display_name = display_name
	copy.collision_radius = collision_radius
	copy.max_health = max_health
	copy.attack_damage = attack_damage
	copy.attack_interval = attack_interval
	copy.attack_range = attack_range
	copy.is_ranged = is_ranged
	return copy

func to_dict() -> Dictionary:
	return {
		"unit_id": unit_id,
		"unit_type_id": unit_type_id,
		"faction_id": faction_id,
		"is_hero": is_hero,
		"model_id": model_id,
		"collision_radius": collision_radius,
		"max_health": max_health,
		"attack_damage": attack_damage,
		"attack_interval": attack_interval,
		"attack_range": attack_range,
		"is_ranged": is_ranged,
	}
