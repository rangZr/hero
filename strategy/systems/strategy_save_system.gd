class_name StrategySaveSystem
extends RefCounted

## 手动档、三个周档和独立战后档共用存取校验，始终按实际保存的地形恢复。
const SLOT := "user://strategy_s01.json"
const MANUAL := 0
const WEEKLY_SLOTS := 3
const AFTER_BATTLE := WEEKLY_SLOTS + 1
const VERSION := 5
const MAX_SIDE := 256

var path: String
var error := ""


func _init(slot: String = SLOT) -> void:
	path = slot


func slot_path(index: int) -> String:
	if index == MANUAL:
		return path
	if index == AFTER_BATTLE:
		return path.get_basename() + "_after_battle.json"
	if index < 1 or index > WEEKLY_SLOTS:
		return ""
	return "%s_weekly_%d.json" % [path.get_basename(), index]


func has_weekly() -> bool:
	for index in range(1, WEEKLY_SLOTS + 1):
		if FileAccess.file_exists(slot_path(index)):
			return true
	return false


func has_automatic() -> bool:
	return has_weekly() or FileAccess.file_exists(slot_path(AFTER_BATTLE))


func save_battle(movement: StrategyMovementSystem, day: int, selected: bool,
		camera_center: Vector2, zoom: float) -> bool:
	if movement.history.count() == 0 or movement.state != StrategyMovementSystem.State.IDLE:
		error = "没有已结算的会战"
		return false
	return _write(slot_path(AFTER_BATTLE), movement, day, selected, camera_center, zoom)


func save_weekly(movement: StrategyMovementSystem, day: int, selected: bool,
		camera_center: Vector2, zoom: float) -> bool:
	if not StrategyTurnSystem.starts_new_week(day):
		error = "尚未到周存档时间"
		return false
	# 第 8、15、22 日依次使用槽 1、2、3，第 29 日回到槽 1。
	var index := 1 + (StrategyTurnSystem.week_for(day) - 2) % WEEKLY_SLOTS
	return _write(slot_path(index), movement, day, selected, camera_center, zoom)


func save_game(movement: StrategyMovementSystem, day: int, selected: bool,
		camera_center: Vector2, zoom: float) -> bool:
	return _write(path, movement, day, selected, camera_center, zoom)


func _write(destination: String, movement: StrategyMovementSystem, day: int,
		selected: bool, camera_center: Vector2, zoom: float) -> bool:
	error = ""
	var army := movement.army
	var enemy := movement.opponent
	if not army.valid_roster() or army.roster.faction_id != "player" or army.roster.control_mode != "player":
		error = "军团名单无效"
		return false
	if enemy != null and (not army.distinct_from(enemy) or enemy.roster.faction_id != "enemy" \
			or enemy.roster.control_mode != "enemy_ai"):
		error = "敌军名单或双方编号无效"
		return false
	var obstacles: Array = []
	for cell in movement.grid.blocked:
		obstacles.append(_pair(cell))
	var snapshot := _army_snapshot(army)
	snapshot.merge({
		"version": VERSION, "map_size": _pair(movement.bounds.size), "day": day,
		"battle_history": movement.history.to_dict(),
		"blocked_cells": obstacles,
		"enemy": _army_snapshot(enemy) if enemy != null else null,
		"encounter": null,
		"target": null if movement.destination() == StrategyGrid.NONE else _pair(movement.destination()),
		"preview": movement.state == StrategyMovementSystem.State.PREVIEW,
		"selected": selected, "camera": [camera_center.x, camera_center.y, zoom],
	})
	var order := movement.encounter
	if order != null:
		if not movement.valid_encounter():
			error = "接敌目标已失效"
			return false
		snapshot.encounter = {
			"state": "contact" if movement.state == StrategyMovementSystem.State.CONTACT else "approach",
			"attacker_id": order.attacker_id, "defender_id": order.defender_id,
			"origin": _pair(order.origin), "origin_ap": order.origin_ap,
			"contact_cell": _pair(order.contact_cell), "target_cell": _pair(order.target_cell),
			"previous_cell": _pair(order.previous_cell),
			"attacker_ap": enemy.ap if movement.defending() else army.ap,
			"defender_ap": army.ap if movement.defending() else enemy.ap,
		}
	var temp := destination + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		error = "无法创建存档"
		return false
	file.store_string(JSON.stringify(snapshot, "\t", true, true))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	if not ok or _read(temp, destination == slot_path(AFTER_BATTLE)).is_empty():
		DirAccess.remove_absolute(temp)
		error = "存档校验失败，原存档未改动"
		return false
	# 先写临时文件并读回验证，避免写入中断时截断原档。
	if _replace(temp, destination) != OK:
		DirAccess.remove_absolute(temp)
		error = "无法替换存档"
		return false
	return true


