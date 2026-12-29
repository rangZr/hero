class_name MainMenu
extends Control

const BattleSceneScript = preload("res://scripts/battle_scene.gd")

const UNIT_DEFINITIONS: Dictionary = {
	"hero": {"label": "英雄", "cost": 0, "description": "每军必须保留一名英雄"},
	"melee": {"label": "近战士兵", "cost": 1, "description": "普通近战单位"},
	"ranged": {"label": "远程士兵", "cost": 3, "description": "40 米直接伤害，没有弹道表现"},
}

var page_layer: Control
var quick_armies: Dictionary = {}
var quick_count_labels: Dictionary = {}
var quick_summary_labels: Dictionary = {}
var quick_status_label: Label
var active_battle: BattleScene = null

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_background()
	page_layer = Control.new()
	page_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(page_layer)
	_reset_quick_armies()
	_show_home()

func _build_background() -> void:
	var background := ColorRect.new()
	background.color = Color("#111916")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

func _reset_quick_armies() -> void:
	quick_armies = {
		"enemy": {"hero": 1, "melee": 24, "ranged": 0},
		"player": {"hero": 1, "melee": 24, "ranged": 0},
	}

func _clear_page() -> void:
	for child in page_layer.get_children():
		# Page transitions are commonly triggered from a Button.pressed signal.
		# Deferred release avoids freeing the emitting control while Godot is
		# still iterating its signal connections.
		child.queue_free()
	quick_count_labels.clear()
	quick_summary_labels.clear()
	quick_status_label = null

func _show_home() -> void:
	_clear_page()
	var title_panel := _panel(Rect2(56, 42, 410, 150), Color("#202d27"), Color("#b99e55"), 14)
	page_layer.add_child(title_panel)
	var title_box := _vbox(title_panel, 22)
	title_box.add_child(_label("王旗之下", 38, Color("#e8d98e")))
	title_box.add_child(_label("战略地图与快速战斗", 18, Color("#b7d892")))
	title_box.add_child(_label("开始新战役，或载入上次保存的行军进度", 14, Color("#aebdb1")))

	var menu_panel := _panel(Rect2(56, 218, 410, 620), Color("#17231e"), Color("#657c68"), 14)
	page_layer.add_child(menu_panel)
	var menu_box := _vbox(menu_panel, 16)
	menu_box.add_child(_label("主菜单", 22, Color("#e8d98e")))
	var start_button := _button("开始游戏", Vector2(330, 54), true)
	start_button.pressed.connect(_show_mode_page)
	menu_box.add_child(start_button)
	var resume := _button("载入存档", Vector2(330, 54), FileAccess.file_exists("user://strategy_s01.json"))
	resume.pressed.connect(_open_strategy.bind(true))
	menu_box.add_child(resume)
	menu_box.add_child(_button("设置", Vector2(330, 54), false, "后续接入图像、音频和控制设置"))
	menu_box.add_child(_button("鸣谢", Vector2(330, 54), false, "后续补充制作人员与素材说明"))
	var quit_button := _button("退出游戏", Vector2(330, 54), true)
	quit_button.pressed.connect(func(): get_tree().quit())
	menu_box.add_child(quit_button)

	var scenery := _panel(Rect2(520, 42, 1020, 796), Color("#1b2923"), Color("#657c68"), 14)
	page_layer.add_child(scenery)
	var scenery_box := _vbox(scenery, 24)
	scenery_box.add_child(_label("待定风景图", 28, Color("#d4ddd0")))
	scenery_box.add_child(_label("这里预留主菜单背景、世界地图或动态场景展示区域", 16, Color("#9eafa2")))
	var preview := ColorRect.new()
	preview.color = Color("#263d30")
	preview.custom_minimum_size = Vector2(0, 620)
	scenery_box.add_child(preview)

func _open_strategy(restore: bool) -> void:
	var map := (load("res://strategy/scenes/strategy_map.tscn") as PackedScene).instantiate()
	map.set("restore_on_start", restore)
	get_tree().change_scene_to_node(map)

func _show_mode_page() -> void:
	_clear_page()
	var left := _panel(Rect2(56, 42, 360, 796), Color("#17231e"), Color("#b99e55"), 14)
	page_layer.add_child(left)
	var left_box := _vbox(left, 18)
	left_box.add_child(_label("选择游戏模式", 26, Color("#e8d98e")))
	left_box.add_child(_label("选择战役或独立快速战斗", 14, Color("#aebdb1")))
	var campaign := _button("战役", Vector2(290, 54), true)
	campaign.pressed.connect(_open_strategy.bind(false))
	left_box.add_child(campaign)
	left_box.add_child(_button("单人游戏", Vector2(290, 54), false, "单人战役模块预留"))
	var quick := _button("快速战斗", Vector2(290, 54), true)
	quick.pressed.connect(_show_quick_battle)
	left_box.add_child(quick)
	left_box.add_child(_button("局域网", Vector2(290, 54), false, "联机模块预留"))
	var back := _button("返回", Vector2(290, 54), true)
	back.pressed.connect(_show_home)
	left_box.add_child(back)

	var right := _panel(Rect2(470, 42, 1070, 796), Color("#1b2923"), Color("#657c68"), 14)
	page_layer.add_child(right)
	var right_box := _vbox(right, 26)
	right_box.add_child(_label("游戏模式", 32, Color("#e8d98e")))
	right_box.add_child(_label("战役进入战略地图，指挥军团逐日行军。快速战斗可独立配置双方兵力并进入部署。", 18, Color("#b7d892")))
	var preview := ColorRect.new()
	preview.color = Color("#263d30")
	preview.custom_minimum_size = Vector2(0, 600)
	right_box.add_child(preview)

