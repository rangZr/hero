class_name StrategyBattleAdapter
extends RefCounted

## 一次主动接敌的内存安全点。地图、锁定名单和交给战场的请求互不共享人员对象。
const COST := StrategyEncounterSystem.BATTLE_COST

var day: int
var center: Vector2
var zoom: float
var selected: bool
var previous_cell: Vector2i
var attacker: StrategyArmyData
var defender: StrategyArmyData
var charged := false
var _size: Vector2i
var _step_duration: float
var _blocked: Array[Vector2i]
var _request: BattleRequest


static func capture(move: StrategyMovementSystem, date: int, focus: Vector2,
		scale: float, selection: bool) -> StrategyBattleAdapter:
	if not _valid_contact(move):
		return null
	var snapshot := StrategyBattleAdapter.new()
	snapshot.day = date
	snapshot.center = focus
	snapshot.zoom = scale
	snapshot.selected = selection
	snapshot.previous_cell = move.encounter.previous_cell
	snapshot.attacker = _copy_army(move.army)
	snapshot.defender = _copy_army(move.opponent)
	snapshot._size = move.bounds.size
	snapshot._step_duration = move.seconds_per_step
	snapshot._blocked.assign(move.grid.blocked.keys())
	return snapshot


static func _copy_army(army: StrategyArmyData) -> StrategyArmyData:
	var copy := StrategyArmyData.new()
	copy.cell = army.cell
	copy.ap = army.ap
	copy.roster = army.roster.duplicate_data()
	return copy


static func _valid_contact(move: StrategyMovementSystem) -> bool:
	if move == null or move.state != StrategyMovementSystem.State.CONTACT or move.encounter == null:
		return false
	var a := move.army
	var b := move.opponent
	return move.encounter.can_contact(a, b) and move.route.is_empty() \
		and move.grid.walkable(a.cell) and move.grid.occupied.has(b.cell) \
		and move.bounds.has_point(b.cell) and not move.grid.blocked.has(b.cell) \
		and a.distinct_from(b) and a.roster.faction_id == "player" and a.roster.control_mode == "player" \
		and b.roster.faction_id == "enemy" and b.roster.control_mode == "enemy_ai" \
		and a.ap >= 0 and a.ap <= a.DAILY_AP and b.ap >= 0 and b.ap <= b.DAILY_AP


static func composition(roster: BattleArmyData) -> Array[String]:
	var counts := {}
	for soldier in roster.units:
		var type := soldier.unit_type_id
		counts[type] = counts.get(type, 0) + 1
	var lines: Array[String] = []
	for type in BattleUnitData.KNOWN_UNIT_TYPES:
		if counts.has(type):
			var info: Dictionary = BattleUnitData.KNOWN_UNIT_TYPES[type]
			lines.append("%s（%s） × %d" % [info.display_name, info.role, counts[type]])
	return lines


func matches_map(move: StrategyMovementSystem, date: int) -> bool:
	return date == day and _valid_contact(move) and move.bounds.size == _size \
		and move.grid.blocked.keys() == _blocked and move.encounter.previous_cell == previous_cell \
		and move.army.cell == attacker.cell and move.opponent.cell == defender.cell \
		and move.army.ap == attacker.ap - (COST if charged else 0) and move.opponent.ap == defender.ap \
		and move.army.roster.to_dict() == attacker.roster.to_dict() \
		and move.opponent.roster.to_dict() == defender.roster.to_dict()


## 仅在进入部署时分配一次会战编号。重复点击不能重发请求。
func build_request(move: StrategyMovementSystem, date: int) -> BattleRequest:
	if _request != null or attacker.ap < COST or not matches_map(move, date):
		return null
	var id := "camp-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var request := BattleRequest.new(id, randi())
	request.source = "campaign"
	request.armies = [attacker.roster.duplicate_data(), defender.roster.duplicate_data()]
	if not request.validate().valid:
		return null
	request.map_size = BattleScene.recommended_map_size(request)
	_request = request.duplicate_data()
	return request


func can_start(move: StrategyMovementSystem, date: int, request: BattleRequest) -> bool:
	if charged or _request == null or request == null or not matches_map(move, date):
		return false
	if request.armies.size() != 2:
		return false
	for army in request.armies:
		if army == null or army.hero == null or army.units.has(null):
			return false
	return request.to_dict() == _request.to_dict()


## 只接受对应场景在原 begin_battle 成功后同步发来的通知。
func charge_started(move: StrategyMovementSystem, battle_id: String) -> bool:
	if charged or _request == null or battle_id != _request.battle_id or not matches_map(move, day):
		return false
	move.army.ap -= COST
	charged = true
	return true


## 正常返回沿用冻结的地图。若部署期间数据被其他调用方改动，从独立副本恢复。
func restore_movement() -> StrategyMovementSystem:
	var move := StrategyMovementSystem.new(_size, _copy_army(attacker), _step_duration, _blocked)
	move.set_opponent(_copy_army(defender))
	if charged:
		move.army.ap -= COST
	return move
