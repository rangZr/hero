class_name BattleAISystem
extends Node

## Lightweight, fixed-frequency tactical controller for non-player armies.
## It owns target selection and approach orders only. Damage, morale, routing,
## regrouping and victory remain in BattleCombatSystem.

signal order_issued(unit: BattleUnit, target: BattleUnit)

const DECISION_INTERVAL: float = 0.25
const TARGET_SEARCH_RADIUS: float = 48.0
const RETARGET_DISTANCE_EPSILON: float = 1.25
const APPROACH_MARGIN: float = 0.35
const FORMATION_GAP: float = 0.12
const LARGE_BATTLE_PATH_THRESHOLD: int = 256
const LARGE_BATTLE_AI_BUDGET: int = 32

var units: Array = []
var control_modes: Dictionary = {}
var battle_rect: Rect2 = Rect2(-32.0, -32.0, 64.0, 64.0)
var running: bool = false
var accumulator: float = 0.0
var events: Array[Dictionary] = []
var attack_path_provider: Callable = Callable()
var _target_load_cache: Dictionary = {}
var decision_cursor: int = 0

func setup(unit_array: Array, armies: Array = [], map_bounds: Rect2 = Rect2(-32.0, -32.0, 64.0, 64.0)) -> void:
	units = unit_array
	battle_rect = map_bounds
	control_modes.clear()
	for army in armies:
		if army != null and (army.control_mode == "player" or not control_modes.has(army.faction_id)):
			control_modes[str(army.faction_id)] = str(army.control_mode)
	running = false
	accumulator = 0.0
	events.clear()
	_target_load_cache.clear()
	decision_cursor = 0
	attack_path_provider = Callable()

func set_attack_path_provider(provider: Callable) -> void:
	attack_path_provider = provider

func start() -> void:
	running = true
	# Let the first decision slice arrive on the normal fixed interval instead
	# of doing a full target assignment in the same frame as battle startup.
	accumulator = 0.0
	for unit in units:
		if _is_ai_unit(unit):
			unit.auto_engage = true

func stop() -> void:
	running = false
	for unit in units:
		if _is_ai_unit(unit):
			unit.clear_ai_order()

func tick(delta: float) -> void:
	if not running or delta <= 0.0:
		return
	accumulator += minf(delta, 0.5)
	while accumulator >= DECISION_INTERVAL and running:
		accumulator -= DECISION_INTERVAL
		_decision_step()

func _decision_step() -> void:
	# Build target pressure once per decision slice. The previous implementation
	# recomputed this by scanning every unit for every candidate, which turned a
	# 150 vs 150 battle into a quadratic-within-quadratic hot path.
	_target_load_cache.clear()
	for assigned_unit in units:
		if assigned_unit == null or not is_instance_valid(assigned_unit):
			continue
		if assigned_unit.attack_target != null and is_instance_valid(assigned_unit.attack_target) and assigned_unit.is_combat_capable():
			var target_key: int = assigned_unit.attack_target.get_instance_id()
			_target_load_cache[target_key] = int(_target_load_cache.get(target_key, 0)) + 1
	var ai_units: Array = []
	for unit in units:
		if _is_ai_unit(unit):
			ai_units.append(unit)
	if ai_units.is_empty():
		return
	var budget := ai_units.size()
	if units.size() > LARGE_BATTLE_PATH_THRESHOLD:
		budget = mini(budget, LARGE_BATTLE_AI_BUDGET)
	for offset in range(budget):
		var unit: BattleUnit = ai_units[(decision_cursor + offset) % ai_units.size()]
		_decide_unit(unit)
	decision_cursor = (decision_cursor + budget) % ai_units.size()

func _decide_unit(unit: BattleUnit) -> void:
	if unit.routed or unit.regrouping or not unit.is_combat_capable():
		unit.clear_ai_order()
		return

	var target: BattleUnit = unit.attack_target
	if not _valid_target(unit, target):
		target = _choose_target(unit)
		if target == null:
			unit.clear_ai_order()
			return
	elif target.routed:
		# Do not keep chasing a routed unit when a fresh combat formation
		# has entered the same AI search radius.
		var preferred_target := _choose_target(unit)
		if preferred_target != null and not preferred_target.routed:
			target = preferred_target

	var approach: Vector2 = _approach_position(unit, target)
	var distance: float = unit.position.distance_to(target.position)
	var required_range: float = unit.attack_range
	if not unit.is_ranged:
		required_range += unit.collision_radius + target.collision_radius

	# Keep an explicit routed target for pursuit, but stop issuing new
	# movement once a normal target is already in attack range.
	if not target.routed and distance <= required_range:
		unit.set_ai_attack_order(target, [])
		return

	var needs_order: bool = unit.attack_target != target or unit.command_target == Vector2.INF
	if not needs_order and unit.command_target.distance_to(approach) > RETARGET_DISTANCE_EPSILON:
		needs_order = true
	if needs_order:
		var path := _build_path(unit, approach, target)
		unit.set_ai_attack_order(target, path)
		events.append({
			"type": "ai_order",
			"unit_id": unit.data.unit_id,
			"target_id": target.data.unit_id,
			"control_mode": _control_mode(unit),
		})
		order_issued.emit(unit, target)

