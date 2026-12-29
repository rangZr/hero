class_name MainMenu
extends Control

const BattleSceneScript = preload("res://scripts/battle_scene.gd")

const UNIT_DEFINITIONS: Dictionary = {
	"hero": {"label": "英雄", "description": "每支参战军团配备一名英雄"},
	"melee": {"label": "近战士兵", "type_id": "militia", "description": "普通近战单位"},
	"ranged": {"label": "远程士兵", "type_id": "ranged", "description": "射程 40 米"},
}
const ARMY_NAMES := {"enemy": "敌军", "player": "我军", "ally": "友军"}

var page_layer: Control
var quick_armies: Dictionary = {}
var quick_count_labels: Dictionary = {}
var quick_summary_labels: Dictionary = {}
var quick_status_label: Label
var quick_army_scroll: ScrollContainer
var quick_ally_toggle: CheckButton
var quick_totals_label: Label
var quick_totals_breakdown: Label
var quick_balance: HBoxContainer
var _leadership_capacity := BattleHeroData.new().effective_leadership()
var active_battle: BattleScene = null
var strategy_saves := StrategySaveSystem.new()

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
		"ally": {"hero": 0, "melee": 0, "ranged": 0},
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
	quick_army_scroll = null
	quick_ally_toggle = null
	quick_totals_label = null
	quick_totals_breakdown = null
	quick_balance = null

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
	var can_resume := FileAccess.file_exists(strategy_saves.path) or strategy_saves.has_automatic()
	var resume := _button("载入存档", Vector2(330, 54), can_resume)
	resume.pressed.connect(_resume_strategy)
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

func _resume_strategy() -> void:
	if not strategy_saves.has_automatic():
		_open_strategy(true)
		return
	var panel := StrategyLoadPanel.new()
	add_child(panel)
	panel.closed.connect(func(slot: int):
		if slot >= 0:
			_open_strategy(true, slot))
	panel.open(strategy_saves)

func _open_strategy(restore: bool, slot: int = StrategySaveSystem.MANUAL) -> void:
	var map := (load("res://strategy/scenes/strategy_map.tscn") as PackedScene).instantiate()
	map.set("restore_on_start", restore)
	map.set("restore_slot", slot)
	map.set("saves", strategy_saves)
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
	var header := _panel(Rect2(40, 24, 1520, 76), Color("#202d27"), Color("#b99e55"), 10)
	page_layer.add_child(header)
	var header_box := _hbox(header, 24)
	header_box.add_child(_line("快速战斗", 28, Color("#e8d98e")))
	header_box.add_child(_line("向下滚动左侧列表配置友军  ·  点击数量可直接输入", 16, Color("#b7d892")))

	quick_army_scroll = ScrollContainer.new()
	quick_army_scroll.name = "QuickArmyList"
	quick_army_scroll.position = Vector2(40, 118)
	quick_army_scroll.size = Vector2(804, 732)
	quick_army_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	quick_army_scroll.follow_focus = true
	quick_army_scroll.scroll_vertical_custom_step = 56
	page_layer.add_child(quick_army_scroll)
	var list := _vbox(quick_army_scroll, 16)
	_build_army_editor(list, "enemy", "敌方单位", Color("#e8a19b"), Color("#2b1e22"), Color("#c56c69"))
	_build_army_editor(list, "player", "我方单位", Color("#a8c9ff"), Color("#1d2936"), Color("#6f9fdb"))
	_build_army_editor(list, "ally", "友军单位", Color("#8de3ba"), Color("#19332a"), Color("#53ae86"))

	var overview := _panel(Rect2(870, 118, 690, 278), Color("#17231e"), Color("#657c68"), 12)
	page_layer.add_child(overview)
	var box := _vbox(overview, 14)
	box.add_child(_line("参战概览", 23, Color("#e8d98e")))
	quick_totals_label = _line("", 26, Color("#e8eadf"))
	box.add_child(quick_totals_label)
	quick_balance = _hbox(box, 2)
	quick_balance.custom_minimum_size.y = 10
	var colors := {"player": BattleUnit.PLAYER_COLOR, "ally": BattleUnit.ALLY_COLOR, "enemy": BattleUnit.ENEMY_COLOR}
	for side: String in colors:
		var segment := ColorRect.new()
		segment.name = side
		segment.color = colors[side]
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		quick_balance.add_child(segment)
	quick_totals_breakdown = _line("", 16, Color("#c9d7cb"))
	box.add_child(quick_totals_breakdown)
	box.add_child(_line("友军由 AI 独立指挥，与我军共同对敌。", 16, Color("#8de3ba")))

	var advanced := _panel(Rect2(870, 414, 690, 338), Color("#17231e"), Color("#657c68"), 12)
	page_layer.add_child(advanced)
	var advanced_box := _vbox(advanced, 16)
	advanced_box.add_child(_line("高级设置", 23, Color("#e8d98e")))
	advanced_box.add_child(_line("战场    平坦草地", 18, Color("#d4ddd0")))
	advanced_box.add_child(_label("地图、天气、AI 难度与其他规则将在后续开放。", 15, Color("#aebdb1")))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	advanced_box.add_child(spacer)
	advanced_box.add_child(_line("配兵规则", 18, Color("#e8d98e")))
	advanced_box.add_child(_label("每军独立核算领导力。英雄不占点，输入超额数量时自动取当前可用的最大值。", 16, Color("#c9d7cb")))

	# Starting and leaving a battle stay accessible at every scroll position.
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
	quick_status_label = _label("", 15, Color("#e6b968"))
	quick_status_label.custom_minimum_size = Vector2(270, 58)
	quick_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(quick_status_label)
	_refresh_quick_counts()

