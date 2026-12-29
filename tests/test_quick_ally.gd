extends SceneTree

# Use the real menu and viewport so the clipped controls, focus changes and
# fixed footer go through the same input path as a quick battle.
var menu: MainMenu
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(valid: bool, message: String) -> void:
	if not valid:
		failures.append(message)
		push_error(message)

func _click(point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.pressed = down
		event.button_index = button
		event.factor = 1.0
		root.push_input(event, true)

func _button(title: String) -> Button:
	for button in root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == title:
			return button
	return null

func _press(title: String) -> void:
	var button := _button(title)
	_check(button != null, "missing button " + title)
	if button != null:
		_click(button.get_global_rect().get_center())
		await process_frame
		await process_frame

func _key(code: Key, unicode: int = 0, ctrl: bool = false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = unicode if down else 0
		event.ctrl_pressed = ctrl
		event.pressed = down
		root.push_input(event, true)

func _type(field: LineEdit, value: String, submit: bool) -> void:
	_click(field.get_global_rect().get_center())
	_check(field.has_focus(), "field should be reachable " + str(field.name))
	_key(KEY_A, 0, true)
	for digit in value:
		_key(digit.unicode_at(0) as Key, digit.unicode_at(0))
	if submit:
		_key(KEY_ENTER)

func _run() -> void:
	root.size = Vector2i(1600, 900)
	menu = MainMenu.new()
	root.add_child(menu)
	await process_frame
	await _press("开始游戏")
	var mode_nodes := get_node_count()
	await _press("快速战斗")
	_check(menu._build_quick_request().validate().total_personnel == 50, "default duel remains 25 v 25")
	var sc := menu.quick_army_scroll
	var begin := _button("开始").get_global_rect()
	var back := _button("返回").get_global_rect()
	var melee: LineEdit = menu.quick_count_labels.ally_melee
	var ranged: LineEdit = menu.quick_count_labels.ally_ranged
	_check(sc.is_ancestor_of(ranged) and sc.get_global_rect().end.x < 860, "ally editor lives in left scroller")
	_check(not sc.get_global_rect().has_point(ranged.get_global_rect().get_center()), "ally row starts below fold")
	for i in range(6):
		_click(sc.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_DOWN)
		await process_frame
	_check(sc.scroll_vertical > 0 and sc.get_global_rect().encloses(ranged.get_global_rect()), "wheel reveals the entire last row")
	_check(begin == _button("开始").get_global_rect() and back == _button("返回").get_global_rect(), "scroll only moves the army list")
	_click(melee.get_parent().get_child(-1).get_global_rect().get_center())
	_check(menu.quick_armies.ally.melee == 1 and menu.quick_ally_toggle.button_pressed, "adding a soldier enables the ally")
	_click(melee.get_parent().get_child(2).get_global_rect().get_center())
	_check(menu._army_total("ally") == 1, "hero can join alone")
	_type(melee, "60", true)
	_type(ranged, "999", true)
	_check(menu.quick_armies.ally.ranged == 30 and ranged.text == "30", "input clamps to remaining ally leadership")
	_check(menu.quick_status_label.text.contains("友军") and menu.quick_summary_labels.ally.text.contains("150 / 150"), "ally feedback")
	_check(menu._leadership_used("player") == 24 and menu._leadership_used("enemy") == 24, "independent budgets")
	_check(menu.quick_totals_breakdown.text.contains("全场 141 人"), "count all three heroes")
	var toggle := menu.quick_ally_toggle.get_global_rect().get_center()
	_click(toggle)
	_check(menu._build_quick_request().armies.size() == 2 and menu._army_total("ally") == 0, "disabled army does not spawn")
	_check(menu.quick_armies.ally.melee == 60 and menu.quick_armies.ally.ranged == 30, "keep disabled draft")
	_click(toggle)
	_check(menu._army_total("ally") == 91, "restoring participation restores the roster")
	_type(melee, "6", false)
	_type(ranged, "2", false)
	await _press("开始")
	var battle := menu.active_battle
	_check(is_instance_valid(battle) and battle.units.size() == 59, "focus loss commits the last number before starting")
	if is_instance_valid(battle):
		await _check_roster(battle)
		_check_combat(battle)
		battle._on_main_menu_requested()
		await process_frame
		await process_frame
	_check(menu.visible and menu.active_battle == null and get_node_count() == mode_nodes, "return to mode selection cleans all children")
	await _press("快速战斗")
	_check(menu.quick_ally_toggle.button_pressed and menu._army_total("ally") == 9, "menu round trip keeps quick setup")
	await _check_endings()
	menu.queue_free()
	await process_frame
	print("QUICK_ALLY_TEST_PASS" if failures.is_empty() else "QUICK_ALLY_TEST_FAIL")
	quit(0 if failures.is_empty() else 1)

func _check_roster(battle: BattleScene) -> void:
	var request := battle.current_request
	_check(request.armies.size() == 3 and request.validate().valid, "independent army request")
	var ally_army := request.armies[2]
	_check(ally_army.control_mode == "ally_ai" and ally_army.faction_id == request.armies[0].faction_id, "same side, independent AI")
	_check(ally_army.leadership_used() == 12 and ally_army.soldier_count() == 8, "ally mixed roster")
	var decoded := BattleRequestCodec.from_dict(request.to_dict())
	_check(decoded.valid and decoded.request.armies[2].control_mode == "ally_ai" and decoded.request.personnel_ids() == request.personnel_ids(), "schema preserves ownership and personnel")
	var duplicate := request.duplicate_data()
	duplicate.armies[2].army_id = duplicate.armies[0].army_id
	_check(not duplicate.validate().valid, "duplicate army identifiers cannot share spell pools")
	var hud := battle.ui.army_label.text
	_check(hud.count("我军") == 1 and hud.count("敌军") == 1 and hud.count("友军") == 1 and hud.contains("12 / 150"), "three HUD labels and budgets")
	_check(battle.deployment_controller.verify_roster(request, battle.units).valid, "simultaneous spawn with unique IDs")
	var ally: BattleUnit = battle.unit_container.get_node("quick_ally_melee_001")
	var hero: BattleUnit = battle.unit_container.get_node("quick_ally_hero")
	var player: BattleUnit = battle.units[0]
	var renderer := battle.unit_batch_renderer
	_check(ally.position.y > 0 and player.position.x < ally.position.x, "ally deploys on friendly flank")
	_check(renderer.ally_multimesh.visible_instance_count == 8 and renderer.player_multimesh.visible_instance_count == 24, "independent green and blue batches")
	_check(renderer.hero_multimesh.visible_instance_count == 3 and hero.faction_color == BattleUnit.ALLY_COLOR, "allied flag")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check_body_color(battle, ally, BattleUnit.ALLY_COLOR)
		_check_body_color(battle, hero, BattleUnit.ALLY_COLOR)
		_check_body_color(battle, player, BattleUnit.PLAYER_COLOR)
	var green_count := 0
	for marker in battle.get_minimap_units():
		if marker.color == BattleUnit.ALLY_COLOR:
			green_count += 1
	_check(green_count == 9, "allied soldiers and hero on minimap")
	_check(not ally.is_selectable() and not hero.is_commandable(), "no player command authority over the ally")
	var matrix := battle.battle_world.get_global_transform_with_canvas()
	_click(matrix * ally.position)
	_check(battle.get_selected_count() == 0 and battle.get_inspected_enemy_snapshot().is_empty(), "ally cannot be inspected as an enemy")
	battle._select_box(matrix * Vector2(-30, 8), matrix * Vector2(30, 30), false)
	_check(battle.get_selected_count() == 25 and not ally.selected, "drag selects the player only")
	battle.select_hero()
	_check(battle.selected_units == [battle.unit_container.get_node("quick_player_hero")], "hero shortcut excludes AI")
	_check(battle._pick_attack_target(ally.position) == null, "no attack snap to ally")
	player.set_attack_target(ally)
	_check(player.attack_target == null, "same-side attack rejected")
	ally.set_morale(10)
	_check(renderer.ally_multimesh.visible_instance_count == 7 and renderer.routed_multimesh.visible_instance_count == 1, "routed ally changes from green to grey")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check_body_color(battle, ally, Color("#9aa0a6"))
	ally.start_regroup()
	ally.finish_regroup()
	_check(renderer.ally_multimesh.visible_instance_count == 8 and renderer.routed_multimesh.visible_instance_count == 0, "regrouped ally is green")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check_body_color(battle, ally, BattleUnit.ALLY_COLOR)
	ally.apply_damage(ally.health)
	_check(renderer.ally_multimesh.visible_instance_count == 7 and battle.get_minimap_units().size() == 58, "fallen ally vanishes")
	battle.exit_practice()
	_check(battle.current_result.original_personnel_ids == request.personnel_ids() and renderer.ally_multimesh.visible_instance_count == 0, "cancellation clears visuals and returns all IDs")
	battle.reenter_practice()
	_check(battle.units.size() == 59 and renderer.ally_multimesh.visible_instance_count == 8, "reenter restores the ally once")

func _check_body_color(battle: BattleScene, unit: BattleUnit, expected: Color) -> void:
	var point := Vector2i(battle.battle_world.get_global_transform_with_canvas() * unit.position)
	var pixel := root.get_texture().get_image().get_pixelv(point)
	var delta := Vector3(pixel.r - expected.r, pixel.g - expected.g, pixel.b - expected.b)
	_check(delta.length() < 0.06, "unexpected rendered color %s for %s" % [pixel.to_html(), unit.name])

func _check_combat(battle: BattleScene) -> void:
	var player: BattleUnit = battle.units[0]
	var ally: BattleUnit = battle.unit_container.get_node("quick_ally_melee_001")
	var archer: BattleUnit = battle.unit_container.get_node("quick_ally_ranged_001")
	var hero: BattleUnit = battle.unit_container.get_node("quick_player_hero")
	var allied_hero: BattleUnit = battle.unit_container.get_node("quick_ally_hero")
	var spells := battle.spell_system
	var origin := ally.position
	battle._process(0.3)
	_check(ally.position == origin and ally.attack_target == null and battle.ai_system.events.is_empty(), "dormant AI during deployment")
	battle.begin_battle()
	battle._process(0.25)
	_check(ally.attack_target != null and ally.attack_target.data.faction_id == "enemy", "ally acquires a real enemy")
	_check(player.attack_target == null and player.command_target == Vector2.INF, "AI cannot issue player orders")
	_check(archer.command_target == Vector2.INF and archer.attack_cooldown > 0.0, "allied archer fires from range")
	for event in battle.ai_system.events:
		var attacker: BattleUnit = battle.unit_container.get_node(event.unit_id)
		var target: BattleUnit = battle.unit_container.get_node(event.target_id)
		_check(not attacker.controllable and attacker.data.faction_id != target.data.faction_id, "AI never attacks an ally or takes over the player")
	ally.position = player.position + Vector2.RIGHT
	ally.set_morale(50)
	player.set_morale(50)
	var cast := spells.cast("rally", "player", player.position)
	_check(cast.valid and player.morale == 75 and ally.morale == 50, "rally only reaches own army")
	_check(spells.get_battle_spirit() == 5 and spells.get_battle_spirit(ally.army_id) == 35 and spells.get_cooldown("rally", ally.army_id) == 0, "ally keeps own spirit and cooldown")
	hero.apply_damage(hero.health)
	allied_hero.position = player.position + Vector2.DOWN
	_check(spells.get_caster() == null and spells.get_caster(ally.army_id) == allied_hero, "ally does not replace fallen player hero")
	_check(spells.morale_loss_multiplier(player) == 1.0 and spells.morale_loss_multiplier(ally) == 0.85, "auras limited to own army")
	for unit: BattleUnit in battle.units:
		if unit.controllable:
			unit.apply_damage(unit.health)
	battle._process(0.1)
	_check(not battle.combat_finished and battle.ai_system.running, "living AI ally keeps the battle running")
	for unit: BattleUnit in battle.units:
		if unit.control_mode == "enemy_ai":
			unit.apply_damage(unit.health)
	battle._process(0.1)
	_check(battle.combat_finished and battle.current_result.outcome == "player_victory", "victory with the ally as only surviving army")
	_check(battle.current_result.validate_final_states().valid and battle.current_result.hero_states.size() == 3 and battle.current_result.final_states.size() == 59, "all 59 participants have results")

func _check_endings() -> void:
	# Two offset heroes start just beyond the ordinary acquisition radius.
	# The player drops out; let the two AI commanders fight to a natural result.
	var battle := BattleScene.new()
	menu._commit_army_count("player", "melee", "0")
	menu._commit_army_count("enemy", "melee", "0")
	menu._commit_army_count("ally", "melee", "0")
	menu._commit_army_count("ally", "ranged", "0")
	var request := menu._build_quick_request()
	request.armies.reverse()
	request.armies[0].hero.leadership_bonus = 30
	battle.configure_battle_request(request)
	root.add_child(battle)
	var own: BattleUnit = battle.unit_container.get_node("quick_player_hero")
	var ally: BattleUnit = battle.unit_container.get_node("quick_ally_hero")
	var enemy: BattleUnit = battle.unit_container.get_node("quick_enemy_hero")
	_check(battle.spell_system.get_caster() == own and ally.command_radius == 19 and own.command_radius == 17.5, "reordered armies keep correct hero leadership")
	battle.begin_battle()
	own.apply_damage(own.health)
	_check(ally.position.distance_to(enemy.position) > BattleAISystem.TARGET_SEARCH_RADIUS, "test distant-only targets")
	for i in range(1800):
		if battle.combat_finished:
			break
		battle.ai_system.tick(1.0 / 30.0)
		battle.combat_system.step(1.0 / 30.0)
		for unit in battle.units:
			unit._process(1.0 / 30.0)
		battle._resolve_runtime_collisions()
	_check(battle.combat_finished and ally.health < ally.max_health and enemy.health < enemy.max_health, "distant commanders must close and finish")
	if battle.combat_finished:
		print("ALLY_DUEL outcome=%s seconds=%.1f" % [battle.current_result.outcome, battle.combat_system.elapsed])
	for outcome in ["enemy_victory", "draw"]:
		battle.reenter_practice()
		battle.begin_battle()
		for unit: BattleUnit in battle.units:
			if unit.control_mode != "enemy_ai" or outcome == "draw":
				unit.apply_damage(unit.health)
		battle._process(0.1)
		_check(battle.combat_finished and battle.current_result.outcome == outcome, "allied defeat and draw")
	for side in ["player", "enemy", "ally"]:
		menu._commit_army_count(side, "melee", "150")
	battle.configure_battle_request(menu._build_quick_request())
	battle.reenter_practice()
	_check(battle.units.size() == 453 and battle.unit_batch_renderer.ally_multimesh.visible_instance_count == 150, "3 full armies without a side cap")
	if "--scale" in OS.get_cmdline_user_args():
		await process_frame
	battle.begin_battle()
	_check(not battle.deployment_mode and battle.ai_system.running, "3 full armies begin together")
	if "--scale" in OS.get_cmdline_user_args():
		await _check_full_battle(battle)
	battle.free()

# Reproduce the 8-second full scene sample with --fixed-fps 30 -- --scale.
func _check_full_battle(battle: BattleScene) -> void:
	for sample in range(4):
		var start := Time.get_ticks_usec()
		for frame in range(60):
			await process_frame
		var mean_ms := float(Time.get_ticks_usec() - start) / 60000.0
		print("ALLY_SCALE units=%d frames=%d avg_frame_ms=%.3f" % [battle.units.size(), (sample + 1) * 60, mean_ms])
	var attacks := 0
	var ally_orders := 0
	var friendly_hits := 0
	for event in battle.combat_system.events:
		if event.type != "attack":
			continue
		attacks += 1
		var attacker: BattleUnit = battle.unit_container.get_node(event.attacker_id)
		var target: BattleUnit = battle.unit_container.get_node(event.target_id)
		if attacker.data.faction_id == target.data.faction_id:
			friendly_hits += 1
	for event in battle.ai_system.events:
		if event.control_mode == "ally_ai":
			ally_orders += 1
		_check(event.control_mode != "player", "AI issued a player order")
	_check(attacks > 0 and ally_orders > 0 and friendly_hits == 0, "AI allies must engage without friendly fire")
	print("ALLY_SCALE attacks=%d ally_orders=%d friendly_hits=%d" % [attacks, ally_orders, friendly_hits])