func _replace(temp: String, destination: String) -> Error:
	return DirAccess.rename_absolute(temp, destination)


static func _army_snapshot(army: StrategyArmyData) -> Dictionary:
	var roster := army.roster
	var units: Array = []
	for soldier in roster.units:
		units.append({"unit_id": soldier.unit_id, "unit_type_id": soldier.unit_type_id})
	return {
		"army_id": roster.army_id, "hero_id": roster.hero.hero_id, "hero_name": roster.hero.display_name,
		"base_leadership": roster.hero.base_leadership, "leadership_bonus": roster.hero.leadership_bonus,
		"disbanded": army.disbanded, "trapped": army.trapped, "health": army.health_snapshot(),
		"units": units, "cell": _pair(army.cell), "ap": army.ap,
	}


func load_game(index: int = MANUAL) -> Dictionary:
	var source := slot_path(index)
	if source.is_empty():
		error = "不存在的存档槽位"
		return {}
	return _read(source, index == AFTER_BATTLE)


func _read(source: String, after_battle := false) -> Dictionary:
	error = "尚无战略地图存档"
	if not FileAccess.file_exists(source):
		return {}
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		error = "无法读取存档"
		return {}
	error = "存档内容无效"
	var json := JSON.new()
	var status := json.parse(file.get_as_text())
	file.close()
	if status != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	if not _integer(data.get("version"), 1, VERSION):
		error = "不支持此存档版本"
		return {}
	if not _point(data.get("map_size"), 1, MAX_SIDE) or not _integer(data.get("day"), 1, 2147483647):
		return {}
	var size := _cell(data.map_size)
	var bounds := Rect2i(Vector2i.ZERO, size)
	var obstacles: Array[Vector2i] = []
	# 版本 1 的地图全为平地。禁止将新局的岩壁套到旧档上。
	if data.version >= 2:
		if not data.get("blocked_cells") is Array or data.blocked_cells.size() > size.x * size.y:
			return {}
		for raw in data.blocked_cells:
			if not _point(raw, 0, MAX_SIDE) or not bounds.has_point(_cell(raw)):
				return {}
			obstacles.append(_cell(raw))
	if data.version >= 3 and (not data.has("enemy") or not data.has("encounter")):
		return {}
	if not data.get("selected") is bool or not data.get("preview") is bool or not data.has("target"):
		return {}
	var camera: Variant = data.get("camera")
	if not camera is Array or camera.size() != 3:
		return {}
	for value in camera:
		if not (value is float or value is int) or not is_finite(value) or value < 0 or value > 100000:
			return {}
	if camera[2] <= 0:
		return {}
	# 在独立对象上重建并校验。全部成功后才允许场景替换旧地图。
	var army := _read_army(data, "player", "player", int(data.version))
	if army == null:
		error = "军团编号、兵种或领导力无效"
		return {}
	var movement := StrategyMovementSystem.new(size, army, 0.18, obstacles)
	if movement.grid.blocked.size() != obstacles.size() or not movement.grid.walkable(army.cell):
		error = "存档地形重复或军团位置不可通行"
		return {}
	# 旧存档保持原图，不在玩家或待续路线之上凭空生成敌军。
	if data.version >= 3 and data.enemy != null:
		if not data.enemy is Dictionary:
			return {}
		var enemy := _read_army(data.enemy, "enemy", "enemy_ai", int(data.version))
		if enemy == null or not movement.set_opponent(enemy):
			error = "敌军位置、名单或双方编号无效"
			return {}
	if data.version >= 4:
		var history := StrategyBattleHistory.from_dict(data.get("battle_history"), int(data.day), bounds)
		if history == null or not history.agrees_with(army, int(data.day)) \
				or (movement.opponent != null and not history.agrees_with(movement.opponent, int(data.day))):
			error = "战报与人员记录不符"
			return {}
		movement.history = history
		var latest := history.latest()
		if not latest.is_empty() and ((movement.opponent == null) != (latest.enemy.action == "disband")):
			error = "敌军解散状态与战报不符"
			return {}
		if army.disbanded and (data.selected or data.target != null or data.encounter != null):
			error = "解散军团不能执行命令"
			return {}
		if not latest.is_empty() and latest.day == data.day and latest.outcome == "draw":
			movement.draw_opponent = latest.enemy.army_id
	var target := StrategyGrid.NONE
	if data.target != null:
		if not _point(data.target, 0, MAX_SIDE):
			return {}
		target = _cell(data.target)
	if data.version >= 3 and data.encounter != null:
		if not data.encounter is Dictionary or not _restore_encounter(movement, data.encounter, target, data.preview):
			error = "接敌记录与军团、位置或行动力不符"
			return {}
	elif target != StrategyGrid.NONE:
		if not movement.preview(target):
			error = "存档中的目的地不可到达"
			return {}
		if not data.preview:
			movement.pause()
	elif data.preview:
		return {}
	if after_battle and not _matches_battle_end(movement, int(data.day)):
		error = "战后档与最后一次会战的日期、位置或行动力不符"
		return {}
	error = ""
	return {
		"size": size, "army": army, "day": int(data.day), "target": target,
		"blocked_cells": obstacles, "movement": movement,
		"preview": data.preview, "selected": data.selected,
		"center": Vector2(camera[0], camera[1]), "zoom": float(camera[2]),
	}


