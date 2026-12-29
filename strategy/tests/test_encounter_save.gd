extends SceneTree

const Save = preload("res://strategy/systems/strategy_save_system.gd")
const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const ENEMY := Vector2i(14, 10)
const CONTACT := Vector2i(13, 10)
const FOCUS := Vector2(950, 550)
var saves := Save.new("user://s02_encounter_save_%d.json" % OS.get_process_id())
var errors: Array[String] = []
var files: Array[String] = []
var rejected := 0


func _initialize() -> void:
	for slot in range(Save.WEEKLY_SLOTS + 1):
		files.append(saves.slot_path(slot))
		files.append(saves.slot_path(slot) + ".tmp")
	for path in files:
		if FileAccess.file_exists(path):
			push_error("已有同名文件，拒绝覆盖 " + path)
			quit(1)
			return
	_test_roundtrip()
	_test_invalid()
	_test_legacy()
	for path in files:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "清理临时存档")
	if errors.is_empty():
		print("S02_ENCOUNTER_SAVE_PASS rejected=", rejected, " legacy=v1/v2")
	quit(0 if errors.is_empty() else 1)


func _march() -> StrategyMovementSystem:
	var rocks: Array[Vector2i] = [Vector2i(4, 7)]
	var move := Move.new(Vector2i(40, 24), StrategyArmyData.starting_at(START), 0.25, rocks)
	var enemy := StrategyArmyData.enemy_at(ENEMY)
	enemy.roster.units[0] = BattleUnitData.new("enemy_special", "elite", "enemy")
	enemy.roster.hero.display_name = "守旗者"
	enemy.ap = 17
	_check(move.set_opponent(enemy), "设置混编敌军")
	return move


func _roundtrip(move: StrategyMovementSystem, day := 7) -> StrategyMovementSystem:
	_check(saves.save_game(move, day, true, FOCUS, 0.72), "写入失败 " + saves.error)
	var data := saves.load_game()
	_check(not data.is_empty(), "读取失败 " + saves.error)
	if data.is_empty():
		return move
	var restored: StrategyMovementSystem = data.movement
	_check(restored.army != move.army and restored.opponent != move.opponent, "两军恢复独立数据副本")
	_check(restored.army.roster.to_dict() == move.army.roster.to_dict(), "玩家名单逐人一致")
	_check(restored.opponent.roster.to_dict() == move.opponent.roster.to_dict(), "敌军名单逐人一致")
	_check(restored.opponent.ap == (17 if day == 7 else 24) and restored.opponent.ap == move.opponent.ap \
		and restored.opponent.cell == ENEMY, "恢复敌军位置和行动力，过日双方均回满")
	_check(restored.army.ap == move.army.ap and restored.army.cell == move.army.cell, "恢复玩家整格和行动力")
	_check(restored.grid.occupied.has(ENEMY) and not restored.grid.blocked.has(ENEMY), "恢复动态占格")
	_check(restored.route == move.route and restored.fraction == 0.0, "恢复原路线，不执行半步")
	return restored


func _test_roundtrip() -> void:
	var move := _march()
	move.preview(Vector2i(34, 10))
	var restored := _roundtrip(move)
	_check(restored.encounter == null and restored.cost() == 32, "绕行档不变成主动接敌")
	move.preview_encounter()
	move = _roundtrip(move)
	_check(move.state == Move.State.PREVIEW and move.encounter.target_cell == ENEMY, "未确认存档")
	move.confirm()
	move.advance(move.seconds_per_step * 3.5)
	restored = _roundtrip(move)
	_check(restored.state == Move.State.PAUSED and restored.army.ap == 21 and restored.cost() == 6, "半步存档后暂停")
	_check(move.state == Move.State.MARCHING and move.fraction > 0.0, "保存不打断原行军")
	var turn := StrategyTurnSystem.new()
	turn.day = 7
	turn.end_day(restored)
	_check(saves.save_weekly(restored, turn.day, true, FOCUS, 0.72), "跨周写档")
	var weekly := saves.load_game(1)
	_check(weekly.day == 8 and weekly.army.ap == 24 and weekly.movement.state == Move.State.PAUSED, "周档保留待续接敌")
	move = weekly.movement
	_check(move.confirm(), "周档续走")
	move.advance(50.0)
	restored = _roundtrip(move, 8)
	_check(restored.state == Move.State.CONTACT and not restored.confirm() and restored.army.ap == 18, "恢复待确认不重复扣费")
	_check(restored.encounter.origin == START and restored.encounter.previous_cell == Vector2i(12, 10), "跨日保留接近起点和来路")
	restored.cancel()
	restored = _roundtrip(restored, 8)
	_check(restored.encounter == null and restored.army.cell == CONTACT and restored.army.ap == 18, "取消后相邻读档不接敌")
	restored.army.ap = 0
	restored.preview_encounter()
	restored = _roundtrip(restored, 8)
	_check(restored.cost() == 0 and restored.state == Move.State.PREVIEW and restored.confirm(), "原地零点预览可恢复")
	restored = _roundtrip(restored, 8)
	_check(restored.state == Move.State.CONTACT and restored.army.ap == 0, "零点待确认可恢复")
	var before := FileAccess.get_file_as_string(saves.path)
	restored.opponent.roster.units[0].unit_id = restored.army.roster.hero.hero_id
	_check(not saves.save_game(restored, 8, true, FOCUS, 1.0), "写入前拒绝跨军重号")
	_check(FileAccess.get_file_as_string(saves.path) == before, "保存失败保留旧档")


