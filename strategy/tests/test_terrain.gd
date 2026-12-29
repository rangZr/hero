extends SceneTree

const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const TARGET := Vector2i(4, 5)
var errors: Array[String] = []


func _initialize() -> void:
	var map := (load("res://strategy/scenes/strategy_map.tscn") as PackedScene).instantiate() as StrategyMap
	var obstacles := map.blocked_cells.duplicate()
	var army := StrategyArmyData.starting_at(START)
	var march := Move.new(map.map_size, army, 0.25, obstacles)
	map.free()
	_check(march.grid.blocked.size() == 18, "测试地图岩壁配置")
	_check(not march.preview(Vector2i(4, 7)) and not march.confirm(), "不能以岩壁为终点")
	_check(not march.preview(Vector2i(20, 5)) and march.route.is_empty(), "封闭空地无路可达")
	_check(army.ap == 24 and army.cell == START, "非法目标不扣点")
	_check(march.preview(TARGET) and march.cost() == 11, "直线 5 格，绕过岩壁应花 11 点")
	_check(not march.grid.reachable(START, 10).has(TARGET), "可达范围须算上绕行")
	_check(march.grid.reachable(START, 11).has(TARGET), "预算恰好足够时应可达")
	_check(not march.grid.reachable(START, 100).has(Vector2i(20, 5)), "再多行动力也不能穿越封闭区")
	var planned := march.route.duplicate()
	army.ap = 6
	_check(march.today_end() == planned[5] and march.confirm(), "绕行的今日终点")
	for index in planned.size():
		if index == 6:
			_check(march.state == Move.State.PAUSED and army.ap == 0 and march.cost() == 5, "耗尽后保留绕路")
			var turn := StrategyTurnSystem.new()
			turn.end_day(march)
			_check(march.confirm(), "日终后再次确认")
		var previous := army.cell
		march.advance(0.125)
		_check(army.cell == previous, "半步尚未提交")
		march.advance(0.125)
		_check(army.cell == planned[index] and march.grid.walkable(army.cell), "实际轨迹必须避开岩壁")
		_check(previous.distance_squared_to(army.cell) == 1, "不允许斜穿拐角")
		_check(march.grid.shortest_path(army.cell, TARGET) == march.route, "任意整格重建路线应还原原路径")
	_check(army.ap == 19 and army.cell == TARGET, "次日走 5 步应余 19")
	_check(march.preview(Vector2i(4, 6)) and march.confirm(), "可以贴近岩壁")
	march.advance(1.0)
	march.preview(Vector2i(3, 6))
	march.confirm()
	march.route[0] = Vector2i(4, 7)
	march.advance(1.0)
	_check(march.state == Move.State.IDLE and army.cell == Vector2i(4, 6) and army.ap == 18, "执行前复核非法下一步")
	_test_reference()
	if errors.is_empty():
		print("S01_TERRAIN_PASS default_cost=11 compared=960")
	quit(0 if errors.is_empty() else 1)


func _test_reference() -> void:
	# 用引擎独立的四向 A* 做对照。测试固定种子包含断路、窄通道和多解。
	var rng := RandomNumberGenerator.new()
	rng.seed = 120718
	var size := Vector2i(10, 8)
	for sample in 12:
		var ref := AStarGrid2D.new()
		ref.region = Rect2i(Vector2i.ZERO, size)
		ref.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		ref.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
		ref.update()
		var blocked: Array[Vector2i] = []
		var origin := Vector2i(sample % size.x, sample % size.y)
		for y in size.y:
			for x in size.x:
				var cell := Vector2i(x, y)
				if cell != origin and rng.randf() < 0.31:
					ref.set_point_solid(cell)
					blocked.append(cell)
		var grid := StrategyGrid.new(size, blocked)
		var budget := sample
		var area := grid.reachable(origin, budget)
		for y in size.y:
			for x in size.x:
				var target := Vector2i(x, y)
				var expected := ref.get_id_path(origin, target)
				var path := grid.shortest_path(origin, target)
				var cost := expected.size() - 1
				_check(path.size() == maxi(cost, 0), "四向最短路与 A* 不符 %s" % target)
				_check(area.has(target) == (cost >= 0 and cost <= budget), "可达范围与 A* 不符 %s" % target)
				var previous := origin
				for cell in path:
					_check(previous.distance_squared_to(cell) == 1 and grid.walkable(cell), "出现跨格或穿越")
					previous = cell
				if cost >= 0:
					_check(previous == target, "未走到指定目的地")


func _check(valid: bool, message: String) -> void:
	if not valid:
		errors.append(message)
		push_error(message)