## 只有战后专用槽位必须精确对应结算时刻。手动档和周档允许继续行军和过日。
static func _matches_battle_end(move: StrategyMovementSystem, day: int) -> bool:
	var last := move.history.latest()
	if last.is_empty() or last.day != day or move.state != StrategyMovementSystem.State.IDLE:
		return false
	for army: StrategyArmyData in [move.army, move.opponent]:
		if army == null:
			return last.enemy.action == "disband"
		var side: Dictionary = last.player if army == move.army else last.enemy
		if side.army_id != army.roster.army_id or _cell(side.after) != army.cell or side.ap != army.ap:
			return false
	return true


static func _read_army(data: Dictionary, faction: String, mode: String, version: int) -> StrategyArmyData:
	if not _text(data.get("army_id")) or not _text(data.get("hero_id")) or not _text(data.get("hero_name")):
		return null
	if not _point(data.get("cell"), 0, MAX_SIDE) or not _integer(data.get("ap"), 0, StrategyArmyData.DAILY_AP):
		return null
	var army := StrategyArmyData.new()
	army.cell = _cell(data.cell)
	army.ap = int(data.ap)
	var hero := BattleHeroData.new(data.hero_id, data.hero_name, faction)
	if version >= 4:
		if not _integer(data.get("base_leadership"), 0, 2147483647) \
				or not _integer(data.get("leadership_bonus"), -2147483647, 2147483647) \
				or not data.get("trapped") is bool:
			return null
		hero.base_leadership = int(data.base_leadership)
		hero.leadership_bonus = int(data.leadership_bonus)
		army.trapped = data.trapped
	army.roster = BattleArmyData.new(data.army_id, faction, mode, hero)
	if not data.get("units") is Array:
		return null
	for raw in data.units:
		if not raw is Dictionary or not _text(raw.get("unit_id")) or not _text(raw.get("unit_type_id")):
			return null
		if raw.has("is_hero") or raw.has("hero_id"):
			return null
		army.roster.units.append(BattleUnitData.new(raw.unit_id, raw.unit_type_id, faction))
	if version >= 5:
		if not data.get("disbanded") is bool:
			return null
		army.disbanded = data.disbanded
		if not army.restore_health(data.get("health")):
			return null
	elif version == 4:
		# v4 未记录生命值。保留当时已在编的编号，按满血迁移，历史战报不追溯改判。
		if not _integer(data.get("hero_rest_days"), 0, 3) or not data.get("wounded") is Array:
			return null
		var valid_ids := army.health_limits()
		valid_ids.erase(hero.hero_id)
		for id in data.wounded:
			if not _text(id) or not valid_ids.erase(id):
				return null
	return army if army.valid_roster() else null


