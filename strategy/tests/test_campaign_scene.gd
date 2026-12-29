extends "res://strategy/tests/test_strategy_scene.gd"

## 从真实主菜单和输入事件驱动战役。仅测试在指定胜负时设置伤亡，结论由原战斗逻辑产生。
const ENEMY := Vector2i(14, 10)
const CONTACT := Vector2i(13, 10)
var ids := {}
var menu_nodes: int
var orphans: float
var saved: String
var battle_slot: String


func _run() -> void:
	slot = "user://s03_scene_%d.json" % OS.get_process_id()
	battle_slot = StrategySaveSystem.new(slot).slot_path(StrategySaveSystem.AFTER_BATTLE)
	for file in [slot, slot + ".tmp", battle_slot, battle_slot + ".tmp"]:
		if FileAccess.file_exists(file):
			push_error("同名测试存档已存在")
			quit(1)
			return
	create_timer(240.0).timeout.connect(_timeout)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await _frames()
	menu_nodes = get_node_count()
	orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	if "--natural" in OS.get_cmdline_user_args():
		await _fight("natural")
	else:
		await _cancellations()
		await _resume_from_home()
		await _variant_rosters()
		for outcome in ["player_victory", "enemy_victory", "draw"]:
			await _fight(outcome)
		await _alternate_modes()
	_cleanup()
	if errors.is_empty():
		print("S03_CAMPAIGN_SCENE_PASS unique_battles=", ids.size(), " orphans=", orphans)
	quit(0 if errors.is_empty() else 1)


func _cleanup() -> void:
	super._cleanup()
	for file in [battle_slot, battle_slot + ".tmp"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


func _start_map() -> void:
	await _press("开始游戏")
	await _press("战役")
	map = current_scene as StrategyMap
	map.saves.path = slot
	map.movement.seconds_per_step = 0.06
	_check(map.movement.army.cell == START and map.movement.army.ap == 24, "新局和存档隔离")


func _contact() -> void:
	_right(ENEMY)
	_right(ENEMY)
	await _arrive()
	_check(map.movement.state == Move.State.CONTACT and map.prebattle != null, "自动打开战前面板")
	_check(map.movement.army.cell == CONTACT and map.movement.army.ap == 15, "接敌花 9 点")
	_check(root.get_camera_2d() == map.camera and not map.can_process() and map.prebattle.can_process(), "暂停地图，镜头保留")
	_check(map.checkpoint.center == map.camera.position and map.checkpoint.zoom == map.camera.zoom.x, "安全点镜头与显示一致")
	_check(map.prebattle.cost_label.text == "当前 15 点，开战扣 1 点，剩余 14 点", "开战费用预览")


func _menu() -> void:
	await _press("主菜单")
	_check(current_scene is MainMenu and not is_instance_valid(map), "回主菜单释放原地图")
	_check(root.get_camera_2d() == null and get_node_count() == menu_nodes, "菜单无相机或节点残留")
	_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "无新增孤立节点")


func _deploy() -> StrategyBattleSession:
	var panel := map.prebattle
	var deploy := panel.deploy_button.get_global_rect().get_center()
	_click(deploy)
	_click(deploy)
	await _frames()
	var scene := map.battle
	_check(scene != null and not is_instance_valid(panel) and map.prebattle == null, "双击部署只进入一次")
	if scene == null:
		return null
	var move := map.movement
	var request := scene.current_request
	_check(not ids.has(request.battle_id), "每次部署独立编号")
	ids[request.battle_id] = true
	_check(request.source == "campaign" and scene.deployment_valid(), "战役来源和现有部署验号")
	_check(not map.camera.enabled and root.get_camera_2d() == scene.camera_controller and scene.can_process(), "仅战斗相机运行")
	_check(not map.hud.visible and not map.world.visible and not map.can_process(), "地图隐藏并停用")
	_check(not scene.combat_system.running and not scene.ai_system.running and move.army.ap == 15, "部署不开始也不收费")
	_check(scene.ui.exit_button.text == "返回战略地图" and not scene.ui.launch_panel.visible, "独立战役返回入口")
	var expected := {}
	for army in [move.army.roster, move.opponent.roster]:
		expected[army.hero.hero_id] = army.army_id
		for soldier in army.units:
			expected[soldier.unit_id] = army.army_id
	_check(scene.units.size() == expected.size(), "场上总人数与地图相同")
	for unit in scene.units:
		_check(expected.get(unit.data.unit_id) == unit.army_id and expected.erase(unit.data.unit_id), "人员编号与所属军团一致")
	_check(expected.is_empty() and request.armies[0] != move.army.roster and request.armies[1].hero != move.opponent.roster.hero, "全员到场且数据隔离")
	_key(KEY_F5)
	_key(KEY_F9)
	_check(not map.load_game() and map.battle == scene and move == map.movement and move.army.ap == 15, "战场屏蔽地图读写")
	return scene


