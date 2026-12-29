class_name StrategyBattleHistory
extends RefCounted

## 每场仅保存核对后的逐人战报和原始战果指纹。战斗帧事件不随存档增长。
const OUTCOMES := ["player_victory", "enemy_victory", "draw"]
const HERO_STATES := {"surviving": "active", "fallen": "fallen", "routed": "routed", "evacuated": "scattered"}
const HERO_REST_DAYS := 3
var _reports: Dictionary = {}


func count() -> int:
	return _reports.size()


func get_report(battle_id: String) -> Dictionary:
	return _reports.get(battle_id, {}).duplicate(true)


func at(index: int) -> Dictionary:
	if index < 0 or index >= count():
		return {}
	return _reports.values()[index].duplicate(true)


func latest() -> Dictionary:
	return at(count() - 1)


## 已有报告只读共享。新报告和变动后的两军一起存入候选地图。
func with_report(report: Dictionary) -> StrategyBattleHistory:
	if _reports.has(report.battle_id):
		return null
	var next := StrategyBattleHistory.new()
	next._reports = _reports.duplicate()
	next._reports[report.battle_id] = report.duplicate(true)
	return next


static func tally(side: Dictionary) -> Dictionary:
	var t := {"deployed": 0, "surviving": 0, "fallen": 0, "evacuated": 0, "routed": 0,
		"reserve": 0, "dead": 0, "wounded": 0, "ready": 0, "enrolled": 0, "used": 0}
	for person in side.people:
		t[person.state] += 1
		if person.state != "reserve":
			t.deployed += 1
			t[person.fate] += 1
		if person.fate != "dead":
			t.enrolled += 1
			t.used += int(BattleUnitData.KNOWN_UNIT_TYPES[person.type].leadership_cost)
	return t


func to_dict() -> Dictionary:
	# Godot 从 JSON 读取的数字为浮点。先按同一格式归一化再核对完整性。
	var rows: Array = JSON.parse_string(JSON.stringify(_reports.values()))
	return {"reports": rows, "checksum": JSON.stringify(rows).sha256_text()}


static func from_dict(raw: Variant, day: int, bounds: Rect2i) -> StrategyBattleHistory:
	if not raw is Dictionary or not raw.get("reports") is Array \
			or raw.get("checksum") != JSON.stringify(raw.reports).sha256_text():
		return null
	var history := StrategyBattleHistory.new()
	var last_day := 1
	for report in raw.reports:
		if not report is Dictionary or not _text(report.get("battle_id")) or history._reports.has(report.battle_id) \
				or not _text(report.get("fingerprint")) or report.fingerprint.length() != 64 \
				or not report.fingerprint.is_valid_hex_number(false) or report.get("outcome") not in OUTCOMES \
				or not _number(report.get("day"), day) or report.day < last_day:
			return null
		var seen := {}
		if not _side_valid(report.get("player"), bounds, seen) or not _side_valid(report.get("enemy"), bounds, seen):
			return null
		if report.player.army_id == report.enemy.army_id or report.player.after == report.enemy.after:
			return null
		last_day = int(report.day)
		history._reports[report.battle_id] = report.duplicate(true)
	return history


static func _side_valid(side: Variant, bounds: Rect2i, seen: Dictionary) -> bool:
	if not side is Dictionary or not side.get("people") is Array:
		return false
	for key in ["army_id", "hero_id", "hero_name"]:
		if not _text(side.get(key)):
			return false
	if seen.has(side.hero_id) or side.get("hero_state") not in HERO_STATES.values() \
			or side.get("action") not in ["advance", "retreat", "trapped", "hold", "draw"] \
			or not _number(side.get("ap"), StrategyArmyData.DAILY_AP) or not _number(side.get("capacity"), 2147483647):
		return false
	seen[side.hero_id] = true
	for key in ["before", "after"]:
		var cell: Variant = side.get(key)
		if not cell is Array or cell.size() != 2 or not _number(cell[0], bounds.size.x - 1) \
				or not _number(cell[1], bounds.size.y - 1):
			return false
	for person in side.people:
		if not person is Dictionary or not _text(person.get("id")) or seen.has(person.id) \
				or not BattleUnitData.KNOWN_UNIT_TYPES.has(person.get("type")):
			return false
		var fate: Variant = person.get("fate")
		match person.get("state"):
			"surviving", "evacuated", "routed":
				if fate != "ready":
					return false
			"fallen":
				if fate not in ["dead", "wounded"]:
					return false
			"reserve":
				if fate != "wounded":
					return false
			_: return false
		seen[person.id] = true
	return tally(side).used <= side.capacity


## S04 没有征募或伤兵治疗。检查最近一次参战后留在本军的每个编号及伤情。
func agrees_with(army: StrategyArmyData, day: int) -> bool:
	var rows := _reports.values()
	for i in range(rows.size() - 1, -1, -1):
		var side: Dictionary = rows[i].player if army.roster.faction_id == "player" else rows[i].enemy
		if side.army_id != army.roster.army_id:
			continue
		var rest := maxi(0, HERO_REST_DAYS - (day - int(rows[i].day))) if side.hero_state == "fallen" else 0
		if army.roster.hero.hero_id != side.hero_id or army.hero_rest_days != rest \
				or army.roster.hero.effective_leadership() != side.capacity:
			return false
		if day == rows[i].day and army.roster.faction_id == "player" and army.ap > side.ap:
			return false
		var expected := {}
		for person in side.people:
			if person.fate != "dead":
				expected[person.id] = person
		if army.roster.units.size() != expected.size():
			return false
		for soldier in army.roster.units:
			var entry: Dictionary = expected.get(soldier.unit_id, {})
			if entry.is_empty() or entry.type != soldier.unit_type_id \
					or army.wounded.has(soldier.unit_id) != (entry.fate == "wounded"):
				return false
		return true
	return true


static func _number(value: Variant, maximum: int) -> bool:
	return (value is int or value is float) and value >= 0 and value <= maximum and value == floor(value)


static func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()
