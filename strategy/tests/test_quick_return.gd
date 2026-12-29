extends SceneTree

## Exercise the existing quick battle from the real menu, independently of campaign data.
const MENU = preload("res://scenes/main_menu.tscn")
const OUTCOMES := {"player_victory": "我军胜利", "enemy_victory": "敌军胜利", "draw": "战斗平局"}
var errors: Array[String] = []
var menu: MainMenu


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(30.0).timeout.connect(_timeout)
	root.size = Vector2i(1600, 900)
	menu = MENU.instantiate()
	root.add_child(menu)
	await process_frame
	await _press("开始游戏")
	var menu_nodes := get_node_count()
	var incorrect_rosters := 0
	var residual_labels: Array[int] = []
	for outcome in ["cancelled", "player_victory", "enemy_victory", "draw"]:
		await _press("快速战斗")
		await _press("开始")
		var battle := menu.active_battle
		_check(is_instance_valid(battle) and not menu.visible, "quick battle should open")
		if not is_instance_valid(battle):
			break
		var camera := battle.camera_controller
		var hud := battle.ui
		var selection_label := hud.selection_label
		var soldier: BattleUnit = battle.units[0]
		var request := battle.current_request
		_check(request.source == "quick_battle_setup" and request.validate().valid, "request source and validation")
		_check(battle.deployment_mode and battle.units.size() == 50, "deployment roster")
		_check(battle.deployment_controller.verify_roster(request, battle.units).valid, "deployment IDs")
		_check(root.get_camera_2d() == camera and hud.minimap.is_visible_in_tree(), "active camera and minimap")
		_check(hud.army_label.text.count("24 / 150") == 2, "both army budgets visible")
		if hud.army_label.text.count("我军") != 1 or hud.army_label.text.count("敌军") != 1:
			incorrect_rosters += 1
			if incorrect_rosters == 1:
				print("QUICK_HUD_ROSTER ", hud.army_label.text.replace("\n", " | "))
		if outcome != "cancelled":
			await _fight(battle, outcome)
		await _press("退出训练")
		_check(hud.launch_panel.visible and battle.units.is_empty(), "exit panel and unit cleanup")
		if outcome == "cancelled":
			_check(battle.current_result.outcome == "cancelled", "cancelled deployment")
			_check(battle.current_result.original_personnel_ids == request.personnel_ids(), "cancellation roster")
		await _press("返回主菜单")
		_check(menu.visible and menu.active_battle == null, "menu restored")
		for node in [battle, soldier, camera, hud]:
			_check(not is_instance_valid(node), "battle, soldier, HUD and camera must be freed")
		_check(root.get_camera_2d() == null and get_node_count() == menu_nodes, "scene tree returns to menu size")
		if is_instance_valid(selection_label):
			residual_labels.append(selection_label.get_instance_id())
		print("QUICK_RETURN case=%s flow_errors=%d" % [outcome, errors.size()])
	# Track existing battle HUD defects separately from the menu and combat flow.
	_check(incorrect_rosters == 0, "wrong faction labels in %d quick battles" % incorrect_rosters)
	_check(residual_labels.is_empty(), "unreleased BattleUI.selection_label IDs: %s" % [residual_labels])
	menu.queue_free()
	await process_frame
	if errors.is_empty():
		print("QUICK_RETURN_TEST_PASS")
	else:
		print("QUICK_RETURN_TEST_FAIL errors=%d" % errors.size())
	quit(0 if errors.is_empty() else 1)


func _fight(battle: BattleScene, outcome: String) -> void:
	var view := battle.battle_world.get_global_transform_with_canvas()
	var first: BattleUnit = battle.units[0]
	_click(view * first.position)
	_check(battle.get_selected_count() == 1 and first.selected, "single click")
	# Select the first four soldiers of the front rank.
	var start := view * first.position - Vector2(3, 3)
	var finish: Vector2 = view * battle.units[3].position + Vector2(3, 3)
	_mouse(start, MOUSE_BUTTON_LEFT, true)
	var motion := InputEventMouseMotion.new()
	motion.position = finish
	motion.relative = finish - start
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	_mouse(finish, MOUSE_BUTTON_LEFT, false)
	_check(battle.get_selected_count() == 4 and "4 名士兵" in battle.ui.selection_summary_label.text, "box select and HUD")
	_key(KEY_1, true)
	_key(KEY_H)
	_check(battle.get_selected_count() == 1 and battle.selected_units[0].data.is_hero, "select hero")
	_key(KEY_1)
	_check(battle.get_selected_count() == 4 and first.selected, "recall control group")
	_click(view * Vector2(12, 12), MOUSE_BUTTON_RIGHT)
	_check(first.position.distance_to(Vector2(12, 12)) < 2, "deployment move")
	# The current HUD hides formation presets. Use the existing scene API.
	battle.apply_formation("line")
	_check(battle.active_formation_id == "line", "apply line")
	for unit in battle.selected_units:
		_check(is_equal_approx(unit.position.y, 12.0), "line formation slot")
	await _press("开始战斗")
	_check(not battle.deployment_mode and battle.ui.begin_button.disabled, "battle starts")
	_check(battle.ai_system.running and battle.combat_system.running, "AI and combat started")
	var origin := first.position
	_click(view * Vector2(12, 3), MOUSE_BUTTON_RIGHT)
	await create_timer(0.35).timeout
	_check(first.position.y < origin.y and first.position.y > 3, "real-time movement")
	_check(not battle.ai_system.events.is_empty(), "enemy orders")
	await _press("法术")
	_check(battle.ui.spell_menu.visible, "spell panel")
	await _press("重整旗鼓 · 30")
	_check(battle.active_spell_targeting == "rally", "spell targeting")
	_click(view * Vector2(0, 16))
	_check(battle.spell_system.get_battle_spirit() == 5.0, "rally cost")

	# Only force the casualties. The ordinary next logic step determines the result.
	for unit in battle.units:
		var player: bool = unit.data.faction_id == "player"
		if outcome == "draw" or player == (outcome == "enemy_victory"):
			unit.apply_damage(unit.health, battle.combat_system.elapsed)
	await create_timer(0.1).timeout
	var result := battle.current_result
	_check(battle.combat_finished and result != null, "battle should finish")
	if result == null:
		return
	_check(result.outcome == outcome and OUTCOMES[outcome] in battle.ui.validation_label.text, "outcome and HUD")
	_check(result.battle_id == battle.current_request.battle_id and result.validate_final_states().valid, "result consistency")
	_check(result.final_states.size() == 50 and result.hero_states.size() == 2, "all personnel accounted for")
	_check(result.fallen_ids.size() == (50 if outcome == "draw" else 25), "casualties")
	for id in battle.current_request.personnel_ids():
		_check(result.final_states.has(id), "missing result for " + id)


func _press(caption: String) -> void:
	for button in root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == caption and not button.disabled:
			_click(button.get_global_rect().get_center())
			await process_frame
			await process_frame
			return
	_check(false, "button unavailable: " + caption)


func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	_mouse(pos, button, true)
	_mouse(pos, button, false)


func _mouse(pos: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)


func _key(code: Key, ctrl := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.ctrl_pressed = ctrl
		event.pressed = down
		root.push_input(event, true)


func _check(valid: bool, message: String) -> void:
	if not valid:
		errors.append(message)
		push_error(message)


func _timeout() -> void:
	push_error("QUICK_RETURN_TEST timed out")
	quit(1)
