extends SceneTree

const Movement = preload("res://strategy/systems/strategy_movement_system.gd")
const Turn = preload("res://strategy/systems/strategy_turn_system.gd")
const START := Vector2i(4, 10)
const SIZE := Vector2i(40, 24)

var failures: Array[String] = []


func _initialize() -> void:
	_test_routes()
	_test_boundaries()
	_test_two_days()
	_test_exact_budget()
	_test_stop_and_redirect()
	_test_early_end()
	_test_roster()
	if failures.is_empty():
		print("S01_MARCH_TEST_PASS")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func _test_routes() -> void:
	# 小地图全目标遍历，分别核对预览、逐格执行和剩余费用。
	var origin := Vector2i(3, 2)
	var size := Vector2i(7, 5)
	for x in range(size.x):
		for y in range(size.y):
			var target := Vector2i(x, y)
			if target == origin:
				continue
			var army := StrategyArmyData.starting_at(origin)
			var move := Movement.new(size, army)
			var length := absi(x - origin.x) + absi(y - origin.y)
			_check(move.preview(target) and move.cost() == length, "非最短路 %s" % target)
			_check(move.today_end() == target and move.destination() == target, "终点错误 %s" % target)
			var planned := move.route.duplicate()
			_check(move.confirm(), "合法目标无法确认 %s" % target)
			for i in range(planned.size()):
				var previous := army.cell
				move.advance(move.seconds_per_step)
				_check(previous.distance_squared_to(army.cell) == 1, "非四向相邻步 %s" % target)
				_check(move.bounds.has_point(army.cell) and army.cell == planned[i], "偏离预览 %s" % target)
				_check(army.ap == 23 - i and move.cost() == length - i - 1, "逐格费用不符 %s" % target)
			_check(army.cell == target and move.state == Movement.State.IDLE, "抵达后状态错误 %s" % target)


func _test_boundaries() -> void:
	var army := StrategyArmyData.starting_at(START)
	var move := Movement.new(SIZE, army)
	_check(not move.confirm(), "空路线不能确认")
	for target in [START, Vector2i(-1, 0), Vector2i(40, 0), Vector2i(0, -1), Vector2i(0, 24)]:
		_check(not move.preview(target) and move.route.is_empty(), "原地或越界目标应无效 %s" % target)
	_check(move.preview(Vector2i(39, 23)) and move.cost() == 48, "右下角合法")
	move.advance(100.0)
	move.cancel()
	_check(move.preview(Vector2i.ZERO) and move.cost() == 14, "左上角合法")
	move.cancel()
	_check(move.destination() == Movement.NO_CELL and move.today_end() == START, "取消后仍有目标")
	_check(army.cell == START and army.ap == 24, "未确认的预览不得改变位置或扣费")


func _test_two_days() -> void:
	var army := StrategyArmyData.starting_at(START)
	var target := Vector2i(34, 10)
	var move := Movement.new(SIZE, army)
	var turn := Turn.new()
	var stop := Vector2i(28, 10)
	_check(move.preview(target) and move.cost() == 30 and move.today_end() == stop, "30 格跨日预览")
	_check(move.confirm() and not move.confirm(), "行军中不能重复确认")
	move.advance(100.0)
	_check(army.cell == stop and army.ap == 0 and move.cost() == 6, "大时间步不得透支")
	_check(move.state == Movement.State.PAUSED and move.destination() == target, "耗尽后应保留目标")
	_check(not move.confirm() and move.today_end() == stop, "零点不能续走")
	_check(turn.end_day(move) and turn.day == 2, "推进至第二日")
	move.advance(100.0)
	_check(army.cell == stop and army.ap == 24 and move.today_end() == target, "跨日不可自动续走")
	_check(move.confirm(), "确认续走")
	move.advance(100.0)
	_check(army.cell == target and army.ap == 18 and move.route.is_empty(), "次日走完剩余 6 格")
	_check(not move.confirm(), "已抵达的目标不能再次执行")


