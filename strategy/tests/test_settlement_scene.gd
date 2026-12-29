extends "res://strategy/tests/test_campaign_scene.gd"

## 用原部署和战场胜负逻辑复现 3 名士兵倒下，测试低血量再战及过周敌军来袭。
const EVACUATED := "campaign_soldier_0004"
const SURVIVOR := "campaign_soldier_0005"
const ENEMY_SURVIVOR := "enemy_campaign_soldier_0001"
var store_slot: StrategySaveSystem
var files: Array[String] = []


class FailOnce extends StrategySaveSystem:
	var writes := 0

	func _replace(temp: String, destination: String) -> Error:
		writes += 1
		if writes == 1:
			return ERR_CANT_CREATE
		return super._replace(temp, destination)


func _run() -> void:
	slot = "user://s04_window_%d.json" % OS.get_process_id()
	store_slot = StrategySaveSystem.new(slot)
	battle_slot = store_slot.slot_path(store_slot.AFTER_BATTLE)
	for index in range(store_slot.AFTER_BATTLE + 1):
		var file := store_slot.slot_path(index)
		if FileAccess.file_exists(file) or FileAccess.file_exists(file + ".tmp"):
			push_error("同名测试文件已存在")
			quit(1)
			return
		files.append(file)
		files.append(file + ".tmp")
	create_timer(55.0).timeout.connect(_timeout)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await _frames()
	menu_nodes = get_node_count()
	orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	await _start_map()
	map.turns.day = 7
	await _contact()
	await _first_battle()
	await _menu()
	await _resume_battle_slot()
	await _second_battle()
	await _march_and_reload()
	await _menu()
	_cleanup()
	if errors.is_empty():
		print("S04_SCENE_PASS day=7>8 battles=2 continued_march=true retry=true orphans=", orphans)
	quit(0 if errors.is_empty() else 1)


func _cleanup() -> void:
	for file in files:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


func _win(sample: bool) -> void:
	var scene := map.battle
	await _press("开始战斗")
	_check(scene.combat_system.running and scene.ai_system.running, "启动真实战斗")
	# 仅测试调整人员状态。敌军撤离，胜负、最终编号和英雄状态由原战场生成。
	var index := 0
	for unit in scene.units:
		if unit.data.faction_id == "enemy":
			if sample and unit.data.unit_id == ENEMY_SURVIVOR:
				unit.apply_damage(43.5, scene.combat_system.elapsed)
			unit.mark_scattered()
		elif sample and unit.data.is_hero:
			unit.apply_damage(127.5, scene.combat_system.elapsed)
		elif sample and not unit.data.is_hero:
			if index < 3:
				unit.apply_damage(unit.health, scene.combat_system.elapsed)
			elif index == 3:
				unit.apply_damage(61.25, scene.combat_system.elapsed)
				unit.mark_scattered()
			elif index == 4:
				unit.apply_damage(7.5, scene.combat_system.elapsed)
			index += 1
	while not scene.combat_finished:
		await process_frame
	await _frames()
	_check(scene.current_result.outcome == "player_victory", "敌方撤出，由原逻辑判定胜利")
	await _press("查看战果")
	_check(not is_instance_valid(scene) and map.report_panel != null and not map.can_process(), "战场释放后只保留战报输入")


