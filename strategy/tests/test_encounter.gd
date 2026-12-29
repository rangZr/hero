extends SceneTree

const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const Encounter = preload("res://strategy/systems/strategy_encounter_system.gd")
const START := Vector2i(4, 10)
const ENEMY := Vector2i(14, 10)
const CONTACT := Vector2i(13, 10)
var errors: Array[String] = []
var contacts: Array[StrategyEncounterSystem] = []


func _initialize() -> void:
	_test_passage()
	_test_approach()
	_test_boundaries()
	_test_invalid_target()
	_test_reverse()
	_test_reference()
	if errors.is_empty():
		print("S02_ENCOUNTER_PASS approach=9 ap=15 bypass=32 pairs=960")
	quit(0 if errors.is_empty() else 1)


func _march(start := START, target := ENEMY, obstacles: Array[Vector2i] = []) -> StrategyMovementSystem:
	var move := Move.new(Vector2i(40, 24), StrategyArmyData.starting_at(start), 0.25, obstacles)
	_check(move.set_opponent(StrategyArmyData.enemy_at(target)), "放置敌方军团")
	contacts.clear()
	move.contact_reached.connect(_record)
	return move


func _record(order: StrategyEncounterSystem) -> void:
	contacts.append(order)


func _test_passage() -> void:
	var move := _march()
	var foe := move.opponent
	_check(move.army.distinct_from(foe) and foe.roster.control_mode == "enemy_ai", "两军编号与控制权")
	_check(foe.roster.hero.effective_leadership() == 150 and foe.roster.leadership_used() == 24, "敌军领导力")
	_check(not move.grid.walkable(ENEMY) and not move.grid.blocked.has(ENEMY), "占格独立于地形")
	_check(not move.grid.reachable(START, 24).has(ENEMY) and not move.preview(ENEMY), "普通行军不能进入敌军格")
	_check(move.preview(CONTACT) and move.confirm(), "可走到相邻空地")
	move.advance(5.0)
	_check(move.state == Move.State.IDLE and contacts.is_empty(), "路过或停在邻格不自动接敌")
	_check(move.army.ap == 15 and move.army.cell == CONTACT, "邻格费用")
	move = _march()
	_check(move.preview(Vector2i(34, 10)) and move.cost() == 32 and not move.route.has(ENEMY), "30 格直线被占后绕行 32 格")
	_check(not move.grid.reachable(START, 30).has(Vector2i(34, 10)), "可达区考虑敌军阻挡")
	var planned := move.route.duplicate()
	move.confirm()
	for i in planned.size():
		if i == 24:
			_check(move.state == Move.State.PAUSED and move.army.ap == 0, "绕行跨日暂停")
			StrategyTurnSystem.new().end_day(move)
			move.confirm()
		move.advance(0.25)
		_check(move.army.cell == planned[i] and move.army.cell != ENEMY, "绕行轨迹")
	_check(move.army.ap == 16 and contacts.is_empty() and move.opponent.cell == ENEMY, "绕行总费及静止敌军")


func _test_approach() -> void:
	var move := _march()
	_check(move.preview_encounter() and move.cost() == 9 and move.today_end() == CONTACT, "预览最近接触格")
	_check(move.army.ap == 24 and move.opponent.ap == 24 and move.confirm(), "确认前后未扣费")
	move.advance(0.625)
	move.cancel()
	_check(move.army.cell == Vector2i(6, 10) and move.army.ap == 22 and move.fraction == 0.0, "半步取消只扣两点")
	_check(move.encounter == null and contacts.is_empty(), "中途取消清除意图")
	move.preview_encounter()
	_check(move.preview(CONTACT) and move.encounter == null, "同一接触格改为普通行军")
	_check(move.preview_encounter() and move.confirm() and not move.confirm(), "禁止重复确认")
	move.advance(20.0)
	_check(move.state == Move.State.CONTACT and move.army.cell == CONTACT and move.army.ap == 15, "接近后只扣 9 点")
	_check(contacts.size() == 1 and contacts[0] == move.encounter, "抵达只通知一次")
	var order := move.encounter
	_check(order.attacker_id == move.army.roster.army_id and order.defender_id == move.opponent.roster.army_id, "双方编号")
	_check(order.origin == Vector2i(6, 10) and order.origin_ap == 22 and order.previous_cell == Vector2i(12, 10), "发令位置与来路")
	_check(order.contact_cell == CONTACT and order.target_cell == ENEMY, "双方接敌前位置")
	for i in 4:
		move.advance(5.0)
		_check(not move.confirm() and not move.preview_encounter() and not move.preview(START), "待确认锁定移动")
	_check(contacts.size() == 1 and move.encounter == order and move.army.ap == 15, "锁定期间无重入或扣费")
	move.cancel()
	_check(move.state == Move.State.IDLE and move.army.ap == 15 and move.army.cell == CONTACT, "取消接敌保留路费")
	_check(move.preview_encounter() and move.cost() == 0 and move.confirm(), "相邻时原地接敌")
	_check(contacts.size() == 2 and move.encounter != order and move.army.ap == 15, "新意图只产生一份新记录")


