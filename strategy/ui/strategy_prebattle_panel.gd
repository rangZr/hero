class_name StrategyPrebattlePanel
extends "res://strategy/ui/strategy_battle_panel.gd"

signal back_requested
signal deploy_requested
signal save_requested
signal end_day_requested
signal auto_battle_requested

var deploy_button: Button
var back_button: Button
var cost_label: Label
var notice: Label


func open(snapshot: StrategyBattleAdapter) -> void:
	var layout := _frame()
	var header := _row(_panel(layout, INK, 20))
	_label(header, "敌军来袭" if snapshot.defending else "遭遇敌军", 30, Color.WHITE, true)
	_label(header, ("我军防守" if snapshot.defending else "主动接敌") + "     /     平坦草地", 20, LINE)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	_panel(layout, PAPER, 22).add_child(body)
	var cards := _row(body)
	_army_card(cards, "我方军团", TEAL, snapshot.player)
	var versus := _panel(cards, INK, 0)
	versus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	versus.custom_minimum_size = Vector2(54, 54)
	versus.get_theme_stylebox("panel").set_corner_radius_all(27)
	_label(versus, "对", 24, Color.WHITE).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_army_card(cards, "敌方军团", RUST, snapshot.enemy)

	var footer := _row(body)
	var ap := snapshot.attacker.ap
	var fee := StrategyEncounterSystem.BATTLE_COST
	var enough := ap >= fee
	var cost := "当前 %d 点，开战扣 %d 点，剩余 %d 点" % [ap, fee, ap - fee] if enough \
		else "当前 %d 点，开战需 %d 点，行动力不足" % [ap, fee]
	if snapshot.defending:
		cost = "防守不扣点，我军保留 %d 点，敌军开战扣 %d 点" % [snapshot.player.ap, fee]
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
	notice = _label(body, "F5 保存接敌进度     ·     部署可取消，战后自动保存" if enough \
		else "可返回地图，或结束一日后重新确认接敌。", 16, Color("#4d686a"))
	for i in choices.size():
		var button := choices[i]
		button.focus_previous = button.get_path_to(choices[i - 1])
		button.focus_next = button.get_path_to(choices[(i + 1) % choices.size()])
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next
	back_button.grab_focus()


func _army_card(parent: Control, title: String, color: Color, army: StrategyArmyData) -> void:
	var roster := army.roster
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
	_label(heading, "1 将  %d 兵" % army.ready_count(), 21, INK)
	var divider := ColorRect.new()
	divider.custom_minimum_size.y = 1
	divider.color = LINE
	rows.add_child(divider)
	_field(rows, "领军英雄", roster.hero.display_name)
	var types := StrategyBattleAdapter.composition(army.battle_roster())
	_field(rows, "兵种构成", "\n".join(types) if not types.is_empty() else "无士兵", true)
	_field(rows, "英雄生命", StrategyArmyData.hp_text(army.hero_hp(), BattleUnitData.HERO_MAX_HEALTH))
	var life := army.soldiers_hp()
	_field(rows, "士兵总生命", StrategyArmyData.hp_text(life.x, life.y))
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


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				back_requested.emit()
			KEY_F5:
				get_viewport().set_input_as_handled()
				save_requested.emit()