func _show_quick_battle() -> void:
	_clear_page()
	var header := _panel(Rect2(40, 24, 1520, 64), Color("#202d27"), Color("#b99e55"), 10)
	page_layer.add_child(header)
	var header_box := _hbox(header, 18)
	header_box.add_child(_label("快速战斗", 28, Color("#e8d98e")))
	header_box.add_child(_label("配置测试军队后直接进入 B01-B05 战斗模块", 16, Color("#b7d892")))

	var enemy_panel := _panel(Rect2(40, 108, 790, 310), Color("#2b1e22"), Color("#c56c69"), 12)
	page_layer.add_child(enemy_panel)
	_build_army_editor(enemy_panel, "enemy", "敌方单位", Color("#e8a19b"))
	var player_panel := _panel(Rect2(40, 442, 790, 310), Color("#1d2936"), Color("#6f9fdb"), 12)
	page_layer.add_child(player_panel)
	_build_army_editor(player_panel, "player", "我方单位", Color("#a8c9ff"))

	var advanced := _panel(Rect2(870, 108, 690, 644), Color("#17231e"), Color("#657c68"), 12)
	page_layer.add_child(advanced)
	var advanced_box := _vbox(advanced, 16)
	advanced_box.add_child(_label("高级设置", 26, Color("#e8d98e")))
	advanced_box.add_child(_label("待定，先不做", 17, Color("#d4ddd0")))
	advanced_box.add_child(_label("预留地图、天气、阵营、AI 难度、随机种子和战斗规则入口。", 15, Color("#aebdb1")))
	var advanced_space := ColorRect.new()
	advanced_space.color = Color("#203229")
	advanced_space.custom_minimum_size = Vector2(0, 430)
	advanced_box.add_child(advanced_space)

	var bottom := _hbox(null, 14)
	bottom.position = Vector2(870, 780)
	bottom.size = Vector2(690, 70)
	page_layer.add_child(bottom)
	var begin := _button("开始", Vector2(210, 58), true)
	begin.pressed.connect(_start_quick_battle)
	bottom.add_child(begin)
	var back := _button("返回", Vector2(180, 58), true)
	back.pressed.connect(_show_mode_page)
	bottom.add_child(back)
	quick_status_label = _label("", 15, Color("#e6a64d"))
	quick_status_label.custom_minimum_size = Vector2(270, 58)
	quick_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(quick_status_label)
	_refresh_quick_counts()

func _build_army_editor(parent: PanelContainer, side: String, title: String, title_color: Color) -> void:
	var box := _vbox(parent, 12)
	box.add_child(_label(title, 24, title_color))
	var summary := _label("", 15, Color("#d4ddd0"))
	quick_summary_labels[side] = summary
	box.add_child(summary)
	for key in ["hero", "melee", "ranged"]:
		var row := _hbox(null, 10)
		row.custom_minimum_size = Vector2(0, 54)
		var definition: Dictionary = UNIT_DEFINITIONS[key]
		var name_label := _label(str(definition.label), 18, Color("#e8eadf"))
		name_label.custom_minimum_size = Vector2(0, 42)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.tooltip_text = str(definition.description)
		row.add_child(name_label)
		var minus := _button("−", Vector2(42, 42), true)
		minus.pressed.connect(func(): _adjust_army(side, key, -1))
		row.add_child(minus)
		var count_field := LineEdit.new()
		count_field.text = "0"
		count_field.custom_minimum_size = Vector2(64, 42)
		count_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_field.add_theme_font_size_override("font_size", 19)
		count_field.add_theme_color_override("font_color", title_color)
		count_field.tooltip_text = "直接输入数量，领导力不足时会自动限制到合法最大值"
		count_field.max_length = 6
		count_field.editable = key != "hero"
		count_field.text_submitted.connect(func(value: String): _commit_army_count(side, key, value))
		count_field.focus_exited.connect(func(): _commit_army_count(side, key, count_field.text))
		quick_count_labels[side + "_" + key] = count_field
		row.add_child(count_field)
		var plus := _button("+", Vector2(42, 42), true)
		plus.pressed.connect(func(): _adjust_army(side, key, 1))
		row.add_child(plus)
		box.add_child(row)

