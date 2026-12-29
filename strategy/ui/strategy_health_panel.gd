class_name StrategyHealthPanel
extends "res://strategy/ui/strategy_battle_panel.gd"

signal closed

var details: Tree


func open(army: StrategyArmyData) -> void:
	var layout := _frame(1080)
	var header := _row(_panel(layout, INK, 20))
	_label(header, "军团详情", 28, Color.WHITE, true)
	_label(header, "1 将   %d 兵      领导力  %d / %d" % [army.ready_count(),
		army.roster.leadership_used(), army.roster.hero.effective_leadership()], 20, LINE)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	_panel(layout, PAPER, 22).add_child(body)
	_label(body, "每日回复自身最大生命的 %d%%。所有存活人员均可出战。阵亡人员不再补充。" % \
		roundi(100 * StrategyArmyData.DAILY_HEAL_RATIO), 19, INK)
	details = Tree.new()
	details.columns = 5
	details.hide_root = true
	details.select_mode = Tree.SELECT_ROW
	details.column_titles_visible = true
	details.custom_minimum_size.y = 392
	details.add_theme_font_size_override("font_size", 17)
	details.add_theme_stylebox_override("panel", _style(INK, LINE, 8))
	for i in 5:
		details.set_column_title(i, ["人员编号", "英雄与兵种", "当前生命 / 上限", "明日回复", "明日生命"][i])
		details.set_column_expand_ratio(i, [5, 3, 3, 2, 2][i])
	body.add_child(details)
	var root := details.create_item()
	var hero := army.roster.hero
	_member(root, hero.hero_id, hero.display_name, army.hero_hp(), BattleUnitData.HERO_MAX_HEALTH)
	for soldier in army.roster.units:
		_member(root, soldier.unit_id, soldier.display_name if soldier.display_name != soldier.unit_id \
			else BattleUnitData.KNOWN_UNIT_TYPES[soldier.unit_type_id].display_name,
			army.health.get(soldier.unit_id, soldier.max_health), soldier.max_health)
	var footer := _row(body)
	_label(footer, "未满血人数（含英雄）  %d" % army.health.size(), 18, TEAL, true)
	var back := _button(footer, "返回地图", true)
	back.pressed.connect(closed.emit)
	back.grab_focus()


func _member(root: TreeItem, id: String, kind: String, hp: float, limit: float) -> void:
	var row := details.create_item(root)
	var healed := StrategyArmyData.health_after(hp, limit)
	row.set_text(0, id)
	row.set_tooltip_text(0, id)
	row.set_text(1, kind)
	row.set_text(2, StrategyArmyData.hp_text(hp, limit))
	row.set_text(3, "+" + StrategyArmyData.life_number(healed - hp) if healed > hp else "已满")
	row.set_text(4, StrategyArmyData.life_number(healed))
	if hp < limit:
		row.set_custom_color(2, Color("#ffdf8b"))
		row.set_custom_color(3, Color("#93e1c3"))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		closed.emit()
