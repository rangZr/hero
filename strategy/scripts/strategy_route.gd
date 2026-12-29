class_name StrategyRoute
extends Node2D

const CELL := Vector2(96, 60)
const INK := Color("#152c26dc")
const GOLD := Color("#ffda66")
const LATER := Color("#fff8d7")

var movement: StrategyMovementSystem
var hover := StrategyMovementSystem.NO_CELL


static func center(cell: Vector2) -> Vector2:
	return (cell + Vector2(0.5, 0.5)) * CELL


static func cell_at(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


func set_hover(cell: Vector2i) -> void:
	if hover != cell:
		hover = cell
		queue_redraw()


func _draw() -> void:
	if movement == null:
		return
	_draw_range()
	if movement.bounds.has_point(hover) and hover != movement.army.cell:
		var tile := Rect2(Vector2(hover) * CELL, CELL).grow(-3)
		draw_rect(tile, Color("#fff6bd24"))
		draw_rect(tile, LATER, false, 2.5)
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


func _draw_range() -> void:
	# 行区间交集构成曼哈顿可达区域。仅描外轮廓，保持逻辑格隐藏。
	var size := movement.bounds.size
	var origin := movement.army.cell
	var radius := movement.reachable_steps()
	var previous := Vector2.ZERO
	for row in range(size.y + 1):
		var reach := radius - absi(row - origin.y)
		var span := Vector2.ZERO
		var y := row * CELL.y
		if reach >= 0 and row < size.y:
			span = Vector2(maxi(0, origin.x - reach), mini(size.x, origin.x + reach + 1)) * CELL.x
			for x in [span.x, span.y]:
				if x > 0 and x < size.x * CELL.x:
					draw_line(Vector2(x, y), Vector2(x, y + CELL.y), LATER, 2)
		if row > 0 and row < size.y and span != previous:
			if span == Vector2.ZERO or previous == Vector2.ZERO:
				var end := span + previous
				draw_line(Vector2(end.x, y), Vector2(end.y, y), LATER, 2)
			else:
				for i in 2:
					draw_line(Vector2(previous[i], y), Vector2(span[i], y), LATER, 2)
		if row < size.y:
			var shade := Color("#0f283d55")
			draw_rect(Rect2(0, y, span.x, CELL.y), shade)
			draw_rect(Rect2(span.y, y, size.x * CELL.x - span.y, CELL.y), shade)
		previous = span
