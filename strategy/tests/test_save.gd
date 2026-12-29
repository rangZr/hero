extends SceneTree

const Save = preload("res://strategy/systems/strategy_save_system.gd")
const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const TARGET := Vector2i(34, 10)
const CENTER := Vector2(432.25, 630.75)

var slot := Save.new("user://s01_test_%d.json" % OS.get_process_id())
var failures: Array[String] = []
var rejected := 0


func _initialize() -> void:
	var files := [slot.path, slot.path + ".tmp"]
	for path in files:
		if FileAccess.file_exists(path):
			push_error("同名测试文件已存在，未覆盖 %s" % path)
			quit(1)
			return
	_check(slot.load_game().is_empty() and not slot.error.is_empty(), "空存档应返回失败原因")
	_test_round_trip()
	_test_march()
	_test_invalid_data()
	for path in files:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "测试文件清理失败 %s" % path)
	if failures.is_empty() and rejected > 0:
		print("S01_SAVE_TEST_PASS rejected=%d" % rejected)
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func _save_and_read(move: StrategyMovementSystem, day: int, selected: bool) -> Dictionary:
	if not slot.save_game(move, day, selected, CENTER, 0.75):
		failures.append("写入失败 %s" % slot.error)
		return {}
	_check(not FileAccess.file_exists(slot.path + ".tmp"), "成功写入不应残留临时文件")
	var loaded := slot.load_game()
	_check(not loaded.is_empty() and slot.error.is_empty(), "读取失败 %s" % slot.error)
	return loaded


func _test_round_trip() -> void:
	var army := StrategyArmyData.starting_at(START)
	var roster := army.roster
	roster.army_id = "army_test"
	roster.hero.hero_id = "hero_test"
	roster.hero.display_name = "测试骑士"
	# 139 普通 + 1 精锐 + 1 进阶 + 1 弓弩，恰好用满 150 点。
	for i in range(115):
		roster.units.append(BattleUnitData.new("extra_%d" % i, "militia", "player"))
	for kind in ["elite", "veteran", "ranged"]:
		roster.units.append(BattleUnitData.new("special_" + kind, kind, "player"))
	var move := Move.new(Vector2i(48, 32), army)
	var data := _save_and_read(move, 17, false)
	if data.is_empty():
		return
	_check(data.size == Vector2i(48, 32) and data.day == 17 and not data.selected, "地图、日期或选择状态不符")
	_check(data.center == CENTER and data.zoom == 0.75, "镜头位置或缩放不符")
	_check(data.target == Move.NO_CELL and not data.preview, "空闲时不应读出指令")
	var restored: BattleArmyData = data.army.roster
	_check(restored.army_id == roster.army_id and restored.hero.hero_id == roster.hero.hero_id, "军团或英雄编号改变")
	_check(restored.hero.display_name == roster.hero.display_name and restored.leadership_used() == 150, "英雄名或占用不符")
	_check(restored.units.size() == 142, "读档不应按样例兵数截断名单")
	for i in range(mini(roster.units.size(), restored.units.size())):
		var unit := restored.units[i]
		_check(unit.unit_id == roster.units[i].unit_id and unit.unit_type_id == roster.units[i].unit_type_id, "人员编号或兵种变化 %d" % i)

	# 名单校验失败与写入后回读失败都应保留上一份完整存档。
	var before := FileAccess.get_file_as_string(slot.path)
	roster.units.append(BattleUnitData.new("over", "militia", "player"))
	_check(not slot.save_game(move, 18, true, CENTER, 1.0), "超额名单不能写入")
	roster.units.pop_back()
	_check(not slot.save_game(move, 0, true, CENTER, 1.0), "无效日期不能替换旧档")
	_check(FileAccess.get_file_as_string(slot.path) == before, "失败写入破坏了原存档")


func _test_march() -> void:
	var army := StrategyArmyData.starting_at(START)
	var move := Move.new(Vector2i(40, 24), army, 0.25)
	move.preview(TARGET)
	var data := _save_and_read(move, 1, true)
	if data.is_empty():
		return
	_check(data.preview and data.target == TARGET and data.selected, "未确认预览丢失")
	_check(data.army.cell == START and data.army.ap == 24, "预览不应扣点")
	move.confirm()
	move.advance(0.625)
	data = _save_and_read(move, 1, true)
	if data.is_empty():
		return
	_check(move.visual_cell() == Vector2(6.5, 10), "保存时不应改变当前动画")
	_check(data.army.cell == Vector2i(6, 10) and data.army.ap == 22, "半格动画只能保存已结算步")
	_check(not data.preview and data.target == TARGET, "行军中读档应保留待续目标")
	move.advance(100.0)
	data = _save_and_read(move, 1, true)
	if data.is_empty():
		return
	_check(data.army.cell == Vector2i(28, 10) and data.army.ap == 0, "耗尽行动力后位置错误")
	_check(data.target == TARGET and not data.preview, "跨日目标丢失")
	var restored := Move.new(data.size, data.army)
	restored.preview(data.target)
	restored.pause()
	var turn := StrategyTurnSystem.new()
	turn.day = data.day
	turn.end_day(restored)
	restored.confirm()
	restored.advance(100.0)
	data = _save_and_read(restored, turn.day, true)
	if data.is_empty():
		return
	_check(data.day == 2 and data.army.cell == TARGET and data.army.ap == 18, "覆盖存档后应还原次日终点")
	_check(data.target == Move.NO_CELL and not data.preview, "完成后应清空旧目标")


func _reject(text: String, reason: String) -> void:
	var file := FileAccess.open(slot.path, FileAccess.WRITE)
	if file == null:
		failures.append("测试样本写入失败")
		return
	file.store_string(text)
	file.close()
	if slot.load_game().is_empty() and not slot.error.is_empty():
		rejected += 1
	else:
		failures.append("存档应被拒绝 %s" % reason)


func _test_invalid_data() -> void:
	var move := Move.new(Vector2i(40, 24), StrategyArmyData.starting_at(START))
	if _save_and_read(move, 1, true).is_empty():
		return
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slot.path))
	_reject("{", "截断的 JSON")
	_reject("[]", "根类型错误")
	for key in base:
		var missing := base.duplicate(true)
		missing.erase(key)
		_reject(JSON.stringify(missing), "缺少 %s" % key)
	var invalid := {
		"version": [0, Save.VERSION + 1, "1"],
		"map_size": [[0, 24], [Save.MAX_SIDE + 1, 24]],
		"cell": [[-1, 0], [40, 0], [2, 1.5]],
		"target": [[0, 24], base.cell],
		"ap": [-1, 25, 3.5],
		"day": [0, 1.5],
		"camera": [[10, 10], [0, 0, 0], [0, 0, "1"]],
		"preview": [true], "selected": [1], "army_id": [" "], "hero_id": [""],
		"units": [[null], [{}], [{"unit_id": "bad", "unit_type_id": "unknown"}]],
	}
	for key in invalid:
		for value in invalid[key]:
			var bad := base.duplicate(true)
			bad[key] = value
			_reject(JSON.stringify(bad), "%s=%s" % [key, value])
	for extra in [base.units[0], {"unit_id": base.hero_id, "unit_type_id": "militia"},
			{"unit_id": "second", "unit_type_id": "militia", "is_hero": true}]:
		var changed := base.duplicate(true)
		changed.units.append(extra)
		_reject(JSON.stringify(changed), "重复编号或额外英雄")
	for index in range(26):
		base.units.append({"unit_id": "elite_%d" % index, "unit_type_id": "elite"})
	_reject(JSON.stringify(base), "领导力超额")
