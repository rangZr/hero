class_name StrategyTerrain
extends Node2D

## 岩壁只负责表现，坐标和通行判定取自同一个逻辑网格。
var _grid: StrategyGrid


func setup(grid: StrategyGrid) -> void:
	_grid = grid
	queue_redraw()


func _draw() -> void:
	if _grid == null:
		return
	for cell in _grid.blocked:
		var at := StrategyRoute.center(cell)
		var rect := Rect2(Vector2(cell) * StrategyRoute.CELL, StrategyRoute.CELL)
		draw_rect(rect, Color("#4d5139"))
		_rock(at + Vector2(-16, 3), 1.0)
		_rock(at + Vector2(19, 10), 0.80)
		_rock(at + Vector2(-32, 17), 0.44)


func _rock(at: Vector2, scale_factor: float) -> void:
	var peak := at + Vector2(-5, -32) * scale_factor
	var left := at + Vector2(-30, 7) * scale_factor
	var right := at + Vector2(30, 9) * scale_factor
	var base := at + Vector2(0, 17) * scale_factor
	var ridge := at + Vector2(7, -6) * scale_factor
	draw_colored_polygon([left, peak, ridge, base], Color("#a7a799"))
	draw_colored_polygon([peak, right, base, ridge], Color("#5b6261"))
	draw_colored_polygon([left, ridge, base], Color("#777e76"))
	draw_polyline([left, peak, right, base, left], Color("#383e36"), 2.0, true)
