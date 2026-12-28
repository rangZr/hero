class_name BattleMinimap
extends Control

var battle_scene: Node = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(200, 160)

func setup(scene: Node) -> void:
	battle_scene = scene
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if battle_scene != null and battle_scene.has_method("navigate_from_minimap"):
			battle_scene.navigate_from_minimap(event.position, size)
			accept_event()

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#263626"))
	draw_rect(Rect2(Vector2.ZERO, size), Color("#a7c489"), false, 1.0)
	if battle_scene == null or not battle_scene.has_method("get_minimap_units"):
		return
	var map_size: Vector2 = battle_scene.get_map_size()
	for record in battle_scene.get_minimap_units():
		var pos: Vector2 = record.position
		var p := Vector2((pos.x / map_size.x + 0.5) * size.x, (pos.y / map_size.y + 0.5) * size.y)
		var color: Color = record.color
		var radius := 3.5 if record.is_hero else 2.2
		draw_circle(p, radius, color)
