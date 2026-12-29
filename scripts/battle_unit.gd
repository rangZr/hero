class_name BattleUnit
extends Node2D

## Emitted whenever a presentation-relevant state changes.  The batch renderer
## listens to this signal so a fallen or scattered unit leaves the MultiMesh in
## the same logic step instead of waiting for the next visual refresh tick.
signal state_changed(unit: BattleUnit)

var data: BattleUnitData
# Armies can share a combat faction without sharing command or hero abilities.
var army_id: String = ""
var control_mode: String = ""
const PLAYER_COLOR := Color("#4d8cff")
const ALLY_COLOR := Color("#65e66e")
const ENEMY_COLOR := Color("#e05252")
var controllable: bool = false
var selected: bool = false
var hovered: bool = false
var command_target: Vector2 = Vector2.INF
var movement_waypoints: Array[Vector2] = []
var formation_target: Vector2 = Vector2.INF
var formation_group_id: int = -1
var attack_target: BattleUnit = null
var auto_engage: bool = false
var move_speed: float = 5.0
var speed_modifier: float = 1.0
var haste_time: float = 0.0
var command_radius: float = 0.0
var faction_color: Color = Color.WHITE
var facing: Vector2 = Vector2(0.0, -1.0)
var model_id: String = "temporary_soldier"
var collision_radius: float = 0.75
var base_collision_radius: float = 0.75
var max_health: float = 100.0
var health: float = 100.0
var attack_damage: float = 10.0
var attack_interval: float = 1.6
var attack_range: float = 1.8
var is_ranged: bool = false
var attack_cooldown: float = 0.0
var morale: float = 100.0
var morale_state: String = "steady"
var routed: bool = false
var regrouping: bool = false
var fallen: bool = false
var scattered: bool = false
var last_damage_time: float = -INF
var safe_time: float = 0.0
var route_time: float = 0.0
var regroup_time: float = 0.0
var _pulse: float = 0.0
var _visual_refresh_timer: float = 0.0
const MOVEMENT_VISUAL_REFRESH_INTERVAL: float = 1.0 / 30.0

func setup(unit_data: BattleUnitData, can_control: bool, start_position: Vector2, army: BattleArmyData = null) -> void:
	data = unit_data
	model_id = unit_data.model_id
	army_id = army.army_id if army != null else data.faction_id
	control_mode = army.control_mode if army != null else ""
	controllable = control_mode == "player" if army != null else can_control
	position = start_position
	base_collision_radius = maxf(unit_data.collision_radius, 0.45)
	collision_radius = base_collision_radius
	max_health = maxf(unit_data.max_health, 1.0)
	health = max_health
	attack_damage = maxf(unit_data.attack_damage, 0.0)
	attack_interval = maxf(unit_data.attack_interval, 0.1)
	attack_range = maxf(unit_data.attack_range, 0.1)
	is_ranged = unit_data.is_ranged
	attack_cooldown = 0.0
	speed_modifier = 1.0
	haste_time = 0.0
	command_radius = 0.0
	morale = 100.0
	morale_state = "steady"
	routed = false
	regrouping = false
	fallen = false
	scattered = false
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	attack_target = null
	auto_engage = false
	last_damage_time = -INF
	safe_time = 0.0
	route_time = 0.0
	regroup_time = 0.0
	_visual_refresh_timer = 0.0
	faction_color = PLAYER_COLOR if controllable else ENEMY_COLOR
	if control_mode == "ally_ai":
		faction_color = ALLY_COLOR
	z_index = int(1000 - position.y * 10.0)
	queue_redraw()

func set_model_id(new_model_id: String) -> void:
	if new_model_id.strip_edges() == "":
		return
	model_id = new_model_id
	if data != null:
		data.model_id = new_model_id
	queue_redraw()

func is_commandable() -> bool:
	return controllable and is_combat_capable() and not routed and not regrouping

func is_combat_capable() -> bool:
	return not fallen and not scattered and health > 0.0

func is_alive() -> bool:
	return not fallen and not scattered and health > 0.0

