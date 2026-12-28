class_name BattleOverlay
extends Control

var drag_visible: bool = false
var drag_start: Vector2 = Vector2.ZERO
var drag_end: Vector2 = Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func set_drag_rect(start_pos: Vector2, end_pos: Vector2, visible_rect: bool) -> void:
	drag_start = start_pos
	drag_end = end_pos
	drag_visible = visible_rect
	queue_redraw()

func _draw() -> void:
	if not drag_visible:
		return
	if drag_visible:
		var rect := Rect2(drag_start, drag_end - drag_start).abs()
		draw_rect(rect, Color(0.35, 0.75, 1.0, 0.14), true)
		draw_rect(rect, Color(0.55, 0.9, 1.0, 0.9), false, 1.5)
