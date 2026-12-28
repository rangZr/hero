class_name BattleRequestCodec
extends RefCounted

## Converts external/legacy battle payloads into the typed BattleRequest model.
## This adapter deliberately reports malformed data instead of dropping people
## or silently bypassing leadership validation.

static func from_dict(payload: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var converted_legacy := false
	if payload.is_empty():
		return _failure(["开战资料为空"], warnings, false)

	var battle_id := _first_string(payload, ["battle_id", "id"], "")
	if battle_id == "":
		errors.append("缺少 battle_id（或旧字段 id）")
	var request := BattleRequest.new(battle_id, _first_int(payload, ["seed", "random_seed"], 0))
	request.source = _first_string(payload, ["source", "origin"], "external")
	request.schema_version = _first_int(payload, ["schema_version", "version"], 1)
	if not payload.has("schema_version") and not payload.has("version"):
		converted_legacy = true
	if request.schema_version > BattleRequest.CURRENT_SCHEMA_VERSION:
		errors.append("不支持的 BattleRequest schema_version：%d" % request.schema_version)
	if request.schema_version < BattleRequest.CURRENT_SCHEMA_VERSION:
		converted_legacy = true
		warnings.append("BattleRequest schema %d 已转换为 schema %d" % [request.schema_version, BattleRequest.CURRENT_SCHEMA_VERSION])
		request.schema_version = BattleRequest.CURRENT_SCHEMA_VERSION
	request.rules_version = _first_string(payload, ["rules_version", "rules"], BattleRequest.CURRENT_RULES_VERSION)
	request.roster_version = _first_string(payload, ["roster_version", "roster"], "roster_v1")
	request.map_size = _read_vector2(payload.get("map_size", payload.get("map", null)), Vector2(64.0, 64.0), errors)
	var map_config: Variant = payload.get("map_config", {})
	request.map_config = map_config.duplicate(true) if map_config is Dictionary else {}
	var metadata: Variant = payload.get("metadata", {})
	request.metadata = metadata.duplicate(true) if metadata is Dictionary else {}

	var raw_armies: Variant = payload.get("armies", null)
	if raw_armies == null:
		raw_armies = payload.get("forces", payload.get("sides", []))
		converted_legacy = true
	if not raw_armies is Array:
		errors.append("缺少 armies/sides 列表")
		raw_armies = []
	for raw_army in raw_armies:
		if not raw_army is Dictionary:
			errors.append("军队条目必须是字典")
			continue
		var army_result := _convert_army(raw_army, errors, warnings)
		converted_legacy = converted_legacy or bool(army_result.get("converted_legacy", false))
		var army: BattleArmyData = army_result.get("army")
		if army != null:
			request.armies.append(army)

	var validation := request.validate()
	for error in validation.errors:
		errors.append(str(error))
	return {
		"valid": errors.is_empty(),
		"request": request,
		"errors": errors,
		"warnings": warnings,
		"converted_legacy": converted_legacy,
	}

static func to_dict(request: BattleRequest) -> Dictionary:
	if request == null:
		return {}
	return request.to_dict()

static func _convert_army(raw: Dictionary, errors: Array[String], warnings: Array[String]) -> Dictionary:
	var converted_legacy := false
	var army_id := _first_string(raw, ["army_id", "id"], "")
	if army_id == "":
		errors.append("军队缺少 army_id（或旧字段 id）")
	var faction_id := _first_string(raw, ["faction_id", "faction"], "neutral")
	if raw.has("faction") and not raw.has("faction_id"):
		converted_legacy = true
	var control_mode := _first_string(raw, ["control_mode", "control", "controller"], "player")
	var raw_hero: Variant = raw.get("hero", null)
	if raw_hero == null:
		raw_hero = raw.get("commander", raw.get("leader", null))
		converted_legacy = true
	var hero: BattleHeroData = null
	if raw_hero is Dictionary:
		hero = _convert_hero(raw_hero, faction_id, errors)
	else:
		errors.append("军队 %s 缺少 hero/commander" % army_id)
	var army := BattleArmyData.new(army_id, faction_id, control_mode, hero)
	army.battle_spirit = float(raw.get("battle_spirit", army.battle_spirit))
	army.battle_spirit_max = float(raw.get("battle_spirit_max", army.battle_spirit_max))
	var raw_units: Variant = raw.get("units", null)
	if raw_units == null:
		raw_units = raw.get("soldiers", raw.get("roster", []))
		converted_legacy = true
	if not raw_units is Array:
		errors.append("军队 %s 的 units/soldiers 必须是列表" % army_id)
		raw_units = []
	for raw_unit in raw_units:
		if not raw_unit is Dictionary:
			errors.append("军队 %s 存在非字典人员条目" % army_id)
			continue
		var unit_result := _convert_unit(raw_unit, faction_id, errors)
		converted_legacy = converted_legacy or bool(unit_result.get("converted_legacy", false))
		var unit: BattleUnitData = unit_result.get("unit")
		if unit != null:
			army.units.append(unit)
	if converted_legacy:
		warnings.append("军队 %s 使用了旧字段，已转换为 schema 2" % army_id)
	return {"army": army, "converted_legacy": converted_legacy}

static func _convert_hero(raw: Dictionary, default_faction: String, errors: Array[String]) -> BattleHeroData:
	var hero_id := _first_string(raw, ["hero_id", "personnel_id", "unit_id", "id"], "")
	if hero_id == "":
		errors.append("英雄缺少 hero_id/personnel_id")
	var faction := _first_string(raw, ["faction_id", "faction"], default_faction)
	var hero := BattleHeroData.new(hero_id, _first_string(raw, ["display_name", "name"], "英雄"), faction)
	hero.base_leadership = _first_int(raw, ["base_leadership", "leadership"], 150)
	hero.leadership_bonus = _first_int(raw, ["leadership_bonus", "leadership_modifier"], 0)
	hero.skill_ids = _string_array(raw.get("skill_ids", raw.get("skills", [])))
	hero.equipment_effects = _string_array(raw.get("equipment_effects", raw.get("equipment", [])))
	return hero

static func _convert_unit(raw: Dictionary, default_faction: String, errors: Array[String]) -> Dictionary:
	var converted_legacy := false
	var unit_id := _first_string(raw, ["unit_id", "personnel_id", "id"], "")
	if not raw.has("unit_id") and (raw.has("personnel_id") or raw.has("id")):
		converted_legacy = true
	var unit_type := _first_string(raw, ["unit_type_id", "type", "unit_type", "兵种"], "")
	if not raw.has("unit_type_id"):
		converted_legacy = true
	var faction := _first_string(raw, ["faction_id", "faction"], default_faction)
	var is_hero := bool(raw.get("is_hero", false))
	if unit_id == "":
		errors.append("人员缺少 unit_id/personnel_id")
	if unit_type == "":
		errors.append("人员 %s 缺少 unit_type_id/type" % unit_id)
	var unit := BattleUnitData.new(unit_id, unit_type, faction, is_hero)
	if raw.has("model_id"):
		unit.model_id = str(raw.get("model_id"))
	if raw.has("display_name"):
		unit.display_name = str(raw.get("display_name"))
	return {"unit": unit, "converted_legacy": converted_legacy}

static func _first_string(data: Dictionary, keys: Array, fallback: String) -> String:
	for key in keys:
		if data.has(key) and data[key] != null:
			var value := str(data[key]).strip_edges()
			if value != "":
				return value
	return fallback

static func _first_int(data: Dictionary, keys: Array, fallback: int) -> int:
	for key in keys:
		if data.has(key):
			return int(data[key])
	return fallback

static func _string_array(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if value is Array:
		for item in value:
			result.append(str(item))
	return result

static func _read_vector2(value: Variant, fallback: Vector2, errors: Array[String]) -> Vector2:
	if value is Vector2:
		return value
	if value is Dictionary and value.has("x") and value.has("y"):
		return Vector2(float(value.x), float(value.y))
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	if value != null:
		errors.append("map_size 必须包含 x/y")
	return fallback

static func _failure(errors: Array[String], warnings: Array[String], converted_legacy: bool) -> Dictionary:
	return {
		"valid": false,
		"request": null,
		"errors": errors,
		"warnings": warnings,
		"converted_legacy": converted_legacy,
	}
