class_name BattlePortrait
extends Control

var unit: BattleUnit = null
var unit_count: int = 1

func setup(source_unit: BattleUnit, count: int = 1) -> void:
	unit = source_unit
	unit_count = maxi(1, count)
	custom_minimum_size = Vector2(56.0, 56.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()

func _draw() -> void:
	var color := Color("#6b8fbe")
	var is_hero := false
	if unit != null:
		color = unit.faction_color
		is_hero = unit.data != null and unit.data.is_hero
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.32
	draw_circle(center + Vector2(0.0, radius * 0.08), radius * 1.24, Color(0.02, 0.04, 0.03, 0.5))
	draw_circle(center, radius, Color("#101914"))
	draw_circle(center, radius * 0.84, color.darkened(0.28))
	draw_circle(center + Vector2(0.0, -radius * 0.08), radius * 0.62, color)
	if is_hero:
		draw_line(center + Vector2(radius * 0.52, -radius * 0.42), center + Vector2(radius * 0.52, -radius * 1.48), Color("#e6d6a8"), 2.0)
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(radius * 0.52, -radius * 1.42),
			center + Vector2(radius * 1.08, -radius * 1.18),
			center + Vector2(radius * 0.52, -radius * 0.94),
		]), color)
	else:
		draw_line(center + Vector2(-radius * 0.54, radius * 0.55), center + Vector2(radius * 0.54, radius * 0.55), color.lightened(0.28), 2.0)
	if unit != null and (unit.fallen or unit.scattered):
		draw_line(center - Vector2(radius * 0.7, radius * 0.7), center + Vector2(radius * 0.7, radius * 0.7), Color("#d6d6d6"), 2.0)
		draw_line(center + Vector2(-radius * 0.7, radius * 0.7), center + Vector2(radius * 0.7, -radius * 0.7), Color("#d6d6d6"), 2.0)