func is_selectable() -> bool:
	return controllable and is_alive()

func ensure_collision_radius() -> void:
	collision_radius = _effective_collision_radius()

func _effective_collision_radius() -> float:
	if fallen or scattered or routed:
		return 0.0
	return maxf(maxf(collision_radius, base_collision_radius), 0.45)

func selection_radius() -> float:
	if not is_alive():
		return 0.0
	# A hit test must never change the simulation, even for a routed unit.
	var visual_radius := 0.85 if data != null and data.is_hero else 0.62
	return maxf(visual_radius, _effective_collision_radius() * 1.35)

func apply_damage(amount: float, now: float = 0.0) -> float:
	if not is_combat_capable() or amount <= 0.0:
		return 0.0
	var dealt := minf(amount, health)
	health -= dealt
	last_damage_time = now
	safe_time = 0.0
	if health <= 0.0:
		health = 0.0
		fallen = true
		routed = false
		regrouping = false
		command_target = Vector2.INF
		movement_waypoints.clear()
		formation_target = Vector2.INF
		formation_group_id = -1
		attack_target = null
		collision_radius = 0.0
		selected = false
		state_changed.emit(self)
	queue_redraw()
	return dealt

func set_morale(value: float) -> void:
	var previous_routed := routed
	var previous_state := morale_state
	ensure_collision_radius()
	morale = clampf(value, 0.0, 100.0)
	if morale <= 15.0 and is_combat_capable():
		morale_state = "routed"
		routed = true
		regrouping = false
		command_target = Vector2.INF
		formation_target = Vector2.INF
		formation_group_id = -1
		attack_target = null
		collision_radius = 0.0
	elif morale <= 35.0 and is_combat_capable():
		morale_state = "wavering"
	else:
		morale_state = "steady"
	if previous_routed != routed or previous_state != morale_state:
		state_changed.emit(self)
	queue_redraw()

func add_morale(amount: float) -> void:
	set_morale(morale + amount)

func mark_scattered() -> void:
	scattered = true
	routed = false
	regrouping = false
	command_target = Vector2.INF
	formation_target = Vector2.INF
	formation_group_id = -1
	movement_waypoints.clear()
	attack_target = null
	collision_radius = 0.0
	selected = false
	state_changed.emit(self)
	queue_redraw()

func start_regroup() -> void:
	if not routed or not is_combat_capable():
		return
	routed = false
	ensure_collision_radius()
	regrouping = true
	regroup_time = 0.0
	command_target = Vector2.INF
	formation_target = Vector2.INF
	formation_group_id = -1
	movement_waypoints.clear()
	state_changed.emit(self)
	queue_redraw()

func finish_regroup() -> void:
	var previous_state := morale_state
	ensure_collision_radius()
	regrouping = false
	morale_state = "steady"
	if previous_state != morale_state:
		state_changed.emit(self)
	queue_redraw()

func clear_command() -> void:
	command_target = Vector2.INF
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	attack_target = null
	auto_engage = false

func apply_haste(multiplier: float, duration: float) -> void:
	if not is_commandable():
		return
	speed_modifier = maxf(1.0, multiplier)
	haste_time = maxf(haste_time, duration)
	queue_redraw()

func set_move_target(target: Vector2) -> void:
	if is_commandable():
		attack_target = null
		auto_engage = false
		movement_waypoints.clear()
		formation_target = Vector2.INF
		formation_group_id = -1
		command_target = target
		queue_redraw()

func set_move_waypoints(points: Array[Vector2], instant: bool = false) -> void:
	if not is_commandable():
		return
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	for point in points:
		if point is Vector2 and point != Vector2.INF:
			movement_waypoints.append(point)
	if instant:
		if not movement_waypoints.is_empty():
			position = movement_waypoints[movement_waypoints.size() - 1]
		movement_waypoints.clear()
		command_target = Vector2.INF
	else:
		command_target = movement_waypoints[0] if not movement_waypoints.is_empty() else Vector2.INF
	z_index = int(1000 - position.y * 10.0)
	queue_redraw()

