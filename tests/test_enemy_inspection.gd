extends SceneTree

# Send events through the viewport so HUD interception, camera transforms,
# selection, attack orders and inspection run through the real input path.
var scene: BattleScene
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _screen(point: Vector2) -> Vector2:
	return scene.battle_world.get_global_transform_with_canvas() * point

func _mouse(point: Vector2, pressed: bool, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = pressed
	event.shift_pressed = shift
	root.push_input(event, true)

func _click(unit: BattleUnit, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	var point := _screen(unit.position)
	_mouse(point, true, button, shift)
	_mouse(point, false, button, shift)

func _escape() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = pressed
		root.push_input(event, true)

func _closed() -> bool:
	return scene.get_inspected_enemy_snapshot().is_empty() and not scene.ui.enemy_panel.visible and scene.ui.overlay.enemy_center == Vector2.INF

func _run() -> void:
	var menu := MainMenu.new()
	root.add_child(menu)
	await process_frame
	menu._show_quick_battle()
	menu._commit_army_count("enemy", "ranged", "1")
	menu._start_quick_battle()
	scene = menu.active_battle
	await process_frame
	var ui := scene.ui
	var player: BattleUnit = scene.units[0]
	var enemy: BattleUnit = scene.unit_container.get_node("quick_enemy_melee_001")
	var archer: BattleUnit = scene.unit_container.get_node("quick_enemy_ranged_001")
	var hero: BattleUnit = scene.unit_container.get_node("quick_enemy_hero")
	_check(_closed(), "inspection must start closed")
	_click(hero)
	_check(ui.enemy_name_label.text.contains("敌方旗将") and ui.enemy_health_bar.max_value == hero.max_health, "hero name and health")
	_check(scene.get_selected_count() == 0 and not hero.selected, "inspection without a player selection")
	_click(player)
	_check(_closed() and scene.selected_units == [player], "friendly click returns to normal selection")
	_click(enemy)
	_click(enemy, MOUSE_BUTTON_LEFT, true)
	_check(ui.enemy_panel.visible and ui.enemy_name_label.text.contains("盾兵"), "enemy double/Shift click shows unit role")
	_check(scene.selected_units == [player] and not enemy.selected and not enemy.is_commandable(), "enemy never enters the order roster")
	_check(player.attack_target == null and enemy.command_target == Vector2.INF, "left click must not issue orders")
	_check(scene._pick_unit(enemy.position) == null, "ordinary player-only picking stays restricted")
	enemy.apply_damage(23.5)
	scene._process(0.16)
	_check(ui.enemy_health_label.text == "76.5 / 100" and is_equal_approx(ui.enemy_health_bar.value, 76.5), "health-only changes refresh without another click")
	enemy.set_morale(28.0)
	_check(ui.enemy_state_label.text == "动摇" and ui.enemy_morale_label.text == "28 / 100", "wavering and morale after a state change")
	var snapshot := scene.get_inspected_enemy_snapshot()
	snapshot["health"] = 0
	_check(enemy.health == 76.5, "the HUD receives isolated values")
	await process_frame
	await process_frame
	_check(ui.enemy_panel.get_global_rect().position.y > ui.hint_label.get_global_rect().end.y, "details clear the army roster")
	var center := ui.enemy_panel.get_global_rect().get_center()
	_mouse(center, true)
	_mouse(center, false)
	_check(ui.enemy_panel.visible and scene.selected_units == [player], "clicking details does not click through")
	var close: Button = ui.enemy_panel.find_child("CloseInspection", true, false)
	var close_point := close.get_global_rect().get_center()
	_mouse(close_point, true)
	_mouse(close_point, false)
	_check(_closed() and scene.selected_units == [player], "close button preserves selection")

	# Overlapping hit areas must resolve to the nearer body, regardless of side.
	var starting_position := enemy.position
	enemy.position = player.position + Vector2.UP
	for offset in [0.57, 0.43]:
		var hit := _screen(player.position + Vector2.UP * offset)
		_mouse(hit, true)
		_mouse(hit, false)
		if offset > 0.5:
			_check(scene.get_inspected_enemy_snapshot().get("unit_id") == enemy.data.unit_id, "enemy wins a close hit when nearer")
		else:
			_check(_closed() and scene.selected_units == [player], "nearer friendly returns to selection")
	_click(player)
	_check(scene.get_selected_count() == 24 and not enemy.selected, "friendly double click selects visible allies of the same type only")
	enemy.position = starting_position
	_click(player)

	# The inspected person can move while the mouse is down.
	var press_point := _screen(archer.position)
	_mouse(press_point, true)
	archer.position += Vector2(6.0, 0.0)
	_mouse(press_point, false)
	_check(scene.get_inspected_enemy_snapshot().get("unit_id") == archer.data.unit_id, "moving target keeps its identity")
	_check(ui.enemy_stats_label.text.contains("射程 40 米") and ui.enemy_health_bar.max_value == 75.0, "ranged stats replace melee stats")
	enemy.mark_scattered()
	_check(ui.enemy_panel.visible, "the previous target can disappear independently")
	scene.camera_controller.zoom = Vector2(16, 16)
	scene.camera_controller.position = Vector2(1, -3)
	await process_frame
	await process_frame
	_check(ui.overlay.enemy_center.is_equal_approx(_screen(archer.position)), "marker follows the camera")
	_escape()
	_check(_closed() and scene.selected_units == [player], "Escape closes only inspection first")
	_mouse(_screen(hero.position), true)
	_mouse(_screen(player.position + Vector2(-6, 1)), false)
	_check(_closed() and not scene.selected_units.has(hero), "starting a box on an enemy never inspects or selects it")

	scene.reenter_practice()
	await process_frame
	player = scene.units[0]
	enemy = scene.unit_container.get_node("quick_enemy_melee_001")
	archer = scene.unit_container.get_node("quick_enemy_ranged_001")
	hero = scene.unit_container.get_node("quick_enemy_hero")
	_click(player)
	_click(enemy)
	scene.begin_battle()
	_check(ui.enemy_panel.visible, "deployment inspection survives battle start")
	_click(enemy, MOUSE_BUTTON_RIGHT)
	_check(player.attack_target == enemy, "right click still attacks the inspected target")
	_click(archer)
	_check(player.attack_target == enemy, "switching inspection does not redirect an attack")
	archer.set_morale(10.0)
	_click(archer)
	_check(ui.enemy_state_label.text == "溃逃" and archer.collision_radius == 0.0, "routing enemies remain inspectable without collision")
	_click(archer, MOUSE_BUTTON_RIGHT)
	_check(player.attack_target == archer, "right click still pursues a routing enemy")
	archer.start_regroup()
	_click(archer)
	_check(ui.enemy_state_label.text == "重组中", "regrouping is inspectable even when not attackable")
	archer.finish_regroup()
	_check(ui.enemy_state_label.text == "稳定", "regroup completion refreshes immediately")
	scene._on_spell_requested("rally")
	_escape()
	_check(scene.active_spell_targeting.is_empty() and ui.enemy_panel.visible, "spell cancellation takes priority")
	archer.apply_damage(archer.max_health)
	_check(_closed() and scene.selected_units == [player], "death clears only the inspected target")
	_click(archer)
	_check(_closed(), "dead enemies cannot be inspected again")
	_click(enemy)
	enemy.mark_scattered()
	_check(_closed(), "scattering removes the panel and marker")
	_click(hero)
	for unit: BattleUnit in scene.units:
		if unit.controllable:
			unit.apply_damage(unit.health)
	scene._process(0.1)
	_check(scene.combat_finished and hero.is_alive() and _closed(), "battle results close an inspection even when its target survives")
	_click(hero)
	_check(_closed(), "inspection must not reopen over the results")
	scene.reenter_practice()
	hero = scene.unit_container.get_node("quick_enemy_hero")
	_click(hero)
	_check(ui.enemy_panel.visible, "reopening the roster allows new inspection")
	scene.exit_practice()
	_check(_closed(), "exit cleans inspection")
	# The faction ID is chosen by the provider. Control mode distinguishes allied AI.
	var original := scene.current_request
	var request := original.duplicate_data("INSPECTION-SIDES")
	var opposing_army := request.armies[1]
	opposing_army.faction_id = "north"
	opposing_army.hero.faction_id = "north"
	for soldier in opposing_army.units:
		soldier.faction_id = "north"
	var allied_hero := BattleHeroData.new("ally_hero", "友军旗将", "ally")
	request.armies.append(BattleArmyData.new("ally_army", "ally", "ally_ai", allied_hero))
	scene.configure_battle_request(request)
	scene.reenter_practice()
	var ally: BattleUnit = scene.unit_container.get_node("ally_hero")
	ally.position = Vector2(8, 0)
	_click(ally)
	_check(_closed() and scene.get_selected_count() == 0, "non-player allied AI is not an enemy")
	_click(scene.unit_container.get_node("quick_enemy_hero"))
	_check(ui.enemy_panel.visible, "enemy inspection supports provider-specific faction IDs")
	scene.configure_battle_request(original)
	scene.reenter_practice()
	_check(_closed() and scene.get_selected_count() == 0, "a new battle has no stale target")
	await process_frame
	# Use the combat system itself to inflict damage and trigger pressure.
	enemy = scene.unit_container.get_node("quick_enemy_melee_001")
	enemy.position = Vector2.ZERO
	for i in range(8):
		scene.units[i].position = Vector2.RIGHT.rotated(i * TAU / 8.0) * 2.0
	scene.begin_battle()
	_click(enemy)
	scene._process(0.16)
	_check(enemy.health < enemy.max_health and enemy.morale < 100.0, "combat should affect both meters")
	_check(ui.enemy_state_label.text.contains("被围"), "show active encirclement from combat")
	_check(is_equal_approx(enemy.health, ui.enemy_health_bar.value) and is_equal_approx(enemy.morale, ui.enemy_morale_bar.value), "live meters follow simulation")
	_mouse(_screen(Vector2(12, 0)), true)
	_mouse(_screen(Vector2(12, 0)), false)
	_check(_closed(), "empty ground clears inspection")
	_click(enemy)
	_check(ui.enemy_panel.visible, "a live target can be inspected again")
	var panel_ref: WeakRef = weakref(ui.enemy_panel)
	scene._on_main_menu_requested()
	await process_frame
	_check(panel_ref.get_ref() == null, "the inspector is freed with its battle")
	menu.queue_free()
	await process_frame
	for message in failures:
		push_error(message)
	print("ENEMY_INSPECTION_PASS" if failures.is_empty() else "ENEMY_INSPECTION_FAIL")
	quit(0 if failures.is_empty() else 1)