func _test_exact_budget() -> void:
	var army := StrategyArmyData.starting_at(START)
	var move := Movement.new(SIZE, army)
	var turn := Turn.new()
	var target := Vector2i(39, 23)
	move.preview(target)
	var route := move.route.duplicate()
	move.confirm()
	move.advance(100.0)
	_check(army.cell == route[23] and move.cost() == 24, "应保留跨日路线的完整后半段")
	_check(move.preview(target) and not move.confirm(), "零点可预览但不能出发")
	_check(move.route == route.slice(24), "从整格重新规划不应更换等价路线")
	turn.end_day(move)
	move.confirm()
	move.advance(100.0)
	_check(army.cell == target and army.ap == 0, "次日转弯恰好用尽 24 点")
	_check(move.state == Movement.State.IDLE and move.route.is_empty(), "恰好耗尽时不应残留待续目标")


func _test_stop_and_redirect() -> void:
	var army := StrategyArmyData.starting_at(START)
	var move := Movement.new(SIZE, army, 0.25)
	move.preview(Vector2i(12, 10))
	move.confirm()
	move.advance(-1.0)
	move.advance(0.625)
	_check(move.visual_cell() == Vector2(6.5, 10) and army.ap == 22, "半格只插值不扣点")
	move.cancel()
	move.advance(1.0)
	_check(move.visual_cell() == Vector2(6, 10) and army.ap == 22 and move.route.is_empty(), "停止应回到最后整格")
	move.preview(Vector2i(6, 15))
	move.confirm()
	move.advance(0.375)
	_check(move.preview(Vector2i(4, 11)) and move.cost() == 2, "改道从最后整格算起")
	_check(move.visual_cell() == Vector2(6, 11) and army.ap == 21, "改道不扣未完成的一步")
	move.confirm()
	move.advance(0.125)
	_check(army.cell == Vector2i(6, 11) and army.ap == 21, "旧动画进度不得带入新路线")
	move.advance(1.0)
	_check(army.cell == Vector2i(4, 11) and army.ap == 19, "改道后实际扣点错误")


func _test_early_end() -> void:
	var army := StrategyArmyData.starting_at(START)
	var move := Movement.new(SIZE, army, 0.25)
	var turn := Turn.new()
	move.preview(Vector2i(4, 1))
	move.confirm()
	move.advance(0.625)
	_check(turn.end_day(move) and not turn.end_day(move), "连续日终只能生效一次")
	_check(turn.day == 2 and army.ap == 24, "剩余点数不能累加")
	_check(move.visual_cell() == Vector2(4, 8) and move.cost() == 7, "过日先停稳并保留未走路线")
	_check(move.confirm(), "提前过日后可以确认续走")
	move.advance(0.125)
	_check(army.ap == 24, "跨日不得补扣昨日半步")
	move.advance(10.0)
	_check(army.cell == Vector2i(4, 1) and army.ap == 17, "提前过日后的剩余路费不符")


func _test_roster() -> void:
	var army := StrategyArmyData.starting_at(START)
	var roster := army.roster
	_check(army.valid_roster() and roster.soldier_count() == 24, "初始名单应有一将、24 兵")
	_check(roster.hero.effective_leadership() == 150 and roster.leadership_used() == 24, "英雄不占领导力")
	var first := roster.units[0]
	for invalid_id in [" ", roster.hero.hero_id, roster.units[1].unit_id]:
		roster.units[0] = BattleUnitData.new(invalid_id, "militia", "player")
		_check(not army.valid_roster(), "空白或重复人员编号应无效")
	roster.units[0] = BattleUnitData.new("second", "militia", "player", true)
	_check(not army.valid_roster(), "不得把第二名英雄写入士兵名单")
	roster.units[0] = BattleUnitData.new("unknown", "unknown", "player")
	_check(not army.valid_roster(), "未知兵种应无效")
	roster.units[0] = BattleUnitData.new("foreign", "militia", "other")
	_check(not army.valid_roster(), "士兵的势力必须与军团一致")
	roster.units[0] = first
	for index in range(24):
		roster.units.append(BattleUnitData.new("elite_%d" % index, "elite", "player"))
	roster.units.append(BattleUnitData.new("veteran", "veteran", "player"))
	roster.units.append(BattleUnitData.new("ranged", "ranged", "player"))
	_check(army.valid_roster() and roster.leadership_used() == 150, "混编 50 兵应恰好用满 150 点")
	roster.units.append(BattleUnitData.new("extra", "militia", "player"))
	_check(not army.valid_roster(), "超出 1 点应拒绝")
	roster.hero.leadership_bonus = 1
	_check(army.valid_roster(), "容量依据英雄实际领导力，不硬编码人数")