## A player-issued move always supersedes a previous attack or automatic
## pursuit order.  Attack orders use set_move_waypoints() directly so their
## target remains attached while they approach the enemy.
func set_player_move_waypoints(points: Array[Vector2], instant: bool = false) -> void:
	if not is_commandable():
		return
	attack_target = null
	auto_engage = false
	set_move_waypoints(points, instant)

func clear_move_waypoints() -> void:
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	command_target = Vector2.INF
	queue_redraw()

func set_attack_target(target: BattleUnit) -> void:
	if not is_commandable() or target == null or not target.is_alive() or target.data.faction_id == data.faction_id:
		return
	formation_target = Vector2.INF
	formation_group_id = -1
	attack_target = target
	auto_engage = true
	queue_redraw()

## Internal battle-AI entry point. This deliberately does not use
## is_commandable(), because an enemy or allied AI unit is not player
## controllable. The unit still has to be alive, combat-capable and outside
## the routed/regrouping states before it can receive an order.
func set_ai_attack_order(target: BattleUnit, points: Array = []) -> void:
	if target == null or not is_combat_capable() or routed or regrouping:
		return
	if not target.is_combat_capable() or target.data == null or data == null:
		return
	if target.data.faction_id == data.faction_id:
		return
	attack_target = target
	auto_engage = true
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	for point in points:
		if point is Vector2 and point != Vector2.INF:
			movement_waypoints.append(point)
	command_target = movement_waypoints[0] if not movement_waypoints.is_empty() else Vector2.INF
	set_facing(target.position - position)
	queue_redraw()

## Clears only the runtime order fields. AI callers use this when a target has
## become invalid, while preserving the unit's health, morale and collision
## state.
func clear_ai_order() -> void:
	command_target = Vector2.INF
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	attack_target = null
	auto_engage = false
	queue_redraw()

func teleport_to(target: Vector2) -> void:
	if not is_commandable():
		return
	position = target
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	command_target = Vector2.INF
	z_index = int(1000 - position.y * 10.0)
	queue_redraw()

func restore_position(target: Vector2) -> void:
	position = target
	movement_waypoints.clear()
	formation_target = Vector2.INF
	formation_group_id = -1
	command_target = Vector2.INF
	z_index = int(1000 - position.y * 10.0)
	queue_redraw()

func set_facing(direction: Vector2) -> void:
	if direction.length_squared() > 0.001:
		facing = direction.normalized()
		queue_redraw()

func issue_move(target: Vector2, instant: bool = false) -> void:
	if instant:
		teleport_to(target)
	else:
		set_move_target(target)

func set_formation_target(target: Vector2, group_id: int) -> void:
	formation_target = target
	formation_group_id = group_id

func _process(delta: float) -> void:
	_pulse += delta
	_visual_refresh_timer += delta
	var can_auto_pursue := auto_engage and is_combat_capable()
	if (is_commandable() or can_auto_pursue) and command_target != Vector2.INF:
		var distance := position.distance_to(command_target)
		if distance <= 0.08:
			position = command_target
			if not movement_waypoints.is_empty():
				movement_waypoints.pop_front()
			command_target = movement_waypoints[0] if not movement_waypoints.is_empty() else Vector2.INF
		else:
			position = position.move_toward(command_target, move_speed * speed_modifier * delta)
		z_index = int(1000 - position.y * 10.0)
	# Node2D movement updates the transform without rebuilding the custom draw
	# list. Rebuild only at the fixed logic cadence when a line, selection ring,
	# hover ring, or other animated marker actually depends on the unit position.
	if _visual_refresh_timer >= MOVEMENT_VISUAL_REFRESH_INTERVAL:
		_visual_refresh_timer = 0.0
		if selected or hovered or command_target != Vector2.INF or attack_target != null:
			queue_redraw()

