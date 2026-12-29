class_name StrategySettlementPanel
extends "res://strategy/ui/strategy_battle_panel.gd"

signal closed
signal retry_requested
signal abandon_requested

const TITLES := {"player_victory": "战斗胜利", "enemy_victory": "战斗失败", "draw": "战斗平局"}
const METRICS := {"deployed": "出战士兵", "surviving": "仍在场", "fallen": "倒下", "evacuated": "撤离", "routed": "溃逃"}
const STATES := {"surviving": "仍在场", "fallen": "倒下", "evacuated": "撤离", "routed": "溃逃",
	"reserve": "未出战", "active": "仍在场", "scattered": "撤离"}
const HERO_FATES := {"active": "存活", "fallen": "阵亡",
	"routed": "溃逃归队", "scattered": "撤离归队"}
const ACTIONS := {"advance": "前进至", "hold": "留在", "retreat": "撤退至", "trapped": "受困于",
	"draw": "原地停留于", "disband": "解散于"}

var title: Label
var record_label: Label
var player_button: Button
var enemy_button: Button
var details_button: Button
var details: Tree
var metrics: Dictionary = {}
var hero: Label
var losses: Label
var roster: Label
var location: Label
var _older: Button
var _newer: Button
var _history: StrategyBattleHistory
var _index: int
var _report: Dictionary
var _player := true


