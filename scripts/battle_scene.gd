class_name BattleScene
extends Node2D

signal return_to_menu_requested

const BattleWorldScript = preload("res://scripts/battle_world.gd")
const BattleUnitScript = preload("res://scripts/battle_unit.gd")
const BattleCameraScript = preload("res://scripts/battle_camera.gd")
const BattleUIScript = preload("res://scripts/battle_ui.gd")
const DataProviderScript = preload("res://scripts/battle_data_provider.gd")
const BattleResultScript = preload("res://scripts/battle_result.gd")
const BattleCombatSystemScript = preload("res://scripts/battle_combat_system.gd")
const BattleFormationScript = preload("res://scripts/battle_formations.gd")
const BattleDeploymentScript = preload("res://scripts/battle_deployment.gd")
const BattleSpellSystemScript = preload("res://scripts/battle_spell_system.gd")
const BattleSpellTargetMarkerScript = preload("res://scripts/battle_spell_target_marker.gd")
const BattleAISystemScript = preload("res://scripts/battle_ai_system.gd")
const BattleRequestCodecScript = preload("res://scripts/battle_request_codec.gd")
const BattleUnitBatchRendererScript = preload("res://scripts/battle_unit_batch_renderer.gd")

const DEFAULT_FORMATION_SPACING: float = 1.25
const FORMATION_COLLISION_GAP: float = 0.12
const RUNTIME_COLLISION_CELL_SIZE: float = 4.0
const FORMATION_SETTLE_SPEED: float = 12.0
const FORMATION_SETTLE_EPSILON: float = 0.035

var provider: BattleDataProvider
var current_request: BattleRequest
var request_override: BattleRequest = null
var current_result: BattleResult
var battle_world: BattleWorld
var unit_container: Node2D
var unit_batch_renderer: BattleUnitBatchRenderer
var camera_controller: BattleCameraController
var ui: BattleUI
var units: Array = []
var selected_units: Array = []
# Inspection never adds a unit to the player's orders or control groups.
var _inspected_enemy: BattleUnit = null
var _enemy_factions: Dictionary = {}
var control_groups: Dictionary = {}
var command_mode: String = "battle"
var input_dragging: bool = false
var _pressed_unit: BattleUnit = null
var drag_start_screen: Vector2 = Vector2.ZERO
var drag_current_screen: Vector2 = Vector2.ZERO
var last_ui_refresh: float = 0.0
var battle_active: bool = false
var deployment_mode: bool = true
var deployment_controller: BattleDeploymentController
var combat_system
var ai_system: BattleAISystem
var combat_finished: bool = false
var spell_system: BattleSpellSystem
var spell_target_marker: BattleSpellTargetMarker
var active_spell_targeting: String = ""
var last_click_unit: BattleUnit = null
var last_click_time: float = -1.0
const DOUBLE_CLICK_WINDOW: float = 0.35
const ATTACK_TARGET_SNAP_RADIUS: float = 2.5
var active_formation_id: String = "square"
var active_formation_forward: Vector2 = Vector2(0.0, -1.0)
var active_formation_spacing: float = DEFAULT_FORMATION_SPACING
var runtime_collision_resolution_queued: bool = false
var runtime_collision_accumulator: float = 0.0
const RUNTIME_COLLISION_INTERVAL: float = 1.0 / 30.0
var formation_sequence: int = 0

func _ready() -> void:
	provider = DataProviderScript.new()
	_create_scene_nodes()
	ui.setup(self)
	ui.exit_requested.connect(exit_practice)
	ui.reenter_requested.connect(reenter_practice)
	ui.main_menu_requested.connect(_on_main_menu_requested)
	ui.begin_requested.connect(begin_battle)
	ui.formation_requested.connect(apply_formation)
	ui.undo_deployment_requested.connect(undo_deployment)
	ui.reset_deployment_requested.connect(reset_deployment)
	ui.spell_requested.connect(_on_spell_requested)
	ui.spell_cancel_requested.connect(_cancel_spell_targeting)
	ui.enemy_inspection_closed.connect(clear_enemy_inspection)
	deployment_controller = BattleDeploymentScript.new()
	enter_battle()

func configure_battle_request(request: BattleRequest) -> void:
	if request == null:
		request_override = null
		return
	request_override = request.duplicate_data(request.battle_id)

## External modules may pass a serialized request without depending on the
## scene's internal data classes. Invalid payloads are returned to the caller
## and never enter the scene.
func configure_battle_payload(payload: Dictionary) -> Dictionary:
	var decoded := BattleRequestCodecScript.from_dict(payload)
	if bool(decoded.get("valid", false)):
		configure_battle_request(decoded.get("request") as BattleRequest)
	return decoded

func _on_main_menu_requested() -> void:
	if battle_active and not combat_finished:
		exit_practice()
	return_to_menu_requested.emit()

func _create_scene_nodes() -> void:
	battle_world = BattleWorldScript.new()
	battle_world.name = "BattleWorld"
	battle_world.scale = Vector2(1.0, 0.62)
	add_child(battle_world)
	unit_container = Node2D.new()
	unit_container.name = "Units"
	battle_world.add_child(unit_container)
	unit_batch_renderer = BattleUnitBatchRendererScript.new()
	unit_batch_renderer.name = "UnitBatchRenderer"
	unit_batch_renderer.z_index = 20
	battle_world.add_child(unit_batch_renderer)
	camera_controller = BattleCameraScript.new()
	camera_controller.name = "BattleCamera"
	add_child(camera_controller)
	camera_controller.setup()
	ui = BattleUIScript.new()
	add_child(ui)
	combat_system = BattleCombatSystemScript.new()
	combat_system.name = "BattleCombatSystem"
	add_child(combat_system)
	combat_system.battle_finished.connect(_on_battle_finished)
	ai_system = BattleAISystemScript.new()
	ai_system.name = "BattleAISystem"
	add_child(ai_system)
	spell_system = BattleSpellSystemScript.new()
	spell_system.name = "BattleSpellSystem"
	add_child(spell_system)
	spell_target_marker = BattleSpellTargetMarkerScript.new()
	spell_target_marker.name = "SpellTargetMarker"
	battle_world.add_child(spell_target_marker)
	combat_system.attach_spell_system(spell_system)

