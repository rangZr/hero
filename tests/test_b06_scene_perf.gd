extends SceneTree

const BattleSceneScript = preload("res://scripts/battle_scene.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run_scene_test")

func _run_scene_test() -> void:
	var scene: BattleScene = BattleSceneScript.new()
	root.add_child(scene)
	await process_frame
	var request := _make_request(150)
	scene.configure_battle_request(request)
	scene.reenter_practice()
	await process_frame
	_assert(scene.units.size() == 302, "150 vs 150 request should create 302 personnel including heroes")
	_assert(scene.unit_batch_renderer.player_multimesh.visible_instance_count == 150, "batch renderer should draw every player soldier")
	_assert(scene.unit_batch_renderer.enemy_multimesh.visible_instance_count == 150, "batch renderer should draw every enemy soldier")
	_assert(scene.unit_batch_renderer.hero_multimesh.visible_instance_count == 2, "batch renderer should draw both heroes")
	var inspected: BattleUnit = scene.unit_container.get_node("perf_enemy_001")
	scene._select_point(scene.battle_world.get_global_transform_with_canvas() * inspected.position, false)
	_assert(scene.get_inspected_enemy_snapshot().get("unit_id") == inspected.data.unit_id, "inspection should pick one soldier in a dense rank")
	scene.begin_battle()
	_assert(not scene.deployment_mode, "performance scene should leave deployment mode")
	# Warm up scene setup and deferred collision scheduling.
	for _i in range(15):
		await process_frame
	var start_usec := Time.get_ticks_usec()
	for _i in range(60):
		await process_frame
	var elapsed_ms := float(Time.get_ticks_usec() - start_usec) / 1000.0
	var average_ms := elapsed_ms / 60.0
	_assert(scene.ui.enemy_panel.visible and scene.get_selected_count() == 0, "inspection must remain separate from control during a large battle")
	var routed_unit: BattleUnit = scene.units[0]
	routed_unit.set_morale(10.0)
	_assert(scene.unit_batch_renderer.routed_multimesh.visible_instance_count == 1, "routed unit should use the gray batch model")
	routed_unit.apply_damage(routed_unit.max_health, 0.0)
	_assert(scene.unit_batch_renderer.routed_multimesh.visible_instance_count == 0, "fallen unit should be removed from the routed model bucket")
	_assert(scene.unit_batch_renderer.player_multimesh.visible_instance_count == 149, "fallen unit should be removed from the player model bucket")
	var scattered_unit: BattleUnit = scene.units[1]
	scattered_unit.mark_scattered()
	_assert(scene.unit_batch_renderer.player_multimesh.visible_instance_count == 148, "scattered unit should be removed from the player model bucket")
	print("B06_SCENE_PERF_PASS units=%d frames=60 total_ms=%.2f avg_frame_ms=%.3f" % [scene.units.size(), elapsed_ms, average_ms])
	scene.free()
	quit(0)

func _make_request(count: int) -> BattleRequest:
	var request := BattleRequest.new("B06-SCENE-%d" % count, 20261228)
	request.source = "b06_scene_perf"
	var player_hero := BattleHeroData.new("perf_player_hero", "性能测试将军", "player")
	var enemy_hero := BattleHeroData.new("perf_enemy_hero", "性能测试敌将", "enemy")
	var player_army := BattleArmyData.new("perf_player_army", "player", "player", player_hero)
	var enemy_army := BattleArmyData.new("perf_enemy_army", "enemy", "enemy_ai", enemy_hero)
	for index in range(count):
		var suffix := "%03d" % (index + 1)
		player_army.units.append(BattleUnitData.new("perf_player_" + suffix, "militia", "player"))
		enemy_army.units.append(BattleUnitData.new("perf_enemy_" + suffix, "militia", "enemy"))
	request.armies = [player_army, enemy_army]
	return request

func _assert(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)
