class_name BattleResultLedger
extends RefCounted

## Local hand-off ledger. It stores an immutable copy of each result and does
## not apply strategic, economic, save-game, or roster mutations.

var _results: Dictionary = {}
var _fingerprints: Dictionary = {}

func submit(result: BattleResult) -> Dictionary:
	if result == null:
		return {"valid": false, "status": "invalid", "errors": ["战果为空"]}
	if result.battle_id.strip_edges() == "":
		return {"valid": false, "status": "invalid", "errors": ["战果缺少 battle_id"]}
	if result.original_personnel_ids.is_empty():
		return {"valid": false, "status": "invalid", "errors": ["战果缺少原始参战人员名单"]}
	var validation := result.validate_final_states()
	if not bool(validation.get("valid", false)):
		return {"valid": false, "status": "invalid", "errors": validation.get("errors", [])}
	var fingerprint := JSON.stringify(result.to_dict())
	if _fingerprints.has(result.battle_id):
		if str(_fingerprints[result.battle_id]) == fingerprint:
			return {"valid": true, "status": "duplicate", "result": (_results[result.battle_id] as BattleResult).duplicate_data()}
		return {"valid": false, "status": "conflict", "errors": ["battle_id %s 已登记不同战果" % result.battle_id]}
	_results[result.battle_id] = result.duplicate_data()
	_fingerprints[result.battle_id] = fingerprint
	return {"valid": true, "status": "accepted", "result": (_results[result.battle_id] as BattleResult).duplicate_data()}

func has_result(battle_id: String) -> bool:
	return _results.has(battle_id)

func get_result(battle_id: String) -> BattleResult:
	if not _results.has(battle_id):
		return null
	return (_results[battle_id] as BattleResult).duplicate_data()

func clear() -> void:
	_results.clear()
	_fingerprints.clear()
