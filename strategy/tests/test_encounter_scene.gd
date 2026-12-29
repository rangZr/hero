extends "res://strategy/tests/test_strategy_scene.gd"

## 复用 S01 的真实鼠标、键盘、按钮操作和临时槽位。默认场景从主菜单进入。
const ENEMY := Vector2i(14, 10)
const CONTACT := Vector2i(13, 10)
var arrivals := 0
var weekly_slot: String


func _run() -> void:
	slot = "user://s02_scene_%d.json" % OS.get_process_id()
	weekly_slot = StrategySaveSystem.new(slot).slot_path(1)
	for file in [slot, slot + ".tmp", weekly_slot, weekly_slot + ".tmp"]:
		if FileAccess.file_exists(file):
			push_error("同名测试存档已存在")
			quit(1)
			return
	create_timer(55.0).timeout.connect(_timeout)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await _frames()
	var nodes := get_node_count()
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for scenario in ["contact", "passage", "interrupted", "zero", "vertical", "weekly"]:
		await _press("开始游戏")
		await _press("战役")
		map = current_scene as StrategyMap
		# S02 用静止守军核对原路线。默认开启主动 AI 的场景由 test_enemy_turn_scene.gd 覆盖。
		map.enemy_ai_enabled = false
		map.saves.path = slot
		arrivals = 0
		map.movement.contact_reached.connect(_count_contact)
		var enemy := map.enemy_token
		_check(enemy.visible and enemy.hostile and not map.token.hostile, "敌我配色与军旗")
		_check(map.movement.opponent.cell == ENEMY and enemy.position == StrategyRoute.center(ENEMY), "初始占格")
		_check(root.get_visible_rect().has_point(_screen(ENEMY)), "开局可见敌军")
		_check(_screen(START).distance_to(root.get_visible_rect().size / 2.0) < 1.0, "开局居中我方")
		await _frames()
		match scenario:
			"contact": await _contact_flow()
			"passage": await _passage_flow()
			"interrupted": await _interrupted_flow()
			"zero": await _zero_flow()
			"vertical": await _vertical_flow()
			"weekly": await _weekly_flow()
		if map.prebattle != null:
			await _press("返回地图")
			_check(map.movement.state == Move.State.IDLE and map.prebattle == null, "退出战前界面后恢复地图")
		await _press("主菜单")
		_check(current_scene is MainMenu and not is_instance_valid(map) and not is_instance_valid(enemy), "移除地图和敌军")
		_check(root.get_camera_2d() == null and get_node_count() == nodes, "无相机和节点残留")
		_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "无新增孤立节点")
		print("S02_CYCLE ", scenario, " nodes=", get_node_count(), " orphans=", orphans)
	_cleanup()
	if errors.is_empty():
		print("S02_SCENE_PASS")
	quit(0 if errors.is_empty() else 1)


func _count_contact(_order: StrategyEncounterSystem) -> void:
	arrivals += 1


