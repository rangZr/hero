extends SceneTree

## 每个进程使用独立的手动档及派生周档，不触碰玩家的 user://strategy_s01.json。
const Save = preload("res://strategy/systems/strategy_save_system.gd")
const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const GOAL := Vector2i(4, 5)
var saves := Save.new("user://s01_weekly_test_%d.json" % OS.get_process_id())
var errors: Array[String] = []
var map: StrategyMap
var files: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for i in range(Save.WEEKLY_SLOTS + 1):
		files.append(saves.slot_path(i))
		files.append(saves.slot_path(i) + ".tmp")
	for path in files:
		if FileAccess.file_exists(path):
			push_error("测试文件已存在 " + path)
			quit(1)
			return
	create_timer(35.0).timeout.connect(_timeout)
	await _home()
	_check(_find("载入存档").disabled, "没有存档时主页禁用载入")
	await _press("开始游戏")
	await _press("战役")
	map = current_scene
	# 本用例连续过周验证自动档轮换，保留静止守军。敌军来袭周档另有场景测试。
	map.enemy_ai_enabled = false
	_check(map.saves == saves and map.turns.day == 1 and not saves.has_weekly(), "新局不自动存档")
	await _terrain_and_day_change()
	await _picker()
	await _home_resume()
	_test_rotation()
	_test_version_and_validation()
	_cleanup()
	if errors.is_empty():
		print("S01_WEEKLY_PASS day=8 rotation=8/15/22/29 legacy=v1")
	quit(0 if errors.is_empty() else 1)


func _terrain_and_day_change() -> void:
	_right(Vector2i(4, 7))
	_check("不可通行" in map.hud.message.text and map.movement.route.is_empty(), "点击岩壁提示")
	for i in 8:
		_click(Vector2(800, 450), MOUSE_BUTTON_WHEEL_DOWN)
	await _frames()
	_right(Vector2i(20, 5))
	_check("没有通往" in map.hud.message.text and map.movement.army.ap == 24, "封闭空地无路可达")
	await _press("存档")
	var manual := FileAccess.get_file_as_string(saves.path)
	for day in range(2, 8):
		await _press("结束一日")
		_check(map.turns.day == day and not saves.has_weekly(), "未满一周不写入周档")
		await create_timer(0.52).timeout
	_right(GOAL)
	_check(map.movement.cost() == 11 and "11 点" in map.hud.hint.text, "预览显示真实绕行费用")
	_right(GOAL)
	await create_timer(0.27).timeout
	var last := map.movement.army.cell
	var remaining := map.movement.route.duplicate()
	_check(last != START and map.movement.fraction > 0, "第七日行军中途")
	var button := _find("结束一日").get_global_rect().get_center()
	_click(button)
	_click(button)
	await _frames()
	_check(map.turns.day == 8 and StrategyTurnSystem.week_for(map.turns.day) == 2, "连按只进入第 8 日")
	_check(map.movement.army.ap == 24 and map.movement.state == Move.State.PAUSED, "恢复行动力后暂停")
	_check("已自动保存" in map.hud.message.text and saves.has_weekly(), "自动存档提示")
	_check(not FileAccess.file_exists(saves.slot_path(2)), "首周只写一个槽位")
	_check(FileAccess.get_file_as_string(saves.path) == manual, "周档不得改写手动档")
	var weekly := saves.load_game(1)
	_check(not weekly.is_empty(), "第一个周档可读")
	if not weekly.is_empty():
		_check(weekly.day == 8 and weekly.army.cell == last and weekly.army.ap == 24, "周档保存新周整格与行动力")
		_check(weekly.target == GOAL and not weekly.preview and weekly.blocked_cells.size() == 18, "待续目标及地形")
	_key(KEY_F9)
	_check(map.turns.day == 1 and map.movement.army.cell == START, "F9 始终读取手动档")
	await _press("读档")
	await _slot(1)
	_check(map.turns.day == 8 and map.movement.route == remaining, "重载周档精确恢复绕行后缀")
	_check(map.movement.fraction == 0.0 and map.token.position == StrategyRoute.center(last), "半步不会进入周档")
	_check(map.movement.grid.blocked.has(Vector2i(4, 7)), "地形已还原")
	print("WEEKLY_DAY ", map.turns.day, " cell=", last, " ap=", map.movement.army.ap, " remaining=", remaining.size())


func _picker() -> void:
	var auto_before := FileAccess.get_file_as_string(saves.slot_path(1))
	var cost := map.movement.cost()
	await _press("继续行军")
	await _press("读档")
	var stopped := map.movement.visual_cell()
	var camera := map.camera.position
	_right(Vector2i(10, 10))
	_key(KEY_F9)
	await create_timer(0.25).timeout
	_check(map.movement.visual_cell() == stopped and map.camera.position == camera, "选档时冻结行军与相机")
	_check(map.turns.day == 8 and map.movement.destination() == GOAL, "选档面板阻止穿透")
	_key(KEY_ESCAPE)
	await _frames()
	_check(map.is_processing() and map.camera.is_processing(), "关闭面板恢复地图")
	while map.movement.state == Move.State.MARCHING:
		await process_frame
	_check(map.movement.army.cell == GOAL and map.movement.army.ap == 24 - cost, "读周档后按实际路径扣点")
	await _press("存档")
	_check(FileAccess.get_file_as_string(saves.slot_path(1)) == auto_before, "手动存档不重写周档")
	await _press("读档")
	await _slot(0)
	_check(map.movement.army.cell == GOAL and map.movement.army.ap == 24 - cost, "面板读取手动档")
	await _press("主菜单")
	_check(not is_instance_valid(map) and root.get_camera_2d() == null, "返回时释放地图和相机")