func _adjust_army(side: String, unit_key: String, delta: int) -> void:
	var current: int = int(quick_armies[side][unit_key])
	var next_value: int = current + delta
	if unit_key == "hero":
		next_value = clampi(next_value, 1, 1)
	else:
		next_value = maxi(0, next_value)
		var cost: int = int(UNIT_DEFINITIONS[unit_key].cost)
		var leadership: int = _leadership_used(side)
		if delta > 0 and leadership + cost > 150:
			quick_status_label.text = ("敌军" if side == "enemy" else "我军") + "领导力已达到 150 点"
			return
	quick_armies[side][unit_key] = next_value
	_refresh_quick_counts()

func _commit_army_count(side: String, unit_key: String, raw_value: String) -> void:
	if unit_key == "hero":
		quick_armies[side][unit_key] = 1
		_refresh_quick_counts()
		return
	var requested := maxi(0, int(raw_value.strip_edges()))
	var cost: int = int(UNIT_DEFINITIONS[unit_key].cost)
	var current := int(quick_armies[side][unit_key])
	var other_leadership := _leadership_used(side) - current * cost
	var maximum := requested if cost <= 0 else maxi(0, int(floor(float(150 - other_leadership) / float(cost))))
	var accepted := mini(requested, maximum)
	quick_armies[side][unit_key] = accepted
	if accepted != requested and quick_status_label != null:
		quick_status_label.text = ("敌军" if side == "enemy" else "我军") + "已按领导力限制为 %d 名" % accepted
	_refresh_quick_counts()

func _leadership_used(side: String) -> int:
	return int(quick_armies[side].melee) + int(quick_armies[side].ranged) * 3

func _refresh_quick_counts() -> void:
	for side in ["enemy", "player"]:
		for key in ["hero", "melee", "ranged"]:
			var label = quick_count_labels.get(side + "_" + key)
			if label != null:
				label.text = str(quick_armies[side][key])
		var leadership: int = int(quick_armies[side].melee) + int(quick_armies[side].ranged) * 3
		var total: int = int(quick_armies[side].hero) + int(quick_armies[side].melee) + int(quick_armies[side].ranged)
		var summary: Label = quick_summary_labels.get(side)
		if summary != null:
			summary.text = "共 %d 人 · 领导力 %d / 150 · 近战 %d · 远程 %d" % [total, leadership, int(quick_armies[side].melee), int(quick_armies[side].ranged)]

func _build_quick_request() -> BattleRequest:
	var request := BattleRequest.new("QUICK-%d" % Time.get_ticks_msec(), Time.get_ticks_msec())
	request.map_size = Vector2(64.0, 64.0)
	request.source = "quick_battle_setup"
	request.armies.append(_build_quick_army("player", "player", "我方旗将"))
	request.armies.append(_build_quick_army("enemy", "enemy_ai", "敌方旗将"))
	var validation := request.validate()
	if not validation.valid:
		quick_status_label.text = "配置无效\n" + "\n".join(validation.errors)
		return null
	return request

func _build_quick_army(faction: String, control_mode: String, hero_name: String) -> BattleArmyData:
	var side: Dictionary = quick_armies[faction]
	var hero := BattleHeroData.new("quick_%s_hero" % faction, hero_name, faction)
	var army := BattleArmyData.new("quick_%s_army" % faction, faction, control_mode, hero)
	for index in range(int(side.melee)):
		army.units.append(BattleUnitData.new("quick_%s_melee_%03d" % [faction, index + 1], "militia", faction))
	for index in range(int(side.ranged)):
		army.units.append(BattleUnitData.new("quick_%s_ranged_%03d" % [faction, index + 1], "ranged", faction))
	return army

func _start_quick_battle() -> void:
	var request := _build_quick_request()
	if request == null:
		return
	var battle: BattleScene = BattleSceneScript.new()
	battle.configure_battle_request(request)
	battle.return_to_menu_requested.connect(func(): _on_battle_returned(battle))
	active_battle = battle
	get_tree().root.add_child(battle)
	hide()

func _on_battle_returned(battle: BattleScene) -> void:
	if battle != null and is_instance_valid(battle):
		battle.queue_free()
	active_battle = null
	show()
	_show_mode_page()

func _panel(rect: Rect2, background: Color, border: Color, radius: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.add_theme_stylebox_override("panel", _style(background, border, radius))
	return panel

func _style(background: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	return style

func _button(text_value: String, minimum_size: Vector2, enabled: bool, _hint: String = "") -> Button:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size = minimum_size
	button.disabled = not enabled
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_color_override("font_color", Color("#e8eadf"))
	button.add_theme_color_override("font_hover_color", Color("#fff4bd"))
	button.add_theme_stylebox_override("normal", _style(Color("#2c4437"), Color("#657c68"), 8))
	button.add_theme_stylebox_override("hover", _style(Color("#486650"), Color("#b7d892"), 8))
	button.add_theme_stylebox_override("pressed", _style(Color("#223428"), Color("#e8d98e"), 8))
	button.add_theme_stylebox_override("disabled", _style(Color("#202722"), Color("#3d4b41"), 8))
	return button

func _label(text_value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _vbox(parent: Control, separation: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	return box

func _hbox(parent: Control, separation: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if parent != null:
		parent.add_child(box)
	return box