func enter_battle() -> void:
	clear_enemy_inspection()
	current_request = request_override.duplicate_data(request_override.battle_id) if request_override != null else provider.new_battle_request()
	var validation := current_request.validate()
	if not validation.valid:
		battle_active = false
		ui.validation_label.text = "名单校验失败\n" + "\n".join(validation.errors)
		ui.set_phase("无法进入战场")
		return
	battle_active = true
	deployment_mode = true
	combat_finished = false
	command_mode = "battle"
	current_result = null
	_clear_battle_units()
	active_spell_targeting = ""
	if spell_target_marker != null:
		spell_target_marker.clear()
	current_request.map_size = recommended_map_size(current_request)
	battle_world.setup(current_request.map_size)
	_spawn_request_units()
	spell_system.setup(units, current_request.armies)
	combat_system.setup(units, current_request.battle_id, battle_world.map_rect())
	ai_system.setup(units, current_request.armies, battle_world.map_rect())
	ai_system.set_attack_path_provider(Callable(self, "_build_attack_path"))
	for army in current_request.armies:
		for unit in units:
			if unit.data.is_hero and unit.data.faction_id == army.faction_id:
				spell_system.configure_hero(unit, army.hero.effective_leadership() if army.hero else 150)
				break
	active_formation_id = "square"
	active_formation_forward = Vector2(0.0, -1.0)
	active_formation_spacing = DEFAULT_FORMATION_SPACING
	deployment_controller.capture_default(units)
	clear_selection()
	camera_controller.position = Vector2.ZERO
	camera_controller.zoom = Vector2(12.0, 12.0)
	ui.show_battle()
	ui.set_phase("部署练习")
	ui.refresh()

func reenter_practice() -> void:
	enter_battle()

func exit_practice() -> void:
	if not battle_active:
		return
	combat_system.stop()
	ai_system.stop()
	_cancel_spell_targeting()
	current_result = BattleResultScript.new(current_request.battle_id)
	current_result.outcome = "cancelled"
	current_result.cancel_reason = "玩家退出 B03 独立练习"
	current_result.original_personnel_ids = current_request.personnel_ids()
	current_result.statistics = {"personnel_loaded": units.size(), "selection_cleared": true}
	battle_active = false
	clear_selection()
	_clear_battle_units()
	ui.show_exit("练习已取消")

func begin_battle() -> void:
	if not battle_active:
		return
	if not deployment_mode:
		return
	var roster_check := deployment_controller.verify_roster(current_request, units)
	if not roster_check.valid:
		ui.set_phase("无法开战 · " + str(roster_check.errors[0]))
		return
	deployment_mode = false
	combat_system.setup(units, current_request.battle_id, battle_world.map_rect())
	spell_system.spirit_timer = 0.0
	for unit in units:
		unit.clear_command()
	combat_system.start()
	ai_system.start()
	ui.set_battle_started()
	ui.set_phase("战斗已开始 · 30Hz 逻辑计算")

func _on_battle_finished(result: BattleResult) -> void:
	if result != null and ai_system != null:
		result.events.append_array(ai_system.events.duplicate(true))
		result.statistics["ai_event_count"] = ai_system.events.size()
	current_result = result
	combat_finished = true
	clear_enemy_inspection()
	deployment_mode = false
	ai_system.stop()
	_cancel_spell_targeting()
	var outcome_text: String = str({
		"player_victory": "我军胜利",
		"enemy_victory": "敌军胜利",
		"draw": "战斗平局",
	}.get(result.outcome, result.outcome))
	ui.set_phase("战斗结束 · " + str(outcome_text))
	ui.show_battle_result(result)

func _clear_battle_units() -> void:
	clear_enemy_inspection()
	_enemy_factions.clear()
	_pressed_unit = null
	input_dragging = false
	ui.set_drag_rect(Vector2.ZERO, Vector2.ZERO, false)
	last_click_unit = null
	last_click_time = -1.0
	if unit_batch_renderer != null:
		unit_batch_renderer.clear_units()
	for child in unit_container.get_children():
		child.free()
	units.clear()

func _spawn_request_units() -> void:
	var side_counts: Dictionary = {}
	for army in current_request.armies:
		if army.control_mode == "enemy_ai":
			_enemy_factions[army.faction_id] = true
		side_counts[army.faction_id] = int(side_counts.get(army.faction_id, 0)) + 1
	var side_slots: Dictionary = {}
	for army_index in range(current_request.armies.size()):
		var army: BattleArmyData = current_request.armies[army_index]
		var side_slot: int = int(side_slots.get(army.faction_id, 0))
		side_slots[army.faction_id] = side_slot + 1
		var side_count: int = int(side_counts.get(army.faction_id, 1))
		var soldier_data: Array = []
		for unit_data in army.units:
			soldier_data.append(unit_data)
		var player_side := army.faction_id == "player"
		var center_y := 16.0 if player_side else -16.0
		var positions := _formation_positions(soldier_data.size(), center_y, player_side)
		var formation_width := _formation_width(soldier_data.size())
		var side_offset := (float(side_slot) - float(side_count - 1) * 0.5) * (formation_width + 6.0)
		for i in range(soldier_data.size()):
			var unit_node: BattleUnit = BattleUnitScript.new()
			unit_node.name = soldier_data[i].unit_id
			unit_container.add_child(unit_node)
			unit_node.setup(soldier_data[i], army.control_mode == "player", positions[i] + Vector2(side_offset, 0.0))
			unit_node.visible = false
			units.append(unit_node)
		if army.hero != null:
			var hero_data := BattleUnitData.new(army.hero.hero_id, "hero", army.faction_id, true)
			hero_data.display_name = army.hero.display_name
			var hero_node: BattleUnit = BattleUnitScript.new()
			hero_node.name = hero_data.unit_id
			unit_container.add_child(hero_node)
			var hero_position := Vector2(side_offset, 24.0 if player_side else -24.0)
			hero_node.setup(hero_data, army.control_mode == "player", hero_position)
			hero_node.visible = false
			units.append(hero_node)
	if unit_batch_renderer != null:
		unit_batch_renderer.set_units(units)

func _formation_positions(count: int, center_y: float, player_side: bool) -> Array:
	var result: Array = []
	if count <= 0:
		return result
	var columns := maxi(1, int(ceil(sqrt(float(count) * 1.5))))
	var rows := int(ceil(float(count) / float(columns)))
	var spacing := DEFAULT_FORMATION_SPACING
	var direction := 1.0 if player_side else -1.0
	for index in range(count):
		var column := index % columns
		var row := index / columns
		var x := (float(column) - float(columns - 1) * 0.5) * spacing
		var y := center_y + (float(row) - float(rows - 1) * 0.5) * spacing * direction
		result.append(Vector2(x, y))
	return result

static func _formation_columns(count: int) -> int:
	if count <= 0:
		return 1
	return maxi(1, int(ceil(sqrt(float(count) * 1.5))))

static func _formation_width(count: int) -> float:
	return float(_formation_columns(count) - 1) * DEFAULT_FORMATION_SPACING

static func recommended_map_size(request: BattleRequest) -> Vector2:
	var side_counts: Dictionary = {}
	var max_width: float = 0.0
	var max_rows: int = 1
	for army in request.armies:
		side_counts[army.faction_id] = int(side_counts.get(army.faction_id, 0)) + 1
		var columns := _formation_columns(army.soldier_count())
		max_width = maxf(max_width, float(columns - 1) * DEFAULT_FORMATION_SPACING)
		max_rows = maxi(max_rows, int(ceil(float(army.soldier_count()) / float(columns))))
	var largest_side_count := 1
	for count in side_counts.values():
		largest_side_count = maxi(largest_side_count, int(count))
	var required_width := max_width * float(largest_side_count) + 6.0 * float(largest_side_count - 1) + 16.0
	var required_height := float(max_rows) * DEFAULT_FORMATION_SPACING + 44.0
	return Vector2(maxf(request.map_size.x, maxf(64.0, required_width)), maxf(request.map_size.y, maxf(64.0, required_height)))

