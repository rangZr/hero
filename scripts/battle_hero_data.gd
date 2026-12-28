class_name BattleHeroData
extends RefCounted

var hero_id: String
var display_name: String
var faction_id: String
var base_leadership: int = 150
var leadership_bonus: int = 0
var skill_ids: Array[String] = []
var equipment_effects: Array[String] = []

func _init(id: String = "", name: String = "英雄", faction: String = "neutral") -> void:
	hero_id = id
	display_name = name
	faction_id = faction

func effective_leadership() -> int:
	return base_leadership + leadership_bonus

func duplicate_data() -> BattleHeroData:
	var copy := BattleHeroData.new(hero_id, display_name, faction_id)
	copy.base_leadership = base_leadership
	copy.leadership_bonus = leadership_bonus
	copy.skill_ids = skill_ids.duplicate()
	copy.equipment_effects = equipment_effects.duplicate()
	return copy

func to_dict() -> Dictionary:
	return {
		"hero_id": hero_id,
		"display_name": display_name,
		"faction_id": faction_id,
		"base_leadership": base_leadership,
		"leadership_bonus": leadership_bonus,
		"skill_ids": skill_ids.duplicate(),
		"equipment_effects": equipment_effects.duplicate(),
	}
