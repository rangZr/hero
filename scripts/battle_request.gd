class_name BattleRequest
extends RefCounted

const CURRENT_SCHEMA_VERSION: int = 2
const CURRENT_RULES_VERSION: String = "battle_v0.2"

var battle_id: String
var seed: int = 0
var map_size: Vector2 = Vector2(64.0, 64.0)
var armies: Array[BattleArmyData] = []
var source: String = "independent_practice"
var schema_version: int = CURRENT_SCHEMA_VERSION
var rules_version: String = CURRENT_RULES_VERSION
var roster_version: String = "roster_v1"
var map_config: Dictionary = {}
var metadata: Dictionary = {}

func _init(id: String = "", request_seed: int = 0) -> void:
	battle_id = id
	seed = request_seed

func duplicate_data(new_id: String = "") -> BattleRequest:
	var copy := BattleRequest.new(new_id if new_id != "" else battle_id, seed)
	copy.map_size = map_size
	copy.source = source
	copy.schema_version = schema_version
	copy.rules_version = rules_version
	copy.roster_version = roster_version
	copy.map_config = map_config.duplicate(true)
	copy.metadata = metadata.duplicate(true)
	for army in armies:
		copy.armies.append(army.duplicate_data())
	return copy

func validate() -> Dictionary:
	var errors: Array[String] = []
	var seen_ids: Dictionary = {}
	var seen_armies: Dictionary = {}
	if armies.is_empty():
		errors.append("参战名单为空")
	for army in armies:
		if army.army_id.strip_edges().is_empty():
			errors.append("缺少军团编号")
		elif seen_armies.has(army.army_id):
			errors.append("军团编号重复：" + army.army_id)
		seen_armies[army.army_id] = true
		if army.hero == null:
			errors.append("军队 %s 缺少英雄" % army.army_id)
		else:
			if army.hero.effective_leadership() < 0:
				errors.append("军队 %s 的英雄领导力为负数" % army.army_id)
			if seen_ids.has(army.hero.hero_id):
				errors.append("人员编号重复：%s" % army.hero.hero_id)
			seen_ids[army.hero.hero_id] = true
		var used := 0
		for unit in army.units:
			if unit.unit_id == "":
				errors.append("军队 %s 存在空人员编号" % army.army_id)
			elif seen_ids.has(unit.unit_id):
				errors.append("人员编号重复：%s" % unit.unit_id)
			else:
				seen_ids[unit.unit_id] = true
			if unit.faction_id != army.faction_id:
				errors.append("人员 %s 的所属势力与军队不一致" % unit.unit_id)
			if not unit.is_hero and not BattleUnitData.KNOWN_UNIT_TYPES.has(unit.unit_type_id):
				errors.append("人员 %s 使用未知兵种：%s" % [unit.unit_id, unit.unit_type_id])
			if unit.leadership_cost() < 0:
				errors.append("人员 %s 的领导力消耗无效" % unit.unit_id)
			used += unit.leadership_cost()
		if army.hero != null and used > army.hero.effective_leadership():
			errors.append("军队 %s 超出领导力 %d 点（使用 %d / 可用 %d）" % [army.army_id, used - army.hero.effective_leadership(), used, army.hero.effective_leadership()])
	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"total_personnel": seen_ids.size(),
	}

func leadership_report() -> Array[Dictionary]:
	var report: Array[Dictionary] = []
	for army in armies:
		report.append({
			"army_id": army.army_id,
			"faction_id": army.faction_id,
			"control_mode": army.control_mode,
			"used": army.leadership_used(),
			"capacity": army.hero.effective_leadership() if army.hero else 0,
			"soldiers": army.soldier_count(),
			"hero_count": 1 if army.hero else 0,
		})
	return report

func personnel_ids() -> Array[String]:
	var ids: Array[String] = []
	for army in armies:
		if army.hero != null:
			ids.append(army.hero.hero_id)
		for unit in army.units:
			ids.append(unit.unit_id)
	return ids

func to_dict() -> Dictionary:
	var army_dicts: Array[Dictionary] = []
	for army in armies:
		army_dicts.append(army.to_dict())
	return {
		"schema_version": schema_version,
		"battle_id": battle_id,
		"source": source,
		"seed": seed,
		"rules_version": rules_version,
		"roster_version": roster_version,
		"map_size": {"x": map_size.x, "y": map_size.y},
		"map_config": map_config.duplicate(true),
		"metadata": metadata.duplicate(true),
		"armies": army_dicts,
	}