func _test_invalid() -> void:
	var move := _march()
	move.preview_encounter()
	move.confirm()
	move.advance(20.0)
	_roundtrip(move)
	var sample: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.path))
	for field in sample.encounter:
		var bad := sample.duplicate(true)
		bad.encounter.erase(field)
		_reject(bad, "缺少接敌字段 " + field)
	for field in sample.enemy:
		var bad := sample.duplicate(true)
		bad.enemy.erase(field)
		_reject(bad, "缺少敌军字段 " + field)
	for key in ["enemy", "encounter"]:
		for wrong in [null, [], 1, "wrong"]:
			var bad := sample.duplicate(true)
			bad[key] = wrong
			_reject(bad, "错误字段 " + key)
	var invalid := {
		"attacker_id": ["foreign"], "defender_id": [sample.army_id],
		"target_cell": [[14, 11]], "contact_cell": [[13, 9], [14, 10]],
		"previous_cell": [[12, 9]], "origin": [[4, 7], [40, 10]],
		"origin_ap": [25], "attacker_ap": [16], "defender_ap": [null, 24], "state": ["battle", 0]
	}
	for field in invalid:
		for value in invalid[field]:
			var bad := sample.duplicate(true)
			bad.encounter[field] = value
			_reject(bad, "非法接敌字段 " + field)
	for point in [sample.cell, [4, 7], [14, 9], [40, 10], [14.5, 10]]:
		var bad := sample.duplicate(true)
		bad.enemy.cell = point
		_reject(bad, "非法敌军位置")
	for field in ["army_id", "hero_id"]:
		var bad := sample.duplicate(true)
		bad.enemy[field] = sample[field]
		_reject(bad, "重复军团或英雄")
	for person in [sample.hero_id, sample.units[0].unit_id, sample.enemy.hero_id]:
		var bad := sample.duplicate(true)
		bad.enemy.units[0].unit_id = person
		_reject(bad, "重复人员")
	var altered := sample.duplicate(true)
	altered.preview = true
	_reject(altered, "待确认和预览冲突")
	altered = sample.duplicate(true)
	altered.cell = [12, 10]
	altered.encounter.previous_cell = [11, 10]
	_reject(altered, "远程伪造接触")
	altered = sample.duplicate(true)
	altered.encounter = null
	altered.target = [14, 10]
	_reject(altered, "普通目标不能指向敌军格")


func _test_legacy() -> void:
	var move := _march()
	move.preview(Vector2i(34, 10))
	_roundtrip(move)
	var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saves.path))
	original.erase("enemy")
	original.erase("encounter")
	for version in [2, 1]:
		original.version = version
		if version == 1:
			original.erase("blocked_cells")
		_write(original)
		var data := saves.load_game()
		_check(not data.is_empty(), "旧档载入")
		var old: StrategyMovementSystem = data.movement
		_check(old.opponent == null and old.grid.occupied.is_empty() and old.cost() == 30, "旧档不添加敌军")
		_check(old.grid.blocked.size() == version - 1 and old.route.has(ENEMY), "按旧地形和旧目标还原")
		_check(saves.save_game(old, 1, true, FOCUS, 1.0) and saves.load_game().movement.opponent == null, "升级后不补刷敌军")


func _write(sample: Dictionary) -> void:
	var file := FileAccess.open(saves.path, FileAccess.WRITE)
	file.store_string(JSON.stringify(sample))
	file.close()


func _reject(sample: Dictionary, label: String) -> void:
	_write(sample)
	var failed := saves.load_game().is_empty() and not saves.error.is_empty()
	if failed:
		rejected += 1
	_check(failed, "异常档应拒绝 " + label)


func _check(ok: bool, message: String) -> void:
	if not ok:
		errors.append(message)
		push_error(message)