static func _restore_encounter(move: StrategyMovementSystem, raw: Dictionary,
		target: Vector2i, preview: bool) -> bool:
	if raw.get("state") not in ["approach", "contact"] or not move.encounter_blocker().is_empty():
		return false
	if not _text(raw.get("attacker_id")) or not _text(raw.get("defender_id")):
		return false
	for key in ["origin_ap", "attacker_ap", "defender_ap"]:
		if not _integer(raw.get(key), 0, StrategyArmyData.DAILY_AP):
			return false
	for key in ["origin", "contact_cell", "target_cell", "previous_cell"]:
		if not _point(raw.get(key), 0, MAX_SIDE):
			return false
	if raw.attacker_id == move.opponent.roster.army_id:
		return not preview and raw.state == "contact" and _restore_defense(move, raw, target)
	if not move.preview_encounter():
		return false
	var order := move.encounter
	if raw.attacker_id != order.attacker_id or raw.defender_id != order.defender_id \
			or raw.attacker_ap != move.army.ap or raw.defender_ap != move.opponent.ap:
		return false
	if _cell(raw.target_cell) != order.target_cell or _cell(raw.contact_cell) != order.contact_cell \
			or target != order.contact_cell:
		return false
	order.origin = _cell(raw.origin)
	order.origin_ap = int(raw.origin_ap)
	order.previous_cell = _cell(raw.previous_cell)
	# 校验原命令的接触格与已走前缀，避免读档时改道、跳格或伪造来路。
	if not move.grid.walkable(order.origin) \
			or StrategyEncounterSystem.nearest_contact(move.grid, order.origin, order.target_cell) != target:
		return false
	var path := move.grid.shortest_path(order.origin, target)
	var walked := path.size() - move.route.size()
	if walked < 0 or (order.origin if walked == 0 else path[walked - 1]) != move.army.cell:
		return false
	if (order.origin if walked < 2 else path[walked - 2]) != order.previous_cell:
		return false
	if raw.state == "contact":
		if preview or not order.can_contact(move.army, move.opponent):
			return false
		# 直接恢复锁定状态，不调用 confirm，不重复发出到达信号。
		move.state = StrategyMovementSystem.State.CONTACT
	elif preview:
		if walked != 0 or order.origin_ap != move.army.ap:
			return false
	else:
		move.pause()
	return true


## 敌军来袭时只保存已抵达的接触格。恢复时不重复执行敌军回合。
static func _restore_defense(move: StrategyMovementSystem, raw: Dictionary, target: Vector2i) -> bool:
	var enemy := move.opponent
	if raw.defender_id != move.army.roster.army_id or raw.attacker_ap != enemy.ap \
			or raw.defender_ap != move.army.ap or _cell(raw.target_cell) != move.army.cell \
			or target != enemy.cell or _cell(raw.contact_cell) != target:
		return false
	var grid := StrategyGrid.new(move.bounds.size, move.grid.blocked.keys(), [move.army.cell])
	var origin := _cell(raw.origin)
	if not grid.walkable(origin) or StrategyEncounterSystem.nearest_contact(grid, origin, move.army.cell) != target:
		return false
	var path := grid.shortest_path(origin, target)
	if raw.origin_ap - path.size() != enemy.ap or (origin if path.size() < 2 else path[-2]) != _cell(raw.previous_cell):
		return false
	var order := StrategyEncounterSystem.plan(grid, enemy, move.army)
	if order == null:
		return false
	order.origin = origin
	order.origin_ap = int(raw.origin_ap)
	order.previous_cell = _cell(raw.previous_cell)
	return move.receive_attack(order, false)


static func _integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and value == floor(value)


static func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _point(value: Variant, low: int, high: int) -> bool:
	return value is Array and value.size() == 2 and _integer(value[0], low, high) and _integer(value[1], low, high)


static func _cell(pair: Array) -> Vector2i:
	return Vector2i(int(pair[0]), int(pair[1]))


static func _pair(point: Vector2i) -> Array:
	return [point.x, point.y]