static func translated_targets(current_positions: Array[Vector2], destination: Vector2) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if current_positions.is_empty():
		return result
	var anchor := Vector2.ZERO
	for current_position in current_positions:
		anchor += current_position
	anchor /= float(current_positions.size())
	for current_position in current_positions:
		result.append(destination + current_position - anchor)
	return result

func _unhandled_input(event: InputEvent) -> void:
	if not battle_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if active_spell_targeting != "":
				_cancel_spell_targeting()
			elif is_instance_valid(_inspected_enemy):
				clear_enemy_inspection()
			else:
				clear_selection()
			return
		if event.keycode == KEY_H:
			select_hero()
			return
		if event.keycode >= KEY_0 and event.keycode <= KEY_9:
			var group_number := int(event.keycode - KEY_0)
			if event.ctrl_pressed:
				if not selected_units.is_empty():
					control_groups[group_number] = _selected_id_list()
					ui.refresh()
				return
			elif control_groups.has(group_number):
				recall_group(group_number)
			return
	if event is InputEventMouseButton:
		if active_spell_targeting != "":
			if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				_cancel_spell_targeting()
				get_viewport().set_input_as_handled()
				return
			if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				var spell_position := _screen_to_world(event.position)
				_cast_active_spell(spell_position)
				get_viewport().set_input_as_handled()
				return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				input_dragging = true
				# Remember a moving target on press, but wait for release to
				# distinguish a click from a selection box.
				_pressed_unit = _pick_unit(_screen_to_world(event.position), not combat_finished)
				drag_start_screen = event.position
				drag_current_screen = event.position
				ui.set_drag_rect(drag_start_screen, drag_current_screen, false)
			else:
				if not input_dragging:
					return
				input_dragging = false
				drag_current_screen = event.position
				var drag_distance := drag_start_screen.distance_to(drag_current_screen)
				ui.set_drag_rect(drag_start_screen, drag_current_screen, false)
				if drag_distance > 6.0:
					last_click_unit = null
					last_click_time = -1.0
					_select_box(drag_start_screen, drag_current_screen, event.shift_pressed)
				else:
					_select_point(drag_current_screen, event.shift_pressed, event.double_click)
				_pressed_unit = null
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				var right_click_world := _screen_to_world(event.position)
				var attack_target := _pick_attack_target(right_click_world)
				if attack_target != null and _has_attackable_selection(attack_target):
					_assign_attack_order(attack_target)
				else:
					_assign_move_order(right_click_world)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if active_spell_targeting != "":
			update_spell_target_marker(event.position)
			return
		if input_dragging:
			drag_current_screen = event.position
			ui.set_drag_rect(drag_start_screen, drag_current_screen, input_dragging)

func _select_point(screen_position: Vector2, additive: bool, double_click: bool = false) -> void:
	# Resolve one nearest hit for both sides, including when melee ranks meet.
	var picked := _pressed_unit if is_instance_valid(_pressed_unit) else _pick_unit(_screen_to_world(screen_position), not combat_finished)
	if picked != null and not picked.is_alive():
		return
	if picked == null or not picked.is_selectable():
		last_click_unit = null
		last_click_time = -1.0
		if picked != null and not combat_finished:
			_inspect_enemy(picked)
		elif not additive:
			clear_selection()
		return
	var now := Time.get_ticks_msec() / 1000.0
	if double_click or (picked == last_click_unit and now - last_click_time <= DOUBLE_CLICK_WINDOW):
		last_click_unit = null
		last_click_time = -1.0
		_select_same_type_visible(picked, additive)
		return
	last_click_unit = picked
	last_click_time = now
	if additive:
		if picked in selected_units:
			selected_units.erase(picked)
		else:
			selected_units.append(picked)
	else:
		selected_units = [picked]
	_apply_selection_visuals()

func _select_box(start_screen: Vector2, end_screen: Vector2, additive: bool) -> void:
	var start_world := _screen_to_world(start_screen)
	var end_world := _screen_to_world(end_screen)
	var rect := Rect2(start_world, end_world - start_world).abs()
	var inside: Array = []
	for unit in units:
		if unit.is_selectable() and rect.has_point(unit.position):
			inside.append(unit)
	if not additive:
		selected_units = inside
	else:
		for unit in inside:
			if unit in selected_units:
				selected_units.erase(unit)
			else:
				selected_units.append(unit)
	_apply_selection_visuals()

func _pick_unit(world_position: Vector2, include_enemies: bool = false) -> BattleUnit:
	var best: BattleUnit = null
	var best_distance_squared := INF
	for unit: BattleUnit in units:
		if not unit.is_alive():
			continue
		if not unit.controllable and not (include_enemies and _enemy_factions.has(unit.data.faction_id)):
			continue
		var distance_squared := unit.position.distance_squared_to(world_position)
		if distance_squared >= best_distance_squared:
			continue
		var radius := unit.selection_radius()
		if distance_squared <= radius * radius:
			best = unit
			best_distance_squared = distance_squared
	return best

func _inspect_enemy(unit: BattleUnit) -> void:
	if _inspected_enemy != unit:
		clear_enemy_inspection()
		_inspected_enemy = unit
		unit.state_changed.connect(_on_inspected_enemy_changed)
	_on_inspected_enemy_changed(unit)

func clear_enemy_inspection() -> void:
	if is_instance_valid(_inspected_enemy):
		_inspected_enemy.state_changed.disconnect(_on_inspected_enemy_changed)
	_inspected_enemy = null
	if ui != null:
		ui.hide_enemy_inspection()

func _on_inspected_enemy_changed(unit: BattleUnit) -> void:
	if not unit.is_alive():
		clear_enemy_inspection()
		return
	_update_enemy_marker()
	ui.refresh_enemy_inspection()

func _update_enemy_marker() -> void:
	var transform_to_screen := battle_world.get_global_transform_with_canvas()
	var unit := _inspected_enemy
	var radius := maxf(4.5, transform_to_screen.x.length() * (0.54 if unit.data.is_hero else 0.45))
	ui.overlay.set_enemy_marker(transform_to_screen * unit.position, radius, unit.health / unit.max_health, unit.morale / 100.0)