func _test_boundaries() -> void:
	var move := _march(Vector2i(13, 9))
	_check(move.preview_encounter() and move.cost() == 1 and move.destination() == CONTACT, "对角要走一步，等距固定择左")
	move.confirm()
	move.advance(0.24)
	_check(contacts.is_empty(), "不到整格不能接敌")
	move.advance(0.02)
	_check(contacts.size() == 1 and move.army.ap == 23, "对角已到接触格")
	move = _march()
	move.army.ap = 9
	move.preview_encounter()
	move.confirm()
	move.advance(10.0)
	_check(move.army.ap == 0 and move.state == Move.State.CONTACT and contacts.size() == 1, "恰好到达允许零点接触")
	StrategyTurnSystem.new().end_day(move)
	move.advance(3.0)
	_check(move.state == Move.State.PAUSED and contacts.size() == 1 and move.army.ap == 24, "次日不得自动接敌")
	_check(move.confirm() and contacts.size() == 2 and move.army.ap == 24, "手动再次确认不扣路费")
	move = _march()
	move.army.ap = 3
	move.preview_encounter()
	move.confirm()
	move.advance(10.0)
	_check(move.army.ap == 0 and move.army.cell == Vector2i(7, 10) and move.cost() == 6, "点数不足保留接近意图")
	_check(not move.confirm() and contacts.is_empty(), "点数不足不透支")
	StrategyTurnSystem.new().end_day(move)
	move.confirm()
	move.advance(10.0)
	_check(contacts.size() == 1 and move.army.ap == 18 and move.army.cell == CONTACT, "跨日接近按实际余程扣点")
	var rocks: Array[Vector2i] = [CONTACT, ENEMY + Vector2i.RIGHT, ENEMY + Vector2i.UP, ENEMY + Vector2i.DOWN]
	move = _march(START, ENEMY, rocks)
	_check(not move.preview_encounter() and move.army.ap == 24 and move.route.is_empty(), "无可达相邻格")
	rocks.pop_back()
	move = _march(START, ENEMY, rocks)
	_check(move.preview_encounter() and move.destination() == ENEMY + Vector2i.DOWN and move.cost() == 11, "选择唯一可达格")
	_check(not move.set_opponent(StrategyArmyData.enemy_at(START)) and move.opponent.cell == ENEMY, "拒绝位置重叠")
	_check(not move.set_opponent(StrategyArmyData.enemy_at(CONTACT)), "拒绝敌军落在岩壁")


func _test_invalid_target() -> void:
	for reason in ["moved", "gone", "friendly", "replaced", "hero"]:
		var move := _march()
		move.preview_encounter()
		move.confirm()
		move.advance(0.625)
		match reason:
			"moved": move.opponent.cell = Vector2i(12, 10)
			"gone": move.set_opponent(null)
			"friendly": move.opponent.roster.faction_id = "player"
			"replaced": move.opponent.roster.army_id = "replacement"
			"hero": move.opponent.roster.hero = null
		move.advance(100.0)
		_check(move.army.cell == Vector2i(6, 10) and move.army.ap == 22, "目标失效停在最后整格 " + reason)
		_check(move.encounter == null and move.route.is_empty() and contacts.is_empty(), "不追向失效目标 " + reason)
		if reason == "moved":
			_check(move.grid.walkable(ENEMY) and not move.grid.walkable(move.opponent.cell), "迁移占格")
			_check(move.preview_encounter() and move.cost() == 5, "重新规划才追新位置")
	var move := _march()
	move.preview_encounter()
	move.opponent.cell = Vector2i(12, 11)
	_check(not move.confirm() and move.encounter == null, "确认前失效")
	move = _march(CONTACT)
	move.preview_encounter()
	move.confirm()
	move.set_opponent(null)
	_check(move.state == Move.State.IDLE and move.grid.walkable(ENEMY), "接触后失效应解除锁定")


func _test_reverse() -> void:
	var player := StrategyArmyData.starting_at(START)
	var enemy := StrategyArmyData.enemy_at(ENEMY)
	var reverse := Move.new(Vector2i(40, 24), enemy)
	_check(reverse.set_opponent(player) and not reverse.preview(START), "玩家同样占格阻挡敌军")
	_check(reverse.preview_encounter() and reverse.destination() == Vector2i(5, 10), "判定接口支持交换发起方")
	_check(reverse.encounter.attacker_id == enemy.roster.army_id and player.ap == 24, "交换发起方不改另一军进度")


func _test_reference() -> void:
	# 与独立四向 A* 比较每个候选接触格的实际路程。含边角、窄路和完全断路。
	var rng := RandomNumberGenerator.new()
	rng.seed = 121402
	var size := Vector2i(10, 8)
	for sample in 12:
		var ref := AStarGrid2D.new()
		ref.region = Rect2i(Vector2i.ZERO, size)
		ref.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		ref.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
		ref.update()
		var start := Vector2i(sample % size.x, sample % size.y)
		var rocks: Array[Vector2i] = []
		for y in size.y:
			for x in size.x:
				var cell := Vector2i(x, y)
				if cell != start and rng.randf() < 0.36:
					rocks.append(cell)
					ref.set_point_solid(cell)
		for y in size.y:
			for x in size.x:
				var target := Vector2i(x, y)
				var move := Move.new(size, StrategyArmyData.starting_at(start), 0.1, rocks)
				var placed := move.set_opponent(StrategyArmyData.enemy_at(target))
				if target == start or ref.is_point_solid(target):
					_check(not placed, "非法敌军出生格")
					continue
				ref.set_point_solid(target)
				var expected := StrategyGrid.NONE
				var cost := 1000
				for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var cell: Vector2i = target + direction
					if not ref.region.has_point(cell):
						continue
					var path := ref.get_id_path(start, cell)
					if not path.is_empty() and path.size() - 1 < cost:
						cost = path.size() - 1
						expected = cell
				_check(move.preview_encounter() == (expected != StrategyGrid.NONE), "邻格可达性")
				if expected != StrategyGrid.NONE:
					_check(move.destination() == expected and move.cost() == cost and not move.route.has(target), "邻格最短路与固定顺序")
				ref.set_point_solid(target, false)


func _check(ok: bool, message: String) -> void:
	if not ok:
		errors.append(message)
		push_error(message)