func _cancellations() -> void:
	await _start_map()
	var nodes := get_node_count()
	var original := map.movement.army.roster.to_dict()
	var enemy := map.movement.opponent.roster.to_dict()
	var end_day := _button("结束一日").get_global_rect().get_center()
	await _contact()
	var panel := map.prebattle
	var labels: Array[String] = []
	for label in panel.find_children("*", "Label", true, false):
		labels.append(label.text)
	_check(labels.has("王旗骑士") and labels.has("敌方旗将") and labels.count("1 将  24 兵") == 2, "战前英雄与人数")
	_check(labels.count("普通兵（盾兵） × 24") == 2 and labels.count("24 / 150 点") == 2, "兵种与领导力")
	var focus := map.camera.position
	var zoom := map.camera.zoom
	_click(end_day)
	_click(Vector2(50, 220), MOUSE_BUTTON_WHEEL_UP)
	_click(Vector2(50, 220), MOUSE_BUTTON_MIDDLE)
	_right(ENEMY)
	_key(KEY_F9)
	await _frames()
	_check(map.prebattle == panel and map.turns.day == 1 and map.camera.position == focus and map.camera.zoom == zoom, "弹窗拦截输入")
	_key(KEY_F5)
	saved = FileAccess.get_file_as_string(slot)
	_check("已保存" in panel.notice.text and not saved.is_empty(), "可手动保存接敌点")
	_key(KEY_ESCAPE)
	await _frames()
	_check(map.movement.army.ap == 15 and map.pending_result == null and map.checkpoint == null, "战前取消无战果")
	_key(KEY_F9)
	await _frames()
	_check(map.prebattle != null and get_node_count() > nodes and map.checkpoint != null, "读档还原战前界面")
	for i in 3:
		var scene := await _deploy()
		if scene == null:
			return
		var soldier: BattleUnit = scene.units[0]
		var camera := scene.camera_controller
		var ui := scene.ui
		var view := scene.battle_world.get_global_transform_with_canvas()
		_click(view * soldier.position)
		_click(view * Vector2(12, 12), MOUSE_BUTTON_RIGHT)
		_check(soldier.selected and soldier.position.distance_to(Vector2(12, 12)) < 2, "原战场部署选兵与移动")
		_click(Vector2(600, 400), MOUSE_BUTTON_WHEEL_UP)
		_check(camera.zoom.x > 12.0 and map.camera.zoom == zoom, "战斗镜头缩放独立")
		match i:
			0:
				scene.current_request.armies[0].units[0].unit_id = "changed"
				await _press("开始战斗")
				_check(scene.deployment_mode and not scene.combat_system.running, "部署更改编号拒绝开战")
			1:
				map.movement.opponent.cell += Vector2i.DOWN
				await _press("开始战斗")
				_check(scene.deployment_mode and not scene.ai_system.running, "目标移位时拒绝开战")
			2:
				var missing: BattleUnit = scene.units.pop_back()
				await _press("开始战斗")
				_check(scene.deployment_mode and not scene.combat_system.running, "原部署验号拒绝场上缺员")
				scene.units.append(missing)
		_check(scene.current_result == null and not map.checkpoint.charged and map.movement.army.ap == 15, "未成功开战不收费")
		var back := scene.ui.exit_button.get_global_rect().get_center()
		_click(back)
		_click(back)
		_check(scene.current_result == null, "部署取消不生成练习结果")
		await _frames()
		_check(not is_instance_valid(scene) and not is_instance_valid(soldier) and not is_instance_valid(camera) and not is_instance_valid(ui), "部署子树完全释放")
		_check(get_node_count() == nodes and map.can_process() and map.hud.visible and map.world.visible, "地图节点和输入恢复")
		_check(root.get_camera_2d() == map.camera and map.camera.position == focus and map.camera.zoom == zoom and map.selected, "原镜头和选中")
		_check(map.pending_result == null and map.movement.state == Move.State.IDLE and map.turns.day == 1, "取消解除意图且不推进日期")
		_check(map.movement.army.cell == CONTACT and map.movement.opponent.cell == ENEMY and map.movement.army.ap == 15, "取消不退路费")
		_check(map.movement.army.roster.to_dict() == original and map.movement.opponent.roster.to_dict() == enemy, "双方原名单未受部署影响")
		_check(FileAccess.get_file_as_string(slot) == saved, "不覆盖原档")
		print("S03_CANCEL round=", i + 1, " ap=", map.movement.army.ap, " nodes=", get_node_count())
		if i < 2:
			await _contact()
	_right(Vector2i(12, 10))
	_right(Vector2i(12, 10))
	await _arrive()
	_check(map.movement.army.ap == 14 and map.movement.army.cell == Vector2i(12, 10), "取消部署后能继续行军")
	await _menu()