func _line(value: String, font_size: int, color: Color) -> Label:
	var label := _label(value, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _build_army_editor(list: VBoxContainer, side: String, title: String, title_color: Color, background: Color, border: Color) -> void:
	var panel := _panel(Rect2(), background, border, 12)
	panel.name = "Army_" + side
	panel.custom_minimum_size.y = 304
	list.add_child(panel)
	var box := _vbox(panel, 12)
	var header := _hbox(box, 12)
	var heading := _line(title, 23, title_color)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	if side == "ally":
		quick_ally_toggle = CheckButton.new()
		quick_ally_toggle.name = "AllyParticipation"
		quick_ally_toggle.text = "友军参战"
		quick_ally_toggle.tooltip_text = "关闭后保留配兵数量，本场不派出友军。"
		quick_ally_toggle.toggled.connect(_set_ally_enabled)
		header.add_child(quick_ally_toggle)
	else:
		header.add_child(_line("玩家指挥" if side == "player" else "AI 指挥", 15, title_color))
	var summary := _line("", 15, Color("#d4ddd0"))
	quick_summary_labels[side] = summary
	box.add_child(summary)
	for key: String in ["hero", "melee", "ranged"]:
		var row := _hbox(box, 10)
		row.custom_minimum_size.y = 48
		var definition: Dictionary = UNIT_DEFINITIONS[key]
		var name_label := _line(definition.label, 18, Color("#e8eadf"))
		name_label.custom_minimum_size.x = 105
		name_label.tooltip_text = definition.description
		row.add_child(name_label)
		var note := _line("随军 1 名 · 不占点" if key == "hero" else "每人占 %d 点" % _unit_cost(key), 14, Color("#afc1b4"))
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(note)
		_add_count_button(row, side, key, -1)
		var field := LineEdit.new()
		field.name = side + "_" + key
		field.custom_minimum_size = Vector2(90, 42)
		field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.add_theme_font_size_override("font_size", 19)
		field.add_theme_color_override("font_color", title_color)
		field.max_length = 6
		field.editable = key != "hero"
		if field.editable:
			field.tooltip_text = "可直接输入人数，超额时自动调整到可用最大值"
			field.select_all_on_focus = true
			field.text_submitted.connect(func(value: String): _commit_army_count(side, key, value))
			field.focus_exited.connect(func():
				if field.text != str(quick_armies[side][key]):
					_commit_army_count(side, key, field.text))
		else:
			field.focus_mode = Control.FOCUS_NONE
			field.tooltip_text = definition.description
		quick_count_labels[field.name] = field
		row.add_child(field)
		_add_count_button(row, side, key, 1)

func _add_count_button(row: HBoxContainer, side: String, key: String, delta: int) -> void:
	if key == "hero":
		var gap := Control.new()
		gap.custom_minimum_size.x = 46
		row.add_child(gap)
		return
	var button := _button("+" if delta > 0 else "−", Vector2(46, 42), true)
	for state in ["normal", "hover", "pressed"]:
		var style := button.get_theme_stylebox(state)
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		style.content_margin_left = 8
		style.content_margin_right = 8
	button.pressed.connect(_adjust_army.bind(side, key, delta))
	row.add_child(button)

func _unit_cost(key: String) -> int:
	return int(BattleUnitData.KNOWN_UNIT_TYPES[UNIT_DEFINITIONS[key].type_id].leadership_cost)

func _set_ally_enabled(enabled: bool) -> void:
	# Each active army has one hero. Keep the draft when the ally sits out.
	quick_armies.ally.hero = 1 if enabled else 0
	if quick_status_label != null:
		quick_status_label.text = ""
	_refresh_quick_counts()

func _adjust_army(side: String, unit_key: String, delta: int) -> void:
	var value: int = int(quick_armies[side][unit_key]) + delta
	_commit_army_count(side, unit_key, str(value))

func _commit_army_count(side: String, unit_key: String, raw_value: String) -> void:
	var requested := maxi(0, int(raw_value.strip_edges()))
	if unit_key == "hero":
		if side == "ally":
			_set_ally_enabled(requested > 0)
		return
	var cost := _unit_cost(unit_key)
	var other_leadership := _leadership_used(side) - int(quick_armies[side][unit_key]) * cost
	var maximum := maxi(0, floori(float(_leadership_capacity - other_leadership) / cost))
	var accepted := mini(requested, maximum)
	quick_armies[side][unit_key] = accepted
	if side == "ally" and accepted > 0:
		quick_armies.ally.hero = 1
	if quick_status_label != null:
		quick_status_label.text = "%s已按领导力限制为 %d 名" % [ARMY_NAMES[side], accepted] if accepted < requested else ""
	_refresh_quick_counts()

func _leadership_used(side: String) -> int:
	return int(quick_armies[side].melee) * _unit_cost("melee") + int(quick_armies[side].ranged) * _unit_cost("ranged")

func _army_total(side: String) -> int:
	var draft: Dictionary = quick_armies[side]
	return int(draft.hero) + int(draft.melee) + int(draft.ranged) if draft.hero else 0

func _refresh_quick_counts() -> void:
	for side: String in ARMY_NAMES:
		var draft: Dictionary = quick_armies[side]
		for key: String in UNIT_DEFINITIONS:
			var field: LineEdit = quick_count_labels.get(side + "_" + key)
			if field != null:
				field.text = str(draft[key])
		var summary: Label = quick_summary_labels.get(side)
		if summary != null:
			if not draft.hero and draft.melee + draft.ranged > 0:
				summary.text = "未参战 · 已保留近战 %d、远程 %d，打开开关即可恢复" % [draft.melee, draft.ranged]
			elif not draft.hero:
				summary.text = "未参战 · 添加士兵自动配备 1 名英雄，也可打开开关单独派出英雄"
			else:
				summary.text = "共 %d 人   ·   领导力 %d / %d   ·   近战 %d   ·   远程 %d" % [_army_total(side), _leadership_used(side), _leadership_capacity, draft.melee, draft.ranged]
	if quick_ally_toggle != null:
		quick_ally_toggle.set_pressed_no_signal(quick_armies.ally.hero > 0)
	if quick_totals_label != null:
		var friendly := _army_total("player") + _army_total("ally")
		var enemies := _army_total("enemy")
		quick_totals_label.text = "我方合计 %d 人     对     敌方 %d 人" % [friendly, enemies]
		for segment: ColorRect in quick_balance.get_children():
			var count := _army_total(segment.name)
			segment.visible = count > 0
			segment.size_flags_stretch_ratio = maxf(1.0, count)
			segment.tooltip_text = "%s %d 人" % [ARMY_NAMES[segment.name], count]
		quick_totals_breakdown.text = "我军 %d 人   ·   友军 %d 人   ·   全场 %d 人" % [_army_total("player"), _army_total("ally"), friendly + enemies]

func _build_quick_request() -> BattleRequest:
	var request := BattleRequest.new("QUICK-%d" % Time.get_ticks_msec(), Time.get_ticks_msec())
	request.map_size = Vector2(64.0, 64.0)
	request.source = "quick_battle_setup"
	request.armies.append(_build_quick_army("player", "player", "我方旗将", "player"))
	request.armies.append(_build_quick_army("enemy", "enemy_ai", "敌方旗将", "enemy"))
	if quick_armies.ally.hero > 0:
		request.armies.append(_build_quick_army("ally", "ally_ai", "友军旗将", "player"))
	var validation := request.validate()
	if not validation.valid:
		quick_status_label.text = "配置无效\n" + "\n".join(validation.errors)
		return null
	return request

func _build_quick_army(side: String, control_mode: String, hero_name: String, faction: String) -> BattleArmyData:
	var draft: Dictionary = quick_armies[side]
	var hero := BattleHeroData.new("quick_%s_hero" % side, hero_name, faction)
	var army := BattleArmyData.new("quick_%s_army" % side, faction, control_mode, hero)
	for key: String in ["melee", "ranged"]:
		for index in range(int(draft[key])):
			var id := "quick_%s_%s_%03d" % [side, key, index + 1]
			army.units.append(BattleUnitData.new(id, UNIT_DEFINITIONS[key].type_id, faction))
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
