class_name StrategySaveSystem
extends RefCounted

## 仅存地图所需的名单与指令，不序列化节点、战斗属性、动画进度或整条路径。
const SLOT := "user://strategy_s01.json"
const VERSION := 1
const MAX_SIDE := 256

var path: String
var error := ""


func _init(slot: String = SLOT) -> void:
	path = slot


func save_game(movement: StrategyMovementSystem, day: int, selected: bool,
		camera_center: Vector2, zoom: float) -> bool:
	error = ""
	var army := movement.army
	if not army.valid_roster():
		error = "军团名单无效"
		return false
	var roster := army.roster
	var units: Array = []
	for soldier in roster.units:
		units.append({"unit_id": soldier.unit_id, "unit_type_id": soldier.unit_type_id})
	var snapshot := {
		"version": VERSION, "map_size": _pair(movement.bounds.size), "day": day,
		"army_id": roster.army_id, "hero_id": roster.hero.hero_id, "hero_name": roster.hero.display_name,
		"units": units, "cell": _pair(army.cell), "ap": army.ap,
		"target": null if movement.route.is_empty() else _pair(movement.destination()),
		"preview": movement.state == StrategyMovementSystem.State.PREVIEW,
		"selected": selected, "camera": [camera_center.x, camera_center.y, zoom],
	}
	var temp := path + ".tmp"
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
	if DirAccess.rename_absolute(temp, path) != OK:
		error = "无法替换存档"
		return false
	return true


func load_game() -> Dictionary:
	return _read(path)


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
	if not _integer(data.get("version"), VERSION, VERSION):
		error = "不支持此存档版本"
		return {}
	if not _point(data.get("map_size"), 1, MAX_SIDE) or not _integer(data.get("day"), 1, 2147483647):
		return {}
	var size := _cell(data.map_size)
	var bounds := Rect2i(Vector2i.ZERO, size)
	if not _point(data.get("cell"), 0, MAX_SIDE) or not bounds.has_point(_cell(data.cell)):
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
		if not bounds.has_point(target) or target == army.cell:
			return {}
	elif data.preview:
		return {}
	error = ""
	return {
		"size": size, "army": army, "day": int(data.day), "target": target,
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