func _resume_from_home() -> void:
	var home := (load("res://scenes/main_menu.tscn") as PackedScene).instantiate() as MainMenu
	home.strategy_saves = StrategySaveSystem.new(slot)
	change_scene_to_node(home)
	await scene_changed
	await _frames()
	await _press("载入存档")
	map = current_scene as StrategyMap
	var panel := map.prebattle
	_check(panel != null and panel.back_button.has_focus() and map.movement.army.ap == 15, "主页接敌存档恢复战前面板")
	_key(KEY_TAB)
	await _frames()
	_check(panel.deploy_button.has_focus(), "战前键盘焦点循环")
	_key(KEY_ENTER)
	await _frames()
	var scene := map.battle
	_check(scene != null and scene.deployment_valid() and scene.units.size() == 50, "读回后键盘进场")
	_check(not ids.has(scene.current_request.battle_id), "存档重进使用新编号")
	ids[scene.current_request.battle_id] = true
	await _press("返回战略地图")
	_check(map.selected and map.movement.army.ap == 15 and map.movement.army.cell == CONTACT, "主页读回后部署可取消")
	await _contact()
	map.movement.army.ap = 0
	await _press("进入部署")
	_check(map.battle == null and map.prebattle == null and map.movement.army.ap == 15, "战前行动力变化中止并恢复")
	await _contact()
	_check(map.set_enemy(null), "战前支持外部撤除目标")
	await _frames()
	_check(map.prebattle == null and map.checkpoint == null and map.movement.opponent == null \
		and map.movement.army.ap == 15 and map.can_process(), "撤除目标解除锁定不收费")
	_check(FileAccess.get_file_as_string(slot) == saved, "读回与取消不改原档")
	await _menu()


func _variant_rosters() -> void:
	await _start_map()
	for army in [map.movement.army.roster, map.movement.opponent.roster]:
		army.units.clear()
		for i in 150:
			army.units.append(BattleUnitData.new(army.army_id + str(i), "militia", army.faction_id))
	await _contact()
	var full := await _deploy()
	_check(full.units.size() == 302 and full.ui.army_label.text.count("150 / 150") == 2, "各 150 点全部入场")
	await _press("返回战略地图")
	map.movement.opponent.roster.units.clear()
	var player := map.movement.army.roster
	player.units.clear()
	for type in BattleUnitData.KNOWN_UNIT_TYPES:
		player.units.append(BattleUnitData.new("mix_" + type, type, "player"))
	await _contact()
	var mixed := await _deploy()
	_check(mixed.units.size() == 6 and mixed.current_request.armies[0].leadership_used() == 12, "混编与仅英雄的敌军")
	await _press("返回战略地图")
	await _menu()


