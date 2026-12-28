class_name BattleArmyData
extends RefCounted

var army_id: String
var faction_id: String
var control_mode: String = "player"
var hero: BattleHeroData
var units: Array[BattleUnitData] = []
var battle_spirit: float = 35.0
var battle_spirit_max: float = 100.0

func _init(id: String = "", faction: String = "neutral", mode: String = "player", hero_data: BattleHeroData = null) -> void:
	army_id = id
	faction_id = faction
	control_mode = mode
	hero = hero_data

func leadership_used() -> int:
	var total := 0
	for unit in units:
		total += unit.leadership_cost()
	return total

func soldier_count() -> int:
	var total := 0
	for unit in units:
		if not unit.is_hero:
			total += 1
	return total

func duplicate_data() -> BattleArmyData:
	var copy := BattleArmyData.new(army_id, faction_id, control_mode, hero.duplicate_data() if hero else null)
	copy.battle_spirit = battle_spirit
	copy.battle_spirit_max = battle_spirit_max
	for unit in units:
		copy.units.append(unit.duplicate_data())
	return copy

func to_dict() -> Dictionary:
	var unit_dicts: Array[Dictionary] = []
	for unit in units:
		unit_dicts.append(unit.to_dict())
	return {
		"army_id": army_id,
		"faction_id": faction_id,
		"control_mode": control_mode,
		"battle_spirit": battle_spirit,
		"battle_spirit_max": battle_spirit_max,
		"hero": hero.to_dict() if hero else {},
		"units": unit_dicts,
	}
