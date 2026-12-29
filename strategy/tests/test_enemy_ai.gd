extends SceneTree

const PLAYER := Vector2i(4, 10)
const ENEMY := Vector2i(14, 10)
var errors: Array[String] = []
var contacts := 0
var store := StrategySaveSystem.new("user://ai_day_%d.json" % OS.get_process_id())


func _initialize() -> void:
	for path in [store.path, store.path + ".tmp"]:
		if FileAccess.file_exists(path):
			push_error("同名文件已存在")
			quit(1)
			return
	_health_and_recovery()
	_pursuit_and_saves()
	_limited_and_interrupted()
	_retreat_and_rest()
	for path in [store.path, store.path + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if errors.is_empty():
		print("ENEMY_AI_PASS initiative=true no_reinforcements=true healing=20% mixed=4")
	quit(0 if errors.is_empty() else 1)


func _check(ok: bool, reason: String) -> void:
	if not ok:
		errors.append(reason)
		push_error(reason)


func _new(enemy := ENEMY, rocks: Array[Vector2i] = []) -> StrategyMovementSystem:
	var move := StrategyMovementSystem.new(Vector2i(40, 24), StrategyArmyData.starting_at(PLAYER), 0.18, rocks)
	_check(move.set_opponent(StrategyArmyData.enemy_at(enemy)), "设置敌军")
	contacts = 0
	move.contact_reached.connect(func(_order: StrategyEncounterSystem) -> void: contacts += 1)
	return move


func _health_and_recovery() -> void:
	var move := _new()
	for army: StrategyArmyData in [move.army, move.opponent]:
		army.roster.units.clear()
		for type in BattleUnitData.KNOWN_UNIT_TYPES:
			var unit := BattleUnitData.new(army.roster.faction_id + type, type, army.roster.faction_id)
			army.roster.units.append(unit)
			army.health[unit.unit_id] = 1.25
		army.health[army.roster.hero.hero_id] = 0.5
	var turn := StrategyTurnSystem.new()
	turn.day = 7
	_check(turn.end_day(move) and not turn.end_day(move) and turn.day == 8, "过周及连击保护")
	for army: StrategyArmyData in [move.army, move.opponent]:
		var side := army.roster.faction_id
		_check(army.health[side + "militia"] == 21.25 and army.health[side + "veteran"] == 16.25 \
			and army.health[side + "ranged"] == 16.25 and army.health[side + "elite"] == 30.25 \
			and army.hero_hp() == 90.5, "普通、进阶、远程、精锐、英雄按最大值分别回复")
		_check(army.roster.leadership_used() == 12 and army.roster.units.size() == 4, "没有满编或增员")
	var before := move.army.health_snapshot()
	_check(store.save_game(move, 8, true, Vector2(900, 620), 0.8), "记录各职业生命")
	move = store.load_game().movement
	_check(move.army.health_snapshot() == before, "读档不补血")
	for i in 14:
		var clock := StrategyTurnSystem.new()
		clock.day = 8 + i
		clock.end_day(move)
	_check(move.army.health.is_empty() and move.opponent.health.is_empty(), "双方封顶")
	_check(move.army.ready_count() == 4 and move.opponent.ready_count() == 4, "跨两周均不补员")


func _pursuit_and_saves() -> void:
	var rocks: Array[Vector2i] = [Vector2i(8, 10), Vector2i(8, 11), Vector2i(8, 9)]
	var move := _new(ENEMY, rocks)
	var ai := StrategyEnemyAI.plan(move)
	_check(ai.intent == "pursue" and ai.march.cost() > 9, "绕岩壁主动追击")
	var path := ai.march.route.duplicate()
	var prev := ENEMY
	for cell in path:
		ai.advance(move, StrategyEnemyAI.STEP_SECONDS)
		_check(move.opponent.cell == cell and StrategyEncounterSystem.adjacent(prev, cell) \
			and not rocks.has(cell) and cell != PLAYER, "不穿墙不重叠")
		prev = cell
	_check(ai.advance(move, 10) and contacts == 1 and move.defending() and move.valid_encounter(), "重复完成只触发一次")
	_check(move.opponent.ap == 24 - path.size() and move.army.ap == 24, "只扣进攻方路费")
	_check(store.save_game(move, 2, true, Vector2(900, 620), 0.8), "储存敌方来袭")
	var load_data := store.load_game()
	_check(not load_data.is_empty() and load_data.movement.defending() and load_data.movement.encounter.previous_cell == path[-2], "存读档保留敌军来路")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store.path))
	for key in ["attacker_id", "defender_id", "origin", "origin_ap", "previous_cell", "attacker_ap", "defender_ap", "state"]:
		var bad := raw.duplicate(true)
		match key:
			"origin", "previous_cell": bad.encounter[key] = [0, 0]
			"attacker_id", "defender_id": bad.encounter[key] = "other"
			"state": bad.encounter.state = "approach"
			_: bad.encounter[key] -= 1
		var file := FileAccess.open(store.path, FileAccess.WRITE)
		file.store_string(JSON.stringify(bad))
		file.close()
		_check(store.load_game().is_empty(), "拒绝异常来袭档 " + key)
	var point := StrategyBattleAdapter.capture(move, 2, Vector2(900, 620), 0.8, true)
	var req := point.build_request(move, 2)
	_check(point.defending and point.attacker.roster.faction_id == "enemy" and req.armies[0].control_mode == "player", "进攻方与控制顺序独立")
	_check(point.charge_started(move, req.battle_id) and not point.charge_started(move, req.battle_id), "防守场开战费唯一")
	_check(move.army.ap == 24 and point.restore_movement().opponent.ap == 23 - path.size(), "开战费由敌军承担")