func get_inspected_enemy_snapshot() -> Dictionary:
	var unit := _inspected_enemy
	if not is_instance_valid(unit) or not unit.is_alive():
		return {}
	var data := unit.data
	var title := data.display_name
	if title.is_empty() or title == data.unit_id:
		title = str(BattleUnitData.KNOWN_UNIT_TYPES.get(data.unit_type_id, {}).get("display_name", data.role_name()))
	return {
		"unit_id": data.unit_id,
		"display_name": title,
		"role": data.role_name(),
		"health": unit.health,
		"max_health": unit.max_health,
		"morale": unit.morale,
		"state": _unit_state_label(unit),
		"surrounded": bool(combat_system.surrounded_state.get(data.unit_id, false)),
		"attack_damage": unit.attack_damage,
		"attack_range": unit.attack_range,
		"attack_interval": unit.attack_interval,
		"is_ranged": unit.is_ranged,
	}

func _pick_attack_target(world_position: Vector2) -> BattleUnit:
	var best: BattleUnit = null
	var best_distance := INF
	for unit in units:
		if not unit.is_combat_capable() or unit.regrouping:
			continue
		var radius: float = maxf(unit.selection_radius(), ATTACK_TARGET_SNAP_RADIUS)
		var distance: float = unit.position.distance_to(world_position)
		if distance <= radius and distance < best_distance:
			best = unit
			best_distance = distance
	return best

func _has_attackable_selection(target: BattleUnit) -> bool:
	for unit in selected_units:
		if unit.is_commandable() and unit.data.faction_id != target.data.faction_id:
			return true
	return false

func _assign_move_order(world_position: Vector2) -> void:
	if not battle_active:
		return
	if command_mode == "hold":
		ui.set_phase("固守中 · 右键敌方单位可下达攻击命令")
		return
	var commandable: Array = []
	for unit in selected_units:
		if unit.is_commandable():
			commandable.append(unit)
	if commandable.is_empty():
		return
	var targets := _compact_move_targets(commandable, world_position)
	var target_error := _targets_validation_error(commandable, targets)
	if target_error != "":
		var nearby_enemy := _pick_attack_target(world_position)
		if nearby_enemy != null and _has_attackable_selection(nearby_enemy):
			_assign_attack_order(nearby_enemy)
			return
		ui.set_phase(_target_error_text(target_error, false))
		return
	if deployment_mode:
		deployment_controller.push_snapshot(units)
	_issue_formation_move(commandable, targets, world_position, deployment_mode)
	var order_name := "已下达巡逻点" if command_mode == "patrol" else "已下达移动命令"
	ui.set_phase("%s · %d 人" % [order_name, commandable.size()])

func _compact_move_targets(commandable: Array, destination: Vector2) -> Array[Vector2]:
	var center := Vector2.ZERO
	for unit in commandable:
		center += unit.position
	center /= float(commandable.size())
	var forward := active_formation_forward
	var move_direction := destination - center
	if move_direction.length_squared() > 0.001:
		forward = move_direction.normalized()
	# Keep the formation the player selected for subsequent moves.  The previous
	# implementation always regenerated a square here, which silently replaced a
	# line, circle, or wedge after the next right-click order.
	var spacing := maxf(_minimum_collision_spacing(commandable), active_formation_spacing)
	var formation_id := active_formation_id if BattleFormationScript.PRESETS.has(active_formation_id) else "square"
	var offsets := BattleFormationScript.offsets(formation_id, commandable.size(), spacing, forward)
	var targets: Array[Vector2] = []
	for offset in offsets:
		targets.append(destination + offset)
	return _assign_targets_by_nearest_slot(commandable, _resolve_collision_targets(commandable, targets))

func _assign_targets_by_nearest_slot(commandable: Array, targets: Array[Vector2]) -> Array[Vector2]:
	if commandable.size() != targets.size() or commandable.size() <= 1:
		return targets
	var remaining_targets: Array[Vector2] = targets.duplicate()
	var assigned: Array[Vector2] = []
	for unit in commandable:
		assigned.append(Vector2.INF)
	for unit_index in range(commandable.size()):
		var unit: BattleUnit = commandable[unit_index]
		var best_target_index := 0
		var best_distance := INF
		for target_index in range(remaining_targets.size()):
			var distance: float = unit.position.distance_to(remaining_targets[target_index])
			if distance < best_distance:
				best_distance = distance
				best_target_index = target_index
		var chosen: Vector2 = remaining_targets[best_target_index]
		assigned[unit_index] = chosen
		remaining_targets.remove_at(best_target_index)
	return assigned

func _issue_formation_move(commandable: Array, targets: Array[Vector2], destination: Vector2, instant: bool) -> void:
	formation_sequence += 1
	var current_formation_id := formation_sequence
	var expanded_targets: Array[Vector2] = []
	for final_target in targets:
		var expanded_target := destination + (final_target - destination) * 1.55
		if battle_world != null:
			var expanded_rect := battle_world.map_rect().grow(-0.9)
			expanded_target.x = clampf(expanded_target.x, expanded_rect.position.x, expanded_rect.end.x)
			expanded_target.y = clampf(expanded_target.y, expanded_rect.position.y, expanded_rect.end.y)
		expanded_targets.append(expanded_target)
	for i in range(commandable.size()):
		var unit: BattleUnit = commandable[i]
		var final_target: Vector2 = targets[i]
		var move_direction: Vector2 = final_target - unit.position
		if instant:
			unit.issue_move(final_target, true)
		else:
			# Move through an expanded slot before settling into the compact
			# formation. The expanded stage keeps units from squeezing through one
			# another while they converge.
			# This is an explicit player order.  Clear an older attack or automatic
			# routed-unit pursuit before assigning the new formation path.
			unit.set_player_move_waypoints([expanded_targets[i], final_target])
			unit.set_formation_target(final_target, current_formation_id)
		if move_direction.length_squared() > 0.01:
			unit.set_facing(move_direction.normalized())

func _surround_targets(commandable: Array, enemy_target: BattleUnit) -> Array[Vector2]:
	var spacing := _minimum_collision_spacing(commandable)
	var targets: Array[Vector2] = []
	var commandable_lookup: Dictionary = {}
	for unit in commandable:
		commandable_lookup[unit] = true
	for unit_index in range(commandable.size()):
		var unit = commandable[unit_index]
		var base_radius := maxf(2.0, enemy_target.collision_radius + unit.collision_radius + FORMATION_COLLISION_GAP + 0.1)
		var chosen := enemy_target.position + Vector2.RIGHT.rotated(TAU * float(unit_index) / float(maxi(1, commandable.size()))) * base_radius
		var found := false
		for attempt in range(96):
			var ring := attempt / 16
			var slot := attempt % 16
			var radius := base_radius + float(ring) * spacing * 0.9
			var angle := TAU * float(slot) / 16.0 + TAU * float(unit_index % 8) / 8.0
			var candidate := enemy_target.position + Vector2.RIGHT.rotated(angle) * radius
			if _attack_slot_clear(unit, candidate, enemy_target, targets, commandable_lookup):
				chosen = candidate
				found = true
				break
		if not found:
			chosen = enemy_target.position + Vector2.RIGHT.rotated(TAU * float(unit_index) / float(maxi(1, commandable.size()))) * (base_radius + spacing * 2.0)
		targets.append(chosen)
	return _resolve_collision_targets(commandable, targets)

