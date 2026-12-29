class_name BattleUI
extends CanvasLayer

const BattleFormationScript = preload("res://scripts/battle_formations.gd")
const BattlePortraitScript = preload("res://scripts/battle_portrait.gd")

signal exit_requested
signal reenter_requested
signal main_menu_requested
signal begin_requested
signal formation_requested(formation_id: String)
signal undo_deployment_requested
signal reset_deployment_requested
signal spell_requested(spell_id: String)
signal spell_cancel_requested
signal enemy_inspection_closed

var battle_scene: Node
var root_control: Control
var overlay: BattleOverlay
var phase_label: Label
var battle_id_label: Label
var army_label: Label
var selection_label: Label
var hint_label: Label
var validation_label: Label
var enemy_panel: PanelContainer
var enemy_name_label: Label
var enemy_state_label: Label
var enemy_health_label: Label
var enemy_morale_label: Label
var enemy_health_bar: ProgressBar
var enemy_morale_bar: ProgressBar
var enemy_stats_label: Label
var minimap: BattleMinimap
var minimap_panel: PanelContainer
var exit_button: Button
var begin_button: Button
var formation_option: OptionButton
var undo_button: Button
var reset_button: Button
var command_mode_label: Label
var command_mode_buttons: Dictionary = {}
var selection_panel: PanelContainer
var selection_cards_row: HBoxContainer
var middle_selection_cards_row: HBoxContainer
var selection_summary_label: Label
var groups_panel: PanelContainer
var group_buttons: Array[Button] = []
var spell_panel: PanelContainer
var spell_button: Button
var spell_menu: VBoxContainer
var spell_header_label: Label
var spell_status_label: Label
var spell_menu_open: bool = false
var spell_targeting: bool = false
var spell_action_buttons: Dictionary = {}
var temporary_controls_panel: PanelContainer
var launch_panel: PanelContainer
var launch_message: Label
var _last_selection: Array = []
var _last_selection_signature: String = ""

func _ready() -> void:
	layer = 20
	root_control = Control.new()
	root_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_control)
	overlay = BattleOverlay.new()
	root_control.add_child(overlay)
	_build_hud()
	show_battle()

func _exit_tree() -> void:
	# CanvasLayer owns root_control.  Freeing it manually from _exit_tree while
	# selection cards are queued for deletion can detach one of their Labels and
	# leave an orphan ObjectDB instance on every quick-battle exit.  Let the
	# parent perform the normal recursive cleanup instead.
	root_control = null

func setup(scene: Node) -> void:
	battle_scene = scene
	minimap.setup(scene)
	refresh()

func _style(background: Color, border: Color = Color.TRANSPARENT, radius: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1 if border.a > 0.0 else 0)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

func _label(text_value: String, font_size: int = 16, color: Color = Color("#e8eadf")) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _button(text_value: String, min_size: Vector2 = Vector2(110, 34)) -> Button:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size = min_size
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_stylebox_override("normal", _style(Color("#34483c"), Color("#72856a"), 5))
	button.add_theme_stylebox_override("hover", _style(Color("#486650"), Color("#b7d892"), 5))
	button.add_theme_stylebox_override("pressed", _style(Color("#223428"), Color("#e4d17b"), 5))
	return button

