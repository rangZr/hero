class_name BattleDeploymentController
extends RefCounted

var default_positions: Dictionary = {}
var undo_stack: Array[Dictionary] = []
const MAX_UNDO_STEPS: int = 32

func capture_default(units: Array) -> void:
	default_positions = _snapshot(units)
	undo_stack.clear()

func push_snapshot(units: Array) -> void:
	if default_positions.is_empty():
		capture_default(units)
	undo_stack.append(_snapshot(units))
	if undo_stack.size() > MAX_UNDO_STEPS:
		undo_stack.pop_front()

func undo(units: Array) -> bool:
	if undo_stack.is_empty():
		return false
	var snapshot: Dictionary = undo_stack.pop_back()
	_apply_snapshot(units, snapshot)
	return true

func restore_default(units: Array) -> bool:
	if default_positions.is_empty():
		return false
	_apply_snapshot(units, default_positions)
	undo_stack.clear()
	return true

func verify_roster(request: BattleRequest, units: Array) -> Dictionary:
	var expected: Dictionary = {}
	for unit_id in request.personnel_ids():
		expected[unit_id] = true
	var actual: Dictionary = {}
	var errors: Array[String] = []
	for unit in units:
		var unit_id: String = unit.data.unit_id
		if actual.has(unit_id):
			errors.append("场上人员编号重复：%s" % unit_id)
		actual[unit_id] = true
		if not expected.has(unit_id):
			errors.append("场上存在名单外人员：%s" % unit_id)
	for expected_id in expected.keys():
		if not actual.has(expected_id):
			errors.append("场上缺少名单人员：%s" % expected_id)
	return {"valid": errors.is_empty(), "errors": errors, "expected_count": expected.size(), "actual_count": actual.size()}

func _snapshot(units: Array) -> Dictionary:
	var snapshot: Dictionary = {}
	for unit in units:
		snapshot[unit.data.unit_id] = unit.position
	return snapshot

func _apply_snapshot(units: Array, snapshot: Dictionary) -> void:
	for unit in units:
		var unit_id: String = unit.data.unit_id
		if snapshot.has(unit_id):
			unit.restore_position(snapshot[unit_id])
