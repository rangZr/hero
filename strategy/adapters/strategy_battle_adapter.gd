class_name StrategyBattleAdapter
extends RefCounted

## 一次主动接敌的内存安全点。地图、锁定名单和交给战场的请求互不共享人员对象。
const COST := StrategyEncounterSystem.BATTLE_COST

var day: int
var center: Vector2
var zoom: float
var selected: bool
var previous_cell: Vector2i
var player: StrategyArmyData
var enemy: StrategyArmyData
var defending := false
var attacker: StrategyArmyData:
	get: return enemy if defending else player
var defender: StrategyArmyData:
	get: return player if defending else enemy
var charged := false
var _size: Vector2i
var _step_duration: float
var _blocked: Array[Vector2i]
var _request: BattleRequest
var _history: StrategyBattleHistory
var _receipt: Dictionary = {}


static func capture(move: StrategyMovementSystem, date: int, focus: Vector2,
		scale: float, selection: bool) -> StrategyBattleAdapter:
	if not _valid_contact(move) or not move.history.agrees_with(move.army, date) \
			or not move.history.agrees_with(move.opponent, date):
		return null
	var snapshot := StrategyBattleAdapter.new()
	snapshot.day = date
	snapshot.center = focus
	snapshot.zoom = scale
	snapshot.selected = selection
	snapshot.previous_cell = move.encounter.previous_cell
	snapshot.player = move.army.duplicate_data()
	snapshot.enemy = move.opponent.duplicate_data()
	snapshot.defending = move.defending()
	snapshot._size = move.bounds.size
	snapshot._step_duration = move.seconds_per_step
	snapshot._history = move.history
	snapshot._blocked.assign(move.grid.blocked.keys())
	return snapshot


static func _valid_contact(move: StrategyMovementSystem) -> bool:
	if move == null or move.state != StrategyMovementSystem.State.CONTACT or move.encounter == null:
		return false
	var a := move.army
	var b := move.opponent
	return move.valid_encounter() and StrategyEncounterSystem.adjacent(a.cell, b.cell) \
		and move.encounter.contact_cell == (b.cell if move.defending() else a.cell) and move.route.is_empty() \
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
	return date == day and _valid_contact(move) and move.history == _history and move.bounds.size == _size \
		and move.grid.blocked.keys() == _blocked and move.encounter.previous_cell == previous_cell \
		and move.defending() == defending and move.army.cell == player.cell and move.opponent.cell == enemy.cell \
		and move.army.ap == player.ap - (COST if charged and not defending else 0) \
		and move.opponent.ap == enemy.ap - (COST if charged and defending else 0) \
		and move.army.same_personnel(player) and move.opponent.same_personnel(enemy)


## 仅在进入部署时分配一次会战编号。重复点击不能重发请求。
func build_request(move: StrategyMovementSystem, date: int) -> BattleRequest:
	if _request != null or attacker.ap < COST or not matches_map(move, date):
		return null
	var id := "camp-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var request := BattleRequest.new(id, randi())
	request.source = "campaign"
	# 战场控制顺序固定为玩家、敌方。战略上的主动方只改变进退方向与付费方。
	request.armies = [player.battle_roster(), enemy.battle_roster()]
	var health := player.health_snapshot()
	health.merge(enemy.health_snapshot())
	request.metadata = {"campaign_health": health, "attacker_id": attacker.roster.army_id}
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
	var payer := move.opponent if defending else move.army
	payer.ap -= COST
	charged = true
	return true


## 场上按士兵、英雄出场，请求按英雄、士兵列出。比较编号集合，不能依赖顺序。
func matches_result(result: BattleResult) -> bool:
	if not charged or _request == null or result == null or result.battle_id != _request.battle_id:
		return false
	var expected := _request.personnel_ids()
	var submitted := result.original_personnel_ids.duplicate()
	expected.sort()
	submitted.sort()
	return submitted == expected


## 旧回调仍可能持有交战前的地图对象。写档成功后在同一安全点留一份回执。
func remember_report(report: Dictionary) -> void:
	if _receipt.is_empty() and _request != null and report.battle_id == _request.battle_id:
		_receipt = report.duplicate(true)


func receipt(battle_id: String) -> Dictionary:
	return _receipt.duplicate(true) if _receipt.get("battle_id") == battle_id else {}


## 正常返回沿用冻结的地图。若部署期间数据被其他调用方改动，从独立副本恢复。
func restore_movement() -> StrategyMovementSystem:
	var move := StrategyMovementSystem.new(_size, player.duplicate_data(), _step_duration, _blocked)
	move.history = _history
	move.set_opponent(enemy.duplicate_data())
	if charged:
		var payer := move.opponent if defending else move.army
		payer.ap -= COST
	return move