func _cleanup() -> void:
	super._cleanup()
	for path in [weekly_slot, weekly_slot + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _contact_flow() -> void:
	_click(_screen(ENEMY))
	_check(map.selected and map.movement.army.cell == START and map.movement.encounter == null, "不能切换控制敌军")
	_click(_screen(START) + Vector2(65, 60))
	_right(ENEMY)
	_check(not map.selected and map.movement.encounter == null, "未选中不可发接敌命令")
	_click(_screen(START))
	# 敌军朝左，旗帜在骑手右上方。
	_click(map.get_global_transform_with_canvas() * (map.enemy_token.position + Vector2(35, -97)), MOUSE_BUTTON_RIGHT)
	await _frames()
	_check(map.movement.destination() == CONTACT and map.movement.state == Move.State.PREVIEW, "右键旗帜预览")
	_check("行军 9 点，开战另需 1 点" in map.hud.hint.text and map.movement.army.ap == 24, "路费与开战费分列")
	_right(CONTACT)
	_check(map.movement.encounter == null and map.movement.state == Move.State.PREVIEW, "接触格与敌军命令不能互相确认")
	_right(ENEMY)
	await _frames()
	_check(map.movement.encounter != null and map.movement.state == Move.State.PREVIEW, "目标相邻空地改为主动接敌")
	await _press("确认接敌")
	for i in 4:
		_right(ENEMY)
	await _arrive()
	_check(map.movement.state == Move.State.CONTACT and arrivals == 1, "只触发一次")
	_check(map.movement.army.cell == CONTACT and map.movement.army.ap == 15, "接敌后位置与实际行动力")
	_check("已接敌" in map.hud.hint.text and "接敌成功" in map.hud.message.text, "接敌提示")
	_check(not map.hud.action_button.visible and map.hud.cancel_button.visible \
		and map.prebattle != null and map.prebattle.back_button.is_visible_in_tree(), "由战前界面提供取消接敌")
	_right(START)
	_right(ENEMY)
	_click(_screen(Vector2i(11, 9)))
	await _frames()
	_check(map.selected and arrivals == 1 and map.movement.state == Move.State.CONTACT, "待确认锁住地图移动输入")
	print("S02_CONTACT cell=", map.movement.army.cell, " ap=", map.movement.army.ap, " signals=", arrivals)
	_key(KEY_F5)
	var old := map.movement
	var cancel := _button("返回地图").get_global_rect().get_center()
	_click(cancel)
	_click(cancel)
	await _frames()
	_check(old.encounter == null and old.army.ap == 15 and old.army.cell == CONTACT and arrivals == 1, "重复取消保留路费")
	_check(map.selected, "双击取消不能穿透到地图")
	_key(KEY_F9)
	await _frames()
	_check(map.movement != old and not old.contact_reached.is_connected(map._on_contact), "解除旧对象的接敌信号")
	_check(map.movement.state == Move.State.CONTACT and map.movement.army.ap == 15, "还原锁定状态和费用")
	_check("已载入" in map.hud.message.text and "已接敌" in map.hud.hint.text \
		and map.prebattle != null and arrivals == 1, "读档恢复面板，不重播接敌消息")
	map.movement.contact_reached.connect(_count_contact)
	_right(ENEMY)
	_key(KEY_ESCAPE)
	_right(ENEMY)
	_check(map.movement.cost() == 0 and "行军 0 点" in map.hud.hint.text, "贴邻时零路费")
	_right(ENEMY)
	_right(ENEMY)
	_check(arrivals == 2 and map.movement.state == Move.State.CONTACT and map.movement.army.ap == 15, "原地重发只接敌一次")
	_key(KEY_ESCAPE)
	_right(Vector2i(13, 9))
	_right(Vector2i(13, 9))
	await _arrive()
	_check(map.movement.army.cell == Vector2i(13, 9) and arrivals == 2, "对角不触发接敌")
	_right(ENEMY)
	_check(map.movement.cost() == 1 and map.movement.destination() == CONTACT, "从对角接近要再走一步")
	_right(ENEMY)
	await _arrive()
	_check(map.movement.army.ap == 13 and arrivals == 3, "对角走一格后接敌")


func _passage_flow() -> void:
	for i in 8:
		_click(_screen(START), MOUSE_BUTTON_WHEEL_DOWN)
	_right(GOAL)
	await _frames()
	_check(map.movement.cost() == 32 and "32 点" in map.hud.hint.text, "被敌军挡住的直线应绕行")
	_check(not map.movement.route.has(ENEMY) and map.movement.today_end() == Vector2i(27, 11), "今日终点")
	_right(GOAL)
	await _arrive()
	_check(map.movement.army.cell == Vector2i(27, 11) and map.movement.army.ap == 0, "首日走完 24 格")
	_check(map.movement.cost() == 8 and arrivals == 0 and map.movement.encounter == null, "贴邻经过不接敌")
	await _press("存档")
	_key(KEY_ESCAPE)
	await _press("读档")
	_check(map.movement.opponent.cell == ENEMY and map.movement.cost() == 8, "保存恢复绕行及敌军")
	await _press("结束一日")
	await _press("继续行军")
	await _arrive()
	_check(map.movement.army.cell == GOAL and map.movement.army.ap == 16, "次日抵达余 16")
	_check(map.movement.opponent.cell == ENEMY and map.movement.encounter == null, "驻军跨日静止")
	print("S02_BYPASS day=", map.turns.day, " cell=", map.movement.army.cell, " ap=", map.movement.army.ap)


func _interrupted_flow() -> void:
	_right(ENEMY)
	_right(ENEMY)
	await create_timer(0.27).timeout
	var reached := map.movement.army.cell
	var ap := map.movement.army.ap
	_key(KEY_F5)
	_key(KEY_ESCAPE)
	_check(reached.x > START.x and map.movement.encounter == null and ap == 28 - reached.x, "半步取消")
	_key(KEY_F9)
	_check(map.movement.state == Move.State.PAUSED and map.movement.army.cell == reached and map.movement.army.ap == ap, "半步存读档")
	map.movement.contact_reached.connect(_count_contact)
	await _press("继续接近")
	await create_timer(0.26).timeout
	var last := map.movement.army.cell
	map.movement.opponent.cell = Vector2i(14, 11)
	await _frames()
	_check(map.movement.army.cell == last and map.movement.state == Move.State.IDLE and arrivals == 0, "移走后停止旧命令")
	_check(map.enemy_token.position == StrategyRoute.center(Vector2i(14, 11)) and map.movement.grid.walkable(ENEMY), "新位置与占格一致")
	_right(Vector2i(14, 11))
	_check(map.movement.encounter != null, "可重新选择")
	map.set_enemy(null)
	await _frames()
	_check(map.movement.encounter == null and not map.enemy_token.visible and map.movement.grid.occupied.is_empty(), "移除敌军解除占格")
	for i in 8:
		_click(Vector2(800, 450), MOUSE_BUTTON_WHEEL_DOWN)
	map.set_enemy(StrategyArmyData.enemy_at(Vector2i(20, 5)))
	_right(Vector2i(20, 5))
	_check(map.movement.encounter == null and "没有可到达" in map.hud.message.text, "封闭敌军无接近路径")
	_check(map.movement.army.ap == 28 - last.x and arrivals == 0, "无额外费用")


func _zero_flow() -> void:
	map.movement.army.ap = 9
	_right(ENEMY)
	_right(ENEMY)
	await _arrive()
	_check(arrivals == 1 and map.movement.army.ap == 0 and "行动力不足" in map.hud.hint.text, "到达零点反馈")
	_check(not map.hud.action_button.visible and map.hud.cancel_button.visible \
		and map.prebattle.deploy_button.disabled and "行动力不足" in map.prebattle.cost_label.text, "开战不可用")
	await _press("结束一日")
	_check(map.movement.state == Move.State.PAUSED and map.movement.army.ap == 24 and arrivals == 1, "次日等待确认")
	await _press("确认接敌")
	_check(arrivals == 2 and map.movement.state == Move.State.CONTACT and map.movement.army.ap == 24, "次日重发没有额外扣费")


func _vertical_flow() -> void:
	var above := ENEMY + Vector2i.UP
	_shift_right(ENEMY)
	_check(map.movement.encounter == null and map.movement.route.is_empty(), "地面命令不能穿过敌军")
	_shift_right(above)
	await _frames()
	_check(map.movement.encounter == null and map.movement.destination() == above, "可明确选择被骑手遮挡的上方空格")
	_shift_right(above)
	await _arrive()
	_check(map.movement.army.cell == above and map.movement.army.ap == 13 and arrivals == 0, "上方空地停留不触发接敌")
	_check(map.token.scale.y * 20 + map.enemy_token.scale.y * 126 < StrategyRoute.CELL.y, "上下相邻的模型不重叠")
	_click(_screen(above + Vector2i.LEFT))
	_click(_screen(above))
	_check(map.selected, "紧邻时仍可选中我军")
	_right(ENEMY)
	_right(ENEMY)
	await _frames()
	_check(map.movement.state == Move.State.CONTACT and arrivals == 1 and map.movement.army.ap == 13, "纵向接敌不透支")


func _shift_right(cell: Vector2i) -> void:
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.shift_pressed = true
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = _screen(cell)
		mouse.pressed = down
		root.push_input(mouse, true)


func _weekly_flow() -> void:
	_key(KEY_F5)
	var manual := FileAccess.get_file_as_string(slot)
	for i in 6:
		await _press("结束一日")
		await create_timer(0.52).timeout
	_check(map.turns.day == 7 and not map.saves.has_weekly(), "第七日尚无周档")
	_right(ENEMY)
	_right(ENEMY)
	await create_timer(0.27).timeout
	await _press("结束一日")
	_check(map.turns.day == 8 and map.movement.state == Move.State.PAUSED and map.saves.has_weekly(), "接近途中进入新周")
	var stop := map.movement.army.cell
	var remaining := map.movement.cost()
	_check(remaining > 0 and remaining < 9 and map.movement.army.ap == 24 and arrivals == 0, "周档剩余路程")
	_check(FileAccess.get_file_as_string(slot) == manual, "手动档保持独立")
	_key(KEY_F9)
	_check(map.turns.day == 1 and map.movement.encounter == null, "手动档无接敌")
	await _press("读档")
	var weekly := root.find_child("Slot1", true, false) as Button
	_check(weekly != null and not weekly.disabled, "接近周档可选")
	if weekly == null:
		return
	_click(weekly.get_global_rect().get_center())
	await _frames()
	_check(map.movement.army.cell == stop and map.movement.state == Move.State.PAUSED, "周档恢复到停步位置")
	map.movement.contact_reached.connect(_count_contact)
	await _press("继续接近")
	await _arrive()
	_check(map.movement.army.cell == CONTACT and map.movement.army.ap == 24 - remaining and arrivals == 1, "周档续走一次接敌")
	print("S02_WEEKLY day=", map.turns.day, " stop=", stop, " remaining=", remaining, " ap=", map.movement.army.ap)
