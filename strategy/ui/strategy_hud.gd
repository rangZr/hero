class_name StrategyHUD
extends CanvasLayer

signal command(action: String)

const GOLD := Color("#ffdf8b")
const PAPER := Color("#fff6dc")
const INK := Color("#102520f7")

var date: Label
var location: Label
var hover_label: Label
var message: Label
var hint: Label
var personnel: Label
var points: Label
var gauge: ProgressBar
var action_button: Button
var cancel_button: Button
var report_button: Button
var army_button: Button
var focus_button: Button
var end: Button
var notice_timer: Timer


func _ready() -> void:
	var left := _panel(0, 20, 22, 54)
	date = _label(left, 22, GOLD)
	location = _label(left, 17, PAPER)
	hover_label = _label(left, 16, Color("#bed5c2"))
	var right := _panel(1, -20, 22, 54)
	army_button = _button(right, "军团详情", "army", "查看每位人员的当前生命和预计次日回复")
	report_button = _button(right, "战报", "report", "复看已结算的会战和逐人记录")
	report_button.hide()
	_button(right, "存档", "save", "保存手动档  F5  ·  不影响周档和战后档")
	_button(right, "读档", "load", "选择手动档、周档或战后档  ·  F9 优先载入手动档")
	_button(right, "主菜单", "menu", "退出地图，未保存的进度会丢失")
	var notice := _panel(0.5, 0, 28, 44)
	message = _label(notice, 17, GOLD)
	notice.get_parent().hide()
	notice_timer = Timer.new()
	notice_timer.one_shot = true
	notice_timer.timeout.connect(notice.get_parent().hide)
	add_child(notice_timer)
	var options := _panel(0.5, 0, -172, 54)
	hint = _label(options, 17, PAPER)
	action_button = _button(options, "确认行军", "confirm", "再次右键同一格也可确认")
	cancel_button = _button(options, "取消", "cancel", "放弃路线  Esc")
	var row := _panel(0.5, 0, -105, 84)
	focus_button = _button(row, StrategyArmyData.DISPLAY_NAME, "focus", "选中并定位军团  空格")
	personnel = _label(row, 19, PAPER)
	var meter := VBoxContainer.new()
	meter.alignment = BoxContainer.ALIGNMENT_CENTER
	meter.custom_minimum_size.x = 184
	row.add_child(meter)
	points = _label(meter, 19, GOLD)
	gauge = ProgressBar.new()
	gauge.custom_minimum_size.y = 8
	gauge.show_percentage = false
	gauge.max_value = StrategyArmyData.DAILY_AP
	gauge.add_theme_stylebox_override("background", _style(Color("#34483e"), Color.TRANSPARENT, 0))
	gauge.add_theme_stylebox_override("fill", _style(GOLD, Color.TRANSPARENT, 0))
	meter.add_child(gauge)
	end = _button(row, "结束一日", "end_day", "次日双方回复最大生命的 20%，敌军行动后按周自动保存")
	end.custom_minimum_size = Vector2(142, 52)
	end.add_theme_stylebox_override("normal", _style(Color("#d9b66c"), GOLD, 14))
	end.add_theme_stylebox_override("hover", _style(Color("#ffdb86"), PAPER, 14))
	end.add_theme_color_override("font_color", INK)
	end.add_theme_color_override("font_hover_color", INK)


func notify(text: String) -> void:
	message.text = text
	var panel := message.get_parent().get_parent() as Control
	panel.show()
	_center_panel.call_deferred(panel)
	notice_timer.start(2.4)


func dismiss_notice() -> void:
	notice_timer.stop()
	message.get_parent().get_parent().hide()


func lock_for_enemy(text: String) -> void:
	for button: Button in find_children("*", "Button", true, false):
		button.disabled = true
	action_button.hide()
	cancel_button.hide()
	hint.text = "敌军行动中    ·    " + text
	_center_panel.call_deferred(hint.get_parent().get_parent())


func unlock_after_enemy() -> void:
	for button: Button in find_children("*", "Button", true, false):
		button.disabled = false


func show_hover(cell: Vector2i, blocked: bool = false, occupied: bool = false) -> void:
	hover_label.visible = cell != StrategyMovementSystem.NO_CELL
	hover_label.text = "指向 " + _coords(cell) if hover_label.visible else ""
	if occupied:
		hover_label.text += "  敌军 · 右键接近"
	elif blocked:
		hover_label.text += "  岩壁 · 不可通行"
	hover_label.add_theme_color_override("font_color", Color("#ffa78c") if blocked or occupied else Color("#bed5c2"))
	location.get_parent().get_parent().reset_size()


func _center_panel(panel: Control) -> void:
	if not is_inside_tree():
		return
	panel.reset_size()
	panel.position.x = (get_viewport().get_visible_rect().size.x - panel.size.x) * 0.5