func _attack_slot_clear(unit: BattleUnit, candidate: Vector2, enemy_target: BattleUnit, assigned: Array[Vector2], commandable_lookup: Dictionary) -> bool:
	if battle_world != null and not battle_world.map_rect().grow(-0.8).has_point(candidate):
		return false
	var enemy_distance := candidate.distance_to(enemy_target.position)
	if enemy_distance < unit.collision_radius + enemy_target.collision_radius + FORMATION_COLLISION_GAP:
		return false
	for other in units:
		if commandable_lookup.has(other) or not other.is_alive() or other.collision_radius <= 0.0:
			continue
		var required_distance: float = unit.collision_radius + other.collision_radius + FORMATION_COLLISION_GAP
		if candidate.distance_to(other.position) < required_distance:
			return false
	for other_target in assigned:
		if candidate.distance_to(other_target) < unit.collision_radius * 2.0 + FORMATION_COLLISION_GAP:
			return false
	return true

func _assign_attack_order(enemy_target: BattleUnit) -> void:
	if deployment_mode:
		ui.set_phase("部署阶段不能攻击目标 · 请先开始战斗")
		return
	var commandable: Array = []
	for unit in selected_units:
		if unit.is_commandable() and unit.data.faction_id != enemy_target.data.faction_id:
			commandable.append(unit)
	if commandable.is_empty():
		return
	command_mode = "battle"
	var targets := _compact_move_targets(commandable, enemy_target.position) if enemy_target.routed else _surround_targets(commandable, enemy_target)
	if targets.size() != commandable.size():
		ui.set_phase("无法生成攻击站位 · 已保留原命令")
		return
	for i in range(commandable.size()):
		var attack_path := _build_attack_path(commandable[i], targets[i], enemy_target)
		commandable[i].set_move_waypoints(attack_path)
		commandable[i].set_attack_target(enemy_target)
		commandable[i].set_facing(enemy_target.position - commandable[i].position)
	var order_label := "已下达追击命令" if enemy_target.routed else "已下达攻击命令"
	ui.set_phase("%s · %d 人 · %s" % [order_label, commandable.size(), enemy_target.data.display_name])

func _build_attack_path(unit: BattleUnit, final_target: Vector2, enemy_target: BattleUnit) -> Array[Vector2]:
	var direct_path: Array[Vector2] = [final_target]
	if unit == null or enemy_target == null:
		return direct_path
	var faction_id := unit.data.faction_id
	if _attack_segment_clear(unit, unit.position, final_target, faction_id):
		return direct_path

	var enemy_bounds := _enemy_bounds_for_faction(faction_id)
	if enemy_bounds.size.x <= 0.0 and enemy_bounds.size.y <= 0.0:
		return direct_path
	var max_enemy_radius := 0.0
	for other in units:
		if not other.is_alive() or other.data.faction_id == faction_id or other.collision_radius <= 0.0:
			continue
		max_enemy_radius = maxf(max_enemy_radius, other.collision_radius)
	var clearance := unit.collision_radius + max_enemy_radius + FORMATION_COLLISION_GAP + 0.4
	var expanded := enemy_bounds.grow(clearance)
	var left := expanded.position.x
	var right := expanded.position.x + expanded.size.x
	var top := expanded.position.y
	var bottom := expanded.position.y + expanded.size.y

	# The graph is intentionally small. Its perimeter nodes keep the route on
	# the left or right side of the enemy formation, while the target ring nodes
	# provide a safe final approach to a slot behind the formation.
	var nodes: Array[Vector2] = [unit.position, final_target]
	var perimeter_nodes: Array[Vector2] = [
		Vector2(left, bottom),
		Vector2(left, top),
		Vector2(right, bottom),
		Vector2(right, top),
		Vector2(left, (top + bottom) * 0.5),
		Vector2(right, (top + bottom) * 0.5),
		Vector2((left + right) * 0.5, top),
		Vector2((left + right) * 0.5, bottom),
	]
	for point in perimeter_nodes:
		if _attack_waypoint_in_bounds(point):
			nodes.append(point)
	var approach_radius := maxf(final_target.distance_to(enemy_target.position) + clearance * 0.65, enemy_target.collision_radius + unit.collision_radius + FORMATION_COLLISION_GAP + 0.35)
	for index in range(16):
		var angle := TAU * float(index) / 16.0
		var point := enemy_target.position + Vector2.RIGHT.rotated(angle) * approach_radius
		if _attack_waypoint_in_bounds(point):
			nodes.append(point)
	if nodes.size() <= 2:
		return direct_path

	var node_count := nodes.size()
	var distances: Array[float] = []
	var previous: Array[int] = []
	var visited: Array[bool] = []
	for index in range(node_count):
		distances.append(INF)
		previous.append(-1)
		visited.append(false)
	distances[0] = 0.0
	for _iteration in range(node_count):
		var current := -1
		var best_distance := INF
		for index in range(node_count):
			if not visited[index] and distances[index] < best_distance:
				current = index
				best_distance = distances[index]
		if current < 0:
			break
		visited[current] = true
		if current == 1:
			break
		for next_index in range(node_count):
			if visited[next_index] or next_index == current:
				continue
			if not _attack_segment_clear(unit, nodes[current], nodes[next_index], faction_id):
				continue
			var candidate_distance := best_distance + nodes[current].distance_to(nodes[next_index])
			if candidate_distance < distances[next_index]:
				distances[next_index] = candidate_distance
				previous[next_index] = current
	if previous[1] < 0:
		# Keep the unit from receiving a knowingly blocked direct route. A short
		# fallback step toward the nearest perimeter node can still make progress
		# when the formation is already touching the unit at command time.
		var fallback := _nearest_attack_waypoint(unit.position, perimeter_nodes, unit, faction_id)
		if fallback != Vector2.INF and _attack_segment_clear(unit, unit.position, fallback, faction_id):
			if _attack_segment_clear(unit, fallback, final_target, faction_id):
				return [fallback, final_target]
			return [fallback]
		return []
	var reversed_path: Array[Vector2] = []
	var cursor := 1
	while cursor >= 0:
		reversed_path.append(nodes[cursor])
		cursor = previous[cursor]
	reversed_path.reverse()
	var result: Array[Vector2] = []
	for index in range(1, reversed_path.size()):
		var point: Vector2 = reversed_path[index]
		if result.is_empty() or result[result.size() - 1].distance_to(point) > 0.12:
			result.append(point)
	if result.is_empty() or result[result.size() - 1].distance_to(final_target) > 0.12:
		result.append(final_target)
	return result

func _enemy_bounds_for_faction(faction_id: String) -> Rect2:
	var found := false
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for unit in units:
		if not unit.is_alive() or unit.data.faction_id == faction_id:
			continue
		if unit.collision_radius <= 0.0:
			continue
		var radius: float = unit.collision_radius
		minimum.x = minf(minimum.x, unit.position.x - radius)
		minimum.y = minf(minimum.y, unit.position.y - radius)
		maximum.x = maxf(maximum.x, unit.position.x + radius)
		maximum.y = maxf(maximum.y, unit.position.y + radius)
		found = true
	if not found:
		return Rect2()
	return Rect2(minimum, maximum - minimum)