func _build_hud() -> void:
	var title_panel := PanelContainer.new()
	title_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title_panel.offset_bottom = 54
	title_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.94), Color("#6f8a66"), 0))
	root_control.add_child(title_panel)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	title_panel.add_child(title_row)
	var title := _label("王旗之下  ·  B05 敌军与盟军 AI", 22, Color("#e8d98e"))
	title_row.add_child(title)
	phase_label = _label("部署练习", 16, Color("#b7d892"))
	title_row.add_child(phase_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(spacer)
	battle_id_label = _label("", 14, Color("#b7c2b2"))
	title_row.add_child(battle_id_label)

	var left_column := VBoxContainer.new()
	left_column.position = Vector2(18, 72)
	left_column.size.x = 302
	left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_column.add_theme_constant_override("separation", 10)
	root_control.add_child(left_column)
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size.y = 198
	left_panel.add_theme_stylebox_override("panel", _style(Color(0.08, 0.13, 0.10, 0.92), Color("#70866a")))
	left_column.add_child(left_panel)
	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_box)
	left_box.add_child(_label("参战名单", 18, Color("#e8d98e")))
	army_label = _label("", 15)
	army_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_box.add_child(army_label)
	validation_label = _label("名单校验通过 · 所有人已入场", 14, Color("#a8d28d"))
	left_box.add_child(validation_label)
	selection_label = _label("选中 0 人", 15, Color("#f0e7bc"))
	selection_label.visible = false
	# Keep the legacy summary label parented even while hidden.  Leaving this
	# dynamically created Label unattached produced one orphan on every exit.
	left_box.add_child(selection_label)
	hint_label = _label("左键选兵或查看敌军 · 右键移动或攻击\n拖框多选 · Shift 加减选 · 双击选同类\n中键平移 · 滚轮缩放 · Esc 关闭详情", 13, Color("#afbdad"))
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_box.add_child(hint_label)
	_build_enemy_panel(left_column)

	minimap_panel = PanelContainer.new()
	minimap_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap_panel.offset_left = -250
	minimap_panel.offset_top = 72
	minimap_panel.offset_right = -18
	minimap_panel.offset_bottom = 286
	minimap_panel.add_theme_stylebox_override("panel", _style(Color(0.08, 0.13, 0.10, 0.95), Color("#70866a")))
	root_control.add_child(minimap_panel)
	var mini_box := VBoxContainer.new()
	mini_box.add_theme_constant_override("separation", 4)
	minimap_panel.add_child(mini_box)
	mini_box.add_child(_label("战场小地图", 16, Color("#e8d98e")))
	minimap = BattleMinimap.new()
	minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mini_box.add_child(minimap)

	selection_panel = PanelContainer.new()
	selection_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	selection_panel.offset_left = 18
	selection_panel.offset_top = -200
	selection_panel.offset_right = 194
	selection_panel.offset_bottom = -14
	selection_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.97), Color("#70866a"), 10))
	root_control.add_child(selection_panel)
	var selection_box := VBoxContainer.new()
	selection_panel.add_child(selection_box)
	selection_cards_row = HBoxContainer.new()
	selection_cards_row.add_theme_constant_override("separation", 6)
	selection_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	selection_cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	selection_box.add_child(selection_cards_row)

	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_left = 194
	bottom_panel.offset_right = -250
	bottom_panel.offset_top = -200
	bottom_panel.offset_bottom = -14
	bottom_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.97), Color("#70866a"), 10))
	root_control.add_child(bottom_panel)
	var middle_split := HBoxContainer.new()
	middle_split.add_theme_constant_override("separation", 8)
	bottom_panel.add_child(middle_split)
	var middle_selection_panel := PanelContainer.new()
	middle_selection_panel.custom_minimum_size = Vector2(720, 170)
	middle_selection_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle_selection_panel.add_theme_stylebox_override("panel", _style(Color(0.10, 0.16, 0.12, 0.98), Color("#526a58"), 7))
	middle_split.add_child(middle_selection_panel)
	var middle_selection_box := VBoxContainer.new()
	middle_selection_box.add_theme_constant_override("separation", 4)
	middle_selection_panel.add_child(middle_selection_box)
	middle_selection_box.add_child(_label("已选单位", 15, Color("#e8d98e")))
	selection_summary_label = _label("未选择单位", 12, Color("#b7c2b2"))
	middle_selection_box.add_child(selection_summary_label)
	middle_selection_cards_row = HBoxContainer.new()
	middle_selection_cards_row.add_theme_constant_override("separation", 5)
	middle_selection_cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_selection_box.add_child(middle_selection_cards_row)
	var command_box := VBoxContainer.new()
	command_box.custom_minimum_size = Vector2(340, 0)
	command_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	command_box.add_theme_constant_override("separation", 6)
	middle_split.add_child(command_box)
	var command_header := HBoxContainer.new()
	command_header.add_theme_constant_override("separation", 10)
	command_header.add_child(_label("命令栏", 16, Color("#e8d98e")))
	command_mode_label = _label("战斗", 13, Color("#b7d892"))
	command_header.add_child(command_mode_label)
	var command_hint := _label("选择命令后右键下达", 12, Color("#8fa394"))
	command_header.add_child(command_hint)
	command_box.add_child(command_header)
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 5)
	command_box.add_child(bottom_row)
	for mode_info in [["battle", "战斗"], ["patrol", "巡逻"], ["hold", "固守"]]:
		var mode_button := _button(str(mode_info[1]), Vector2(66, 32))
		mode_button.toggle_mode = true
		mode_button.tooltip_text = "切换" + str(mode_info[1]) + "命令"
		mode_button.pressed.connect(_on_command_mode_pressed.bind(str(mode_info[0])))
		command_mode_buttons[str(mode_info[0])] = mode_button
		bottom_row.add_child(mode_button)

	temporary_controls_panel = PanelContainer.new()
	temporary_controls_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	temporary_controls_panel.offset_left = 194
	temporary_controls_panel.offset_right = -250
	temporary_controls_panel.offset_top = -238
	temporary_controls_panel.offset_bottom = -204
	temporary_controls_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.94), Color("#526a58"), 6))
	root_control.add_child(temporary_controls_panel)
	var temporary_row := HBoxContainer.new()
	temporary_row.alignment = BoxContainer.ALIGNMENT_END
	temporary_row.add_theme_constant_override("separation", 6)
	temporary_controls_panel.add_child(temporary_row)
	temporary_row.add_child(_label("临时测试控制", 12, Color("#8fa394")))
	var temporary_spacer := Control.new()
	temporary_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	temporary_row.add_child(temporary_spacer)
	begin_button = _button("开始战斗", Vector2(92, 28))
	begin_button.pressed.connect(func(): begin_requested.emit())
	temporary_row.add_child(begin_button)
	exit_button = _button("退出训练", Vector2(92, 28))
	exit_button.pressed.connect(func(): exit_requested.emit())
	temporary_row.add_child(exit_button)

	spell_panel = PanelContainer.new()
	spell_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	spell_panel.offset_left = -232
	spell_panel.offset_top = -108
	spell_panel.offset_right = -18
	spell_panel.offset_bottom = -14
	spell_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.97), Color("#70866a"), 10))
	root_control.add_child(spell_panel)
	var spell_box := VBoxContainer.new()
	spell_box.alignment = BoxContainer.ALIGNMENT_END
	spell_box.add_theme_constant_override("separation", 6)
	spell_panel.add_child(spell_box)
	spell_header_label = _label("法术栏", 15, Color("#e8d98e"))
	spell_box.add_child(spell_header_label)
	spell_status_label = _label("军势 35 · 点击法术", 12, Color("#b7d892"))
	spell_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	spell_box.add_child(spell_status_label)
	spell_menu = VBoxContainer.new()
	spell_menu.add_theme_constant_override("separation", 3)
	spell_menu.visible = false
	spell_box.add_child(spell_menu)
	spell_button = _button("法术", Vector2(180, 76))
	spell_button.add_theme_font_size_override("font_size", 18)
	spell_button.add_theme_stylebox_override("normal", _style(Color("#34483c"), Color("#b99e55"), 38))
	spell_button.add_theme_stylebox_override("hover", _style(Color("#486650"), Color("#e8d98e"), 38))
	spell_button.add_theme_stylebox_override("pressed", _style(Color("#223428"), Color("#f0d77a"), 38))
	spell_button.tooltip_text = "展开法术选择"
	spell_button.pressed.connect(_toggle_spell_menu)
	spell_box.add_child(spell_button)
	for spell_info in [["rally", "重整旗鼓 · 30"], ["haste", "传令疾行 · 35"]]:
		var action_button := _button(str(spell_info[1]), Vector2(180, 44))
		action_button.add_theme_font_size_override("font_size", 13)
		action_button.pressed.connect(_on_spell_action_pressed.bind(str(spell_info[0])))
		spell_action_buttons[str(spell_info[0])] = action_button
		spell_menu.add_child(action_button)
	var empty_slot := _button("法术空位", Vector2(180, 44))
	empty_slot.add_theme_font_size_override("font_size", 13)
	empty_slot.disabled = true
	spell_menu.add_child(empty_slot)

	launch_panel = PanelContainer.new()
	launch_panel.set_anchors_preset(Control.PRESET_CENTER)
	launch_panel.offset_left = -250
	launch_panel.offset_top = -145
	launch_panel.offset_right = 250
	launch_panel.offset_bottom = 145
	launch_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.11, 0.09, 0.98), Color("#b99e55"), 12))
	root_control.add_child(launch_panel)
	var launch_box := VBoxContainer.new()
	launch_box.alignment = BoxContainer.ALIGNMENT_CENTER
	launch_box.add_theme_constant_override("separation", 12)
	launch_panel.add_child(launch_box)
	launch_box.add_child(_label("战斗练习已退出", 24, Color("#e8d98e")))
	launch_message = _label("", 16, Color("#d4ddd0"))
	launch_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	launch_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	launch_box.add_child(launch_message)
	var reenter := _button("用原名单重新进入", Vector2(220, 42))
	reenter.pressed.connect(func(): reenter_requested.emit())
	launch_box.add_child(reenter)
	var main_menu := _button("返回主菜单", Vector2(220, 42))
	main_menu.pressed.connect(func(): main_menu_requested.emit())
	launch_box.add_child(main_menu)
	launch_panel.visible = false

