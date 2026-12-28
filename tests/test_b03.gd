extends SceneTree

const BattleCombatSystemScript = preload("res://scripts/battle_combat_system.gd")

var failures: Array[String] = []

func _initialize() -> void:
	_run_tests()
	if failures.is_empty():
		print("B03_TESTS_PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("B03_TESTS_FAIL %d" % failures.size())
		quit(1)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run_tests() -> void:
	var veteran_data := BattleUnitData.new("veteran_data", "veteran", "player")
	_assert(is_equal_approx(veteran_data.max_health, 75.0), "veteran health should come from data")
	_assert(is_equal_approx(veteran_data.attack_damage, 18.0), "veteran damage should come from data")
	_assert(is_equal_approx(veteran_data.attack_interval, 4.0), "veteran interval should come from data")
	_assert(veteran_data.is_ranged, "veteran should be ranged")

	var front_target := _make_unit("front_target", "militia", "enemy", Vector2(10.0, 0.0))
	front_target.facing = Vector2(-1.0, 0.0)
	var ranged_attacker := _make_unit("ranged_attacker", "veteran", "player", Vector2(0.0, 0.0))
	var front_combat: Variant = _make_combat([front_target, ranged_attacker])
	front_combat.start()
	front_combat.step(1.0 / 30.0)
	_assert(is_equal_approx(front_target.health, 100.0 - 18.0 * 0.55), "front shield should reduce ranged damage")
	front_combat.free()
	front_target.free()
	ranged_attacker.free()

	var rear_target := _make_unit("rear_target", "militia", "enemy", Vector2(10.0, 0.0))
	rear_target.facing = Vector2(1.0, 0.0)
	var rear_attacker := _make_unit("rear_attacker", "veteran", "player", Vector2(0.0, 0.0))
	var rear_combat: Variant = _make_combat([rear_target, rear_attacker])
	rear_combat.start()
	rear_combat.step(1.0 / 30.0)
	_assert(is_equal_approx(rear_target.health, 100.0 - 18.0), "side or rear shield should take full ranged damage")
	rear_combat.free()
	rear_target.free()
	rear_attacker.free()

	var sync_player_data := BattleUnitData.new("sync_player_data", "hero", "player", true)
	sync_player_data.max_health = 40.0
	sync_player_data.attack_damage = 10.0
	sync_player_data.attack_interval = 0.1
	var sync_enemy_data := BattleUnitData.new("sync_enemy_data", "hero", "enemy", true)
	sync_enemy_data.max_health = 40.0
	sync_enemy_data.attack_damage = 10.0
	sync_enemy_data.attack_interval = 0.1
	var sync_player := _make_unit_from_data(sync_player_data, Vector2(0.0, 0.0))
	var sync_enemy := _make_unit_from_data(sync_enemy_data, Vector2(1.0, 0.0))
	var sync_combat: Variant = _make_combat([sync_player, sync_enemy])
	sync_combat.start()
	sync_combat.step(1.0 / 30.0)
	_assert(sync_player.health < sync_player.max_health and sync_enemy.health < sync_enemy.max_health, "same step should collect and apply attacks for both sides")
	sync_combat.free()
	sync_player.free()
	sync_enemy.free()

	var routed := _make_unit("routed", "militia", "player", Vector2(0.0, 0.0))
	var distant_enemy := _make_unit("distant_enemy", "militia", "enemy", Vector2(20.0, 0.0))
	routed.set_morale(10.0)
	var routed_radius := routed.base_collision_radius
	_assert(is_equal_approx(routed.collision_radius, 0.0), "routed units should clear collision volume")
	routed.collision_radius = 0.0
	routed.start_regroup()
	_assert(is_equal_approx(routed.collision_radius, routed_radius), "regrouping should restore the unit collision radius")
	routed.finish_regroup()
	routed.set_morale(10.0)
	var regroup_combat: Variant = _make_combat([routed, distant_enemy])
	regroup_combat.start()
	for i in range(360):
		regroup_combat.step(1.0 / 30.0)
	_assert(not routed.routed and not routed.regrouping and routed.morale >= 60.0, "safe routed unit should complete regroup")
	regroup_combat.free()
	routed.free()
	distant_enemy.free()

	var enemy_collision := _make_unit("enemy_collision", "militia", "enemy", Vector2.ZERO)
	_assert(enemy_collision.collision_radius > 0.0, "enemy units should have collision volume")
	var normal_collision_radius := enemy_collision.base_collision_radius
	enemy_collision.collision_radius = 0.0
	enemy_collision.ensure_collision_radius()
	_assert(is_equal_approx(enemy_collision.collision_radius, normal_collision_radius), "normal living units should restore their collision volume")
	var fallen_damage := enemy_collision.apply_damage(enemy_collision.max_health, 0.0)
	_assert(fallen_damage > 0.0 and enemy_collision.fallen, "lethal damage should mark the unit fallen")
	_assert(is_equal_approx(enemy_collision.collision_radius, 0.0), "fallen units should lose collision volume")
	_assert(not enemy_collision.is_selectable() and is_equal_approx(enemy_collision.selection_radius(), 0.0), "fallen units should not be selectable")
	var fallen_scene := BattleScene.new()
	fallen_scene.units = [enemy_collision]
	_assert(fallen_scene._pick_unit(Vector2.ZERO) == null, "fallen units should not be picked")
	fallen_scene.free()
	enemy_collision.free()

	var scattered := _make_unit("scattered", "militia", "enemy", Vector2.ZERO)
	scattered.mark_scattered()
	_assert(is_equal_approx(scattered.collision_radius, 0.0), "scattered units should lose collision volume")
	scattered.ensure_collision_radius()
	_assert(is_equal_approx(scattered.collision_radius, 0.0), "scattered units should keep zero collision volume")
	scattered.free()

	var attack_player := _make_unit("attack_player", "militia", "player", Vector2(0.0, 0.0))
	var attack_enemy := _make_unit("attack_enemy", "militia", "enemy", Vector2(2.0, 0.0))
	attack_player.set_attack_target(attack_enemy)
	var attack_combat: Variant = _make_combat([attack_player, attack_enemy])
	attack_combat.start()
	attack_combat.step(1.0 / 30.0)
	_assert(attack_enemy.health < attack_enemy.max_health, "explicit attack target should be preferred by combat system")
	var attack_scene := BattleScene.new()
	var attack_player_2 := _make_unit("attack_player_2", "militia", "player", Vector2(0.0, 1.0))
	var surround_targets: Array[Vector2] = attack_scene._surround_targets([attack_player, attack_player_2], attack_enemy)
	_assert(surround_targets.size() == 2, "attack command should create one surround target per unit")
	_assert(surround_targets[0].distance_to(attack_enemy.position) > attack_enemy.collision_radius + attack_player.collision_radius, "surround target should not overlap the enemy")
	attack_scene.free()
	attack_combat.free()
	attack_player.free()
	attack_player_2.free()
	attack_enemy.free()

	var crowd_scene := BattleScene.new()
	var crowd_world := BattleWorld.new()
	crowd_world.setup(Vector2(64.0, 64.0))
	crowd_scene.battle_world = crowd_world
	var crowd_target := _make_unit("crowd_target", "militia", "enemy", Vector2.ZERO)
	var crowd_units: Array = []
	for i in range(24):
		crowd_units.append(_make_unit("crowd_attacker_%02d" % i, "militia", "player", Vector2(-8.0 + float(i % 6), 10.0 + float(i / 6))))
	crowd_scene.units = crowd_units.duplicate()
	crowd_scene.units.append(crowd_target)
	var crowd_targets: Array[Vector2] = crowd_scene._surround_targets(crowd_units, crowd_target)
	_assert(crowd_targets.size() == crowd_units.size(), "large attack group should receive one distinct surround target per unit")
	for i in range(crowd_targets.size()):
		for j in range(i + 1, crowd_targets.size()):
			_assert(crowd_targets[i].distance_to(crowd_targets[j]) >= crowd_units[i].collision_radius + crowd_units[j].collision_radius + BattleScene.FORMATION_COLLISION_GAP - 0.01, "large attack group targets should remain collision separated")
	crowd_scene.free()
	crowd_world.free()
	for unit in crowd_units:
		unit.free()
	crowd_target.free()

	var path_scene := BattleScene.new()
	var path_world := BattleWorld.new()
	path_world.setup(Vector2(64.0, 64.0))
	path_scene.battle_world = path_world
	var path_attacker := _make_unit("path_attacker", "militia", "player", Vector2(0.0, 12.0))
	var path_front := _make_unit("path_front", "militia", "enemy", Vector2(0.0, 0.0))
	var path_target := _make_unit("path_target", "militia", "enemy", Vector2(0.0, -3.0))
	path_scene.units = [path_attacker, path_front, path_target]
	var attack_path: Array[Vector2] = path_scene._build_attack_path(path_attacker, Vector2(0.0, -5.0), path_target)
	_assert(attack_path.size() > 1, "rear attack should create a multi-waypoint path around the enemy formation")
	var path_start := path_attacker.position
	for waypoint in attack_path:
		_assert(path_scene._attack_segment_clear(path_attacker, path_start, waypoint, "player"), "attack waypoint segment should not cross an enemy collision volume")
		path_start = waypoint
	path_scene.free()
	path_world.free()
	path_attacker.free()
	path_front.free()
	path_target.free()

	var scene_for_target_check := BattleScene.new()
	var target_world := BattleWorld.new()
	target_world.setup(Vector2(64.0, 64.0))
	scene_for_target_check.battle_world = target_world
	scene_for_target_check.current_request = BattleDataProvider.new().new_battle_request()
	scene_for_target_check.deployment_mode = true
	var target_unit := _make_unit("target_check", "militia", "player", Vector2(0.0, 16.0))
	var target_error: String = scene_for_target_check._targets_validation_error([target_unit], [Vector2(0.0, -16.0)])
	_assert(target_error == "enemy_deployment_zone", "enemy deployment clicks should report enemy territory separately")
	var compact_a := _make_unit("compact_a", "militia", "player", Vector2(-10.0, 16.0))
	var compact_b := _make_unit("compact_b", "militia", "player", Vector2(10.0, 16.0))
	var compact_scene := BattleScene.new()
	var compact_targets: Array[Vector2] = compact_scene._compact_move_targets([compact_a, compact_b], Vector2(0.0, 16.0))
	_assert(compact_targets.size() == 2, "right click regroup should create one target per selected unit")
	_assert(compact_targets[0].distance_to(compact_targets[1]) < compact_a.position.distance_to(compact_b.position), "right click regroup should compact the selected units")
	compact_a.free()
	compact_b.free()
	compact_scene.free()
	target_unit.free()
	target_world.free()
	scene_for_target_check.free()

	var surround_target := _make_unit("surround_target", "militia", "player", Vector2.ZERO)
	var surround_units: Array = [surround_target]
	var surround_angles := [0.0, PI * 0.5, PI, PI * 1.5, PI * 1.75]
	for i in range(surround_angles.size()):
		surround_units.append(_make_unit("surround_enemy_%d" % i, "militia", "enemy", Vector2.RIGHT.rotated(float(surround_angles[i])) * 3.2))
	var surround_combat: Variant = _make_combat(surround_units)
	surround_combat.start()
	surround_combat.step(1.0 / 30.0)
	_assert(surround_target.morale <= 80.0, "five occupied sectors should apply initial surround morale loss")
	surround_combat.free()
	for unit in surround_units:
		unit.free()

	var duel_player_data := BattleUnitData.new("duel_player_data", "hero", "player", true)
	duel_player_data.max_health = 10.0
	duel_player_data.attack_damage = 20.0
	duel_player_data.attack_interval = 0.1
	var duel_enemy_data := BattleUnitData.new("duel_enemy_data", "hero", "enemy", true)
	duel_enemy_data.max_health = 10.0
	duel_enemy_data.attack_damage = 20.0
	duel_enemy_data.attack_interval = 0.1
	var duel_player := _make_unit_from_data(duel_player_data, Vector2(0.0, 0.0))
	var duel_enemy := _make_unit_from_data(duel_enemy_data, Vector2(1.0, 0.0))
	var duel_combat: Variant = _make_combat([duel_player, duel_enemy])
	duel_combat.start()
	duel_combat.step(1.0 / 30.0)
	var duel_result: BattleResult = duel_combat.last_result
	_assert(duel_result != null, "battle should emit a result when both sides fall")
	if duel_result != null:
		_assert(duel_result.outcome == "draw", "simultaneous defeat should be a draw")
		_assert(duel_result.fallen_ids.size() == 2, "result should contain both fallen heroes")
	duel_combat.free()
	duel_player.free()
	duel_enemy.free()

func _make_unit(id: String, type_id: String, faction: String, start_position: Vector2) -> BattleUnit:
	return _make_unit_from_data(BattleUnitData.new(id, type_id, faction), start_position)

func _make_unit_from_data(data: BattleUnitData, start_position: Vector2) -> BattleUnit:
	var unit := BattleUnit.new()
	unit.setup(data, data.faction_id == "player", start_position)
	return unit

func _make_combat(unit_array: Array) -> Variant:
	var combat: Variant = BattleCombatSystemScript.new()
	combat.setup(unit_array, "test_b03", Rect2(-64.0, -64.0, 128.0, 128.0))
	return combat

