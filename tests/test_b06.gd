extends SceneTree

const BattleRequestCodecScript = preload("res://scripts/battle_request_codec.gd")
const BattleResultLedgerScript = preload("res://scripts/battle_result_ledger.gd")
const BattleModelRegistryScript = preload("res://scripts/battle_model_registry.gd")
const BattleCombatSystemScript = preload("res://scripts/battle_combat_system.gd")
const BattleSceneScript = preload("res://scripts/battle_scene.gd")

var failures: Array[String] = []
var scale_records: Array[Dictionary] = []

func _initialize() -> void:
	_run_tests()
	if failures.is_empty():
		print("B06_TESTS_PASS")
		for record in scale_records:
			print("B06_SCALE count=%d total=%d build_ms=%.2f step_ms=%.2f" % [record.count, record.total, record.build_ms, record.step_ms])
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("B06_TESTS_FAIL %d" % failures.size())
		quit(1)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run_tests() -> void:
	_test_request_codec()
	_test_result_ledger()
	_test_model_registry()
	_test_scale_steps()

func _test_request_codec() -> void:
	var request := BattleRequest.new("b06-schema", 20261228)
	request.source = "b06_test"
	var hero := BattleHeroData.new("hero_b06", "测试将军", "player")
	var army := BattleArmyData.new("army_b06", "player", "player", hero)
	army.units.append(BattleUnitData.new("soldier_b06_001", "militia", "player"))
	request.armies = [army]
	var encoded := BattleRequestCodecScript.to_dict(request)
	_assert(int(encoded.get("schema_version", 0)) == 2, "BattleRequest should serialize as schema 2")
	var decoded := BattleRequestCodecScript.from_dict(encoded)
	_assert(bool(decoded.valid), "schema 2 request should decode and validate")
	_assert(decoded.request.personnel_ids().size() == 2, "decoded request should preserve hero and soldier")
	var scene := BattleSceneScript.new()
	var scene_result := scene.configure_battle_payload(encoded)
	_assert(bool(scene_result.valid) and scene.request_override != null, "BattleScene should accept a validated external payload")
	scene.free()

	var legacy := {
		"id": "legacy-b06",
		"random_seed": 7,
		"forces": [{
			"id": "legacy_army",
			"faction": "player",
			"commander": {"id": "legacy_hero", "name": "旧将军", "faction": "player"},
			"soldiers": [{"id": "legacy_unit", "type": "militia", "faction": "player"}],
		}],
	}
	var legacy_decoded := BattleRequestCodecScript.from_dict(legacy)
	_assert(bool(legacy_decoded.valid), "legacy roster fields should convert successfully")
	_assert(bool(legacy_decoded.converted_legacy), "legacy conversion should be reported")
	_assert(legacy_decoded.request.personnel_ids().has("legacy_unit"), "legacy personnel id should be retained")

	var over_capacity := legacy.duplicate(true)
	over_capacity["forces"][0]["soldiers"] = []
	for index in range(151):
		over_capacity["forces"][0]["soldiers"].append({"id": "over_%03d" % index, "type": "militia", "faction": "player"})
	var over_decoded := BattleRequestCodecScript.from_dict(over_capacity)
	_assert(not bool(over_decoded.valid), "over-leadership roster must be rejected")
	_assert(_contains_text(over_decoded.errors, "领导力"), "over-leadership error should be explicit")

	var duplicate := legacy.duplicate(true)
	duplicate["forces"][0]["soldiers"].append({"id": "legacy_unit", "type": "militia", "faction": "player"})
	var duplicate_decoded := BattleRequestCodecScript.from_dict(duplicate)
	_assert(not bool(duplicate_decoded.valid), "duplicate personnel id must be rejected")
	_assert(_contains_text(duplicate_decoded.errors, "重复"), "duplicate id error should be explicit")

