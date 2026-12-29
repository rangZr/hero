class_name BattleOverlay
extends Control

var drag_visible: bool = false
var drag_start: Vector2 = Vector2.ZERO
var drag_end: Vector2 = Vector2.ZERO
var enemy_center: Vector2 = Vector2.INF
var enemy_radius: float = 0.0
var enemy_health: float = 0.0
var enemy_morale: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func set_drag_rect(start_pos: Vector2, end_pos: Vector2, visible_rect: bool) -> void:
	drag_start = start_pos
	drag_end = end_pos
	drag_visible = visible_rect
	queue_redraw()

func set_enemy_marker(center: Vector2, radius: float = 0.0, health: float = 0.0, morale: float = 0.0) -> void:
	if center == enemy_center and radius == enemy_radius and health == enemy_health and morale == enemy_morale:
		return
	enemy_center = center
	enemy_radius = radius
	enemy_health = health
	enemy_morale = morale
	queue_redraw()

func _draw() -> void:
	if enemy_center != Vector2.INF:
		_draw_enemy_marker()
	if drag_visible:
		var rect := Rect2(drag_start, drag_end - drag_start).abs()
		draw_rect(rect, Color(0.35, 0.75, 1.0, 0.14), true)
		draw_rect(rect, Color(0.55, 0.9, 1.0, 0.9), false, 1.5)

func _draw_enemy_marker() -> void:
	# One screen-space marker keeps the inspected soldier legible at any zoom.
	var ink := Color("#171d19")
	draw_arc(enemy_center, enemy_radius, 0.0, TAU, 28, ink, 3.0, true)
	draw_arc(enemy_center, enemy_radius, 0.0, TAU, 28, Color("#ffccbc"), 1.5, true)
	var tip := enemy_center - Vector2(0, enemy_radius + 2.0)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-5, -6), tip + Vector2(5, -6)]), Color("#ff9985"))
	var top_left := (tip - Vector2(18, 16)).round()
	draw_rect(Rect2(top_left, Vector2(36, 10)), ink)
	draw_rect(Rect2(top_left + Vector2(1, 1), Vector2(34 * enemy_health, 4)), Color("#85cd8a"))
	draw_rect(Rect2(top_left + Vector2(1, 6), Vector2(34 * enemy_morale, 3)), Color("#e9c568"))
