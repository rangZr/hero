class_name StrategyPrebattlePanel
extends CanvasLayer

signal back_requested
signal deploy_requested
signal save_requested
signal end_day_requested
signal auto_battle_requested

const INK := Color("#193745")
const TEAL := Color("#116862")
const RUST := Color("#b24028")
const PAPER := Color("#f1f5f3")
const LINE := Color("#ccdad6")

var deploy_button: Button
var back_button: Button
var cost_label: Label
var notice: Label


func open(snapshot: StrategyBattleAdapter) -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var shade := ColorRect.new()
	shade.color = Color("#07191fc0")
	shade.mouse_force_pass_scroll_events = false
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := _panel(center, PAPER, 0)
	frame.custom_minimum_size.x = 1080
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 0)
	frame.add_child(layout)
	var header := _row(_panel(layout, INK, 20))
	_label(header, "遭遇敌军", 30, Color.WHITE, true)
	_label(header, "主动接敌     /     平坦草地", 20, LINE)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	_panel(layout, PAPER, 22).add_child(body)
	var cards := _row(body)
	_army_card(cards, "我方军团", TEAL, snapshot.attacker.roster)
	var versus := _panel(cards, INK, 0)
	versus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	versus.custom_minimum_size = Vector2(54, 54)
	versus.get_theme_stylebox("panel").set_corner_radius_all(27)
	_label(versus, "对", 24, Color.WHITE).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_army_card(cards, "敌方军团", RUST, snapshot.defender.roster)

	var footer := _row(body)
	var ap := snapshot.attacker.ap
	var fee := StrategyEncounterSystem.BATTLE_COST
	var enough := ap >= fee
	var cost := "当前 %d 点，开战扣 %d 点，剩余 %d 点" % [ap, fee, ap - fee] if enough \
		else "当前 %d 点，开战需 %d 点，行动力不足" % [ap, fee]
	cost_label = _label(footer, cost, 21, INK if enough else RUST, true)
	var choices: Array[Button] = []
	if enough:
		var auto := _button(footer, "自动战斗")
		auto.disabled = true
		auto.tooltip_text = "暂未开放"
		auto.pressed.connect(auto_battle_requested.emit)
	else:
		var next_day := _button(footer, "结束一日")
		next_day.pressed.connect(end_day_requested.emit)
		choices.append(next_day)
	back_button = _button(footer, "返回地图")
	back_button.pressed.connect(back_requested.emit)
	choices.append(back_button)
	deploy_button = _button(footer, "进入部署", true)
	deploy_button.disabled = not enough
	deploy_button.pressed.connect(deploy_requested.emit)
	if enough:
		choices.append(deploy_button)
	notice = _label(body, "F5 保存接敌进度     ·     部署可取消，开战后本阶段仅可查看战果" if enough \
		else "可返回地图，或结束一日后重新确认接敌。", 16, Color("#4d686a"))
	for i in choices.size():
		var button := choices[i]
		button.focus_previous = button.get_path_to(choices[i - 1])
		button.focus_next = button.get_path_to(choices[(i + 1) % choices.size()])
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next
	back_button.grab_focus()


func _army_card(parent: Control, title: String, color: Color, roster: BattleArmyData) -> void:
	var box := _panel(parent, Color.WHITE, 20, LINE)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	box.add_child(rows)
	var heading := _row(rows)
	var flag := Control.new()
	flag.custom_minimum_size = Vector2(23, 28)
	flag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(flag)
	var cloth := Polygon2D.new()
	cloth.polygon = PackedVector2Array([Vector2.ZERO, Vector2(23, 0), Vector2(23, 28), Vector2(11.5, 22), Vector2(0, 28)])
	cloth.color = color
	flag.add_child(cloth)
	_label(heading, title, 24, color, true)
	_label(heading, "1 将  %d 兵" % roster.soldier_count(), 21, INK)
	var divider := ColorRect.new()
	divider.custom_minimum_size.y = 1
	divider.color = LINE
	rows.add_child(divider)
	_field(rows, "领军英雄", roster.hero.display_name)
	var types := StrategyBattleAdapter.composition(roster)
	_field(rows, "兵种构成", "\n".join(types) if not types.is_empty() else "无士兵", true)
	_field(rows, "领导力占用", "%d / %d 点" % [roster.leadership_used(), roster.hero.effective_leadership()])


func _field(parent: Control, key: String, value: String, stretch := false) -> void:
	var row := _row(parent)
	if stretch:
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_label(row, key, 19, Color("#526e70")).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var data := _label(row, value, 20, INK, true)
	data.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	data.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	data.clip_text = true
	data.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	data.tooltip_text = value


func _panel(parent: Control, color: Color, padding: int, border := Color.TRANSPARENT) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _style(color, border, padding))
	parent.add_child(box)
	return box


func _style(bg: Color, border: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1 if border.a > 0 else 0)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(padding)
	return style


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	return row


func _label(parent: Control, caption: String, size: int, color: Color, expand := false) -> Label:
	var label := Label.new()
	label.text = caption
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(row: Control, text: String, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(190 if primary else 142, 50)
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_stylebox_override("normal", _style(TEAL if primary else PAPER, TEAL, 8))
	button.add_theme_stylebox_override("hover", _style(Color("#217f77"), TEAL, 8))
	button.add_theme_stylebox_override("pressed", _style(INK, INK, 8))
	button.add_theme_stylebox_override("disabled", _style(Color("#e4eae8"), LINE, 8))
	button.add_theme_color_override("font_color", Color.WHITE if primary else TEAL)
	button.add_theme_color_override("font_focus_color", Color.WHITE if primary else TEAL)
	button.add_theme_color_override("font_disabled_color", Color("#667c78"))
	row.add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				back_requested.emit()
			KEY_F5:
				get_viewport().set_input_as_handled()
				save_requested.emit()