func _test_result_ledger() -> void:
	var result := BattleResult.new("ledger-b06")
	result.outcome = "player_victory"
	result.original_personnel_ids = ["p1", "p2", "e1", "e2"]
	result.surviving_ids = ["p1", "p2"]
	result.fallen_ids = ["e1"]
	result.routed_ids = ["e2"]
	result.build_final_states()
	_assert(bool(result.validate_final_states().valid), "complete final state map should validate")
	var mismatched := result.duplicate_data()
	mismatched.final_states["p1"] = "fallen"
	_assert(not bool(mismatched.validate_final_states().valid), "inconsistent final state map should be rejected")
	var ledger: BattleResultLedger = BattleResultLedgerScript.new()
	var accepted := ledger.submit(result)
	_assert(accepted.status == "accepted", "first result submit should be accepted")
	var duplicate := ledger.submit(result.duplicate_data())
	_assert(duplicate.status == "duplicate", "same result should be idempotent")
	var changed := result.duplicate_data()
	changed.outcome = "draw"
	var conflict := ledger.submit(changed)
	_assert(conflict.status == "conflict", "different result with same battle id should conflict")
	_assert(ledger.has_result("ledger-b06"), "accepted result should be queryable")
	var stored := ledger.get_result("ledger-b06")
	_assert(stored != null and stored.outcome == "player_victory", "ledger should return an isolated result copy")
	result.original_personnel_ids.append("outside")
	_assert(ledger.get_result("ledger-b06").original_personnel_ids.size() == 4, "ledger must not retain caller mutations")

func _test_model_registry() -> void:
	var registry: BattleModelRegistry = BattleModelRegistryScript.new()
	_assert(registry.has_model("temporary_soldier"), "temporary soldier model should be registered by default")
	_assert(registry.register_model("b06_visual", {"display_name": "B06 替换模型"}), "custom model should register")
	var data := BattleUnitData.new("model_unit", "militia", "player")
	var unit := BattleUnit.new()
	unit.setup(data, true, Vector2.ZERO)
	var health := unit.max_health
	var damage := unit.attack_damage
	var leadership := data.leadership_cost()
	_assert(registry.replace_model(unit, "b06_visual"), "registered model should replace unit presentation")
	_assert(unit.model_id == "b06_visual" and data.model_id == "b06_visual", "model id should be synchronized")
	_assert(is_equal_approx(unit.max_health, health) and is_equal_approx(unit.attack_damage, damage), "model replacement must not change combat parameters")
	_assert(data.leadership_cost() == leadership, "model replacement must not change leadership cost")
	unit.free()

func _test_scale_steps() -> void:
	for count in [25, 87, 151, 453]:
		var build_start := Time.get_ticks_usec()
		var units: Array = []
		var span := maxf(20.0, float(count) * 0.85)
		for index in range(count):
			var x := -span * 0.5 + float(index) * 0.85
			var player_data := BattleUnitData.new("scale_p_%d_%03d" % [count, index], "militia", "player")
			var player_unit := BattleUnit.new()
			player_unit.setup(player_data, true, Vector2(x, 8.0))
			units.append(player_unit)
			var enemy_data := BattleUnitData.new("scale_e_%d_%03d" % [count, index], "militia", "enemy")
			var enemy_unit := BattleUnit.new()
			enemy_unit.setup(enemy_data, false, Vector2(x, -8.0))
			units.append(enemy_unit)
		var build_ms := float(Time.get_ticks_usec() - build_start) / 1000.0
		var combat: BattleCombatSystem = BattleCombatSystemScript.new()
		combat.setup(units, "scale-%d" % count, Rect2(-span, -32.0, span * 2.0, 64.0))
		combat.start()
		var step_start := Time.get_ticks_usec()
		combat.step(1.0 / 30.0)
		var step_ms := float(Time.get_ticks_usec() - step_start) / 1000.0
		_assert(units.size() == count * 2, "scale test should instantiate every requested personnel")
		_assert(combat.elapsed > 0.0, "scale test should complete a logic step")
		scale_records.append({"count": count, "total": units.size(), "build_ms": build_ms, "step_ms": step_ms})
		for unit in units:
			if is_instance_valid(unit):
				unit.free()
		combat.free()

func _contains_text(values: Array, needle: String) -> bool:
	for value in values:
		if needle in str(value):
			return true
	return false