func open(history: StrategyBattleHistory, reviewing: bool) -> void:
	_history = history
	_index = history.count() - 1
	var layout := _frame(1140)
	var header := _row(_panel(layout, INK, 18))
	title = _label(header, "", 30, Color.WHITE, true)
	record_label = _label(header, "", 18, LINE)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	_panel(layout, PAPER, 22).add_child(body)
	var sides := _row(body)
	player_button = _button(sides, "我方军团")
	player_button.pressed.connect(_show_army.bind(true))
	enemy_button = _button(sides, "敌方军团")
	enemy_button.pressed.connect(_show_army.bind(false))
	hero = _label(sides, "", 20, INK, true)
	hero.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.clip_text = true
	hero.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var stats := _row(_panel(body, Color.WHITE, 14, LINE))
	for key in METRICS:
		if not metrics.is_empty():
			var rule := ColorRect.new()
			rule.color = LINE
			rule.custom_minimum_size.x = 1
			stats.add_child(rule)
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(column)
		_label(column, METRICS[key], 19, Color("#4f696c")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var value := _label(column, "", 31, TEAL if key in ["deployed", "surviving"] else INK)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		metrics[key] = value
	losses = _line(body, "战后裁定", INK)
	roster = _line(body, "返回地图", TEAL)
	details = Tree.new()
	details.columns = 5
	details.hide_root = true
	details.select_mode = Tree.SELECT_ROW
	details.column_titles_visible = true
	details.custom_minimum_size.y = 254
	details.add_theme_font_size_override("font_size", 17)
	details.add_theme_stylebox_override("panel", _style(INK, LINE, 8))
	for i in 5:
		details.set_column_title(i, ["人员编号", "身份与兵种", "战场记录", "战前 → 战后生命", "战后去向"][i])
		details.set_column_expand_ratio(i, [5, 3, 2, 3, 3][i])
	body.add_child(details)
	details.hide()
	var footer := _row(body)
	location = _label(footer, "", 20, INK, true)
	details_button = _button(footer, "查看明细")
	details_button.pressed.connect(_toggle_details)
	var back := _button(footer, "返回地图", true)
	back.pressed.connect(closed.emit)
	var status := _row(body)
	var caption := "历史战报，复看不改变地图进度" if reviewing else "已保存战后进度，手动档与周档保持不变"
	_label(status, caption, 16, Color("#526e70"), true)
	if reviewing and history.count() > 1:
		_older = _button(status, "上一场")
		_newer = _button(status, "下一场")
		_older.pressed.connect(_browse.bind(-1))
		_newer.pressed.connect(_browse.bind(1))
	_browse(0)
	back.grab_focus()


func _line(parent: Control, caption: String, color: Color) -> Label:
	var row := _row(parent)
	_label(row, caption, 20, Color("#526e70")).custom_minimum_size.x = 134
	return _label(row, "", 20, color, true)


func _browse(offset: int) -> void:
	_index = clampi(_index + offset, 0, _history.count() - 1)
	_report = _history.at(_index)
	title.text = TITLES[_report.outcome]
	var mode := "我军防守" if _report.get("attacker_id") == _report.enemy.army_id else "我军进攻"
	if not _report.has("rules"):
		mode = "旧版战报"
	record_label.text = "第 %d 日     /     第 %d 场     /     %s" % [_report.day, _index + 1, mode]
	record_label.tooltip_text = _report.battle_id
	if _older != null:
		_older.disabled = _index == 0
		_newer.disabled = _index == _history.count() - 1
	player_button.text = "我方军团  ·  %d 人" % (StrategyBattleHistory.tally(_report.player).deployed + 1)
	enemy_button.text = "敌方军团  ·  %d 人" % (StrategyBattleHistory.tally(_report.enemy).deployed + 1)
	_show_army(_player)


func _show_army(player: bool) -> void:
	_player = player
	_style_side(player_button, TEAL, player)
	_style_side(enemy_button, RUST, not player)
	var side: Dictionary = _report.player if player else _report.enemy
	var stats := StrategyBattleHistory.tally(side)
	for key in metrics:
		metrics[key].text = str(stats[key])
	hero.text = "英雄  %s   ·   %s" % [side.hero_name, _hero_fate(side)]
	if side.has("hero_hp"):
		hero.text += "   " + StrategyArmyData.hp_text(side.hero_hp, BattleUnitData.HERO_MAX_HEALTH)
	hero.tooltip_text = "%s   %s" % [side.hero_name, side.hero_id]
	losses.text = "阵亡 %d 人，撤离归队 %d 人，溃逃归队 %d 人" % [stats.dead, stats.evacuated, stats.routed]
	roster.text = "在编 %d 兵，领导力占用 %d / %d 点" % [stats.enrolled, stats.used, side.capacity]
	if side.action == "disband":
		losses.text = "士兵阵亡 %d 人，幸存 %d 人随军团解散离队" % [stats.dead, stats.dismissed]
		roster.text = "领军英雄阵亡，军团已解散"
	elif _report.has("rules"):
		roster.text += "，存活人员保留战后生命值"
	else:
		losses.text += "，旧制留队 %d 人" % (stats.wounded + stats.reserve)
	location.text = "%s%s (%d, %d)" % ["我军" if player else "敌军", ACTIONS[side.action], side.after[0], side.after[1]]
	if player and side.action != "disband":
		location.text += "    " + ("当日行动结束" if _report.outcome == "enemy_victory" else "战后余 %d 点" % side.ap)
	if player and _report.enemy.action == "disband":
		location.text += "    敌军已解散"
	elif _report.outcome == "draw" and side.action != "disband":
		location.text += "    当日不可再战"
	elif _report.enemy.action == "trapped" and player:
		location.text += "    敌军受困"
	if details.visible:
		_fill_details(side)


func _style_side(button: Button, color: Color, current: bool) -> void:
	button.add_theme_stylebox_override("normal", _style(color if current else PAPER, color, 12))
	button.add_theme_color_override("font_color", Color.WHITE if current else color)
	button.add_theme_color_override("font_focus_color", Color.WHITE if current else color)


func _toggle_details() -> void:
	details.visible = not details.visible
	details_button.text = "收起明细" if details.visible else "查看明细"
	if details.visible:
		_fill_details(_report.player if _player else _report.enemy)


func _fill_details(side: Dictionary) -> void:
	details.clear()
	var root := details.create_item()
	_person(root, side.hero_id, "英雄 · " + side.hero_name, side.hero_state, _hero_fate(side),
		side.get("hero_start_hp"), side.get("hero_hp"))
	for person in side.people:
		var fate := "仍可出战"
		if person.fate == "dead":
			fate = "阵亡"
		elif person.fate == "dismissed":
			fate = "归队后解散" if person.state in ["routed", "evacuated"] else "解散离队"
		elif person.fate == "wounded":
			fate = "旧制留队"
		elif person.state in ["routed", "evacuated"]:
			fate = STATES[person.state] + "归队"
		_person(root, person.id, BattleUnitData.KNOWN_UNIT_TYPES[person.type].display_name, person.state, fate,
			person.get("start_hp"), person.get("hp"))
	details.scroll_to_item(root.get_first_child())


func _hero_fate(side: Dictionary) -> String:
	if not _report.has("rules") and side.hero_state == "fallen":
		return "旧制留队"
	return HERO_FATES[side.hero_state]


func _person(parent: TreeItem, id: String, kind: String, state: String, fate: String,
		start: Variant, hp: Variant) -> void:
	var item := details.create_item(parent)
	item.set_text(0, id)
	item.set_text(1, kind)
	item.set_text(2, STATES[state])
	item.set_text(3, "旧档未记录" if hp == null else StrategyArmyData.life_number(start) + " → " + StrategyArmyData.life_number(hp))
	item.set_text(4, fate)
	item.set_tooltip_text(0, id)
	if state in ["fallen", "reserve"]:
		item.set_custom_color(4, Color("#ffad98") if fate == "阵亡" else Color("#ffdb8a"))


func open_failure(reason: String, retryable: bool) -> void:
	var layout := _frame(740)
	_label(_panel(layout, INK, 18), "战后保存失败" if retryable else "战果核对失败", 26, Color.WHITE)
	_label(_panel(layout, PAPER, 20), reason + "\n尚未写入战损。放弃后将丢失本场进度。", 18, RUST)
	var footer := _row(_panel(layout, PAPER, 16))
	footer.alignment = BoxContainer.ALIGNMENT_END
	var abandon := _button(footer, "放弃本战并返回主菜单")
	abandon.pressed.connect(abandon_requested.emit)
	if retryable:
		var retry := _button(footer, "重试保存", true)
		retry.pressed.connect(retry_requested.emit)
		retry.grab_focus()


func _input(event: InputEvent) -> void:
	if _history != null and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if details.visible:
			_toggle_details()
		else:
			closed.emit()
