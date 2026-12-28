class_name BattleModelRegistry
extends RefCounted

## Presentation registry. A model replacement never changes combat values.

var _models: Dictionary = {}

func _init() -> void:
	register_model("temporary_soldier", {"display_name": "统一临时士兵模型", "scene": "", "resource": ""})

func register_model(model_id: String, descriptor: Dictionary = {}) -> bool:
	var normalized := model_id.strip_edges()
	if normalized == "":
		return false
	var data := descriptor.duplicate(true)
	data["model_id"] = normalized
	_models[normalized] = data
	return true

func has_model(model_id: String) -> bool:
	return _models.has(model_id.strip_edges())

func get_model(model_id: String) -> Dictionary:
	if not has_model(model_id):
		return {}
	return (_models[model_id.strip_edges()] as Dictionary).duplicate(true)

func list_models() -> Array[String]:
	var result: Array[String] = []
	for model_id in _models.keys():
		result.append(str(model_id))
	result.sort()
	return result

func replace_model(target: Variant, new_model_id: String) -> bool:
	if target == null or not has_model(new_model_id):
		return false
	var normalized := new_model_id.strip_edges()
	if target is BattleUnit:
		target.set_model_id(normalized)
		return true
	if target is BattleUnitData:
		target.model_id = normalized
		return true
	return false
