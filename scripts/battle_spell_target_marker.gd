class_name BattleSpellTargetMarker
extends Node2D

var active: bool = false
var radius: float = 6.0
var target_position: Vector2 = Vector2.ZERO
var _pulse: float = 0.0

func set_target(world_position: Vector2, visible_marker: bool = true) -> void:
	target_position = world_position
	position = world_position
	active = visible_marker
	queue_redraw()

func clear() -> void:
	active = false
	queue_redraw()

func _process(delta: float) -> void:
	if active:
		_pulse += delta
		queue_redraw()

func _draw() -> void:
	if not active:
		return
	var alpha := 0.28 + sin(_pulse * 4.0) * 0.08
	draw_circle(Vector2.ZERO, radius, Color(0.8, 0.75, 0.28, alpha))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(1.0, 0.9, 0.42, 0.92), 0.09)
	draw_arc(Vector2.ZERO, radius * 0.25, 0.0, TAU, 32, Color(1.0, 0.95, 0.65, 0.72), 0.06)