func _build_enemy_panel(parent: Control) -> void:
	enemy_panel = PanelContainer.new()
	enemy_panel.name = "EnemyInspection"
	enemy_panel.add_theme_stylebox_override("panel", _style(Color("#1e2420f7"), Color("#bb7061")))
	enemy_panel.hide()
	parent.add_child(enemy_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	enemy_panel.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	header.add_child(_label("敌军", 15, Color("#ff9f90")))
	enemy_name_label = _label("", 17, Color("#f3e5bf"))
	enemy_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(enemy_name_label)
	enemy_state_label = _label("", 14)
	header.add_child(enemy_state_label)
	var close := Button.new()
	close.name = "CloseInspection"
	close.text = "×"
	close.flat = true
	close.custom_minimum_size = Vector2(24, 24)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "关闭敌军详情（Esc）"
	close.pressed.connect(func(): enemy_inspection_closed.emit())
	header.add_child(close)
	enemy_health_label = _label("", 14)
	enemy_health_bar = _add_enemy_meter(box, "生命", enemy_health_label, Color("#85cd8a"))
	enemy_morale_label = _label("", 14)
	enemy_morale_bar = _add_enemy_meter(box, "士气", enemy_morale_label, Color("#e9c568"))
	enemy_stats_label = _label("", 13, Color("#c1ccbe"))
	box.add_child(enemy_stats_label)

func _add_enemy_meter(box: VBoxContainer, title: String, value: Label, color: Color) -> ProgressBar:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	row.add_child(_label(title, 14, color))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.step = 0.0
	bar.custom_minimum_size.y = 8
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for part in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color if part == "fill" else Color("#0e1512")
		style.set_corner_radius_all(4)
		bar.add_theme_stylebox_override(part, style)
	row.add_child(bar)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size.x = 88
	row.add_child(value)
	return bar

func set_enemy_marker(center: Vector2, pixels_per_meter: float, is_hero: bool, health_ratio: float, morale_ratio: float) -> void:
	var radius := maxf(4.5, pixels_per_meter * (0.54 if is_hero else 0.45))
	overlay.set_enemy_marker(center, radius, health_ratio, morale_ratio)

func hide_enemy_inspection() -> void:
	enemy_panel.hide()
	overlay.set_enemy_marker(Vector2.INF)

func refresh_enemy_inspection() -> void:
	var info: Dictionary = battle_scene.get_inspected_enemy_snapshot()
	if info.is_empty():
		hide_enemy_inspection()
		return
	enemy_name_label.text = info.display_name if info.display_name == info.role else "%s · %s" % [info.display_name, info.role]
	enemy_name_label.tooltip_text = enemy_name_label.text
	enemy_state_label.text = ("被围 · " if info.surrounded else "") + str(info.state)
	var state_color := Color("#b7d892") if info.state == "稳定" else Color("#f0c270")
	if info.surrounded or info.state == "溃逃":
		state_color = Color("#ff9f90")
	enemy_state_label.add_theme_color_override("font_color", state_color)
	enemy_health_bar.max_value = info.max_health
	enemy_health_bar.value = info.health
	enemy_morale_bar.value = info.morale
	enemy_health_label.text = "%s / %s" % [_stat_text(info.health), _stat_text(info.max_health)]
	enemy_morale_label.text = "%s / 100" % _stat_text(info.morale)
	enemy_stats_label.text = "伤害 %s  ·  %s %s 米  ·  间隔 %s 秒" % [
		_stat_text(info.attack_damage), "射程" if info.is_ranged else "近战距离",
		_stat_text(info.attack_range), _stat_text(info.attack_interval)]
	enemy_panel.show()

func _stat_text(value: float) -> String:
	if value > 0.0 and value < 0.05:
		return "<0.1"
	return String.num(value, 1).trim_suffix(".0")

func refresh() -> void:
	if battle_scene == null or battle_scene.current_request == null:
		return
	var request: BattleRequest = battle_scene.current_request
	battle_id_label.text = "会战 %s" % request.battle_id
	var lines: Array[String] = []
	for report in request.leadership_report():
		var army_label_text: String = {"player": "我军", "ally_ai": "友军 · AI", "enemy_ai": "敌军"}.get(report.control_mode, report.faction_id)
		lines.append("%s  %d 兵 + %d 将\n领导力 %d / %d 点" % [army_label_text, report.soldiers, report.hero_count, report.used, report.capacity])
	army_label.text = "\n".join(lines)
	if enemy_panel.visible:
		refresh_enemy_inspection()
	var selected_count: int = battle_scene.get_selected_count()
	selection_label.text = "选中 %d 人" % selected_count
	if selected_count > 0:
		selection_label.text += "\n" + battle_scene.get_selected_breakdown()
		if not battle_scene.deployment_mode:
			selection_label.text += "\n" + battle_scene.get_selected_combat_summary()
	var selected_units: Array = battle_scene.get_selected_units_snapshot()
	var selection_ids: Array[String] = []
	for unit in selected_units:
		selection_ids.append(unit.data.unit_id)
	var selection_signature := ",".join(selection_ids)
	if selection_signature != _last_selection_signature:
		_last_selection_signature = selection_signature
		_rebuild_selection_cards(selected_units)
	if selected_count <= 0:
		selection_summary_label.text = "未选择单位"
	else:
		selection_summary_label.text = "%s\n%s" % [battle_scene.get_selected_breakdown(), battle_scene.get_selected_combat_summary() if not battle_scene.deployment_mode else "可下达移动和阵型命令"]
	_update_command_mode_buttons()
	_update_spell_status()
	minimap.queue_redraw()

func show_battle() -> void:
	launch_panel.visible = false
	_last_selection_signature = ""
	begin_button.disabled = false
	_set_spell_menu_open(false)
	_update_command_mode_buttons()
	for child in root_control.get_children():
		if child != launch_panel:
			child.visible = true
	overlay.visible = true

func show_exit(reason: String) -> void:
	launch_message.text = reason + "\n原始名单未修改，场上人员与选择已清除。"
	launch_panel.visible = true
	for child in root_control.get_children():
		if child != launch_panel:
			child.visible = false
	overlay.visible = false

func set_phase(text_value: String) -> void:
	phase_label.text = text_value

func _toggle_spell_menu() -> void:
	_set_spell_menu_open(not spell_menu_open)
	if spell_menu_open:
		_update_spell_status()

func _set_spell_menu_open(opened: bool) -> void:
	spell_menu_open = opened
	if spell_menu != null:
		spell_menu.visible = opened
	if spell_panel != null:
		var expanded_height := 340.0
		var collapsed_height := 108.0
		if spell_header_label != null:
			spell_header_label.visible = opened
		if spell_status_label != null:
			spell_status_label.visible = opened
		if opened:
			# Keep the expanded spell column below the minimap. The bottom edge
			# stays fixed while the top edge is clamped to the minimap's bottom.
			var minimum_top := 300.0
			var minimum_top_offset := minimum_top - root_control.size.y
			spell_panel.offset_top = maxf(-expanded_height, minimum_top_offset)
		else:
			spell_panel.offset_top = -collapsed_height

func _on_spell_action_pressed(spell_id: String) -> void:
	_set_spell_menu_open(false)
	spell_requested.emit(spell_id)

func set_spell_targeting(spell_id: String, spirit: float) -> void:
	spell_targeting = true
	_set_spell_menu_open(false)
	var display_name := str({"rally": "重整旗鼓", "haste": "传令疾行"}.get(spell_id, spell_id))
	spell_status_label.text = "%s · 左键选择位置 · 右键取消" % display_name
	spell_status_label.add_theme_color_override("font_color", Color("#f0d77a"))
	set_phase("请左键选择%s施法位置" % display_name)

func show_spell_result(message: String, success: bool) -> void:
	spell_targeting = false
	spell_status_label.text = message
	spell_status_label.add_theme_color_override("font_color", Color("#a8d28d") if success else Color("#e6a64d"))
	set_phase(message)
	_update_spell_status(false)

func _update_spell_status(reset_message: bool = true) -> void:
	if spell_status_label == null or battle_scene == null or battle_scene.spell_system == null:
		return
	if spell_targeting:
		return
	var faction_id: String = battle_scene.get_spell_faction()
	var spirit: float = battle_scene.spell_system.get_battle_spirit(faction_id)
	if reset_message:
		spell_status_label.text = "军势 %.0f" % spirit
	spell_status_label.add_theme_color_override("font_color", Color("#b7d892"))
	for spell_id in spell_action_buttons.keys():
		var cooldown: float = battle_scene.spell_system.get_cooldown(spell_id, faction_id)
		var info: Dictionary = battle_scene.spell_system.get_spell_info(spell_id)
		var button: Button = spell_action_buttons[spell_id]
		if cooldown > 0.0:
			button.text = "%s · %.0f秒" % [str(info.display_name), cooldown]
		else:
			button.text = "%s · %.0f" % [str(info.display_name), float(info.cost)]
		button.disabled = battle_scene.deployment_mode or cooldown > 0.0 or spirit + 0.001 < float(info.cost)

func set_battle_started() -> void:
	begin_button.disabled = true
	_set_spell_menu_open(false)

func show_battle_result(result: BattleResult) -> void:
	if result == null:
		return
	var outcome_text: String = str({
		"player_victory": "我军胜利",
		"enemy_victory": "敌军胜利",
		"draw": "战斗平局",
	}.get(result.outcome, result.outcome))
	refresh()
	validation_label.text = "%s · 幸存 %d · 倒地 %d · 溃逃 %d" % [outcome_text, result.surviving_ids.size(), result.fallen_ids.size(), result.routed_ids.size()]
	validation_label.add_theme_color_override("font_color", Color("#e8d98e"))
	selection_summary_label.text = "战斗结束\n%s" % outcome_text

func set_drag_rect(start_pos: Vector2, end_pos: Vector2, visible_rect: bool) -> void:
	overlay.set_drag_rect(start_pos, end_pos, visible_rect)

func _on_select_all() -> void:
	if battle_scene != null:
		battle_scene.select_all_player_units()

func _on_clear_selection() -> void:
	if battle_scene != null:
		battle_scene.clear_selection()

func _on_formation_selected(index: int) -> void:
	if index <= 0 or index > BattleFormationScript.PRESETS.size():
		return
	formation_requested.emit(BattleFormationScript.PRESETS[index - 1])

func _on_command_mode_pressed(mode: String) -> void:
	if battle_scene != null:
		battle_scene.set_command_mode(mode)

func _on_group_button_pressed(number: int) -> void:
	if battle_scene != null:
		battle_scene.recall_group(number)
		set_phase("已召回编队 %d · %d 人" % [number, battle_scene.get_selected_count()])

func _update_group_buttons() -> void:
	if battle_scene == null:
		return
	var group_info: Array[Dictionary] = battle_scene.get_control_group_info()
	for index in range(mini(group_buttons.size(), group_info.size())):
		var info: Dictionary = group_info[index]
		var number: int = int(info.number)
		var count: int = int(info.count)
		group_buttons[index].text = "%d · %d人" % [number, count]
		group_buttons[index].tooltip_text = "编队 %d · %d 人 · 点击召回" % [number, count]

func _update_command_mode_buttons() -> void:
	if battle_scene == null:
		return
	var mode: String = battle_scene.get_command_mode()
	var names := {"battle": "战斗", "patrol": "巡逻", "hold": "固守"}
	command_mode_label.text = str(names.get(mode, "战斗"))
	for key in command_mode_buttons.keys():
		var button: Button = command_mode_buttons[key]
		button.button_pressed = key == mode

func _rebuild_selection_cards(selected_units: Array) -> void:
	for child in selection_cards_row.get_children():
		child.queue_free()
	for child in middle_selection_cards_row.get_children():
		child.queue_free()
	if selected_units.is_empty():
		return
	var grouped: Dictionary = {}
	for unit in selected_units:
		var key: String = "hero" if unit.data.is_hero else str(unit.data.unit_type_id)
		var group: Array = grouped.get(key, [])
		group.append(unit)
		grouped[key] = group
	var keys: Array = grouped.keys()
	keys.sort_custom(func(a, b):
		if a == "hero":
			return true
		if b == "hero":
			return false
		return str(a) < str(b)
	)
	var avatar_unit: BattleUnit = selected_units[0]
	for unit in selected_units:
		if unit.data.is_hero:
			avatar_unit = unit
			break
	var avatar = BattlePortraitScript.new()
	avatar.custom_minimum_size = Vector2(72, 72)
	avatar.setup(avatar_unit, selected_units.size())
	selection_cards_row.add_child(avatar)
	for key in keys:
		var group: Array = grouped[key]
		var representative: BattleUnit = group[0]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(124, 150)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.tooltip_text = "点击单选%s" % ("英雄" if representative.data.is_hero else representative.data.display_name)
		card.gui_input.connect(_on_selection_card_input.bind(str(key)))
		card.add_theme_stylebox_override("panel", _style(Color(0.12, 0.18, 0.14, 0.96), Color("#526a58"), 6))
		var card_box := VBoxContainer.new()
		card_box.alignment = BoxContainer.ALIGNMENT_CENTER
		card_box.add_theme_constant_override("separation", 2)
		card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(card_box)
		var portrait = BattlePortraitScript.new()
		portrait.custom_minimum_size = Vector2(82, 82)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.setup(representative, group.size())
		card_box.add_child(portrait)
		var display_name := "英雄" if representative.data.is_hero else representative.data.display_name
		var name_label := _label(display_name, 13, Color("#e8eadf"))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_box.add_child(name_label)
		var count_label := _label("× %d 人" % group.size(), 14, Color("#f0e7bc"))
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_box.add_child(count_label)
		middle_selection_cards_row.add_child(card)

func _on_selection_card_input(event: InputEvent, unit_type_id: String) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if battle_scene == null or not battle_scene.has_method("select_player_units_by_type"):
		return
	battle_scene.select_player_units_by_type(unit_type_id)
	get_viewport().set_input_as_handled()