func _first_battle() -> void:
	var center := map.camera.position
	var zoom := map.camera.zoom
	var scene := await _deploy()
	var id := scene.current_request.battle_id
	var interrupted := FailOnce.new(slot)
	map.saves = interrupted
	await _win(true)
	_check(map.pending_result.battle_id == id and map.checkpoint != null and map.movement.history.count() == 0, "写档失败保留结算现场")
	_check(map.movement.army.cell == CONTACT and map.movement.army.ap == 14 and map.movement.army.health.is_empty() \
		and map.movement.army.ready_count() == 24, "失败不部分提交")
	_check(not FileAccess.file_exists(battle_slot) and not FileAccess.file_exists(battle_slot + ".tmp"), "未发布残缺战后档")
	_key(KEY_ESCAPE)
	_key(KEY_F5)
	_key(KEY_F9)
	_check(not map.load_game() and not FileAccess.file_exists(slot), "失败状态不可绕过或另存原名单")
	await _press("重试保存")
	var panel := map.report_panel
	_check(interrupted.writes == 2 and map.movement.history.count() == 1 and map.checkpoint == null, "重试后只登记一次")
	_check(panel.title.text == "战斗胜利" and "25 人" in panel.player_button.text and "25 人" in panel.enemy_button.text, "面板分别显示双方总人数")
	_check(panel.metrics.deployed.text == "24" and panel.metrics.surviving.text == "20" and panel.metrics.fallen.text == "3" \
		and panel.metrics.evacuated.text == "1" and panel.metrics.routed.text == "0", "战场记录匹配线框")
	_check("阵亡 3 人" in panel.losses.text and "负伤" not in panel.losses.text and "撤离归队 1 人" in panel.losses.text, "倒下全阵亡")
	_check("在编 21 兵" in panel.roster.text and "21 / 150" in panel.roster.text, "编制和占点")
	_check(map.movement.army.health[EVACUATED] == 38.75 and map.movement.army.health[SURVIVOR] == 92.5 \
		and map.movement.army.hero_hp() == 322.5 and map.movement.opponent.health[ENEMY_SURVIVOR] == 56.5, "战场真实逐人生命")
	_check("王旗骑士" in panel.hero.text and "存活" in panel.hero.text and "14 点" in panel.location.text, "英雄状态和行动力")
	await _press("查看明细")
	_check(panel.details.visible and panel.details.get_root().get_child_count() == 25, "逐人表有 1 将 24 兵")
	var expected := map.pending_result.original_personnel_ids.duplicate()
	for button in [panel.player_button, panel.enemy_button]:
		_click(button.get_global_rect().get_center())
		await _frames()
		for row in panel.details.get_root().get_children():
			_check(expected.has(row.get_text(0)), "明细不能重号")
			if row.get_text(0) == EVACUATED:
				_check("38.75" in row.get_text(3) and row.get_text(4) == "撤离归队", "撤离者生命和去向")
			expected.erase(row.get_text(0))
	_check(expected.is_empty() and "敌方旗将" in panel.hero.text and panel.metrics.evacuated.text == "24", "敌方明细与英雄撤离")
	_key(KEY_ESCAPE)
	await _frames()
	_check(not panel.details.visible and map.report_panel == panel, "Esc 先收起明细")
	_click(panel.player_button.get_global_rect().get_center())
	await _frames()
	await _press("返回地图")
	_check(not is_instance_valid(panel) and root.get_camera_2d() == map.camera and map.camera.position == center \
		and map.camera.zoom == zoom and map.selected and map.turns.day == 7, "恢复镜头、日期、选中及原地图")
	_check(map.movement.army.cell == ENEMY and map.movement.army.ap == 14 and map.movement.opponent.cell == Vector2i(15, 10), "无额外路费")
	_check(map.token.position == StrategyRoute.center(ENEMY) and map.enemy_token.position == StrategyRoute.center(Vector2i(15, 10)), "双方棋子同步")
	_check(FileAccess.file_exists(battle_slot) and not FileAccess.file_exists(slot) and not map.saves.has_weekly(), "仅存在战后档")
	await _press("军团详情")
	var list := map.army_panel.details.get_root()
	_check(list.get_child_count() == 22 and not map.can_process(), "无阵亡者，仅列现役 1 将 21 兵")
	_check("322.5" in list.get_child(0).get_text(2) and "412.5" in list.get_child(0).get_text(4), "英雄次日预计回复 90")
	_check("38.75" in list.get_child(1).get_text(2) and "58.75" in list.get_child(1).get_text(4), "普通兵次日预计回复 20")
	_key(KEY_ESCAPE)
	await _frames()
	_check(map.army_panel == null and map.can_process(), "军团详情恢复地图")
	print("S04_FIRST field=20/3/1/0 enrolled=21 ready=21 leadership=21 position=", map.movement.army.cell, " ap=", map.movement.army.ap)


func _resume_battle_slot() -> void:
	var home := (load("res://scenes/main_menu.tscn") as PackedScene).instantiate() as MainMenu
	home.strategy_saves = store_slot
	change_scene_to_node(home)
	await scene_changed
	await _frames()
	await _press("载入存档")
	await _choose_slot(store_slot.AFTER_BATTLE)
	map = current_scene as StrategyMap
	_check(map.movement.army.ap == 14 and map.movement.army.health[EVACUATED] == 38.75 and map.turns.day == 7, "仅战后档从主菜单恢复")
	var before := FileAccess.get_file_as_string(battle_slot)
	await _press("战报")
	await _press("查看明细")
	await _press("返回地图")
	_check(map.movement.history.count() == 1 and map.movement.army.ready_count() == 21 \
		and FileAccess.get_file_as_string(battle_slot) == before, "复看不提交、不写档")