func _is_ai_unit(unit) -> bool:
	if unit == null or not is_instance_valid(unit) or unit.data == null:
		return false
	var mode := _control_mode(unit)
	return mode == "enemy_ai" or mode == "ally_ai"

func _control_mode(unit) -> String:
	if unit == null or unit.data == null:
		return ""
	# Spawned units know their army. Faction lookup only applies to standalone
	# simulations that construct units without passing their army to setup().
	if unit.control_mode != "":
		return unit.control_mode
	return str(control_modes.get(unit.data.faction_id, ""))

func _valid_target(attacker, target) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not target.is_combat_capable() or target.regrouping or target.scattered or target.fallen:
		return false
	return target.data != null and target.data.faction_id != attacker.data.faction_id

func _choose_target(attacker) -> BattleUnit:
	var nearest: BattleUnit = null
	var nearest_distance := INF
	var routed_target: BattleUnit = null
	var routed_distance := INF
	var distant_target: BattleUnit = null
	var distant_distance := INF
	for candidate in units:
		if candidate == null or not is_instance_valid(candidate):
			continue
		if not _valid_target(attacker, candidate):
			continue
		var distance: float = attacker.position.distance_to(candidate.position)
		if distance > TARGET_SEARCH_RADIUS:
			# A separate ally deployment can put the last two heroes just
			# outside local search range. Keep a fallback in the same scan.
			if not candidate.routed and distance < distant_distance:
				distant_target = candidate
				distant_distance = distance
			continue
		var target_load := _target_load(candidate)
		var score: float = distance + float(target_load) * 2.0
		if candidate.routed:
			if score < routed_distance:
				routed_target = candidate
				routed_distance = score
		elif score < nearest_distance:
			nearest = candidate
			nearest_distance = score
	# Engage a living combat formation before chasing a routed unit. A routed
	# unit is still a valid pursuit target when no normal opponent is nearby.
	if nearest != null:
		return nearest
	return routed_target if routed_target != null else distant_target

func _target_load(candidate: BattleUnit) -> int:
	if candidate == null or not is_instance_valid(candidate):
		return 0
	return int(_target_load_cache.get(candidate.get_instance_id(), 0))

func _approach_position(attacker, target) -> Vector2:
	var delta: Vector2 = attacker.position - target.position
	var direction: Vector2 = delta.normalized() if delta.length_squared() > 0.001 else Vector2.UP
	var stopping_distance: float = attacker.attack_range + APPROACH_MARGIN
	if not attacker.is_ranged:
		stopping_distance += attacker.collision_radius + target.collision_radius
	var desired: Vector2 = target.position + direction * stopping_distance
	# The deterministic lateral offset keeps several AI units from collapsing
	# into one point while they converge on the same target.
	var lateral: Vector2 = Vector2(-direction.y, direction.x)
	var slot: float = float(abs(attacker.name.hash()) % 5 - 2) * (attacker.collision_radius * 1.8 + FORMATION_GAP)
	desired += lateral * slot
	var safe_rect := battle_rect.grow(-0.8)
	desired.x = clampf(desired.x, safe_rect.position.x, safe_rect.end.x)
	desired.y = clampf(desired.y, safe_rect.position.y, safe_rect.end.y)
	return desired

func _build_path(attacker, destination: Vector2, target) -> Array[Vector2]:
	# The full perimeter graph is useful for small tactical groups, while doing
	# it independently for hundreds of AI units creates a visible decision spike.
	# Large battles use a direct approach plus the regular collision separation
	# pass. Player-issued attack orders still use the full BattleScene pathfinder.
	if units.size() > LARGE_BATTLE_PATH_THRESHOLD:
		return [destination]
	if attack_path_provider.is_valid():
		var provided = attack_path_provider.call(attacker, destination, target)
		if provided is Array and not provided.is_empty():
			var typed_path: Array[Vector2] = []
			for point in provided:
				if point is Vector2:
					typed_path.append(point)
			if not typed_path.is_empty():
				return typed_path
	return [destination]
