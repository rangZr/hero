extends SceneTree

const BattleSpellSystemScript = preload("res://scripts/battle_spell_system.gd")
const BattleCombatSystemScript = preload("res://scripts/battle_combat_system.gd")

var failures: Array[String] = []

func _initialize() -> void:
	_run_tests()
	if failures.is_empty():
		print("B04_TESTS_PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("B04_TESTS_FAIL %d" % failures.size())
		quit(1)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run_tests() -> void:
	var hero := _make_unit("hero", "hero", "player", true, Vector2(0.0, 0.0))
	var soldier := _make_unit("soldier", "militia", "player", false, Vector2(4.0, 0.0))
	var enemy := _make_unit("enemy", "militia", "enemy", false, Vector2(24.0, 0.0))
	var spell_system: BattleSpellSystem = BattleSpellSystemScript.new()
	spell_system.setup([hero, soldier, enemy])
	spell_system.configure_hero(hero, 150)
	_assert(is_equal_approx(spell_system.get_battle_spirit("player"), 35.0), "each army should start with 35 battle spirit")
	_assert(is_equal_approx(hero.command_radius, 17.5), "150 leadership should create a 17.5m command radius")
	_assert(is_equal_approx(spell_system.morale_loss_multiplier(soldier), 0.85), "unit in a living hero aura should take 0.85 morale loss")
	soldier.position = Vector2(20.0, 0.0)
	_assert(is_equal_approx(spell_system.morale_loss_multiplier(soldier), 1.0), "unit outside command radius should have normal morale loss")
	soldier.position = Vector2(4.0, 0.0)
	hero.apply_damage(hero.max_health, 0.0)
	_assert(is_equal_approx(spell_system.morale_loss_multiplier(soldier), 1.0), "fallen hero should immediately clear the aura")

	var hero2 := _make_unit("hero2", "hero", "player", true, Vector2(0.0, 0.0))
	var soldier2 := _make_unit("soldier2", "militia", "player", false, Vector2(3.0, 0.0))
	var enemy2 := _make_unit("enemy2", "militia", "enemy", false, Vector2(30.0, 0.0))
	var system2: BattleSpellSystem = BattleSpellSystemScript.new()
	system2.setup([hero2, soldier2, enemy2])
	system2.configure_hero(hero2, 150)
	soldier2.set_morale(50.0)
	var rally := system2.cast("rally", "player", Vector2(3.0, 0.0))
	_assert(bool(rally.valid), "rally should succeed with 35 spirit and a valid target")
	_assert(is_equal_approx(soldier2.morale, 75.0), "rally should restore 25 morale to steady or wavering units")
	_assert(is_equal_approx(system2.get_battle_spirit("player"), 5.0), "rally should consume 30 spirit")
	_assert(system2.get_cooldown("rally", "player") > 24.0, "rally should start its cooldown")
	var haste_insufficient := system2.can_cast("haste", "player", Vector2(3.0, 0.0))
	_assert(str(haste_insufficient.reason) == "insufficient_spirit", "haste should report insufficient spirit after rally")
	var rally_cooldown := system2.can_cast("rally", "player", Vector2(3.0, 0.0))
	_assert(str(rally_cooldown.reason) == "cooldown", "recasting rally during cooldown should fail")

	var hero3 := _make_unit("hero3", "hero", "player", true, Vector2(0.0, 0.0))
	var soldier3 := _make_unit("soldier3", "militia", "player", false, Vector2(3.0, 0.0))
	var enemy3 := _make_unit("enemy3", "militia", "enemy", false, Vector2(30.0, 0.0))
	var system3: BattleSpellSystem = BattleSpellSystemScript.new()
	system3.setup([hero3, soldier3, enemy3])
	system3.configure_hero(hero3, 150)
	var haste := system3.cast("haste", "player", Vector2(3.0, 0.0))
	_assert(bool(haste.valid), "haste should succeed with 35 spirit")
	_assert(is_equal_approx(soldier3.speed_modifier, 1.25), "haste should increase controllable unit speed by 25 percent")
	_assert(is_equal_approx(soldier3.haste_time, 6.0), "haste should last six seconds")
	var combat: BattleCombatSystem = BattleCombatSystemScript.new()
	combat.setup([hero3, soldier3, enemy3], "test_b04", Rect2(-64.0, -64.0, 128.0, 128.0))
	combat.start()
	for i in range(180):
		combat.step(1.0 / 30.0)
	_assert(is_equal_approx(soldier3.speed_modifier, 1.0), "haste speed should return to normal after six seconds")
	_assert(is_equal_approx(soldier3.haste_time, 0.0), "haste timer should expire after six seconds")

	var hero4 := _make_unit("hero4", "hero", "player", true, Vector2(0.0, 0.0))
	var soldier4 := _make_unit("soldier4", "militia", "player", false, Vector2(3.0, 0.0))
	var enemy4 := _make_unit("enemy4", "militia", "enemy", false, Vector2(30.0, 0.0))
	var system4: BattleSpellSystem = BattleSpellSystemScript.new()
	system4.setup([hero4, soldier4, enemy4])
	system4.configure_hero(hero4, 150)
	system4.tick(5.0, true)
	_assert(is_equal_approx(system4.get_battle_spirit("player"), 38.0), "five seconds of effective battle should grant three spirit")

	var pursuer := _make_unit("pursuer", "militia", "player", false, Vector2(0.0, 0.0))
	var first_enemy := _make_unit("first_enemy", "militia", "enemy", false, Vector2(1.0, 0.0))
	var nearby_enemy := _make_unit("nearby_enemy", "militia", "enemy", false, Vector2(7.0, 0.0))
	pursuer.attack_damage = 200.0
	pursuer.attack_interval = 0.1
	first_enemy.max_health = 10.0
	first_enemy.health = 10.0
	first_enemy.attack_damage = 0.0
	nearby_enemy.attack_damage = 0.0
	var pursuit_combat: BattleCombatSystem = BattleCombatSystemScript.new()
	pursuit_combat.setup([pursuer, first_enemy, nearby_enemy], "test_b04_pursuit", Rect2(-64.0, -64.0, 128.0, 128.0))
	pursuit_combat.start()
	pursuit_combat.step(1.0 / 30.0)
	_assert(first_enemy.fallen, "the current opponent should be defeated by the first attack")
	for i in range(4):
		pursuit_combat.step(1.0 / 30.0)
	_assert(pursuer.attack_target == nearby_enemy, "after a kill the unit should acquire the nearest living enemy")
	_assert(pursuer.command_target != Vector2.INF, "after acquiring a new target the unit should move forward to engage it")

	var snap_scene := BattleScene.new()
	var snap_enemy := _make_unit("snap_enemy", "militia", "enemy", false, Vector2(0.0, 0.0))
	snap_scene.units = [snap_enemy]
	_assert(snap_scene._pick_attack_target(Vector2(2.0, 0.0)) == snap_enemy, "clicking near an enemy should snap to the nearby attack target")

	var chase_unit := _make_unit("chase_unit", "militia", "player", false, Vector2(0.0, 0.0))
	var routed_enemy := _make_unit("routed_enemy", "militia", "enemy", false, Vector2(7.0, 0.0))
	routed_enemy.set_morale(10.0)
	chase_unit.set_attack_target(routed_enemy)
	var chase_combat: BattleCombatSystem = BattleCombatSystemScript.new()
	chase_combat.setup([chase_unit, routed_enemy], "test_b04_routed_chase", Rect2(-64.0, -64.0, 128.0, 128.0))
	chase_combat.start()
	chase_combat.step(1.0 / 30.0)
	_assert(is_equal_approx(routed_enemy.collision_radius, 0.0), "routed units should have no collision volume")
	_assert(chase_unit.attack_target == routed_enemy and chase_unit.command_target != Vector2.INF, "right-click pursuit should advance toward a routed target")
	chase_unit.set_player_move_waypoints([Vector2(4.0, 4.0)])
	_assert(chase_unit.attack_target == null and not chase_unit.auto_engage and chase_unit.command_target != Vector2.INF, "direct player movement should override automatic routed-unit pursuit")
	var routed_path_scene := BattleScene.new()
	var routed_path_world := BattleWorld.new()
	routed_path_world.setup(Vector2(64.0, 64.0))
	routed_path_scene.battle_world = routed_path_world
	routed_path_scene.units = [chase_unit, routed_enemy]
	_assert(routed_path_scene._attack_segment_clear(chase_unit, chase_unit.position, routed_enemy.position, "player"), "attack paths should pass through routed units with zero collision volume")

	for node in [spell_system, system2, system3, system4, combat, pursuit_combat, chase_combat, snap_scene, routed_path_scene, routed_path_world, hero, soldier, enemy, hero2, soldier2, enemy2, hero3, soldier3, enemy3, hero4, soldier4, enemy4, pursuer, first_enemy, nearby_enemy, snap_enemy, chase_unit, routed_enemy]:
		if is_instance_valid(node):
			node.free()

func _make_unit(id: String, type_id: String, faction: String, is_hero: bool, start_position: Vector2) -> BattleUnit:
	var data := BattleUnitData.new(id, type_id, faction, is_hero)
	var unit := BattleUnit.new()
	unit.setup(data, faction == "player", start_position)
	return unit