func _attack_waypoint_in_bounds(point: Vector2) -> bool:
	if battle_world == null:
		return true
	return battle_world.map_rect().grow(-0.9).has_point(point)

func _nearest_attack_waypoint(origin: Vector2, candidates: Array[Vector2], unit: BattleUnit, faction_id: String) -> Vector2:
	var best := Vector2.INF
	var best_distance := INF
	for candidate in candidates:
		if not _attack_waypoint_in_bounds(candidate):
			continue
		if not _attack_segment_clear(unit, origin, candidate, faction_id):
			continue
		var distance := origin.distance_to(candidate)
		if distance < best_distance:
			best_distance = distance
			best = candidate
	return best

func _attack_segment_clear(unit: BattleUnit, start: Vector2, finish: Vector2, faction_id: String) -> bool:
	if not _attack_waypoint_in_bounds(finish):
		return false
	var segment := finish - start
	var segment_length_squared := segment.length_squared()
	for other in units:
		if not other.is_alive() or other.data.faction_id == faction_id or other.collision_radius <= 0.0:
			continue
		var required_distance: float = unit.collision_radius + other.collision_radius + FORMATION_COLLISION_GAP
		var t := 0.0
		if segment_length_squared > 0.0001:
			t = clampf((other.position - start).dot(segment) / segment_length_squared, 0.0, 1.0)
		var closest := start + segment * t
		if closest.distance_to(other.position) < required_distance:
			# A unit can receive a new order while already touching an enemy. Allow
			# the first short segment to leave that overlap instead of freezing it.
			if not (t <= 0.08 and start.distance_to(other.position) < required_distance):
				return false
	return true

func apply_formation(formation_id: String) -> void:
	if not battle_active:
		return
	var commandable: Array = []
	var anchor := Vector2.ZERO
	for unit in selected_units:
		if unit.is_commandable():
			commandable.append(unit)
			anchor += unit.position
	if commandable.is_empty():
		ui.set_phase("请先选择可指挥的己方人员")
		return
	anchor /= float(commandable.size())
	var forward := Vector2(0.0, -1.0)
	var spacing := _minimum_collision_spacing(commandable)
	var offsets := BattleFormationScript.offsets(formation_id, commandable.size(), spacing, forward)
	var targets: Array[Vector2] = []
	for i in range(commandable.size()):
		targets.append(anchor + offsets[i])
	targets = _resolve_collision_targets(commandable, targets)
	var target_error := _targets_validation_error(commandable, targets)
	if target_error != "":
		ui.set_phase(_target_error_text(target_error, true))
		return
	active_formation_id = formation_id
	active_formation_forward = forward
	active_formation_spacing = spacing
	if deployment_mode:
		deployment_controller.push_snapshot(units)
	_issue_formation_move(commandable, targets, anchor, deployment_mode)
	for unit in commandable:
		unit.set_facing(forward)
	ui.set_phase("已应用%s · %d 人" % [BattleFormationScript.display_name(formation_id), commandable.size()])

func _minimum_collision_spacing(commandable: Array) -> float:
	var max_radius := 0.0
	for unit in commandable:
		max_radius = maxf(max_radius, unit.collision_radius)
	return maxf(DEFAULT_FORMATION_SPACING, max_radius * 2.0 + FORMATION_COLLISION_GAP)

func _resolve_collision_targets(commandable: Array, targets: Array[Vector2]) -> Array[Vector2]:
	var radii: Array[float] = []
	for unit in commandable:
		radii.append(unit.collision_radius)
	return BattleFormationScript.resolve_overlaps(targets, radii, FORMATION_COLLISION_GAP)

func _targets_allowed(commandable: Array, targets: Array[Vector2]) -> bool:
	return _targets_validation_error(commandable, targets) == ""

func _targets_validation_error(commandable: Array, targets: Array[Vector2]) -> String:
	if commandable.size() != targets.size():
		return "invalid_count"
	var map_rect := battle_world.map_rect().grow(-0.8)
	var commandable_lookup: Dictionary = {}
	for unit in commandable:
		commandable_lookup[unit] = true
	for i in range(commandable.size()):
		var target: Vector2 = targets[i]
		if not map_rect.has_point(target):
			return "map_boundary"
		if deployment_mode and not battle_world.deployment_rect_for(commandable[i].data.faction_id).has_point(target):
			if _is_enemy_deployment_point(target, commandable[i].data.faction_id):
				return "enemy_deployment_zone"
			return "deployment_zone"
		for other in units:
			if commandable_lookup.has(other):
				continue
			if not other.is_alive() or other.collision_radius <= 0.0:
				continue
			var required_distance: float = commandable[i].collision_radius + other.collision_radius + FORMATION_COLLISION_GAP
			if target.distance_to(other.position) < required_distance:
				return "unit_collision"
	for i in range(targets.size()):
		for j in range(i + 1, targets.size()):
			var required_distance: float = commandable[i].collision_radius + commandable[j].collision_radius + FORMATION_COLLISION_GAP
			if targets[i].distance_to(targets[j]) < required_distance:
				return "formation_collision"
	return ""

func _is_enemy_deployment_point(world_position: Vector2, own_faction_id: String) -> bool:
	for army in current_request.armies:
		if army.faction_id == own_faction_id:
			continue
		if battle_world.deployment_rect_for(army.faction_id).has_point(world_position):
			return true
	return false

func _target_error_text(error_code: String, formation: bool) -> String:
	var suffix := "已保留原阵型" if formation else "已保留原命令"
	if error_code == "enemy_deployment_zone":
		return "敌方地界不可作为部署目标 · " + suffix
	if error_code == "deployment_zone":
		return "目标不在己方部署区 · " + suffix
	if error_code == "map_boundary":
		return "目标超出地图边界 · " + suffix
	if error_code == "unit_collision":
		return "目标与场上单位碰撞 · " + suffix
	if error_code == "formation_collision":
		return "阵型间距不足 · " + suffix
	return "目标无效 · " + suffix

func undo_deployment() -> void:
	if not deployment_mode:
		return
	if deployment_controller.undo(units):
		ui.set_phase("已撤销上一步部署")
		ui.refresh()
	else:
		ui.set_phase("没有可撤销的部署操作")

func reset_deployment() -> void:
	if not deployment_mode:
		return
	if deployment_controller.restore_default(units):
		ui.set_phase("已恢复默认阵列")
		ui.refresh()

func select_all_player_units() -> void:
	selected_units.clear()
	for unit in units:
		if unit.is_selectable():
			selected_units.append(unit)
	_apply_selection_visuals()