func show_state(march: StrategyMovementSystem, day: int, selected: bool) -> void:
	var army := march.army
	report_button.visible = march.history.count() > 0
	date.text = "第 %d 日  ·  第 %d 周" % [day, StrategyTurnSystem.week_for(day)]
	location.text = "军团  %s" % _coords(army.cell)
	for control: Control in [army_button, focus_button, end, points.get_parent(), location]:
		control.visible = not army.disbanded
	if army.disbanded:
		personnel.text = "领军英雄阵亡    ·    军团已解散"
		hint.text = "可复看战报、载入存档或返回主菜单"
		action_button.hide()
		cancel_button.hide()
		show_hover(StrategyMovementSystem.NO_CELL)
		_center_panel.call_deferred(hint.get_parent().get_parent())
		_center_panel.call_deferred(personnel.get_parent().get_parent())
		return
	personnel.text = "1 将  %d 兵    领导力 %d / %d\n英雄生命 %s    未满血 %d 人" % [
		army.ready_count(), army.roster.leadership_used(), army.roster.hero.effective_leadership(),
		StrategyArmyData.hp_text(army.hero_hp(), BattleUnitData.HERO_MAX_HEALTH), army.health.size()]
	if army.trapped:
		personnel.text += "   受困"
	_center_panel.call_deferred(personnel.get_parent().get_parent())
	points.text = "行动力     %d / %d" % [army.ap, army.DAILY_AP]
	gauge.value = army.ap
	var moving := march.state == StrategyMovementSystem.State.MARCHING
	var contact := march.state == StrategyMovementSystem.State.CONTACT
	var approaching := march.encounter != null
	var plan := contact or (selected and (approaching or not march.route.is_empty()))
	cancel_button.visible = plan
	cancel_button.text = "取消接敌" if approaching else ("停止行军" if moving else "取消")
	action_button.visible = plan and not contact and not moving and (army.ap > 0 or march.cost() == 0)
	action_button.text = "确认行军" if march.state == StrategyMovementSystem.State.PREVIEW else "继续行军"
	if contact:
		hint.text = "已接敌    我军 %s    敌军 %s    %s" % [_coords(march.army.cell),
			_coords(march.opponent.cell), "开战另需 %d 点" % StrategyEncounterSystem.BATTLE_COST \
			if army.ap >= StrategyEncounterSystem.BATTLE_COST else "行动力不足，次日需重新确认"]
		if march.defending():
			hint.text = "敌军来袭    我军防守不消耗行动力"
	elif not selected:
		hint.text = "左键选中军团，或按空格定位"
	elif approaching:
		action_button.text = "继续接近" if march.state == StrategyMovementSystem.State.PAUSED and march.cost() > 0 else "确认接敌"
		hint.text = "接近 %s    行军 %d 点，开战另需 %d 点    今日止于 %s" % [
			_coords(march.encounter.contact_cell), march.cost(), StrategyEncounterSystem.BATTLE_COST, _coords(march.today_end())]
		if army.ap == 0 and march.cost() > 0:
			hint.text += "    请结束一日"
	elif not plan:
		var tip := "右键地面预览路线     右键敌军接近" if march.opponent != null else "右键预览路线"
		if march.opponent != null and not march.encounter_blocker().is_empty():
			tip = march.encounter_blocker()
		hint.text = tip + "     中键拖动     滚轮缩放     空格定位" if army.ap > 0 else "今日行动力已用尽，结束一日后可继续行军"
	else:
		var prefix := "行动力已用尽" if army.ap == 0 else ("行军中" if moving else "路线")
		hint.text = "%s    目标 %s    %s %d 点    今日止于 %s" % [prefix, _coords(march.destination()),
			"还需" if moving else "消耗", march.cost(), _coords(march.today_end())]
	_center_panel.call_deferred(hint.get_parent().get_parent())


func _coords(cell: Vector2i) -> String:
	return "(%d, %d)" % [cell.x, cell.y]


func _panel(anchor: float, offset: float, y: float, height: float) -> HBoxContainer:
	var box := PanelContainer.new()
	add_child(box)
	box.anchor_left = anchor
	box.anchor_right = anchor
	box.anchor_top = 1.0 if y < 0 else 0.0
	box.anchor_bottom = box.anchor_top
	box.offset_left = offset
	box.offset_right = offset
	box.offset_top = y
	box.offset_bottom = y + height
	box.custom_minimum_size.y = height
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH if anchor == 0.5 else (Control.GROW_DIRECTION_BEGIN if anchor == 1 else Control.GROW_DIRECTION_END)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.mouse_force_pass_scroll_events = false
	box.add_theme_stylebox_override("panel", _style(INK, Color("#b29a60"), 16))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	box.add_child(row)
	return row


func _label(parent: Node, size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label


func _button(row: HBoxContainer, caption: String, action: String, tip: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.name = action
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_force_pass_scroll_events = false
	button.custom_minimum_size.y = 38
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", GOLD)
	button.add_theme_stylebox_override("normal", _style(Color("#233e33"), Color("#6e815d"), 13))
	button.add_theme_stylebox_override("hover", _style(Color("#355645"), GOLD, 13))
	button.add_theme_stylebox_override("pressed", _style(Color("#172a21"), GOLD, 13))
	button.pressed.connect(command.emit.bind(action))
	row.add_child(button)
	return button


func _style(bg: Color, border: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_corner_radius_all(6)
	if margin > 0:
		style.set_border_width_all(1)
		style.content_margin_left = margin
		style.content_margin_right = margin
		style.content_margin_top = 7
		style.content_margin_bottom = 7
	return style
