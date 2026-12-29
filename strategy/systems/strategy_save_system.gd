class_name StrategySaveSystem
extends RefCounted

## 手动档与三个周档共用存取校验，始终按实际保存的地形恢复。
const SLOT := "user://strategy_s01.json"
const MANUAL := 0
const WEEKLY_SLOTS := 3
const VERSION := 2
const MAX_SIDE := 256

var path: String
var error := ""


func _init(slot: String = SLOT) -> void:
	path = slot


func slot_path(index: int) -> String:
	if index == MANUAL:
		return path
	if index < 1 or index > WEEKLY_SLOTS:
		return ""
	return "%s_weekly_%d.json" % [path.get_basename(), index]


func has_weekly() -> bool:
	for index in range(1, WEEKLY_SLOTS + 1):
		if FileAccess.file_exists(slot_path(index)):
			return true
	return false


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
	if not army.valid_roster():
		error = "军团名单无效"
		return false
	var roster := army.roster
	var units: Array = []
	for soldier in roster.units:
		units.append({"unit_id": soldier.unit_id, "unit_type_id": soldier.unit_type_id})
	var obstacles: Array = []
	for cell in movement.grid.blocked:
		obstacles.append(_pair(cell))
	var snapshot := {
		"version": VERSION, "map_size": _pair(movement.bounds.size), "day": day,
		"blocked_cells": obstacles,
		"army_id": roster.army_id, "hero_id": roster.hero.hero_id, "hero_name": roster.hero.display_name,
		"units": units, "cell": _pair(army.cell), "ap": army.ap,
		"target": null if movement.route.is_empty() else _pair(movement.destination()),
		"preview": movement.state == StrategyMovementSystem.State.PREVIEW,
		"selected": selected, "camera": [camera_center.x, camera_center.y, zoom],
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
	if not ok or _read(temp).is_empty():
		DirAccess.remove_absolute(temp)
		error = "存档校验失败，原存档未改动"
		return false
	# 先写临时文件并读回验证，避免写入中断时截断原档。
	if DirAccess.rename_absolute(temp, destination) != OK:
		DirAccess.remove_absolute(temp)
		error = "无法替换存档"
		return false
	return true


func load_game(index: int = MANUAL) -> Dictionary:
	var source := slot_path(index)
	if source.is_empty():
		error = "不存在的存档槽位"
		return {}
	return _read(source)


func _read(source: String) -> Dictionary:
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
	var grid := StrategyGrid.new(size, obstacles)
	if not _point(data.get("cell"), 0, MAX_SIDE) or not bounds.has_point(_cell(data.cell)):
		return {}
	if grid.blocked.size() != obstacles.size() or not grid.walkable(_cell(data.cell)):
		error = "存档地形重复或军团位置不可通行"
		return {}
	if not _integer(data.get("ap"), 0, StrategyArmyData.DAILY_AP):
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
	if not _text(data.get("army_id")) or not _text(data.get("hero_id")) or not _text(data.get("hero_name")):
		return {}
	var army := StrategyArmyData.new()
	army.cell = _cell(data.cell)
	army.ap = int(data.ap)
	var hero := BattleHeroData.new(data.hero_id, data.hero_name, "player")
	army.roster = BattleArmyData.new(data.army_id, "player", "player", hero)
	if not data.get("units") is Array:
		return {}
	for raw in data.units:
		if not raw is Dictionary or not _text(raw.get("unit_id")) or not _text(raw.get("unit_type_id")):
			return {}
		if raw.has("is_hero") or raw.has("hero_id"):
			return {}
		army.roster.units.append(BattleUnitData.new(raw.unit_id, raw.unit_type_id, "player"))
	if not army.valid_roster():
		error = "军团编号、兵种或领导力无效"
		return {}
	var target := StrategyMovementSystem.NO_CELL
	if data.target != null:
		if not _point(data.target, 0, MAX_SIDE):
			return {}
		target = _cell(data.target)
		if grid.shortest_path(army.cell, target).is_empty():
			error = "存档中的目的地不可到达"
			return {}
	elif data.preview:
		return {}
	error = ""
	return {
		"size": size, "army": army, "day": int(data.day), "target": target,
		"blocked_cells": obstacles,
		"preview": data.preview, "selected": data.selected,
		"center": Vector2(camera[0], camera[1]), "zoom": float(camera[2]),
	}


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
