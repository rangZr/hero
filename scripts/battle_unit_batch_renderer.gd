class_name BattleUnitBatchRenderer
extends Node2D

## MultiMesh-backed presentation for the temporary soldier model. BattleUnit
## nodes remain authoritative simulation and input objects, while their custom
## draw lists are hidden once this renderer is active.

const REFRESH_INTERVAL: float = 1.0 / 30.0
const TEXTURE_SIZE: int = 24

var units: Array = []
var refresh_timer: float = 0.0
var force_refresh: bool = true
var player_instance: MultiMeshInstance2D
var ally_instance: MultiMeshInstance2D
var enemy_instance: MultiMeshInstance2D
var hero_instance: MultiMeshInstance2D
var routed_instance: MultiMeshInstance2D
var player_multimesh: MultiMesh
var ally_multimesh: MultiMesh
var enemy_multimesh: MultiMesh
var hero_multimesh: MultiMesh
var routed_multimesh: MultiMesh

func _ready() -> void:
	player_instance = _create_instance("PlayerBodies", BattleUnit.PLAYER_COLOR)
	ally_instance = _create_instance("AllyBodies", BattleUnit.ALLY_COLOR)
	enemy_instance = _create_instance("EnemyBodies", BattleUnit.ENEMY_COLOR)
	hero_instance = _create_instance("HeroBodies", Color.WHITE)
	hero_instance.multimesh.use_colors = true
	routed_instance = _create_instance("RoutedBodies", Color("#9aa0a6"))
	add_child(player_instance)
	add_child(ally_instance)
	add_child(enemy_instance)
	add_child(hero_instance)
	add_child(routed_instance)
	player_multimesh = player_instance.multimesh
	ally_multimesh = ally_instance.multimesh
	enemy_multimesh = enemy_instance.multimesh
	hero_multimesh = hero_instance.multimesh
	routed_multimesh = routed_instance.multimesh

func _create_instance(instance_name: String, color: Color) -> MultiMeshInstance2D:
	var instance := MultiMeshInstance2D.new()
	instance.name = instance_name
	instance.texture = _build_circle_texture(color)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.mesh = _build_quad_mesh()
	multimesh.instance_count = 0
	multimesh.visible_instance_count = 0
	instance.multimesh = multimesh
	return instance

func set_units(unit_array: Array) -> void:
	units = unit_array
	for unit in units:
		if unit != null and is_instance_valid(unit) and unit.has_signal("state_changed"):
			var callback := Callable(self, "_on_unit_state_changed")
			if not unit.is_connected("state_changed", callback):
				unit.state_changed.connect(callback)
	_refresh_bucket_counts()
	force_refresh = true
	_update_multimesh()
	queue_redraw()

func clear_units() -> void:
	units.clear()
	_set_bucket_count(player_multimesh, 0)
	_set_bucket_count(ally_multimesh, 0)
	_set_bucket_count(enemy_multimesh, 0)
	_set_bucket_count(hero_multimesh, 0)
	_set_bucket_count(routed_multimesh, 0)
	force_refresh = true
	queue_redraw()

func _refresh_bucket_counts() -> void:
	var players := 0
	var allies := 0
	var enemies := 0
	var heroes := 0
	var routed := 0
	for unit: BattleUnit in units:
		if not is_instance_valid(unit) or unit.data == null or unit.fallen or unit.scattered:
			continue
		if unit.routed:
			routed += 1
		elif unit.data.is_hero:
			heroes += 1
		elif unit.control_mode == "ally_ai":
			allies += 1
		elif unit.controllable:
			players += 1
		else:
			enemies += 1
	_set_bucket_count(player_multimesh, players)
	_set_bucket_count(ally_multimesh, allies)
	_set_bucket_count(enemy_multimesh, enemies)
	_set_bucket_count(hero_multimesh, heroes)
	_set_bucket_count(routed_multimesh, routed)

func _on_unit_state_changed(_unit: BattleUnit) -> void:
	# State transitions are rare compared with movement, so resizing the
	# buckets immediately is cheaper than leaving a dead model visible for one
	# refresh interval.
	_refresh_bucket_counts()
	force_refresh = false
	_update_multimesh()
	queue_redraw()

func _set_bucket_count(multimesh: MultiMesh, count: int) -> void:
	if multimesh == null:
		return
	if multimesh.instance_count != count:
		multimesh.instance_count = count
	multimesh.visible_instance_count = count

func _process(delta: float) -> void:
	refresh_timer += delta
	if force_refresh or refresh_timer >= REFRESH_INTERVAL:
		refresh_timer = 0.0
		force_refresh = false
		_refresh_bucket_counts()
		_update_multimesh()
		queue_redraw()