func _fight(outcome: String) -> void:
	await _start_map()
	await _contact()
	var center := map.camera.position
	var zoom := map.camera.zoom
	var scene := await _deploy()
	if scene == null:
		return
	var request := scene.current_request
	var start := scene.ui.begin_button.get_global_rect().get_center()
	_click(start)
	_click(start)
	scene.begin_battle()
	await create_timer(0.4).timeout
	_check(not scene.deployment_mode and scene.combat_system.running and scene.ai_system.running, "原战斗逻辑与 AI 启动")
	_check(not scene.ai_system.events.is_empty() and not scene.ui.exit_button.is_visible_in_tree(), "敌军下令，练习取消入口关闭")
	_check(map.movement.army.ap == 14 and map.checkpoint.charged and map.movement.opponent.ap == 24, "只扣一次开战费")
	scene.ui.exit_requested.emit()
	scene.ui.reenter_requested.emit()
	scene.ui.main_menu_requested.emit()
	scene.enter_battle()
	_check(scene.current_request == request and scene.current_result == null and map.battle == scene, "战中不可练习退出或重开")
	if outcome != "natural":
		for unit in scene.units:
			if outcome == "draw" or (unit.data.faction_id == "player") == (outcome == "enemy_victory"):
				unit.apply_damage(unit.health, scene.combat_system.elapsed)
	while not scene.combat_finished:
		await process_frame
	await _frames()
	var result := scene.current_result
	_check(result.outcome == outcome or (outcome == "natural" and result.outcome in ["player_victory", "enemy_victory", "draw"]), "战场产生真实胜负")
	_check(result.validate_final_states().valid and result.final_states.size() == 50, "战果覆盖所有人员")
	for id in request.personnel_ids():
		_check(result.final_states.has(id), "战果缺失人员 " + id)
	_check(result.statistics.ai_event_count > 0 and result.battle_id == request.battle_id, "原战果包含 AI 事件和正确编号")
	print("S03_FIGHT case=", outcome, " actual=", result.outcome, " personnel=", result.final_states.size(), " ap=", map.movement.army.ap, " seconds=", scene.combat_system.elapsed)
	await _press("查看战果")
	var copy := map.pending_result
	var original := copy.duplicate_data()
	_check(original.statistics.campaign_health.size() == 50 and not result.statistics.has("campaign_health"), "战役副本带全员生命，原战果不变")
	original.statistics.erase("campaign_health")
	_check(not is_instance_valid(scene) and copy != null and copy != result and original.to_dict() == result.to_dict(), "释放战场前独立封存")
	result.events.clear()
	_check(not copy.events.is_empty(), "战果事件隔离")
	_check(root.get_camera_2d() == map.camera and map.camera.position == center and map.camera.zoom == zoom, "战后回到原地图镜头")
	_key(KEY_F9)
	_key(KEY_F5)
	_right(ENEMY)
	_right(ENEMY)
	map.hud.command.emit("end_day")
	var hero_dead := result.fallen_ids.has(request.armies[0].hero.hero_id)
	var ap := 0 if result.outcome == "enemy_victory" or hero_dead else 14
	_check(map.pending_result == copy and map.prebattle == null and map.turns.day == 1 and map.movement.army.ap == ap, "战报不重复开战、不推进日期")
	_check(map.report_panel != null and not map.load_game() and map.movement.history.count() == 1, "只展示一份战果，战报内不能读档覆盖")
	_check(map.movement.history.latest().battle_id == request.battle_id and FileAccess.file_exists(battle_slot), "战后独立存档")
	if outcome != "natural":
		var lost := outcome != "player_victory"
		var latest := map.movement.history.latest()
		_check(StrategyBattleHistory.tally(latest.player).dead == (24 if lost else 0), "倒下的 24 兵全部阵亡")
		_check(map.movement.army.disbanded == lost and map.token.visible != lost, "英雄阵亡时军团直接解散")
		_check(map.movement.army.roster.units.size() == (0 if lost else 24), "战后编制")
		_check(map.movement.army.cell == (ENEMY if not lost else CONTACT), "存活胜方进占，解散不伪造撤退")
		_check((map.movement.opponent == null) == (outcome != "enemy_victory"), "敌方英雄阵亡则移除棋子与占格")
		_check(map.movement.grid.occupied.size() == (1 if outcome == "enemy_victory" else 0), "解散占格同步")
	if not saved.is_empty():
		_check(FileAccess.get_file_as_string(slot) == saved, "战后不覆盖手动档")
	await _press("返回地图")
	_check(map.report_panel == null and map.pending_result == null and map.can_process(), "退出战报恢复地图")
	_check(map.movement.army.ap == ap and map.turns.day == 1 and map.hud.report_button.visible, "战后保留日期和剩余点数")
	if hero_dead:
		_right(Vector2i(7, 10))
		_key(KEY_SPACE)
		map.hud.command.emit("end_day")
		_check(not map.selected and not map.hud.end.visible and map.turns.day == 1 and not map.movement.preview(START), "解散后不能行动或过日复活")
		_check(map.load_game(StrategySaveSystem.AFTER_BATTLE) and map.movement.army.disbanded and not map.token.visible, "战后读档不重生")
	await _menu()
