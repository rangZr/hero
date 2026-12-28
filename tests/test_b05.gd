extends SceneTree

const BattleAISystemScript = preload("res://scripts/battle_ai_system.gd")
const BattleCombatSystemScript = preload("res://scripts/battle_combat_system.gd")

var failures: Array[String] = []

func _initialize() -> void:
	_run_tests()
	if failures.is_empty():
		print("B05_TESTS_PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("B05_TESTS_FAIL %d" % failures.size())
		quit(1)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run_tests() -> void:
	var player := _make_unit("player_001", "player", Vector2(0.0, 0.0), true)
	var enemy := _make_unit("enemy_001", "enemy", Vector2(30.0, 0.0), false)
	var player_army := BattleArmyData.new("army_player", "player", "player")
	var enemy_army := BattleArmyData.new("army_enemy", "enemy", "enemy_ai")
	var units: Array = [player, enemy]
	var ai: BattleAISystem = BattleAISystemScript.new()
	ai.setup(units, [player_army, enemy_army], Rect2(-40.0, -40.0, 80.0, 80.0))
	ai.start()
	ai.tick(0.25)
	_assert(enemy.attack_target == player, "enemy_ai should acquire the nearest player unit")
	_assert(enemy.auto_engage, "enemy_ai orders should enable continuous engagement")
	_assert(enemy.command_target != Vector2.INF, "enemy_ai should receive an approach movement target")
	_assert(player.command_target == Vector2.INF, "player units must not be rewritten by the AI system")
	_assert(not ai.events.is_empty(), "AI decisions should leave a lightweight event record")

	# Once the target is in melee range, the AI keeps the target but stops
	# pushing a movement command. CombatSystem can attack it on the next step.
	enemy.position = Vector2(1.0, 0.0)
	ai.tick(0.25)
	_assert(enemy.attack_target == player, "AI should keep a valid target inside attack range")
	_assert(enemy.command_target == Vector2.INF, "AI should stop moving after entering attack range")

	# A fallen target is invalid and must be replaced by another nearby enemy.
	var second_player := _make_unit("player_002", "player", Vector2(2.0, 0.0), false)
	units.append(second_player)
	player.apply_damage(player.max_health, 0.0)
	ai.setup(units, [player_army, enemy_army], Rect2(-40.0, -40.0, 80.0, 80.0))
	ai.start()
	ai.tick(0.25)
	_assert(enemy.attack_target == second_player, "AI should retarget after its current target falls")

	# Routed units can be pursued, but cannot become a normal formation target
	# while a living opponent is available.
	second_player.set_morale(10.0)
	var third_player := _make_unit("player_003", "player", Vector2(3.0, 0.0), false)
	units.append(third_player)
	ai.setup(units, [player_army, enemy_army], Rect2(-40.0, -40.0, 80.0, 80.0))
	ai.start()
	ai.tick(0.25)
	_assert(enemy.attack_target == third_player, "AI should prefer a living combat unit over a routed unit")
	third_player.apply_damage(third_player.max_health, 0.0)
	ai.setup(units, [player_army, enemy_army], Rect2(-40.0, -40.0, 80.0, 80.0))
	ai.start()
	ai.tick(0.25)
	_assert(enemy.attack_target == second_player, "AI should pursue a routed unit when no normal target remains")

	# Ally AI is autonomous and still cannot be controlled through the player
	# commandability gate.
	var ally := _make_unit("ally_001", "ally", Vector2(20.0, 0.0), false)
	var ally_army := BattleArmyData.new("army_ally", "ally", "ally_ai")
	var ally_ai: BattleAISystem = BattleAISystemScript.new()
	ally_ai.setup([ally, second_player], [ally_army, player_army], Rect2(-40.0, -40.0, 80.0, 80.0))
	ally_ai.start()
	ally_ai.tick(0.25)
	_assert(ally.attack_target == second_player, "ally_ai should acquire an opposing faction")
	_assert(not ally.is_commandable(), "ally_ai units must remain outside player control")

	# The combat system can consume AI orders without changing leadership or
	# strategic army data.
	var combat := BattleCombatSystemScript.new()
	var leadership_before := enemy_army.leadership_used()
	combat.setup([player, enemy, second_player], "test_b05", Rect2(-40.0, -40.0, 80.0, 80.0))
	combat.start()
	combat.step(1.0 / 30.0)
	_assert(enemy_army.leadership_used() == leadership_before, "AI combat must not modify army leadership data")

	# The quick-battle ranged unit uses the shared temporary model and direct
	# damage calculation. No projectile node is required for the first pass.
	var ranged_data := BattleUnitData.new("ranged_001", "ranged", "player", false)
	var ranged := BattleUnit.new()
	ranged.setup(ranged_data, true, Vector2(0.0, 0.0))
	var ranged_target := _make_unit("ranged_target", "enemy", Vector2(30.0, 0.0), false)
	var ranged_combat: BattleCombatSystem = BattleCombatSystemScript.new()
	ranged_combat.setup([ranged, ranged_target], "test_b05_ranged", Rect2(-40.0, -40.0, 80.0, 80.0))
	ranged_combat.start()
	ranged_combat.step(1.0 / 30.0)
	_assert(ranged.is_ranged, "the new ranged soldier should be marked as ranged")
	_assert(is_equal_approx(ranged.attack_range, 40.0), "the new ranged soldier should use a 40 meter range")
	_assert(ranged_target.health < ranged_target.max_health, "a ranged soldier should damage a target without projectile presentation")
	# A ranged unit that was already moving must cancel that movement as soon as
	# an enemy enters its attack range, then remain facing the target.
	ranged.set_move_target(Vector2(20.0, 0.0))
	ranged_combat.step(1.0 / 30.0)
	_assert(ranged.command_target == Vector2.INF, "ranged unit should stop its movement inside attack range")
	_assert(ranged.facing.x > 0.0, "ranged unit should face the target while firing")

	for node in [ai, ally_ai, combat, ranged_combat, player, enemy, second_player, third_player, ally, ranged, ranged_target]:
		if is_instance_valid(node):
			node.free()

func _make_unit(id: String, faction: String, start_position: Vector2, controllable: bool) -> BattleUnit:
	var data := BattleUnitData.new(id, "militia", faction, false)
	var unit := BattleUnit.new()
	unit.setup(data, controllable, start_position)
	return unit
