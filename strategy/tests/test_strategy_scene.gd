extends SceneTree

## 通过窗口事件从项目主页进入游戏，使用独立临时存档，不覆盖玩家进度。
const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const STOP := Vector2i(28, 10)
const GOAL := Vector2i(34, 10)
var errors: Array[String] = []
var slot := "user://s01_scene_%d.json" % OS.get_process_id()
var map: StrategyMap


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if FileAccess.file_exists(slot) or FileAccess.file_exists(slot + ".tmp"):
		push_error("同名测试存档已存在")
		quit(1)
		return
	create_timer(45).timeout.connect(_timeout)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await _frames()
	var home_nodes := get_node_count()
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i in 3:
		await _press("开始游戏")
		await _press("战役")
		map = current_scene as StrategyMap
		if map == null:
			_check(false, "战役入口未进入地图")
			break
		map.saves.path = slot
		var camera := map.camera
		var hud := map.hud
		var token := map.token
		print("S01_VIEW viewport=", root.get_visible_rect().size, " camera=", camera.position, " token=", token.position, " screen=", _screen(START))
		_check(root.get_camera_2d() == camera and map.selected and map.map_size == Vector2i(40, 24), "初始地图")
		_check(_screen(START).distance_to(root.get_visible_rect().size / 2) < 1.0, "初始居中")
		_check(map.turns.day == 1 and map.movement.army.cell == START and map.movement.army.ap == 24, "新局复位")
		if i == 0:
			await _exercise_inputs()
			_check(not is_instance_valid(camera) and not is_instance_valid(hud) and not is_instance_valid(token), "首轮释放")
			camera = map.camera
			hud = map.hud
			token = map.token
			await _cross_day()
		else:
			await _press("读档")
			_check(map.turns.day == 2 and map.movement.army.cell == GOAL and map.movement.army.ap == 18, "重进后读档")
			_right(Vector2i(4, 1))
			_right(Vector2i(4, 1))
			_check(map.movement.state == Move.State.MARCHING, "带行军命令退出")
		await _press("主菜单")
		_check(current_scene is MainMenu and root.get_camera_2d() == null, "恢复主页")
		for node in [map, camera, hud, token]:
			_check(not is_instance_valid(node), "地图或子节点尚未释放")
		_check(get_node_count() == home_nodes, "退出后的场景树节点数")
		_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "出现新孤立节点")
		print("S01_MENU_CYCLE ", i + 1, " nodes=", get_node_count(), " orphans=", Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if "--with-quick" in OS.get_cmdline_user_args():
		await _alternate_modes()
	_cleanup()
	if errors.is_empty():
		print("S01_SCENE_TEST_PASS")
	else:
		print("S01_SCENE_TEST_FAIL ", errors)
	quit(0 if errors.is_empty() else 1)


func _exercise_inputs() -> void:
	var center := _screen(START)
	_click(_screen(START + Vector2i(2, 0)))
	_right(START + Vector2i(2, 0))
	_check(not map.selected and map.movement.route.is_empty(), "空地取消选择，未选中不得行军")
	_click(center - Vector2(0, 35))
	_check(map.selected, "点击英雄模型")
	_right(START)
	_right(Vector2i(-1, 10))
	_check(map.movement.route.is_empty() and map.movement.army.ap == 24, "原地或越界")
	var button := _button("结束一日").get_global_rect().get_center()
	var initial_zoom := map.camera.zoom
	_click(button, MOUSE_BUTTON_RIGHT)
	_click(button, MOUSE_BUTTON_WHEEL_DOWN)
	_check(map.movement.route.is_empty() and map.camera.zoom == initial_zoom, "界面拦截右键和滚轮")
	_mouse(center, MOUSE_BUTTON_MIDDLE, true)
	var motion := InputEventMouseMotion.new()
	motion.position = center - Vector2(180, 30)
	motion.relative = Vector2(-180, -30)
	motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	root.push_input(motion, true)
	_mouse(button, MOUSE_BUTTON_MIDDLE, false)
	_check(map.camera.position.x > map.token.position.x and not map.camera.dragging, "中键拖动和界面上松开")
	map.camera.pan(Vector2(90000, 90000))
	_check(map.camera.position.x < 3840 and map.camera.position.y < 1440, "相机边界")
	_key(KEY_SPACE)
	_check(map.camera.position == map.token.position, "重新定位")
	_right(Vector2i(10, 10))
	_right(Vector2i(10, 10))
	await create_timer(0.27).timeout
	var last := map.movement.army.cell
	var ap := map.movement.army.ap
	_check(last.x > 4 and last.x < 10 and ap == 28 - last.x, "行军动画与按格扣费")
	_key(KEY_F5)
	_key(KEY_ESCAPE)
	_check(map.token.position == StrategyRoute.center(last) and map.movement.route.is_empty(), "半格停步")
	_key(KEY_F9)
	_check(map.movement.state == Move.State.PAUSED and map.movement.army.cell == last and map.movement.army.ap == ap, "行军存读档不补扣")
	_right(last + Vector2i(0, 3))
	_check(map.movement.cost() == 3 and map.movement.army.ap == ap, "重新规划")
	_key(KEY_ESCAPE)
	await _press("主菜单")
	await _press("开始游戏")
	await _press("战役")
	map = current_scene as StrategyMap
	map.saves.path = slot


func _cross_day() -> void:
	var center := _screen(START)
	for i in 3:
		_click(center, MOUSE_BUTTON_WHEEL_DOWN)
	map.camera.pan(Vector2(10000, 10000))
	var last_row := _screen(Vector2i(39, 23))
	_check(last_row.y < root.get_visible_rect().size.y - 172, "缩放后可以移出底栏遮挡的最后一行")
	_right(Vector2i(39, 23))
	_check(map.movement.cost() == 48, "边缘格可选")
	_key(KEY_ESCAPE)
	for i in 12:
		_click(center, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames()
	_check(is_equal_approx(map.camera.zoom.x, StrategyCamera.MIN_ZOOM), "全图缩放限制")
	# 新局的 (14,10) 已有敌军。先核对绕行，再从 v2 存档复跑原有 30 格验收。
	_right(GOAL)
	_check(map.movement.cost() == 32 and map.movement.today_end() == Vector2i(27, 11), "新局绕行预览")
	_key(KEY_ESCAPE)
	_key(KEY_F5)
	var legacy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slot))
	legacy.version = 2
	legacy.erase("enemy")
	legacy.erase("encounter")
	var file := FileAccess.open(slot, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	_key(KEY_F9)
	_check(map.movement.opponent == null and not map.enemy_token.visible, "旧图不新增敌军")
	_right(GOAL)
	_check(map.movement.cost() == 30 and map.movement.today_end() == STOP and "30 点" in map.hud.hint.text, "30 格预览")
	_key(KEY_ESCAPE)
	_check(map.movement.army.cell == START and map.movement.army.ap == 24 and map.movement.route.is_empty(), "确认前取消")
	_right(GOAL)
	_right(GOAL)
	await _arrive()
	_check(map.movement.army.cell == STOP and map.movement.army.ap == 0 and map.movement.destination() == GOAL, "首日停步")
	await _press("存档")
	_right(GOAL)
	_check(map.movement.state == Move.State.PAUSED and map.movement.army.ap == 0, "行动力不足")
	_key(KEY_ESCAPE)
	await _press("读档")
	_check(map.movement.army.cell == STOP and map.movement.army.ap == 0 and map.movement.cost() == 6, "首日读档")
	print("S01_DAY ", map.turns.day, " cell=", map.movement.army.cell, " ap=", map.movement.army.ap)
	var point := _button("结束一日").get_global_rect().get_center()
	_click(point)
	_click(point)
	await _frames()
	_check(map.turns.day == 2 and map.movement.army.ap == 24 and map.movement.state == Move.State.PAUSED, "连按日终且不自动续走")
	await _press("继续行军")
	await _arrive()
	_check(map.movement.army.cell == GOAL and map.movement.army.ap == 18 and map.movement.route.is_empty(), "次日抵达")
	print("S01_DAY ", map.turns.day, " cell=", map.movement.army.cell, " ap=", map.movement.army.ap)
	await _press("存档")


func _alternate_modes() -> void:
	for i in 2:
		await _press("开始游戏")
		await _press("快速战斗")
		await _press("开始")
		var battle: BattleScene = current_scene.active_battle
		_check(battle.current_request.source == "quick_battle_setup" and root.get_camera_2d() == battle.camera_controller, "快速战斗入口与相机")
		await _press("退出训练")
		await _press("返回主菜单")
		_check(not is_instance_valid(battle) and root.get_camera_2d() == null, "快速战斗场景与相机释放")
		await _press("战役")
		map = current_scene
		_check(root.get_camera_2d() == map.camera, "切换后地图相机")
		await _press("主菜单")
		print("S01_ALTERNATE ", i + 1, " orphans=", Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _arrive() -> void:
	while map.movement.state == Move.State.MARCHING:
		await process_frame
	await _frames()


func _frames() -> void:
	for i in 4:
		await process_frame


func _screen(cell: Vector2i) -> Vector2:
	return map.get_global_transform_with_canvas() * StrategyRoute.center(cell)


func _button(caption: String) -> Button:
	for button in root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == caption and not button.disabled:
			return button
	_check(false, "按钮不可用 " + caption)
	return null


func _press(caption: String) -> void:
	var button := _button(caption)
	if button != null:
		_click(button.get_global_rect().get_center())
	await _frames()


func _right(cell: Vector2i) -> void:
	_click(_screen(cell), MOUSE_BUTTON_RIGHT)


func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	_mouse(pos, button, true)
	_mouse(pos, button, false)


func _mouse(pos: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)


func _key(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	root.push_input(key, true)
	key.pressed = false
	root.push_input(key, true)


func _check(valid: bool, message: String) -> void:
	if not valid:
		errors.append(message)
		push_error(message)


func _cleanup() -> void:
	for path in [slot, slot + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _timeout() -> void:
	_cleanup()
	push_error("S01 场景测试超时")
	quit(1)