func _update_multimesh() -> void:
	if player_multimesh == null:
		return
	var player_index := 0
	var ally_index := 0
	var enemy_index := 0
	var hero_index := 0
	var routed_index := 0
	for unit in units:
		if unit == null or not is_instance_valid(unit) or unit.data == null:
			continue
		if unit.fallen or unit.scattered:
			continue
		var scale := 1.18 if unit.data.is_hero else 1.0
		var transform := Transform2D(Vector2(scale, 0.0), Vector2(0.0, scale), unit.position)
		if unit.routed:
			if routed_index < routed_multimesh.instance_count:
				routed_multimesh.set_instance_transform_2d(routed_index, transform)
				routed_index += 1
		elif unit.data.is_hero:
			if hero_index < hero_multimesh.instance_count:
				hero_multimesh.set_instance_transform_2d(hero_index, transform)
				hero_multimesh.set_instance_color(hero_index, BattleUnit.ALLY_COLOR if unit.control_mode == "ally_ai" else Color("#f3cf68"))
				hero_index += 1
		elif unit.control_mode == "ally_ai":
			if ally_index < ally_multimesh.instance_count:
				ally_multimesh.set_instance_transform_2d(ally_index, transform)
				ally_index += 1
		elif not unit.controllable:
			if enemy_index < enemy_multimesh.instance_count:
				enemy_multimesh.set_instance_transform_2d(enemy_index, transform)
				enemy_index += 1
		else:
			if player_index < player_multimesh.instance_count:
				player_multimesh.set_instance_transform_2d(player_index, transform)
				player_index += 1

func _draw() -> void:
	# Bodies are batched. Draw only the flags and state-dependent markers here.
	for unit in units:
		if unit == null or not is_instance_valid(unit) or unit.data == null:
			continue
		if unit.fallen or unit.scattered:
			continue
		var position: Vector2 = unit.position
		if unit.data.is_hero:
			if unit.control_mode == "ally_ai" and not unit.routed:
				draw_arc(position, 0.48, 0.0, TAU, 20, Color("#f3cf68"), 0.09)
			draw_line(position + Vector2(0.22, -0.28), position + Vector2(0.22, -1.22), Color("#e6d6a8"), 0.08)
			draw_colored_polygon(PackedVector2Array([
				position + Vector2(0.22, -1.2),
				position + Vector2(0.72, -1.02),
				position + Vector2(0.22, -0.84),
			]), unit.faction_color)
		if unit.selected:
			var selection_ring_radius := minf(0.56, maxf(0.40, unit.collision_radius + 0.04))
			draw_arc(position + Vector2(0.0, 0.1), selection_ring_radius, 0.0, TAU, 20, Color(0.95, 0.88, 0.28, 0.86), 0.11)
		if unit.hovered and not unit.selected:
			var hover_ring_radius := minf(0.54, maxf(0.38, unit.collision_radius + 0.02))
			draw_arc(position + Vector2(0.0, 0.1), hover_ring_radius, 0.0, TAU, 20, Color(1.0, 1.0, 1.0, 0.75), 0.07)
		if unit.command_target != Vector2.INF:
			draw_line(position, unit.command_target, Color(0.3, 1.0, 0.48, 0.55), 0.045)
		if unit.attack_target != null and unit.is_commandable() and unit.attack_target.is_alive():
			draw_dashed_line(position, unit.attack_target.position, Color(1.0, 0.45, 0.25, 0.65), 0.045, 0.12)
		if unit.selected and not unit.data.is_hero:
			draw_line(position, position + unit.facing * 0.42, Color(0.95, 0.95, 0.78, 0.72), 0.045)
		if unit.selected and unit.is_combat_capable() and unit.health < unit.max_health:
			var health_ratio := clampf(unit.health / unit.max_health, 0.0, 1.0)
			draw_rect(Rect2(position + Vector2(-0.42, -0.64), Vector2(0.84, 0.07)), Color(0.08, 0.08, 0.08, 0.85))
			draw_rect(Rect2(position + Vector2(-0.42, -0.64), Vector2(0.84 * health_ratio, 0.07)), Color("#58c66a" if health_ratio > 0.45 else "#e6a64d" if health_ratio > 0.2 else "#dc5a55"))
		if unit.selected and unit.is_combat_capable() and unit.morale < 100.0:
			var morale_ratio := clampf(unit.morale / 100.0, 0.0, 1.0)
			draw_rect(Rect2(position + Vector2(-0.42, -0.74), Vector2(0.84, 0.045)), Color(0.08, 0.08, 0.08, 0.72))
			draw_rect(Rect2(position + Vector2(-0.42, -0.74), Vector2(0.84 * morale_ratio, 0.045)), Color("#e8d35f" if morale_ratio > 0.35 else "#d97949"))

func _build_quad_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.72, 0.72)
	return quad

func _build_circle_texture(color: Color) -> Texture2D:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	var center := float(TEXTURE_SIZE - 1) * 0.5
	var radius := center - 1.0
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var distance := Vector2(float(x) - center, float(y) - center).length()
			var alpha := 1.0 if distance <= radius - 1.0 else clampf(radius - distance + 1.0, 0.0, 1.0)
			image.set_pixel(x, y, Color(color.r, color.g, color.b, alpha))
	return ImageTexture.create_from_image(image)
