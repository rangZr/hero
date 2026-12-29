class_name BattleCombatSystem
extends Node

signal battle_finished(result: BattleResult)

const LOGIC_HZ: float = 30.0
const LOGIC_STEP: float = 1.0 / LOGIC_HZ
const SURROUND_RADIUS: float = 4.5
const SAFE_ENEMY_RADIUS: float = 6.0
const ROUTE_DURATION: float = 15.0
const REGROUP_SAFE_DELAY: float = 3.0
const REGROUP_COMPLETE_MORALE: float = 60.0
const ROUTE_SPEED: float = 2.8
const SPATIAL_CELL_SIZE: float = 6.0
const AUTO_ACQUIRE_RADIUS: float = 12.0
const TARGET_REFRESH_INTERVAL: float = 0.1
const MORALE_UPDATE_INTERVAL: float = 1.0 / 15.0

var units: Array = []
var battle_id: String = ""
var map_rect: Rect2 = Rect2(-32.0, -32.0, 64.0, 64.0)
var running: bool = false
var elapsed: float = 0.0
var accumulator: float = 0.0
var events: Array[Dictionary] = []
var last_result: BattleResult = null
var pressure_timers: Dictionary = {}
var surrounded_state: Dictionary = {}
var spatial_grid: Dictionary = {}
var _result_emitted: bool = false
var spell_system: BattleSpellSystem = null
var target_refresh_timer: float = TARGET_REFRESH_INTERVAL
var morale_update_timer: float = MORALE_UPDATE_INTERVAL

func setup(unit_array: Array, id: String = "", battle_bounds: Rect2 = Rect2(-32.0, -32.0, 64.0, 64.0)) -> void:
	units = unit_array
	battle_id = id
	map_rect = battle_bounds
	running = false
	elapsed = 0.0
	accumulator = 0.0
	target_refresh_timer = TARGET_REFRESH_INTERVAL
	morale_update_timer = MORALE_UPDATE_INTERVAL
	events.clear()
	last_result = null
	pressure_timers.clear()
	surrounded_state.clear()
	spatial_grid.clear()
	_result_emitted = false
	target_refresh_timer = TARGET_REFRESH_INTERVAL
	morale_update_timer = MORALE_UPDATE_INTERVAL
	for unit in units:
		unit.attack_cooldown = 0.0
		unit.safe_time = 0.0
		unit.route_time = 0.0
		unit.regroup_time = 0.0
		unit.speed_modifier = 1.0
		unit.haste_time = 0.0

func attach_spell_system(system: BattleSpellSystem) -> void:
	spell_system = system

func start() -> void:
	running = true
	accumulator = 0.0
	_result_emitted = false
	for unit in units:
		if unit.is_combat_capable():
			unit.attack_cooldown = 0.0
			unit.auto_engage = unit.controllable

func stop() -> void:
	running = false

func tick(delta: float) -> void:
	if not running or delta <= 0.0:
		return
	accumulator += minf(delta, 0.25)
	while accumulator >= LOGIC_STEP and running:
		accumulator -= LOGIC_STEP
		step(LOGIC_STEP)

func step(delta: float) -> void:
	if not running:
		return
	elapsed += delta
	_rebuild_spatial_index()
	target_refresh_timer += delta
	var refresh_targets := target_refresh_timer >= TARGET_REFRESH_INTERVAL
	if refresh_targets:
		target_refresh_timer = fmod(target_refresh_timer, TARGET_REFRESH_INTERVAL)
	for unit in units:
		unit.ensure_collision_radius()
		if unit.haste_time > 0.0:
			unit.haste_time = maxf(0.0, unit.haste_time - delta)
			if unit.haste_time <= 0.0:
				unit.speed_modifier = 1.0
		if unit.is_combat_capable():
			unit.attack_cooldown = maxf(0.0, unit.attack_cooldown - delta)
	var attack_actions := _collect_attacks(refresh_targets)
	_apply_attacks(attack_actions)
	morale_update_timer += delta
	if morale_update_timer >= MORALE_UPDATE_INTERVAL:
		var morale_delta := morale_update_timer
		morale_update_timer = fmod(morale_update_timer, MORALE_UPDATE_INTERVAL)
		_update_morale_and_routes(morale_delta)
	_check_victory()