func _limited_and_interrupted() -> void:
	var move := _new(Vector2i(29, 10))
	var ai := StrategyEnemyAI.plan(move)
	_check(ai.advance(move, 100.0) and move.opponent.ap == 0 and move.opponent.cell == Vector2i(5, 10) \
		and contacts == 0 and move.encounter == null, "刚好付完路费不能透支进攻")
	StrategyTurnSystem.new().end_day(move)
	ai = StrategyEnemyAI.plan(move)
	_check(ai.advance(move, 1.0) and move.defending() and move.opponent.ap == 24 and contacts == 1, "次日原地进攻不扣路费")
	move = _new(Vector2i(39, 10))
	ai = StrategyEnemyAI.plan(move)
	_check(ai.advance(move, 100.0) and move.opponent.cell == Vector2i(15, 10) and move.opponent.ap == 0 and contacts == 0, "长途追击按 24 点截断")
	move = _new()
	ai = StrategyEnemyAI.plan(move)
	ai.advance(move, 0.04)
	var old := move.opponent
	move.set_opponent(null)
	_check(ai.advance(move, 100.0) and old.ap == 24 and old.cell == ENEMY and contacts == 0, "敌军消失停止旧命令")
	move = _new(ENEMY, [ENEMY+Vector2i.LEFT, ENEMY+Vector2i.RIGHT, ENEMY+Vector2i.UP, ENEMY+Vector2i.DOWN])
	ai = StrategyEnemyAI.plan(move)
	_check(ai.intent == "hold" and ai.advance(move, 1.0) and move.opponent.ap == 24 and contacts == 0, "无路保持原地")


func _retreat_and_rest() -> void:
	var move := _new(Vector2i(6, 10), [Vector2i(7, 10)])
	for soldier in move.opponent.roster.units:
		move.opponent.health[soldier.unit_id] = 10.0
	var turn := StrategyTurnSystem.new()
	turn.end_day(move)
	var ai := StrategyEnemyAI.plan(move)
	_check(ai.intent == "withdraw" and not ai.march.route.has(Vector2i(7, 10)), "低血量避战并绕岩壁撤离")
	ai.advance(move, 100.0)
	_check(move.opponent.cell.distance_to(PLAYER) > 2.0 and move.opponent.ap == 18 and contacts == 0, "撤离耗费步数，不主动触战")
	for i in 3:
		StrategyTurnSystem.new().end_day(move)
		ai = StrategyEnemyAI.plan(move)
		ai.advance(move, 100.0)
	_check(ai.intent == "pursue" and move.defending() and contacts == 1, "生命恢复后重新追击")
	move = _new()
	move.opponent.roster.units.resize(1)
	for i in 8:
		StrategyTurnSystem.new().end_day(move)
		ai = StrategyEnemyAI.plan(move)
		ai.advance(move, 100.0)
	_check(ai.intent == "hold" and move.opponent.ready_count() == 1 and move.opponent.cell == ENEMY, "兵少且距离安全，休整不补兵")
