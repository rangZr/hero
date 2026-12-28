extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	_run_tests()
	if failures.is_empty():
		print("B01_TESTS_PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("B01_TESTS_FAIL %d" % failures.size())
		quit(1)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run_tests() -> void:
	var provider := BattleDataProvider.new()
	var request := provider.new_battle_request()
	var validation := request.validate()
	_assert(validation.valid, "demo request should validate")
	_assert(request.armies.size() == 2, "demo should contain two armies")
	_assert(request.armies[0].soldier_count() == 24, "player should contain 24 soldiers")
	_assert(request.armies[0].leadership_used() == 24, "player leadership should be 24 / 150")
	_assert(validation.total_personnel == 50, "demo should load 50 personnel")
	var second := provider.new_battle_request()
	_assert(second.battle_id != request.battle_id, "re-entry must receive a new battle id")
	_assert(second.armies[0].units.size() == request.armies[0].units.size(), "re-entry preserves original list")

	var mixed := _make_army("mixed", "player", 140)
	for i in range(60):
		mixed.units.append(BattleUnitData.new("mixed_m_%03d" % i, "militia", "player"))
	for i in range(20):
		mixed.units.append(BattleUnitData.new("mixed_v_%03d" % i, "veteran", "player"))
	for i in range(6):
		mixed.units.append(BattleUnitData.new("mixed_e_%03d" % i, "elite", "player"))
	_assert(mixed.leadership_used() == 150, "mixed boundary list should use exactly 150")
	var mixed_request := BattleRequest.new("boundary", 1)
	mixed_request.armies = [mixed]
	var mixed_validation := mixed_request.validate()
	_assert(not mixed_validation.valid, "140 leadership should reject mixed boundary list")
	_assert(_contains_error(mixed_validation.errors, "超出领导力 10 点"), "140 leadership should report 10 point overuse")

	var exact := _make_army("exact", "player", 150)
	for i in range(60):
		exact.units.append(BattleUnitData.new("exact_m_%03d" % i, "militia", "player"))
	for i in range(20):
		exact.units.append(BattleUnitData.new("exact_v_%03d" % i, "veteran", "player"))
	for i in range(6):
		exact.units.append(BattleUnitData.new("exact_e_%03d" % i, "elite", "player"))
	var exact_request := BattleRequest.new("boundary_exact", 1)
	exact_request.armies = [exact]
	_assert(exact_request.validate().valid, "150 leadership should accept mixed boundary list")
	exact.units.append(BattleUnitData.new("exact_extra", "militia", "player"))
	var over_one := exact_request.validate()
	_assert(not over_one.valid, "one extra militia should reject list")
	_assert(_contains_error(over_one.errors, "超出领导力 1 点"), "one extra militia should report one point overuse")

	var duplicate := _make_army("duplicate", "player", 150)
	duplicate.units.append(BattleUnitData.new("dup", "militia", "player"))
	duplicate.units.append(BattleUnitData.new("dup", "militia", "player"))
	var duplicate_request := BattleRequest.new("duplicate_case", 1)
	duplicate_request.armies = [duplicate]
	_assert(not duplicate_request.validate().valid, "duplicate personnel ids must reject request")

	var unknown := _make_army("unknown", "player", 150)
	unknown.units.append(BattleUnitData.new("unknown_001", "not_a_unit", "player"))
	var unknown_request := BattleRequest.new("unknown_case", 1)
	unknown_request.armies = [unknown]
	_assert(not unknown_request.validate().valid, "unknown unit type must reject request")

	var multi_request := BattleRequest.new("multi_army", 1)
	for army_index in range(3):
		multi_request.armies.append(_make_full_army("multi_player_%d" % army_index, "player"))
	for army_index in range(2):
		multi_request.armies.append(_make_full_army("multi_enemy_%d" % army_index, "enemy"))
	var multi_validation := multi_request.validate()
	_assert(multi_validation.valid, "three-versus-two full armies should validate")
	_assert(multi_validation.total_personnel == 755, "three player armies and two enemy armies should load 453 and 302 personnel")
	_assert(BattleScene.recommended_map_size(multi_request).x > 64.0, "multi-army request should expand grass width")

	var hero_data := BattleUnitData.new("hero_move_test", "hero", "player", true)
	var hero_unit := BattleUnit.new()
	hero_unit.setup(hero_data, true, Vector2.ZERO)
	_assert(hero_unit.is_commandable(), "player hero should accept movement commands")
	hero_unit.issue_move(Vector2(6.0, 4.0), true)
	_assert(hero_unit.position == Vector2(6.0, 4.0), "deployment movement should teleport hero instantly")
	hero_unit.free()

	var group_scene := BattleScene.new()
	var group_unit := BattleUnit.new()
	group_unit.setup(BattleUnitData.new("group_ui_unit", "militia", "player"), true, Vector2.ZERO)
	group_scene.units = [group_unit]
	group_scene.control_groups[1] = ["group_ui_unit"]
	var group_info: Array[Dictionary] = group_scene.get_control_group_info()
	_assert(group_info.size() == 9 and int(group_info[0].count) == 1, "control group UI data should report saved member count")
	group_scene.free()
	group_unit.free()

	for formation_id in BattleFormationLibrary.PRESETS:
		var offsets := BattleFormationLibrary.offsets(formation_id, 9)
		_assert(offsets.size() == 9, "%s should return one position per selected unit" % formation_id)
	_assert(BattleFormationLibrary.offsets("circle", 9)[0] != BattleFormationLibrary.offsets("circle", 9)[1], "circle preset should distribute units")
	_assert(BattleFormationLibrary.offsets("wedge", 6)[0] != BattleFormationLibrary.offsets("wedge", 6)[5], "wedge preset should widen by rows")
	var circle_positions: Array[Vector2] = BattleFormationLibrary.offsets("circle", 8)
	var moved_circle := BattleScene.translated_targets(circle_positions, Vector2(12.0, 8.0))
	_assert(moved_circle.size() == circle_positions.size(), "moving a formation should preserve one target per unit")
	_assert(is_equal_approx(moved_circle[0].distance_to(moved_circle[1]), circle_positions[0].distance_to(circle_positions[1])), "moving a formation should preserve relative spacing")
	var overlapping_targets: Array[Vector2] = [Vector2.ZERO, Vector2(0.5, 0.0), Vector2(0.0, 0.5)]
	var collision_radii: Array[float] = [0.75, 0.75, 0.75]
	var separated_targets := BattleFormationLibrary.resolve_overlaps(overlapping_targets, collision_radii, 0.35)
	for i in range(separated_targets.size()):
		for j in range(i + 1, separated_targets.size()):
			_assert(separated_targets[i].distance_to(separated_targets[j]) >= 1.84, "formation targets should respect collision volume")
	var runtime_scene := BattleScene.new()
	var runtime_world := BattleWorld.new()
	runtime_world.setup(Vector2(64.0, 64.0))
	runtime_scene.battle_world = runtime_world
	runtime_scene.battle_active = true
	var runtime_a := _make_unit("runtime_a", "militia", "player", Vector2.ZERO)
	var runtime_b := _make_unit("runtime_b", "militia", "enemy", Vector2.ZERO)
	runtime_scene.units = [runtime_a, runtime_b]
	runtime_scene._resolve_runtime_collisions()
	_assert(runtime_a.position.distance_to(runtime_b.position) >= runtime_a.collision_radius + runtime_b.collision_radius + BattleScene.FORMATION_COLLISION_GAP, "runtime movement should separate overlapping live units")
	runtime_a.free()
	runtime_b.free()
	runtime_scene.free()
	runtime_world.free()
	var movement_scene := BattleScene.new()
	var movement_world := BattleWorld.new()
	movement_world.setup(Vector2(64.0, 64.0))
	movement_scene.battle_world = movement_world
	movement_scene.battle_active = true
	var moving_units: Array = []
	for index in range(24):
		var start_x := float(index % 8) * 1.4 - 4.9
		var start_y := float(index / 8) * 1.4 + 10.0
		var moving_unit := _make_unit("moving_%02d" % index, "militia", "player", Vector2(start_x, start_y))
		moving_units.append(moving_unit)
	movement_scene.units = moving_units
	var movement_targets := movement_scene._compact_move_targets(moving_units, Vector2(0.0, -8.0))
	movement_scene._issue_formation_move(moving_units, movement_targets, Vector2(0.0, -8.0), false)
	for _frame in range(480):
		for moving_unit in moving_units:
			moving_unit._process(1.0 / 60.0)
		movement_scene._resolve_runtime_collisions()
	var movement_min_distance := INF
	for i in range(moving_units.size()):
		for j in range(i + 1, moving_units.size()):
			movement_min_distance = minf(movement_min_distance, moving_units[i].position.distance_to(moving_units[j].position))
	_assert(movement_min_distance >= 0.99, "moving formation should preserve collision-safe spacing")
	var settled_targets := 0
	for moving_unit in moving_units:
		if moving_unit.command_target == Vector2.INF:
			settled_targets += 1
	_assert(settled_targets == moving_units.size(), "moving formation should settle every unit into a final slot")
	for moving_unit in moving_units:
		moving_unit.free()
	movement_scene.free()
	movement_world.free()
	var data_with_collision := BattleUnitData.new("collision_test", "militia", "player")
	_assert(is_equal_approx(data_with_collision.collision_radius, 0.42), "unit data should expose a collision radius")
	var deployment_controller := BattleDeploymentController.new()
	var deployment_unit := BattleUnit.new()
	deployment_unit.setup(BattleUnitData.new("deployment_test", "militia", "player"), true, Vector2(0.0, 16.0))
	deployment_controller.capture_default([deployment_unit])
	deployment_controller.push_snapshot([deployment_unit])
	deployment_unit.teleport_to(Vector2(4.0, 20.0))
	_assert(deployment_controller.undo([deployment_unit]), "deployment undo should restore a prior snapshot")
	_assert(deployment_unit.position == Vector2(0.0, 16.0), "deployment undo should restore the previous position")
	deployment_unit.teleport_to(Vector2(8.0, 24.0))
	_assert(deployment_controller.restore_default([deployment_unit]), "deployment reset should restore default positions")
	_assert(deployment_unit.position == Vector2(0.0, 16.0), "deployment reset should restore the default position")
	var deployment_world := BattleWorld.new()
	deployment_world.setup(Vector2(64.0, 64.0))
	_assert(deployment_world.deployment_rect_for("player").has_point(Vector2(0.0, 16.0)), "player deployment zone should include the southern setup area")
	_assert(not deployment_world.deployment_rect_for("player").has_point(Vector2(0.0, -16.0)), "player deployment zone should reject the enemy side")
	_assert(deployment_world.deployment_rect_for("enemy").has_point(Vector2(0.0, -16.0)), "enemy deployment zone should include the northern setup area")
	deployment_world.free()
	deployment_unit.free()

	var roster_request := BattleRequest.new("roster_case", 1)
	var roster_army := _make_army("roster", "player", 150)
	roster_army.units.append(BattleUnitData.new("roster_soldier", "militia", "player"))
	roster_request.armies = [roster_army]
	var roster_controller := BattleDeploymentController.new()
	var roster_unit := BattleUnit.new()
	roster_unit.setup(BattleUnitData.new("roster_soldier", "militia", "player"), true, Vector2.ZERO)
	var roster_result := roster_controller.verify_roster(roster_request, [roster_unit])
	_assert(roster_result.valid == false, "roster check should detect a missing hero")
	_assert(roster_result.expected_count == 2 and roster_result.actual_count == 1, "roster check should report expected and actual counts")
	var roster_hero := BattleUnit.new()
	roster_hero.setup(BattleUnitData.new("roster_hero", "hero", "player", true), true, Vector2.ZERO)
	var complete_roster := roster_controller.verify_roster(roster_request, [roster_hero, roster_unit])
	_assert(complete_roster.valid, "roster check should accept a complete matching roster")
	var duplicate_roster := roster_controller.verify_roster(roster_request, [roster_hero, roster_unit, roster_unit])
	_assert(not duplicate_roster.valid, "roster check should reject duplicate scene personnel")
	roster_hero.free()
	roster_unit.free()

func _make_army(id: String, faction: String, leadership: int) -> BattleArmyData:
	var hero := BattleHeroData.new(id + "_hero", id + " hero", faction)
	hero.base_leadership = leadership
	return BattleArmyData.new(id, faction, "player", hero)

func _make_full_army(id: String, faction: String) -> BattleArmyData:
	var army := _make_army(id, faction, 150)
	if faction != "player":
		army.control_mode = "enemy_ai"
	for i in range(150):
		army.units.append(BattleUnitData.new("%s_soldier_%03d" % [id, i], "militia", faction))
	return army

func _contains_error(errors: Array, expected: String) -> bool:
	for error in errors:
		if str(error).find(expected) >= 0:
			return true
	return false

func _make_unit(id: String, type_id: String, faction: String, start_position: Vector2) -> BattleUnit:
	var unit := BattleUnit.new()
	unit.setup(BattleUnitData.new(id, type_id, faction), faction == "player", start_position)
	return unit