func _collect_attacks(allow_target_search: bool = true) -> Array:
	var actions: Array = []
	for attacker in units:
		if not attacker.is_combat_capable() or attacker.routed or attacker.regrouping:
			continue
		# Explicit targets are checked every logic step. Automatic acquisition is
		# sampled at 10 Hz, which removes repeated spatial queries for units that
		# are still marching toward the same formation.
		if not allow_target_search and attacker.attack_target == null and not attacker.is_ranged:
			continue
		var target = _find_target(attacker, allow_target_search or attacker.is_ranged)
		if target == null or attacker.attack_cooldown > 0.0:
			continue
		actions.append({"attacker": attacker, "target": target, "damage": attacker.attack_damage})
		attacker.attack_cooldown = attacker.attack_interval
	return actions

func _find_target(attacker, allow_target_search: bool = true) -> BattleUnit:
	var best: BattleUnit = null
	var best_distance := INF
	if attacker.attack_target != null:
		var explicit_target: BattleUnit = attacker.attack_target
		if explicit_target.is_combat_capable() and not explicit_target.regrouping and explicit_target.data.faction_id != attacker.data.faction_id:
			if explicit_target.routed:
				if attacker.auto_engage:
					_pursue_target(attacker, explicit_target)
				return null
			var explicit_distance: float = attacker.position.distance_to(explicit_target.position)
			var explicit_range: float = attacker.attack_range
			if not attacker.is_ranged:
				explicit_range += attacker.collision_radius + explicit_target.collision_radius
			if explicit_distance <= explicit_range:
				if attacker.is_ranged:
					_hold_ranged_position(attacker, explicit_target)
				return explicit_target
			if attacker.auto_engage and attacker.movement_waypoints.is_empty():
				_pursue_target(attacker, explicit_target)
			return null
		attacker.attack_target = null
		if not allow_target_search:
			return null
		if attacker.auto_engage:
			var next_target := _find_nearby_enemy(attacker, AUTO_ACQUIRE_RADIUS)
			if next_target != null:
				_pursue_target(attacker, next_target)
				return _target_if_in_range(attacker, next_target)
	if not allow_target_search:
		return null
	var candidates := _query_enemies(attacker, attacker.attack_range + 1.5)
	for candidate in candidates:
		if not candidate.is_combat_capable() or candidate.routed or candidate.regrouping:
			continue
		var distance: float = attacker.position.distance_to(candidate.position)
		var required_range: float = attacker.attack_range
		if not attacker.is_ranged:
			required_range += attacker.collision_radius + candidate.collision_radius
		if distance <= required_range and distance < best_distance:
			best = candidate
			best_distance = distance
	if best != null and attacker.is_ranged:
		_hold_ranged_position(attacker, best)
	if best == null and attacker.auto_engage:
		var nearby_target := _find_nearby_enemy(attacker, AUTO_ACQUIRE_RADIUS)
		if nearby_target != null:
			_pursue_target(attacker, nearby_target)
			return _target_if_in_range(attacker, nearby_target)
	return best

func _find_nearby_enemy(attacker: BattleUnit, radius: float) -> BattleUnit:
	var best: BattleUnit = null
	var best_distance := INF
	for candidate in _query_enemies(attacker, radius):
		if not candidate.is_combat_capable() or candidate.routed or candidate.regrouping:
			continue
		var distance: float = attacker.position.distance_to(candidate.position)
		if distance <= radius and distance < best_distance:
			best = candidate
			best_distance = distance
	return best

func _target_if_in_range(attacker: BattleUnit, target: BattleUnit) -> BattleUnit:
	var distance: float = attacker.position.distance_to(target.position)
	var required_range: float = attacker.attack_range
	if not attacker.is_ranged:
		required_range += attacker.collision_radius + target.collision_radius
	if distance <= required_range:
		if attacker.is_ranged:
			_hold_ranged_position(attacker, target)
		return target
	return null

func _hold_ranged_position(attacker: BattleUnit, target: BattleUnit) -> void:
	if attacker == null or target == null or not attacker.is_ranged:
		return
	attacker.clear_move_waypoints()
	attacker.set_facing(target.position - attacker.position)

func _pursue_target(attacker: BattleUnit, target: BattleUnit) -> void:
	if attacker == null or target == null or not attacker.is_combat_capable() or attacker.routed or attacker.regrouping:
		return
	var direction := (attacker.position - target.position).normalized()
	if direction.length_squared() <= 0.001:
		direction = Vector2(0.0, 1.0)
	var stopping_distance := attacker.attack_range
	if not attacker.is_ranged:
		stopping_distance += attacker.collision_radius + target.collision_radius
	var approach_position := target.position + direction * maxf(0.5, stopping_distance * 0.9)
	attacker.movement_waypoints.clear()
	attacker.command_target = approach_position
	# Automatic pursuit writes a movement target directly so enemy-controlled
	# units can advance without exposing them to player input commands.
	attacker.attack_target = target
	attacker.auto_engage = true
	attacker.set_facing(target.position - attacker.position)

