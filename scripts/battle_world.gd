class_name BattleWorld
extends Node2D

var map_size: Vector2 = Vector2(64.0, 64.0)
var deployment_depth: float = 24.0

func setup(size: Vector2) -> void:
	map_size = size
	queue_redraw()

func map_rect() -> Rect2:
	return Rect2(-map_size.x * 0.5, -map_size.y * 0.5, map_size.x, map_size.y)

func deployment_rect_for(faction_id: String) -> Rect2:
	var safe_width := map_size.x - 1.6
	if faction_id == "player":
		return Rect2(-safe_width * 0.5, 8.0, safe_width, 24.0)
	if faction_id == "enemy":
		return Rect2(-safe_width * 0.5, -32.0, safe_width, 24.0)
	return map_rect().grow(-0.8)

func _draw() -> void:
	var rect := map_rect()
	var grass := Color("#405f3b")
	var grass_edge := Color("#273b29")
	draw_rect(rect, grass)
	draw_rect(rect, grass_edge, false, 0.35)
	# Flat grass grid gives scale and depth without adding gameplay terrain.
	for x in range(int(rect.position.x), int(rect.end.x) + 1, 4):
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0.5, 0.68, 0.42, 0.10), 0.04)
	for y in range(int(rect.position.y), int(rect.end.y) + 1, 4):
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color(0.5, 0.68, 0.42, 0.10), 0.04)
	var zone := Color(0.24, 0.55, 0.92, 0.09)
	draw_rect(Rect2(rect.position.x, 8.0, rect.size.x, 24.0), zone)
	draw_rect(Rect2(rect.position.x, -32.0, rect.size.x, 24.0), Color(0.9, 0.25, 0.25, 0.07))
	draw_line(Vector2(rect.position.x, 0.0), Vector2(rect.end.x, 0.0), Color(0.85, 0.82, 0.48, 0.28), 0.08)
