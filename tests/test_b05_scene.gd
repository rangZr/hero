extends SceneTree

const BattleSceneScript = preload("res://scripts/battle_scene.gd")

func _initialize() -> void:
	call_deferred("_run_scene_test")

func _run_scene_test() -> void:
	var scene: BattleScene = BattleSceneScript.new()
	root.add_child(scene)
	await process_frame
	_assert(scene.battle_active, "BattleScene should load the independent practice request")
	_assert(scene.deployment_mode, "BattleScene should start in deployment mode")
	scene.begin_battle()
	_assert(not scene.deployment_mode, "begin_battle should leave deployment mode")
	_assert(scene.ai_system.running, "begin_battle should start BattleAISystem")
	scene.ai_system.tick(0.25)
	var enemy_orders := 0
	for unit in scene.units:
		if unit.data.faction_id == "enemy" and unit.attack_target != null:
			enemy_orders += 1
	_assert(enemy_orders > 0, "enemy_ai should issue orders through BattleScene integration")
	print("B05_SCENE_TEST_PASS orders=%d" % enemy_orders)
	scene.free()
	quit(0)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)