func select_player_units_by_type(unit_type_id: String) -> void:
	selected_units.clear()
	for unit in units:
		if not unit.is_selectable() or unit.data.faction_id != "player":
			continue
		var matches: bool = unit_type_id == "hero" and unit.data.is_hero
		if unit_type_id != "hero":
			matches = not unit.data.is_hero and unit.data.unit_type_id == unit_type_id
		if matches:
			selected_units.append(unit)
	_apply_selection_visuals()
	ui.set_phase("已单选%s · %d 人" % ["英雄" if unit_type_id == "hero" else str(BattleUnitData.KNOWN_UNIT_TYPES.get(unit_type_id, {}).get("display_name", unit_type_id)), selected_units.size()])

func set_command_mode(mode: String) -> void:
	if mode not in ["battle", "patrol", "hold"]:
		return
	command_mode = mode
	if mode == "hold":
		var held_count := 0
		for unit in selected_units:
			if unit.is_commandable():
				unit.clear_command()
				held_count += 1
		ui.set_phase("已切换固守 · %d 人" % held_count)
	elif mode == "patrol":
		ui.set_phase("巡逻命令已选中 · 右键设置巡逻点")
	else:
		ui.set_phase("战斗命令已选中 · 右键敌方单位攻击")
	ui.refresh()

func get_command_mode() -> String:
	return command_mode

func select_hero() -> void:
	selected_units.clear()
	for unit in units:
		if unit.is_selectable() and unit.data.is_hero and unit.data.faction_id == "player":
			selected_units.append(unit)
	_apply_selection_visuals()

func clear_selection() -> void:
	selected_units.clear()
	_apply_selection_visuals()

func _apply_selection_visuals() -> void:
	clear_enemy_inspection()
	_prune_selected_units()
	for unit in units:
		unit.selected = unit in selected_units
		unit.queue_redraw()
	ui.refresh()

func _prune_selected_units() -> void:
	for index in range(selected_units.size() - 1, -1, -1):
		if not selected_units[index].is_selectable():
			selected_units.remove_at(index)

func _select_same_type_visible(source_unit: BattleUnit, additive: bool = false) -> void:
	if source_unit == null or not source_unit.is_selectable():
		return
	var source_type := source_unit.data.unit_type_id
	var visible_units: Array = []
	var viewport_rect := get_viewport_rect()
	for unit in units:
		if not unit.is_selectable() or unit.data.unit_type_id != source_type:
			continue
		var screen_position: Vector2 = battle_world.get_global_transform_with_canvas() * unit.position
		if viewport_rect.has_point(screen_position):
			visible_units.append(unit)
	if not additive:
		selected_units = visible_units
	else:
		for unit in visible_units:
			if unit in selected_units:
				selected_units.erase(unit)
			else:
				selected_units.append(unit)
	_apply_selection_visuals()
	ui.set_phase("双击选中同类型 · %d 人" % selected_units.size())

func _selected_id_list() -> Array[String]:
	var result: Array[String] = []
	for unit in selected_units:
		result.append(unit.data.unit_id)
	return result

func recall_group(group_number: int) -> void:
	selected_units.clear()
	for unit_id in control_groups[group_number]:
		for unit in units:
			if unit.data.unit_id == unit_id and unit.is_selectable():
				selected_units.append(unit)
	_apply_selection_visuals()

func get_selected_count() -> int:
	_prune_selected_units()
	return selected_units.size()

func get_selected_units_snapshot() -> Array:
	_prune_selected_units()
	return selected_units.duplicate()

func get_control_group_info() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for number in range(1, 10):
		var ids: Array = control_groups.get(number, [])
		var valid_count := 0
		for unit_id in ids:
			for unit in units:
				if unit.data.unit_id == unit_id and unit.is_selectable():
					valid_count += 1
					break
		result.append({"number": number, "count": valid_count})
	return result

func get_selected_breakdown() -> String:
	_prune_selected_units()
	var soldiers := 0
	var heroes := 0
	for unit in selected_units:
		if unit.data.is_hero:
			heroes += 1
		else:
			soldiers += 1
	return "%d 名士兵 · %d 名英雄" % [soldiers, heroes]

func _unit_state_label(unit: BattleUnit) -> String:
	if unit.fallen:
		return "倒地"
	if unit.scattered:
		return "溃散"
	if unit.routed:
		return "溃逃"
	if unit.regrouping:
		return "重组中"
	return "动摇" if unit.morale_state == "wavering" else "稳定"

func get_selected_combat_summary() -> String:
	if selected_units.is_empty():
		return ""
	var health_total: float = 0.0
	var max_health_total: float = 0.0
	var morale_total: float = 0.0
	var state_counts: Dictionary = {}
	for unit in selected_units:
		health_total += unit.health
		max_health_total += unit.max_health
		morale_total += unit.morale
		var state := _unit_state_label(unit)
		state_counts[state] = int(state_counts.get(state, 0)) + 1
	var state_parts: Array[String] = []
	for state in state_counts.keys():
		state_parts.append("%s %d" % [state, state_counts[state]])
	return "生命 %.0f/%.0f · 士气 %.0f · %s" % [health_total, max_health_total, morale_total / float(selected_units.size()), "、".join(state_parts)]

func _screen_to_world(screen_position: Vector2) -> Vector2:
	return battle_world.get_global_transform_with_canvas().affine_inverse() * screen_position

func _process(delta: float) -> void:
	if not battle_active:
		return
	if not deployment_mode and not combat_finished:
		ai_system.tick(delta)
		combat_system.tick(delta)
	if is_instance_valid(_inspected_enemy):
		_update_enemy_marker()
	# Unit movement runs on the unit nodes. Defer the lightweight separation pass
	# until after their frame movement so units cannot visually stack while they
	# converge on attack or movement targets.
	runtime_collision_accumulator += delta
	if runtime_collision_accumulator >= RUNTIME_COLLISION_INTERVAL and not runtime_collision_resolution_queued:
		runtime_collision_accumulator = fmod(runtime_collision_accumulator, RUNTIME_COLLISION_INTERVAL)
		runtime_collision_resolution_queued = true
		call_deferred("_resolve_runtime_collisions")
	if spell_system != null:
		spell_system.tick(delta, not deployment_mode and not combat_finished)
	last_ui_refresh += delta
	if last_ui_refresh >= 0.15:
		last_ui_refresh = 0.0
		ui.refresh()

