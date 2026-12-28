class_name BattleCameraController
extends Camera2D

var pan_speed: float = 28.0
var min_zoom: float = 7.0
var max_zoom: float = 22.0
var drag_active: bool = false
var last_mouse_position: Vector2 = Vector2.ZERO

func setup() -> void:
	zoom = Vector2(12.0, 12.0)
	position = Vector2.ZERO
	position_smoothing_enabled = false
	make_current()

func _process(delta: float) -> void:
	var input_vector := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if input_vector.length_squared() > 0.0:
		position += input_vector * pan_speed * delta / zoom.x
	position.x = clampf(position.x, -28.0, 28.0)
	position.y = clampf(position.y, -22.0, 22.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			drag_active = event.pressed
			last_mouse_position = event.position
			get_viewport().set_input_as_handled()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_apply_zoom(1.12, event.position)
			get_viewport().set_input_as_handled()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_apply_zoom(1.0 / 1.12, event.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and drag_active:
		position -= event.relative / zoom.x
		position.x = clampf(position.x, -28.0, 28.0)
		position.y = clampf(position.y, -22.0, 22.0)
		get_viewport().set_input_as_handled()

func _apply_zoom(factor: float, _screen_position: Vector2) -> void:
	var next_zoom := clampf(zoom.x * factor, min_zoom, max_zoom)
	zoom = Vector2(next_zoom, next_zoom)
