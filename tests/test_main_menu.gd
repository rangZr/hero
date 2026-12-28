extends SceneTree

const MainMenuScript = preload("res://scripts/main_menu.gd")

func _initialize() -> void:
	call_deferred("_run_menu_test")

func _run_menu_test() -> void:
	var menu: MainMenu = MainMenuScript.new()
	root.add_child(menu)
	await process_frame
	_assert(menu.page_layer != null, "main menu should build its page layer")
	menu._show_mode_page()
	menu._show_quick_battle()
	menu._adjust_army("player", "ranged", 3)
	menu._adjust_army("enemy", "ranged", 2)
	menu._commit_army_count("player", "ranged", "50")
	_assert(int(menu.quick_armies.player.ranged) == 42, "direct input should accept the leadership-valid ranged maximum")
	menu._commit_army_count("player", "ranged", "999")
	_assert(int(menu.quick_armies.player.ranged) == 42, "direct input should clamp ranged units to available leadership")
	menu._commit_army_count("player", "ranged", "3")
	var request := menu._build_quick_request()
	_assert(request != null, "quick battle configuration should validate")
	_assert(request.armies[0].units.size() == 27, "player roster should include three ranged soldiers")
	_assert(request.armies[1].units.size() == 26, "enemy roster should include two ranged soldiers")
	var ranged_count := 0
	for unit in request.armies[0].units:
		if unit.unit_type_id == "ranged":
			ranged_count += 1
	_assert(ranged_count == 3, "quick battle should create ranged unit data")
	menu._start_quick_battle()
	await process_frame
	_assert(menu.active_battle != null, "quick battle should create a BattleScene")
	_assert(menu.active_battle.current_request.source == "quick_battle_setup", "BattleScene should receive quick battle request")
	_assert(menu.active_battle.ui.army_label.text.contains("我军") and menu.active_battle.ui.army_label.text.contains("敌军"), "quick battle army labels should preserve both factions")
	var active := menu.active_battle
	active._on_main_menu_requested()
	await process_frame
	_assert(menu.active_battle == null, "return to menu should release the quick battle scene")
	menu.free()
	print("MAIN_MENU_TEST_PASS")
	quit(0)

func _assert(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)