func _apply_attacks(actions: Array) -> void:
	var damage_by_target: Dictionary = {}
	var morale_by_target: Dictionary = {}
	var action_by_target: Dictionary = {}
	for action in actions:
		var attacker: BattleUnit = action.attacker
		var target: BattleUnit = action.target
		if not attacker.is_combat_capable() or not target.is_combat_capable():
			continue
		var multiplier: float = _damage_multiplier(attacker, target)
		var damage: float = float(action.damage) * multiplier
		var front_attack := _is_front_attack(attacker, target)
		var morale_loss: float = damage / maxf(target.max_health, 1.0) * 22.0
		if not front_attack:
			morale_loss += 3.0
		damage_by_target[target] = float(damage_by_target.get(target, 0.0)) + damage
		morale_by_target[target] = float(morale_by_target.get(target, 0.0)) + morale_loss
		var target_actions: Array = action_by_target.get(target, [])
		target_actions.append({"action": action, "damage": damage, "multiplier": multiplier})
		action_by_target[target] = target_actions
	for target in damage_by_target.keys():
		if not target.is_combat_capable():
			continue
		var total_damage: float = float(damage_by_target[target])
		var dealt: float = target.apply_damage(total_damage, elapsed)
		var dealt_ratio: float = dealt / total_damage if total_damage > 0.0 else 0.0
		_apply_morale_loss(target, float(morale_by_target[target]) * dealt_ratio)
		for action_info in action_by_target[target]:
			var action: Dictionary = action_info.action
			events.append({
				"type": "attack",
				"attacker_id": action.attacker.data.unit_id,
				"target_id": target.data.unit_id,
				"damage": float(action_info.damage) * dealt_ratio,
				"multiplier": action_info.multiplier,
				"time": elapsed,
			})
		if target.fallen:
			events.append({"type": "fallen", "unit_id": target.data.unit_id, "time": elapsed})

func _damage_multiplier(attacker: BattleUnit, target: BattleUnit) -> float:
	if target.data.unit_type_id == "militia" and attacker.is_ranged and _is_front_attack(attacker, target):
		return 0.55
	return 1.0

func _is_front_attack(attacker: BattleUnit, target: BattleUnit) -> bool:
	var direction := (attacker.position - target.position).normalized()
	var forward := target.facing.normalized() if target.facing.length_squared() > 0.001 else Vector2(0.0, -1.0)
	return forward.dot(direction) >= 0.45

func _update_morale_and_routes(delta: float) -> void:
	for unit in units:
		if not unit.is_combat_capable():
			continue
		var pressure := _pressure_for(unit)
		var safe := _is_safe_for_regroup(unit, pressure)
		if safe:
			unit.safe_time += delta
		else:
			unit.safe_time = 0.0
			if unit.regrouping:
				unit.regrouping = false
				unit.routed = true
				unit.morale_state = "routed"
				unit.regroup_time = 0.0
		if pressure.flank:
			var flank_timer: float = float(pressure_timers.get(unit.data.unit_id + ":flank", 0.0)) + delta
			while flank_timer >= 1.0:
				_apply_morale_loss(unit, 4.0)
				flank_timer -= 1.0
			pressure_timers[unit.data.unit_id + ":flank"] = flank_timer
		else:
			pressure_timers[unit.data.unit_id + ":flank"] = 0.0
		if pressure.surround_level > 0:
			var unit_id: String = str(unit.data.unit_id)
			var was_surrounded: bool = bool(surrounded_state.get(unit_id, false))
			if not was_surrounded:
				_apply_morale_loss(unit, 20.0)
				surrounded_state[unit_id] = true
				events.append({"type": "surrounded", "unit_id": unit_id, "level": pressure.surround_level, "time": elapsed})
			var surround_timer: float = float(pressure_timers.get(unit_id + ":surround", 0.0)) + delta
			while surround_timer >= 1.0:
				_apply_morale_loss(unit, 15.0 if pressure.surround_level >= 2 else 10.0)
				surround_timer -= 1.0
			pressure_timers[unit_id + ":surround"] = surround_timer
		else:
			surrounded_state[unit.data.unit_id] = false
			pressure_timers[unit.data.unit_id + ":surround"] = 0.0
		if safe and unit.safe_time >= REGROUP_SAFE_DELAY:
			if unit.routed:
				unit.add_morale(4.0 * delta)
				if unit.morale >= 30.0:
					unit.start_regroup()
			elif not unit.regrouping:
				unit.add_morale(4.0 * delta)
		if unit.regrouping:
			unit.regroup_time += delta
			unit.add_morale(8.0 * delta)
			if unit.regroup_time >= REGROUP_SAFE_DELAY and unit.morale >= REGROUP_COMPLETE_MORALE:
				unit.finish_regroup()
		if unit.routed and not unit.regrouping:
			_update_routed_unit(unit, delta)