func _home_resume() -> void:
	DirAccess.remove_absolute(saves.path)
	var original := FileAccess.get_file_as_string(saves.slot_path(1))
	await _home()
	_check(not _find("载入存档").disabled, "仅有周档也可以从主页载入")
	await _press("载入存档")
	var back := root.find_child("Back", true, false) as Button
	_check(back != null and back.has_focus(), "选档时焦点离开主页，避免按键重复打开")
	_key(KEY_TAB)
	await _frames()
	_check(root.find_child("Slot1", true, false).has_focus(), "选档键盘焦点应进入可用周档")
	_key(KEY_TAB)
	await _frames()
	_check(back != null and back.has_focus(), "焦点应在选档面板内循环")
	_key(KEY_ESCAPE)
	await _frames()
	_check(root.find_child("Slot1", true, false) == null and _find("载入存档").has_focus(), "取消后恢复主页焦点")
	await _press("载入存档")
	_key(KEY_ENTER)
	await _frames()
	_check(current_scene is MainMenu and root.find_child("Slot1", true, false) == null, "回车默认返回，不重复打开或误读档")
	await _press("载入存档")
	_key(KEY_UP)
	_key(KEY_ENTER)
	await _frames()
	map = current_scene
	_check(map.turns.day == 8 and map.movement.state == Move.State.PAUSED, "主页周档不自动移动")
	_check(map.saves.path == saves.path and not FileAccess.file_exists(saves.path), "读周档不切换手动存档目的地")
	_check(FileAccess.get_file_as_string(saves.slot_path(1)) == original, "载入不触发重复自动保存")
	_key(KEY_F9)
	await _frames()
	_check(root.find_child("Slot1", true, false) != null, "仅有周档时 F9 打开选择窗口")
	_key(KEY_ESCAPE)
	await _frames()


func _test_rotation() -> void:
	var move := map.movement
	var camera := map.camera.position
	for day in [1, 2, 7, 9, 14, 21, 28]:
		_check(not saves.save_weekly(move, day, true, camera, 1.0), "非新周拒绝写周档")
	for day in [15, 22, 29]:
		_check(saves.save_weekly(move, day, true, camera, 1.0), "轮换周档")
	_check(saves.load_game(1).day == 29 and saves.load_game(2).day == 15 and saves.load_game(3).day == 22, "三个槽轮换")
	var previous := FileAccess.get_file_as_string(saves.slot_path(2))
	_check(not saves.save_weekly(move, 36, true, camera, -1.0), "错误存档应被拒绝")
	_check(FileAccess.get_file_as_string(saves.slot_path(2)) == previous, "写入校验失败保留原周档")
	_check(not FileAccess.file_exists(saves.slot_path(2) + ".tmp"), "校验失败不残留临时文件")
	_check(not FileAccess.file_exists(saves.path), "轮换不创建手动档")


func _test_version_and_validation() -> void:
	var sample: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.slot_path(1)))
	var day := map.turns.day
	var army := map.movement.army
	for invalid in [null, "rock", [[4, 7], [4, 7]], [[40, 0]], [[1.5, 1]], [sample.cell], [sample.target]]:
		var bad := sample.duplicate(true)
		bad.blocked_cells = invalid
		_write(bad)
		_check(not map.load_game() and map.turns.day == day and map.movement.army == army, "拒绝错误地形，不部分覆盖状态")
	var sealed := sample.duplicate(true)
	sealed.target = [20, 5]
	_write(sealed)
	_check(not map.load_game(), "不可达目标存档应被拒绝")
	sample.version = 1
	sample.erase("blocked_cells")
	sample.cell = [4, 7]
	sample.target = [4, 5]
	_write(sample)
	_check(map.load_game(), "原 S01 版本 1 存档可载入")
	_check(map.movement.grid.blocked.is_empty() and map.movement.cost() == 2, "旧档保持空地和旧路线")
	_check(map.movement.army.cell == Vector2i(4, 7), "不移动旧档中的军团")
	_key(KEY_F5)
	var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.path))
	_check(upgraded.version == Save.VERSION and upgraded.blocked_cells.is_empty(), "下次手动保存升级旧档")
	var next := (load("res://strategy/scenes/strategy_map.tscn") as PackedScene).instantiate() as StrategyMap
	_check(next.blocked_cells.size() == 18, "旧档不能更改其他新局的地形")
	next.free()


func _write(data: Dictionary) -> void:
	var file := FileAccess.open(saves.path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _home() -> void:
	var home := (load("res://scenes/main_menu.tscn") as PackedScene).instantiate() as MainMenu
	home.strategy_saves = saves
	change_scene_to_node(home)
	await scene_changed
	await _frames()


func _find(caption: String) -> Button:
	for button in root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == caption:
			return button
	_check(false, "找不到按钮 " + caption)
	return null


func _slot(index: int) -> void:
	var button := root.find_child("Slot%d" % index, true, false) as Button
	_check(button != null and button.is_visible_in_tree() and not button.disabled, "选档界面应有可用按钮")
	if button != null:
		_click(button.get_global_rect().get_center())
	await _frames()


func _press(caption: String) -> void:
	var button := _find(caption)
	if button != null:
		_click(button.get_global_rect().get_center())
	await _frames()


func _frames() -> void:
	for i in 4:
		await process_frame


func _right(cell: Vector2i) -> void:
	_click(map.get_global_transform_with_canvas() * StrategyRoute.center(cell), MOUSE_BUTTON_RIGHT)


func _click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = at
		event.pressed = down
		root.push_input(event, true)


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)


func _check(valid: bool, message: String) -> void:
	if not valid:
		errors.append(message)
		push_error(message)


func _cleanup() -> void:
	for path in files:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _timeout() -> void:
	_cleanup()
	push_error("周档场景测试超时")
	quit(1)
