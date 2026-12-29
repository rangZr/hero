class_name StrategyCamera
extends Camera2D

const MIN_ZOOM := 0.35
const MAX_ZOOM := 1.7
const PAN_SPEED := 760.0
const HUD_CLEARANCE := 180.0

var map_pixels: Vector2
var dragging := false
var following := false


func setup(extent: Vector2, focus: Vector2, scale_factor: float) -> void:
	map_pixels = extent
	dragging = false
	following = false
	zoom = Vector2.ONE * clampf(scale_factor, MIN_ZOOM, MAX_ZOOM)
	make_current()
	focus_on(focus)


func focus_on(point: Vector2) -> void:
	var half := get_viewport_rect().size * 0.5 / zoom.x
	# 允许边界格进入可操作区域。整张地图可见时仍为上下操作栏留出空间。
	var margin := (half * Vector2(0.48, 0.43)).min(Vector2(384, 384)).min(map_pixels * 0.5)
	if zoom.x < 1.0 and half.x * 2.0 >= map_pixels.x:
		margin.x = map_pixels.x * 0.5
	# 保留底部命令栏的空间，末行被遮挡时仍能拖进可点击区域。
	if zoom.y < 1.0 and (get_viewport_rect().size.y - HUD_CLEARANCE * 2) >= map_pixels.y * zoom.y:
		margin.y = maxf(margin.y, map_pixels.y - half.y + HUD_CLEARANCE / zoom.y)
	position = point.clamp(margin, map_pixels - margin)
	force_update_scroll()


func zoom_at(anchor: Vector2, factor: float) -> void:
	var offset := anchor - get_viewport_rect().size * 0.5
	var before := position + offset / zoom.x
	zoom = Vector2.ONE * clampf(zoom.x * factor, MIN_ZOOM, MAX_ZOOM)
	focus_on(before - offset / zoom.x)


func pan(offset: Vector2) -> void:
	following = false
	focus_on(position + offset / zoom.x)


func _process(delta: float) -> void:
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	direction.x += int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A))
	direction.y += int(Input.is_key_pressed(KEY_S)) - int(Input.is_key_pressed(KEY_W))
	if not direction.is_zero_approx():
		pan(direction.normalized() * delta * PAN_SPEED)


func _input(event: InputEvent) -> void:
	# 即使在界面上松开中键，也要结束已经开始的拖动。
	if dragging and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE and not event.pressed:
		dragging = false
	elif dragging and event is InputEventMouseMotion:
		pan(-event.relative)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		dragging = false