func _choose_slot(index: int) -> void:
	var button := root.find_child("Slot%d" % index, true, false) as Button
	_check(button != null and not button.disabled, "可选存档槽 %d" % index)
	if button:
		_click(button.get_global_rect().get_center())
		await _frames()


func _second_battle() -> void:
	var enemy := map.movement.opponent.cell
	var health := map.movement.army.health_snapshot()
	health.merge(map.movement.opponent.health_snapshot())
	var first := map.movement.history.latest()
	_right(enemy)
	_right(enemy)
	await _frames()
	var labels: Array[String] = []
	for label in map.prebattle.find_children("*", "Label", true, false):
		labels.append(label.text)
	_check(labels.has("1 将  21 兵") and labels.has("21 / 150 点") and labels.has("英雄生命") and labels.has("士兵总生命"), "二战展示生命与人数")
	await _press("进入部署")
	var scene := map.battle
	_check(scene.units.size() == 47 and scene.deployment_valid() and scene.current_request.battle_id != first.battle_id, "二战全部可战人员入场")
	for unit in scene.units:
		_check(health.has(unit.data.unit_id) and unit.health == health[unit.data.unit_id], "二战逐人血量一致")
	for person in first.player.people:
		if person.state == "fallen":
			_check(not scene.current_request.personnel_ids().has(person.id), "不复活死者")
	await _win(false)
	_check(map.movement.history.count() == 2 and map.movement.army.health[EVACUATED] == 38.75 and map.movement.army.ap == 13, "二战不重扣旧伤亡")
	_check(map.report_panel.metrics.deployed.text == "21" and "在编 21 兵" in map.report_panel.roster.text, "战后无补员")
	await _press("返回地图")
	await _press("战报")
	await _press("上一场")
	_check(map.report_panel.metrics.deployed.text == "24" and map.report_panel.record_label.tooltip_text == first.battle_id, "读回上一场记录")
	await _press("下一场")
	_check(map.report_panel.metrics.deployed.text == "21", "返回新战报")
	_key(KEY_ESCAPE)
	await _frames()
	_check(map.movement.army.cell == enemy and map.movement.army.ap == 13 and map.movement.history.count() == 2, "复看不换位、不重扣")


func _march_and_reload() -> void:
	var target := Vector2i(15, 12)
	_right(target)
	_right(target)
	await _arrive()
	_check(map.movement.army.cell == target and map.movement.army.ap == 11 and map.turns.day == 7, "战后继续当天行军")
	await _press("存档")
	var manual := FileAccess.get_file_as_string(slot)
	var auto := FileAccess.get_file_as_string(battle_slot)
	await _press("结束一日")
	while map.enemy_turn != null:
		await process_frame
	await _frames()
	_check(map.turns.day == 8 and map.saves.has_weekly(), "战后跨周自动保存")
	_check(map.prebattle != null and map.movement.defending(), "跨周完成敌军进攻才自动保存")
	_check(map.movement.army.health[EVACUATED] == 58.75 and map.movement.army.hero_hp() == 412.5 \
		and map.movement.army.health_snapshot()[SURVIVOR] == 100.0 and map.movement.opponent.health[ENEMY_SURVIVOR] == 76.5,
		"20% 次日回复，双方生效且封顶")
	await _press("返回地图")
	await _press("读档")
	await _choose_slot(1)
	_check(map.turns.day == 8 and map.movement.army.ap == 24 and map.movement.history.count() == 2, "周档恢复历史")
	_check(map.movement.defending() and map.movement.army.health[EVACUATED] == 58.75, "周档不重跑回血")
	await _press("返回地图")
	await _press("读档")
	await _choose_slot(map.saves.AFTER_BATTLE)
	_check(map.turns.day == 7 and map.movement.army.ap == 13 and map.movement.army.cell == Vector2i(15, 10), "战后档保留战后原位")
	_key(KEY_F9)
	await _frames()
	_check(map.movement.army.cell == target and map.movement.army.ap == 11 and map.movement.army.health[EVACUATED] == 38.75, "F9 优先手动进度")
	print("S04_HEALTH player=38.75>58.75 capped=92.5>100 hero=322.5>412.5 enemy=56.5>76.5 reloaded=true")
	_check(FileAccess.get_file_as_string(slot) == manual and FileAccess.get_file_as_string(battle_slot) == auto, "三个槽位相互独立")