func _update_routed_unit(unit: BattleUnit, delta: float) -> void:
	unit.route_time += delta
	if unit.route_time >= ROUTE_DURATION:
		unit.mark_scattered()
		events.append({"type": "scattered", "unit_id": unit.data.unit_id, "time": elapsed})
		return
	var nearest_enemy = _nearest_enemy(unit, true)
	var retreat_direction := Vector2(0.0, 1.0 if unit.data.faction_id == "player" else -1.0)
	if nearest_enemy != null:
		var away: Vector2 = unit.position - nearest_enemy.position
		if away.length_squared() > 0.001:
			retreat_direction = away.normalized()
	unit.position += retreat_direction * ROUTE_SPEED * delta
	unit.z_index = int(1000 - unit.position.y * 10.0)
	if not map_rect.grow(0.5).has_point(unit.position):
		unit.mark_scattered()
		events.append({"type": "evacuated", "unit_id": unit.data.unit_id, "time": elapsed})

func _apply_morale_loss(unit: BattleUnit, amount: float) -> void:
	if unit == null or amount <= 0.0:
		return
	var multiplier := spell_system.morale_loss_multiplier(unit) if spell_system != null else 1.0
	unit.add_morale(-amount * multiplier)

func _pressure_for(unit: BattleUnit) -> Dictionary:
	var sectors: Array[bool] = []
	for i in range(8):
		sectors.append(false)
	var front := false
	var back := false
	for enemy in _query_enemies(unit, SURROUND_RADIUS):
		if not enemy.is_combat_capable() or enemy.routed or enemy.regrouping:
			continue
		var direction: Vector2 = enemy.position - unit.position
		if direction.length() > SURROUND_RADIUS:
			continue
		var angle: float = direction.angle()
		var sector := int(floor((angle + PI / 8.0) / (PI / 4.0))) % 8
		if sector < 0:
			sector += 8
		sectors[sector] = true
		var forward := unit.facing.normalized() if unit.facing.length_squared() > 0.001 else Vector2(0.0, -1.0)
		var dot := forward.dot(direction.normalized())
		if dot >= 0.45:
			front = true
		elif dot <= -0.45:
			back = true
	var occupied := 0
	for occupied_flag in sectors:
		if occupied_flag:
			occupied += 1
	var longest_empty := _longest_empty_sectors(sectors)
	var level := 0
	if occupied >= 7:
		level = 2
	elif occupied >= 5 and longest_empty <= 2:
		level = 1
	return {"flank": front and back, "surround_level": level, "occupied": occupied}

func _longest_empty_sectors(sectors: Array[bool]) -> int:
	var longest := 0
	var current := 0
	for i in range(sectors.size() * 2):
		if not sectors[i % sectors.size()]:
			current += 1
			longest = maxi(longest, current)
		else:
			current = 0
		if i >= sectors.size() and longest >= sectors.size():
			break
	return mini(longest, sectors.size())

func _is_safe_for_regroup(unit: BattleUnit, pressure: Dictionary) -> bool:
	if pressure.surround_level > 0:
		return false
	if elapsed - unit.last_damage_time < REGROUP_SAFE_DELAY:
		return false
	for enemy in _query_enemies(unit, SAFE_ENEMY_RADIUS):
		if not enemy.is_combat_capable() or enemy.routed or enemy.regrouping:
			continue
		if unit.position.distance_to(enemy.position) <= SAFE_ENEMY_RADIUS:
			return false
	return true

func _nearest_enemy(unit: BattleUnit, combat_capable_only: bool = false) -> BattleUnit:
	var best: BattleUnit = null
	var best_distance := INF
	for candidate in units:
		if candidate.data.faction_id == unit.data.faction_id:
			continue
		if combat_capable_only and (not candidate.is_combat_capable() or candidate.routed or candidate.regrouping):
			continue
		var distance := unit.position.distance_to(candidate.position)
		if distance < best_distance:
			best = candidate
			best_distance = distance
	return best