func _resolve_runtime_collisions() -> void:
	runtime_collision_resolution_queued = false
	if not battle_active or units.size() < 2:
		return
	var map_rect := battle_world.map_rect().grow(-0.8) if battle_world != null else Rect2()
	for _iteration in range(3):
		var changed := false
		var spatial_cells: Dictionary = {}
		for index in range(units.size()):
			var indexed_unit: BattleUnit = units[index]
			if indexed_unit == null or not is_instance_valid(indexed_unit) or indexed_unit.collision_radius <= 0.0:
				continue
			var indexed_cell := Vector2i(floori(indexed_unit.position.x / RUNTIME_COLLISION_CELL_SIZE), floori(indexed_unit.position.y / RUNTIME_COLLISION_CELL_SIZE))
			var indexed_bucket: Array = spatial_cells.get(indexed_cell, [])
			indexed_bucket.append(index)
			spatial_cells[indexed_cell] = indexed_bucket
		for i in range(units.size()):
			var first: BattleUnit = units[i]
			if first == null or not is_instance_valid(first) or first.collision_radius <= 0.0:
				continue
			var first_cell := Vector2i(floori(first.position.x / RUNTIME_COLLISION_CELL_SIZE), floori(first.position.y / RUNTIME_COLLISION_CELL_SIZE))
			for cell_x in range(first_cell.x - 1, first_cell.x + 2):
				for cell_y in range(first_cell.y - 1, first_cell.y + 2):
					for j in spatial_cells.get(Vector2i(cell_x, cell_y), []):
						if int(j) <= i:
							continue
						var second: BattleUnit = units[int(j)]
						if second == null or not is_instance_valid(second) or second.collision_radius <= 0.0:
							continue
						var delta := second.position - first.position
						var distance := delta.length()
						var minimum_distance := first.collision_radius + second.collision_radius + FORMATION_COLLISION_GAP
						if distance >= minimum_distance:
							continue
						var direction := delta / distance if distance > 0.001 else Vector2.RIGHT.rotated(float(i * 31 + j * 17) * 0.37)
						var correction := minimum_distance - distance
						var first_movable := first.is_commandable() or first.auto_engage
						var second_movable := second.is_commandable() or second.auto_engage
						if first_movable and second_movable:
							first.position -= direction * correction * 0.5
							second.position += direction * correction * 0.5
						elif first_movable:
							first.position -= direction * correction
						elif second_movable:
							second.position += direction * correction
						else:
							first.position -= direction * correction * 0.5
							second.position += direction * correction * 0.5
						if battle_world != null:
							if first_movable:
								first.position.x = clampf(first.position.x, map_rect.position.x, map_rect.end.x)
								first.position.y = clampf(first.position.y, map_rect.position.y, map_rect.end.y)
							if second_movable:
								second.position.x = clampf(second.position.x, map_rect.position.x, map_rect.end.x)
								second.position.y = clampf(second.position.y, map_rect.position.y, map_rect.end.y)
						first.z_index = int(1000 - first.position.y * 10.0)
						second.z_index = int(1000 - second.position.y * 10.0)
						changed = true
		if not changed:
			break
	_settle_formation_groups()

func _settle_formation_groups() -> void:
	var groups: Dictionary = {}
	for unit in units:
		if unit == null or not is_instance_valid(unit) or unit.formation_group_id < 0:
			continue
		var group_id: int = unit.formation_group_id
		var group: Array = groups.get(group_id, [])
		group.append(unit)
		groups[group_id] = group
	for group_id in groups.keys():
		var group_units: Array = groups[group_id]
		var ready := true
		for unit in group_units:
			if unit.command_target != Vector2.INF or not unit.movement_waypoints.is_empty():
				ready = false
				break
		if not ready:
			continue
		# Final formation slots were validated before movement.  Correct the small
		# displacement left by runtime collision separation over several passes.
		# Writing the final slot in one frame made a moving formation visibly
		# teleport at the end of its path.
		var all_settled := true
		for unit in group_units:
			var settle_error: float = unit.position.distance_to(unit.formation_target)
			if settle_error > FORMATION_SETTLE_EPSILON:
				all_settled = false
				unit.position = unit.position.move_toward(unit.formation_target, FORMATION_SETTLE_SPEED * RUNTIME_COLLISION_INTERVAL)
			unit.z_index = int(1000 - unit.position.y * 10.0)
		if all_settled:
			for unit in group_units:
				unit.formation_target = Vector2.INF
				unit.formation_group_id = -1

func get_map_size() -> Vector2:
	return current_request.map_size if current_request else Vector2(64.0, 64.0)

func navigate_from_minimap(minimap_position: Vector2, minimap_size: Vector2) -> void:
	if minimap_size.x <= 0.0 or minimap_size.y <= 0.0:
		return
	var map_size := get_map_size()
	var world_position := Vector2(
		(minimap_position.x / minimap_size.x - 0.5) * map_size.x,
		(minimap_position.y / minimap_size.y - 0.5) * map_size.y
	)
	camera_controller.position = Vector2(world_position.x, world_position.y * battle_world.scale.y)

func get_minimap_units() -> Array:
	var result: Array = []
	for unit in units:
		result.append({
			"position": unit.position,
			"color": unit.faction_color,
			"is_hero": unit.data.is_hero,
		})
	return result

func get_spell_faction() -> String:
	for unit in selected_units:
		if unit.is_selectable() and unit.data.is_hero and unit.data.faction_id == "player":
			return unit.data.faction_id
	return "player"

func _on_spell_requested(spell_id: String) -> void:
	if not battle_active or deployment_mode or combat_finished:
		ui.show_spell_result("法术只能在战斗开始后使用", false)
		return
	if spell_system == null or not spell_system.SPELLS.has(spell_id):
		return
	if not spell_system.caster_is_available(get_spell_faction()):
		ui.show_spell_result("英雄倒地或无法指挥", false)
		return
	active_spell_targeting = spell_id
	spell_target_marker.set_target(_screen_to_world(get_viewport().get_mouse_position()), true)
	ui.set_spell_targeting(spell_id, spell_system.get_battle_spirit(get_spell_faction()))

func _cast_active_spell(world_position: Vector2) -> void:
	if active_spell_targeting == "" or spell_system == null:
		return
	var spell_id := active_spell_targeting
	var faction_id := get_spell_faction()
	var result := spell_system.cast(spell_id, faction_id, world_position)
	if bool(result.valid):
		ui.show_spell_result("%s 生效 · %d 人 · 消耗 %.0f 军势" % [spell_system.get_spell_info(spell_id).display_name, result.targets.size(), result.cost], true)
	else:
		ui.show_spell_result(_spell_failure_text(result), false)
	active_spell_targeting = ""
	spell_target_marker.clear()

func _cancel_spell_targeting() -> void:
	if active_spell_targeting == "":
		return
	active_spell_targeting = ""
	if spell_target_marker != null:
		spell_target_marker.clear()
	if ui != null:
		ui.show_spell_result("已取消施法", false)

func _spell_failure_text(result: Dictionary) -> String:
	match str(result.get("reason", "")):
		"cooldown":
			return "法术冷却中 · %.1f 秒" % float(result.get("cooldown", 0.0))
		"insufficient_spirit":
			return "军势不足 · 还差 %.0f" % float(result.get("missing", 0.0))
		"no_valid_target":
			return "范围内没有有效目标"
		"hero_unavailable":
			return "英雄倒地或无法指挥"
		_:
			return "施法失败"

func update_spell_target_marker(screen_position: Vector2) -> void:
	if active_spell_targeting == "" or spell_target_marker == null:
		return
	spell_target_marker.set_target(_screen_to_world(screen_position), true)