func _draw() -> void:
	if data == null or fallen or scattered:
		return
	var body_color := faction_color
	if routed:
		body_color = Color("#9aa0a6")
	elif morale_state == "wavering":
		body_color = body_color.lightened(0.15)
	var shadow_color := Color(0.02, 0.04, 0.03, 0.28)
	# The parent world compresses the depth axis, creating a 2.5D oblique presentation.
	_draw_ellipse_custom(Vector2(0.0, 0.36), Vector2(0.47, 0.18), shadow_color)
	if data.is_hero:
		if command_radius > 0.0 and is_combat_capable():
			draw_arc(Vector2.ZERO, command_radius, 0.0, TAU, 96, Color(0.95, 0.82, 0.32, 0.18), 0.045)
		draw_circle(Vector2.ZERO, 0.42, Color("#f3cf68"))
		draw_circle(Vector2.ZERO, 0.31, body_color if control_mode == "ally_ai" else body_color.darkened(0.15))
		draw_line(Vector2(0.22, -0.28), Vector2(0.22, -1.22), Color("#e6d6a8"), 0.08)
		draw_colored_polygon(PackedVector2Array([Vector2(0.22, -1.2), Vector2(0.72, -1.02), Vector2(0.22, -0.84)]), body_color)
	else:
		draw_circle(Vector2.ZERO, 0.31, body_color.darkened(0.18))
		draw_circle(Vector2(0.0, -0.06), 0.22, body_color)
		draw_line(Vector2(-0.2, 0.23), Vector2(0.2, 0.23), body_color.lightened(0.28), 0.07)
	if fallen:
		draw_line(Vector2(-0.28, -0.28), Vector2(0.28, 0.28), Color("#d6d6d6"), 0.1)
		draw_line(Vector2(-0.28, 0.28), Vector2(0.28, -0.28), Color("#d6d6d6"), 0.1)
	if selected:
		var alpha := 0.78 + sin(_pulse * 5.0) * 0.12
		# Keep the selection marker inside the unit's collision-safe spacing.
		# The previous fixed radius was wider than ordinary militia collision
		# volumes and made a correctly separated formation look stacked.
		var selection_ring_radius := minf(0.56, maxf(0.40, collision_radius + 0.04))
		draw_arc(Vector2(0.0, 0.1), selection_ring_radius, 0.0, TAU, 32, Color(0.95, 0.88, 0.28, alpha), 0.11)
	if hovered and not selected:
		var hover_ring_radius := minf(0.54, maxf(0.38, collision_radius + 0.02))
		draw_arc(Vector2(0.0, 0.1), hover_ring_radius, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.75), 0.07)
	if command_target != Vector2.INF:
		draw_line(Vector2.ZERO, command_target - position, Color(0.3, 1.0, 0.48, 0.55), 0.045)
	if attack_target != null and is_commandable() and attack_target.is_alive():
		draw_dashed_line(Vector2.ZERO, attack_target.position - position, Color(1.0, 0.45, 0.25, 0.65), 0.045, 0.12)
	if not data.is_hero:
		draw_line(Vector2.ZERO, facing * 0.42, Color(0.95, 0.95, 0.78, 0.72), 0.045)
	if is_combat_capable() and health < max_health:
		var health_ratio := clampf(health / max_health, 0.0, 1.0)
		draw_rect(Rect2(-0.42, -0.64, 0.84, 0.07), Color(0.08, 0.08, 0.08, 0.85))
		draw_rect(Rect2(-0.42, -0.64, 0.84 * health_ratio, 0.07), Color("#58c66a" if health_ratio > 0.45 else "#e6a64d" if health_ratio > 0.2 else "#dc5a55"))
	if is_combat_capable() and morale < 100.0:
		var morale_ratio := clampf(morale / 100.0, 0.0, 1.0)
		draw_rect(Rect2(-0.42, -0.74, 0.84, 0.045), Color(0.08, 0.08, 0.08, 0.72))
		draw_rect(Rect2(-0.42, -0.74, 0.84 * morale_ratio, 0.045), Color("#e8d35f" if morale_ratio > 0.35 else "#d97949"))

func _draw_ellipse_custom(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(24):
		var angle := TAU * float(i) / 24.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, color)