func _rebuild_spatial_index() -> void:
	spatial_grid.clear()
	# Combat, pressure and safety queries never need friendly bodies.
	# Keep the collision grid separate: it must still include both allied armies.
	for unit: BattleUnit in units:
		if not unit.is_combat_capable():
			continue
		var faction := unit.data.faction_id
		if not spatial_grid.has(faction):
			spatial_grid[faction] = {}
		var grid: Dictionary = spatial_grid[faction]
		var cell := _spatial_cell(unit.position)
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(unit)

func _spatial_cell(world_position: Vector2) -> Vector2i:
	return Vector2i(floori(world_position.x / SPATIAL_CELL_SIZE), floori(world_position.y / SPATIAL_CELL_SIZE))

func _query_enemies(source: BattleUnit, radius: float) -> Array:
	var result: Array = []
	if radius <= 0.0:
		return result
	var center := source.position
	var minimum_cell := _spatial_cell(center - Vector2.ONE * radius)
	var maximum_cell := _spatial_cell(center + Vector2.ONE * radius)
	var radius_squared := radius * radius
	for faction in spatial_grid:
		if faction == source.data.faction_id:
			continue
		var grid: Dictionary = spatial_grid[faction]
		for x in range(minimum_cell.x, maximum_cell.x + 1):
			for y in range(minimum_cell.y, maximum_cell.y + 1):
				var cell := Vector2i(x, y)
				if not grid.has(cell):
					continue
				for unit: BattleUnit in grid[cell]:
					if unit.position.distance_squared_to(center) <= radius_squared:
						result.append(unit)
	return result

func _side_has_remaining(faction_id: String) -> bool:
	for unit in units:
		if unit.data.faction_id != faction_id or not unit.is_combat_capable():
			continue
		if not unit.scattered and (not unit.routed or unit.regrouping or unit.route_time < ROUTE_DURATION):
			return true
	return false

func _check_victory() -> void:
	var factions: Dictionary = {}
	for unit in units:
		factions[unit.data.faction_id] = true
	if factions.size() < 2:
		return
	var remaining: Dictionary = {}
	for faction in factions.keys():
		remaining[faction] = _side_has_remaining(str(faction))
	var active_sides := 0
	var last_faction := ""
	for faction in remaining.keys():
		if remaining[faction]:
			active_sides += 1
			last_faction = str(faction)
	if active_sides >= 2:
		return
	var outcome := "draw"
	if active_sides == 1:
		outcome = "player_victory" if last_faction == "player" else "enemy_victory"
	_emit_result(outcome)

func _emit_result(outcome: String) -> void:
	if _result_emitted:
		return
	_result_emitted = true
	running = false
	var result := BattleResult.new(battle_id)
	last_result = result
	result.outcome = outcome
	result.original_personnel_ids = []
	for unit in units:
		var unit_id: String = unit.data.unit_id
		result.original_personnel_ids.append(unit_id)
		if unit.fallen:
			result.fallen_ids.append(unit_id)
		elif unit.scattered:
			result.evacuated_ids.append(unit_id)
		elif unit.routed:
			result.routed_ids.append(unit_id)
		else:
			result.surviving_ids.append(unit_id)
		if unit.data.is_hero:
			result.hero_states[unit_id] = {
				"faction_id": unit.data.faction_id,
				"health": unit.health,
				"max_health": unit.max_health,
				"morale": unit.morale,
				"state": "fallen" if unit.fallen else "scattered" if unit.scattered else "routed" if unit.routed else "active",
			}
	result.events = events.duplicate(true)
	if spell_system != null:
		result.events.append_array(spell_system.events.duplicate(true))
	result.statistics = {
		"duration_seconds": elapsed,
		"logic_hz": LOGIC_HZ,
		"event_count": events.size(),
		"survivor_count": result.surviving_ids.size(),
		"fallen_count": result.fallen_ids.size(),
		"routed_count": result.routed_ids.size(),
		"evacuated_count": result.evacuated_ids.size(),
		"spell_event_count": spell_system.events.size() if spell_system != null else 0,
	}
	# Materialize a single final state for every personnel before handing the
	# result to the next module. The ledger can then validate the hand-off
	# without needing access to live unit nodes.
	result.build_final_states()
	battle_finished.emit(result)

