extends "res://strategy/tests/test_campaign_scene.gd"

## 从原主菜单开启默认战役，按过日进入敌方发起的会战。
var store_slot: StrategySaveSystem
var files: Array[String] = []
var attacks := 0


func _run() -> void:
	slot = "user://enemy_turn_scene_%d.json" % OS.get_process_id()
	store_slot = StrategySaveSystem.new(slot)
	battle_slot = store_slot.slot_path(store_slot.AFTER_BATTLE)
	for index in range(store_slot.AFTER_BATTLE + 1):
		var path := store_slot.slot_path(index)
		if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".tmp"):
			push_error("同名存档已存在")
			quit(1)
			return
		files.append(path)
		files.append(path + ".tmp")
	create_timer(60.0).timeout.connect(_timeout)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await _frames()
	menu_nodes = get_node_count()
	orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	await _start_map()
	_check(map.enemy_ai_enabled, "默认战役开启敌军 AI")
	map.movement.contact_reached.connect(func(_order: StrategyEncounterSystem) -> void: attacks += 1)
	await _first_attack()
	await _defend("player_victory")
	await _defend("enemy_victory")
	await _defend("draw")
	await _defend("disband")
	await _menu()
	await _withdraw()
	await _menu()
	_cleanup()
	if errors.is_empty():
		print("ENEMY_TURN_SCENE_PASS defense=4 hp=20% first_signals=", attacks, " orphans=", orphans)
	quit(0 if errors.is_empty() else 1)


func _cleanup() -> void:
	for file in files:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


func _settled() -> void:
	while map.enemy_turn != null:
		await process_frame
	await _frames()


func _first_attack() -> void:
	await _press("结束一日")
	_check(map.turns.day == 2 and map.enemy_turn != null and map.enemy_turn.intent == "pursue", "首次过日自动接近")
	var camera := map.camera.position
	var zoom := map.camera.zoom
	var cell := map.movement.army.cell
	_right(ENEMY)
	_click(Vector2(300, 250), MOUSE_BUTTON_WHEEL_UP)
	_key(KEY_F5)
	_key(KEY_F9)
	map.hud.command.emit("end_day")
	_check(map.turns.day == 2 and map.movement.army.cell == cell and not FileAccess.file_exists(slot) \
		and map.camera.position == camera and map.camera.zoom == zoom, "敌军移动中地图命令、镜头和保存冻结")
	await _settled()
	_check(map.movement.defending() and map.prebattle != null and attacks == 1, "到达后只弹一次来袭面板")
	_check(map.movement.opponent.cell == Vector2i(5, 10) and map.movement.opponent.ap == 15 \
		and map.movement.army.ap == 24, "敌军行军 9 格")
	_check("防守不扣点" in map.prebattle.cost_label.text, "显示真实开战费")
	_key(KEY_F5)
	await _frames()
	var old := FileAccess.get_file_as_string(slot)
	_check(not old.is_empty(), "保存来袭安全点")
	await _press("进入部署")
	var scene := map.battle
	_check(scene.deployment_valid() and scene.current_request.metadata.attacker_id == map.movement.opponent.roster.army_id, "敌方为主动方")
	_check(scene.current_request.armies[0].control_mode == "player" and scene.units.size() == 50, "防守不交换战场控制权")
	await _press("返回战略地图")
	_check(map.battle == null and map.prebattle == null and map.movement.opponent.ap == 15 \
		and map.movement.army.ap == 24 and map.movement.history.count() == 0, "取消防守部署不收开战费")
	_key(KEY_F9)
	await _frames()
	_check(map.prebattle != null and map.movement.defending() and map.movement.opponent.ap == 15 and attacks == 1, "读档不会重走或重复接敌")
	await _press("返回地图")
	_check(map.prebattle == null and map.movement.encounter == null and map.movement.opponent.cell == Vector2i(5, 10), "取消来袭不重弹")
	_key(KEY_F9)
	await _frames()
	_check(map.movement.defending() and FileAccess.get_file_as_string(slot) == old, "多次载入无副作用")


func _defend(which: String) -> void:
	if map.prebattle == null:
		await create_timer(0.55).timeout
		await _press("结束一日")
		await _settled()
	_check(map.prebattle != null and map.movement.defending(), "敌军来袭 " + which)
	var day := map.turns.day
	var before := map.movement.army.cell
	var enemy := map.movement.opponent.cell
	var came_from := map.movement.encounter.previous_cell
	var enemy_ap := map.movement.opponent.ap
	var count := map.movement.history.count()
	await _press("进入部署")
	var scene := map.battle
	await _press("开始战斗")
	scene.begin_battle()
	_check(map.movement.army.ap == 24 and map.movement.opponent.ap == enemy_ap - 1, "敌军支付开战费且仅一次")
	for unit in scene.units:
		if which == "disband" and unit.data.faction_id == "player" and unit.data.is_hero:
			unit.apply_damage(unit.health, scene.combat_system.elapsed)
		elif which == "draw" or (unit.data.faction_id == "enemy") == (which == "player_victory"):
			unit.mark_scattered()
	while not scene.combat_finished:
		await process_frame
	await _frames()
	_check(scene.current_result.outcome == ("enemy_victory" if which == "disband" else which), "原战场判定 " + which)
	await _press("查看战果")
	var move := map.movement
	_check(move.history.count() == count + 1 and map.turns.day == day and map.report_panel != null, "防守结算后不多过日")
	_check("我军防守" in map.report_panel.record_label.text and not is_instance_valid(scene), "战报体现防守，战场释放")
	await _press("返回地图")
	match which:
		"player_victory":
			_check(move.army.cell == before and move.opponent.cell == came_from and move.army.ap == 24, "防守胜利留原格，敌沿来路退")
		"enemy_victory":
			_check(move.opponent.cell == before and move.army.cell != before and move.army.ap == 0, "防守失败，来袭敌军进占")
		"draw":
			_check(move.opponent.cell == enemy and move.army.cell == before and move.army.ap == 24 and not move.preview_encounter(), "防守平局当日不再交战")
		"disband":
			_check(move.opponent.cell == before and move.army.disbanded and not map.token.visible, "英雄阵亡后敌军进入原格")
			_check(StrategyBattleHistory.tally(move.history.latest().player).dismissed == 24, "撤离者归队后随军团解散")
	_check(map.load_game(StrategySaveSystem.AFTER_BATTLE) and map.movement.history.count() == count + 1 \
		and map.movement.opponent.cell == move.opponent.cell and map.movement.army.ap == move.army.ap, "防守读档 " + which)
	print("DEFENSE ", which, " day=", day, " player=", move.army.cell, " enemy=", move.opponent.cell, " ap=", move.army.ap)


func _withdraw() -> void:
	await _start_map()
	var enemy := map.movement.opponent
	enemy.cell = Vector2i(6, 10)
	for unit in enemy.roster.units:
		enemy.health[unit.unit_id] = 5.0
	await _frames()
	await _press("结束一日")
	_check(map.enemy_turn != null and map.enemy_turn.intent == "withdraw", "低血量选择撤退")
	await _settled()
	_check(map.prebattle == null and enemy.cell == Vector2i(12, 10) and enemy.ap == 18, "撤离六格不接敌")
	_check(enemy.health[enemy.roster.units[0].unit_id] == 25.0 and enemy.ready_count() == 24, "敌军回血不增员")
	_check(map.enemy_token.position == StrategyRoute.center(enemy.cell) and not map.movement.grid.walkable(enemy.cell), "敌军位置占格同步")
