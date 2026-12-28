class_name BattleResult
extends RefCounted

var battle_id: String
var outcome: String = "cancelled"
var cancel_reason: String = ""
var original_personnel_ids: Array[String] = []
var surviving_ids: Array[String] = []
var fallen_ids: Array[String] = []
var routed_ids: Array[String] = []
var evacuated_ids: Array[String] = []
var hero_states: Dictionary = {}
var events: Array[Dictionary] = []
var statistics: Dictionary = {}
var final_states: Dictionary = {}

func _init(id: String = "") -> void:
	battle_id = id

func to_dict() -> Dictionary:
	return {
		"battle_id": battle_id,
		"outcome": outcome,
		"cancel_reason": cancel_reason,
		"original_personnel_ids": original_personnel_ids.duplicate(),
		"surviving_ids": surviving_ids.duplicate(),
		"fallen_ids": fallen_ids.duplicate(),
		"routed_ids": routed_ids.duplicate(),
		"evacuated_ids": evacuated_ids.duplicate(),
		"hero_states": hero_states.duplicate(true),
		"events": events.duplicate(true),
		"statistics": statistics.duplicate(true),
		"final_states": final_states.duplicate(true),
	}

func duplicate_data() -> BattleResult:
	var copy := BattleResult.new(battle_id)
	copy.outcome = outcome
	copy.cancel_reason = cancel_reason
	copy.original_personnel_ids = original_personnel_ids.duplicate()
	copy.surviving_ids = surviving_ids.duplicate()
	copy.fallen_ids = fallen_ids.duplicate()
	copy.routed_ids = routed_ids.duplicate()
	copy.evacuated_ids = evacuated_ids.duplicate()
	copy.hero_states = hero_states.duplicate(true)
	copy.events = events.duplicate(true)
	copy.statistics = statistics.duplicate(true)
	copy.final_states = final_states.duplicate(true)
	return copy

func build_final_states() -> Dictionary:
	var states: Dictionary = {}
	var errors: Array[String] = []
	var categories: Array = [
		["fallen", fallen_ids],
		["evacuated", evacuated_ids],
		["routed", routed_ids],
		["surviving", surviving_ids],
	]
	for category in categories:
		var state_name: String = str(category[0])
		for personnel_id in category[1]:
			var id := str(personnel_id)
			if states.has(id):
				errors.append("人员 %s 同时拥有多个最终状态" % id)
			else:
				states[id] = state_name
	final_states = states
	return {"valid": errors.is_empty(), "errors": errors, "states": states.duplicate()}

func validate_final_states() -> Dictionary:
	var supplied_states := final_states.duplicate(true)
	var built := build_final_states()
	var errors: Array[String] = built.errors.duplicate()
	if not supplied_states.is_empty() and supplied_states != built.states:
		errors.append("final_states 与人员状态列表不一致")
	var original: Dictionary = {}
	for personnel_id in original_personnel_ids:
		var original_id := str(personnel_id)
		if original.has(original_id):
			errors.append("原始名单包含重复人员 %s" % original_id)
		else:
			original[original_id] = true
	for personnel_id in final_states.keys():
		if not original.has(str(personnel_id)):
			errors.append("战果包含名单外人员 %s" % str(personnel_id))
	for personnel_id in original.keys():
		if not final_states.has(personnel_id):
			errors.append("战果缺少人员 %s 的最终去向" % personnel_id)
	return {"valid": errors.is_empty(), "errors": errors, "states": final_states.duplicate()}

static func from_dict(payload: Dictionary) -> BattleResult:
	var result := BattleResult.new(str(payload.get("battle_id", "")))
	result.outcome = str(payload.get("outcome", "cancelled"))
	result.cancel_reason = str(payload.get("cancel_reason", ""))
	result.original_personnel_ids = _string_array(payload.get("original_personnel_ids", []))
	result.surviving_ids = _string_array(payload.get("surviving_ids", []))
	result.fallen_ids = _string_array(payload.get("fallen_ids", []))
	result.routed_ids = _string_array(payload.get("routed_ids", []))
	result.evacuated_ids = _string_array(payload.get("evacuated_ids", []))
	result.hero_states = payload.get("hero_states", {}).duplicate(true)
	result.events = payload.get("events", []).duplicate(true)
	result.statistics = payload.get("statistics", {}).duplicate(true)
	result.final_states = payload.get("final_states", {}).duplicate(true)
	if result.final_states.is_empty():
		result.build_final_states()
	return result

static func _string_array(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if value is Array:
		for item in value:
			result.append(str(item))
	return result
