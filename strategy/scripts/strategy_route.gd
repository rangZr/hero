class_name StrategyRoute
extends Node2D

const CELL := Vector2(96, 60)
const INK := Color("#152c26dc")
const GOLD := Color("#ffda66")
const LATER := Color("#fff8d7")

var movement: StrategyMovementSystem
var hover := StrategyMovementSystem.NO_CELL
var _grid: StrategyGrid
var _origin := StrategyMovementSystem.NO_CELL
var _steps := -1
var _shade: Array[Rect2] = []
var _outline := PackedVector2Array()


static func center(cell: Vector2) -> Vector2:
	return (cell + Vector2(0.5, 0.5)) * CELL


static func cell_at(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


func set_hover(cell: Vector2i) -> void:
	if hover != cell:
		hover = cell
		queue_redraw()


func refresh() -> void:
	# 鼠标移动只更新高亮。地形、出发格或步数变化时才重新搜索可达区。
	if _grid != movement.grid or _origin != movement.army.cell or _steps != movement.reachable_steps():
		_grid = movement.grid
		_origin = movement.army.cell
		_steps = movement.reachable_steps()
		_build_range()
	queue_redraw()


func _draw() -> void:
	if movement == null:
		return
	for rect in _shade:
		draw_rect(rect, Color("#0f283d55"))
	if not _outline.is_empty():
		draw_multiline(_outline, LATER, 2.0, true)
	if movement.bounds.has_point(hover) and hover != movement.army.cell:
		var tile := Rect2(Vector2(hover) * CELL, CELL).grow(-3)
		var blocked := not movement.grid.walkable(hover)
		draw_rect(tile, Color("#cf3b285c") if blocked else Color("#fff6bd24"))
		draw_rect(tile, Color("#ff9874") if blocked else LATER, false, 2.5)
	if movement.encounter != null:
		var target := movement.encounter.target_cell
		var enemy_rect := Rect2(Vector2(target) * CELL, CELL).grow(-3.0)
		draw_rect(enemy_rect, Color("#cd372a42"))
		draw_rect(enemy_rect, Color("#ff8a70"), false, 3.5)
		if movement.route.is_empty():
			draw_rect(Rect2(Vector2(movement.army.cell) * CELL, CELL).grow(-3.0), GOLD, false, 2.5)
	if movement.route.is_empty():
		return
	var from := center(movement.army.cell)
	var count := movement.reachable_steps()
	for i in movement.route.size():
		var to := center(movement.route[i])
		var direction := (to - from).normalized()
		if i < count:
			draw_line(from, to, INK, 10, true)
			draw_line(from, to, GOLD, 5, true)
		else:
			draw_dashed_line(from, to, INK, 9, 12)
			draw_dashed_line(from, to, LATER, 4, 12)
		var mid := from.lerp(to, 0.55)
		var arrow := PackedVector2Array([mid - direction * 6 + direction.orthogonal() * 8,
			mid + direction * 5, mid - direction * 6 - direction.orthogonal() * 8])
		draw_polyline(arrow, INK, 8, true)
		draw_polyline(arrow, GOLD if i < count else LATER, 4, true)
		from = to
	_marker(from, GOLD if count >= movement.route.size() else LATER)
	if count > 0 and count < movement.route.size():
		_marker(center(movement.today_end()), GOLD)


func _marker(point: Vector2, color: Color) -> void:
	draw_circle(point, 16, INK, true, -1, true)
	draw_circle(point, 13, color, false, 4, true)
	draw_circle(point, 5, color, true, -1, true)


func _build_range() -> void:
	_shade.clear()
	_outline.clear()
	var reached := _grid.reachable(_origin, _steps)
	var size := _grid.bounds.size
	# 岩壁可能把同一行分成多个可达区段，将相连的不可达格合并绘制。
	for y in size.y:
		var reach := _steps - absi(y - _origin.y)
		var start := 0
		for x in range(maxi(0, _origin.x - reach), mini(size.x, _origin.x + reach + 1)):
			if not reached.has(Vector2i(x, y)):
				continue
			if start < x:
				_shade.append(Rect2(start * CELL.x, y * CELL.y, (x - start) * CELL.x, CELL.y))
			start = x + 1
		if start < size.x:
			_shade.append(Rect2(start * CELL.x, y * CELL.y, (size.x - start) * CELL.x, CELL.y))
	for cell in reached:
		for direction in StrategyGrid.DIRECTIONS:
			var neighbor := cell + direction
			if reached.has(neighbor) or not _grid.bounds.has_point(neighbor):
				continue
			var midpoint := center(cell) + Vector2(direction) * CELL * 0.5
			var tangent := Vector2(direction).orthogonal() * CELL * 0.5
			_outline.append(midpoint - tangent)
			_outline.append(midpoint + tangent)
